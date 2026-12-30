# LexFS

**Mainframe-inspired, post-quantum, copy-on-write storage built from first principles for [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md) — designed to start fast on day 1 and stay fast on day 1,000.**

> [!NOTE]
> **Architectural Design Proposal.** Today, LexKernel ships with crash-safe Ring-3 `ext4` (`lexfsd`) and has a `btrfs` port underway for Linux disk interchange and VFS generalization. **LexFS** is the design for a clean-room, Lexell-native filesystem (~15–25K LOC) that unifies local storage, `LexCAS` containers, CNSA 2.0 encryption, and LexPlex cluster failover into one coherent subsystem.

---

Modern server storage is an accidental stack of six separate layers that do not understand each other: a POSIX filesystem (`ext4`, `xfs`, `btrfs`), block encryption (`dm-crypt`/LUKS), container layering (`overlayfs` + tarballs), a database's own crash-protection workarounds (`full_page_writes`, doublewrite buffers), a cluster storage daemon (Ceph/NFS/Rook), and external backup/snapshot tooling.

That layered compromise creates four everyday operational problems:

- **Storage is blind to workloads and teams** — a background backup, analytics scan, or noisy tenant saturates the SSD queue, pollutes the shared journal, and flushes the global page cache, spiking foreground database latency without warning.
- **Databases, containers, and logs fight POSIX** — databases write every page twice to survive torn 4 KiB blocks; containers unpack duplicate tarballs onto `overlayfs` (or fall back to read-only hardlink trees); log engines pay random directory and metadata overhead for strictly append-only data.
- **Copy-on-write filesystems age poorly** — most CoW filesystems benchmark well on an empty drive and then slow down 3×–10× at 80% full due to free-space fragmentation, snapshot-deletion freezes, and SSD internal garbage collection.
- **Security and failover are bolted on afterward** — classical key wrapping exposes stolen disks and backups to "harvest now, decrypt later" quantum attacks, while cluster failover forces a bad choice between 30-second cold restarts or fragile distributed POSIX lock managers.

**LexFS** solves all four at once by applying five decades of proven mainframe and classic systems ideas — **IBM DFSMS, VSAM, System Logger, Generation Data Groups (GDGs), ICF Catalogs, Plan 9 Venti, and copy-on-write Merkle trees** — directly on top of LexKernel's zero-lock Ring-3 architecture and LexPlex's 3-to-16-server Sysplex model.

