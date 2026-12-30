#!/usr/bin/env python3
"""Phase 2 Verification Suite: Clean-Room Pure-Lexell Btrfs Crash-Safe CoW Write Engine.

Exercises `lexell/lexkernel/userspace/btrfs/` (`btrfs_fmt.lxl`, `btrfs_dev.lxl`,
`btrfs_cache.lxl`, `btrfs_tree.lxl`, `btrfs_write.lxl`, `btrfs_read.lxl`, `btrfs_read_cli.lxl`)
compiled natively with `lxlc -O` (and verified with `lxlc --borrow-report` == 0 warnings)
under `LXL_CHECK=1` (zero memory leaks on every CLI invocation).

Every committed mutated image is verified against ALL THREE independent oracles:
  1. `/usr/bin/btrfs check --readonly <img_path>` (`returncode == 0`, zero errors)
  2. `/usr/bin/btrfs restore -S -s -m -x <img_path> <restore_dir>` (`returncode == 0`,
     exact byte-for-byte file SHA-256, symlink targets, permission modes, and xattrs)
  3. Fresh `BtrfsFs` remount (`btrfs_read_cli audit <img_path>`) under `LXL_CHECK=1`.

Test Suites:
  1. Full POSIX lifecycle, middle-of-extent CoW slicing (`EXTENT_ITEM.refs == 2` -> `0`),
     inline->regular promotion, `truncate`, `fallocate` (`PREALLOC` + `PUNCH_HOLE`),
     `mkdir`/`rmdir` (`ENOTEMPTY`), immediate & open-unlinked pinned-FD deferred `unlink`,
     cross-dir & same-dir multi-hardlinks + hash-colliding `DIR_ITEM`/`XATTR_ITEM` buckets,
     `symlink`, `rename` (replace, dir replace, `RENAME_NOREPLACE`, `RENAME_EXCHANGE`, cycle `EINVAL`),
     `chmod`/`chown`/`utimens`, `setxattr`/`removexattr`, and `mknod` (`S_IFIFO` / `S_IFSOCK`).
  2. Multi-level B-tree splits & shrinks: 400 files (`FS_TREE` & `EXTENT_TREE` `level >= 1`)
     -> commit & `btrfs check` -> delete 380 files (empty-leaf pruning & separator updates)
     -> commit & `btrfs check` (plus `-n 4096` deep multi-level split & full collapse to `level == 0`).
  3. Write compression (`NONE`, `ZSTD`, `ZLIB`): compressible + incompressible random files,
     on-disk space savings (`bytesUsed`), automatic `INCOMPAT_COMPRESS_ZSTD` flag, `btrfs check` & `restore`.
  4. Dynamic `DATA` chunk growth: `24 MiB` of random incompressible data onto a fresh `128 MiB`
     `mkfs.btrfs` image (whose initial `DATA` chunk is only `8 MiB`) -> `btrfs check` & `restore`.
  5. All 4 checksums (`crc32c`, `xxhash`, `sha256`, `blake2`), `-O ^block-group-tree,^no-holes`
     & `-O ^skinny-metadata`, `RO` subvolume `ReadOnly` (`EROFS`) + cross-subvol `CrossDev` (`EXDEV`),
     and mid-tx `abortTransaction()` crash-safe rollback durability.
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


def _make_crc32c_table() -> list[int]:
    tab = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = ((c >> 1) ^ 0x82F63B78) if (c & 1) else (c >> 1)
        tab.append(c)
    return tab


_CRC32C_TAB = _make_crc32c_table()


def btrfs_name_hash(name: bytes) -> int:
    c = 0xFFFFFFFE
    for b in name:
        c = _CRC32C_TAB[(c ^ b) & 0xFF] ^ (c >> 8)
    return c & 0xFFFFFFFF


def find_colliding_names(prefix: bytes) -> tuple[str, str]:
    seen: dict[int, bytes] = {}
    idx = 0
    while True:
        cand = prefix + f"{idx:05x}".encode("ascii")
        h = btrfs_name_hash(cand)
        if h in seen and seen[h] != cand:
            return seen[h].decode("ascii"), cand.decode("ascii")
        seen[h] = cand
        idx += 1


class TestBtrfsPhase2Write(unittest.TestCase):
    work_dir_obj: tempfile.TemporaryDirectory[str]
    work_dir: Path
    cli_bin: Path

    @classmethod
    def setUpClass(cls) -> None:
        if not LXLC_BIN.exists():
            raise RuntimeError(f"Missing Lexell compiler at {LXLC_BIN}")
        if not Path(MKFS_BTRFS).exists() or not Path(BTRFS_BIN).exists():
            raise RuntimeError("Missing /usr/bin/mkfs.btrfs or /usr/bin/btrfs")

        cls.work_dir_obj = tempfile.TemporaryDirectory(prefix="lexell_btrfs_p2_")
        cls.work_dir = Path(cls.work_dir_obj.name)
        cls.cli_bin = cls.work_dir / "btrfs_read_cli"

        # 1. Enforce zero borrow-checker warnings across all Phase 1 + Phase 2 modules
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
            timeout=180,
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
        root_dir: Path | None = None,
    ) -> Path:
        img_path = self.work_dir / name
        with open(img_path, "wb") as f:
            f.truncate(size_bytes)
        cmd = [MKFS_BTRFS, "-q"]
        if root_dir is not None:
            cmd.extend(["-r", str(root_dir)])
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
            timeout=60,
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
        expected_symlinks: dict[str, str] | None = None,
        expected_modes: dict[str, int] | None = None,
        expected_xattrs: dict[str, dict[str, bytes]] | None = None,
        require_restore_rc_zero: bool = True,
    ) -> dict:
        # Oracle 1: `btrfs check --readonly`
        self.assert_btrfs_check_clean(img_path)

        # Oracle 2: `btrfs restore -S -s -m -x`
        restore_dir = self.work_dir / f"restore_{img_path.stem}_{random.getrandbits(32):08x}"
        restore_dir.mkdir(parents=True, exist_ok=True)
        rst = subprocess.run(
            [BTRFS_BIN, "restore", "-S", "-s", "-m", "-x", str(img_path), str(restore_dir)],
            capture_output=True,
            text=True,
            timeout=90,
        )
        if require_restore_rc_zero:
            self.assertEqual(
                rst.returncode,
                0,
                f"btrfs restore failed on {img_path.name} (rc={rst.returncode}):\n"
                f"STDOUT:\n{rst.stdout}\nSTDERR:\n{rst.stderr}",
            )

        # Oracle 3: Fresh `BtrfsFs` remount `audit` under `LXL_CHECK=1`
        audit = self.run_cli("audit", str(img_path), "11")
        self.assertTrue(audit.get("ok"), f"Fresh remount audit failed: {audit}")
        by_path = {item["path"]: item for item in audit["items"]}

        if expected_files:
            for rel_path, raw_bytes in expected_files.items():
                exp_sha = sha256_hex(raw_bytes)
                # Check restored file on host FS
                host_file = restore_dir / rel_path.lstrip("/")
                self.assertTrue(host_file.exists(), f"Restored file missing: {rel_path}")
                got_host = host_file.read_bytes()
                self.assertEqual(len(got_host), len(raw_bytes), f"Restored size mismatch on {rel_path}")
                self.assertEqual(sha256_hex(got_host), exp_sha, f"Restored SHA-256 mismatch on {rel_path}")
                # Check fresh BtrfsFs remount audit
                self.assertIn(rel_path, by_path, f"Remount audit missing {rel_path}")
                item = by_path[rel_path]
                self.assertEqual(item["kind"], "file")
                self.assertEqual(item["stat"]["size"], len(raw_bytes))
                self.assertEqual(item["sha256"], exp_sha)

        if expected_symlinks:
            for rel_path, exp_target in expected_symlinks.items():
                host_lnk = restore_dir / rel_path.lstrip("/")
                self.assertTrue(host_lnk.is_symlink(), f"Restored symlink missing: {rel_path}")
                self.assertEqual(os.readlink(host_lnk), exp_target)
                self.assertIn(rel_path, by_path)
                self.assertEqual(by_path[rel_path]["kind"], "symlink")
                self.assertEqual(by_path[rel_path]["target"], exp_target)

        if expected_modes:
            for rel_path, exp_perm in expected_modes.items():
                host_p = restore_dir / rel_path.lstrip("/")
                self.assertEqual(os.lstat(host_p).st_mode & 0o777, exp_perm, f"Restored mode mismatch on {rel_path}")
                self.assertEqual(by_path[rel_path]["stat"]["mode"] & 0o777, exp_perm)

        if expected_xattrs:
            for rel_path, xmap in expected_xattrs.items():
                host_p = restore_dir / rel_path.lstrip("/")
                audit_x = by_path[rel_path]["xattrs"]
                for k, v in xmap.items():
                    got_xv = os.getxattr(host_p, k.encode("utf-8"), follow_symlinks=False)
                    self.assertEqual(got_xv, v, f"Restored xattr {k} mismatch on {rel_path}")
                    self.assertEqual(audit_x.get(k), v.hex(), f"Audit xattr {k} mismatch on {rel_path}")

        return by_path

    # ---------------------------------------------------------------- Suite 1: Full POSIX Lifecycle & Extent Slicing

    def test_01_full_posix_lifecycle_slicing_and_deferred_unlink(self) -> None:
        img = self.make_fresh_image("p2_lifecycle.img")
        rng = random.Random(20261230)

        # Prepare test payloads on host
        d12k_init = bytes(rng.getrandbits(8) for _ in range(12288))
        d4k_mid = bytes(rng.getrandbits(8) for _ in range(4096))
        d12k_sliced = d12k_init[:4096] + d4k_mid + d12k_init[8192:]
        d12k_full_replace = bytes(rng.getrandbits(8) for _ in range(12288))

        p_12k_init = self.work_dir / "d12k_init.bin"
        p_4k_mid = self.work_dir / "d4k_mid.bin"
        p_12k_rep = self.work_dir / "d12k_rep.bin"
        p_12k_init.write_bytes(d12k_init)
        p_4k_mid.write_bytes(d4k_mid)
        p_12k_rep.write_bytes(d12k_full_replace)

        # Phase 1A: Middle-of-extent CoW slicing check (`EXTENT_ITEM 12288` -> `refs 2`, `count 2`)
        self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\textents\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"create\t/extents\tslice.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfslice",
                f"write-host-file\t@fslice\t0\t{p_12k_init}",
                "commit",
                f"write-host-file\t@fslice\t4096\t{p_4k_mid}",
                f"check-sha256\t@fslice\t12288\t{sha256_hex(d12k_sliced)}",
                "commit",
            ],
        )
        self.verify_all_oracles(img, expected_files={"/extents/slice.bin": d12k_sliced})

        # Verify `EXTENT_ITEM 12288` has `refs 2` and `count 2` in `EXTENT_TREE`!
        dt_split = subprocess.run(
            [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "extent", str(img)],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        m_12k = re.search(
            r"key \((\d+) EXTENT_ITEM 12288\).*?\n\s*refs (\d+) gen \d+ flags DATA\n\s*\(178 [0-9a-fx]+\) extent data backref [^\n]*count (\d+)",
            dt_split,
        )
        self.assertIsNotNone(m_12k, f"Expected 12288 EXTENT_ITEM in dump-tree:\n{dt_split}")
        orig_12k_bytenr = m_12k.group(1)
        self.assertEqual(int(m_12k.group(2)), 2, "Sliced left+right extent must have EXTENT_ITEM.refs == 2")
        self.assertEqual(int(m_12k.group(3)), 2, "Sliced left+right extent must merge into EXTENT_DATA_REF.count == 2")

        # Phase 1B: Full overwrite of `/extents/slice.bin` must drop old 12288 extent to `refs == 0` and free it!
        self.run_tx_script(
            img,
            [
                f"write-host-file\t/extents/slice.bin\t0\t{p_12k_rep}",
                "commit",
            ],
        )
        self.verify_all_oracles(img, expected_files={"/extents/slice.bin": d12k_full_replace})
        dt_freed = subprocess.run(
            [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "extent", str(img)],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        self.assertNotIn(
            f"({orig_12k_bytenr} EXTENT_ITEM 12288)",
            dt_freed,
            f"Old 12 KiB extent {orig_12k_bytenr} should have been freed when both slices were overwritten!",
        )

        # Phase 1C: Full POSIX operations matrix in multi-op transactions
        col_f1, col_f2 = find_colliding_names(b"hcol_")
        col_x1_s, col_x2_s = find_colliding_names(b"user.xc_")

        # Inline RMW + inline->regular promotion payloads
        inl_a = b"Hello pure-Lexell Btrfs CoW!"
        inl_b = inl_a[:6] + b"CRASH-SAFE-" + inl_a[17:]
        prom_tail = b"PROMOTED_PAST_INLINE_LIMIT!" * 20
        promoted_expected = inl_b + b"\x00" * (5000 - len(inl_b)) + prom_tail

        # Unaligned multi-page RMW + truncate shrink to 7777 + sparse extend to 12000
        base_16k = bytes((i * 13 + 5) & 0xFF for i in range(16384))
        patch_5k = bytes((i * 29 + 11) & 0xFF for i in range(5000))
        p_base16k = self.work_dir / "base16k.bin"
        p_patch5k = self.work_dir / "patch5k.bin"
        p_base16k.write_bytes(base_16k)
        p_patch5k.write_bytes(patch_5k)
        after_rmw = bytearray(base_16k)
        after_rmw[2000:7000] = patch_5k
        trunc_expected = bytes(after_rmw[:7777]) + b"\x00" * (12000 - 7777)

        # Fallocate prealloc + partial write + aligned & unaligned PUNCH_HOLE
        falloc_buf = bytearray(24576)
        falloc_mid = bytes((i * 7 + 3) & 0xFF for i in range(12288))
        p_fmid = self.work_dir / "fmid.bin"
        p_fmid.write_bytes(falloc_mid)
        falloc_buf[4096:16384] = falloc_mid
        # Punch aligned [8192..12288) and unaligned [4500..5000)
        falloc_buf[8192:12288] = b"\x00" * 4096
        falloc_buf[4500:5000] = b"\x00" * 500
        falloc_expected = bytes(falloc_buf)

        open_unlinked_init = b"OPEN_UNLINKED_INIT_" * 300
        open_unlinked_more = b"_APPENDED_WHILE_UNLINKED!"
        open_unlinked_full = open_unlinked_init + open_unlinked_more
        p_open_init = self.work_dir / "open_init.bin"
        p_open_init.write_bytes(open_unlinked_init)

        hard_payload = b"SHARED_HARDLINK_CONTENT_1234567890" * 40
        p_hard = self.work_dir / "hard.bin"
        p_hard.write_bytes(hard_payload)

        self.run_tx_script(
            img,
            [
                # 1. Empty + inline RMW + inline->regular promotion
                f"create\t/\tempty.txt\t{0o600}\t{HOST_UID}\t{HOST_GID}\t1",
                f"create\t/\tinline.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfinl",
                f"expect-err\tExists\tcreate\t/\tinline.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                # Non-excl create returns existing file without error
                f"create\t/\tinline.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t0",
                f"write-hex\t@finl\t0\t{inl_a.hex()}",
                f"write-hex\t@finl\t6\t{b'CRASH-SAFE-'.hex()}",
                f"check-sha256\t@finl\t{len(inl_b)}\t{sha256_hex(inl_b)}",
                f"create\t/\tpromoted.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfprom",
                f"write-hex\t@fprom\t0\t{inl_b.hex()}",
                f"write-hex\t@fprom\t5000\t{prom_tail.hex()}",
                f"check-sha256\t@fprom\t{len(promoted_expected)}\t{sha256_hex(promoted_expected)}",
                # 2. Unaligned multi-page RMW + truncate shrink & sparse extend
                f"create\t/\ttrunc.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tftr",
                f"write-host-file\t@ftr\t0\t{p_base16k}",
                f"write-host-file\t@ftr\t2000\t{p_patch5k}",
                "truncate\t@ftr\t7777",
                "truncate\t@ftr\t12000",
                f"check-sha256\t@ftr\t12000\t{sha256_hex(trunc_expected)}",
                # 3. Fallocate: prealloc (0), KEEP_SIZE (1), write into prealloc, PUNCH_HOLE (3)
                f"create\t/\tfalloc.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tffal",
                "fallocate\t@ffal\t0\t0\t24576",
                "fallocate\t@ffal\t1\t24576\t8192",
                "check-stat\t@ffal\tsize\t24576",
                f"write-host-file\t@ffal\t4096\t{p_fmid}",
                "fallocate\t@ffal\t3\t8192\t4096",
                "fallocate\t@ffal\t3\t4500\t500",
                f"check-sha256\t@ffal\t24576\t{sha256_hex(falloc_expected)}",
                # 4. mkdir / rmdir (ENOTEMPTY -> empty -> rmdir)
                f"mkdir\t/\twork\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdwork",
                f"mkdir\t@dwork\tsub_rm\t{0o750}\t{HOST_UID}\t{HOST_GID}\tdsubrm",
                f"create\t@dsubrm\tblocker.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                "expect-err\tNotEmpty\trmdir\t@dwork\tsub_rm",
                "unlink\t@dsubrm\tblocker.txt",
                "rmdir\t@dwork\tsub_rm",
                # 5. Open-unlinked POSIX deferred deletion
                f"create\t@dwork\tephemeral.bin\t{0o600}\t{HOST_UID}\t{HOST_GID}\t1\tfopen",
                f"write-host-file\t@fopen\t0\t{p_open_init}",
                "pin-fd\t@fopen",
                "unlink\t@dwork\tephemeral.bin",
                "expect-err\tNotFound\tlookup\t/work/ephemeral.bin\t1\tmissing",
                "check-stat\t@fopen\tnlink\t0",
                f"write-hex\t@fopen\t{len(open_unlinked_init)}\t{open_unlinked_more.hex()}",
                f"check-sha256\t@fopen\t{len(open_unlinked_full)}\t{sha256_hex(open_unlinked_full)}",
                "unpin-fd\t@fopen",
                # 6. Hardlinks: cross-dir + TWO same-dir hardlinks (`nlink == 4` -> unlink one -> `nlink == 3`)
                f"mkdir\t/\tlinks\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdlinks",
                f"create\t@dlinks\torig.dat\t{0o640}\t{HOST_UID}\t{HOST_GID}\t1\tfhard",
                f"write-host-file\t@fhard\t0\t{p_hard}",
                "link\t@fhard\t@dlinks\tsame_dir_1.dat",
                "link\t@fhard\t@dlinks\tsame_dir_2.dat",
                "link\t@fhard\t@dwork\tcross_dir.dat",
                "check-stat\t@fhard\tnlink\t4",
                "unlink\t@dlinks\tsame_dir_1.dat",
                "check-stat\t@fhard\tnlink\t3",
                "expect-err\tNotPermitted\tlink\t@dlinks\t/\tillegal_dir_link",
                # 7. Hash-colliding DIR_ITEM filenames: create both, unlink first, keep second!
                f"create\t@dwork\t{col_f1}\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfc1",
                f"create\t@dwork\t{col_f2}\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfc2",
                f"write-hex\t@fc1\t0\t{b'COLLIDE_ONE'.hex()}",
                f"write-hex\t@fc2\t0\t{b'COLLIDE_TWO'.hex()}",
                f"unlink\t@dwork\t{col_f1}",
                # 8. Symlinks
                f"symlink\t@dwork\trel.lnk\t../inline.txt\t{HOST_UID}\t{HOST_GID}",
                # 9. Rename matrix: move, overwrite file, overwrite empty dir, NOREPLACE, EXCHANGE, cycle EINVAL
                f"mkdir\t/\tren\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdren",
                f"create\t@dren\ta.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfra",
                f"write-hex\t@fra\t0\t{b'ALPHA'.hex()}",
                f"create\t@dren\tb.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfrb",
                f"write-hex\t@frb\t0\t{b'BRAVO'.hex()}",
                "expect-err\tExists\trename\t@dren\ta.txt\t@dren\tb.txt\t1",
                # RENAME_EXCHANGE (2): swap a.txt and b.txt
                "rename\t@dren\ta.txt\t@dren\tb.txt\t2",
                # Overwrite file: create c.txt and replace b.txt (which now holds ALPHA)
                f"create\t@dren\tc.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfrc",
                f"write-hex\t@frc\t0\t{b'CHARLIE'.hex()}",
                "rename\t@dren\tc.txt\t@dren\tb.txt\t0",
                # Directory rename + overwrite empty dir + cycle rejection
                f"mkdir\t@dren\ttree_top\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdtop",
                f"mkdir\t@dtop\tmid\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdmid",
                "expect-err\tInvalidArg\trename\t@dren\ttree_top\t@dmid\tinto_self\t0",
                f"mkdir\t@dren\tdst_empty_dir\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                "rename\t@dren\ttree_top\t@dren\tdst_empty_dir\t0",
                # 10. chmod, chown, utimens, xattrs (including hash-colliding xattrs), mknod FIFO & socket
                f"chmod\t@finl\t{0o751}",
                f"chown\t@finl\t{HOST_UID}\t{HOST_GID}",
                "utimens\t@finl\t1711111111\t123000\t1722222222\t456000\t1\t1",
                "check-stat\t@finl\tatimeSec\t1711111111",
                "check-stat\t@finl\tmtimeSec\t1722222222",
                f"setxattr-hex\t@finl\tuser.alpha\t{b'one'.hex()}\t1",
                f"expect-err\tExists\tsetxattr-hex\t@finl\tuser.alpha\t{b'two'.hex()}\t1",
                f"setxattr-hex\t@finl\tuser.alpha\t{b'updated'.hex()}\t2",
                f"expect-err\tNoData\tsetxattr-hex\t@finl\tuser.missing\t{b'x'.hex()}\t2",
                f"setxattr-hex\t@finl\t{col_x1_s}\t{b'xcol1'.hex()}\t0",
                f"setxattr-hex\t@finl\t{col_x2_s}\t{b'xcol2'.hex()}\t0",
                f"setxattr-hex\t@finl\tuser.temp\t{b'gone'.hex()}\t0",
                "removexattr\t@finl\tuser.temp",
                "expect-err\tNoData\tremovexattr\t@finl\tuser.temp",
                f"mknod\t@dwork\tpipe.fifo\t{0o010640}\t0\t{HOST_UID}\t{HOST_GID}\tffifo",
                f"mknod\t@dwork\tipc.sock\t{0o140755}\t0\t{HOST_UID}\t{HOST_GID}\tfsock",
                f"check-stat\t@ffifo\tmode\t{0o010640}",
                f"check-stat\t@fsock\tmode\t{0o140755}",
                "sync",
            ],
        )

        by_path = self.verify_all_oracles(
            img,
            expected_files={
                "/extents/slice.bin": d12k_full_replace,
                "/empty.txt": b"",
                "/inline.txt": inl_b,
                "/promoted.bin": promoted_expected,
                "/trunc.bin": trunc_expected,
                "/falloc.bin": falloc_expected,
                "/links/orig.dat": hard_payload,
                "/links/same_dir_2.dat": hard_payload,
                "/work/cross_dir.dat": hard_payload,
                f"/work/{col_f2}": b"COLLIDE_TWO",
                "/ren/a.txt": b"BRAVO",
                "/ren/b.txt": b"CHARLIE",
            },
            expected_symlinks={
                "/work/rel.lnk": "../inline.txt",
            },
            expected_modes={
                "/empty.txt": 0o600,
                "/inline.txt": 0o751,
                "/links/orig.dat": 0o640,
            },
            expected_xattrs={
                "/inline.txt": {
                    "user.alpha": b"updated",
                    col_x1_s: b"xcol1",
                    col_x2_s: b"xcol2",
                }
            },
        )
        self.assertNotIn("/work/ephemeral.bin", by_path)
        self.assertNotIn(f"/work/{col_f1}", by_path)
        self.assertEqual(by_path["/links/orig.dat"]["stat"]["nlink"], 3)
        self.assertEqual(by_path["/work/pipe.fifo"]["kind"], "special")
        self.assertEqual(by_path["/work/ipc.sock"]["kind"], "special")

    # ---------------------------------------------------------------- Suite 2: Multi-Level B-Tree Splits & Shrinks

    def test_02_multilevel_btree_splits_and_shrinks(self) -> None:
        # 2A: Standard 16 KiB nodesize: 400 files * 4096 B -> FS_TREE & EXTENT_TREE split to level >= 1,
        #     then delete 380 files -> empty-leaf pruning & parent separator updates!
        img = self.make_fresh_image("p2_splits_16k.img")
        res_grow = self.run_tx_script(
            img,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\tmany\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdmany",
                "bulk-create-files\t@dmany\titem_\t0\t400\t4096",
                "commit",
            ],
        )
        self.assertGreaterEqual(res_grow["fsTreeLevel"], 1, "400 files must split FS_TREE to level >= 1")
        self.assertGreaterEqual(res_grow["extentTreeLevel"], 1, "400 4KiB extents must split EXTENT_TREE to level >= 1")
        self.assert_btrfs_check_clean(img)

        # Delete 380 of the 400 files (`item_0 .. item_379`), keeping `item_380 .. item_399`
        self.run_tx_script(
            img,
            [
                "bulk-unlink-files\t/many\titem_\t0\t380",
                "commit",
            ],
        )

        expected_survivors: dict[str, bytes] = {}
        for idx in range(380, 400):
            expected_survivors[f"/many/item_{idx}"] = bytes(((idx * 31) + (b * 17) + 7) & 0xFF for b in range(4096))

        by_path = self.verify_all_oracles(img, expected_files=expected_survivors)
        self.assertNotIn("/many/item_0", by_path)
        self.assertNotIn("/many/item_379", by_path)

        # 2B: 4 KiB nodesize (`-n 4096`): 340 files (700 B inline each -> >130 leaves > 121 keyptrs/node)
        #     force level >= 2 internal node splits, then deleting all 340 files + rmdir collapses FS_TREE back to level 0!
        img_4k = self.make_fresh_image("p2_splits_4k.img", extra_mkfs_args=["-n", "4096"])
        res_4k_grow = self.run_tx_script(
            img_4k,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"mkdir\t/\tdeep\t{0o755}\t{HOST_UID}\t{HOST_GID}\tddeep",
                "bulk-create-files\t@ddeep\tf_\t0\t340\t700",
                "commit",
            ],
        )
        self.assertGreaterEqual(res_4k_grow["fsTreeLevel"], 2, "340 700B inline files at -n 4096 must split FS_TREE to level >= 2")
        self.assert_btrfs_check_clean(img_4k)

        res_4k_shrink = self.run_tx_script(
            img_4k,
            [
                "bulk-unlink-files\t/deep\tf_\t0\t340",
                "rmdir\t/\tdeep",
                "commit",
            ],
        )
        self.assertEqual(res_4k_shrink["fsTreeLevel"], 0, "Emptying FS_TREE must collapse single-child root back to level 0")
        self.verify_all_oracles(img_4k, expected_files={})

    # ---------------------------------------------------------------- Suite 3: Write Compression (NONE, ZSTD, ZLIB)

    def test_03_write_compression_none_zstd_zlib(self) -> None:
        rng = random.Random(987654)
        compressible_big = (
            b'{"service":"lexbtrfsd","engine":"clean-room-cow","status":"healthy","metrics":[1,2,3,4,5,6,7,8]}\n'
            * 2800
        )  # ~271 KiB highly compressible (> 2 x 128 KiB compressed extents!)
        compressible_inl = b"INLINE_COMPRESSIBLE_HEADER_" * 30  # 810 B inline compressible
        incompressible_rnd = bytes(rng.getrandbits(8) for _ in range(73728))  # 72 KiB random -> fallback to NONE!

        p_cbig = self.work_dir / "comp_big.txt"
        p_cinl = self.work_dir / "comp_inl.txt"
        p_rnd = self.work_dir / "incomp_rnd.bin"
        p_cbig.write_bytes(compressible_big)
        p_cinl.write_bytes(compressible_inl)
        p_rnd.write_bytes(incompressible_rnd)

        used_by_mode: dict[str, int] = {}
        incompat_by_mode: dict[str, int] = {}

        for mode in ("none", "zstd", "zlib"):
            img = self.make_fresh_image(f"p2_comp_{mode}.img")
            res = self.run_tx_script(
                img,
                [
                    f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                    f"mkdir\t/\tdata\t{0o755}\t{HOST_UID}\t{HOST_GID}\tddata",
                    f"create\t@ddata\tbig.json\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfbig",
                    f"write-host-file\t@fbig\t0\t{p_cbig}",
                    f"create\t@ddata\tinl.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfinl",
                    f"write-host-file\t@finl\t0\t{p_cinl}",
                    f"create\t@ddata\trandom.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfrnd",
                    f"write-host-file\t@frnd\t0\t{p_rnd}",
                    "commit",
                ],
                compress=mode,
            )
            used_by_mode[mode] = res["bytesUsed"]
            incompat_by_mode[mode] = res["incompatFlags"]

            self.verify_all_oracles(
                img,
                expected_files={
                    "/data/big.json": compressible_big,
                    "/data/inl.txt": compressible_inl,
                    "/data/random.bin": incompressible_rnd,
                },
            )

            if mode == "zstd":
                dt_fs = subprocess.run(
                    [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "fs", str(img)],
                    capture_output=True,
                    text=True,
                    check=True,
                ).stdout
                self.assertIn("extent compression 3 (zstd)", dt_fs)
                self.assertIn("extent compression 0 (none)", dt_fs)  # incompressible random.bin fallback!
            elif mode == "zlib":
                dt_fs = subprocess.run(
                    [BTRFS_BIN, "inspect-internal", "dump-tree", "-t", "fs", str(img)],
                    capture_output=True,
                    text=True,
                    check=True,
                ).stdout
                self.assertIn("extent compression 1 (zlib)", dt_fs)
                self.assertIn("extent compression 0 (none)", dt_fs)  # incompressible random.bin fallback!

        # Verify substantial on-disk block savings (ZSTD saves >100 KiB / ~40%, ZLIB saves >200 KiB)
        self.assertLess(
            used_by_mode["zstd"],
            used_by_mode["none"] - 96_000,
            f"ZSTD failed to save disk blocks: {used_by_mode}",
        )
        self.assertLess(
            used_by_mode["zlib"],
            used_by_mode["none"] - 180_000,
            f"ZLIB failed to save disk blocks: {used_by_mode}",
        )
        # Verify BTRFS_FEATURE_INCOMPAT_COMPRESS_ZSTD (0x10) was automatically set on ZSTD image
        self.assertNotEqual(incompat_by_mode["zstd"] & 0x10, 0, "ZSTD writes must set INCOMPAT_COMPRESS_ZSTD (0x10)")

    # ---------------------------------------------------------------- Suite 4: Dynamic DATA Chunk Growth (24 MiB)

    def test_04_dynamic_data_chunk_growth_24mib(self) -> None:
        # Fresh 128 MiB mkfs.btrfs image has only an 8 MiB initial DATA chunk;
        # writing 24 MiB (3 x 8 MiB) of incompressible random data forces dynamic DATA chunk allocation!
        img = self.make_fresh_image("p2_chunk_grow_24m.img")
        blobs: dict[str, bytes] = {}
        script = [
            f"chown\t/\t{HOST_UID}\t{HOST_GID}",
            f"mkdir\t/\tchunks\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdch",
        ]
        for idx in range(3):
            raw = os.urandom(8 * 1024 * 1024)
            host_p = self.work_dir / f"blob8m_{idx}.bin"
            host_p.write_bytes(raw)
            rel = f"/chunks/blob_{idx}.bin"
            blobs[rel] = raw
            script.append(f"create\t@dch\tblob_{idx}.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfb{idx}")
            script.append(f"write-host-file\t@fb{idx}\t0\t{host_p}")

        script.append("commit")
        res = self.run_tx_script(img, script)
        self.assertGreaterEqual(res["bytesUsed"], 24 * 1024 * 1024)
        self.verify_all_oracles(img, expected_files=blobs)

    # ---------------------------------------------------------------- Suite 5: All 4 Checksums, Flags, RO Subvol & Abort

    def test_05_all_four_checksums_flags_ro_subvol_and_abort(self) -> None:
        payload_reg = os.urandom(20480)
        payload_mid = os.urandom(4096)
        payload_final = payload_reg[:8192] + payload_mid + payload_reg[12288:]
        p_reg = self.work_dir / "csum_reg.bin"
        p_mid = self.work_dir / "csum_mid.bin"
        p_reg.write_bytes(payload_reg)
        p_mid.write_bytes(payload_mid)

        # 5A: All 4 Btrfs checksums (`crc32c`, `xxhash`, `sha256`, `blake2`)
        for csum_name, expected_type in (("crc32c", 0), ("xxhash", 1), ("sha256", 2), ("blake2", 3)):
            img = self.make_fresh_image(f"p2_csum_{csum_name}.img", extra_mkfs_args=["--csum", csum_name])
            self.run_tx_script(
                img,
                [
                    f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                    f"mkdir\t/\tcs\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdcs",
                    f"create\t@dcs\tdata.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfcs",
                    f"write-host-file\t@fcs\t0\t{p_reg}",
                    "commit",
                    f"write-host-file\t@fcs\t8192\t{p_mid}",
                    f"symlink\t@dcs\tdata.lnk\tdata.bin\t{HOST_UID}\t{HOST_GID}",
                    f"setxattr-hex\t@fcs\tuser.csum\t{csum_name.encode('ascii').hex()}\t1",
                    "commit",
                ],
                compress="zstd" if csum_name in ("xxhash", "blake2") else "none",
            )
            info = self.run_cli("info", str(img))
            self.assertEqual(info["csumType"], expected_type)
            self.verify_all_oracles(
                img,
                expected_files={"/cs/data.bin": payload_final},
                expected_symlinks={"/cs/data.lnk": "data.bin"},
                expected_xattrs={"/cs/data.bin": {"user.csum": csum_name.encode("ascii")}},
            )

        # 5B: Legacy `-O ^block-group-tree,^no-holes` AND `-O ^skinny-metadata,^block-group-tree,^no-holes`
        sparse_tail = b"SPARSE_TAIL_BLOCK!" * 50
        sparse_expected = b"\x00" * 16384 + sparse_tail + b"\x00" * (40960 - 16384 - len(sparse_tail))
        for tag, feat in (
            ("no_bgt_noholes", "^block-group-tree,^no-holes"),
            ("legacy_skinny_off", "^skinny-metadata,^block-group-tree,^no-holes"),
        ):
            img_f = self.make_fresh_image(f"p2_{tag}.img", extra_mkfs_args=["-O", feat])
            self.run_tx_script(
                img_f,
                [
                    f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                    f"mkdir\t/\tlegacy\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdleg",
                    f"create\t@dleg\tsparse.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfsp",
                    f"write-hex\t@fsp\t16384\t{sparse_tail.hex()}",
                    "truncate\t@fsp\t40960",
                    f"create\t@dleg\tpunched.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfpu",
                    f"write-host-file\t@fpu\t0\t{p_reg}",
                    "fallocate\t@fpu\t3\t4096\t8192",
                    "commit",
                ],
            )
            punched_exp = payload_reg[:4096] + b"\x00" * 8192 + payload_reg[12288:]
            self.verify_all_oracles(
                img_f,
                expected_files={
                    "/legacy/sparse.bin": sparse_expected,
                    "/legacy/punched.bin": punched_exp,
                },
            )

        # 5C: RO subvolume `ReadOnly` (`EROFS`) & cross-subvolume `CrossDev` (`EXDEV`) enforcement
        src_root = self.work_dir / "subvol_seed"
        (src_root / "sub_rw").mkdir(parents=True, exist_ok=True)
        (src_root / "sub_ro").mkdir(parents=True, exist_ok=True)
        (src_root / "sub_ro" / "frozen.txt").write_bytes(b"IMMUTABLE_RO_SUBVOL")
        img_sv = self.make_fresh_image(
            "p2_subvols.img",
            extra_mkfs_args=["--subvol", "rw:sub_rw", "--subvol", "ro:sub_ro"],
            root_dir=src_root,
        )
        self.run_tx_script(
            img_sv,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"chown\t/sub_rw\t{HOST_UID}\t{HOST_GID}",
                # Mutations inside RO subvolume MUST fail with ReadOnly (-EROFS)
                f"expect-err\tReadOnly\tcreate\t/sub_ro\thack.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1",
                f"expect-err\tReadOnly\tmkdir\t/sub_ro\thackdir\t{0o755}\t{HOST_UID}\t{HOST_GID}",
                f"expect-err\tReadOnly\twrite-hex\t/sub_ro/frozen.txt\t0\t4142",
                "expect-err\tReadOnly\tunlink\t/sub_ro\tfrozen.txt",
                f"expect-err\tReadOnly\tchmod\t/sub_ro/frozen.txt\t{0o777}",
                "expect-err\tReadOnly\tsetxattr-hex\t/sub_ro/frozen.txt\tuser.no\t41\t0",
                # Mutations inside RW subvolume succeed
                f"create\t/sub_rw\twritable.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfsv",
                f"write-hex\t@fsv\t0\t{b'WRITTEN_IN_SUBVOL_RW'.hex()}",
                f"create\t/\troot_file.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfroot",
                f"write-hex\t@froot\t0\t{b'ROOT_FS_FILE'.hex()}",
                # Cross-subvolume hardlink & rename MUST fail with CrossDev (-EXDEV)
                "expect-err\tCrossDev\tlink\t@froot\t/sub_rw\tcross_link.txt",
                "expect-err\tCrossDev\trename\t/\troot_file.txt\t/sub_rw\tmoved.txt\t0",
                "commit",
            ],
        )
        # Note: `/sub_ro` has uid=0 from mkfs.btrfs (and cannot be chowned because it's RO!), so allow restore chown non-zero
        self.verify_all_oracles(
            img_sv,
            expected_files={
                "/root_file.txt": b"ROOT_FS_FILE",
                "/sub_rw/writable.txt": b"WRITTEN_IN_SUBVOL_RW",
                "/sub_ro/frozen.txt": b"IMMUTABLE_RO_SUBVOL",
            },
            require_restore_rc_zero=False,
        )

        # 5D: Mid-transaction abort durability (crash before superblock commit leaves prior generation 100% intact!)
        img_ab = self.make_fresh_image("p2_abort.img")
        res_base = self.run_tx_script(
            img_ab,
            [
                f"chown\t/\t{HOST_UID}\t{HOST_GID}",
                f"create\t/\tkeep.bin\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfk",
                f"write-host-file\t@fk\t0\t{p_reg}",
                f"create\t/\tsurvivor.txt\t{0o644}\t{HOST_UID}\t{HOST_GID}\t1\tfs",
                f"write-hex\t@fs\t0\t{b'MUST_SURVIVE_ABORT'.hex()}",
                "commit",
            ],
        )
        committed_gen = res_base["generation"]
        self.assert_btrfs_check_clean(img_ab)

        # Mutate heavily (overwrite keep.bin, unlink survivor.txt, create new files) then ABORT before superblock write!
        res_aborted = self.run_tx_script(
            img_ab,
            [
                f"write-host-file\t/keep.bin\t0\t{p_mid}",
                "unlink\t/\tsurvivor.txt",
                f"mkdir\t/\tghost_dir\t{0o755}\t{HOST_UID}\t{HOST_GID}\tdg",
                "bulk-create-files\t@dg\tghost_\t0\t40\t4096",
                "abort",
            ],
        )
        self.assertEqual(res_aborted["generation"], committed_gen, "Aborted tx must NOT advance superblock generation")
        by_path_ab = self.verify_all_oracles(
            img_ab,
            expected_files={
                "/keep.bin": payload_reg,
                "/survivor.txt": b"MUST_SURVIVE_ABORT",
            },
        )
        self.assertNotIn("/ghost_dir", by_path_ab)


if __name__ == "__main__":
    unittest.main(verbosity=2)
