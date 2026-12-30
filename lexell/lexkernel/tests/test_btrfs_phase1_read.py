#!/usr/bin/env python3
"""Phase 1 Verification Suite: Clean-Room Pure-Lexell Btrfs Core & Read Engine.

Exercises `lexell/lexkernel/userspace/btrfs/` (`btrfs_fmt.lxl`, `btrfs_dev.lxl`,
`btrfs_cache.lxl`, `btrfs_tree.lxl`, `btrfs_read.lxl`, `btrfs_read_cli.lxl`)
compiled natively with `lxlc -O` and executed under `LXL_CHECK=1` (zero memory leaks)
against authentic `mkfs.btrfs` images (>= 128 MiB):

  0. Self-test & RFC 7693 BLAKE2b-256 / CRC32C name-hash cross-verification
  1. Compression matrix (`none`, `zstd`, `zlib`, `lzo`):
     - 0 B empty, 19 B inline, 600 B inline compressed, 4096 B 1-page,
       137,777 B multi-page compressible & incompressible random binary,
       LZO 4 KiB sector-boundary alignment stress files,
       1 MiB sparse file with middle + trailing holes,
       relative/nested/dir/broken/cyclic symlinks, hardlinks (`nlink == 2`),
       nested directories, >135 files in a directory (`readdir` pagination + hash check),
       32-bit CRC32C hash-colliding `DIR_ITEM` filenames AND `XATTR_ITEM` attributes,
       and multiple `user.*` extended attributes (`getxattr` + `listxattr`).
  2. All 4 Btrfs checksum algorithms (`--csum crc32c`, `xxhash`, `sha256`, `blake2`).
  3. Feature flag & geometry matrix:
     - Default `mkfs.btrfs` (`block-group-tree`, `free-space-tree`, `no-holes`, `skinny-metadata`, `extref`)
     - Legacy `-O ^block-group-tree,^no-holes`
     - Non-default `nodesize` (`-n 4096` and `-n 32768`)
     - GPT Partition 2 boot-disk auto-detection (`partOffset = 1 MiB`)
     - Fail-closed rejection of unknown `incompat_flags` (`UnsupportedFeature`)
  4. Subvolumes (`--subvol rw:sub_a --subvol ro:sub_b`) & `--subvol default:sub_def`:
     - Seamless nested subvolume traversal + `..` parent resolution across subvolume boundaries
     - Distinct `(stDevMinor, stIno64)` across subvolumes even when two files share `objectid == 257`
     - Read-only subvolume flag reporting & default-subvolume mount root resolution
  5. Adversarial corruption & self-healing (all under `LXL_CHECK=1`, zero leaks, zero panics):
     - 1-byte data extent corruption (uncompressed & compressed) -> `CorruptCsum`
     - 1-byte primary superblock corruption at `+65536` (payload & magic) -> mounts cleanly via `+64 MiB` backup!
     - 1-byte corruption in `DUP` metadata stripe 0 of `FS_TREE` -> automatic failover to stripe 1 + 100% SHA-256 match!
     - Crafted valid-CRC32C leaf with corrupted `item.offset` / `nritems` -> `CorruptNode` cleanly without panicking!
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
import unittest
import zlib

REPO_ROOT = Path(__file__).resolve().parents[3]
LXLC_BIN = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
CLI_SRC = REPO_ROOT / "lexell" / "lexkernel" / "userspace" / "btrfs" / "btrfs_read_cli.lxl"
MKFS_BTRFS = "/usr/bin/mkfs.btrfs"
BTRFS_BIN = "/usr/bin/btrfs"

IMG_SIZE_128M = 128 * 1024 * 1024


# ---------------------------------------------------------------- Pure-Python CRC32C helper (for hash-collision & valid-csum fuzz tests)

def _make_crc32c_table() -> list[int]:
    tab = []
    for i in range(256):
        c = i
        for _ in range(8):
            c = ((c >> 1) ^ 0x82F63B78) if (c & 1) else (c >> 1)
        tab.append(c)
    return tab


_CRC32C_TAB = _make_crc32c_table()


def crc32c_raw(seed: int, data: bytes) -> int:
    c = seed & 0xFFFFFFFF
    for b in data:
        c = _CRC32C_TAB[(c ^ b) & 0xFF] ^ (c >> 8)
    return c & 0xFFFFFFFF


def btrfs_crc32c(data: bytes) -> int:
    return crc32c_raw(0xFFFFFFFF, data) ^ 0xFFFFFFFF


def btrfs_name_hash(name: bytes) -> int:
    return crc32c_raw(0xFFFFFFFE, name)


def find_colliding_names(prefix: bytes) -> tuple[str, str]:
    """Finds two distinct ASCII names starting with `prefix` that share the exact 32-bit Btrfs CRC32C name hash."""
    seen: dict[int, bytes] = {}
    idx = 0
    while True:
        cand = prefix + f"{idx:06x}".encode("ascii")
        h = btrfs_name_hash(cand)
        prev = seen.get(h)
        if prev is not None and prev != cand:
            return prev.decode("ascii"), cand.decode("ascii")
        seen[h] = cand
        idx += 1


# ---------------------------------------------------------------- Minimal image binary inspector for targeted corruption tests

def parse_image_chunks(data: bytes) -> tuple[int, list[tuple[int, int, int, list[tuple[int, int]]]]]:
    """Returns (nodesize, [(logical_start, length, type_flags, [(devid, phys_off), ...]), ...])."""
    sb = data[0x10000:0x11000]
    nodesize = struct.unpack_from("<I", sb, 0x94)[0]
    sys_sz = struct.unpack_from("<I", sb, 0xA0)[0]
    sys_arr = sb[0x32B : 0x32B + sys_sz]
    chunks: list[tuple[int, int, int, list[tuple[int, int]]]] = []
    pos = 0
    while pos < len(sys_arr):
        _, typ, log_off = struct.unpack_from("<QBQ", sys_arr, pos)
        pos += 17
        assert typ == 228
        clen, _, _, ctype, _, _, _, nstr, _ = struct.unpack_from("<QQQQIIIHH", sys_arr, pos)
        stripes = [struct.unpack_from("<QQ", sys_arr, pos + 48 + s * 32) for s in range(nstr)]
        pos += 48 + nstr * 32
        chunks.append((log_off, clen, ctype, stripes))

    def l2p0(logical: int) -> int:
        for lo, cl, _, st in chunks:
            if lo <= logical < lo + cl:
                return st[0][1] + (logical - lo)
        raise RuntimeError(f"unmapped logical {logical}")

    chunk_root = struct.unpack_from("<Q", sb, 0x58)[0]
    cnode = data[l2p0(chunk_root) : l2p0(chunk_root) + nodesize]
    assert cnode[100] == 0
    cnr = struct.unpack_from("<I", cnode, 96)[0]
    full_chunks: list[tuple[int, int, int, list[tuple[int, int]]]] = []
    for i in range(cnr):
        _, typ, off, ioff, isz = struct.unpack_from("<QBQII", cnode, 101 + i * 25)
        pay = cnode[101 + ioff : 101 + ioff + isz]
        if typ == 228:
            clen, _, _, ctype, _, _, _, nstr, _ = struct.unpack_from("<QQQQIIIHH", pay, 0)
            stripes = [struct.unpack_from("<QQ", pay, 48 + s * 32) for s in range(nstr)]
            full_chunks.append((off, clen, ctype, stripes))
    return nodesize, full_chunks


def map_all_stripes(
    chunks: list[tuple[int, int, int, list[tuple[int, int]]]],
    logical: int,
) -> list[int]:
    for lo, cl, _, st in chunks:
        if lo <= logical < lo + cl:
            return [poff + (logical - lo) for _, poff in st]
    raise RuntimeError(f"unmapped logical {logical}")


def locate_fs_tree_root(data: bytes) -> tuple[int, list[int], int]:
    """Returns (fs_tree_logical_bytenr, [stripe0_phys, stripe1_phys, ...], nodesize)."""
    nodesize, chunks = parse_image_chunks(data)
    sb = data[0x10000:0x11000]
    root_bytenr = struct.unpack_from("<Q", sb, 0x50)[0]
    rphys = map_all_stripes(chunks, root_bytenr)[0]
    rnode = data[rphys : rphys + nodesize]
    assert rnode[100] == 0
    rnr = struct.unpack_from("<I", rnode, 96)[0]
    for i in range(rnr):
        obj, typ, _, ioff, isz = struct.unpack_from("<QBQII", rnode, 101 + i * 25)
        if obj == 5 and typ == 132:
            pay = rnode[101 + ioff : 101 + ioff + isz]
            fs_bytenr = struct.unpack_from("<Q", pay, 176)[0]
            return fs_bytenr, map_all_stripes(chunks, fs_bytenr), nodesize
    raise RuntimeError("FS_TREE ROOT_ITEM not found")


def locate_first_reg_data_extent_phys(data: bytes) -> int:
    """Finds the physical byte offset of the first non-hole regular data extent in FS_TREE."""
    fs_bytenr, fs_stripes, nodesize = locate_fs_tree_root(data)
    _, chunks = parse_image_chunks(data)

    def walk(bytenr: int):
        phys = map_all_stripes(chunks, bytenr)[0]
        node = data[phys : phys + nodesize]
        nr = struct.unpack_from("<I", node, 96)[0]
        if node[100] == 0:
            for i in range(nr):
                obj, typ, off, ioff, isz = struct.unpack_from("<QBQII", node, 101 + i * 25)
                yield (obj, typ, off), node[101 + ioff : 101 + ioff + isz]
        else:
            for i in range(nr):
                _, _, _, blk, _ = struct.unpack_from("<QBQQQ", node, 101 + i * 33)
                yield from walk(blk)

    for (_, typ, _), pay in walk(fs_bytenr):
        if typ == 108 and len(pay) >= 53:
            etype = pay[20]
            if etype == 1:
                disk_bytenr = struct.unpack_from("<Q", pay, 21)[0]
                if disk_bytenr != 0:
                    return map_all_stripes(chunks, disk_bytenr)[0]
    raise RuntimeError("no regular data extent found")


def wrap_in_gpt_disk(part2_btrfs_img: Path, gpt_img: Path) -> int:
    """Wraps `part2_btrfs_img` as GPT Partition 2 starting at LBA 2048 (byte offset 1,048,576)."""
    sec_sz = 512
    p2_first_lba = 2048
    p2_bytes = part2_btrfs_img.stat().st_size
    assert p2_bytes % sec_sz == 0
    p2_sectors = p2_bytes // sec_sz
    p2_last_lba = p2_first_lba + p2_sectors - 1
    total_sectors = p2_last_lba + 2048
    total_bytes = total_sectors * sec_sz

    num_entries = 128
    entry_size = 128
    entries = bytearray(num_entries * entry_size)

    # Partition 1 (dummy EFI System Partition at LBA 64..1023)
    p1_off = 0
    entries[p1_off : p1_off + 16] = bytes.fromhex("28732ac11ff8d211ba4b00a0c93ec93b")
    entries[p1_off + 16 : p1_off + 32] = bytes.fromhex("11111111222233334444555566667777")
    struct.pack_into("<QQ", entries, p1_off + 32, 64, 1023)

    # Partition 2 (Btrfs root filesystem at LBA 2048..p2_last_lba)
    p2_off = entry_size
    entries[p2_off : p2_off + 16] = bytes.fromhex("0fc63daf848347728e793d69d8477de4")
    entries[p2_off + 16 : p2_off + 32] = bytes.fromhex("aaaaaaaabbbbccccddddeeeeeeeeeeee")
    struct.pack_into("<QQ", entries, p2_off + 32, p2_first_lba, p2_last_lba)

    entries_crc = zlib.crc32(entries) & 0xFFFFFFFF

    hdr = bytearray(sec_sz)
    hdr[0:8] = b"EFI PART"
    struct.pack_into("<II", hdr, 8, 0x00010000, 92)
    struct.pack_into("<I", hdr, 16, 0)  # header CRC placeholder
    struct.pack_into("<Q", hdr, 24, 1)  # current LBA
    struct.pack_into("<Q", hdr, 32, total_sectors - 1)  # backup LBA
    struct.pack_into("<QQ", hdr, 40, 34, total_sectors - 34)  # usable LBAs
    hdr[56:72] = bytes.fromhex("99999999888877776666555544443333")
    struct.pack_into("<QIII", hdr, 72, 2, num_entries, entry_size, entries_crc)
    hdr_crc = zlib.crc32(bytes(hdr[:92])) & 0xFFFFFFFF
    struct.pack_into("<I", hdr, 16, hdr_crc)

    with open(gpt_img, "wb") as out:
        out.truncate(total_bytes)
        out.seek(sec_sz)
        out.write(hdr)
        out.seek(2 * sec_sz)
        out.write(entries)
        out.seek(p2_first_lba * sec_sz)
        with open(part2_btrfs_img, "rb") as src:
            shutil.copyfileobj(src, out, length=1024 * 1024)

    return p2_first_lba * sec_sz


# ---------------------------------------------------------------- Test Suite

class BtrfsPhase1ReadTest(unittest.TestCase):
    work_dir: tempfile.TemporaryDirectory[str]
    cli_bin: Path
    colliding_files: tuple[str, str]
    colliding_xattrs: tuple[str, str]

    @classmethod
    def setUpClass(cls) -> None:
        assert LXLC_BIN.is_file(), f"Missing compiler binary {LXLC_BIN}"
        assert Path(MKFS_BTRFS).is_file(), f"Missing {MKFS_BTRFS}"
        assert Path(BTRFS_BIN).is_file(), f"Missing {BTRFS_BIN}"

        cls.work_dir = tempfile.TemporaryDirectory(prefix="lexell_btrfs_phase1_")
        cls.cli_bin = Path(cls.work_dir.name) / "btrfs_read_cli"

        # Compile native optimized ELF with lxlc -O and verify 0 borrow-report warnings
        subprocess.run(
            [str(LXLC_BIN), str(CLI_SRC), "-O", "-o", str(cls.cli_bin)],
            cwd=str(REPO_ROOT),
            check=True,
        )
        br = subprocess.run(
            [str(LXLC_BIN), "--borrow-report", str(CLI_SRC)],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            check=True,
        )
        assert br.stdout.strip() == "", f"Unexpected borrow-report warnings:\n{br.stdout}"

        cls.colliding_files = find_colliding_names(b"collide_f_")
        cls.colliding_xattrs = find_colliding_names(b"user.col_")
        assert btrfs_name_hash(cls.colliding_files[0].encode()) == btrfs_name_hash(cls.colliding_files[1].encode())
        assert btrfs_name_hash(cls.colliding_xattrs[0].encode()) == btrfs_name_hash(cls.colliding_xattrs[1].encode())

    @classmethod
    def tearDownClass(cls) -> None:
        cls.work_dir.cleanup()

    def run_cli(self, *args: str) -> dict:
        """Executes `btrfs_read_cli` with `LXL_CHECK=1` so ANY memory leak exits 5 and fails immediately."""
        env = os.environ.copy()
        env["LXL_CHECK"] = "1"
        res = subprocess.run(
            [str(self.cli_bin), *args],
            env=env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(
            res.returncode,
            0,
            f"CLI failed or leaked under LXL_CHECK=1 (rc={res.returncode}) args={args}\nstdout={res.stdout}\nstderr={res.stderr}",
        )
        return json.loads(res.stdout.strip())

    def populate_rich_dataset(self, root: Path, include_lzo_boundary: bool = False) -> dict[str, dict]:
        """Creates the full file, sparse, symlink, hardlink, >100-entry dir, hash-collision, and xattr tree."""
        root.mkdir(parents=True, exist_ok=True)
        rng = random.Random(20261230)

        # 1. Empty file (0 B)
        (root / "empty.dat").write_bytes(b"")

        # 2. 19 B inline uncompressed
        (root / "inline_19.txt").write_bytes(b"Lexell Btrfs 19B!!\n")

        # 3. 600 B inline compressible
        (root / "inline_600.txt").write_bytes((b"CleanRoom-Apache2-Lexell-" * 24)[:600])

        # 4. 4096 B exact 1-page
        (root / "exact_4096.bin").write_bytes((b"0123456789abcdef" * 256)[:4096])

        # 5. 137,777 B multi-page / multi-extent compressible data
        comp_chunks = [f"row={i:05d}|payload=LexellKernelRing3BtrfsCoWReadEngine\n".encode("ascii") for i in range(3000)]
        (root / "multi_comp_137777.bin").write_bytes(b"".join(comp_chunks)[:137777])

        # 6. 137,777 B multi-page / multi-extent incompressible random binary data
        rand_137k = bytes(rng.getrandbits(8) for _ in range(137777))
        (root / "multi_rand_137777.bin").write_bytes(rand_137k)

        # 7. Optional LZO 4 KiB sector-boundary alignment stress files (hits pos % 4096 in 4093..4095)
        if include_lzo_boundary:
            bdir = root / "lzo_boundary"
            bdir.mkdir()
            brng = random.Random(100)
            for idx in range(20, 42):
                ratio = 0.60 + (idx / 60.0) * 0.04

                def gen_page(r: float) -> bytes:
                    buf = bytearray()
                    while len(buf) < 4096:
                        if brng.random() < r:
                            buf.extend(bytes([brng.getrandbits(8)]) * brng.randint(5, 16))
                        else:
                            buf.extend(bytes(brng.getrandbits(8) for _ in range(brng.randint(1, 8))))
                    return bytes(buf[:4096])

                (bdir / f"bound_{idx:02d}.bin").write_bytes(gen_page(ratio) + gen_page(ratio) + (b"C" * 4096))

        # 8. 1 MiB sparse file with holes in middle AND at end
        sparse_path = root / "sparse_1m.bin"
        with open(sparse_path, "wb") as sf:
            sf.write(b"HEAD" * 1024)               # [0 .. 4096)
            sf.seek(131072)                        # hole [4096 .. 131072)
            sf.write(b"MID1_DATA_" * 819 + b"END123")  # [131072 .. 139268)
            sf.seek(524288)                        # hole [139268 .. 524288)
            sf.write(bytes((i * 37) & 0xFF for i in range(4096)))  # [524288 .. 528384)
            sf.truncate(1048576)                   # trailing hole [528384 .. 1048576)

        # 9. Nested directories & hardlinks (`nlink == 2`)
        deep_dir = root / "nested" / "deep" / "deeper"
        deep_dir.mkdir(parents=True)
        (deep_dir / "leaf.txt").write_bytes(b"deep leaf payload\n" * 300)

        hl_src = root / "hardlink_a.txt"
        hl_src.write_bytes(b"shared hardlink content across two directories!\n" * 30)
        os.link(hl_src, root / "nested" / "hardlink_b.txt")

        # 10. Symlinks (relative, parent-crossing, directory symlink)
        os.symlink("inline_19.txt", root / "sym_rel")
        os.symlink("../multi_comp_137777.bin", root / "nested" / "sym_up")
        os.symlink("nested/deep", root / "sym_dir")

        # 11. >100 files in a single directory + 32-bit CRC32C hash-colliding filenames!
        big_dir = root / "big_dir"
        big_dir.mkdir()
        for i in range(135):
            (big_dir / f"entry_{i:03d}.txt").write_bytes(f"file-{i:03d}-content\n".encode("ascii") * ((i % 7) + 1))
        cf1, cf2 = self.colliding_files
        (big_dir / cf1).write_bytes(b"collision_bucket_payload_ONE\n")
        (big_dir / cf2).write_bytes(b"collision_bucket_payload_TWO\n")

        # 12. Multiple `user.*` extended attributes (including binary xattr & hash-colliding xattr names!)
        os.setxattr(root / "inline_19.txt", b"user.greeting", b"hello_from_xattr")
        os.setxattr(root / "inline_19.txt", b"user.binary", bytes(range(64)))
        cx1, cx2 = self.colliding_xattrs
        os.setxattr(root / "multi_comp_137777.bin", cx1.encode("ascii"), b"xattr_collide_1")
        os.setxattr(root / "multi_comp_137777.bin", cx2.encode("ascii"), b"xattr_collide_2_longer")
        os.setxattr(root / "nested", b"user.dir_tag", b"nested_directory_metadata")

        return self.collect_ground_truth(root)

    def collect_ground_truth(self, root: Path) -> dict[str, dict]:
        manifest: dict[str, dict] = {}
        for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
            dp = Path(dirpath)
            rel_dir = "/" if dp == root else "/" + dp.relative_to(root).as_posix()
            st_d = os.lstat(dp)
            manifest[rel_dir] = {
                "kind": "dir",
                "mode": st_d.st_mode,
                "xattrs": {k: os.getxattr(dp, k, follow_symlinks=False).hex() for k in os.listxattr(dp, follow_symlinks=False) if k.startswith("user.")},
            }
            for name in sorted(dirnames + filenames):
                child = dp / name
                rel = ("/" + name) if rel_dir == "/" else (rel_dir + "/" + name)
                st = os.lstat(child)
                xattrs = {
                    k: os.getxattr(child, k, follow_symlinks=False).hex()
                    for k in os.listxattr(child, follow_symlinks=False)
                    if k.startswith("user.")
                }
                if child.is_symlink():
                    manifest[rel] = {
                        "kind": "symlink",
                        "mode": st.st_mode,
                        "nlink": st.st_nlink,
                        "target": os.readlink(child),
                        "xattrs": xattrs,
                    }
                elif child.is_file():
                    raw = child.read_bytes()
                    manifest[rel] = {
                        "kind": "file",
                        "mode": st.st_mode,
                        "nlink": st.st_nlink,
                        "size": len(raw),
                        "sha256": hashlib.sha256(raw).hexdigest(),
                        "xattrs": xattrs,
                    }
        return manifest

    def build_btrfs_image(self, name: str, root_dir: Path, extra_args: list[str], size_bytes: int = IMG_SIZE_128M) -> Path:
        img = Path(self.work_dir.name) / name
        with open(img, "wb") as f:
            f.truncate(size_bytes)
        cmd = [MKFS_BTRFS, "-f", "-L", "LEXBTRFS", *extra_args, "-r", str(root_dir), str(img)]
        subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        subprocess.run([BTRFS_BIN, "check", "--readonly", str(img)], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return img

    def assert_audit_matches(self, audit: dict, expected: dict[str, dict]) -> None:
        self.assertTrue(audit["ok"], f"Audit failed: {audit}")
        self.assertEqual(audit["pinnedRoPages"], 0)
        got_by_path = {it["path"]: it for it in audit["items"]}
        self.assertEqual(set(got_by_path.keys()), set(expected.keys()))

        for path, want in expected.items():
            got = got_by_path[path]
            self.assertEqual(got["kind"], want["kind"], f"kind mismatch on {path}")
            self.assertEqual(got["stat"]["mode"], want["mode"], f"mode mismatch on {path}")
            self.assertEqual(got["xattrs"], want["xattrs"], f"xattr mismatch on {path}")
            if want["kind"] == "file":
                self.assertEqual(got["stat"]["size"], want["size"], f"size mismatch on {path}")
                self.assertEqual(got["stat"]["nlink"], want["nlink"], f"nlink mismatch on {path}")
                self.assertEqual(got["sha256"], want["sha256"], f"SHA-256 mismatch on {path}")
            elif want["kind"] == "symlink":
                self.assertEqual(got["target"], want["target"], f"symlink target mismatch on {path}")

    # ------------------------------------------------------------ 0. Selftest

    def test_00_selftest_and_blake2b_rfc7693(self) -> None:
        res = self.run_cli("selftest")
        self.assertTrue(res["ok"], res)
        self.assertEqual(res["defaultHash"], 2378154706)
        self.assertEqual(res["blake2_128"], hashlib.blake2b(b"\x41" * 128, digest_size=32).hexdigest())
        self.assertEqual(res["blake2_4096"], hashlib.blake2b(b"\x5a" * 4096, digest_size=32).hexdigest())

    # ------------------------------------------------------------ 1. Compression matrix

    def test_01_compression_matrix_none_zstd_zlib_lzo(self) -> None:
        src_std = Path(self.work_dir.name) / "src_comp_std"
        manifest_std = self.populate_rich_dataset(src_std, include_lzo_boundary=False)

        src_lzo = Path(self.work_dir.name) / "src_comp_lzo"
        manifest_lzo = self.populate_rich_dataset(src_lzo, include_lzo_boundary=True)

        # Also add broken & cyclic symlinks on one image to test ELOOP & ENOENT error paths cleanly!
        for mode_name, extra_flags, src_dir, manifest in [
            ("none", [], src_std, manifest_std),
            ("zstd", ["--compress", "zstd"], src_std, manifest_std),
            ("zlib", ["--compress", "zlib"], src_std, manifest_std),
            ("lzo", ["--compress", "lzo"], src_lzo, manifest_lzo),
        ]:
            with self.subTest(compression=mode_name):
                img = self.build_btrfs_image(f"comp_{mode_name}.img", src_dir, extra_flags)
                info = self.run_cli("info", str(img))
                self.assertTrue(info["ok"], info)
                self.assertEqual(info["label"], "LEXBTRFS")
                self.assertEqual(info["sectorsize"], 4096)
                self.assertEqual(info["statfs"]["fType"], 0x9123683E)

                # Full recursive audit with small readdir pagination (page_size=7 -> 20 pages on 137-file big_dir!)
                audit = self.run_cli("audit", str(img), "7")
                self.assert_audit_matches(audit, manifest)
                self.assertGreater(audit["pageCacheHits"], 0)

                # Verify hardlink identity (`/hardlink_a.txt` and `/nested/hardlink_b.txt` share vino, stDev, stIno64, nlink==2)
                st_a = self.run_cli("stat", str(img), "/hardlink_a.txt")["stat"]
                st_b = self.run_cli("stat", str(img), "/nested/hardlink_b.txt")["stat"]
                self.assertEqual(st_a["nlink"], 2)
                self.assertEqual(st_a["vino"], st_b["vino"])
                self.assertEqual(st_a["stIno64"], st_b["stIno64"])
                self.assertEqual(st_a["stDev"], st_b["stDev"])

                # Verify symlink traversal (follow vs nofollow, directory symlink traversal `/sym_dir/deeper/leaf.txt`)
                st_sym_nofollow = self.run_cli("stat", str(img), "/sym_rel", "nofollow")["stat"]
                st_sym_follow = self.run_cli("stat", str(img), "/sym_rel", "follow")["stat"]
                self.assertEqual(st_sym_nofollow["mode"] & 0xF000, 0xA000)
                self.assertEqual(st_sym_follow["mode"] & 0xF000, 0x8000)
                self.assertEqual(st_sym_follow["size"], 19)

                via_dir_sym = self.run_cli("cat-sha256", str(img), "/sym_dir/deeper/leaf.txt", "513")
                self.assertTrue(via_dir_sym["ok"], via_dir_sym)
                self.assertEqual(via_dir_sym["sha256"], manifest["/nested/deep/deeper/leaf.txt"]["sha256"])

                via_up_sym = self.run_cli("cat-sha256", str(img), "/nested/sym_up", "1021")
                self.assertTrue(via_up_sym["ok"], via_up_sym)
                self.assertEqual(via_up_sym["sha256"], manifest["/multi_comp_137777.bin"]["sha256"])

                # Verify unaligned cross-page & cross-hole slice reads on sparse_1m.bin
                sparse_raw = (src_dir / "sparse_1m.bin").read_bytes()
                for off, length in [(4080, 64), (131050, 9000), (200000, 8192), (524280, 4120), (1048500, 200)]:
                    sl = self.run_cli("read-slice", str(img), "/sparse_1m.bin", str(off), str(length))
                    self.assertTrue(sl["ok"], sl)
                    want_slice = sparse_raw[off : min(len(sparse_raw), off + length)]
                    self.assertEqual(sl["bytesRead"], len(want_slice))
                    self.assertEqual(sl["sha256"], hashlib.sha256(want_slice).hexdigest())

                # Verify readdir pagination with page_size=11 on 137-entry big_dir (13 pages)
                rd = self.run_cli("readdir", str(img), "/big_dir", "11")
                self.assertTrue(rd["ok"], rd)
                self.assertEqual(rd["count"], 137)
                self.assertEqual(rd["pages"], 13)

                # Verify missing xattr -> NoData (ENODATA=61), reading directory -> IsDir (EISDIR=21), file/child -> NotDir (ENOTDIR=20)
                no_xa = self.run_cli("xattr", str(img), "/inline_19.txt", "user.does_not_exist")
                self.assertFalse(no_xa["ok"])
                self.assertEqual(no_xa["error"], "NoData")
                self.assertEqual(no_xa["errno"], 61)

                rd_dir = self.run_cli("read-slice", str(img), "/nested", "0", "16")
                self.assertFalse(rd_dir["ok"])
                self.assertEqual(rd_dir["error"], "IsDir")

                not_dir = self.run_cli("stat", str(img), "/inline_19.txt/sub")
                self.assertFalse(not_dir["ok"])
                self.assertEqual(not_dir["error"], "NotDir")

        # Verify symlink loop (SymlinkLoop / ELOOP=40) and broken symlink (NotFound / ENOENT=2)
        loop_src = Path(self.work_dir.name) / "src_symloop"
        loop_src.mkdir()
        os.symlink("loop_b", loop_src / "loop_a")
        os.symlink("loop_a", loop_src / "loop_b")
        os.symlink("missing_target.txt", loop_src / "broken_sym")
        loop_img = self.build_btrfs_image("symloop.img", loop_src, [])

        loop_res = self.run_cli("stat", str(loop_img), "/loop_a", "follow")
        self.assertFalse(loop_res["ok"])
        self.assertEqual(loop_res["error"], "SymlinkLoop")
        self.assertEqual(loop_res["errno"], 40)

        broken_follow = self.run_cli("stat", str(loop_img), "/broken_sym", "follow")
        self.assertFalse(broken_follow["ok"])
        self.assertEqual(broken_follow["error"], "NotFound")
        broken_link = self.run_cli("readlink", str(loop_img), "/broken_sym")
        self.assertTrue(broken_link["ok"])
        self.assertEqual(broken_link["target"], "missing_target.txt")

    # ------------------------------------------------------------ 2. All 4 checksum algorithms

    def test_02_all_four_checksum_algorithms(self) -> None:
        src = Path(self.work_dir.name) / "src_csums"
        manifest = self.populate_rich_dataset(src, include_lzo_boundary=False)

        for csum_name, want_code in [
            ("crc32c", 0),
            ("xxhash", 1),
            ("sha256", 2),
            ("blake2", 3),
        ]:
            with self.subTest(csum=csum_name):
                img = self.build_btrfs_image(
                    f"csum_{csum_name}.img",
                    src,
                    ["--csum", csum_name, "--compress", "zstd"],
                )
                info = self.run_cli("info", str(img))
                self.assertTrue(info["ok"], info)
                self.assertEqual(info["csumType"], want_code)

                audit = self.run_cli("audit", str(img), "19")
                self.assert_audit_matches(audit, manifest)

    # ------------------------------------------------------------ 3. Feature flag matrix, nodesizes & GPT Partition 2

    def test_03_feature_flags_nodesize_and_gpt_partition(self) -> None:
        src = Path(self.work_dir.name) / "src_features"
        manifest = self.populate_rich_dataset(src, include_lzo_boundary=False)

        # 3a. Legacy feature flags: -O ^block-group-tree,^no-holes
        img_legacy = self.build_btrfs_image(
            "feat_legacy.img",
            src,
            ["-O", "^block-group-tree,^no-holes"],
        )
        info_leg = self.run_cli("info", str(img_legacy))
        self.assertTrue(info_leg["ok"], info_leg)
        self.assertFalse(info_leg["hasBlockGroupTree"])
        self.assertEqual(info_leg["incompatFlags"] & 0x200, 0)  # NO_HOLES cleared
        self.assert_audit_matches(self.run_cli("audit", str(img_legacy), "23"), manifest)

        # 3b. Non-default nodesizes: 4096 B (forces multi-level internal B-tree nodes!) and 32768 B
        for nsz in [4096, 32768]:
            with self.subTest(nodesize=nsz):
                img_nsz = self.build_btrfs_image(f"nodesize_{nsz}.img", src, ["-n", str(nsz), "--compress", "zstd"])
                info_n = self.run_cli("info", str(img_nsz))
                self.assertTrue(info_n["ok"], info_n)
                self.assertEqual(info_n["nodesize"], nsz)
                self.assert_audit_matches(self.run_cli("audit", str(img_nsz), "13"), manifest)

        # 3c. GPT Partition 2 boot-disk auto-detection
        gpt_img = Path(self.work_dir.name) / "gpt_disk.img"
        want_part_off = wrap_in_gpt_disk(img_legacy, gpt_img)
        info_gpt = self.run_cli("info", str(gpt_img))
        self.assertTrue(info_gpt["ok"], info_gpt)
        self.assertEqual(info_gpt["partOffset"], want_part_off)
        self.assert_audit_matches(self.run_cli("audit", str(gpt_img), "31"), manifest)

        # 3d. Fail-closed rejection of unknown `incompat_flags`
        bad_feat_img = Path(self.work_dir.name) / "unknown_incompat.img"
        shutil.copyfile(img_legacy, bad_feat_img)
        with open(bad_feat_img, "r+b") as f:
            f.seek(0x10000)
            sb = bytearray(f.read(4096))
            old_incompat = struct.unpack_from("<Q", sb, 0xBC)[0]
            struct.pack_into("<Q", sb, 0xBC, old_incompat | (1 << 45))
            new_crc = btrfs_crc32c(bytes(sb[0x20:0x1000]))
            struct.pack_into("<I", sb, 0x00, new_crc)
            f.seek(0x10000)
            f.write(sb)
        bad_info = self.run_cli("info", str(bad_feat_img))
        self.assertFalse(bad_info["ok"])
        self.assertEqual(bad_info["error"], "UnsupportedFeature")

    # ------------------------------------------------------------ 4. Subvolumes & default subvolume

    def test_04_subvolumes_nested_and_default_subvol(self) -> None:
        src = Path(self.work_dir.name) / "src_subvols"
        (src / "sub_a" / "nested_in_a").mkdir(parents=True)
        (src / "sub_b").mkdir(parents=True)
        (src / "sub_c").mkdir(parents=True)
        (src / "sub_def").mkdir(parents=True)

        # sub_b and sub_c each have a single regular file so BOTH receive objectid == 257!
        (src / "00_first_root.txt").write_bytes(b"root FS_TREE file payload\n" * 50)
        (src / "sub_a" / "00_first_a.txt").write_bytes(b"sub_a RW subvolume file payload\n" * 60)
        (src / "sub_a" / "nested_in_a" / "deep_a.txt").write_bytes(b"deep inside sub_a\n" * 120)
        (src / "sub_b" / "00_first_b.txt").write_bytes(b"sub_b RO subvolume objectid 257 payload\n" * 70)
        (src / "sub_c" / "00_first_c.txt").write_bytes(b"sub_c RW subvolume objectid 257 payload\n" * 75)
        (src / "sub_def" / "00_first_def.txt").write_bytes(b"sub_def DEFAULT subvolume payload\n" * 80)
        (src / "sub_def" / "hello_def.txt").write_bytes(b"mounted directly at / via ROOT_TREE_DIR default!\n")

        manifest_full = self.collect_ground_truth(src)

        # 4a. Nested rw + ro subvolumes mounted from top-level FS_TREE (5)
        img_nested = self.build_btrfs_image(
            "subvols_nested.img",
            src,
            ["--compress", "zstd", "--subvol", "rw:sub_a", "--subvol", "ro:sub_b", "--subvol", "rw:sub_c"],
        )
        info_n = self.run_cli("info", str(img_nested))
        self.assertTrue(info_n["ok"], info_n)
        self.assertEqual(info_n["defaultRootId"], 5)

        audit_n = self.run_cli("audit", str(img_nested), "5")
        self.assert_audit_matches(audit_n, manifest_full)
        audit_by_path = {it["path"]: it["stat"] for it in audit_n["items"]}

        st_root_f = self.run_cli("stat", str(img_nested), "/00_first_root.txt")["stat"]
        st_a_f = self.run_cli("stat", str(img_nested), "/sub_a/00_first_a.txt")["stat"]
        st_b_f = self.run_cli("stat", str(img_nested), "/sub_b/00_first_b.txt")["stat"]
        st_c_f = self.run_cli("stat", str(img_nested), "/sub_c/00_first_c.txt")["stat"]

        # Confirm regular files in sub_b and sub_c BOTH have objectid == 257 (`stIno64 == 257`)
        # yet NEVER collide on (stDevMinor, stIno64) or (stDev, stIno64) (even across separate mounts!)
        # or on `vino` within a mount!
        self.assertEqual(st_b_f["stIno64"], 257)
        self.assertEqual(st_c_f["stIno64"], 257)
        self.assertNotEqual(st_b_f["rootId"], st_c_f["rootId"])
        self.assertNotEqual(st_a_f["rootId"], st_b_f["rootId"])
        self.assertNotEqual(st_root_f["rootId"], st_a_f["rootId"])
        self.assertEqual(st_b_f["stDevMinor"], audit_by_path["/sub_b/00_first_b.txt"]["stDevMinor"])
        self.assertEqual(st_c_f["stDevMinor"], audit_by_path["/sub_c/00_first_c.txt"]["stDevMinor"])
        self.assertEqual(
            len({
                (st_b_f["stDevMinor"], st_b_f["stIno64"]),
                (st_c_f["stDevMinor"], st_c_f["stIno64"]),
            }),
            2,
        )
        self.assertEqual(
            len({
                (st_b_f["stDev"], st_b_f["stIno64"]),
                (st_c_f["stDev"], st_c_f["stIno64"]),
            }),
            2,
        )
        self.assertEqual(
            len({
                audit_by_path["/00_first_root.txt"]["vino"],
                audit_by_path["/sub_a/00_first_a.txt"]["vino"],
                audit_by_path["/sub_b/00_first_b.txt"]["vino"],
                audit_by_path["/sub_c/00_first_c.txt"]["vino"],
            }),
            4,
        )
        self.assertFalse(st_a_f["subvolReadOnly"])
        self.assertTrue(st_b_f["subvolReadOnly"])
        self.assertFalse(st_c_f["subvolReadOnly"])

        # Verify `..` across subvolume boundary resolves `/sub_a/..` back to `/` -> `/00_first_root.txt`
        cross_up = self.run_cli("stat", str(img_nested), "/sub_a/../00_first_root.txt")["stat"]
        self.assertEqual(cross_up["vino"], st_root_f["vino"])

        # 4b. Default subvolume (`--subvol default:sub_def`)
        img_def = self.build_btrfs_image(
            "subvol_default.img",
            src,
            ["--subvol", "rw:sub_a", "--subvol", "default:sub_def"],
        )
        info_d = self.run_cli("info", str(img_def))
        self.assertTrue(info_d["ok"], info_d)
        self.assertGreaterEqual(info_d["defaultRootId"], 256)

        manifest_def = self.collect_ground_truth(src / "sub_def")
        audit_d = self.run_cli("audit", str(img_def), "5")
        self.assert_audit_matches(audit_d, manifest_def)

    # ------------------------------------------------------------ 5. Adversarial corruption & self-healing

    def test_05_adversarial_corruption_and_self_healing(self) -> None:
        src = Path(self.work_dir.name) / "src_adv"
        manifest = self.populate_rich_dataset(src, include_lzo_boundary=False)

        base_uncomp = self.build_btrfs_image("adv_base_uncomp.img", src, [])
        base_zstd = self.build_btrfs_image("adv_base_zstd.img", src, ["--compress", "zstd"])

        # 5a. Corrupt 1 byte inside a data extent (both uncompressed & compressed) -> MUST fail with CorruptCsum!
        for tag, base_img in [("uncomp", base_uncomp), ("zstd", base_zstd)]:
            with self.subTest(corruption=f"data_extent_{tag}"):
                corrupt_data_img = Path(self.work_dir.name) / f"corrupt_data_{tag}.img"
                shutil.copyfile(base_img, corrupt_data_img)
                raw_bytes = corrupt_data_img.read_bytes()
                phys_ext = locate_first_reg_data_extent_phys(raw_bytes)
                with open(corrupt_data_img, "r+b") as f:
                    f.seek(phys_ext + 137)
                    b0 = f.read(1)[0]
                    f.seek(phys_ext + 137)
                    f.write(bytes([b0 ^ 0x40]))

                audit_bad = self.run_cli("audit", str(corrupt_data_img), "16")
                self.assertFalse(audit_bad["ok"], "Corrupted data extent MUST NOT return plaintext!")
                self.assertEqual(audit_bad["error"], "CorruptCsum")

        # 5b. Corrupt 1 byte inside primary superblock at +65536 (payload AND magic) -> mounts cleanly via +64 MiB backup!
        for sb_off_in_page, desc in [(0x78, "bytes_used_csum_mismatch"), (0x42, "magic_corrupted")]:
            with self.subTest(corruption=f"primary_super_{desc}"):
                corrupt_sb_img = Path(self.work_dir.name) / f"corrupt_sb_{desc}.img"
                shutil.copyfile(base_zstd, corrupt_sb_img)
                with open(corrupt_sb_img, "r+b") as f:
                    f.seek(0x10000 + sb_off_in_page)
                    b0 = f.read(1)[0]
                    f.seek(0x10000 + sb_off_in_page)
                    f.write(bytes([b0 ^ 0xFF]))

                audit_healed = self.run_cli("audit", str(corrupt_sb_img), "16")
                self.assert_audit_matches(audit_healed, manifest)
                self.assertTrue(audit_healed["usedBackupSuper"])

        # 5c. Corrupt 1 byte inside DUP metadata stripe 0 of FS_TREE -> fails over to stripe 1 & reads 100% cleanly!
        with self.subTest(corruption="dup_metadata_stripe0_failover"):
            dup_img = Path(self.work_dir.name) / "corrupt_dup_stripe0.img"
            shutil.copyfile(base_zstd, dup_img)
            raw_bytes = dup_img.read_bytes()
            _, fs_stripes, _ = locate_fs_tree_root(raw_bytes)
            self.assertGreaterEqual(len(fs_stripes), 2, "Expected METADATA|DUP with 2 stripes")
            stripe0_phys = fs_stripes[0]
            with open(dup_img, "r+b") as f:
                f.seek(stripe0_phys + 120)
                b0 = f.read(1)[0]
                f.seek(stripe0_phys + 120)
                f.write(bytes([b0 ^ 0xA5]))

            audit_dup = self.run_cli("audit", str(dup_img), "16")
            self.assert_audit_matches(audit_dup, manifest)
            self.assertGreaterEqual(audit_dup["mirrorFailovers"], 1)

        # 5d. Crafted valid-CRC32C leaf with truncated/fuzz-corrupted `item.offset` & `nritems` on BOTH stripes
        #     -> MUST return `CorruptNode` cleanly under `LXL_CHECK=1` without panicking!
        small_src = Path(self.work_dir.name) / "src_small_leaf"
        small_src.mkdir()
        (small_src / "hello.txt").write_bytes(b"small leaf test\n")
        small_img = self.build_btrfs_image("adv_small_leaf.img", small_src, [])
        small_raw = small_img.read_bytes()
        _, leaf_stripes, nodesize = locate_fs_tree_root(small_raw)

        for mut_name, mut_fn in [
            (
                "item_offset_oob",
                lambda leaf: struct.pack_into("<I", leaf, 101 + 17, 0x7FFFFF00),
            ),
            (
                "item_offset_overlaps_table",
                lambda leaf: struct.pack_into("<I", leaf, 101 + 17, 4),
            ),
            (
                "nritems_overflow",
                lambda leaf: struct.pack_into("<I", leaf, 96, 999999),
            ),
        ]:
            with self.subTest(corruption=f"leaf_{mut_name}"):
                fuzz_img = Path(self.work_dir.name) / f"fuzz_{mut_name}.img"
                shutil.copyfile(small_img, fuzz_img)
                with open(fuzz_img, "r+b") as f:
                    f.seek(leaf_stripes[0])
                    leaf = bytearray(f.read(nodesize))
                    self.assertEqual(leaf[100], 0, "Expected level-0 FS_TREE root leaf")
                    mut_fn(leaf)
                    # Recompute valid CRC32C so checksum passes and structural bounds validator is hit directly!
                    valid_crc = btrfs_crc32c(bytes(leaf[0x20:nodesize]))
                    struct.pack_into("<I", leaf, 0x00, valid_crc)
                    for sp in leaf_stripes:
                        f.seek(sp)
                        f.write(leaf)

                res = self.run_cli("info", str(fuzz_img))
                self.assertFalse(res["ok"])
                self.assertEqual(res["error"], "CorruptNode")


if __name__ == "__main__":
    unittest.main(verbosity=2)
