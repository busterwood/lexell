# Crash-Safe User-Space Storage, Filesystems & Bounded Caching (`lexfsd`)

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Traditional operating systems put hundreds of thousands of lines of filesystem parsers (`ext4`, `xfs`, `btrfs`) and an unbounded global page cache directly inside the privileged kernel. When a malformed disk image triggers a parser bug, the whole server panics. When the global page cache grows too large, background reclaim pauses spike tail latency and trigger surprise out-of-memory kills.

LexKernel takes the opposite approach: **zero lines of filesystem or page cache live in Ring 0**. Instead, persistent `ext4` and `ext2` storage runs in an isolated, restartable user-space service called **`lexfsd`** — and clean-room pure-Lexell CoW Btrfs runs over the same Ring-3 LexFS v5 SHM channel in **`lexbtrfsd`** (see [Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)](../../docs/lexkernel/btrfs.md)) — backed by bounded caches, zero-copy `SHARE_RO` memory sharing, and batched disk queues.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-ring3-fs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-ring3-fs-light.svg">
  <img alt="Diagram of LexKernel's Ring-3 lexfsd ext4 filesystem with a bounded 16 MiB Clock-LRU cache, zero-copy read-only mmap sharing, and 24-block batched disk I/O over a tiny core kernel" src="../../docs/charts/lexkernel-ring3-fs-light.svg">
</picture>

---

## Why move `ext4` and the page cache out of the kernel?

1. **A filesystem crash cannot bring down your server.**
   If `lexfsd` ever hits an unexpected bug or receives `SIGKILL`, LexKernel does not panic. The supervisor restarts `lexfsd` in milliseconds, replays the `ext4` JBD2 journal automatically, and resumes service with zero corruption (verified live in **Gate 34** and **Gate 41**, passing host `e2fsck -fn` with zero errors).
2. **Predictable memory and latency — no surprise OOM or cache-reclaim stalls.**
   `lexfsd` uses a fixed **16 MiB Clock-LRU cache** with an `O(1)` hash index. It never silently consumes all free server RAM and never freezes latency-sensitive apps to reclaim dirty pages.
3. **100% standard Linux `ext4` on disk.**
   Disks formatted with standard host `mke2fs -t ext4 -b 4096` (extents, 64-byte group descriptors, 256-byte inodes, Castagnoli `metadata_csum`, JBD2 v2/64-bit journaling) mount directly on LexKernel — and mount back cleanly on Linux.

---

## How it stays fast in user space

Moving a filesystem to user space historically meant slow copies and extra syscalls. LexKernel eliminates both:

- **Zero-copy `SHARE_RO` `mmap()`:** When an application maps a file read-only (`mmap(PROT_READ)`), LexKernel maps `lexfsd`'s cached physical frames directly into the caller's address space with hardware read-only protection — **0 bytes copied**. Any illegal write triggers a hardware `SIGSEGV`, protecting the cache across `fork()` and multiple readers.
- **24-block batched VirtIO-Blk I/O:** Instead of issuing one disk request per 4 KiB block, `lexfsd` batches up to **24 blocks per call** (`SYS_LEXELL_BLK_BATCH = 467`), while leaving **8 of 32 VirtIO queue slots permanently reserved** for urgent `QOS_LATENCY_SLA` database traffic.
- **`2 MiB` HugePages & Order-9 Buddy Memory:** LexKernel's per-core physical allocator coalesces frames up to **2 MiB (`MAP_HUGETLB`)**, cutting TLB misses for databases, `lexfsd` arenas, and large workloads.

---

## Measured impact (fixed 3.8 GHz KVM, vs. Linux 7.3.6)

| Workload | Pre-F2 Baseline | After F2 + P5 (`lexfsd` Clock-LRU + Deferred JBD2 + 256 KiB Batching) | Linux 7.3.6 | Result |
|---|---:|---:|---:|---|
| **`4K` create + write + `fsync` (6A)** | `22,193 µs` | **`1,563 µs`** | `1,640 µs` | **14.2× speedup — beats Linux** |
| **1 MiB sequential `ext4` read (6B)** | `8.30 ms` | **`0.16 ms`** | `0.40 ms` | **51.9× speedup — 2.5× faster than Linux** |
| **1 MiB sequential `ext4` write+`fsync` (6B)** | `524.55 ms` | **`5.88 ms`** | `2.44 ms` | **89.2× speedup** (`e2fsck -fn` clean) |
| **`stat` + `unlink` metadata (6C)** | `13,790 µs` | **`8 µs`** | `12 µs` | **1,724× speedup — beats Linux** |

Live cache statistics (`fs_cache_hits`, `fs_cache_misses`, `fs_pinned_ro_pages`) are visible in `/proc/lexkernel` and `Cached:` in `/proc/meminfo`.

---

*See also: [Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)](../../docs/lexkernel/btrfs.md) · [Ring-3 Cache Technical Spec](RING3_FS_CACHE.md) · [Hardware Driver Strategy & IOMMU Architecture](DRIVER_ARCHITECTURE.md) · [Verification & Live KVM Gate Matrix](VERIFICATION_AND_GATES.md)*
