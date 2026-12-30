# Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [User-Space Drivers & Storage](userspace-drivers-and-storage.md) · [Security Model & Known Limits](security-and-limits.md) · [Verification & Live KVM Gates](verification-and-gates.md)*

LexKernel ships a clean-room, Apache-2.0 **pure-Lexell Ring-3 Btrfs** implementation (**`lexbtrfsd`** + **`btrfsctl`**) written from the published Btrfs on-disk format specification with **zero lines of Btrfs parser or disk page cache in Ring 0**. It mounts standard Linux `mkfs.btrfs v7.3` volumes (and legacy layouts), preserves full interoperability with host `/usr/bin/btrfs check --readonly` and `/usr/bin/btrfs restore`, and runs over the same 32-slot LexFS v5 shared-memory channel used by `lexfsd` (`ext4`) and `lexfsd_native` (`LexFS`).

---

## 1. Clean-Room Architecture & Ring-0 Integration

### 1.1 Module Layout (`lexell/lexkernel/userspace/btrfs/`)

All 9 engine, daemon, and CLI modules compile natively with `lxlc -O` and **0 `--borrow-report` warnings** into standalone 100% static `ET_EXEC` binaries (`no PT_INTERP`, `no PT_DYNAMIC`):

| Module | Lines | Role |
|---|---:|---|
| [`btrfs_fmt.lxl`](../../lexkernel/userspace/btrfs/btrfs_fmt.lxl) | 1,979 | On-disk binary codecs, `BTRFS_SUPPORTED_INCOMPAT_MASK` (`0x077f`) & `BTRFS_SUPPORTED_COMPAT_RO_MASK` (`0x000b`), all 4 checksums (`CRC32C`, `XXHASH64`, `SHA-256`, `BLAKE2b-256`), CRC32C directory/extref/extent-ref hashes, backup-root rotation |
| [`btrfs_dev.lxl`](../../lexkernel/userspace/btrfs/btrfs_dev.lxl) | 1,188 | Block I/O (`pread`/`pwrite` on host, `SYS_LEXELL_BLK_BATCH = 1467` on LexKernel), persistent `2 MiB` aligned DMA arena, raw & GPT LBA-1 partition auto-detect, `SINGLE`/`DUP` chunk mapper & stripe failover, `BTRFS_WRITE_LOG` crash-replay capture |
| [`btrfs_cache.lxl`](../../lexkernel/userspace/btrfs/btrfs_cache.lxl) | 955 | Bounded two-tier cache: Tier A verified `NodeCache` (Clock-LRU + dirty pinning) and Tier B `4 KiB` page-aligned `PageCache` (Clock-LRU + zero-copy `SHARE_RO` pinning & safe CoW detach) |
| [`btrfs_tree.lxl`](../../lexkernel/userspace/btrfs/btrfs_tree.lxl) | 384 | Read-only B-tree walker (`searchExact`, `searchFloor`, `scanRange`) with cycle, depth, and key-order checks |
| [`btrfs_read.lxl`](../../lexkernel/userspace/btrfs/btrfs_read.lxl) | 4,696 | Mount & fail-closed feature validation, backup superblock failover, subvolume resolution, `vino` virtualization (`256..0x7ffe_ffff`), pure-Lexell `LZO1X-1`/`Zlib`/`Zstd` decompression, mandatory `CSUM_TREE` checks, POSIX read/write/xattr/orphan engine |
| [`btrfs_write.lxl`](../../lexkernel/userspace/btrfs/btrfs_write.lxl) | 5,217 | Crash-safe CoW transaction engine, raw-byte in-place leaf fast paths, multi-level splits/shrinks & cascading single-child root collapse, `EXTENT_TREE`/`CSUM_TREE`/`FREE_SPACE_TREE`/`BLOCK_GROUP_TREE` maintenance, `ZSTD`/`ZLIB` compression with 4 KiB entropy pre-screen, dynamic chunk growth, two-phase barrier commit |
| [`btrfs_cow.lxl`](../../lexkernel/userspace/btrfs/btrfs_cow.lxl) | 556 | Tier-2 CoW operations: `FICLONE`, `FICLONERANGE`, dynamic `RW`/`RO` subvolumes, and multi-level `RW`/`RO` snapshots |
| [`lexbtrfsd.lxl`](../../lexkernel/userspace/btrfs/lexbtrfsd.lxl) | 2,972 | Standalone static `ET_EXEC` Ring-3 LexFS v5 daemon (`lexbtrfsd.elf`, ~989 KiB): `OP_LOOKUP (1)`..`OP_MKNOD (35)`, POSIX DAC + supplementary GIDs + sticky bit + `openat2`, `OP_IOCTL` Btrfs superpowers, `flock`/`fcntl` lock manager, group `OP_SYNC` |
| [`btrfsctl.lxl`](../../lexkernel/userspace/btrfs/btrfsctl.lxl) | 340 | Standalone static `ET_EXEC` admin CLI (`btrfsctl.elf`, ~54 KiB, runs on LexKernel & Linux) |

