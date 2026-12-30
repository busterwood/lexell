#!/usr/bin/env python3
"""Phase 3 Verification Suite: Btrfs Tier-2 CoW Superpowers (Reflinks, Subvolumes & Snapshots).

Exercises `lexell/lexkernel/userspace/btrfs/` (`btrfs_fmt.lxl`, `btrfs_dev.lxl`,
`btrfs_cache.lxl`, `btrfs_tree.lxl`, `btrfs_write.lxl`, `btrfs_cow.lxl`, `btrfs_read.lxl`,
`btrfs_read_cli.lxl`) compiled natively with `lxlc -O` (and verified with
`lxlc --borrow-report` == 0 warnings) under `LXL_CHECK=1` (zero memory leaks).

Every single committed checkpoint image across all test suites MUST pass ALL THREE oracles:
  1. `/usr/bin/btrfs check --readonly <img_path>` (`returncode == 0`, zero errors)
  2. `/usr/bin/btrfs restore -S -s -m -x <img_path> <restore_dir>` (`returncode == 0`,
     exact byte-for-byte SHA-256, symlinks, modes, and xattrs across all subvolumes/snapshots)
  3. Fresh `BtrfsFs` remount (`btrfs_read_cli audit <img_path>`) under `LXL_CHECK=1`.

Test Suites:
  1. Whole-file `FICLONE` (`cloneFile`): uncompressed, `ZSTD`, `ZLIB`, inline, compressed inline,
     sparse + `PREALLOC`, smaller/empty-onto-larger replacement, O(1) `bytesUsed` zero-data-copy
     proof, and independent CoW overwrite / `PUNCH_HOLE` / `truncate` / `unlink` extent reclamation.
  2. Sub-range `FICLONERANGE` (`cloneFileRange`): non-zero `srcOff`/`dstOff` extent slicing,
     unaligned EOF tail clone, intra-file non-overlapping clone (`srcVino == dstVino`),
     cross-subvolume clone from an `RDONLY` snapshot into an `RW` subvolume, 80-way `-n 4096`
     keyed `EXTENT_DATA_REF (178)` overflow & reclamation, and negative error checks
     (`InvalidArg` unaligned/overlapping/past-EOF, `IsDir`, `ReadOnly` `-EROFS`).
  3. Dynamic subvolume creation (`createSubvolAt`): nested `RW` and `RO` subvolumes
     (`/@app`, `/@app/nested`, `/@ro_vault`), distinct `(stDevMinor, stIno64)` when files share
     `objectid == 257`, `UUID_TREE` (`UUID_KEY_SUBVOL = 251`) + `ROOT_REF` + `ROOT_BACKREF`
     verification via `btrfs inspect-internal dump-tree`, `..` boundary traversal, and `-EROFS`/`-EXDEV`.
  4. Single-leaf (`level == 0`) snapshots, snapshot-of-snapshot chains, intra-tx create+snapshot+mutate,
     and legacy `-O ^skinny-metadata,^block-group-tree,^no-holes` multi-level snapshot verification.
  5. Multi-level (`level >= 1` on `16 KiB` nodesize AND `level >= 2` on `4 KiB` nodesize, 365+ files)
     O(1) `RO` & `RW` snapshots + snapshot-of-snapshot + nested subvolume stub (`ino == 2`) +
     heavy bidirectional mutations & 220+ file deletions across both source (`T == owner`) and
     writable snapshots (`T != owner`), plus full tree collapse back to `level == 0`.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import random
import re
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = Path(__file__).resolve().parents[3]
LXLC_BIN = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
CLI_SRC = REPO_ROOT / "lexell" / "lexkernel" / "userspace" / "btrfs" / "btrfs_read_cli.lxl"
MKFS_BTRFS = "/usr/bin/mkfs.btrfs"
BTRFS_BIN = "/usr/bin/btrfs"

IMG_SIZE_128M = 128 * 1024 * 1024
HOST_UID = os.getuid()
HOST_GID = os.getgid()


def sha256_hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class TestBtrfsPhase3Cow(unittest.TestCase):
    work_dir_obj: tempfile.TemporaryDirectory[str]
    work_dir: Path
    cli_bin: Path

    @classmethod
    def setUpClass(cls) -> None:
        if not LXLC_BIN.exists():
            raise RuntimeError(f"Missing Lexell compiler at {LXLC_BIN}")
        if not Path(MKFS_BTRFS).exists() or not Path(BTRFS_BIN).exists():
            raise RuntimeError("Missing /usr/bin/mkfs.btrfs or /usr/bin/btrfs")

        cls.work_dir_obj = tempfile.TemporaryDirectory(prefix="lexell_btrfs_p3_")
        cls.work_dir = Path(cls.work_dir_obj.name)
        cls.cli_bin = cls.work_dir / "btrfs_read_cli"

        # 1. Enforce zero borrow-checker warnings across all Phase 1 + Phase 2 + Phase 3 modules
        br = subprocess.run(
            [str(LXLC_BIN), str(CLI_SRC), "--borrow-report"],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            timeout=120,
        )
        if br.returncode != 0 or br.stdout.strip() or br.stderr.strip():
            raise RuntimeError(
                f"lxlc --borrow-report failed or emitted warnings (rc={br.returncode}):\n"
                f"STDOUT:\n{br.stdout}\nSTDERR:\n{br.stderr}"
            )

        # 2. Compile optimized native CLI binary (`-O`)
        comp = subprocess.run(
            [str(LXLC_BIN), str(CLI_SRC), "-O", "-o", str(cls.cli_bin)],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            timeout=120,
        )
        if comp.returncode != 0:
            raise RuntimeError(
                f"lxlc build failed (rc={comp.returncode}):\nSTDOUT:\n{comp.stdout}\nSTDERR:\n{comp.stderr}"
            )

    @classmethod
    def tearDownClass(cls) -> None:
        cls.work_dir_obj.cleanup()

    def run_cli(self, *args: str) -> dict:
        env = os.environ.copy()
        env["LXL_CHECK"] = "1"
        proc = subprocess.run(
            [str(self.cli_bin), *args],
            cwd=str(REPO_ROOT),
            env=env,
            capture_output=True,
            text=True,
            timeout=240,
        )
        self.assertEqual(
            proc.returncode,
            0,
            f"CLI exited non-zero ({proc.returncode}) for {args} (LXL_CHECK=1 leak or crash!):\n"
            f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
        )
        self.assertEqual(
            proc.stderr.strip(),
            "",
            f"Unexpected stderr / LXL_CHECK diagnostic for {args}:\n{proc.stderr}",
        )
        out = proc.stdout.strip()
        self.assertTrue(out, f"Empty JSON stdout for {args}")
        return json.loads(out)

    def run_tx_script(self, img_path: Path, lines: list[str], compress: str = "none", level: int = 0) -> dict:
        script_file = self.work_dir / f"script_{random.getrandbits(48):012x}.tsv"
        script_file.write_text("\n".join(lines) + "\n", encoding="utf-8")
        args = ["tx-script", str(img_path), str(script_file), compress]
        if level > 0:
            args.append(str(level))
        res = self.run_cli(*args)
        self.assertTrue(res.get("ok"), f"tx-script failed: {res}")
        return res

    def make_fresh_image(
        self,
        name: str,
        size_bytes: int = IMG_SIZE_128M,
        extra_mkfs_args: list[str] | None = None,
    ) -> Path:
        img_path = self.work_dir / name
        with open(img_path, "wb") as f:
            f.truncate(size_bytes)
        cmd = [MKFS_BTRFS, "-q"]
        if extra_mkfs_args:
            cmd.extend(extra_mkfs_args)
        cmd.append(str(img_path))
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        self.assertEqual(
            proc.returncode,
            0,
            f"mkfs.btrfs failed ({cmd}):\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}",
        )
        return img_path

    def assert_btrfs_check_clean(self, img_path: Path) -> str:
        chk = subprocess.run(
            [BTRFS_BIN, "check", "--readonly", str(img_path)],
            capture_output=True,
            text=True,
            timeout=90,
        )
        self.assertEqual(
            chk.returncode,
            0,
            f"btrfs check --readonly FAILED on {img_path.name} (rc={chk.returncode}):\n"
            f"STDOUT:\n{chk.stdout}\nSTDERR:\n{chk.stderr}",
        )
        return chk.stdout

    def verify_all_oracles(
        self,
        img_path: Path,
        expected_files: dict[str, bytes] | None = None,
        absent_paths: list[str] | None = None,
        expected_symlinks: dict[str, str] | None = None,
        expected_xattrs: dict[str, dict[str, bytes]] | None = None,
    ) -> dict:
        # Oracle 1: `/usr/bin/btrfs check --readonly`
        self.assert_btrfs_check_clean(img_path)

        # Oracle 2: `/usr/bin/btrfs restore -S -s -m -x`
        restore_dir = self.work_dir / f"restore_{img_path.stem}_{random.getrandbits(32):08x}"
        restore_dir.mkdir(parents=True, exist_ok=True)
        rst = subprocess.run(
            [BTRFS_BIN, "restore", "-S", "-s", "-m", "-x", str(img_path), str(restore_dir)],
            capture_output=True,
            text=True,
            timeout=120,
        )
        self.assertEqual(
            rst.returncode,
            0,
            f"btrfs restore failed on {img_path.name} (rc={rst.returncode}):\n"
            f"STDOUT:\n{rst.stdout}\nSTDERR:\n{rst.stderr}",
        )

        # Oracle 3: Fresh `BtrfsFs` remount `audit` under `LXL_CHECK=1`
        audit = self.run_cli("audit", str(img_path), "13")
        self.assertTrue(audit.get("ok"), f"Fresh remount audit failed: {audit}")
        by_path = {item["path"]: item for item in audit["items"]}

        if expected_files:
            for rel_path, raw_bytes in expected_files.items():
                exp_sha = sha256_hex(raw_bytes)
                host_file = restore_dir / rel_path.lstrip("/")
                self.assertTrue(host_file.exists(), f"Restored file missing: {rel_path}")
                got_host = host_file.read_bytes()
                self.assertEqual(len(got_host), len(raw_bytes), f"Restored size mismatch on {rel_path}")
                self.assertEqual(sha256_hex(got_host), exp_sha, f"Restored SHA-256 mismatch on {rel_path}")

                self.assertIn(rel_path, by_path, f"Remount audit missing {rel_path}")
                item = by_path[rel_path]
                self.assertEqual(item["kind"], "file")
                self.assertEqual(item["stat"]["size"], len(raw_bytes))
                self.assertEqual(item["sha256"], exp_sha)

        if absent_paths:
            for rel_path in absent_paths:
                self.assertNotIn(rel_path, by_path, f"Expected {rel_path} to be absent in audit")
                host_p = restore_dir / rel_path.lstrip("/")
                self.assertFalse(host_p.exists(), f"Expected {rel_path} to be absent in restore")

        if expected_symlinks:
            for rel_path, exp_target in expected_symlinks.items():
                host_lnk = restore_dir / rel_path.lstrip("/")
                self.assertTrue(host_lnk.is_symlink(), f"Restored symlink missing: {rel_path}")
                self.assertEqual(os.readlink(host_lnk), exp_target)
                self.assertIn(rel_path, by_path)
                self.assertEqual(by_path[rel_path]["kind"], "symlink")
                self.assertEqual(by_path[rel_path]["target"], exp_target)

        if expected_xattrs:
            for rel_path, xmap in expected_xattrs.items():
                host_p = restore_dir / rel_path.lstrip("/")
                audit_x = by_path[rel_path]["xattrs"]
                for k, v in xmap.items():
                    got_xv = os.getxattr(host_p, k.encode("utf-8"), follow_symlinks=False)
                    self.assertEqual(got_xv, v, f"Restored xattr {k} mismatch on {rel_path}")
                    self.assertEqual(audit_x.get(k), v.hex(), f"Audit xattr {k} mismatch on {rel_path}")

        return by_path

    # ---------------------------------------------------------------- Suite 1: Whole-File FICLONE Reflinks & CoW Isolation

    def test_01_ficlone_whole_file_uncompressed_compressed_inline_sparse_and_reclaim(self) -> None:
        img = self.make_fresh_image("p3_ficlone.img")
        rng = random.Random(30122026)

        raw_uncomp = bytes(rng.getrandbits(8) for _ in range(65536))
        raw_zstd = (
            b'{"service":"lexbtrfsd","op":"FICLONE","zero_copy":true,"tier":2}\n' * 1100
        )[:65536]
        raw_zlib = (b"LexellCleanRoomZlibCompressedExtentVector!" * 1300)[:49152]
        raw_inl_plain = bytes(rng.getrandbits(8) for _ in range(777))
        raw_inl_comp = b"CompressibleInlineReflinkPayload_" * 35  # 1155 B
        raw_sparse_blk0 = bytes(rng.getrandbits(8) for _ in range(8192))
        raw_sparse_blk1 = bytes(rng.getrandbits(8) for _ in range(4096))
        # Sparse file: [0..8K) data, [8K..24K) hole, [24K..28K) data, [28K..36K) prealloc zero, [36K..45000) trailing hole
        raw_sparse_full = (
            raw_sparse_blk0
            + (b"\x00" * 16384)
            + raw_sparse_blk1
            + (b"\x00" * (45000 - 28672))
        )
        patch_4k = bytes(rng.getrandbits(8) for _ in range(4096))

        p_uncomp = self.work_dir / "uncomp.bin"
        p_zstd = self.work_dir / "zstd.bin"
        p_zlib = self.work_dir / "zlib.bin"
        p_inl_plain = self.work_dir / "inl_plain.bin"
        p_inl_comp = self.work_dir / "inl_comp.bin"
        p_sp0 = self.work_dir / "sp0.bin"
        p_sp1 = self.work_dir / "sp1.bin"
        p_patch4k = self.work_dir / "patch4k.bin"

        p_uncomp.write_bytes(raw_uncomp)
        p_zstd.write_bytes(raw_zstd)
        p_zlib.write_bytes(raw_zlib)
        p_inl_plain.write_bytes(raw_inl_plain)
        p_inl_comp.write_bytes(raw_inl_comp)
        p_sp0.write_bytes(raw_sparse_blk0)
        p_sp1.write_bytes(raw_sparse_blk1)
        p_patch4k.write_bytes(patch_4k)

        # Step 1: Write uncompressed, inline, and sparse+prealloc sources
        self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\tsrc\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\tdst\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"create\t/src\tuncomp.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/uncomp.bin\t0\t{p_uncomp}",
                f"create\t/src\tinl_plain.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/inl_plain.bin\t0\t{p_inl_plain}",
                f"create\t/src\tempty.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"create\t/src\tsparse.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/sparse.bin\t0\t{p_sp0}",
                f"write-host-file\t/src/sparse.bin\t24576\t{p_sp1}",
                "fallocate\t/src/sparse.bin\t0\t28672\t8192",
                "truncate\t/src/sparse.bin\t45000",
                # Pre-populate a 64 KiB file in /dst that will be overwritten by cloning a smaller file AND an empty file
                f"create\t/dst\toverwrite_with_small.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/dst/overwrite_with_small.bin\t0\t{p_uncomp}",
                f"create\t/dst\toverwrite_with_empty.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/dst/overwrite_with_empty.bin\t0\t{p_uncomp}",
                "commit",
            ],
            compress="none",
        )

        # Step 2: Write ZSTD-compressed regular + inline sources, and ZLIB-compressed source
        self.run_tx_script(
            img,
            [
                f"create\t/src\tzstd.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/zstd.bin\t0\t{p_zstd}",
                f"create\t/src\tinl_comp.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/inl_comp.bin\t0\t{p_inl_comp}",
                "commit",
            ],
            compress="zstd",
        )
        res_before_clone = self.run_tx_script(
            img,
            [
                f"create\t/src\tzlib.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src/zlib.bin\t0\t{p_zlib}",
                "commit",
            ],
            compress="zlib",
        )
        bytes_before_clone = res_before_clone["bytesUsed"]

        # Step 3: O(1) `cloneFile` across all file types (~225 KiB of logical data -> 0 data blocks copied!)
        res_after_clone = self.run_tx_script(
            img,
            [
                f"create\t/dst\tuncomp_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/uncomp.bin\t/dst/uncomp_c.bin",
                f"create\t/dst\tzstd_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/zstd.bin\t/dst/zstd_c.bin",
                f"create\t/dst\tzlib_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/zlib.bin\t/dst/zlib_c.bin",
                f"create\t/dst\tinl_plain_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/inl_plain.bin\t/dst/inl_plain_c.bin",
                f"create\t/dst\tinl_comp_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/inl_comp.bin\t/dst/inl_comp_c.bin",
                f"create\t/dst\tsparse_c.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/src/sparse.bin\t/dst/sparse_c.bin",
                "clone-file\t/src/inl_plain.bin\t/dst/overwrite_with_small.bin",
                "clone-file\t/src/empty.bin\t/dst/overwrite_with_empty.bin",
                "commit",
            ],
        )
        # Replacing two 64 KiB files (128 KiB freed!) while reflinking ~225 KiB of files must REDUCE or barely change bytesUsed!
        self.assertLess(
            res_after_clone["bytesUsed"],
            bytes_before_clone - 65536,
            f"Expected zero-copy FICLONE + 128 KiB overwrite to drop bytesUsed: before={bytes_before_clone}, after={res_after_clone['bytesUsed']}",
        )

        self.verify_all_oracles(
            img,
            expected_files={
                "/src/uncomp.bin": raw_uncomp,
                "/dst/uncomp_c.bin": raw_uncomp,
                "/src/zstd.bin": raw_zstd,
                "/dst/zstd_c.bin": raw_zstd,
                "/src/zlib.bin": raw_zlib,
                "/dst/zlib_c.bin": raw_zlib,
                "/src/inl_plain.bin": raw_inl_plain,
                "/dst/inl_plain_c.bin": raw_inl_plain,
                "/src/inl_comp.bin": raw_inl_comp,
                "/dst/inl_comp_c.bin": raw_inl_comp,
                "/src/sparse.bin": raw_sparse_full,
                "/dst/sparse_c.bin": raw_sparse_full,
                "/dst/overwrite_with_small.bin": raw_inl_plain,
                "/dst/overwrite_with_empty.bin": b"",
            },
        )

        # Step 4: Independent CoW overwrite, hole punch, truncate, and unlink on clone vs original!
        mod_uncomp_clone = raw_uncomp[:8192] + patch_4k + raw_uncomp[12288:]
        punched_orig_uncomp = raw_uncomp[:16384] + (b"\x00" * 8192) + raw_uncomp[24576:]
        trunc_zstd_clone = raw_zstd[:10000]

        self.run_tx_script(
            img,
            [
                # 4 KiB CoW overwrite inside /dst/uncomp_c.bin
                f"write-host-file\t/dst/uncomp_c.bin\t8192\t{p_patch4k}",
                # 8 KiB hole punch (`FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE = 3`) inside /src/uncomp.bin
                "fallocate\t/src/uncomp.bin\t3\t16384\t8192",
                # Truncate /dst/zstd_c.bin while /src/zstd.bin stays 64 KiB
                "truncate\t/dst/zstd_c.bin\t10000",
                # Unlink /src/zlib.bin while /dst/zlib_c.bin still holds the compressed extent!
                "unlink\t/src\tzlib.bin",
                "commit",
            ],
        )
        res_mid = self.verify_all_oracles(
            img,
            expected_files={
                "/src/uncomp.bin": punched_orig_uncomp,
                "/dst/uncomp_c.bin": mod_uncomp_clone,
                "/src/zstd.bin": raw_zstd,
                "/dst/zstd_c.bin": trunc_zstd_clone,
                "/dst/zlib_c.bin": raw_zlib,
            },
            absent_paths=["/src/zlib.bin"],
        )
        self.assertEqual(res_mid["/dst/zlib_c.bin"]["sha256"], sha256_hex(raw_zlib))

        # Step 5: Unlink both /src/uncomp.bin, /dst/uncomp_c.bin, and /dst/zlib_c.bin -> verify data blocks reclaimed!
        info_pre_unlink = self.run_cli("info", str(img))
        res_reclaimed = self.run_tx_script(
            img,
            [
                "unlink\t/src\tuncomp.bin",
                "unlink\t/dst\tuncomp_c.bin",
                "unlink\t/dst\tzlib_c.bin",
                "commit",
            ],
        )
        self.assertLess(
            res_reclaimed["bytesUsed"],
            info_pre_unlink["bytesUsed"] - 65536,
            "Unlinking final reflink holder must reclaim shared data extents",
        )
        self.verify_all_oracles(
            img,
            expected_files={"/src/zstd.bin": raw_zstd, "/dst/zstd_c.bin": trunc_zstd_clone},
            absent_paths=["/src/uncomp.bin", "/dst/uncomp_c.bin", "/dst/zlib_c.bin"],
        )

    # ---------------------------------------------------------------- Suite 2: Sub-Range FICLONERANGE, Overflow & Errors

    def test_02_ficlonerange_subrange_intrafile_cross_subvol_keyed_overflow_and_errors(self) -> None:
        img = self.make_fresh_image("p3_clonerange.img", extra_mkfs_args=["-n", "4096"])
        rng = random.Random(20261231)

        # 29,000-byte source (7 full 4K sectors = 28,672 + 328-byte unaligned EOF tail!)
        raw_src = bytes(rng.getrandbits(8) for _ in range(29000))
        raw_base = bytes(rng.getrandbits(8) for _ in range(16384))
        raw_inline = b"SmallInlineSource_" * 30  # 540 B

        p_src = self.work_dir / "range_src.bin"
        p_base = self.work_dir / "range_base.bin"
        p_inl = self.work_dir / "range_inl.bin"
        p_src.write_bytes(raw_src)
        p_base.write_bytes(raw_base)
        p_inl.write_bytes(raw_inline)

        # Expected sub-range assembly on `assembled.bin`:
        #   - Start with `raw_base` [0..16384)
        #   - Clone `raw_src[4096..16384)` (12288 B) into `assembled[4096..16384)`
        #   - Clone unaligned EOF tail `raw_src[24576..29000)` (4424 B) into `assembled[16384..20808)` (`cloneLen=0` -> to EOF!)
        exp_assembled = raw_base[:4096] + raw_src[4096:16384] + raw_src[24576:29000]

        # Expected intra-file non-overlapping clone on `intra.bin`:
        #   - Start with `raw_base` [0..16384)
        #   - Clone `intra[0..8192)` -> `intra[16384..24576)` and `intra[8192..16384)` -> `intra[24576..32768)`
        exp_intra = raw_base + raw_base[:8192] + raw_base[8192:16384]

        # Expected inline-into-offset clone on `inl_at_4k.bin`:
        #   - Start with `raw_inline` at [0..540) (inline), then clone `raw_inline` into `dstOff=4096` -> promotes dst & writes at 4096!
        exp_inl_at_4k = raw_inline + (b"\x00" * (4096 - len(raw_inline))) + raw_inline

        self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\tdir_a\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"create\t/\tsrc.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/src.bin\t0\t{p_src}",
                f"create\t/\tassembled.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/assembled.bin\t0\t{p_base}",
                "clone-range\t/src.bin\t4096\t12288\t/assembled.bin\t4096",
                "clone-range\t/src.bin\t24576\t0\t/assembled.bin\t16384",
                f"create\t/\tintra.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/intra.bin\t0\t{p_base}",
                "clone-range\t/intra.bin\t0\t8192\t/intra.bin\t16384",
                "clone-range\t/intra.bin\t8192\t8192\t/intra.bin\t24576",
                f"create\t/\tinl_src.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/inl_src.bin\t0\t{p_inl}",
                f"create\t/\tinl_at_4k.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/inl_at_4k.bin\t0\t{p_inl}",
                "clone-range\t/inl_src.bin\t0\t0\t/inl_at_4k.bin\t4096",
                # Snapshot `/` as RDONLY `/@snap_ro`, create RW subvolume `/@work`, and reflink FROM RDONLY snapshot into `/@work`!
                "snap-create\t/\t/\t@snap_ro\t1",
                f"subvol-create\t/\t@work\t0\t{HOST_UID}\t{HOST_GID}",
                f"create\t/@work\tfrom_ro_full.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/@snap_ro/src.bin\t/@work/from_ro_full.bin",
                f"create\t/@work\tfrom_ro_slice.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-range\t/@snap_ro/src.bin\t8192\t8192\t/@work/from_ro_slice.bin\t4096",
                # Negative validation checks
                "expect-err\tInvalidArg\tclone-file\t/src.bin\t/src.bin",
                "expect-err\tInvalidArg\tclone-range\t/src.bin\t100\t4096\t/assembled.bin\t0",
                "expect-err\tInvalidArg\tclone-range\t/src.bin\t0\t4096\t/assembled.bin\t512",
                "expect-err\tInvalidArg\tclone-range\t/src.bin\t0\t1500\t/assembled.bin\t0",
                "expect-err\tInvalidArg\tclone-range\t/src.bin\t0\t65536\t/assembled.bin\t0",
                "expect-err\tInvalidArg\tclone-range\t/intra.bin\t0\t8192\t/intra.bin\t4096",
                "expect-err\tIsDir\tclone-file\t/dir_a\t/assembled.bin",
                "expect-err\tIsDir\tclone-file\t/src.bin\t/dir_a",
                "expect-err\tReadOnly\tclone-file\t/src.bin\t/@snap_ro/assembled.bin",
                "commit",
            ],
        )

        self.verify_all_oracles(
            img,
            expected_files={
                "/src.bin": raw_src,
                "/assembled.bin": exp_assembled,
                "/intra.bin": exp_intra,
                "/inl_at_4k.bin": exp_inl_at_4k,
                "/@snap_ro/src.bin": raw_src,
                "/@work/from_ro_full.bin": raw_src,
                "/@work/from_ro_slice.bin": (b"\x00" * 4096) + raw_src[8192:16384],
            },
        )

        # 80-way clone on `-n 4096` to force inline EXTENT_DATA_REF overflow to keyed `(bytenr, 178, hash)` items!
        overflow_ops = [f"mkdir\t/@work\tmany\t{0o755}\t{HOST_UID}\t{HOST_GID}"]
        for i in range(80):
            overflow_ops.append(f"create\t/@work/many\tc_{i:03d}.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1")
            overflow_ops.append(f"clone-file\t/intra.bin\t/@work/many/c_{i:03d}.bin")
        overflow_ops.append("commit")
        self.run_tx_script(img, overflow_ops)
        self.verify_all_oracles(img, expected_files={"/@work/many/c_000.bin": exp_intra, "/@work/many/c_079.bin": exp_intra})

        dt_ext = subprocess.run(
            [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "extent", str(img)],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        self.assertIn(
            "EXTENT_DATA_REF",
            dt_ext,
            "Expected keyed EXTENT_DATA_REF (178) items in EXTENT_TREE when >70 clones share one extent on 4 KiB nodesize",
        )

        # Unlink all 80 clones -> verify clean keyed backref removal!
        cleanup_ops = [f"unlink\t/@work/many\tc_{i:03d}.bin" for i in range(80)] + ["commit"]
        self.run_tx_script(img, cleanup_ops)
        self.verify_all_oracles(img, expected_files={"/intra.bin": exp_intra}, absent_paths=["/@work/many/c_000.bin"])

    # ---------------------------------------------------------------- Suite 3: Dynamic Subvolumes (`createSubvolAt`)

    def test_03_dynamic_subvolumes_nested_rw_ro_uuid_tree_and_dev_ino_isolation(self) -> None:
        img = self.make_fresh_image("p3_subvols.img")
        pay_root = b"RootSubvolFileObjectid257\n" * 40
        pay_app = b"AppSubvolFileObjectid257\n" * 50
        pay_nested = b"NestedSubvolFileObjectid257\n" * 60

        p_root = self.work_dir / "sv_root.bin"
        p_app = self.work_dir / "sv_app.bin"
        p_nested = self.work_dir / "sv_nested.bin"
        p_root.write_bytes(pay_root)
        p_app.write_bytes(pay_app)
        p_nested.write_bytes(pay_nested)

        self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                # Create first regular file in `/` -> gets objectid 257 in rootId 5
                f"create\t/\tfirst.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/first.bin\t0\t{p_root}",
                # Create RW subvol `/@app`, nested RW subvol `/@app/nested`, and RO subvol `/@ro_vault`
                f"subvol-create\t/\t@app\t0\t{HOST_UID}\t{HOST_GID}",
                f"create\t/@app\tfirst.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/@app/first.bin\t0\t{p_app}",
                f"setxattr-hex\t/@app/first.bin\tuser.subvol\t{b'app'.hex()}\t0",
                f"subvol-create\t/@app\tnested\t0\t{HOST_UID}\t{HOST_GID}",
                f"create\t/@app/nested\tfirst.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/@app/nested/first.bin\t0\t{p_nested}",
                f"symlink\t/@app/nested\tup_link\t../first.bin\t{HOST_UID}\t{HOST_GID}",
                f"subvol-create\t/\t@ro_vault\t1\t{HOST_UID}\t{HOST_GID}",
                # Enforce EROFS on RO subvolume & EXDEV across subvolume boundaries & EEXIST on duplicate subvol
                f"expect-err\tExists\tsubvol-create\t/\t@app\t0\t{HOST_UID}\t{HOST_GID}",
                f"expect-err\tReadOnly\tcreate\t/@ro_vault\tnope.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"expect-err\tReadOnly\tmkdir\t/@ro_vault\tnope_d\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"expect-err\tReadOnly\tsubvol-create\t/@ro_vault\tnope_sv\t0\t{HOST_UID}\t{HOST_GID}",
                "expect-err\tCrossDev\tlink\t/first.bin\t/@app\thard_across.bin",
                "expect-err\tCrossDev\trename\t/\tfirst.bin\t/@app\tmoved.bin\t0",
                "expect-err\tNotPermitted\trmdir\t/\t@app",
                "commit",
            ],
            compress="zstd",
        )

        by_path = self.verify_all_oracles(
            img,
            expected_files={
                "/first.bin": pay_root,
                "/@app/first.bin": pay_app,
                "/@app/nested/first.bin": pay_nested,
            },
            expected_symlinks={"/@app/nested/up_link": "../first.bin"},
            expected_xattrs={"/@app/first.bin": {"user.subvol": b"app"}},
        )

        # Verify all three `first.bin` files share `stIno64 == 257` while having strictly distinct `(stDevMinor, stIno64)`!
        st_root = by_path["/first.bin"]["stat"]
        st_app = by_path["/@app/first.bin"]["stat"]
        st_nested = by_path["/@app/nested/first.bin"]["stat"]
        self.assertEqual(st_root["stIno64"], 257)
        self.assertEqual(st_app["stIno64"], 257)
        self.assertEqual(st_nested["stIno64"], 257)
        dev_minors = {st_root["stDevMinor"], st_app["stDevMinor"], st_nested["stDevMinor"], by_path["/@ro_vault"]["stat"]["stDevMinor"]}
        self.assertEqual(len(dev_minors), 4, f"Expected 4 distinct stDevMinor IDs across 4 subvolumes, got {dev_minors}")
        self.assertTrue(by_path["/@ro_vault"]["stat"]["subvolReadOnly"])
        self.assertFalse(by_path["/@app"]["stat"]["subvolReadOnly"])

        # Verify symlink across subvolume boundary (`/@app/nested/up_link` -> `/@app/first.bin`) resolves via lookupPath!
        cat_sym = self.run_cli("cat-sha256", str(img), "/@app/nested/up_link")
        self.assertTrue(cat_sym["ok"])
        self.assertEqual(cat_sym["sha256"], sha256_hex(pay_app))

        # Verify `ROOT_REF`, `ROOT_BACKREF`, and `UUID_TREE` (`UUID_KEY_SUBVOL`) via `btrfs inspect-internal dump-tree`
        dt_root = subprocess.run(
            [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "root", str(img)],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        self.assertIn("ROOT_REF", dt_root)
        self.assertIn("ROOT_BACKREF", dt_root)
        dt_uuid = subprocess.run(
            [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "uuid", str(img)],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        self.assertGreaterEqual(dt_uuid.count("UUID_KEY_SUBVOL"), 3, f"Expected >=3 UUID_KEY_SUBVOL items:\n{dt_uuid}")

    # ---------------------------------------------------------------- Suite 4: Single-Leaf Snapshots & Legacy ^skinny-metadata

    def test_04_single_leaf_snapshots_intra_tx_chain_and_legacy_skinny_off(self) -> None:
        # Part A: Single-leaf (`level == 0` on 16 KiB nodesize) intra-transaction create + snapshot + snapshot-of-snapshot + mutate
        img = self.make_fresh_image("p3_snap_leaf0.img")
        rng = random.Random(424242)
        v1 = bytes(rng.getrandbits(8) for _ in range(16384))
        v2 = bytes(rng.getrandbits(8) for _ in range(16384))
        v3 = bytes(rng.getrandbits(8) for _ in range(16384))
        inl1 = b"Leaf0InlineV1" * 30
        inl2 = b"Leaf0InlineV2_Modified!" * 25

        p_v1 = self.work_dir / "l0_v1.bin"
        p_v2 = self.work_dir / "l0_v2.bin"
        p_v3 = self.work_dir / "l0_v3.bin"
        p_i1 = self.work_dir / "l0_i1.bin"
        p_i2 = self.work_dir / "l0_i2.bin"
        p_v1.write_bytes(v1)
        p_v2.write_bytes(v2)
        p_v3.write_bytes(v3)
        p_i1.write_bytes(inl1)
        p_i2.write_bytes(inl2)

        res = self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"create\t/\tdata.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/data.bin\t0\t{p_v1}",
                f"create\t/\tnote.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"write-host-file\t/note.txt\t0\t{p_i1}",
                # Without committing first, snapshot `/` -> `/@s_ro` (RO) and `/@s_rw` (RW), mutate `/@s_rw`, and snapshot `/@s_rw` -> `/@s_rw2`!
                "snap-create\t/\t/\t@s_ro\t1",
                "snap-create\t/\t/\t@s_rw\t0",
                f"write-host-file\t/@s_rw/data.bin\t0\t{p_v2}",
                "snap-create\t/@s_rw\t/\t@s_rw2\t0",
                # Now mutate BOTH `/` and `/@s_rw2` in the same transaction!
                f"write-host-file\t/note.txt\t0\t{p_i2}",
                f"write-host-file\t/@s_rw2/data.bin\t0\t{p_v3}",
                "expect-err\tInvalidArg\tsnap-create\t/data.bin\t/\t@bad_not_root\t0",
                "expect-err\tReadOnly\twrite-host-file\t/@s_ro/data.bin\t0\t{p_v2}".format(p_v2=p_v2),
                "commit",
            ],
        )
        self.assertEqual(res["fsTreeLevel"], 0, "Expected single-leaf level == 0 FS_TREE")
        by_path = self.verify_all_oracles(
            img,
            expected_files={
                "/data.bin": v1,
                "/note.txt": inl2,
                "/@s_ro/data.bin": v1,
                "/@s_ro/note.txt": inl1,
                "/@s_rw/data.bin": v2,
                "/@s_rw/note.txt": inl1,
                "/@s_rw2/data.bin": v3,
                "/@s_rw2/note.txt": inl1,
            },
        )
        # Ensure `/@s_ro` captured `/` BEFORE `@s_ro` was linked into `/` (no recursive self-entry!)
        self.assertNotIn("/@s_ro/@s_ro", by_path)

        # Part B: Legacy `-O ^skinny-metadata,^block-group-tree,^no-holes` multi-level (`-n 4096`) snapshot + bidirectional CoW
        img_leg = self.make_fresh_image(
            "p3_legacy_snap.img",
            extra_mkfs_args=["-n", "4096", "-O", "^skinny-metadata,^block-group-tree,^no-holes"],
        )
        leg_ops = [
            f"chown\t/\t{HOST_UID}\t{HOST_GID}",
            f"mkdir\t/\titems\t{0o755}\t{HOST_UID}\t{HOST_GID}",
            "bulk-create-files\t/items\tf_\t0\t45\t600",
            f"create\t/\tshared.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/shared.bin\t0\t{p_v1}",
            "commit",
        ]
        r_leg1 = self.run_tx_script(img_leg, leg_ops)
        self.assertGreaterEqual(r_leg1["fsTreeLevel"], 1)
        self.verify_all_oracles(img_leg, expected_files={"/shared.bin": v1})

        self.run_tx_script(
            img_leg,
            [
                "snap-create\t/\t/\t@leg_ro\t1",
                "snap-create\t/\t/\t@leg_rw\t0",
                "commit",
                f"write-host-file\t/shared.bin\t0\t{p_v2}",
                f"write-host-file\t/@leg_rw/shared.bin\t0\t{p_v3}",
                "bulk-unlink-files\t/items\tf_\t0\t25",
                "bulk-unlink-files\t/@leg_rw/items\tf_\t15\t25",
                "commit",
            ],
        )
        self.verify_all_oracles(
            img_leg,
            expected_files={
                "/shared.bin": v2,
                "/@leg_ro/shared.bin": v1,
                "/@leg_rw/shared.bin": v3,
            },
        )

    # ---------------------------------------------------------------- Suite 5: 365+ File Multi-Level Snapshots & Bidirectional Pruning

    def _run_multilevel_snapshot_matrix(self, img_name: str, extra_mkfs: list[str], min_expected_level: int) -> None:
        img = self.make_fresh_image(img_name, extra_mkfs_args=extra_mkfs)
        rng = random.Random(987654321 + min_expected_level)

        # Mix compressible + incompressible multi-page payload, inline random payload, and 4 KiB CoW patches
        hero_orig = (b"LexellBtrfsSnapshotHeroHeader_" * 550)[:16384] + bytes(rng.getrandbits(8) for _ in range(16384))
        patch_a = bytes(rng.getrandbits(8) for _ in range(4096))
        patch_b = bytes(rng.getrandbits(8) for _ in range(4096))
        nested_payload = bytes(rng.getrandbits(8) for _ in range(12288))
        new_root_file = bytes(rng.getrandbits(8) for _ in range(10240))
        new_snap_file = bytes(rng.getrandbits(8) for _ in range(8192))
        inl_bulk = bytes(rng.getrandbits(8) for _ in range(750))

        hero_snap_rw = hero_orig[:4096] + patch_a + hero_orig[8192:]
        hero_root_mod = hero_orig[:12288] + patch_b + hero_orig[16384:]

        p_hero = self.work_dir / f"hero_{min_expected_level}.bin"
        p_pa = self.work_dir / f"pa_{min_expected_level}.bin"
        p_pb = self.work_dir / f"pb_{min_expected_level}.bin"
        p_nested = self.work_dir / f"nested_{min_expected_level}.bin"
        p_new_root = self.work_dir / f"new_root_{min_expected_level}.bin"
        p_new_snap = self.work_dir / f"new_snap_{min_expected_level}.bin"
        p_inl = self.work_dir / f"inl_{min_expected_level}.bin"

        p_hero.write_bytes(hero_orig)
        p_pa.write_bytes(patch_a)
        p_pb.write_bytes(patch_b)
        p_nested.write_bytes(nested_payload)
        p_new_root.write_bytes(new_root_file)
        p_new_snap.write_bytes(new_snap_file)
        p_inl.write_bytes(inl_bulk)

        # Checkpoint 1: Populate 365 files + hardlink + symlink + xattr + nested subvolume `/@sub_inner`
        cp1_ops = [
            f"chown\t/\t{HOST_UID}\t{HOST_GID}",
            f"mkdir\t/\tbulk\t{0o755}\t{HOST_UID}\t{HOST_GID}",
            f"create\t/\thero.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/hero.bin\t0\t{p_hero}",
            "link\t/hero.bin\t/\thero_hard.bin",
            f"symlink\t/\thero_sym\thero.bin\t{HOST_UID}\t{HOST_GID}",
            f"setxattr-hex\t/hero.bin\tuser.origin\t{b'phase3-root'.hex()}\t0",
            f"subvol-create\t/\t@sub_inner\t0\t{HOST_UID}\t{HOST_GID}",
            f"create\t/@sub_inner\tinner.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/@sub_inner/inner.bin\t0\t{p_nested}",
        ]
        for i in range(365):
            fn = f"item_{i:04d}.bin"
            cp1_ops.append(f"create\t/bulk\t{fn}\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1")
            if i % 15 == 0:
                cp1_ops.append(f"write-host-file\t/bulk/{fn}\t0\t{p_hero}")
            else:
                cp1_ops.append(f"write-host-file\t/bulk/{fn}\t0\t{p_inl}")
        cp1_ops.append("commit")

        r1 = self.run_tx_script(img, cp1_ops, compress="zstd")
        self.assertGreaterEqual(
            r1["fsTreeLevel"],
            min_expected_level,
            f"Expected FS_TREE level >= {min_expected_level} on {img_name}, got {r1['fsTreeLevel']}",
        )
        self.verify_all_oracles(
            img,
            expected_files={"/hero.bin": hero_orig, "/hero_hard.bin": hero_orig, "/@sub_inner/inner.bin": nested_payload},
            expected_symlinks={"/hero_sym": "hero.bin"},
            expected_xattrs={"/hero.bin": {"user.origin": b"phase3-root"}},
        )

        # Checkpoint 2: O(1) read-only snapshot `/@snap_ro` & writable snapshot `/@snap_rw`
        r2 = self.run_tx_script(
            img,
            [
                "snap-create\t/\t/\t@snap_ro\t1",
                "snap-create\t/\t/\t@snap_rw\t0",
                "commit",
            ],
            compress="zstd",
        )
        # Verify O(1) space delta (creating two snapshots of 365+ files adds only a handful of metadata blocks!)
        self.assertLess(
            r2["bytesUsed"] - r1["bytesUsed"],
            256 * 1024,
            f"Snapshot creation should be O(1) metadata only: before={r1['bytesUsed']} after={r2['bytesUsed']}",
        )
        by_path_cp2 = self.verify_all_oracles(
            img,
            expected_files={
                "/hero.bin": hero_orig,
                "/@snap_ro/hero.bin": hero_orig,
                "/@snap_rw/hero.bin": hero_orig,
                "/bulk/item_0000.bin": hero_orig,
                "/@snap_ro/bulk/item_0000.bin": hero_orig,
                "/@snap_rw/bulk/item_0364.bin": inl_bulk,
            },
        )
        # Verify nested subvolume inside snapshot (`/@snap_ro/@sub_inner`) is an empty `ino == 2` stub directory!
        self.assertEqual(by_path_cp2["/@snap_ro/@sub_inner"]["kind"], "dir")
        self.assertEqual(by_path_cp2["/@snap_ro/@sub_inner"]["stat"]["stIno64"], 2)
        self.assertNotIn("/@snap_ro/@sub_inner/inner.bin", by_path_cp2)

        # Checkpoint 3: Mutate `/@snap_rw` (`T != owner`), take snapshot-of-snapshot `/@snap_rw_2`, and reflink from `/@snap_ro`
        self.run_tx_script(
            img,
            [
                f"write-host-file\t/@snap_rw/hero.bin\t4096\t{p_pa}",
                f"create\t/@snap_rw\treflinked_from_ro.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "clone-file\t/@snap_ro/hero.bin\t/@snap_rw/reflinked_from_ro.bin",
                "snap-create\t/@snap_rw\t/\t@snap_rw_2\t0",
                "commit",
            ],
            compress="zstd",
        )
        self.verify_all_oracles(
            img,
            expected_files={
                "/hero.bin": hero_orig,
                "/@snap_ro/hero.bin": hero_orig,
                "/@snap_rw/hero.bin": hero_snap_rw,
                "/@snap_rw/reflinked_from_ro.bin": hero_orig,
                "/@snap_rw_2/hero.bin": hero_snap_rw,
                "/@snap_rw_2/reflinked_from_ro.bin": hero_orig,
            },
        )

        # Checkpoint 4: Heavy bidirectional mutations & 220-file deletions on BOTH `/` (`T == owner`) and `/@snap_rw` (`T != owner`)!
        cp4_ops = [
            f"write-host-file\t/hero.bin\t12288\t{p_pb}",
            f"create\t/\tadded_on_root.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/added_on_root.bin\t0\t{p_new_root}",
            f"create\t/@snap_rw\tadded_on_snap_rw.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/@snap_rw/added_on_snap_rw.bin\t0\t{p_new_snap}",
            f"create\t/@snap_rw_2\tadded_on_snap2.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
            f"write-host-file\t/@snap_rw_2/added_on_snap2.bin\t0\t{p_inl}",
        ]
        # Delete [0..220) from `/bulk` and [90..330) from `/@snap_rw/bulk` (overlapping AND non-overlapping leaf pruning!)
        for i in range(220):
            cp4_ops.append(f"unlink\t/bulk\titem_{i:04d}.bin")
        for i in range(90, 330):
            cp4_ops.append(f"unlink\t/@snap_rw/bulk\titem_{i:04d}.bin")
        cp4_ops.append("commit")

        self.run_tx_script(img, cp4_ops, compress="zstd")
        self.verify_all_oracles(
            img,
            expected_files={
                # `/` reflects its own mutation + surviving [220..365)
                "/hero.bin": hero_root_mod,
                "/hero_hard.bin": hero_root_mod,
                "/added_on_root.bin": new_root_file,
                "/bulk/item_0220.bin": inl_bulk,
                "/bulk/item_0360.bin": hero_orig,
                # `/@snap_ro` is 100% frozen at Checkpoint 1!
                "/@snap_ro/hero.bin": hero_orig,
                "/@snap_ro/bulk/item_0000.bin": hero_orig,
                "/@snap_ro/bulk/item_0150.bin": hero_orig,
                "/@snap_ro/bulk/item_0364.bin": inl_bulk,
                # `/@snap_rw` reflects patch_a + surviving [0..90) and [330..365)
                "/@snap_rw/hero.bin": hero_snap_rw,
                "/@snap_rw/added_on_snap_rw.bin": new_snap_file,
                "/@snap_rw/bulk/item_0000.bin": hero_orig,
                "/@snap_rw/bulk/item_0089.bin": inl_bulk,
                "/@snap_rw/bulk/item_0330.bin": hero_orig,
                # `/@snap_rw_2` still has all 365 files from `/@snap_rw` before Checkpoint 4 deletions!
                "/@snap_rw_2/hero.bin": hero_snap_rw,
                "/@snap_rw_2/added_on_snap2.bin": inl_bulk,
                "/@snap_rw_2/bulk/item_0150.bin": hero_orig,
            },
            absent_paths=[
                "/bulk/item_0000.bin",
                "/bulk/item_0219.bin",
                "/@snap_rw/bulk/item_0090.bin",
                "/@snap_rw/bulk/item_0329.bin",
                "/@snap_ro/added_on_root.bin",
                "/@snap_rw_2/added_on_snap_rw.bin",
            ],
        )

        # Checkpoint 5: Delete ALL remaining files in `/@snap_rw/bulk` + `rmdir /@snap_rw/bulk` to collapse `/@snap_rw` back to level 0!
        cp5_ops = []
        for i in range(0, 90):
            cp5_ops.append(f"unlink\t/@snap_rw/bulk\titem_{i:04d}.bin")
        for i in range(330, 365):
            cp5_ops.append(f"unlink\t/@snap_rw/bulk\titem_{i:04d}.bin")
        cp5_ops.append("rmdir\t/@snap_rw\tbulk")
        cp5_ops.append("commit")

        self.run_tx_script(img, cp5_ops, compress="zstd")
        self.verify_all_oracles(
            img,
            expected_files={
                "/hero.bin": hero_root_mod,
                "/@snap_ro/hero.bin": hero_orig,
                "/@snap_ro/bulk/item_0000.bin": hero_orig,
                "/@snap_rw/hero.bin": hero_snap_rw,
                "/@snap_rw_2/bulk/item_0000.bin": hero_orig,
            },
            absent_paths=["/@snap_rw/bulk"],
        )

    def test_05_multilevel_365_files_snapshots_16k_default_and_4k_deep_trees(self) -> None:
        # 1. Default 16 KiB nodesize (`FS_TREE` `level >= 1` with 365 files)
        self._run_multilevel_snapshot_matrix("p3_snap_16k.img", [], min_expected_level=1)
        # 2. 4 KiB nodesize (`FS_TREE` `level >= 2` 3-tier B-tree with 365 files!)
        self._run_multilevel_snapshot_matrix("p3_snap_4k.img", ["-n", "4096"], min_expected_level=2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