[Design Intent](#design-intent) · [Single-Server Architecture (LexKernel)](#1-single-server-architecture-lexkernel) · [Cluster Architecture (LexPlex)](#2-cluster-architecture-lexplex) · [Post-Quantum Security (CNSA 2.0)](#3-post-quantum-security-cnsa-20) · [Performance: Start Fast & Stay Fast](#4-performance-start-fast-and-stay-fast) · [Clean-Room & Patent Hygiene](#5-clean-room-and-patent-hygiene) · [Traditional Stack vs. LexFS](#at-a-glance-traditional-linux-storage-stack-vs-lexfs) · [Phased Path](#6-how-lexfs-fits-with-ext4-and-btrfs)

---

## Design Intent

Every decision in LexFS follows five non-negotiable rules:

1. **Zero locks, blast-radius contained:** Every dataset is a single-writer copy-on-write B+tree (mirroring [LexDB](LEXDB.md)) running in Ring 3 — zero Ring-0 filesystem parsers, zero internal CPU locks, and a fault in one dataset shard restarts *only* that shard.
2. **Workload & team awareness all the way to flash:** Mainframe-style policies (`DataClass`, `StorageClass`, `ManagementClass`) and LexPlex `TeamGrant` shares govern caching, commit groups, NVMe queues, and physical zone placement.
3. **Unmodified Linux apps work; native workloads fly:** Every dataset projects cleanly into standard POSIX paths for unmodified Linux x86-64 binaries (PostgreSQL, Go, Node.js, JVM, .NET), while native engines (`LexDB`, `LexWatch`, `LexPlex`) can use typed datasets and direct `LexRing` extent leases.
4. **End-to-end CNSA 2.0 post-quantum security from day one:** Reusing the NIST ACVP-verified `ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM`, and `SHA-384` primitives already built into [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md).
5. **Clean-room simplicity & patent hygiene:** Built exclusively on well-established pre-2005 public prior art and open NIST/academic standards — avoiding both vendor patent thickets and unnecessary complexity.

---

## 1. Single-Server Architecture (`LexKernel`)

Instead of one monolithic kernel filesystem (or one global `lexfsd` bottleneck), LexFS treats the **Dataset** as the unit of isolation, policy, concurrency, and failure recovery.

```mermaid
flowchart LR
    subgraph apps["Applications & Services"]
        linux["Unmodified Linux Binaries (PostgreSQL, Go, Node, JVM)"]
        native["Native Lexell Engines (LexDB, LexWatch, LexPlex)"]
    end

    subgraph r0["LexKernel Ring 0 (0 Locks · Shared-Nothing)"]
        cache["HHDM LexFsDataCache (Zero-Copy SHARE_RO by SHA-384)"]
        chan["LexFS SHM Channel (2 MiB Bulk Slots · WLM Priority)"]
        lease["LexRing Extent Leases (Hardware-Fenced Direct NVMe)"]
    end

    subgraph shards["Ring-3 Dataset Shards (Per-Chiplet Elastic Service Cores)"]
        s1["Shard A: payments / PAGE-STORE (S3-FIFO · Latency-SLA ZIL)"]
        s2["Shard B: system / CAS-IMAGE (64 KiB SHA-384 Merkle)"]
        s3["Shard C: analytics / POSIX-TREE (Batch Queue · Capped Cache)"]
    end

    subgraph nvme["NVMe Hardware (25% Queue Slots Reserved from Batch)"]
        q1["Per-Core NVMe Queues & Temperature-Separated 16 MiB Zones"]
    end

    linux -->|"Hot Reads (0 Copies)"| cache
    linux -->|"Writes & Metadata"| chan
    native -->|"Direct Fast Path"| lease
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

### Shared-Nothing Dataset Shards
- **One writer per dataset, zero locks:** Each dataset owns a private CoW B+tree and can be homed on a chiplet-local Ring-3 shard process with its own NVMe submission/completion queue pair. Cross-core lock contention disappears completely.
- **Per-dataset fault containment (`FRR`/`FFDC`):** A bug or malformed block inside Team B's shard stops and restarts *only* Team B's shard in milliseconds; the OS root dataset and Team A's database stay online untouched.

### Mainframe DFSMS Policies: Declare Intent, Not Mount Flags
Inspired by IBM's Data Facility Storage Management Subsystem (DFSMS, 1988), every dataset declares three policies instead of relying on ad-hoc mount options and cron jobs:

| Policy | What it declares | Concrete behavior in LexFS |
|---|---|---|
| **`DataClass`** | Access geometry & object type | Picks one of four typed layouts (below) so the filesystem never guesses how an app writes. |
| **`StorageClass`** | Latency tier & WLM isolation | Maps directly to LexKernel WLM (`latency-sla`, `interactive`, `batch`) — separate Intent Logs, separate commit groups, and reserved NVMe slots. |
| **`ManagementClass`** | Lifecycle & retention | Controls compression (`zstd`), immutable **Generation Data Group** depth (`generations: N`), WORM locks, and scrub cadence. |

#### Four Typed Datasets (`DataClass`)
All four mount cleanly into standard POSIX paths so existing Linux tools work unchanged:

1. **`POSIX-TREE`** — General files and directories with instant CoW clones, snapshots, and file-structured metadata forks (Solaris `O_XATTR` style — useful for attaching signatures, indexes, or crash diagnostics without 4 KiB `xattr` limits).
2. **`PAGE-STORE`** *(mainframe VSAM heritage)* — Fixed `8 KiB`, `16 KiB`, or `64 KiB` aligned CoW pages with **atomic single-write semantics** (no torn pages). PostgreSQL can disable `full_page_writes` (~2× less WAL write volume), and [LexDB](LEXDB.md) avoids double copy-on-write.
3. **`APPEND-LOG`** *(mainframe System Logger `IXGLOGR` heritage)* — Immutable, checksummed append-only streams with built-in ring retention and adjacent index forks. Built for Raft logs, database WALs, and [LexWatch](LEXWATCH.md) `zstd`+Bloom logs — zero read-modify-write and zero directory churn.
4. **`CAS-IMAGE`** *(Plan 9 Venti heritage)* — Immutable `64 KiB` `SHA-384`-addressed Merkle trees for container roots, shared libraries, and packages.

### Absorbing `LexCAS`: Writable Containers With `636 KiB` RAM Sharing
Today in [LexPlex](LEXPLEX.md), `LexCAS` sits *on top of* `ext4` using hardlink trees under `/mnt/var/lexcas/` — which keeps container RAM tiny (`444–636 KiB`/container) but requires a read-only container rootfs and an external mark-and-sweep GC (`POST /cas/gc`).

With `CAS-IMAGE` built straight into LexFS:
- **Sub-millisecond container launch:** Spawning a container is a single CoW dataset clone of its `CAS-IMAGE` root — zero hardlink farm creation, zero tarballs, zero `overlayfs`.
- **Writable container roots without `overlayfs`:** Containers can write freely to `/etc` or `/var` via normal CoW block allocation, removing the read-only rootfs caveat vs. Docker.
- **Content-addressed `SHARE_RO`:** Keying LexKernel's Ring-0 `LexFsDataCache` by **`SHA-384` block digest** (rather than `(dev, ino)`) means unmodified pages across different containers, snapshots, and teams still map to the exact same physical 4 KiB RAM pages.
- **Unified reclamation:** Retiring an old deployment unlinks its dataset clone; normal CoW reference/deadlist reclamation frees unreferenced `64 KiB` chunks automatically.

### Atomic System Environments (`beadm` × ~1 ms Kernel Hot-Swap)
LexKernel already applies post-quantum signed Ring-0 kernel updates in ~1 ms and rolls back automatically in ~1.6 ms if a canary faults. Pairing that with **Solaris-style Atomic System Environments** binds the Ring-0 kernel binary, `lexinit`, Ring-3 drivers, and system libraries into one signed CoW root dataset. Canary rollouts and automatic rollbacks become **atomic across both kernel and userland**, eliminating half-upgraded systems forever.

---

## 2. Cluster Architecture (`LexPlex`)

LexPlex intentionally refuses shared read-write POSIX network filesystems (NFS, CephFS, distributed lock managers) because distributed lock contention destroys tail latency and invites split-brain. LexFS preserves that discipline while giving 3-to-16-server clusters seamless storage failover, self-healing, and logical dataset management.

### Lease-Fenced Active/Standby Failover (`2–4 ms` Storage Promotion)
Every replicated dataset stamps its Raft **`lease_generation`** and **`owner_node_id`** directly into its on-disk Uberblock. Writes stay fast (local NVMe + 1 synchronous `LexWire` RTT of encrypted CoW deltas to the hot standby).

```mermaid
sequenceDiagram
    participant App as Stateful Service (Primary)
    participant N1 as Server 1 LexFS (Owner · gen=7)
    participant Raft as LexPlex Raft (250 ms Lease)
    participant N2 as Server 2 LexFS (Hot Standby)

    App->>N1: Commit TXG / Intent Log Write
    par Local NVMe + Encrypted Sync Mirror
        N1->>N1: Write 64 KiB AEAD Blobs + SHA-384
        N1->>N2: Stream Encrypted Delta (LexWire · WLM Tagged · gen=7)
    end
    N2-->>N1: Durable ACK on Standby Local NVMe
    N1-->>App: Commit OK (0 Lost Transactions)

    Note over N1: Abrupt Power Cut (kill -9)
    Raft->>Raft: Wait Remaining Lease + 20 ms Skew Guard Band
    Raft->>N2: Promote Dataset (Bump generation = 8)
    N2->>N2: Flip Active Uberblock to gen=8 (~1-2 ms · No fsck)
    Note over N2: Standby Now Active Primary (Stale gen=7 Frames Dropped)
```

- **No `fsck`, no slow WAL replay:** Because the standby already holds every committed Merkle block on its local NVMe, promotion is just activating the latest signed Uberblock at `generation = g + 1`.
- **Mathematical split-brain immunity:** If the old primary recovers after a partition, both Raft and `LexWire` immediately reject stale `generation = g` frames.

### Zero-Knowledge Standbys & Plex-Wide Self-Healing
- **Zero-knowledge replication:** Every encrypted `64 KiB` block is stored as a self-authenticating `AES-256-GCM` ciphertext blob addressed by `SHA-384(ciphertext_blob)`. A standby or backup server can receive, store, verify, and scrub a team's dataset **without ever holding the team's decryption key** until promoted.
- **Cluster self-healing without local RAID overhead:** On servers with only 1–2 NVMe drives, if a local read detects silent bit-rot (a `SHA-384` mismatch against its parent Merkle pointer), the shard fetches the exact verified block from any Plex peer holding that hash over `LexWire`, rewrites the bad sector, and emits a deduplicated [LexWatch](LEXWATCH.md) `FFDC` media-health event.

### Lock-Free Cross-Node Snapshots & Mainframe Generation Data Groups (GDGs)
- **Single writer, any-node immutable readers:** Only one node holds the mutable write lease, but any node in the 3–16 server Plex can read or stream an immutable signed snapshot `(dataset_id, txg, merkle_root_sha384)` lock-free — for analytics, backups, `LexWatch` forensics, or seeding [LexDB](LEXDB.md) read replicas without touching the primary's cache or I/O queues.
- **First-class GDGs:** Batch pipelines, checkpoints, and compliance archives write into generation `(+1)` and atomically commit it to `(0)` on close, while `(-1)..(-N)` stay immutable, space-shared, and automatically pruned by `ManagementClass`.

### Mainframe ICF Catalog in LexPlex Raft
Just as IBM's Integrated Catalog Facility (ICF) decouples logical dataset names from physical disk addresses, LexPlex's Raft catalog tracks logical datasets across the cluster. Teams declare what they need in `lex.yaml` — never device paths, PV/PVCs, or backup scripts:

```yaml
datasets:
  - name: ledger-data
    data_class: page-store        # 16 KiB atomic pages, no torn writes
    storage_class: latency-sla    # dedicated ZIL + reserved NVMe queue slots
    management_class: g-7-daily   # 7 immutable GDG generations, zstd
    replication: sync-standby     # lease-fenced active/standby over LexWire
    encryption: team-pqc          # ML-KEM-1024 wrapped, zero-knowledge standby
```

---

## 3. Post-Quantum Security (CNSA 2.0)

Following the NSA's **December 2, 2026** advisory accelerating post-quantum migration — with the **January 1, 2027** CNSA 2.0 acquisition gate and **2027 Operating System** milestone arriving immediately — bolt-on encryption is no longer enough. Stolen drives, snapshots, and intercepted replication streams face immediate **"harvest now, decrypt later" (HNDL)** exposure if keys are wrapped with classical RSA or ECC alone.

LexKernel and LexPlex already ship NIST ACVP-verified `ML-DSA-87`, `ML-KEM-1024`, `SHA-384`, `AES-256-GCM`, and `--crypto-profile=cnsa2-strict` ([control-plane-and-security.md](lexell/docs/lexplex/control-plane-and-security.md)). LexFS extends that exact envelope down to every block on NVMe:

```mermaid
flowchart TD
    root["Cluster / Operator Trust Root (ML-DSA-87 · Optional LMS/XMSS Boot Verifier)"]
    grant["Signed TeamGrant & System Environment Uberblock"]
    kek["Team / Cluster Key Wrapping (HYBRID_KEM1024 or CNSA2_MLKEM1024)"]
    dmk["Dataset Master Key (256-bit · Wrapped in Header & Raft Catalog)"]
    dek["Epoch DEK (Derived via HKDF-SHA-384 every 2^28 Blocks)"]
    blk["64 KiB Block Encryption (AES-256-GCM · Monotonic CoW Nonce txg_id + block_seq)"]
    merkle["Parent Merkle Pointer (48-byte SHA-384 of Ciphertext Blob)"]

    root --> grant
    grant --> kek
    kek -->|"Unwrap at Mount Only (0 Per-IO PQC Cost)"| dmk
    dmk --> dek
    dek --> blk
    blk --> merkle

    classDef cRoot fill:#b91c1c,stroke:#7f1d1d,color:#ffffff
    classDef cPqc fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cSym fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cDisk fill:#1a7f37,stroke:#116329,color:#ffffff
    class root,grant cRoot
    class kek cPqc
    class dmk,dek,blk cSym
    class merkle cDisk
```

- **Zero PQC overhead on the I/O hot path:** `ML-KEM-1024` and `ML-DSA-87` run *only* on dataset mount, key rotation, Uberblock/image verification, and peer handshake — never per read or write. Bulk data uses hardware-accelerated `AES-256-GCM` and `SHA-384`, which are already quantum-safe under CNSA 2.0.
- **CoW-safe nonces eliminate GCM wear limits:** Random 96-bit GCM nonces hit collision bounds after ~2³² writes under one key. Because CoW never overwrites a block in place, LexFS uses strictly monotonic `(txg_id || block_seq)` nonces paired with `HKDF-SHA-384` epoch subkeys.
- **Native `SHA-384` from day one:** Standardizing on 48-byte `SHA-384` Merkle and `CAS-IMAGE` digests satisfies CNSA 2.0 directly with zero `SHA-256` migration debt.
- **Instant key rotation & cryptographic shredding:** Rotating a team's PQC key, switching `hybrid-pqc → cnsa2-strict`, or provably erasing a retired dataset re-wraps or destroys only a ~1–2 KiB header — never rewriting terabytes of flash.
- **Firmware/boot signing ready:** Supporting a tiny (~250 LOC) NIST SP 800-208 **LMS / XMSS** hash-based verifier for offline-signed UEFI/boot environment roots directly satisfies NSA's earliest software/firmware signing mandate.

---

## 4. Performance: Start Fast, and Stay Fast

Fast day-1 benchmarks are easy. The hard problem in copy-on-write storage is staying just as fast after a year of random database overwrites, snapshots, and 80% disk utilization.

### Starting Fast (Day-1 Throughput & Latency)
- **Zero-copy Ring-0 reads:** Hot clean CoW blocks and shared libraries are served directly from `LexFsDataCache` (`SHARE_RO`) without entering Ring 3.
- **Batched `2 MiB` I/O & `LexRing` leases:** Sequential traffic amortizes Ring-3 IPC to 1 hop per `2 MiB` (`SYS_LEXELL_BLK_BATCH`), while `PAGE-STORE` and `APPEND-LOG` databases can use capability-fenced `LexRing` extent leases directly to NVMe.
- **Hardware SIMD crypto in Ring 3:** LexKernel enables full Ring-3 **AVX-512 (`XCR0 = 0xE7`)** on x86-64-v3+ hardware — running **VAES + VPCLMULQDQ** (`AES-256-GCM` at 8–20+ GB/s/core) and multi-buffer `SHA-384` faster than Gen4/Gen5 NVMe.
- **One sequential write per `fsync()`:** Each WLM class writes `fsync` records to a dedicated circular **Intent Log** with **group commit** (coalescing concurrent syncs in the same event-loop turn), while the CoW B+tree absorbs dirty blocks asynchronously in contiguous `2 MiB` batches.

### Staying Fast (Preventing the Six CoW Aging Cliffs)

```mermaid
flowchart LR
    subgraph pool["NVMe Pool Divided into Fixed 16 MiB Temperature-Separated Zones"]
        z1["Hot Zones: APPEND-LOG & Per-Class ZIL (Short Lifetime · Sequential Wrap)"]
        z2["Warm Zones: PAGE-STORE (Aligned 8K/16K/64K DB Pages)"]
        z3["Mixed Zones: POSIX-TREE (Delayed 2 MiB Extent Coalescing)"]
        z4["Cold Zones: CAS-IMAGE (Immutable 64 KiB SHA-384 Blocks)"]
        z5["Reserved Headroom: 10-15% Hidden Margin (Keeps Allocator & SSD FTL Flat)"]
    end

    comp["Batch-Only Zone Compactor (Triggers Under 40% Live · Yields to Latency-SLA)"]
    trim["Whole-Zone NVMe DEALLOCATE (16 MiB Clean TRIM · Zero 4 KiB TRIM Storms)"]

    z2 -->|"O(1) live_bytes Counter"| comp
    z3 -->|"O(1) live_bytes Counter"| comp
    comp -->|"Sequential Rewrite"| z3
    comp --> trim

    classDef cHot fill:#b91c1c,stroke:#7f1d1d,color:#ffffff
    classDef cWarm fill:#9a6700,stroke:#6e4900,color:#ffffff
    classDef cMix fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cCold fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cRes fill:#4b5563,stroke:#374151,color:#ffffff
    class z1 cHot
    class z2 cWarm
    class z3 cMix
    class z4 cCold
    class z5 cRes
```

1. **Fixed 16 MiB Zones + Hard 10–15% Reserve:** Per-zone bitmaps (`tzcnt`/SIMD O(1) allocation) and a mandatory hidden headroom margin prevent free-space Swiss cheese and keep the NVMe controller's internal FTL out of its 85%+ cliff.
2. **Temperature Separation (Write Amplification Near 1.0×):** Separating hot `APPEND-LOG` writes from cold immutable `CAS-IMAGE` data into distinct 16 MiB zones (tagged with NVMe FDP / Write Streams when hardware supports them) prevents SSD controllers from repeatedly copying cold data during flash erase cycles.
3. **WLM-Capped Background Compaction:** Every zone maintains a single 8-byte `live_bytes` counter (O(1), zero disk scans). When a zone drops below ~40% live, surviving extents relocate sequentially into a fresh zone and the entire 16 MiB zone is TRIMmed in one command — strictly under the `batch` WLM class, never touching the 25% reserved NVMe queue slots.
4. **O(1) Snapshot Unlink & Bounded Lazy Reap:** Ownership is tracked by birth-TXG / dataset deadlists rather than millions of per-extent back-references (`btrfs qgroups`-style stalls cannot happen). Unlinking a snapshot is O(1); zone reclamation drains in bounded `batch` slices (e.g., max 2 ms/turn), and `ManagementClass` caps GDG depth declaratively.
5. **Per-Team Scan-Resistant `S3-FIFO` Cache:** Each team has a strict bounded cache quota (`ServiceCtx`). A `batch` analytics scan expires inside the small probationary FIFO without evicting a `latency-sla` team's hot working set.
6. **Zero Idle Disk Wear + Aged-Disk CI Gates:** Strict event-driven flushes guarantee **0 idle IOPS**. Verification gates will test **pre-aged volumes** (80% full, 100K+ random overwrites, 50 snapshot create/delete cycles, 100% concurrent `batch` flood) and fail the build if aged throughput, `latency-sla` `fsync` p99, or write amplification regresses.

---

## 5. Clean-Room and Patent Hygiene

Enterprise storage is one of the most heavily patented domains in software. LexFS is intentionally shaped to stay on **pre-2005 public-domain prior art and royalty-free NIST/academic standards**, avoiding active vendor patent thickets *and* simplifying the implementation at the same time:

| Design Choice | What LexFS deliberately avoids | Clean-room primitive LexFS uses instead |
|---|---|---|
| **Encryption & zero-knowledge replication** | ZFS-specific `blkptr_t` IV/MAC-in-parent layouts & proprietary encrypted backup streams | Standard NIST `AES-256-GCM` self-authenticating blobs addressed by `SHA-384(ciphertext_blob)` (Plan 9 Venti 2002 + FIPS 197 / 180-4) |
| **Deduplication** | General-purpose inline mutable dedup, rolling-hash CDC, & flash dedup indexes | Fixed `64 KiB` `SHA-384` CAS **only** for immutable `CAS-IMAGE` trees; direct CoW clones for mutable datasets |
| **Scan-resistant caching** | Post-2006 multi-tier flash-cache / ARC continuation variants | **`S3-FIFO`** (open academic SOSP 2023) or **`2Q`** (VLDB 1994) partitioned per team |
| **Cluster failover** | SAN path-switching / HyperSwap protocols & distributed POSIX lock managers | Classic time-bounded leases (1989) + Raft epoch fencing + single-primary delta shipping |
| **I/O fairness** | Proprietary distributed adaptive array-QoS control loops | Local Weighted Fair Queueing / EEVDF (1989–1995) + static 25% NVMe queue reservation |
| **Post-quantum crypto** | Non-standard or proprietary lattice schemes | NIST-cleared FIPS 203 (`ML-KEM-1024`), FIPS 204 (`ML-DSA-87`), SP 800-208 (`LMS`/`XMSS`) |

---

## At a Glance: Traditional Linux Storage Stack vs. LexFS

| What matters in production | Traditional Linux (`ext4`/`btrfs` + LUKS + `overlayfs` + Ceph) | LexFS (on [LexKernel](LEXKERNEL.md) & [LexPlex](LEXPLEX.md)) |
|---|---|---|
| **Filesystem crash blast radius** | Ring-0 bug panics the entire host | **1 Ring-3 dataset shard** restarts in ms; other datasets keep running |
| **Multi-core locking** | Shared VFS / extent / journal locks | **Zero locks** (shared-nothing single-writer CoW B+tree per dataset) |
| **Container rootfs & RAM** | Tarballs + `overlayfs` + duplicated page cache | **Sub-ms CoW clone** of `CAS-IMAGE`, writable rootfs, **`SHARE_RO` by `SHA-384`** |
| **Database double-writes** | Torn 4 KiB blocks force `full_page_writes` / doublewrite | **`PAGE-STORE`** atomic aligned pages + direct `LexRing` extent leases |
| **Background noise isolation** | Shared journal & global page cache cause tail spikes | **Per-class Intent Logs, per-team `S3-FIFO`, & 25% reserved NVMe slots** |
| **Post-quantum security** | Manual multi-layer retrofits (`dm-crypt`, TPM, KMS, TLS) | **Native CNSA 2.0** (`ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM`, `SHA-384`) |
| **Cluster failover** | 10–45 s cold recovery or distributed POSIX lock manager | **`2–4 ms` Uberblock promotion** under Raft lease + zero-knowledge standby |
| **Aging at 80% full** | Fragmentation, snapshot-delete freezes, SSD FTL cliff | **Temperature-separated 16 MiB zones, 10–15% reserve, `batch` compaction** |
| **Idle disk wear** | Periodic journal commits & `atime` churn | **0 idle IOPS** (strictly event-driven flush) |

---

## 6. How LexFS Fits With `ext4` and `btrfs`

LexFS does not replace Linux disk interoperability — it builds directly on the foundation already underway:

- **`ext4` (`lexfsd`, shipped today):** Keeps existing Linux root disks and USB sticks mountable seamlessly across LexKernel and Linux.
- **`btrfs` (port in progress):** Adds Linux-compatible CoW snapshots/compression and drives the Ring-3 VFS ABI generalization (`lexfs.lxl`, multi-mount, dynamic `statfs`, CoW hooks) that LexFS will also run on.
- **LexFS (Phased Rollout):**
  1. **Phase 1 — Single-Node Core:** Shared-nothing Ring-3 CoW B+tree shard over `LexFS` + `LexRing`, 16 MiB zones, `SHA-384` Merkle tree, CNSA 2.0 `ML-KEM-1024` / `AES-256-GCM` envelopes, `S3-FIFO` cache, and `CAS-IMAGE` container clones with content-hash `SHARE_RO`.
  2. **Phase 2 — Typed Datasets & Aged-Disk Gates:** `PAGE-STORE`, `APPEND-LOG`, per-class group-committed Intent Logs, `LexRing` direct extent leases, GDGs, Atomic System Environments (`beadm` × ~1 ms hot-swap), and full Aged-Disk CI performance gates.
  3. **Phase 3 — LexPlex Cluster Storage:** Raft ICF Dataset Catalog, lease-fenced `generation` Uberblocks, encrypted `LexWire` sync-standby delta replication (`2–4 ms` failover), lock-free cross-node snapshots, and Plex-wide Merkle self-healing.