*(Two additional pure-Lexell harnesses — `btrfs_read_cli.lxl` (899 lines) and `btrfs_fsx.lxl` (2,040 lines) — drive host/KVM differential testing, crash replay, and adversarial fuzzing.)*

### 1.2 Ring-0 LexFS v5 Channel Contract

`lexbtrfsd` mounts via `SYS_LEXELL_FS_MOUNT (1465)` / `SYS_LEXELL_FS_POLL (1466)` over the 32-slot pipelined LexFS v5 SHM ring (`LEXFS_SHM_VERSION_V5 = 5`), with no Btrfs-specific code in Ring 0:

- **32-bit VFS handles + 64-bit `(st_dev, st_ino)` sideband:** Because multiple Btrfs subvolumes can each hold an inode with identical `objectid` (e.g. `256`/`257`), `btrfs_read.lxl` virtualizes every `(rootId, objectid)` pair to a unique 32-bit `vino` handle (`256..0x7ffe_ffff`) for Ring-0 VFS caching, while returning each subvolume's authentic 64-bit `st_dev` (deterministic minor per `rootId`) and 64-bit `st_ino` via `LEXFS_STAT_EXT64_MAGIC` (`0x53543634`) plus nanosecond timestamps via `LEXFS_STAT_TIMES_MAGIC` (`0x54534D50`).
- **Dynamic `statfs` publication:** `lexbtrfsd` publishes live `BTRFS_SUPER_MAGIC` (`0x9123683e`), block size, total blocks, and free/available blocks directly into the SHM `statfs` block (`LEXFS_STATFS_MAGIC = 0x53465335`).
- **`OP_IOCTL (29)` FD & credential translation:** Ring 0 translates file descriptors and caller credentials into `OP_IOCTL` payloads, enabling standard Linux ioctls (`FICLONE`, `FICLONERANGE`, `BTRFS_IOC_SUBVOL_CREATE[_V2]`, `BTRFS_IOC_SNAP_CREATE[_V2]`, `BTRFS_IOC_SYNC`) without Ring-0 filesystem knowledge.

---

## 2. Caching, Batched DMA, Crash Durability & Self-Healing

### 2.1 Two-Tier Bounded Cache (`btrfs_cache.lxl`)
- **Tier A — Verified Metadata `NodeCache`:** Fixed `512`-slot Clock-LRU hash table keyed by `logicalBytenr: u64`. Each metadata node is checksum-, `bytenr`-, `fsid`/`metadata_uuid`-, `level`-, and key-order-verified once on load (automatically failing over across `DUP` mirror stripes on I/O or checksum mismatch). Dirty nodes allocated in the active transaction are pinned in place until commit and written directly without re-allocation.
- **Tier B — 4 KiB Decoded `PageCache` (`SHARE_RO`):** Contiguous `4 KiB`-aligned anonymous `mmap` arena (`--cache-mb 1..256`, default `16 MiB`) indexed by `(vino, pageIdx)` with Clock-LRU eviction and cold sequential readahead (up to 64 pages). Both `OP_GET_CACHE_PAGES (18)` and `LEXFS_READ_F_WANT_PIN` return `4 KiB`-aligned page VAs for Ring-0 zero-copy `SHARE_RO` `mmap` and `execve` — **even for Zstd/Zlib/LZO-compressed or inline files** — capping pinned `SHARE_RO` frames at **50% of `PageCache` slots** (`numSlots / 2`). On any CoW write or truncation, pinned `SHARE_RO` slots are detached from the hash index without mutating the underlying physical frame in place so existing read-only mappers never observe torn data.

