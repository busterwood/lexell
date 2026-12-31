# LexFS

**One clean, post-quantum, copy-on-write filesystem built from first principles for [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md) — starting with a lean, provable single-server core and extending cleanly across decades and clusters without forklift migrations.**

> [!NOTE]
> **Implementation Status:** **LexFS Core v1 is now implemented, benchmarked, and verified** alongside Ring-3 `ext4` (`lexfsd`) and Ring-3 `btrfs` (`lexbtrfsd`) — shipping `lexfsd_native`, `lexfsctl`, clean-room `lexfs-verify`, and `lexkernel-run --fs lexfs --fsck` (`13,922` engine LOC across `userspace/lexfs/*.lxl`, `15,552` total including CLI/verifier/fsx, **0 `--borrow-report` warnings**).
> - **Core v1 (Shipped):** Universal single-server POSIX CoW B+tree engine, 2-barrier crash safety + per-dataset chained ZIL, CNSA 2.0 encryption (`ML-KEM-1024` + `ML-DSA-87` signed Uberblocks + `HKDF-SHA-384` Epoch DEK + `AES-256-GCM`) with lock-free 2-vCPU **Crypto Worker Cell**, `orgId` + `teamId` QoS & O(1) quotas, writable `cas` containers + scoped `SHARE_RO`, 128-bit `FileHandle` syscalls (`name_to_handle_at`/`open_by_handle_at`), deterministic `mount_generation` shard-crash poisoning, and online pool `add`/`drain`/`retire` + unshared-zone compaction.
> - **Headline Speed (Full CNSA 2.0 On):** On identical 2-vCPU KVM hardware (`benchmarks/bench_lexfs.py`, 3-run median), LexFS beats unencrypted C `ext4` on **4 workloads** — `Create 4K + fsync` P50/P99 (`681.4` / `1,351.5 µs` vs `693.0` / `4,131.0 µs`, **3.06×** tighter P99), warm `Seq Read 4M` (`11,678` vs `11,283 MB/s`), and `stat()` P50 (`1.2` vs `1.8 µs`), while hitting **95.3%** of unencrypted `ext4` cold read (`5,076` vs `5,328 MB/s`) and **94%** of `ext4` random sync write (`1,497` vs `1,594 IOPS`); outperforms tuned KVM `btrfs` by **1.06×–2.67×** across write/read/mmap/fsync/readdir/unlink workloads (**`778.2`** vs `424.3 MB/s` `Seq Write 4M + fsync`, **1.83×**, **29.4×** initial Core v1 via ZFS-style Indirect ZIL + stitched VAES-512/VPCLMULQDQ AES-256-GCM + zero-copy `ArenaBuf` `PageCache`; `2.40×` `Create 4K + fsync`, `2.67×` `Rand Write 8K + fdatasync`, `1.53×` cold read, `1.63×` `readdir`, `1.56×` `unlink`); and beats bare-metal host Linux 7.3 C `btrfs` on cold 4M read (**1.84×**) while tying `readdir` (`9.9 µs`). See [Performance and Benchmarks](#performance-and-benchmarks).
> - **Ring-0 Multi-Org ABI Scale (`#3`, Shipped):** Full 64-bit `ino: u64` end-to-end across SHM v6 sidecar (`+1792`), `CoreLexFsCache`, `FdLexFsExt`, `SharedFileMap`, `SCM_RIGHTS`, and `PTE_FILE_RO` (`FileRoObj`); live per-dataset `OP_STATFS` (`36`) / `REQ_STATFS` (`41`) with v5 fallback; `ServiceCtx.orgId`, two-level `Org → Team → WLM` fair scheduling (`diskq`/`txq`), and 256-team ceiling across `tcb`/`cpuq`/`diskq`/`txq`/`netpol` (`VIP_F_HAS_TEAM_MASK256`); `256`-mount multiplexing (`LEXFS_MOUNT_F_DATASET_ATTACH`) over bounded Ring-3 shards; multi-shard `(datasetId, ino64)` `CoreLexFsCache` across `slot > 0` and AP cores; and up to `16 MiB` VFIO DMA apertures (`64 MiB` VA stride, multi-page remote PFN directory) — verified in live 2-vCPU KVM (`tests/test_ring0_abi_scale.py`, 0 leaked frames).
> - **Extension A: `LexPlex` Cluster Storage & Ring-0 DMA Fencing (Shipped):** Lock-free Ring-0 `lease_expiry_tsc` DMA fencing (`SYS_LEXELL_BLK_LEASE = 1486`, `BlkLeaseSlot` order-1 table, NVMe command-timeout guard band, fail-closed `-ESTALE` across `pwrite`/`write`/`SYS_LEXELL_BLK_BATCH`/`BLKDISCARD`/`lexring` NVMe & VirtIO paths, verified in live 2-vCPU KVM `tests/test_lexfs_ext_a_fencing_kvm.py` with 0 stale bytes on flash and 0 leaked frames); Ring-3 replication & failover engine (`userspace/lexfs/lexfs_repl.lxl`) supporting `rpo0-strict` (`FROZEN_RPO0`) vs `availability-first` (`DEGRADED_SOLO`), `warm` (`~4.2–4.7 ms` promotion) vs `zero-knowledge` (0 plaintext keys until authenticated release) standbys, bounded 10% `CATCHUP` delta watermark + automatic full Merkle snapshot resync, `QUARANTINED_DIVERGENT` stale-primary preservation, Plex-wide bit-rot self-heal, and lock-free cross-node immutable snapshot reads; plus replicated Raft ICF Dataset Catalog & `ML-DSA-87` signed `OrgGrant` → `TeamGrant` delegation (`userspace/lexfs/lexfs_catalog.lxl`), verified with **0 `--borrow-report` warnings**, `LXL_CHECK=1` (0 leaks), exhaustive failover/split-window nonce oracle (`0` duplicates), and clean-room `lexfs-verify == 0` (`tests/test_lexfs_ext_a_cluster.py`).
> - **Next (Modular Extensions B / C):** Compliance/DR (dual-clock WORM + `legal_hold` + HSM/KMIP crypto-shredding + `lexfs send/recv` + GDGs, Ext B) and advanced hardware/fleet polish (NVMe FDP / calibrated SLC pacing + live shard hot-swap + `beadm` + `LMS` boot verify + selective `defrag`, Ext C) — enabled via on-disk feature flags with **zero disk reformat or ABI break**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexfs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexfs-bench-light.svg">
  <img alt="LexFS Core v1 (full CNSA 2.0) benchmark comparison against KVM ext4, KVM btrfs, and bare-metal Linux 7.3 btrfs across throughput and latency" src="lexell/docs/charts/lexfs-bench-light.svg">
</picture>

---

Modern server storage is an accidental stack of six separate layers that do not understand each other: a POSIX filesystem (`ext4`, `xfs`, `btrfs`), block encryption (`dm-crypt`/LUKS), container layering (`overlayfs` + tarballs), a database's own crash-protection workarounds (`full_page_writes`, doublewrite buffers), a cluster storage daemon (Ceph/NFS/Rook), and external backup/snapshot tooling.

That layered compromise creates five everyday operational problems:

- **Storage is blind to organisations, teams, and workloads** — flat per-team shares can be gamed by splitting one organisation into many teams; a single runaway `batch` job can fill a shared NVMe pool (`ENOSPC`), flush the global page cache, and spike foreground database latency for every neighbour.
- **Databases, containers, and logs fight POSIX** — non-CoW databases write every page twice to survive torn 4 KiB blocks; containers unpack duplicate tarballs onto `overlayfs` (or fall back to read-only hardlink trees); log engines share flash erase blocks with cold static data — yet pushing application schemas into the filesystem creates even worse migration lock-in.
- **Filesystems degrade with age and fight hardware lifecycles** — copy-on-write filesystems benchmark well on an empty drive and slow down 3×–10× at 80% full, while drive swaps, capacity growth, format upgrades, cipher transitions, and silent bit-rot force maintenance windows and forklift migrations.
- **Security lags the post-quantum timeline** — classical key wrapping exposes stolen drives and backups to "harvest now, decrypt later" attacks, while multi-tenant isolation relies on fragile host permissions instead of cryptographic boundaries.
- **Cluster failover forces a bad trade-off** — teams choose between 30-second cold restarts on node failure or distributed POSIX lock managers that destroy tail latency and invite split-brain.

**LexFS** solves all five with **one universal copy-on-write byte-stream engine** — combining proven mainframe storage discipline (**IBM DFSMS policies, Generation Data Groups, ICF Catalogs, WLM isolation**) with classic open systems design (**Plan 9 Venti & `Qid` handles, shadow paging, Merkle trees, `S3-FIFO`, Raft leases**) on top of LexKernel's zero-lock Ring-3 architecture and LexPlex's 3-to-16-server Sysplex model.

[Design Principles](#design-principles) · [Where Each Feature Lives](#where-each-feature-lives-lexkernel-vs-lexfs-vs-lexplex) · [Part I: Lean Core v1](#part-i-lean-core-v1-single-path-provable-foundation) · [1. Universal CoW Engine & Kernel Integration](#1-one-universal-cow-engine-and-kernel-integration) · [2. Crash Safety & CNSA 2.0 Core](#2-airtight-crash-safety-and-cnsa-20-crypto-core) · [3. Org & Team QoS, O(1) Quotas & Live Pool Ops](#3-org-and-team-qos-o1-quotas-and-zero-downtime-disk-ops) · [Performance & Benchmarks](#performance-and-benchmarks) · [Part II: Modular Extensions](#part-ii-modular-extensions-zero-format-breakage) · [4. Extension A: LexPlex Cluster Failover](#4-extension-a-lexplex-cluster-storage-316-servers) · [5. Extension B: Compliance & Air-Gapped DR](#5-extension-b-compliance-archival-and-air-gapped-dr) · [6. Extension C: Hardware & Fleet Polish](#6-extension-c-advanced-hardware-and-fleet-polish) · [7. Patent Hygiene](#7-clean-room-and-patent-hygiene) · [Comparison](#at-a-glance-traditional-linux-storage-stack-vs-lexfs) · [8. Rollout & ext4/btrfs](#8-relationship-to-ext4-and-btrfs)

---

## Design Principles

Every decision in LexFS follows six non-negotiable rules:

1. **One universal byte-stream CoW engine — zero schemas in the filesystem:** Schema evolution belongs in databases ([LexDB](LEXDB.md), PostgreSQL) and applications, *never* in the filesystem. Instead of typed record formats or four separate storage engines, LexFS has **one** POSIX CoW B+tree parameterized by three schema-free physical policies (`block_size`, `temperature`, `mode`) — one format to verify, compact, replicate, and support for 30 years.
2. **Defend against the Second-System Effect (Lean Core v1, Extensible Format):** Lock down the **on-disk format, crash invariants, crypto envelope, and Ring-0 ABI** in Core v1 using `compat`/`ro_compat`/`incompat` feature flags so extensions never force a reformat — while keeping Core v1 strictly single-path (one ZIL format, one encryption profile, unshared-zone compaction only, zero cluster/WORM/HSM sprawl).
3. **Zero locks, single-writer shards, tiny Ring 0:** Each dataset is a single-writer CoW B+tree running in Ring 3 with exclusive ownership of its `16 MiB` zones — zero Ring-0 filesystem parsers, zero internal CPU locks, and a fault in one shard restarts *only* that shard.
4. **Standalone first, cluster-ready without rewrites:** A single [LexKernel](LEXKERNEL.md) server gets full CoW snapshots, CNSA 2.0 encryption, org/team QoS & quotas, online drive replacement, and `cas` containers with zero cluster dependencies. [LexPlex](LEXPLEX.md) layers cluster policy and `2–4 ms` failover cleanly on top.
5. **Hierarchical `Org → Team → WLM Class` QoS & O(1) quotas:** Signed organisation ceilings, delegated team budgets, three-level fair scheduling, guaranteed space floors, 5% delete slack, and O(1) CoW quotas prevent both team-splitting attacks and `ENOSPC` deadlocks.
6. **CNSA 2.0 & clean-room patent hygiene from day one:** Reuses LexKernel/LexPlex's NIST ACVP-verified post-quantum crypto and strictly pre-2005 public prior art + open NIST/academic standards.

---

### Where Each Feature Lives (`LexKernel` vs. `LexFS` vs. `LexPlex`)

A core Lexell rule is that **Ring 0 stays lean (~95.8K total lines across `kernel/*.lxl`, 0 locks, 0 filesystem parsers)** and **a single standalone `LexKernel` server works completely without `LexPlex`**:

| Capability | `LexKernel` Ring 0 (Lean, 0 Locks) | Ring-3 `LexFS` Core v1 (Standalone Server) | Modular Extensions (A / B / C) |
|---|---|---|---|
| **Data Path & Caching** | `LexFsDataCache` (`(datasetId, obj_id, pageIdx) → physFrame`), `2 MiB` `LexFS` SHM v6 (`128-bit` handles), `LexRing` `raw-volume` DMA | Single-writer CoW B+tree shards, Ring-3 `(orgId/_system, sha384)` dedup on miss/fault, per-dataset chained ZIL, `S3-FIFO` cache | *(Ext C)* `LexRing` CoW-staging leases, live shard hot-swap, `beadm` Atomic System Environments |
| **Events & VFS Coherence** | Zero-IPC Ring-0 `inotify` (keyed by `FileHandle`), `open_by_handle_at`, seqlock + active-CR3 `invlpg`, `MAP_SHARED` flush, `mount_generation` crash contract | Bounded Ring-3 → Ring-0 SPSC event ring (`LexRing` commits, quota & media alerts), persistent orphan inode list, `-EXDEV` cross-dataset `rename`/`link` | *(Ext A/B)* Cross-node failover & GDG events into `LexWatch`, `O_XATTR` byte-stream forks |
| **Org/Team QoS & Quotas** | `orgId` + `teamId` tags in `ServiceCtx` & `diskq.lxl`, 25% reserved NVMe slots | 3-level WLM I/O scheduler, `cap_iops`/`cap_mbps`, O(1) single-origin quotas (`-EDQUOT`), `reserved_storage` floors, 5% delete slack (`lexfsctl`) | *(Ext A)* Signed `OrgGrant` + `TeamGrant` in Raft, `org_admin` delegation, ICF catalog |
| **CNSA 2.0 Security** | `ML-DSA-87` boot & hot-swap verify | `ML-KEM-1024` header wrap, `HKDF-SHA-384` Epoch DEK (`<= 2²²` blks / `128 GiB`), `AES-256-GCM`, location-independent `SHA-384` Merkle, `crypto.zeroize*` | *(Ext A/B/C)* Raft wrapped-key sync, `LexWire` PQC mirroring, HSM/KMIP destructible KEKs, `LMS` UEFI boot verify |
| **Longevity & Media Ops** | `LexVFIO` NVMe hot-plug & DMA quiesce/drain; *(Ext A)* `lease_expiry_tsc` DMA fence | Versioned `16 MiB` slab zones, unshared-zone `rmap` compaction + 16 MiB TRIM, online `add`/`drain`/`retire`, `lexfs-verify` + 10K reorder simulator | *(Ext A/B/C)* `LexPlex` `2–4 ms` failover & peer self-heal, dual-clock WORM + `legal_hold` + GDGs, `lexfs send/recv`, FDP / calibrated SLC pacing, selective `defrag` |

---

# Part I: Lean Core v1 (Shipped Single-Path, Provable Foundation)

**Core v1** is the minimal, complete standalone filesystem (`13,922` engine LOC across `lexell/lexkernel/userspace/lexfs/*.lxl`). Every format decision, crash-safety rule, and Ring-0 ABI boundary is locked in here so future extensions plug in cleanly without ever reformatting a disk.

---

## 1. One Universal CoW Engine and Kernel Integration

LexFS treats the **Dataset** as the unit of isolation, policy, concurrency, and failure recovery — while keeping **every** dataset on the exact same byte-stream CoW B+tree format.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexfs-io-path-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexfs-io-path-light.svg">
  <img alt="LexFS Core v1 Ring-0 and Ring-3 zero-lock read cache, writeback ZIL, AVX-512 CNSA 2.0 crypto, and 2-barrier TXG pipeline" src="lexell/docs/charts/lexfs-io-path-light.svg">
</picture>

```mermaid
flowchart LR
    subgraph apps["Applications & Services (100% Standard POSIX + LexRing raw-volume)"]
        linux["Unmodified Linux Binaries (PostgreSQL, InnoDB, Go, Node, JVM, .NET)"]
        native["Native Lexell Engines (LexDB via raw-volume · LexWatch · LexPlex)"]
    end

    subgraph r0["LexKernel Ring 0 (0 Locks · Shared-Nothing · ServiceCtx orgId+teamId)"]
        cache["HHDM LexFsDataCache (O(1) by datasetId + obj_id + pageIdx → physFrame)"]
        chan["LexFS SHM v6 (128-bit FileHandle · 2 MiB Bulk Slots · Org/Team/WLM Tags)"]
        lease["LexRing raw-volume Pass-Through (Direct NVMe for LexDB)"]
    end

    subgraph shards["Ring-3 Dataset Shards (Per-Chiplet Elastic Service Cores)"]
        s1["Shard A: acme/payments (block=8K · temp=warm · Per-Dataset ZIL)"]
        s2["Shard B: _system (block=64K · temp=cold · mode=cas)"]
        s3["Shard C: globex/analytics (block=64K · temp=general · Batch)"]
    end

    subgraph nvme["NVMe Hardware (25% Queue Slots Reserved from Batch)"]
        q1["Per-Core NVMe Queues & Homogeneous 16 MiB Logical Zones"]
    end

    linux -->|"Hot Reads (0 Copies)"| cache
    linux -->|"Writes & Metadata"| chan
    native -->|"Direct Fast Path (LexDB)"| lease
    native --> chan
    chan --> s1
    chan --> s2
    chan --> s3
    s1 --> q1
    s2 --> q1
    s3 --> q1
    lease --> q1

    classDef cApp fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cR0 fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cShard fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cHw fill:#9a6700,stroke:#6e4900,color:#ffffff
    class linux,native cApp
    class cache,chan,lease cR0
    class s1,s2,s3 cShard
    class q1 cHw
```

### Three Schema-Free Policy Knobs (Zero Typed Records)
Every dataset is ordinary POSIX files and directories tuned by **three orthogonal physical properties**:

| Policy Knob | Core v1 Values | What it controls (same CoW B+tree underneath) |
|---|---|---|
| **`block_size`** | `4K` / `8K` / `16K` / `64K` *(max, fixed at create)* | Sets the dataset's **maximum** logical block, `AES-256-GCM`, and `SHA-384` Merkle granularity. Tiny files (`<= ~2 KiB`) live **inline inside the B+tree leaf** (1 NVMe read, zero space waste); sub-block tails and `zstd`-compressed blocks allocate into the smallest matching power-of-2 slab zone (`4K..64K`) for zero intra-zone fragmentation and minimal SSD wear. Combined with the **2-barrier TXG commit and CoW-only ZIL replay** (Section 2), aligned writes of `block_size` are tear-proof — letting non-CoW databases like **PostgreSQL (`8K`)** safely run `full_page_writes = off` (~2× less WAL) and **InnoDB (`16K`)** avoid doublewrite buffers. |
| **`temperature`** | `hot` / `warm` / `general` / `cold` *(live-mutable)* | Routes zone allocations to separate `16 MiB` NVMe zone pools so short-lived WALs / [LexWatch](LEXWATCH.md) logs (`hot`), databases (`warm`), general files (`general`), and immutable binaries (`cold`) never collide inside one SSD erase block. |
| **`mode`** | `rw` / `cas` *(plus `worm` in Ext B)* | Standard mutable POSIX tree (`rw`); or immutable `64 KiB` `SHA-384`-indexed tree (`cas`) for instant container clones and scoped `SHARE_RO` RAM sharing. |

- **Why [LexDB](LEXDB.md) uses `raw-volume` instead of CoW POSIX files:** `LexDB` already implements its own 4 KiB (`PAGE = 4096`) copy-on-write B+tree with per-page CRC32C checksums and explicitly sets `FS_NOCOW_FL` on `btrfs` to avoid CoW-on-CoW overhead. On LexFS, `LexDB` runs directly on an opt-in **`raw-volume` (`zvol`-style) `LexRing` volume** — avoiding 4 KiB→16 KiB read-modify-write and duplicate checksumming while still participating in pool capacity, quotas, and NVMe queues.
- **Policy evolution without complexity:** `temperature` is live-mutable at any time (new writes allocate from the new zone pool while old blocks keep reading cleanly). `block_size` is **fixed at dataset creation** in Core v1 (avoiding ciphertext slicing and mixed-granularity read-modify-write); changing `block_size` uses create-new-dataset + stream + atomic cutover.

### Writable Containers & Two-Layer Scoped `SHARE_RO` (Absorbing `LexCAS`)
With `mode: cas` (`block_size: 64K`, `temperature: cold`) built into Core v1, spawning a container is a **sub-millisecond CoW clone** of a `cas` dataset — removing `LexCAS`'s hardlink farms, external GC, and read-only container rootfs caveat while preserving `444–636 KiB`/container RAM sharing:

- **Ring 0 (O(1) fast path, compact):** `LexFsDataCache` stays keyed strictly by **`(datasetId, obj_id, pageIdx) → physFrame`** (never storing 48-byte `SHA-384` keys in Ring 0, which would bloat `LexFsDataEnt` 4× from `16 B` to `>= 64 B` and break per-inode `dataInoBits` Bloom invalidation), paired with multi-dataset `PTE_FILE_RO` / VMA mappings.
- **Ring 3 (miss/fault path, scoped dedup authority):** On a Ring-0 miss, the Ring-3 LexFS shard resolves the block's `SHA-384` in the CoW B+tree and checks **`(dedupScope, sha384) → pinnedPhysFrame`**, where `dedupScope` is strictly **`orgId`** for org-owned datasets (two organisations never share physical RAM frames or dedup residency) or **`ORG_ID_SYSTEM = 0`** *exclusively* for operator-signed (`ML-DSA-87`), public, read-only `_system` base images. Ring 0 then caches `(datasetId, obj_id, pageIdx) → physFrame` under its seqlock so all subsequent hits resolve in Ring 0 in O(1) on that single deduplicated physical 4 KiB frame.
- *(Threat-model boundary: scoping dedup by `orgId` closes the software cross-org existence/timing oracle and shared-frame Flush+Reload surface; hardware CPU/LLC/SMT microarchitectural side-channel scope for mutually hostile tenants remains governed by [security-and-limits.md](lexell/docs/lexkernel/security-and-limits.md) Section 2.)*

### Kernel Integration: 128-Bit File Handles, `-EXDEV`, `inotify` & Cache Coherence
- **128-bit immutable File Handles (`LexFS` SHM v6):** Replaces `ext4`'s `ino: u32` (and `FdEntry`/`PTE_FILE_RO` 16-bit truncation) with `{ dataset_id: u32, obj_id: u64, generation: u32 }`. `obj_id` is a monotonic 64-bit ID (never reused), mapping to POSIX `stat(2)` (`st_dev = (pool_id, dataset_id)`, `st_ino = obj_id`), letting open FDs survive shard restarts cleanly (`-ESTALE` if unlinked) and unlocking Linux `open_by_handle_at(2)`.
- **Cross-dataset POSIX semantics:** Because each dataset is an independent single-writer shard, `rename(2)` / `renameat(2)` / `renameat2(2)` and `link(2)` across dataset boundaries return **`-EXDEV`** (matching LexKernel's existing cross-mount check in `syscall.lxl`).
- **Zero-IPC Ring-0 `inotify` + Bounded Ring-3 Event Ring:** Local POSIX mutations fire Ring-0 `inotify` watches directly at syscall time keyed by 128-bit `FileHandle` (bounded per `ServiceCtx`, zero extra Ring-3 IPC). A bounded Ring-3 → Ring-0 SPSC event ring delivers non-syscall events (`MAP_SHARED` writebacks, quota warnings, media alerts) to `inotify`, `epoll`, and `LexWatch`. Blocking `FAN_PERM` stays out of Ring 0; non-blocking audit records stream straight to `LexWatch`'s `LifecycleControlRing`.
- **Coherent `MAP_SHARED`:** CoW commits invalidate stale writable mappings via Core-0 seqlock + active-CR3 `invlpg` shootdowns, and dirty `MAP_SHARED` pages flush via `REQ_MSYNC_WRITE`.

### Decades-Ready Control Blocks From Day 1 (Costs ~100 LOC, Prevents Forklifts)
Even though Core v1 stays small, every on-disk Uberblock and dataset header is fixed-width explicit little-endian with **`compat` / `ro_compat` / `incompat` feature bitmasks**, **`crypto_profile_id`**, **128-bit IDs**, **64-bit TXGs** (584 million years at 1,000 TXGs/s), and **signed 64-bit seconds + 32-bit nanoseconds** (zero Year-2038/2106/2262 cliffs). Extensions A, B, and C activate purely through these flags — never a disk reformat.

---

## 2. Airtight Crash Safety and CNSA 2.0 Crypto Core

Zero compromises on durability or cryptographic hygiene in Core v1 — and strictly **one** clean path for each.

### Crash Consistency (Per-Dataset Chained ZIL, 2-Barrier TXG, Deterministic Shard Crash)
- **One causally ordered ZIL per dataset:** Matching the single-writer-per-dataset model, each dataset owns **one** Intent Log ordered by strictly monotonic `(txg_id, log_seq)` — so a `latency-sla` `fsync()` on `/a/b/ledger.wal` automatically drags any causally preceding metadata in that dataset (such as an `interactive` `mkdir("/a/b")`), eliminating cross-class namespace corruption. WLM isolation lives in commit triggers and NVMe queue priority (`latency-sla` seals immediately onto reserved NVMe slots; `interactive`/`batch` coalesce more broadly without touching the 25% reserved slots).
- **Strict 2-barrier TXG commit + self-checksummed chained ZIL + CoW-only replay:**
  1. **2-Barrier TXG Commit:** Write all new `block_size`-aligned CoW data blocks, interior Merkle/B+tree nodes, and deadlist updates to fresh zone slots → **Barrier 1** (`NVMe FLUSH` / `FUA` completions) → write next slot of the 4-slot Uberblock ring → **Barrier 2** (`FUA` / `NVMe FLUSH`) before freeing any prior-TXG extents. Mount recovery is **O(1) (~1 ms)** with **zero `fsck`** at 10 GB or 100 TB.
  2. **Self-checksummed chained ZIL blocks:** Linked by `(txg_id, log_seq, prev_block_sha384, next_lba)` and authenticated with `AES-256-GCM`/`SHA-384`; replay stops cleanly at the first missing, mismatched-`txg_id`, or checksum-invalid link.
  3. **CoW-only ZIL replay:** Recovery replays ZIL records strictly by committing a fresh CoW TXG via the 2-barrier Uberblock flip — **never** patching existing data blocks in place, so a crash mid-replay cannot tear an 8 KiB/16 KiB database page.
- **Deterministic Ring-3 shard crash contract (`mount_generation`):** Ring 0 maintains a monotonic `mount_generation` per mounted dataset, bumped atomically on every shard crash/restart. Committed TXGs, `fsync`ed ZIL records, and the persistent **orphan inode list** survive with zero loss. Uncommitted writers get one unconditional POSIX contract:
  - **Dirty `MAP_SHARED` PTEs** from the crashed generation are invalidated immediately → **`SIGBUS`** (clean `SHARE_RO` pages stay valid).
  - **Pre-crash dirty writable FDs** (`errseq_t`-style dirty generation) are permanently poisoned → **`-EIO`** on `write()`, `fsync()`, `fdatasync()`, and `close()` until reopened.
  - **Clean & newly opened FDs** attach seamlessly once CoW ZIL replay completes.

### Single-Path CNSA 2.0 Crypto Envelope (Zero Per-I/O PQC Tax)
Following the NSA's December 2, 2026 advisory and the January 1, 2027 CNSA 2.0 gate, Core v1 reuses LexKernel/LexPlex's NIST ACVP-verified `ML-KEM-1024`, `ML-DSA-87`, `SHA-384`, `AES-256-GCM`, and `--crypto-profile=cnsa2-strict` ([control-plane-and-security.md](lexell/docs/lexplex/control-plane-and-security.md)):

```mermaid
flowchart TD
    root["Host / Cluster Trust Root (ML-DSA-87)"]
    kek["Per-Dataset Key Wrapping (HYBRID_KEM1024 or CNSA2_MLKEM1024)"]
    dmk["Dataset Master Key (256-bit · Wrapped in Dataset Header)"]
    dek["Epoch DEK (HKDF-SHA-384 Bound to uuid + lease_gen + mount_epoch + key_epoch · max 2^22 blks / 128 GiB)"]
    blk["Slab-Sized Block Encryption (4K..64K AES-256-GCM · 96-bit Domain-Separated Nonce + Location-Free AAD)"]
    merkle["Location-Independent Merkle Pointer (48-byte SHA-384 of Ciphertext Blob)"]

    root --> kek
    kek -->|"Unwrap at Mount Only (0 Per-IO PQC Cost)"| dmk
    dmk --> dek
    dek --> blk
    blk --> merkle

    classDef cRoot fill:#b91c1c,stroke:#7f1d1d,color:#ffffff
    classDef cPqc fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cSym fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cDisk fill:#1a7f37,stroke:#116329,color:#ffffff
    class root cRoot
    class kek cPqc
    class dmk,dek,blk cSym
    class merkle cDisk
```

- **Crash & failover-safe nonce + Epoch DEK derivation:** Every dataset persists a monotonic `mount_epoch_64` in its Uberblock and **synchronously increments and flushes it (`NVMe Flush`/`FUA`) before the first write on every mount, shard restart, or recovery** (using a zero-encryption metadata commit prior to ZIL replay). Every Uberblock slot is unconditionally `ML-DSA-87`-signed and binds `labelKbDigest = SHA-384(PoolLabel || KeyBlock)` so offline tampering with pool labels, feature flags, or wrapped key blocks fails closed on mount and `lexfs-verify`:
  - `PRK = HKDF-Extract(salt = dataset_salt_256, IKM = DMK_256)`
  - `info = "lexfs/v1/dek" || dataset_uuid_128 || lease_gen_64 || mount_epoch_64 || key_epoch_64` (`lease_gen_64 = 0` standalone)
  - `nonce_96 = domain_bit_1 || sub_stream_3 || txg_id_low_60 || block_seq_32` (`domain_bit_1 = 0` CoW TXG, `1` ZIL)
  - **Location-independent GCM AAD** binds the full header context (never `(dev_id, lba)`), and **`SHA-384(ciphertext_blob)`** Merkle pointers never hash physical addresses — so relocating extents during compaction or drive drain never breaks frozen snapshot signatures.
- **RFC 8446 §5.5 / RFC 9001 §6.6 AEAD wear bounds:** Matching Lexell's TLS 1.3 / QUIC stack ([crypto-tls.md](lexell/design/crypto-tls.md)), `key_epoch_64` rotates fail-closed whenever **`blocks_in_epoch >= 2²²`** OR **`bytes_in_epoch >= 128 GiB` (`2³³` AES blocks)**. Ring-3 AVX-512 (`VAES` + `VPCLMULQDQ` + multi-buffer `SHA-384`) runs faster than Gen4/Gen5 NVMe.
- **Standalone key hygiene:** Immediate `crypto.zeroize*` RAM wiping + Ring-0 `LexFsDataCache` invalidation on unmount/delete, and **`NVMe Sanitize` / `Format NVM (Crypto Erase, SES=2)`** for standalone media erasure (regulated HSM/KMIP destructible KEKs layer cleanly in Extension B).

### Day-1 Core v1 Verification Gates (Non-Negotiable Merge Criteria)
1. **Clean-room `lexfs-verify`:** Independent read-only offline binary auditing Uberblock signatures, B+tree invariants, `SHA-384` Merkle chains, and deadlists against raw disk images.
2. **10,000-point NVMe write-reorder & torn-write crash simulator:** Random write reordering between flushes, mid-block 512B/4K tears on 8K/16K slabs, mid-ZIL-replay crashes, and cross-class `mkdir` + `fsync` power cuts — verified by `lexfs-verify`.
3. **Nonce-uniqueness & cross-org `SHARE_RO` gates:** Exhaustive `(SHA-384(epoch_dek), nonce_96)` uniqueness oracle across crashes/ZIL/failover (0 duplicates, fail-closed `2²²`-block/`128 GiB` rotation), plus cross-org frame-isolation & timing-oracle test (`physA != physB` across orgs; `phys1 == phys2` within same org or signed `_system`).
4. **`-ENOSPC` / quota-cliff torture gate:** Fill datasets to 100% `max_storage` and pool to 100% user capacity, then assert `unlink`, `truncate`, `snapshot destroy`, and deadlist reap all succeed without deadlock.

---

## 3. Org and Team QoS, O(1) Quotas, and Zero-Downtime Disk Ops

### Hierarchical `Org → Team → WLM Class` QoS & Honest O(1) Quotas
Enforced locally by `LexKernel` Ring 0 (`orgId` + `teamId` in `ServiceCtx`/`diskq.lxl`, 25% reserved NVMe slots) + Ring-3 `LexFS` (configured locally via `lexfsctl` standalone, or distributed via Raft `OrgGrant` in Extension A):

- **Anti-team-splitting fairness:** Contention divides **first between organisations by `org_share`**, then **between teams inside that org by `team.share`**, then **by WLM class** (`latency-sla` 4× `interactive`, `interactive` 8× `batch`). Two-level `S3-FIFO` cache partitioning isolates RAM the same way, and optional hard `cap_iops`/`cap_mbps` caps guard SSD TBW endurance.
- **Strict single-origin O(1) quotas (no `btrfs qgroups` stalls):** Clones originate only from immutable `cas` trees (billed once to the image store) or a single-origin snapshot parent using exclusive + deadlist counters (`used_by_dataset + snapshot_deadlist_bytes`) updated in O(1) on TXG commit.
- **Unconditional 5% CoW delete slack + `reserved_storage` floors:** The pool's `10–15%` hidden headroom includes an unconditional **5% metadata/delete slack** (plus small per-dataset delete headroom above `max_storage`) so `unlink`/`truncate`/`snapshot destroy` always commit at 100% fullness. Critical databases reserve space governed pool-wide by:
  `usable_online_capacity_after_op - metadata_delete_slack >= sum(all_datasets.reserved_storage * replica_factor)`

### Zero-Downtime Live Pool Ops & Unshared-Zone Aging Defense
Because every dataset lives in homogeneous logical **`16 MiB` Zones** mapped through a compact zone table (and each zone belongs to one dataset with an 8-byte `live_bytes` counter and per-zone `rmap` log), **Core v1 stays fast at 80% full and swaps drives live with zero unmount**:

```mermaid
flowchart LR
    subgraph live["Live Production Traffic (0 Dropped Connections · 0 Unmounts)"]
        fg["Foreground Latency-SLA & Interactive I/O (25% Reserved NVMe Slots)"]
    end

    subgraph pool["LexFS Logical 16 MiB Zone Table (Atomic TXG Pointer Flips)"]
        zt["Zone Map: Logical Zone ID → Physical Device + Offset"]
    end

    subgraph devs["Physical NVMe Drives (Multi-Controller /dev/nvme0n1..N)"]
        d0["nvme0n1: DRAINING (0 New Allocations · Live Bytes Only)"]
        d1["nvme1n1: ONLINE (Healthy Active Pool Member)"]
        d2["nvme2n1: NEW Gen5 NVMe (Added Live · Instant Free Zones)"]
    end

    evac["Batch-Only Zone Evacuator & Unshared-Zone Compactor (Yields Instantly)"]

    fg --> zt
    zt --> d1
    zt --> d2
    d0 -->|"Read Only Live Bytes"| evac
    evac -->|"Sequential 16 MiB Writes (Batch WLM)"| d2
    evac -->|"Atomic TXG Flip → RETIRED (Safe to Pull)"| zt

    classDef cFg fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cZt fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cDrain fill:#b91c1c,stroke:#7f1d1d,color:#ffffff
    classDef cOk fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cBatch fill:#9a6700,stroke:#6e4900,color:#ffffff
    class fg cFg
    class zt cZt
    class d0 cDrain
    class d1,d2 cOk
    class evac cBatch
```

- **Simple unshared-zone compaction & strict zone-class segregation (zero remap-table bloat):** Zones carry an explicit class flag (`DATA` / `META` / `ZIL`) so data extents, B+tree metadata nodes, and pre-allocated ZIL chains never share a physical zone. Sub-zone `rmap` compaction runs strictly on **unshared `DATA` zones (`refcount == 1`)** below 40% live — directly rewriting surviving extents in the active B+tree with **zero indirect snapshot remap table** and issuing one `16 MiB` `DEALLOCATE` TRIM so the SSD's FTL reclaims whole erase blocks cleanly. Snapshot-pinned zones (`refcount > 1`) still move physically in O(1) via the `16 MiB` zone map during `storage drain` and reclaim cleanly when snapshots expire.
- **Zero idle IOPS:** Strictly event-driven flushes — an idle server emits **0 IOPS**.
- **Online expansion, SMART drain & local mirror replace (`lexfsctl`):**

```bash
lexfsctl storage add /dev/nvme2n1                    # instant free 16 MiB zones, 0 unmount, 0 balance storm
lexfsctl storage drain /dev/nvme0n1 --qos=batch      # checks reserved_storage invariant (--force-oversubscribe for dying media)
lexfsctl storage retire /dev/nvme0n1                 # cleanly drop RETIRED drive (safe to pull physically)
lexfsctl storage replace /dev/nvme0n1 /dev/nvme3n1   # local mirror live-zone rebuild under batch WLM
lexfsctl quota set acme/payments --max-storage 4T    # instant online quota resize (no resize2fs)
```

---

## Performance and Benchmarks

**Performance is a feature — with full CNSA 2.0 cryptography and 2-barrier crash durability always on.** Every LexFS Core v1 number below runs with per-block `AES-256-GCM`, `SHA-384` Merkle tree authentication, `ML-DSA-87` signed Uberblocks, and 2-barrier TXG / chained ZIL `fdatasync` commits enabled (no "benchmark mode" or disabled checksums).

### 3-Run Median Comparison (`benchmarks/bench_lexfs.py`)

Measured on an AMD Ryzen 7 8745HS: 2-vCPU QEMU/KVM guests running LexKernel with Ring-3 C `ext4` (unencrypted), Ring-3 pure-Lexell `btrfs` (`lexbtrfsd`), and Ring-3 pure-Lexell `lexfs` (`lexfsd_native`, `--block-size 16384 --zone-size 1048576`), compared alongside the same static C benchmark binary run directly on the bare-metal host **Linux 7.3.10 C `btrfs`** (`/dev/mapper/root` `dm-crypt` NVMe, `compress=zstd:1,ssd,discard=async,space_cache=v2`):

| Workload | Bare-Metal Host Linux 7.3 `btrfs` | KVM `ext4` (C, unenc) | KVM `btrfs` (Lexell) | **KVM `lexfs` (CNSA 2.0)** | LexFS Highlights |
|---|---:|---:|---:|---:|---|
| **Create 4K + `fsync` P50** (µs) ↓ | 553.6 | 693.0 | 1,637.5 | **681.4** | **Beats unencrypted C `ext4`**, **2.40×** faster than KVM `btrfs` |
| **Create 4K + `fsync` P99** (µs) ↓ | 1,156.0 | 4,131.0 | 2,403.9 | **1,351.5** | **3.06× tighter P99 than `ext4`**, **1.78×** faster than KVM `btrfs` |
| **Seq Write 4M + `fsync`** (MB/s) ↑ | 1,691.6 | 1,127.6 | 424.3 | **778.2** | **1.83×** faster than KVM `btrfs`, **29.4×** initial Core v1 (full CNSA 2.0 + Indirect ZIL) |
| **Seq Read 4M cold** (MB/s) ↑ | 2,753.8 | 5,327.8 | 3,308.8 | **5,076.0** | **1.84×** bare-metal Linux `btrfs`, **1.53×** KVM `btrfs`, **95.3%** of unenc `ext4` |
| **Seq Read 4M warm** (MB/s) ↑ | 20,717.0 | 11,282.9 | 11,031.9 | **11,678.0** | **Beats `ext4` (+3.5%)**, **1.06×** faster than KVM `btrfs` |
| **Rand Read 8K DB** (IOPS / P50) ↑ | 1,537,057 / 0.6 µs | 1,153,719 / 0.7 µs | 1,125,415 / 0.7 µs | **1,106,290 / 0.7 µs** | Exact 3-way tie with `ext4` & `btrfs` P50 (`0.7 µs`) |
| **Rand Write 8K + `fdatasync`** (IOPS / P50) ↑ | 1,830.5 / 538.2 µs | 1,594.1 / 607.7 µs | 561.7 / 1,763.2 µs | **1,497.1 / 660.3 µs** | **2.67×** faster than KVM `btrfs`, **94%** of unencrypted C `ext4` |
| **`mmap SHARE_RO` 4M** (MB/s) ↑ | 20,749.5 | 10,064.3 | 7,150.7 | **7,921.6** | **1.11×** faster than KVM `btrfs` |
| **`stat()` P50** (µs) ↓ | 1.0 | 1.8 | 1.2 | **1.2** | **Beats `ext4`**, ties KVM `btrfs` |
| **`readdir()` P50** (µs) ↓ | 9.9 | 8.4 | 16.1 | **9.9** | **1.63×** faster than KVM `btrfs`, **exact tie** with bare-metal Linux `btrfs` |
| **`unlink()` P50** (µs) ↓ | 17.3 | 5.9 | 37.9 | **24.3** | **1.56×** faster than KVM `btrfs` |

*(Profiled crypto & durability breakdown on `Seq Write 4M + fsync`: LexFS pairs **ZFS-style Indirect ZIL (`ZIL_OP_WRITE_INDIRECT`)** — writing encrypted, `SHA-384`-authenticated blocks directly to DATA zones with zero double write and logging a compact `~25 KiB` authenticated pointer block for a **1-barrier `fdatasync` commit** (`~2.25 ms`, verified by `SHA-384` per `BlockPtr` on crash replay so any reordered/torn pre-barrier block rolls back atomically) — with a lock-free Lexell **Crypto Worker Cell** [`lexfs_worker.lxl`, zero-copy key-0 `cell.ArenaBuf` + SPSC `cell.channel`], **zero-copy `ArenaBuf` `PageCache`** (`C = 18 µs`), and **stitched single-pass VAES-512 + VPCLMULQDQ `AES-256-GCM`** [`7.0 GB/s`/core] + **8-way AVX-512 `SHA-384`** [`3.5 GB/s`/core] split across both vCPUs while overlapping `BLK_BATCH` DMA [`~0 µs` worker wait]. On a full TXG commit, `ML-DSA-87` Uberblock signing [`404 µs` avg] overlaps completely behind Barrier 1's `fdatasync`. With `~0.78 ms` in `64 × write(64K)` [faster than `ext4`'s `0.85 ms`], `~0.87 ms` in 2-core CNSA 2.0 crypto, `~0.55 ms` in `BLK_BATCH` DMA, and `~2.15 ms` in NVMe `fdatasync`, **`778.2 MB/s` (`5.14 ms`)** sits close to the 2-vCPU hardware ceiling for full CNSA 2.0 encryption + Merkle hashing.)*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexfs-progression-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexfs-progression-light.svg">
  <img alt="LexFS Core v1 optimization progression from initial baseline to current main across 9 workloads (4.7x to 475x speedups)" src="lexell/docs/charts/lexfs-progression-light.svg">
</picture>

### How Core v1 Stays Fast Without Compromising Safety
- **Zero-IPC Ring-0 hot reads (`CoreLexFsCache` + `uaccess.copyPhysPagesToUser`):** Both `O_RDONLY` and `O_RDWR` reads pin clean pages directly in Ring 0 (`kernel/sched.lxl`, `kernel/proc.lxl`), serving warm sequential reads (`11.6 GB/s`) and random 8 KiB DB reads (`1.08M IOPS`, `0.7 µs`) with cached 2 MiB page-table walks and zero Ring-3 round trips.
- **ZFS-style writeback dirty `PageCache` (`ArenaBuf` zero-copy) + Inline & Indirect chained ZIL:** Small `fsync`/`fdatasync` writes (`Create 4K`, `Rand Write 8K`) commit via inline `ZIL_OP_WRITE` in a single 4 KiB-aligned encrypted ZIL write + 1 `fdatasync`; large streaming writes (`> 32 KiB`) flush ONLY the target inode's dirty pages straight from zero-copy `cell.ArenaBuf` `PageCache` into DATA zones (zero double write) and log a compact `ZIL_OP_WRITE_INDIRECT` record (`~25 KiB` per 4 MiB) for a **1-barrier `fsync` commit**, with strict per-`BlockPtr` `SHA-384` disk verification during crash replay so any pre-barrier NVMe reorder or torn block rolls back atomically.
- **Lock-free Crypto Worker Cell (`lexfs_worker.lxl`) & stitched hardware CNSA 2.0 crypto:** A persistent Lexell Cell communicating over unboxed `cell.channel[cell.ArenaBuf]` (two-buffer zero-copy key-0 Exchange Arena, `~25 ns` handoff) splits single-pass stitched **VAES-512 + VPCLMULQDQ `AES-256-GCM`** (**7.0 GB/s**/core, `vbroadcasti32x4` hoisted AES-256 round keys) + **8-way AVX-512 `SHA-384`** (**3.5 GB/s**/core) across both vCPUs in a single wave while overlapping `BLK_BATCH` DMA (`0 µs` worker wait), and overlaps cached `ML-DSA-87` Uberblock signing (`404 µs` avg) completely behind Barrier 1 (`~0–1 µs` wait).
- **Zero-RMW scatter-gather 2.5 MiB `SYS_LEXELL_BLK_BATCH` + pre-faulted 1-segment DMA:** Pre-faulted `2.5 MiB` `wbBuf` + PD/PT-cached Ring-0 `resolveUserDmaWritePageFast` + O(1) multi-zone contiguous allocation (`tryAllocSpaceContigUpTo`) coalesce DATA, META, ZIL, and ZoneMap regions into minimal `BLK_BATCH` kicks with safe 4 KiB end-of-zone tail zero-padding.
- **TXG-batched B+tree CoW + bulk sorted extent upsert & directory slab:** Dirty B+tree leaves (`128` items / `24 KiB` fitting unified `64 KiB` META slabs) mutate in place within the active TXG with bulk `treeUpsertSortedExtents`, `OP_READDIR` serves a pre-built `getdents64` slab in one copy, and `OP_UNLINK` removes all keys for an inode in a single range scan with targeted cache invalidation.

### Reproducing the Benchmarks
```bash
cd lexell/lexkernel
python3 benchmarks/bench_lexfs.py --fs ext4,btrfs,lexfs --runs 3
```

---

# Part II: Modular Extensions (Zero Format Breakage)

Everything below layers cleanly on top of Core v1 using the existing on-disk feature flags, `crypto_profile_id`, `lease_gen_64`, and location-independent `SHA-384` blobs — **kept strictly out of Core v1 so the core stays lean and rock-solid**.

---

## 4. Extension A: `LexPlex` Cluster Storage (3–16 Servers, Shipped)

LexPlex intentionally refuses shared read-write POSIX network filesystems (NFS, CephFS, distributed lock managers). Extension A layers active/standby mirroring, Raft ICF catalog naming, and `OrgGrant` / `org_admin` delegated budgeting cleanly onto Core v1:

- **Ring-0 `lease_expiry_tsc` NVMe DMA fencing (+ optional NVMe PR):** Because Ring-3 `SIGKILL` alone cannot stop a paused daemon (`SIGSTOP`/vCPU steal) or queued NVMe SQEs, every Ring-0 write submission checks `arch.rdtsc() < lease_expiry_tsc` (lock-free, failing closed with `-ESTALE` before ringing the SQ doorbell), backed by hardware TSC + max NVMe command timeout guard bands and optional NVMe Persistent Reservations (`PR`) on shared namespaces.
- **Explicit `durability_mode` & `standby_keys`:**
  - `durability_mode: rpo0-strict | availability-first` (`rpo0-strict` freezes/fails commits on standby loss rather than silently relaxing RPO=0; `availability-first` atomically fences the standby in Raft before entering `DEGRADED_SOLO`).
  - `standby_keys: warm | zero-knowledge` (`warm` = trusted org standby with `mlock`ed key handle for **`2–4 ms` promotion**; `zero-knowledge` = untrusted/cross-AZ standby holding zero key material with authenticated HSM/KMIP/quorum key release on promotion, `10–100+ ms`).
- **Bounded `CATCHUP` watermark (10%) & `QUARANTINED_DIVERGENT` state:**

```mermaid
stateDiagram-v2
    [*] --> SYNC
    SYNC --> FAILOVER_PROMOTE: Primary Lost (Lease + TSC/NVMe Guard Band, bump gen+1)
    SYNC --> FROZEN_RPO0: Standby Timeout (rpo0-strict: Fail/Freeze Commits)
    SYNC --> DEGRADED_SOLO: Standby Timeout (availability-first: Raft Fences Standby First)
    FROZEN_RPO0 --> CATCHUP: Standby Returns
    DEGRADED_SOLO --> CATCHUP: Standby Returns (Delta Within 10% Watermark; Else Full Merkle Resync)
    CATCHUP --> SYNC: Caught Up to Live TXG (Raft Marks Standby Eligible)
    FAILOVER_PROMOTE --> DEGRADED_SOLO: Promoted Node Active Solo Until New Standby Joins
    DEGRADED_SOLO --> QUARANTINED_DIVERGENT: Stale Former Primary Returns With Unshipped TXGs
```

- **Plex-wide bit-rot healing & lock-free cross-node snapshots:** Single-drive nodes self-heal any `SHA-384` read mismatch from a Plex peer over `LexWire`, and any node can read an immutable signed snapshot `(dataset_id, txg, merkle_root_sha384)` lock-free for analytics or backups.
- **Raft ICF Catalog & `OrgGrant` / `org_admin` delegation:** Central IT signs `OrgGrant` ceilings in Raft; `org_admin` delegates `TeamGrant` budgets within their org; services declare datasets declaratively in `lex.yaml` (and operate fleet disks via `lexctl storage drain/replace node-1 ...`).

---

## 5. Extension B: Compliance, Archival, and Air-Gapped DR

Kept strictly outside the Core v1 hot path for regulated financial, healthcare, and government deployments:

- **Dual-clock WORM + `legal_hold`:** `mode: worm` anchors forward time to signed **RFC 3161 TSA** / **NTS** attestations persisted in the Uberblock with a strict bounded unsigned step and coarse boot/hour TPM NV floor (once Ring-3 `lextpmd` ships) — immune to backward RTC rollbacks, unsigned `+10 year` forward jumps, and power-off drift. An orthogonal **`legal_hold`** multi-hold refcount blocks expiration regardless of deadline until cleared by dual-control operators.
- **Regulated HSM/KMIP crypto-shredding:** Wraps each dataset's DMK under a dedicated destructible per-dataset KEK in an HSM/KMIP or TPM NV index (`DestroyObject` / `TPM2_NV_UndefineSpace` immediately renders every historical copy across SSD FTL remapped pages, all 4 Uberblock slots, ZILs, Raft WAL/snapshots, standbys, and offline backups unrecoverable), paired with Raft tombstone + compaction scrub and post-shred raw-media verification gates.
- **Air-gapped DR (`lexfs send` / `lexfs recv`):** Full and incremental snapshot streams ship location-independent `AES-256-GCM` ciphertext blobs + `SHA-384` Merkle roots for zero-knowledge ransomware backups without plaintext DEKs on the wire or archive target.
- **Declarative GDGs & `O_XATTR` byte-stream forks:** Mainframe Generation Data Groups (`ds(+1) → ds(0) → ds(-N)`) capped by `ManagementClass`, plus Solaris-style arbitrary-size byte-stream attribute forks.

---

## 6. Extension C: Advanced Hardware and Fleet Polish

Optional performance and lifecycle enhancements built on top of Core v1 without altering its core invariants:

- **NVMe FDP + proactive drive-calibrated SLC pacing:** Prefers NVMe FDP / Write Streams when advertised; falls back to a baseline-calibrated (`L_base`) latency-derivative + SMART token-bucket controller with a non-zero forward-progress floor for urgent `storage drain` and low-free-zone compaction (verified under simulated `1–2 ms` cloud-NVMe baselines).
- **Live Ring-3 shard hot-swap & Atomic System Environments (`beadm` × ~1 ms kernel hot-swap):** Hands off a quiescent shard to a newly signed binary without unmounting, and binds Ring-0 kernel + `lexinit` + drivers + system root into one signed CoW rollback unit.
- **Lazy cipher/hash migration & `LMS`/`XMSS` UEFI boot verifier:** Piggybacks future cipher transitions onto CoW writes and `batch` zone compaction (zero stop-the-world re-encrypt), and adds a ~250 LOC NIST SP 800-208 hash-based boot verifier.
- **Selective `lexfsctl defrag --qos=batch` & `LexRing` CoW-staging leases:** Coalesces tiny scattered runs into `256 KiB–2 MiB` chunks *only* when a non-snapshot-pinned file's extent count grows excessive (no spinning-disk full-file defrag), and adds pre-allocated unshared CoW staging write leases alongside Core v1's `raw-volume` mode.

---

## 7. Clean-Room and Patent Hygiene

LexFS stays strictly on **pre-2005 public-domain prior art and royalty-free NIST/academic standards**, avoiding active vendor patent thickets while keeping Core v1 small:

| Design Choice | What LexFS deliberately avoids | Clean-room primitive LexFS uses instead |
|---|---|---|
| **Encryption & zero-knowledge replication** | ZFS-specific `blkptr_t` IV/MAC-in-parent layouts & proprietary encrypted backup streams | Standard NIST `AES-256-GCM` self-authenticating blobs addressed by `SHA-384(ciphertext_blob)` (Plan 9 Venti 2002 + FIPS 197 / 180-4) |
| **Deduplication** | General-purpose inline mutable dedup, rolling-hash CDC, & flash dedup indexes | Fixed `64 KiB` `SHA-384` CAS **only** for immutable `mode: cas` trees; direct CoW clones for mutable datasets |
| **Scan-resistant caching** | Post-2006 multi-tier flash-cache / ARC continuation variants | **`S3-FIFO`** (open academic SOSP 2023) or **`2Q`** (VLDB 1994) partitioned by `(org, team)` |
| **Cluster failover** | SAN path-switching / HyperSwap protocols & distributed POSIX lock managers | Classic time-bounded leases (1989) + Ring-0 TSC fence + Raft epoch fencing + single-primary delta shipping |
| **I/O fairness** | Proprietary distributed adaptive array-QoS control loops | Local Hierarchical Weighted Fair Queueing / EEVDF (1989–1995) + static 25% NVMe queue reservation |
| **Post-quantum crypto** | Non-standard or proprietary lattice schemes | NIST-cleared FIPS 203 (`ML-KEM-1024`), FIPS 204 (`ML-DSA-87`), SP 800-208 (`LMS`/`XMSS`) |

---

## At a Glance: Traditional Linux Storage Stack vs. LexFS

| What matters in production | Traditional Linux (`ext4`/`btrfs` + LUKS + `overlayfs` + Ceph) | LexFS (Core v1 + Modular Extensions) |
|---|---|---|
| **On-disk complexity** | Multiple layers, formats, & mount hacks | **1 universal POSIX CoW engine** + 3 schema-free knobs (`block_size`, `temperature`, `mode`) |
| **Filesystem crash blast radius** | Ring-0 bug panics the entire host | **1 Ring-3 dataset shard** restarts in ms; deterministic `mount_generation` (`SIGBUS`/`-EIO`) |
| **Multi-core locking** | Shared VFS / extent / journal locks | **Zero locks** (shared-nothing single-writer CoW B+tree per dataset) |
| **Multi-org & team QoS / quotas** | Flat cgroups; slow `btrfs qgroups`; easy `ENOSPC` DoS | **Hierarchical `Org → Team → WLM`**, O(1) single-origin quotas, 5% delete slack, guaranteed floors |
| **Container rootfs & RAM** | Tarballs + `overlayfs` + duplicated page cache | **Sub-ms CoW clone** of `mode: cas`, writable rootfs, **Ring-0 `(datasetId, obj_id, pageIdx)` + Ring-3 `(orgId/_system, SHA-384)` `SHARE_RO`** |
| **Databases** | Torn 4 KiB blocks force `full_page_writes`; CoW-on-CoW overhead | **Tear-proof `8K/16K` CoW** (PostgreSQL/InnoDB) + **`raw-volume` `LexRing`** for `LexDB` |
| **Post-quantum security** | Manual multi-layer retrofits (`dm-crypt`, TPM, KMS, TLS) | **Native CNSA 2.0** (`ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM` `<= 2²²` blks / `128 GiB`, `SHA-384`) |
| **Disk replacement & expansion** | Maintenance windows, `resize2fs`, or latency-spiking rebuilds | **Live NVMe `add` / `batch` `drain` / `retire` (reservation-checked) & ~1 ms quota resize** |
| **Cluster failover *(Ext A)*** | 10–45 s cold recovery or distributed POSIX lock manager | **Ring-0 TSC DMA fence + `2–4 ms` warm failover (`rpo0-strict` / `availability-first`)** |
| **Idle disk wear** | Periodic journal commits & `atime` churn | **0 idle IOPS** (strictly event-driven flush) |

---

## 8. Relationship to `ext4` and `btrfs`

LexFS does not replace Linux disk interoperability — it builds directly on the Ring-3 VFS foundation already shipping on `main`:

- **`ext4` (`lexfsd`) & `btrfs` (`lexbtrfsd`, both shipped today):** Keep existing Linux disks mountable across LexKernel and Linux while validating LexKernel's Ring-3 VFS ABI (`lexfs.lxl`, multi-mount, dynamic `statfs`, CoW hooks, and POSIX/DAC conformance).
- **LexFS Rollout:**
  1. **Core v1 (Shipped — `13,922` engine LOC, `15,552` incl. CLI/verifier/fsx):** `LexFS` SHM v6 (`128-bit FileHandle` + `name_to_handle_at`/`open_by_handle_at`, Ring-0 `mount_generation` `SIGBUS`/`-EIO` contract, `orgId`/`teamId` in `ServiceCtx`/`diskq.lxl`), universal Ring-3 CoW B+tree shard (`lexfsd_native`) + `raw-volume` `LexRing` for `LexDB`, homogeneous `DATA`/`META`/`ZIL` zones (fixed `block_size`, live `temperature`, `rw`/`cas` + 5% delete slack), per-dataset chained ZIL + 2-barrier TXG + CoW-only replay, hardened CNSA 2.0 crypto (`ML-DSA-87` Uberblock + `labelKbDigest`), ZFS-style writeback `PageCache` + 8-way AVX-512 batch sealing + zero-RMW 2 MiB `BLK_BATCH` flushing, scoped two-layer `SHARE_RO`, O(1) single-origin quotas, online `add`/`drain`/`retire` + unshared-zone `rmap` compaction, **`lexfs-verify`**, 10,000-point reorder/torn-write crash simulator, cross-org `SHARE_RO` gate, `-ENOSPC`/quota-cliff gate, `benchmarks/bench_lexfs.py`, and 33 upstream Linux kselftest gates (`lexkernel-run --fs lexfs --fsck`).
  2. **Ring-0 Multi-Org ABI Scale (`#3`, Shipped):** Lifted all Ring-0 storage ABI ceilings with zero v5 regression — full `u64` `ino` across SHM v6 sidecar / `PTE_FILE_RO` (`FileRoObj`) / `CoreLexFsCache`, live per-dataset `OP_STATFS`, `ServiceCtx.orgId` + two-level `Org → Team → WLM` scheduling + 256-team ceiling (`tcb`/`diskq`/`txq`/`cpuq`/`netpol`), `256`-mount `(ownerCore, ownerSlot, datasetId)` multiplexing (`LEXFS_MOUNT_F_DATASET_ATTACH`), multi-shard `CoreLexFsCache` across `slot > 0` & AP cores, and `16 MiB` VFIO DMA apertures (`64 MiB` stride), verified in `tests/test_ring0_abi_scale.py`.
  3. **Extension A: `LexPlex` Cluster Storage & Ring-0 DMA Fencing (Shipped):** Lock-free Ring-0 `lease_expiry_tsc` DMA fencing (`SYS_LEXELL_BLK_LEASE = 1486`, `tests/test_lexfs_ext_a_fencing_kvm.py`), Ring-3 active/standby ciphertext replication & failover (`userspace/lexfs/lexfs_repl.lxl`, `rpo0-strict` / `availability-first`, `warm` `~4.2–4.7 ms` / `zero-knowledge` standbys, 10% `CATCHUP` watermark + full Merkle resync, `QUARANTINED_DIVERGENT`, Plex-wide bit-rot self-heal, lock-free cross-node snapshot reads), and Raft ICF Dataset Catalog with `ML-DSA-87` signed `OrgGrant` → `TeamGrant` delegation (`userspace/lexfs/lexfs_catalog.lxl`, `tests/test_lexfs_ext_a_cluster.py`).
  4. **Modular Extensions B / C:** Layer dual-clock WORM + `legal_hold` + HSM crypto-shredding + `lexfs send/recv` + GDGs (Ext B), and NVMe FDP / calibrated SLC pacing + live shard hot-swap + `beadm` + `LMS` boot verify + selective `defrag` (Ext C) — activated purely through Core v1's on-disk feature flags.
