#!/usr/bin/env python3
"""Rootless FAT32 EFI System Partition image builder (zero external tools).

Usage: make_fat32_esp.py <esp.img> <size_mb> <src_dir> [allow-small] [label]

`allow-small` permits a FAT32 volume below the usual 65,525-cluster minimum
(needed for small config partitions such as a 16 MiB LEXCFG volume).
"""

from __future__ import annotations

from pathlib import Path
import struct
import sys

SECTOR_SIZE = 512
SPC = 8                  # 4 KiB clusters
RESERVED_SECTORS = 32
NUM_FATS = 2
CLUSTER_SIZE = SECTOR_SIZE * SPC
EOC = 0x0FFFFFFF
VALID_83_EXTRA = set("!#$%&'()-@^_`{}~")


def lfn_checksum(short11: bytes) -> int:
    s = 0
    for b in short11:
        s = (((s & 1) << 7) + (s >> 1) + b) & 0xFF
    return s


def is_valid_83_char(ch: str) -> bool:
    return ("A" <= ch <= "Z") or ("0" <= ch <= "9") or (ch in VALID_83_EXTRA)


def sanitize_83_part(s: str) -> str:
    out = []
    for ch in s.upper():
        if is_valid_83_char(ch):
            out.append(ch)
        elif ch in (" ", "."):
            continue
        else:
            out.append("_")
    return "".join(out)


def make_short_name(name: str, used: set[bytes]) -> tuple[bytes, bool]:
    """Return (11-byte 8.3 name, needs_lfn)."""
    upper = name.upper()
    if "." in name:
        base, ext = name.rsplit(".", 1)
        exact_83 = (
            name == upper
            and "." not in base
            and 1 <= len(base) <= 8
            and 1 <= len(ext) <= 3
            and all(is_valid_83_char(c) for c in base + ext)
        )
    else:
        base, ext = name, ""
        exact_83 = (
            name == upper
            and 1 <= len(base) <= 8
            and all(is_valid_83_char(c) for c in base)
        )

    if exact_83:
        cand = base.ljust(8).encode("ascii") + ext.ljust(3).encode("ascii")
        if cand not in used:
            used.add(cand)
            return cand, False

    sbase = sanitize_83_part(base) or "FILE"
    sext = sanitize_83_part(ext)[:3]
    for n in range(1, 1000):
        tag = f"~{n}"
        stem = (sbase[: 8 - len(tag)] + tag).ljust(8)
        cand = (stem + sext.ljust(3)).encode("ascii")
        if cand not in used:
            used.add(cand)
            return cand, True
    raise RuntimeError(f"Too many 8.3 collisions for {name!r}")


def encode_lfn_entries(name: str, short11: bytes) -> bytes:
    cksum = lfn_checksum(short11)
    units = [ord(c) for c in name] + [0]
    while len(units) % 13 != 0:
        units.append(0xFFFF)
    chunks = [units[i : i + 13] for i in range(0, len(units), 13)]
    out = bytearray()
    total = len(chunks)
    for idx in range(total - 1, -1, -1):
        seq = (idx + 1) | (0x40 if idx == total - 1 else 0)
        u = chunks[idx]
        ent = bytearray(32)
        ent[0] = seq
        for j in range(5):
            struct.pack_into("<H", ent, 1 + j * 2, u[j])
        ent[11] = 0x0F
        ent[12] = 0x00
        ent[13] = cksum
        for j in range(6):
            struct.pack_into("<H", ent, 14 + j * 2, u[5 + j])
        struct.pack_into("<H", ent, 26, 0)
        for j in range(2):
            struct.pack_into("<H", ent, 28 + j * 2, u[11 + j])
        out.extend(ent)
    return bytes(out)