### 2.2 Persistent `2 MiB` `SYS_LEXELL_BLK_BATCH` DMA Arena (`btrfs_dev.lxl`)
On LexKernel, `btrfs_dev.lxl` maps a persistent `2 MiB` data arena (`512 × 4 KiB` pages) alongside a `12 KiB` descriptor ring (`512 × 24 B`), staging multi-sector reads, dual-stripe `DUP` writes, and commit flushes into single `SYS_LEXELL_BLK_BATCH (1467)` syscalls while forwarding the caller's WLM QoS class (`QOS_LATENCY_SLA` / `QOS_INTERACTIVE` / `QOS_BATCH_BG`) so the kernel's 25% NVMe/VirtIO headroom reservation is honored end-to-end.

### 2.3 Two-Phase Barrier CoW Commit & Startup `ORPHAN_ITEM` Self-Healing
Every transaction commit (`OP_SYNC`, `fsync`/`fdatasync`, bounded dirty auto-commit at `256` ops / `16 MiB`, or clean `OP_SHUTDOWN`/`SIGTERM`) follows a strict two-phase barrier protocol:
1. **Phase 1 (New Blocks + Barrier 1):** Allocate fresh copy-on-write data extents and metadata blocks (never overwriting blocks belonging to the previous committed generation; freed blocks from prior generations stay pinned in `pinnedFreedSpans` until post-commit), update `EXTENT_TREE`, `CSUM_TREE`, `FREE_SPACE_TREE`, `BLOCK_GROUP_TREE`, `ROOT_TREE`, `DEV_TREE`, and `CHUNK_TREE`, write every new data/metadata block across all stripes, and issue an explicit device flush barrier (`VIRTIO_BLK_F_FLUSH` / NVMe `FLUSH` / host `fdatasync`).
2. **Phase 2 (Superblock Switch + Barrier 2):** Rotate the 4-slot backup root ring, write the new checksummed primary superblock (`+64 KiB`) and mirror superblock (`+64 MiB`, plus `+256 GiB` when applicable), and issue a second flush barrier.
3. **Crash & Orphan Self-Healing:** On mount, primary superblock corruption automatically fails over to the `+64 MiB` / `+256 GiB` mirror; single-leg `DUP` metadata corruption automatically fails over to the healthy mirror stripe; and writable mounts run `purgeStartupOrphans()` to reclaim any open-unlinked `ORPHAN_ITEM` inodes left behind by an abrupt power loss (`SIGKILL`).

---

## 3. CLI Reference

### 3.1 `lexbtrfsd` Daemon
```bash
lexbtrfsd [OPTIONS] [DEVICE]
```

| Flag | Default | Description |
|---|---|---|
| `--mount <path>` | `/mnt` | Mount point registered via `SYS_LEXELL_FS_MOUNT` (must start with `/`, `< 220` bytes) |
| `--cache-mb <1..256>` | `16` | Bounded `PageCache` size in MiB (up to 50% may be `SHARE_RO`-pinned) |
| `--compress <none\|zstd\|zlib>` | `zstd` | Write compression codec (`none` / `no` disables compression; 4 KiB entropy pre-screen skips incompressible writes automatically) |
| `--compress-level <N>` | `1` (`zstd`), `6` (`zlib`), `0` (`none`) | Compression level override for the selected write codec |
| `--ro` | off (RW) | Mount read-only (permits unknown `compat_ro` flags per the Btrfs spec) |
| `--sync-always` | off | Force an immediate two-phase barrier commit after every mutating op |
| `[DEVICE]` | auto (`/dev/vda`, USB `/dev/sda`, or `/dev/nvme0n1`) | Block device or disk image path (auto-detects raw Btrfs or GPT partition) |

### 3.2 `btrfsctl` Admin CLI
```bash
btrfsctl subvol create [-r] <target_path>                # BTRFS_IOC_SUBVOL_CREATE_V2
btrfsctl subvol snapshot [-r] <src_subvol_dir> <target>  # BTRFS_IOC_SNAP_CREATE_V2 (-r = read-only)
btrfsctl reflink <src_file> <dst_file>                   # FICLONE zero-copy extent clone
btrfsctl sync <mount_path>                               # BTRFS_IOC_SYNC two-phase commit
btrfsctl statfs <mount_path>                             # Prints f_type (0x9123683e), bsize, blocks, bfree, bavail
```

### 3.3 `lexkernel-run` Quick Start
```bash
# Boot a 2-vCPU KVM VM with a fresh mkfs.btrfs root volume on /mnt and run host `btrfs check --readonly` on exit
lexell/lexkernel/scripts/lexkernel-run --cpus 2 --mem 512M --fs btrfs --fsck /usr/bin/env
```

