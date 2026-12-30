#!/usr/bin/env python3
"""Wave 2 Btrfs Torture, Crash-Replay & Adversarial Fuzz Gate (`test_btrfs_torture.py`).

100% clean-room Apache-2.0 verification suite exercising:
  1. `test_01_host_fsx_multiseed_and_profiles`:
     - Verifies 0 `--borrow-report` warnings and static ELF (`no PT_INTERP`, `no PT_DYNAMIC`)
       on `btrfs_fsx.lxl` and `btrfs_read_cli.lxl`.
     - Runs `btrfs_fsx engine` under `LXL_CHECK=1` (0 leaks) across 4 distinct seeds and
       `mkfs.btrfs v7.3` on-disk profiles:
         * 16K default v7.3 (`crc32c`, `zstd`, 320 ops, remount every 64)
         * 16K `xxhash` + `zlib` (260 ops, remount every 65)
         * 16K `blake2` + `-m dup` + `none` (260 ops, remount every 65)
         * 4K `nodesize` + `-O ^no-holes,^block-group-tree` + `zstd` (260 ops, remount every 65)
     - After every profile: asserts `/usr/bin/btrfs check --readonly == 0` AND
       `/usr/bin/btrfs restore -S -s -m -x` matches `--dump-manifest` 100% byte-for-byte
       across all live files and `RO`/`RW` snapshots.
  2. `test_02_kvm_live_posix_mmap_cow_fsx`:
     - Runs static `btrfs_fsx.elf posix /mnt --seed 20261230 --ops 400` inside live 2-vCPU
       QEMU/KVM via `lexkernel-run --cpus 2 --fs btrfs --fsck` (`rc == 0`, post-shutdown
       `/usr/bin/btrfs check --readonly == 0`).
  3. `test_03_deterministic_barrier_and_torn_write_crash_replay`:
     - Captures every physical block write (`tag=1`) and device flush (`tag=2` `BARRIER`) via
       `BTRFS_WRITE_LOG` across a multi-transaction CoW + snapshot + open-unlinked `ORPHAN_ITEM`
       workload.
     - Replays and verifies on clean copies of `base.btrfs`:
         * Every single `BARRIER` boundary in the journal, AND
         * 24 randomized torn / out-of-order subset permutations of writes between consecutive
           barriers.
     - On EVERY materialized crash image: asserts `/usr/bin/btrfs check --readonly == 0`,
       mounts RW under `LXL_CHECK=1` to run startup orphan purge + post-crash CoW write + commit,
       and asserts `/usr/bin/btrfs check --readonly == 0` again!
  4. `test_04_adversarial_malformed_image_fuzz_corpus`:
     - Synthesizes 18 distinct malformed/hostile Btrfs images (with recomputed outer CRC32C
       checksums so target parsers, B-tree walkers, chunk mappers, and Zstd/Zlib/LZO/inline
       decompressors are reached directly).
     - Runs `btrfs_read_cli` under `LXL_CHECK=1` on every fuzzed image, verifying 0 panics,
       0 memory leaks, bounded runtime, automatic self-healing on primary-superblock corruption
       and single-leg `DUP` metadata corruption, and clean error reporting on all unrecoverable
       corruptions.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import unittest

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(
    os.environ.get("LEXELLC")
    or os.environ.get("LXLC")
    or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc")
)
LXL_LIB = REPO_ROOT / "lexell" / "lib"
BTRFS_DIR = KERNEL_POC / "userspace" / "btrfs"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"
MKFS_BTRFS = Path("/usr/bin/mkfs.btrfs")
BTRFS_BIN = Path("/usr/bin/btrfs")

BTRFS_SUPER_OFF = 65536
BTRFS_SUPER_MIRROR1_OFF = 67108864
BTRFS_SUPER_SIZE = 4096
BTRFS_HEADER_SIZE = 101
BTRFS_ITEM_SIZE = 25
BTRFS_KEY_PTR_SIZE = 33

BTRFS_INODE_ITEM_KEY = 1
BTRFS_EXTENT_DATA_KEY = 108
BTRFS_EXTENT_CSUM_KEY = 128
BTRFS_ROOT_ITEM_KEY = 132
BTRFS_CHUNK_ITEM_KEY = 228
BTRFS_DEV_ITEM_KEY = 216

BTRFS_EXTENT_CSUM_OBJECTID = 0xFFFFFFFFFFFFFFF6


def _make_crc32c_table() -> list[int]:
    tbl: list[int] = []
    poly = 0x82F63B78
    for i in range(256):
        crc = i
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ poly
            else:
                crc >>= 1
        tbl.append(crc & 0xFFFFFFFF)
    return tbl


_CRC32C_TABLE = _make_crc32c_table()


def crc32c_bytes(data: bytes | bytearray | memoryview) -> bytes:
    crc = 0xFFFFFFFF
    tbl = _CRC32C_TABLE
    for b in data:
        crc = tbl[(crc ^ b) & 0xFF] ^ (crc >> 8)
    return struct.pack("<I", (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF)


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 180,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if check and res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def assert_static_elf(elf_path: Path) -> None:
    res = run_cmd(["readelf", "-l", str(elf_path)])
    ph = res.stdout
    if "INTERP" in ph or "DYNAMIC" in ph:
        raise RuntimeError(f"{elf_path.name} is NOT a static ELF:\n{ph}")
    if "Elf file type is EXEC" not in ph:
        raise RuntimeError(f"{elf_path.name} expected ET_EXEC static ELF:\n{ph}")


def assert_zero_borrow_warnings(lxl_src: Path, scratch_out: Path) -> None:
    res = run_cmd(
        [str(LXLC), str(lxl_src), "--borrow-report", "-L", str(LXL_LIB), "-o", str(scratch_out)],
        cwd=REPO_ROOT,
    )
    combined = (res.stdout + res.stderr).strip()
    if combined:
        raise RuntimeError(f"Borrow-report warnings on {lxl_src.name}:\n{combined}")


def assert_btrfs_check(img_path: Path, context: str) -> None:
    res = run_cmd([str(BTRFS_BIN), "check", "--readonly", str(img_path)], check=False)
    if res.returncode != 0:
        raise RuntimeError(
            f"btrfs check --readonly FAILED ({context}, rc={res.returncode}):\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )


def collect_tree_snapshot(root: Path) -> tuple[set[str], dict[str, bytes]]:
    dirs: set[str] = set()
    files: dict[str, bytes] = {}
    for cur, dirnames, filenames in os.walk(root):
        cur_p = Path(cur)
        rel_dir = cur_p.relative_to(root).as_posix()
        if rel_dir != ".":
            dirs.add(rel_dir)
        dirnames.sort()
        for fn in sorted(filenames):
            fp = cur_p / fn
            rel_f = fp.relative_to(root).as_posix()
            files[rel_f] = fp.read_bytes()
    return dirs, files


def assert_trees_identical(manifest_dir: Path, restored_dir: Path, label: str) -> int:
    exp_dirs, exp_files = collect_tree_snapshot(manifest_dir)
    got_dirs, got_files = collect_tree_snapshot(restored_dir)
    if exp_dirs != got_dirs:
        raise AssertionError(
            f"[{label}] directory tree mismatch:\n"
            f"  missing={sorted(exp_dirs - got_dirs)}\n"
            f"  unexpected={sorted(got_dirs - exp_dirs)}"
        )
    if set(exp_files.keys()) != set(got_files.keys()):
        raise AssertionError(
            f"[{label}] file set mismatch:\n"
            f"  missing={sorted(set(exp_files) - set(got_files))}\n"
            f"  unexpected={sorted(set(got_files) - set(exp_files))}"
        )
    for rel_path, exp_bytes in exp_files.items():
        got_bytes = got_files[rel_path]
        if exp_bytes != got_bytes:
            exp_h = hashlib.sha256(exp_bytes).hexdigest()
            got_h = hashlib.sha256(got_bytes).hexdigest()
            raise AssertionError(
                f"[{label}] byte mismatch on {rel_path}: "
                f"exp_len={len(exp_bytes)} ({exp_h[:16]}) != got_len={len(got_bytes)} ({got_h[:16]})"
            )
    return len(exp_files)


def parse_write_log(log_path: Path) -> list[tuple[int, int, bytes]]:
    """Parses `BTRFS_WRITE_LOG` records: `(tag, abs_offset, payload)` where tag 1=WRITE, 2=BARRIER."""
    raw = log_path.read_bytes()
    pos = 0
    n = len(raw)
    records: list[tuple[int, int, bytes]] = []
    while pos < n:
        if n - pos < 13:
            raise RuntimeError(f"Truncated write log header at byte {pos}/{n}")
        tag = raw[pos]
        abs_off, pay_len = struct.unpack_from("<QI", raw, pos + 1)
        pos += 13
        if tag not in (1, 2):
            raise RuntimeError(f"Invalid write log tag={tag} at byte {pos - 13}")
        if n - pos < pay_len:
            raise RuntimeError(f"Truncated write log payload at byte {pos}/{n} (need {pay_len})")
        payload = raw[pos : pos + pay_len]
        pos += pay_len
        records.append((tag, abs_off, payload))
    return records


# ---------------------------------------------------------------- Minimal Clean-Room Btrfs Inspector for Fuzz Surgery


class BtrfsImageInspector:
    """Clean-room binary inspector + CRC32C re-signer for targeted adversarial fuzzing."""

    def __init__(self, buf: bytearray) -> None:
        self.buf = buf
        self.nodesize = struct.unpack_from("<I", buf, BTRFS_SUPER_OFF + 0x94)[0]
        self.chunks: list[tuple[int, int, list[int]]] = []
        self._load_chunks()

    def recompute_super_crc32c(self, sb_off: int) -> None:
        csum = crc32c_bytes(memoryview(self.buf)[sb_off + 0x20 : sb_off + BTRFS_SUPER_SIZE])
        self.buf[sb_off : sb_off + 32] = csum + b"\x00" * 28

    def recompute_both_supers_crc32c(self) -> None:
        self.recompute_super_crc32c(BTRFS_SUPER_OFF)
        if len(self.buf) >= BTRFS_SUPER_MIRROR1_OFF + BTRFS_SUPER_SIZE:
            self.buf[BTRFS_SUPER_MIRROR1_OFF : BTRFS_SUPER_MIRROR1_OFF + BTRFS_SUPER_SIZE] = self.buf[
                BTRFS_SUPER_OFF : BTRFS_SUPER_OFF + BTRFS_SUPER_SIZE
            ]
            struct.pack_into("<Q", self.buf, BTRFS_SUPER_MIRROR1_OFF + 0x30, BTRFS_SUPER_MIRROR1_OFF)
            self.recompute_super_crc32c(BTRFS_SUPER_MIRROR1_OFF)

    def _parse_chunk_item(self, off: int) -> tuple[int, list[int]]:
        length = struct.unpack_from("<Q", self.buf, off)[0]
        num_stripes = struct.unpack_from("<H", self.buf, off + 44)[0]
        stripes: list[int] = []
        for i in range(num_stripes):
            st_phys = struct.unpack_from("<Q", self.buf, off + 48 + i * 32 + 8)[0]
            stripes.append(st_phys)
        return length, stripes

    def _load_chunks(self) -> None:
        sys_sz = struct.unpack_from("<I", self.buf, BTRFS_SUPER_OFF + 0xA0)[0]
        pos = BTRFS_SUPER_OFF + 0x32B
        end = pos + sys_sz
        sys_chunks: list[tuple[int, int, list[int]]] = []
        while pos < end:
            _objid, itype, k_off = struct.unpack_from("<QBQ", self.buf, pos)
            pos += 17
            if itype == BTRFS_CHUNK_ITEM_KEY:
                ns = struct.unpack_from("<H", self.buf, pos + 44)[0]
                length, stripes = self._parse_chunk_item(pos)
                sys_chunks.append((k_off, length, stripes))
                pos += 48 + ns * 32
            elif itype == BTRFS_DEV_ITEM_KEY:
                pos += 98
            else:
                break
        self.chunks = list(sys_chunks)

        chunk_root_log = struct.unpack_from("<Q", self.buf, BTRFS_SUPER_OFF + 0x58)[0]
        chunk_root_lvl = self.buf[BTRFS_SUPER_OFF + 0xC7]
        full_chunks: list[tuple[int, int, list[int]]] = []
        for (_objid, itype, k_off), pay_off, _pay_sz, _llog, _lphys in self.iter_tree_items(
            chunk_root_log, chunk_root_lvl
        ):
            if itype == BTRFS_CHUNK_ITEM_KEY:
                length, stripes = self._parse_chunk_item(pay_off)
                full_chunks.append((k_off, length, stripes))
        if full_chunks:
            self.chunks = sorted(full_chunks, key=lambda x: x[0])

    def map_logical(self, logical: int) -> list[int]:
        for start, length, stripes in self.chunks:
            if start <= logical < start + length:
                rel = logical - start
                return [s + rel for s in stripes]
        raise KeyError(f"Unmapped logical bytenr {logical:#x}")

    def recompute_node_crc32c_all_stripes(self, logical: int, canonical_phys: int | None = None) -> None:
        stripes = self.map_logical(logical)
        src_phys = canonical_phys if canonical_phys is not None else stripes[0]
        csum = crc32c_bytes(memoryview(self.buf)[src_phys + 0x20 : src_phys + self.nodesize])
        self.buf[src_phys : src_phys + 32] = csum + b"\x00" * 28
        node_bytes = bytes(self.buf[src_phys : src_phys + self.nodesize])
        for p in stripes:
            self.buf[p : p + self.nodesize] = node_bytes

    def iter_leaf_items(self, leaf_phys: int) -> list[tuple[tuple[int, int, int], int, int]]:
        nritems = struct.unpack_from("<I", self.buf, leaf_phys + 0x60)[0]
        out: list[tuple[tuple[int, int, int], int, int]] = []
        for i in range(nritems):
            ih = leaf_phys + BTRFS_HEADER_SIZE + i * BTRFS_ITEM_SIZE
            objid, itype, offset = struct.unpack_from("<QBQ", self.buf, ih)
            data_off, data_sz = struct.unpack_from("<II", self.buf, ih + 17)
            out.append(((objid, itype, offset), leaf_phys + BTRFS_HEADER_SIZE + data_off, data_sz))
        return out

    def iter_tree_items(
        self, root_logical: int, root_level: int
    ) -> list[tuple[tuple[int, int, int], int, int, int, int]]:
        node_phys = self.map_logical(root_logical)[0]
        if root_level == 0:
            return [
                (key, pay_off, pay_sz, root_logical, node_phys)
                for key, pay_off, pay_sz in self.iter_leaf_items(node_phys)
            ]
        nritems = struct.unpack_from("<I", self.buf, node_phys + 0x60)[0]
        out: list[tuple[tuple[int, int, int], int, int, int, int]] = []
        for i in range(nritems):
            kp_off = node_phys + BTRFS_HEADER_SIZE + i * BTRFS_KEY_PTR_SIZE
            child_log = struct.unpack_from("<Q", self.buf, kp_off + 17)[0]
            out.extend(self.iter_tree_items(child_log, root_level - 1))
        return out

    def find_tree_root(self, tree_objectid: int) -> tuple[int, int]:
        root_tree_log = struct.unpack_from("<Q", self.buf, BTRFS_SUPER_OFF + 0x50)[0]
        root_tree_lvl = self.buf[BTRFS_SUPER_OFF + 0xC6]
        best: tuple[int, int] | None = None
        for (objid, itype, _off), pay_off, _pay_sz, _llog, _lphys in self.iter_tree_items(
            root_tree_log, root_tree_lvl
        ):
            if objid == tree_objectid and itype == BTRFS_ROOT_ITEM_KEY:
                bytenr = struct.unpack_from("<Q", self.buf, pay_off + 176)[0]
                lvl = self.buf[pay_off + 238]
                best = (bytenr, lvl)
        if best is None:
            raise KeyError(f"Tree root {tree_objectid} not found in ROOT_TREE")
        return best

    def update_sector_csum_crc32c(self, sector_logical: int, sector_4k: bytes) -> None:
        assert len(sector_4k) == 4096
        csum_root_log, csum_lvl = self.find_tree_root(7)  # BTRFS_CSUM_TREE_OBJECTID = 7
        new_dig = crc32c_bytes(sector_4k)
        for (objid, itype, start_log), pay_off, pay_sz, leaf_log, leaf_phys in self.iter_tree_items(
            csum_root_log, csum_lvl
        ):
            if objid == BTRFS_EXTENT_CSUM_OBJECTID and itype == BTRFS_EXTENT_CSUM_KEY:
                n_sec = pay_sz // 4
                if start_log <= sector_logical < start_log + n_sec * 4096:
                    idx = (sector_logical - start_log) // 4096
                    self.buf[pay_off + idx * 4 : pay_off + (idx + 1) * 4] = new_dig
                    self.recompute_node_crc32c_all_stripes(leaf_log, leaf_phys)
                    return
        raise KeyError(f"Sector {sector_logical:#x} not found in CSUM_TREE")


# ================================================================ Wave 2 Test Suite


class TestBtrfsWave2Torture(unittest.TestCase):
    tmpdir_obj: tempfile.TemporaryDirectory[str]
    tmpdir: Path
    fsx_elf: Path
    cli_elf: Path

    @classmethod
    def setUpClass(cls) -> None:
        for tool in (LXLC, MKFS_BTRFS, BTRFS_BIN, LEXKERNEL_RUN):
            if not tool.exists():
                raise RuntimeError(f"Required tool missing: {tool}")

        cls.tmpdir_obj = tempfile.TemporaryDirectory(prefix="lexell_btrfs_wave2_")
        cls.tmpdir = Path(cls.tmpdir_obj.name)

        # Gate 0: 0 borrow-report warnings + 100% static ELF on btrfs_fsx & btrfs_read_cli
        assert_zero_borrow_warnings(BTRFS_DIR / "btrfs_fsx.lxl", cls.tmpdir / "btrfs_fsx.borrow")
        assert_zero_borrow_warnings(BTRFS_DIR / "btrfs_read_cli.lxl", cls.tmpdir / "btrfs_cli.borrow")
        (cls.tmpdir / "btrfs_fsx.borrow").unlink(missing_ok=True)
        (cls.tmpdir / "btrfs_cli.borrow").unlink(missing_ok=True)

        cls.fsx_elf = cls.tmpdir / "btrfs_fsx.elf"
        cls.cli_elf = cls.tmpdir / "btrfs_read_cli.elf"
        run_cmd(
            [str(LXLC), str(BTRFS_DIR / "btrfs_fsx.lxl"), "-O", "-L", str(LXL_LIB), "-o", str(cls.fsx_elf)],
            cwd=REPO_ROOT,
        )
        run_cmd(
            [str(LXLC), str(BTRFS_DIR / "btrfs_read_cli.lxl"), "-O", "-L", str(LXL_LIB), "-o", str(cls.cli_elf)],
            cwd=REPO_ROOT,
        )
        assert_static_elf(cls.fsx_elf)
        assert_static_elf(cls.cli_elf)

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmpdir_obj.cleanup()

    def _create_btrfs_img(self, path: Path, size_mb: int = 160, mkfs_args: list[str] | None = None) -> None:
        with open(path, "wb") as f:
            f.truncate(size_mb * 1024 * 1024)
        cmd = [str(MKFS_BTRFS), "-q", "-f"]
        if mkfs_args:
            cmd.extend(mkfs_args)
        cmd.append(str(path))
        run_cmd(cmd)

    # ------------------------------------------------------------------
    # 1. Host Multi-Seed & Multi-Profile `btrfs_fsx engine` + Restore Diff
    # ------------------------------------------------------------------
    def test_01_host_fsx_multiseed_and_profiles(self) -> None:
        profiles = [
            ("16k_default_crc32c_zstd", [], 202612301, 320, "zstd", 64),
            ("16k_xxhash_zlib", ["--csum", "xxhash"], 202612302, 260, "zlib", 65),
            ("16k_blake2_mdup_none", ["--csum", "blake2", "-m", "dup"], 202612303, 260, "none", 65),
            (
                "4k_nodesize_classic_zstd",
                ["-n", "4096", "-O", "^no-holes,^block-group-tree"],
                202612304,
                260,
                "zstd",
                65,
            ),
        ]

        for name, mkfs_flags, seed, ops, comp, remount_k in profiles:
            with self.subTest(profile=name):
                t0 = time.monotonic()
                pdir = self.tmpdir / f"t01_{name}"
                pdir.mkdir(parents=True, exist_ok=True)
                img = pdir / "fsx.btrfs"
                manifest_dir = pdir / "manifest"
                restored_dir = pdir / "restored"
                restored_dir.mkdir(parents=True, exist_ok=True)

                self._create_btrfs_img(img, size_mb=160, mkfs_args=mkfs_flags)
                res = run_cmd(
                    [
                        str(self.fsx_elf),
                        "engine",
                        str(img),
                        "--seed",
                        str(seed),
                        "--ops",
                        str(ops),
                        "--compress",
                        comp,
                        "--remount-every",
                        str(remount_k),
                        "--dump-manifest",
                        str(manifest_dir),
                    ],
                    env={"LXL_CHECK": "1"},
                    timeout=180,
                )
                info = json.loads(res.stdout.strip().splitlines()[-1])
                self.assertTrue(info.get("ok"), f"{name}: unexpected output {res.stdout}")
                self.assertGreater(info["snapshots"], 0)
                self.assertGreaterEqual(info["remounts"], ops // remount_k)

                assert_btrfs_check(img, f"test_01:{name}")
                run_cmd([str(BTRFS_BIN), "restore", "-S", "-s", "-m", "-x", str(img), str(restored_dir)])
                matched_files = assert_trees_identical(manifest_dir, restored_dir, f"test_01:{name}")
                elapsed = time.monotonic() - t0
                print(
                    f"  [PASS test_01/{name}] seed={seed} ops={ops} snaps={info['snapshots']} "
                    f"files_diffed={matched_files} fsck=OK restore=100% ({elapsed:.2f}s)"
                )
                shutil.rmtree(pdir, ignore_errors=True)

    # ------------------------------------------------------------------
    # 2. Live 2-vCPU KVM `btrfs_fsx posix` (`SHARE_RO` + `MAP_SHARED` + CoW)
    # ------------------------------------------------------------------
    def test_02_kvm_live_posix_mmap_cow_fsx(self) -> None:
        t0 = time.monotonic()
        res = run_cmd(
            [
                sys.executable,
                str(LEXKERNEL_RUN),
                "--cpus",
                "2",
                "--mem",
                "512M",
                "--fs",
                "btrfs",
                "--fsck",
                "--timeout",
                "180",
                "--",
                str(self.fsx_elf),
                "posix",
                "/mnt",
                "--seed",
                "20261230",
                "--ops",
                "400",
            ],
            timeout=240,
        )
        lines = [ln.strip() for ln in res.stdout.splitlines() if ln.strip().startswith("{")]
        self.assertTrue(lines, f"Expected JSON summary from guest btrfs_fsx posix:\n{res.stdout}\n{res.stderr}")
        summary = json.loads(lines[-1])
        self.assertTrue(summary.get("ok"))
        self.assertEqual(summary.get("mode"), "posix")
        self.assertEqual(summary.get("ops"), 400)
        self.assertGreater(summary.get("snapshots", 0), 0)
        elapsed = time.monotonic() - t0
        print(
            f"  [PASS test_02/kvm_posix_fsx] 2-vCPU KVM ops=400 snaps={summary['snapshots']} "
            f"syncs={summary['syncs']} post-exit btrfs check --readonly == 0 ({elapsed:.2f}s)"
        )

    # ------------------------------------------------------------------
    # 3. Deterministic Block-Write & Barrier / Torn-Write Crash Replay
    # ------------------------------------------------------------------
    def test_03_deterministic_barrier_and_torn_write_crash_replay(self) -> None:
        t0 = time.monotonic()
        cdir = self.tmpdir / "t03_crash_replay"
        cdir.mkdir(parents=True, exist_ok=True)
        base_img = cdir / "base.btrfs"
        work_img = cdir / "work.btrfs"
        log_file = cdir / "writes.bin"

        # Build a clean seeded base image, then copy to work.btrfs and capture every write + BARRIER
        self._create_btrfs_img(base_img, size_mb=144)
        run_cmd(
            [
                str(self.fsx_elf),
                "engine",
                str(base_img),
                "--seed",
                "9001",
                "--ops",
                "25",
                "--compress",
                "zstd",
                "--remount-every",
                "25",
            ],
            env={"LXL_CHECK": "1"},
        )
        assert_btrfs_check(base_img, "test_03:base")
        shutil.copyfile(base_img, work_img)

        run_cmd(
            [
                str(self.fsx_elf),
                "engine",
                str(work_img),
                "--seed",
                "9002",
                "--ops",
                "120",
                "--compress",
                "zstd",
                "--remount-every",
                "20",
                "--leave-orphan",
            ],
            env={"LXL_CHECK": "1", "BTRFS_WRITE_LOG": str(log_file)},
        )
        assert_btrfs_check(work_img, "test_03:work_final")

        records = parse_write_log(log_file)
        barrier_indices = [idx for idx, (tag, _, _) in enumerate(records) if tag == 2]
        write_count = sum(1 for tag, _, _ in records if tag == 1)
        self.assertGreaterEqual(len(barrier_indices), 8, f"Expected >= 8 barriers, got {len(barrier_indices)}")
        self.assertGreater(write_count, 100, f"Expected > 100 block writes, got {write_count}")

        # Split into windows: writes before barrier 0, between barrier k and k+1
        windows: list[tuple[int, list[tuple[int, bytes]]]] = []
        prev_idx = 0
        for b_idx in barrier_indices:
            w_slice = [(off, pay) for tag, off, pay in records[prev_idx:b_idx] if tag == 1]
            windows.append((b_idx, w_slice))
            prev_idx = b_idx + 1

        def materialize_and_verify_crash_image(
            prefix_end_rec: int,
            extra_writes: list[tuple[int, bytes]],
            case_label: str,
        ) -> int:
            crash_img = cdir / "replay_probe.btrfs"
            shutil.copyfile(base_img, crash_img)
            with open(crash_img, "r+b") as f:
                for tag, off, pay in records[:prefix_end_rec]:
                    if tag == 1:
                        f.seek(off)
                        f.write(pay)
                for off, pay in extra_writes:
                    f.seek(off)
                    f.write(pay)
                f.flush()

            # 1) Raw crashed disk image MUST pass `/usr/bin/btrfs check --readonly` BEFORE recovery!
            assert_btrfs_check(crash_img, f"{case_label}:pre-recovery")

            # 2) Mount RW under LXL_CHECK=1, purge any ORPHAN_ITEMs, write & commit new CoW data!
            rec_res = run_cmd(
                [
                    str(self.fsx_elf),
                    "engine",
                    str(crash_img),
                    "--seed",
                    "777",
                    "--purge-only",
                ],
                env={"LXL_CHECK": "1"},
            )
            rec_json = json.loads(rec_res.stdout.strip().splitlines()[-1])
            self.assertTrue(rec_json.get("ok"), f"{case_label}: recovery failed")

            # 3) Post-recovery image MUST ALSO pass `/usr/bin/btrfs check --readonly`!
            assert_btrfs_check(crash_img, f"{case_label}:post-recovery")
            crash_img.unlink(missing_ok=True)
            return int(rec_json.get("purgedOrphans", 0))

        # Part A: Verify EVERY SINGLE `BARRIER` boundary in the journal
        orphan_purges_seen = 0
        for k, b_rec_idx in enumerate(barrier_indices):
            purged = materialize_and_verify_crash_image(b_rec_idx + 1, [], f"barrier_{k}")
            orphan_purges_seen += purged
        self.assertGreaterEqual(
            orphan_purges_seen,
            1,
            "Expected final orphan-leaving barrier to exercise post-crash ORPHAN_ITEM purge!",
        )

        # Part B: 24 randomized torn / out-of-order crash states between consecutive barriers
        non_empty_windows = [
            (w_idx, (0 if w_idx == 0 else barrier_indices[w_idx - 1] + 1), w_writes)
            for w_idx, (_b_idx, w_writes) in enumerate(windows)
            if len(w_writes) > 0
        ]
        self.assertGreater(len(non_empty_windows), 4)
        rng = random.Random(20261230)
        torn_tested = 0
        for t_round in range(24):
            w_idx, prefix_end, w_writes = non_empty_windows[t_round % len(non_empty_windows)]
            k_take = rng.randint(1, len(w_writes))
            chosen = rng.sample(w_writes, k_take)
            rng.shuffle(chosen)  # Out-of-order disk controller reorder before barrier!
            materialize_and_verify_crash_image(
                prefix_end,
                chosen,
                f"torn_round_{t_round}_win_{w_idx}_took_{k_take}_of_{len(w_writes)}",
            )
            torn_tested += 1

        elapsed = time.monotonic() - t0
        print(
            f"  [PASS test_03/crash_replay] writes={write_count} barriers_verified={len(barrier_indices)} "
            f"torn_reordered_states={torn_tested} orphan_purges={orphan_purges_seen} ({elapsed:.2f}s)"
        )
        shutil.rmtree(cdir, ignore_errors=True)

    # ------------------------------------------------------------------
    # 4. Adversarial Malformed-Image Fuzz Corpus (18 Hostile Vectors)
    # ------------------------------------------------------------------
    def test_04_adversarial_malformed_image_fuzz_corpus(self) -> None:
        t0 = time.monotonic()
        fdir = self.tmpdir / "t04_fuzz"
        fdir.mkdir(parents=True, exist_ok=True)

        # Fixture 1: CRC32C + DUP metadata image with inline file, Zstd file, and Zlib file
        base_dup = fdir / "fixture_dup.btrfs"
        self._create_btrfs_img(base_dup, size_mb=128, mkfs_args=["--csum", "crc32c", "-m", "dup"])
        inl_hex = (b"INLINE-UNCOMPRESSED-32-BYTE-TEST").hex()
        comp_src = fdir / "compressible.bin"
        comp_src.write_bytes((b"LEXELL-FUZZ-PAYLOAD-LINE-0123456789ABCDEF\n" * 500)[:16384])

        s1 = fdir / "setup_zstd.tsv"
        s1.write_text(
            f"create\t/\tinline_raw.txt\t420\t1000\t1000\t1\tf_inl\n"
            f"write-hex\t@f_inl\t0\t{inl_hex}\n"
            f"create\t/\tzstd_file.bin\t420\t1000\t1000\t1\tf_zstd\n"
            f"write-host-file\t@f_zstd\t0\t{comp_src}\n"
            f"sync\n",
            encoding="utf-8",
        )
        r1 = run_cmd([str(self.cli_elf), "tx-script", str(base_dup), str(s1), "zstd", "3"], env={"LXL_CHECK": "1"})
        self.assertTrue(json.loads(r1.stdout)["ok"])

        s2 = fdir / "setup_zlib.tsv"
        s2.write_text(
            f"create\t/\tzlib_file.bin\t420\t1000\t1000\t1\tf_zlib\n"
            f"write-host-file\t@f_zlib\t0\t{comp_src}\n"
            f"sync\n",
            encoding="utf-8",
        )
        r2 = run_cmd([str(self.cli_elf), "tx-script", str(base_dup), str(s2), "zlib", "6"], env={"LXL_CHECK": "1"})
        self.assertTrue(json.loads(r2.stdout)["ok"])
        assert_btrfs_check(base_dup, "test_04:fixture_dup")
        base_dup_bytes = base_dup.read_bytes()

        # Fixture 2: LZO-compressed image generated via `mkfs.btrfs --compress lzo -r`
        lzo_root = fdir / "lzo_src"
        lzo_root.mkdir()
        (lzo_root / "lzo_file.bin").write_bytes((b"LZO-REPEAT-BLOCK-ABCD-0123456789\n" * 600)[:16384])
        base_lzo = fdir / "fixture_lzo.btrfs"
        with open(base_lzo, "wb") as f:
            f.truncate(128 * 1024 * 1024)
        run_cmd([str(MKFS_BTRFS), "-q", "-f", "--csum", "crc32c", "--compress", "lzo", "-r", str(lzo_root), str(base_lzo)])
        base_lzo_bytes = base_lzo.read_bytes()

        # Fixture 3: Multi-level (`level >= 1`) FS_TREE image for cyclic internal node `blockptr` test
        base_lvl1 = fdir / "fixture_lvl1.btrfs"
        self._create_btrfs_img(base_lvl1, size_mb=128, mkfs_args=["--csum", "crc32c", "-n", "4096", "-m", "dup"])
        s3 = fdir / "setup_lvl1.tsv"
        s3.write_text("bulk-create-files\t/\tf_\t0\t120\t64\nsync\n", encoding="utf-8")
        r3 = run_cmd([str(self.cli_elf), "tx-script", str(base_lvl1), str(s3), "none", "0"], env={"LXL_CHECK": "1"})
        r3_json = json.loads(r3.stdout)
        self.assertTrue(r3_json["ok"])
        self.assertGreaterEqual(r3_json["fsLevelBeforeClose"], 1)
        base_lvl1_bytes = base_lvl1.read_bytes()

        def run_cli_audit_checked(buf: bytearray, label: str) -> dict[str, object]:
            p = fdir / f"case_{label}.btrfs"
            p.write_bytes(buf)
            t_case = time.monotonic()
            # LXL_CHECK=1 guarantees 0 memory/mmap leaks and 0 panics on both Ok and Err paths!
            res = run_cmd([str(self.cli_elf), "audit", str(p)], env={"LXL_CHECK": "1"}, timeout=15, check=False)
            dt = time.monotonic() - t_case
            p.unlink(missing_ok=True)
            self.assertEqual(
                res.returncode,
                0,
                f"[{label}] PANIC or LXL_CHECK leak (rc={res.returncode}):\nstdout={res.stdout}\nstderr={res.stderr}",
            )
            self.assertNotIn("leak", res.stderr.lower(), f"[{label}] leak on stderr: {res.stderr}")
            self.assertLess(dt, 10.0, f"[{label}] took too long ({dt:.2f}s)")
            return json.loads(res.stdout.strip().splitlines()[-1])

        cases_verified = 0

        # 1. Bad superblock magic on both primary (+65536) and backup (+64 MiB)
        b = bytearray(base_dup_bytes)
        b[BTRFS_SUPER_OFF + 0x40 : BTRFS_SUPER_OFF + 0x48] = b"NOTBTRFS"
        b[BTRFS_SUPER_MIRROR1_OFF + 0x40 : BTRFS_SUPER_MIRROR1_OFF + 0x48] = b"NOTBTRFS"
        j = run_cli_audit_checked(b, "01_bad_super_magic")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptSuper")
        cases_verified += 1

        # 2. Bad superblock csum on both primary and backup
        b = bytearray(base_dup_bytes)
        b[BTRFS_SUPER_OFF + 0x48] ^= 0x01
        b[BTRFS_SUPER_MIRROR1_OFF + 0x48] ^= 0x01
        j = run_cli_audit_checked(b, "02_bad_super_csum_both")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptCsum")
        cases_verified += 1

        # 3. Primary superblock corrupted, +64 MiB backup intact -> MUST SELF-HEAL!
        b = bytearray(base_dup_bytes)
        b[BTRFS_SUPER_OFF + 0x48] ^= 0xFF
        j = run_cli_audit_checked(b, "03_primary_super_corrupt_backup_self_heal")
        self.assertTrue(j["ok"], f"Expected backup superblock failover, got {j}")
        self.assertTrue(j["usedBackupSuper"])
        cases_verified += 1

        # 4. Bad sectorsize = 8192 (with valid recomputed super CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        struct.pack_into("<I", b, BTRFS_SUPER_OFF + 0x90, 8192)
        insp.recompute_both_supers_crc32c()
        j = run_cli_audit_checked(b, "04_bad_sectorsize_8192")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "UnsupportedFeature")
        cases_verified += 1

        # 5. Bad nodesize = 3000 (non-power-of-two, valid super CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        struct.pack_into("<I", b, BTRFS_SUPER_OFF + 0x94, 3000)
        insp.recompute_both_supers_crc32c()
        j = run_cli_audit_checked(b, "05_bad_nodesize_3000")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "UnsupportedFeature")
        cases_verified += 1

        # 6. Truncated `sys_chunk_array` (`sys_chunk_array_size = 9`, valid super CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        struct.pack_into("<I", b, BTRFS_SUPER_OFF + 0xA0, 9)
        insp.recompute_both_supers_crc32c()
        j = run_cli_audit_checked(b, "06_truncated_sys_chunk_array")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptSuper")
        cases_verified += 1

        # 7. `num_stripes = 0` in `sys_chunk_array` `CHUNK_ITEM` (valid super CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        pos = BTRFS_SUPER_OFF + 0x32B
        _oid, itype, _koff = struct.unpack_from("<QBQ", b, pos)
        if itype == BTRFS_DEV_ITEM_KEY:
            pos += 17 + 98
        # Now at CHUNK_ITEM key (17B) + chunk header (`num_stripes` at +44)
        struct.pack_into("<H", b, pos + 17 + 44, 0)
        insp.recompute_both_supers_crc32c()
        j = run_cli_audit_checked(b, "07_chunk_num_stripes_zero")
        self.assertFalse(j["ok"])
        self.assertIn(j["error"], ("CorruptSuper", "CorruptNode"))
        cases_verified += 1

        # 8. `CHUNK_ITEM` stripe physical offset near `UINT64_MAX` (`u64` overflow trap, valid leaf CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        chunk_root_log = struct.unpack_from("<Q", b, BTRFS_SUPER_OFF + 0x58)[0]
        cr_phys = insp.map_logical(chunk_root_log)[0]
        for (_oid, itype, _koff), pay_off, _psz in insp.iter_leaf_items(cr_phys):
            if itype == BTRFS_CHUNK_ITEM_KEY:
                struct.pack_into("<Q", b, pay_off + 48 + 8, 0xFFFFFFFFFFFFF000)
                break
        insp.recompute_node_crc32c_all_stripes(chunk_root_log, cr_phys)
        j = run_cli_audit_checked(b, "08_chunk_stripe_u64_overflow")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptNode")
        cases_verified += 1

        # 9. Huge leaf `nritems = 999999` on `FS_TREE` root (valid node CRC32C on both DUP stripes)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        fs_log, _ = insp.find_tree_root(5)
        fs_phys = insp.map_logical(fs_log)[0]
        struct.pack_into("<I", b, fs_phys + 0x60, 999999)
        insp.recompute_node_crc32c_all_stripes(fs_log, fs_phys)
        j = run_cli_audit_checked(b, "09_huge_leaf_nritems")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptNode")
        cases_verified += 1

        # 10. Out-of-bounds `ItemPtr` (`offset = 16200, size = 500 > nodesize`, valid node CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        fs_log, _ = insp.find_tree_root(5)
        fs_phys = insp.map_logical(fs_log)[0]
        struct.pack_into("<II", b, fs_phys + BTRFS_HEADER_SIZE + 17, 16200, 500)
        insp.recompute_node_crc32c_all_stripes(fs_log, fs_phys)
        j = run_cli_audit_checked(b, "10_oob_leaf_item_ptr")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptNode")
        cases_verified += 1

        # 11. `u32` wraparound `ItemPtr` (`offset = 0xFFFFFFF0, size = 0x40`, valid node CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        fs_log, _ = insp.find_tree_root(5)
        fs_phys = insp.map_logical(fs_log)[0]
        struct.pack_into("<II", b, fs_phys + BTRFS_HEADER_SIZE + 17, 0xFFFFFFF0, 0x40)
        insp.recompute_node_crc32c_all_stripes(fs_log, fs_phys)
        j = run_cli_audit_checked(b, "11_u32_wraparound_item_ptr")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptNode")
        cases_verified += 1

        # 12. `header.level = 9` (`>= BTRFS_MAX_LEVEL`, valid node & super CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        rt_log = struct.unpack_from("<Q", b, BTRFS_SUPER_OFF + 0x50)[0]
        rt_phys = insp.map_logical(rt_log)[0]
        b[rt_phys + 0x64] = 9
        insp.recompute_node_crc32c_all_stripes(rt_log, rt_phys)
        b[BTRFS_SUPER_OFF + 0xC6] = 9
        insp.recompute_both_supers_crc32c()
        j = run_cli_audit_checked(b, "12_header_level_9")
        self.assertFalse(j["ok"])
        self.assertIn(j["error"], ("CorruptSuper", "CorruptNode"))
        cases_verified += 1

        # 13. Cyclic self-pointing internal node `blockptr` (`level == 1` node pointing to itself!)
        b = bytearray(base_lvl1_bytes)
        insp = BtrfsImageInspector(b)
        fs1_log, fs1_lvl = insp.find_tree_root(5)
        self.assertGreaterEqual(fs1_lvl, 1)
        fs1_phys = insp.map_logical(fs1_log)[0]
        n_ptrs = struct.unpack_from("<I", b, fs1_phys + 0x60)[0]
        for pi in range(n_ptrs):
            kp_off = fs1_phys + BTRFS_HEADER_SIZE + pi * BTRFS_KEY_PTR_SIZE
            struct.pack_into("<Q", b, kp_off + 17, fs1_log)
        insp.recompute_node_crc32c_all_stripes(fs1_log, fs1_phys)
        j = run_cli_audit_checked(b, "13_cyclic_self_pointing_blockptr")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptNode")
        cases_verified += 1

        # Helper to locate an extent's `disk_bytenr` or inline payload offset in a single-leaf FS_TREE
        def find_extents_by_type(insp_obj: BtrfsImageInspector) -> list[tuple[int, int, int, int]]:
            f_log, f_lvl = insp_obj.find_tree_root(5)
            self.assertEqual(f_lvl, 0)
            f_phys = insp_obj.map_logical(f_log)[0]
            found: list[tuple[int, int, int, int]] = []
            for (oid, itype, _koff), pay_off, pay_sz in insp_obj.iter_leaf_items(f_phys):
                if itype == BTRFS_EXTENT_DATA_KEY:
                    comp_t = insp_obj.buf[pay_off + 16]
                    ext_t = insp_obj.buf[pay_off + 20]
                    found.append((oid, comp_t, ext_t, pay_off))
            return found

        # 14. Corrupt Zstd compressed payload WITH valid updated `CSUM_TREE` checksum
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        zstd_exts = [pay_off for (_oid, comp_t, ext_t, pay_off) in find_extents_by_type(insp) if comp_t == 3 and ext_t == 1]
        self.assertTrue(zstd_exts, "Expected Zstd regular extent in fixture")
        zstd_disk_log = struct.unpack_from("<Q", b, zstd_exts[0] + 21)[0]
        zstd_phys = insp.map_logical(zstd_disk_log)[0]
        # Valid Zstd magic `28 b5 2f fd` followed by truncated/hostile block header claiming 2 MiB block
        bad_zstd_sec = b"\x28\xb5\x2f\xfd\x20\x04\xff\xff\x7f" + b"\xaa" * (4096 - 9)
        b[zstd_phys : zstd_phys + 4096] = bad_zstd_sec
        insp.update_sector_csum_crc32c(zstd_disk_log, bad_zstd_sec)
        j = run_cli_audit_checked(b, "14_corrupt_zstd_valid_csum")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptExtent")
        cases_verified += 1

        # 15. Corrupt Zlib compressed payload WITH valid updated `CSUM_TREE` checksum
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        zlib_exts = [pay_off for (_oid, comp_t, ext_t, pay_off) in find_extents_by_type(insp) if comp_t == 1 and ext_t == 1]
        self.assertTrue(zlib_exts, "Expected Zlib regular extent in fixture")
        zlib_disk_log = struct.unpack_from("<Q", b, zlib_exts[0] + 21)[0]
        zlib_phys = insp.map_logical(zlib_disk_log)[0]
        bad_zlib_sec = b"\x78\x9c\xff\xff\xff\xff\x01\x02\x03\x04" + b"\x00" * (4096 - 10)
        b[zlib_phys : zlib_phys + 4096] = bad_zlib_sec
        insp.update_sector_csum_crc32c(zlib_disk_log, bad_zlib_sec)
        j = run_cli_audit_checked(b, "15_corrupt_zlib_valid_csum")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptExtent")
        cases_verified += 1

        # 16. Corrupt LZO compressed payload WITH valid updated `CSUM_TREE` checksum
        b = bytearray(base_lzo_bytes)
        insp = BtrfsImageInspector(b)
        lzo_exts = [pay_off for (_oid, comp_t, ext_t, pay_off) in find_extents_by_type(insp) if comp_t == 2 and ext_t == 1]
        self.assertTrue(lzo_exts, "Expected LZO regular extent in fixture")
        lzo_disk_log = struct.unpack_from("<Q", b, lzo_exts[0] + 21)[0]
        lzo_phys = insp.map_logical(lzo_disk_log)[0]
        # tot_len=32, seg_len=24, followed by hostile M2 match referencing distance > len(out)
        bad_lzo_sec = struct.pack("<II", 32, 24) + (b"\x80\xff" * 12) + b"\x00" * (4096 - 32)
        b[lzo_phys : lzo_phys + 4096] = bad_lzo_sec
        insp.update_sector_csum_crc32c(lzo_disk_log, bad_lzo_sec)
        j = run_cli_audit_checked(b, "16_corrupt_lzo_valid_csum")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptExtent")
        cases_verified += 1

        # 17. Oversized uncompressed inline extent (`ram_bytes = 1048576` while `inlLen = 32`, valid leaf CRC32C)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        fs_log, _ = insp.find_tree_root(5)
        fs_phys = insp.map_logical(fs_log)[0]
        inl_exts = [
            (oid, pay_off)
            for (oid, comp_t, ext_t, pay_off) in find_extents_by_type(insp)
            if comp_t == 0 and ext_t == 0
        ]
        self.assertTrue(inl_exts, "Expected uncompressed inline extent in fixture")
        inl_oid, inl_pay_off = inl_exts[0]
        struct.pack_into("<Q", b, inl_pay_off + 8, 1048576)  # hostile 1 MiB ram_bytes!
        for (oid, itype, _koff), pay_off, _psz in insp.iter_leaf_items(fs_phys):
            if oid == inl_oid and itype == BTRFS_INODE_ITEM_KEY:
                struct.pack_into("<Q", b, pay_off + 16, 1048576)  # matching 1 MiB inode.size
                break
        insp.recompute_node_crc32c_all_stripes(fs_log, fs_phys)
        j = run_cli_audit_checked(b, "17_oversized_uncompressed_inline_extent")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptExtent")
        cases_verified += 1

        # 18a. Single-leg `DUP` metadata corruption -> MUST SELF-HEAL via stripe 1 & SUCCEED!
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        fs_log, _ = insp.find_tree_root(5)
        dup_stripes = insp.map_logical(fs_log)
        self.assertEqual(len(dup_stripes), 2, "Expected 2 DUP metadata stripes")
        b[dup_stripes[0] + 120] ^= 0xFF  # Corrupt stripe 0 only
        j = run_cli_audit_checked(b, "18a_single_leg_dup_self_heal")
        self.assertTrue(j["ok"], f"Expected DUP stripe 1 failover to succeed, got {j}")
        self.assertGreaterEqual(int(j["mirrorFailovers"]), 1)
        cases_verified += 1

        # 18b. Dual-leg `DUP` metadata corruption -> MUST FAIL CLEANLY (`CorruptCsum`, 0 leaks)!
        b = bytearray(base_dup_bytes)
        b[dup_stripes[0] + 120] ^= 0xFF
        b[dup_stripes[1] + 120] ^= 0xFF
        j = run_cli_audit_checked(b, "18b_dual_leg_dup_corrupt")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "CorruptCsum")
        cases_verified += 1

        # 19-22. Fail-closed writable-mount feature guards (`UnsupportedFeature`, 0 leaks):
        #        num_devices = 2, log_root != 0, MIXED_GROUPS (0x4), unknown compat_ro = 0x4 (VERITY)
        #        while read-only `audit` still succeeds on compat_ro = 0x4 per Btrfs spec!
        noop_script = fdir / "noop_tx.tsv"
        noop_script.write_text("# empty writable mount probe\n", encoding="utf-8")

        def run_cli_rw_probe(buf: bytearray, label: str) -> dict[str, object]:
            p = fdir / f"case_{label}.btrfs"
            p.write_bytes(buf)
            t_case = time.monotonic()
            res = run_cmd(
                [str(self.cli_elf), "tx-script", str(p), str(noop_script), "none", "0"],
                env={"LXL_CHECK": "1"},
                timeout=15,
                check=False,
            )
            dt = time.monotonic() - t_case
            p.unlink(missing_ok=True)
            self.assertEqual(
                res.returncode,
                0,
                f"[{label}] PANIC or LXL_CHECK leak (rc={res.returncode}):\nstdout={res.stdout}\nstderr={res.stderr}",
            )
            self.assertNotIn("leak", res.stderr.lower(), f"[{label}] leak on stderr: {res.stderr}")
            self.assertLess(dt, 10.0, f"[{label}] took too long ({dt:.2f}s)")
            return json.loads(res.stdout.strip().splitlines()[-1])

        # 19. num_devices = 2 -> writable mount MUST fail closed (`UnsupportedFeature`)
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        struct.pack_into("<Q", b, BTRFS_SUPER_OFF + 0x88, 2)
        insp.recompute_both_supers_crc32c()
        j = run_cli_rw_probe(b, "19_rw_reject_num_devices_2")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "UnsupportedFeature")
        cases_verified += 1

        # 20. log_root != 0 (dirty Linux fast-fsync LOG_TREE) -> writable mount MUST fail closed
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        struct.pack_into("<Q", b, BTRFS_SUPER_OFF + 0x60, 0x1000000)
        insp.recompute_both_supers_crc32c()
        j = run_cli_rw_probe(b, "20_rw_reject_dirty_log_root")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "UnsupportedFeature")
        cases_verified += 1

        # 21. MIXED_GROUPS (`incompat_flags |= 0x4`) -> writable mount MUST fail closed
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        old_incompat = struct.unpack_from("<Q", b, BTRFS_SUPER_OFF + 0xBC)[0]
        struct.pack_into("<Q", b, BTRFS_SUPER_OFF + 0xBC, old_incompat | 0x0004)
        insp.recompute_both_supers_crc32c()
        j = run_cli_rw_probe(b, "21_rw_reject_mixed_groups")
        self.assertFalse(j["ok"])
        self.assertEqual(j["error"], "UnsupportedFeature")
        cases_verified += 1

        # 22. Unknown compat_ro = 0x4 (VERITY): writable mount MUST fail closed, RO audit MUST SUCCEED!
        b = bytearray(base_dup_bytes)
        insp = BtrfsImageInspector(b)
        old_compat_ro = struct.unpack_from("<Q", b, BTRFS_SUPER_OFF + 0xB4)[0]
        struct.pack_into("<Q", b, BTRFS_SUPER_OFF + 0xB4, old_compat_ro | 0x0004)
        insp.recompute_both_supers_crc32c()
        j_rw = run_cli_rw_probe(b, "22a_rw_reject_compat_ro_verity")
        self.assertFalse(j_rw["ok"])
        self.assertEqual(j_rw["error"], "UnsupportedFeature")
        j_ro = run_cli_audit_checked(b, "22b_ro_allow_compat_ro_verity")
        self.assertTrue(j_ro["ok"], f"Expected read-only mount to allow compat_ro=0x4, got {j_ro}")
        cases_verified += 1

        elapsed = time.monotonic() - t0
        print(
            f"  [PASS test_04/adversarial_fuzz] hostile_vectors_verified={cases_verified} "
            f"(0 panics, 0 LXL_CHECK leaks, 2 self-heals verified, {elapsed:.2f}s)"
        )
        shutil.rmtree(fdir, ignore_errors=True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