def encode_short_entry(short11: bytes, attr: int, first_cluster: int, size: int) -> bytes:
    ent = bytearray(32)
    ent[0:11] = short11
    ent[11] = attr
    # Fixed reproducible DOS timestamp (2026-01-01 00:00:00 -> date=0x5C21, time=0)
    struct.pack_into("<HHHHHH", ent, 14, 0, 0x5C21, 0x5C21, (first_cluster >> 16) & 0xFFFF, 0, 0x5C21)
    struct.pack_into("<HI", ent, 26, first_cluster & 0xFFFF, size)
    return bytes(ent)


class Fat32Image:
    def __init__(self, total_sectors: int, spc: int, allow_small: bool = False, label: str = "LEXELL ESP ") -> None:
        self.total_sectors = total_sectors
        self.spc = spc
        self.label = label.encode("ascii", "replace")[:11].ljust(11, b" ")
        self.cluster_size = SECTOR_SIZE * spc
        fat_sec = 1
        while True:
            data_sec = total_sectors - RESERVED_SECTORS - NUM_FATS * fat_sec
            max_clus = data_sec // self.spc
            need_sec = ((max_clus + 2) * 4 + SECTOR_SIZE - 1) // SECTOR_SIZE
            if fat_sec >= need_sec:
                break
            fat_sec = need_sec
        self.fat_sectors = fat_sec
        self.data_start_sector = RESERVED_SECTORS + NUM_FATS * fat_sec
        self.num_clusters = (total_sectors - self.data_start_sector) // self.spc
        if self.num_clusters < 65525:
            if not allow_small:
                raise RuntimeError(
                    f"FAT32 requires >= 65525 clusters (got {self.num_clusters}); use >= 34 MiB"
                )
            print(f"make_fat32_esp: warning: small FAT32 volume ({self.num_clusters} clusters)", file=sys.stderr)
        self.img = bytearray(total_sectors * SECTOR_SIZE)
        self.fat = [0] * (self.num_clusters + 2)
        self.fat[0] = 0x0FFFFFF8
        self.fat[1] = EOC
        self.next_free = 2
        self.root_cluster = self.alloc_cluster()

    def alloc_cluster(self) -> int:
        c = self.next_free
        if c >= self.num_clusters + 2:
            raise RuntimeError("FAT32 ESP out of space")
        self.fat[c] = EOC
        self.next_free += 1
        return c

    def cluster_offset(self, clus: int) -> int:
        sec = self.data_start_sector + (clus - 2) * self.spc
        return sec * SECTOR_SIZE

    def write_chain(self, data: bytes) -> int:
        if not data:
            return 0
        first = 0
        prev = 0
        for off in range(0, len(data), self.cluster_size):
            c = self.alloc_cluster()
            if first == 0:
                first = c
            else:
                self.fat[prev] = c
            chunk = data[off : off + self.cluster_size]
            dst = self.cluster_offset(c)
            self.img[dst : dst + len(chunk)] = chunk
            prev = c
        return first

    def write_dir_entries(self, first_clus: int, raw: bytes) -> None:
        cur = first_clus
        for off in range(0, len(raw), self.cluster_size):
            if off > 0:
                nxt = self.alloc_cluster()
                self.fat[cur] = nxt
                cur = nxt
            chunk = raw[off : off + self.cluster_size]
            dst = self.cluster_offset(cur)
            self.img[dst : dst + len(chunk)] = chunk

    def populate_dir(self, dir_path: Path, dir_clus: int, parent_clus: int | None) -> None:
        entries = bytearray()
        if parent_clus is not None:
            dot_parent = 0 if parent_clus == self.root_cluster else parent_clus
            entries.extend(encode_short_entry(b".          ", 0x10, dir_clus, 0))
            entries.extend(encode_short_entry(b"..         ", 0x10, dot_parent, 0))

        used_names: set[bytes] = {b".          ", b"..         "}
        if parent_clus is None:
            # Volume label entry in the root directory (matches the boot sector label).
            entries.extend(encode_short_entry(self.label, 0x08, 0, 0))
            used_names.add(self.label)
        for child in sorted(dir_path.iterdir(), key=lambda p: p.name):
            short11, needs_lfn = make_short_name(child.name, used_names)
            if needs_lfn:
                entries.extend(encode_lfn_entries(child.name, short11))
            if child.is_dir():
                sub_clus = self.alloc_cluster()
                entries.extend(encode_short_entry(short11, 0x10, sub_clus, 0))
                self.populate_dir(child, sub_clus, dir_clus)
            elif child.is_file():
                payload = child.read_bytes()
                fclus = self.write_chain(payload)
                entries.extend(encode_short_entry(short11, 0x20, fclus, len(payload)))
        self.write_dir_entries(dir_clus, bytes(entries))

    def finalize(self) -> bytes:
        boot = bytearray(SECTOR_SIZE)
        boot[0:3] = b"\xeb\x58\x90"
        boot[3:11] = b"LEXELL  "
        struct.pack_into("<HBHBHHBHHHII", boot, 11,
                         SECTOR_SIZE, self.spc, RESERVED_SECTORS, NUM_FATS,
                         0, 0, 0xF8, 0, 63, 255, 0, self.total_sectors)
        struct.pack_into("<IHHIHH", boot, 36, self.fat_sectors, 0, 0, self.root_cluster, 1, 6)
        boot[64] = 0x80
        boot[66] = 0x29
        struct.pack_into("<I", boot, 67, 0x4C584C31)
        boot[71:82] = self.label
        boot[82:90] = b"FAT32   "
        boot[510] = 0x55
        boot[511] = 0xAA

        fsinfo = bytearray(SECTOR_SIZE)
        struct.pack_into("<I", fsinfo, 0, 0x41615252)
        struct.pack_into("<III", fsinfo, 484, 0x61417272,
                         (self.num_clusters + 2) - self.next_free, self.next_free)
        struct.pack_into("<I", fsinfo, 508, 0xAA550000)

        self.img[0:SECTOR_SIZE] = boot
        self.img[SECTOR_SIZE : 2 * SECTOR_SIZE] = fsinfo
        self.img[6 * SECTOR_SIZE : 7 * SECTOR_SIZE] = boot
        self.img[7 * SECTOR_SIZE : 8 * SECTOR_SIZE] = fsinfo

        fat_bytes = bytearray(self.fat_sectors * SECTOR_SIZE)
        for idx, val in enumerate(self.fat):
            struct.pack_into("<I", fat_bytes, idx * 4, val)
        for f in range(NUM_FATS):
            off = (RESERVED_SECTORS + f * self.fat_sectors) * SECTOR_SIZE
            self.img[off : off + len(fat_bytes)] = fat_bytes
        return bytes(self.img)


def main() -> int:
    if len(sys.argv) < 4 or len(sys.argv) > 6:
        print(f"Usage: {sys.argv[0]} <esp.img> <size_mb> <src_dir> [allow-small] [label]", file=sys.stderr)
        return 2
    out_img = Path(sys.argv[1])
    size_mb = int(sys.argv[2])
    src_dir = Path(sys.argv[3])
    allow_small = len(sys.argv) >= 5 and sys.argv[4] in ("allow-small", "--allow-small")
    label = sys.argv[5] if len(sys.argv) >= 6 else (sys.argv[4] if len(sys.argv) == 5 and not allow_small else "LEXELL ESP ")
    if size_mb < 1 or not src_dir.is_dir():
        print("Invalid size_mb or src_dir", file=sys.stderr)
        return 2

    spc = 8 if size_mb >= 264 else (4 if size_mb >= 132 else (2 if size_mb >= 66 else 1))
    img = Fat32Image(size_mb * 2048, spc, allow_small, label)
    img.populate_dir(src_dir, img.root_cluster, None)
    out_img.write_bytes(img.finalize())
    return 0


if __name__ == "__main__":
    sys.exit(main())