---

## 4. Supported Features vs. Explicit Limits & Non-Goals

### 4.1 Supported Features

| Category | Verified Support |
|---|---|
| **Geometry & Profiles** | Single-device raw images & GPT partitions (`partOffset` auto-detect); `sectorsize = 4096`; `nodesize` `4 KiB–64 KiB` (power of two); `SINGLE` & `DUP` profiles with automatic mirror read failover, dual-stripe writes, backup superblock failover (`+64 MiB`/`+256 GiB`), and dynamic `DATA`/`METADATA` chunk growth |
| **Checksums** | All 4 Btrfs algorithms (`CRC32C`, `XXHASH64`, `SHA-256`, `BLAKE2b-256`) on superblocks, metadata nodes, and `CSUM_TREE` data sectors |
| **Compression** | `NONE`, `ZSTD` (RFC 8878), and `ZLIB` (RFC 1950) **read & write**; pure-Lexell `LZO1X-1` **read-only** |
| **On-Disk Feature Flags** | All `mkfs.btrfs v7.3` defaults (`block-group-tree`, `free-space-tree`, `no-holes`, `skinny-metadata`, `extref`, `big-metadata`, `default-subvol`, `metadata-uuid`) **plus** legacy layouts (`^block-group-tree`, `^no-holes`, `^skinny-metadata`, `^free-space-tree`) |
| **CoW Superpowers** | `FICLONE` & `FICLONERANGE` (whole-file, sub-range, intra-file, cross-subvolume, partial CoW split); dynamic `RW`/`RO` subvolumes (`BTRFS_IOC_SUBVOL_CREATE[_V2]`) and multi-level `RW`/`RO` snapshots (`BTRFS_IOC_SNAP_CREATE[_V2]`) |
| **POSIX & VM Integration** | Zero-copy `SHARE_RO` `mmap` & `execve` (including on compressed/inline files); writable `MAP_SHARED` + `msync`; `fallocate` (`0`, `KEEP_SIZE`, `PUNCH_HOLE`); xattrs (`get`/`set`/`list`/`remove`, hash-colliding buckets); `flock` & byte-range `fcntl` with `SIGKILL` cleanup; `openat2` (`RESOLVE_NO_XDEV` across subvolume `st_dev`); POSIX DAC, supplementary GIDs, `S_ISUID`, `S_ISGID`, and sticky bit |

### 4.2 Explicit Limits & Unsupported Features (Fail-Closed)

Writable mounts fail closed with `BtrfsError.UnsupportedFeature` (`EOPNOTSUPP`) rather than risking silent on-disk corruption:

| Area | Explicit Limit / Fail-Closed Rule |
|---|---|
| **Device Topology** | **Single-device only** (`num_devices == 1`). Multi-disk `RAID0`/`RAID1`/`RAID1C3`/`RAID1C4`/`RAID10`/`RAID5`/`RAID6` and online `device add`/`delete`/`replace` are not supported; writable mount rejects `sb.numDevices != 1`. |
| **Unsupported `incompat` Flags** | All mounts reject `ZONED`, `RAID56`, `RAID1C34`, `EXTENT_TREE_V2`, `REMAP_TREE`, `RAID_STRIPE_TREE`, and any bit outside `BTRFS_SUPPORTED_INCOMPAT_MASK` (`0x077f`). |
| **Writable-Mount Guards (`mountBtrfs`)** | Writable mounts (`opts.writable == true`) fail closed with `UnsupportedFeature` on: (1) `sb.numDevices != 1`, (2) `sb.logRoot != 0` (unreplayed Linux fast-fsync `LOG_TREE`), (3) `INCOMPAT_MIXED_GROUPS` (`mkfs.btrfs -M`, `0x0004`), and (4) any `compat_ro` bit outside `BTRFS_SUPPORTED_COMPAT_RO_MASK` (`0x000b`: `FREE_SPACE_TREE`, `FREE_SPACE_TREE_VALID`, `BLOCK_GROUP_TREE` — e.g. `VERITY` `0x0004` or `SIMPLE_QUOTA`). Read-only mounts (`--ro`) permit unknown `compat_ro` bits per the Btrfs specification. |
| **Block & Extent Geometry** | `sectorsize = 4096` only (`!= 4096` rejected); max compressed extent `128 KiB` (`BTRFS_MAX_COMPRESSED_EXTENT`); `LZO` is **read-only** (writes use `none`/`zstd`/`zlib`). |
| **Non-Goals (Current Scope)** | No subvolume deletion (`BTRFS_IOC_SNAP_DESTROY`), `qgroups`, `send`/`receive`, online `balance`/`scrub`/`defrag`, or separate `LOG_TREE` fast-fsync journal (every `fsync`/`fdatasync` performs a full CoW transaction commit). |
| **Bounded Daemon Limits** | `PageCache`: `--cache-mb 1..256` (default `16 MiB`), max **50%** `SHARE_RO`-pinned; `NodeCache`: `512` slots; active handles per mount: `u32` `vino` range `256..0x7ffe_ffff` (~`2.15B` active handles within the 32-bit kernel VFS handle width); xattr I/O: `64 KiB` `LEXFS_DATA_MAX` further bounded by on-disk leaf size; lock manager: `512` `flock` entries, `512` `fcntl` locks, `256` blocked waiters; SHM `pad0` credential transport: 16-bit `uid`/`gid` (`0..65535`). |

