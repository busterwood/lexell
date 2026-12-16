# LexKernel Storage Spec: Ring-3 `ext2`/`ext4` Bounded Clock-LRU Cache & Zero-Copy `SHARE_RO` `mmap`

**Context:** Accompanying Ring-3 `lexfsd` (`ext2` + crash-safe `ext4` + JBD2).  
**Core Mandate:** Keep Ring 0 **100% page-cache-free forever** (zero background writeback threads, zero `kswapd` stalls, zero database double-buffering). Implement a bounded, write-through Clock-LRU block cache directly inside the Ring-3 `lexfsd` daemon, paired with kernel-managed cross-core zero-copy `SHARE_RO` (`PTE_EXT_RO`) physical page sharing for shared libraries and executables.

## 1. Architectural Invariants
1. **Zero Ring-0 Page Cache:** `kernel.elf` never caches filesystem blocks, never steals free RAM behind apps' backs, and never runs background dirty-page writeback timers.
2. **Database Bypass (`LexDB`):** Native data engines (`LexDB`, `lexdb_disk.lxl`) talk directly to NVMe / `virtio-blk` partitions via `SYS_LEXELL_SETUP_RINGS` `LexRing` DMA arenas with zero VFS overhead and zero double-buffering.
3. **Explicit Bounded Budget in Ring 3:** `lexfsd` pre-allocates a fixed, configurable DMA-pinned cache arena at startup (default `32 MiB` = `8,192` × 4 KiB slots; configurable via boot/init arg) so its memory footprint is 100% deterministic and visible in `/proc/meminfo` and `htop`.

## 2. Data Layout Inside Ring-3 `lexfsd`
- Pre-pin a contiguous `32 MiB` (`8,192` pages) cache arena alongside `16,384` power-of-two hash buckets (`fastHashU64(blockNo4k) & HASH_MASK`) and `8,192` `CacheSlotMeta` entries (`blockNo4k`, `pinCount`, `refBit`, `valid`, `hashNext`), allocated once at startup with zero heap thrashing.
- O(1) lookup: on cache hit, set `refBit = 1` and serve directly from `cacheArenaBase + (slot * 4096)` with **zero disk I/O**.

## 3. Eviction, Pipelined `lexring` DMA & Write-Through Semantics
- **Clock (Second-Chance) Eviction (`allocCacheSlot`):** Sweep `clockHand` (`0..8191`): claim invalid slots immediately; skip `pinCount > 0`; clear `refBit = 1 -> 0`; evict `refBit == 0 && pinCount == 0` (fallback to transient scratch slot if 100% pinned).
- **Batched `lexring` DMA (`SYS_LEXELL_SETUP_RINGS = 450`):** Replace single-block 4 KiB POSIX `pread`/`pwrite` with batched `LXL_OP_BLK_READ_4K` / `LXL_OP_BLK_WRITE_4K` (up to 24–32 blocks in flight per doorbell flush).
- **Write-Through Crash Consistency & Pipelined JBD2:** Submit JBD2 descriptor + dirty metadata blocks in one parallel `lexring` batch, await CQE barrier, then write the single 4 KiB JBD2 commit block (cutting per-tx disk latency from `K * RTT` to `2 * RTT` while preserving 100% `e2fsck -fn` crash ordering). Optional `async_batch` mount mode tags dirty flushes with `EnclaveTag { qosClass: QOS_BATCH_BG }` so Ring 0's 8 SLA-reserved DMA slots are never starved.

## 4. Zero-Copy Shared Libraries & Executables (Cross-Core `SHARE_RO`)
- For page-aligned read-only file `mmap(..., PROT_READ [| PROT_EXEC], MAP_PRIVATE, fd, offset)` off `/mnt`: `lexfsd` ensures blocks are resident in `cacheArena`, bumps `pinCount += 1`, and returns their physical frame references (`OP_GET_CACHE_PAGES`) so Ring 0 maps them directly via kernel-managed cross-core `SHARE_RO` (`PTE_EXT_RO`) into the requesting `Tcb`.
- Multiple processes loading `libc.so.6`, `busybox`, `python3`, or `lexdb` share the exact same physical 4 KiB frames (`PTE_PRESENT | PTE_USER`, no `PTE_WRITABLE`). Writable `MAP_PRIVATE` segments (`.data`/`.got.plt`) use COW / private copies and never mutate shared `cacheArena` frames.

## 5. Observability & Verification Gate
- Report `lexfsd` cache bytes under `Cached:` in `/proc/meminfo` (lighting up `htop`'s cache bar) and export `fs_cache_hits`, `fs_cache_misses`, `fs_pinned_ro_pages` in `/proc/lexkernel`.
- **Verification Gate (`Gate 41`):**
  - Cold vs. warm read off `/mnt` (`ext4`/`ext2`): warm invocation triggers `0` `virtio_blk` read IOPS (100% Ring-3 Clock-LRU cache hits) and runs `> 3×` faster.
  - Hardware RO write-protection proof: writing to a `SHARE_RO`-mapped cached page traps with `SIGSEGV` without corrupting cached data for subsequent readers.
  - Crash-restart proof: `SIGKILL` `lexfsd` mid-session -> respawn -> remount `/mnt` -> `e2fsck -fn` exit 0 and `0` leaked Ring-0 frames.
  - **Suite 6 target:** 1 MiB `ext4` write drops from `518 ms` to `< 25 ms`, warm 1 MiB read `< 2 ms`.