---

## 5. Live 2-vCPU KVM Benchmarks (`benchmarks/bench_lexfs.py`)

Measured as **3-run medians** on an AMD Ryzen 7 8745HS (`2-vCPU`, `512 MiB` QEMU/KVM via `lexkernel-run --fs <fs>`) running the identical static musl C benchmark binary across Ring-3 `ext4` (`lexfsd`), Ring-3 `btrfs` (`lexbtrfsd`, pre-tuning baseline vs. post-Step-2 tuned), and Ring-3 `LexFS` (`lexfsd_native`, full CNSA 2.0 always on):

| Workload | KVM `btrfs` (Pre-Tuning) | **KVM `btrfs` (Tuned)** | Btrfs Gain | KVM `ext4` (C, unenc) | KVM `lexfs` (CNSA 2.0) |
|---|---:|---:|---:|---:|---:|
| **Create 4K + `fsync` P50** (µs) ↓ | 2,407.0 | **1,568.8** | **1.53×** | 711.0 | 664.4 |
| **Create 4K + `fsync` P99** (µs) ↓ | 3,357.5 | **2,883.1** | **1.16×** | 1,759.2 | 1,290.8 |
| **Seq Write 4M + `fsync`** (MB/s) ↑ | 169.9 | **412.6** | **2.43×** | 1,160.6 | 519.0 |
| **Seq Read 4M cold** (MB/s) ↑ | 168.8 | **3,249.5** | **19.25×** | 5,616.4 | 5,596.4 |
| **Seq Read 4M warm** (MB/s) ↑ | 8,381.2 | **10,724.3** | **1.28×** | 11,312.4 | 11,691.8 |
| **Rand Read 8K DB** (IOPS / P50) ↑ | 1,036,781 / 0.7 µs | **1,104,975 / 0.7 µs** | **1.07×** | 1,160,267 / 0.7 µs | 1,078,393 / 0.7 µs |
| **Rand Write 8K + `fdatasync`** (IOPS / P50) ↑ | 333.3 / 3,004.6 µs | **544.6 / 1,772.6 µs** | **1.63× / 1.70×** | 1,545.7 / 641.3 µs | 1,419.2 / 675.2 µs |
| **`mmap SHARE_RO` 4M** (MB/s) ↑ | 174.0 | **7,161.7** | **41.16×** | 8,819.1 | 8,216.2 |
| **`stat()` P50** (µs) ↓ | 1.2 | **1.6** | ~parity | 1.6 | 1.6 |
| **`readdir()` P50** (µs) ↓ | 18.7 | **16.6** | **1.13×** | 8.7 | 10.2 |
| **`unlink()` P50** (µs) ↓ | 193.8 | **37.7** | **5.14×** | 6.3 | 12.0 |

**Key Step-2 optimizations behind the tuned numbers:**
- Persistent `2 MiB` aligned `SYS_LEXELL_BLK_BATCH` DMA arena + cold sequential readahead (64 pages) + zero-copy VA reads into `PageCache` (**20.3×** cold read, **41.1×** `mmap SHARE_RO`).
- Raw-byte in-place leaf put/delete fast paths (0 `LeafEntry` allocations on already-CoW'd paths) + single-scan `purgeInodeCompletely` (**5.15×** `unlink`).
- Sub-microsecond 4 KiB entropy/LZ pre-screen bypassing Zstd/Zlib on incompressible data + incremental `NO_HOLES` `nbytes` accounting + batched multi-stripe `DUP` writes (**2.32×** sequential write, **1.59×** random sync write).

---

## 6. Verification Gates

Every change is verified across 7 suites with **0 `--borrow-report` warnings**, **0 `LXL_CHECK=1` memory leaks**, **0 leaked Ring-0 physical frames**, and host **`/usr/bin/btrfs check --readonly == 0`** + **`/usr/bin/btrfs restore -S -s -m -x`** byte-exact parity:

| Suite | Coverage |
|---|---|
| [`test_btrfs_phase1_read.py`](../../lexkernel/tests/test_btrfs_phase1_read.py) | RFC 7693 BLAKE2b-256 & CRC32C self-tests; `none`/`zstd`/`zlib`/`lzo` read matrix; all 4 checksums; v7.3 & legacy feature flags; `4K`/`32K` `nodesize`; GPT Partition 2 auto-detect; nested & default subvolumes; backup superblock & `DUP` self-healing |
| [`test_btrfs_phase2_write.py`](../../lexkernel/tests/test_btrfs_phase2_write.py) | Full POSIX write lifecycle, mid-extent CoW slicing, `fallocate` (`PREALLOC`/`PUNCH_HOLE`), open-unlinked orphans, multi-level B-tree splits & cascading root collapse (`level >= 2 → 0`), `ZSTD`/`ZLIB` write compression, `24 MiB` dynamic chunk growth, all 4 checksums |
| [`test_btrfs_phase3_cow.py`](../../lexkernel/tests/test_btrfs_phase3_cow.py) | `FICLONE`, `FICLONERANGE` (sub-range, intra-file, cross-subvol, keyed overflow), dynamic nested `RW`/`RO` subvolumes, `UUID_TREE`, multi-level 365-file snapshots (`16K` & `4K` deep trees) |
| [`test_btrfs_torture.py`](../../lexkernel/tests/test_btrfs_torture.py) | Multi-seed/multi-profile host `btrfs_fsx` + byte-exact `btrfs restore` diff; live 2-vCPU KVM `btrfs_fsx posix` (400 ops); deterministic `BTRFS_WRITE_LOG` barrier & 24 randomized torn/reordered crash replays; **23 adversarial & fail-closed fuzz vectors** (incl. `num_devices=2`, dirty `log_root`, `MIXED_GROUPS`, `compat_ro=VERITY` RW reject + RO allow) |
| [`test_btrfs_posix_conformance.py`](../../lexkernel/tests/test_btrfs_posix_conformance.py) | `515` live KVM POSIX/subvolume/DAC/`openat2`/`S_ISUID`/`S_ISGID`/sticky-bit assertions on Btrfs + `441`-assertion cross-filesystem `ext4` parity |
| [`test_kvm_btrfs.py`](../../lexkernel/tests/test_kvm_btrfs.py) | Static `ET_EXEC` & 0-borrow-warning gate; primary `/mnt` Zstd SMP + `SHARE_RO` `mmap` + `execve` + `btrfsctl` boot; dual `ext4` (`/mnt`) + `btrfs` (`/btrfs`) + Ring-3 `SIGKILL` self-heal; 3× hard QEMU `SIGKILL` power-loss durability (`0` leaked Ring-0 frames) |
| [`test_blk_batch_qos.py`](../../lexkernel/tests/test_blk_batch_qos.py) | Multi-queue MSI-X NVMe `SYS_LEXELL_BLK_BATCH` enclave QoS propagation & 25% headroom reservation gate |

```bash
# Reproduce all Btrfs & QoS verification gates + 3-run median benchmark
for t in \
  lexell/lexkernel/tests/test_btrfs_phase1_read.py \
  lexell/lexkernel/tests/test_btrfs_phase2_write.py \
  lexell/lexkernel/tests/test_btrfs_phase3_cow.py \
  lexell/lexkernel/tests/test_btrfs_torture.py \
  lexell/lexkernel/tests/test_btrfs_posix_conformance.py \
  lexell/lexkernel/tests/test_kvm_btrfs.py \
  lexell/lexkernel/tests/test_blk_batch_qos.py; do
  python3 "$t"
done
python3 lexell/lexkernel/benchmarks/bench_lexfs.py --fs ext4,btrfs,lexfs --runs 3
```
