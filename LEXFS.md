# LexFS

**One clean, post-quantum, copy-on-write filesystem built from first principles for [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md) — engineered to start fast on day 1, run for decades without downtime or forklift migrations, and enforce organisation & team isolation all the way to flash.**

> [!NOTE]
> **Architectural Design Proposal.** Today, LexKernel ships with crash-safe Ring-3 `ext4` (`lexfsd`) and Ring-3 `btrfs` (`lexbtrfsd`) for Linux disk interchange and VFS generalization. **LexFS** is the design for a clean-room, Lexell-native filesystem (**~15–20K LOC** for the Phase 1 single-server core; **~40–55K LOC** across all three phases) that unifies local storage, `LexCAS` containers, hierarchical org/team QoS & quotas, CNSA 2.0 encryption, and LexPlex cluster failover into one coherent subsystem.

---

Modern server storage is an accidental stack of six separate layers that do not understand each other: a POSIX filesystem (`ext4`, `xfs`, `btrfs`), block encryption (`dm-crypt`/LUKS), container layering (`overlayfs` + tarballs), a database's own crash-protection workarounds (`full_page_writes`, doublewrite buffers), a cluster storage daemon (Ceph/NFS/Rook), and external backup/snapshot tooling.

That layered compromise creates five everyday operational problems:

- **Storage is blind to organisations, teams, and workloads** — flat per-team shares can be gamed by splitting one organisation into many teams; a single runaway `batch` job can fill a shared NVMe pool (`ENOSPC`), flush the global page cache, and spike foreground database latency for every neighbour.
- **Databases, containers, and logs fight POSIX** — databases write every page twice to survive torn 4 KiB blocks; containers unpack duplicate tarballs onto `overlayfs` (or fall back to read-only hardlink trees); log engines share flash erase blocks with cold static data — yet pushing application schemas into the filesystem creates even worse migration lock-in.
- **Filesystems degrade with age and fight hardware lifecycles** — copy-on-write filesystems benchmark well on an empty drive and slow down 3×–10× at 80% full, while drive swaps, capacity growth, format upgrades, cipher transitions, and silent bit-rot force maintenance windows and forklift migrations.
- **Security lags the post-quantum timeline** — classical key wrapping exposes stolen drives and backups to "harvest now, decrypt later" attacks, while multi-tenant isolation relies on fragile host permissions instead of cryptographic boundaries.
- **Cluster failover forces a bad trade-off** — teams choose between 30-second cold restarts on node failure or distributed POSIX lock managers that destroy tail latency and invite split-brain.

**LexFS** solves all five with **one universal copy-on-write byte-stream engine** — combining proven mainframe storage discipline (**IBM DFSMS policies, Generation Data Groups, ICF Catalogs, WLM isolation**) with classic open systems design (**Plan 9 Venti, shadow paging, Merkle trees, `S3-FIFO`, Raft leases**) on top of LexKernel's zero-lock Ring-3 architecture and LexPlex's 3-to-16-server Sysplex model.

[Design Principles](#design-principles) · [Where Each Feature Lives](#where-each-feature-lives-lexkernel-vs-lexfs-vs-lexplex) · [1. Universal CoW Engine (`LexKernel`)](#1-one-universal-cow-engine-standalone-lexkernel) · [2. Org & Team QoS and Quotas](#2-multi-organisation-and-multi-team-qos-quotas-and-isolation) · [3. Post-Quantum Security (CNSA 2.0)](#3-post-quantum-security-cnsa-20) · [4. Start Fast & Run for Decades](#4-performance-and-multi-decade-longevity-zero-hot-path-tax) · [5. Zero-Downtime Disk Ops](#5-zero-downtime-disk-replacement-and-online-storage-expansion) · [6. Cluster Architecture (`LexPlex`)](#6-cluster-architecture-lexplex-316-servers) · [7. Clean-Room & Patent Hygiene](#7-clean-room-and-patent-hygiene) · [Comparison](#at-a-glance-traditional-linux-storage-stack-vs-lexfs) · [8. Phased Path](#8-relationship-to-ext4-and-btrfs)

---

## Design Principles

Every decision in LexFS follows six non-negotiable rules:

1. **One universal byte-stream CoW engine — zero schemas in the filesystem:** Schema evolution belongs in databases ([LexDB](LEXDB.md), PostgreSQL) and applications, *never* in the filesystem. Instead of typed record formats or four separate storage engines, LexFS has **one** POSIX CoW B+tree parameterized by three schema-free physical policies (`block_size`, `temperature`, `mode`) — one format to verify, compact, replicate, and support for 30 years.
2. **Zero locks, single-writer shards, tiny Ring 0:** Each dataset is a single-writer CoW B+tree running in Ring 3 with exclusive ownership of its `16 MiB` zones — zero Ring-0 filesystem parsers, zero internal CPU locks, and a fault in one shard restarts *only* that shard.
3. **Standalone first, cluster-ready without rewrites:** A single [LexKernel](LEXKERNEL.md) server gets full CoW snapshots, CNSA 2.0 encryption, org/team QoS & quotas, online drive replacement, and `CAS` containers with zero cluster dependencies. [LexPlex](LEXPLEX.md) layers Raft policy, ICF catalog naming, and `2–4 ms` cross-server failover cleanly on top.
4. **Hierarchical `Org → Team → WLM Class` QoS & O(1) quotas:** Signed organisation ceilings, delegated team budgets, three-level fair scheduling, guaranteed space floors, and O(1) CoW quotas prevent both team-splitting attacks and `ENOSPC` noisy neighbours.
5. **Built to run for decades — at zero hot-path cost:** Online drive add/drain/retire, self-describing versioned control blocks, live Ring-3 shard hot-swap, lazy cipher migration, O(1) mount recovery, and bit-rot scrubbing all run strictly out-of-band under `batch` WLM priority so foreground latency stays flat.
6. **CNSA 2.0 & clean-room patent hygiene from day one:** Reuses LexKernel/LexPlex's NIST ACVP-verified post-quantum crypto and strictly pre-2005 public prior art + open NIST/academic standards.

---

### Where Each Feature Lives (`LexKernel` vs. `LexFS` vs. `LexPlex`)

A core Lexell rule is that **Ring 0 stays tiny (~75K LOC, 0 locks)** and **a single standalone `LexKernel` server works completely without `LexPlex`**:

| Capability | `LexKernel` Ring 0 (Tiny, 0 Locks) | Ring-3 `LexFS` (Standalone Single Server) | `LexPlex` (3–16 Server Cluster) |
|---|---|---|---|
| **Data Path & Caching** | `LexFsDataCache` (`(datasetId, obj_id, pageIdx) → physFrame`), `2 MiB` `LexFS` SHM v6 (`128-bit` handles), `LexRing` DMA/leases | Single-writer CoW B+tree shards, Ring-3 `(dedupScope, sha384) → physFrame` dedup on miss/fault, DFSMS policy knobs, per-dataset ZIL (WLM group-commit), `S3-FIFO` cache | — *(reads & writes stay 100% local NVMe speed)* |
| **Events & VFS Coherence** | Zero-IPC Ring-0 `inotify` (keyed by `FileHandle`), `open_by_handle_at`, seqlock + active-CR3 `invlpg`, `MAP_SHARED` flush | Bounded Ring-3 → Ring-0 SPSC event ring (`LexRing` commits, GDG flips, quota & media alerts) | Cross-node failover & snapshot-publish notifications into `LexWatch` |
| **Containers & Boot** | `chroot` / `ServiceCtx`, ~1 ms Ring-0 live hot-swap | Immutable `cas` CoW clones, local Atomic System Environments (`beadm`) | Cluster `CAS` delta push, fleet canary OS rollouts & auto-rollback |
| **Org/Team QoS & Quotas** | `orgId` + `teamId` tags in `ServiceCtx` & `diskq.lxl`, 25% reserved NVMe slots | 3-level WLM I/O scheduler, `cap_iops`/`cap_mbps`, O(1) quotas (`-EDQUOT`), floors (`lexfsctl`) | Signed `OrgGrant` + `TeamGrant` in Raft, `org_admin` delegation, ICF catalog |
| **CNSA 2.0 Security** | `ML-DSA-87` / optional `LMS` boot & hot-swap verify | `ML-KEM-1024` header wrap, `HKDF-SHA-384` epoch DEKs, `AES-256-GCM`, `SHA-384` Merkle | Cluster trust root, Raft wrapped key catalog, `LexWire` PQC replication |
| **Longevity & Media Ops** | `LexVFIO` NVMe hot-plug & DMA lease quiesce/drain | 16 MiB zones, `rmap` compaction, online `add`/`drain`/`retire`, local mirror heal, live shard hot-swap, local WORM/GDGs | `SYNC → DEGRADED_SOLO → CATCHUP` mirroring, `2–4 ms` failover, Plex peer self-healing, Raft WORM clock, `lexctl` fleet CLI |

---

## 1. One Universal CoW Engine (Standalone `LexKernel`)

LexFS treats the **Dataset** as the unit of isolation, policy, concurrency, and failure recovery — while keeping **every** dataset on the exact same byte-stream CoW B+tree format.

```mermaid
flowchart LR
    subgraph apps["Applications & Services (100% Standard POSIX + Optional LexRing)"]
        linux["Unmodified Linux Binaries (PostgreSQL, Go, Node, JVM, .NET)"]
        native["Native Lexell Engines (LexDB, LexWatch, LexPlex)"]
    end

    subgraph r0["LexKernel Ring 0 (0 Locks · Shared-Nothing · ServiceCtx orgId+teamId)"]
        cache["HHDM LexFsDataCache (O(1) by datasetId + obj_id + pageIdx → physFrame)"]
        chan["LexFS SHM Channel (2 MiB Bulk Slots · Org/Team/WLM Tags)"]
        lease["LexRing Extent Leases (Read / CoW Staging / Opt-In Raw Volume)"]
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

### Three Schema-Free Policy Knobs (No Typed Records, No Migration Lock-In)
Inspired by IBM DFSMS (1988) and ZFS dataset properties, every dataset is ordinary POSIX files, directories, and optional Solaris-style arbitrary-size byte-stream attribute forks (`O_XATTR`), tuned by **three orthogonal physical properties** plus lifecycle retention (`ManagementClass`):

| Policy Knob | Values | What it controls (same CoW B+tree underneath) |
|---|---|---|
| **`block_size`** | `4K` / `8K` / `16K` / `64K` *(max)* | Sets the dataset's **maximum** logical block, `AES-256-GCM`, and `SHA-384` Merkle granularity. Tiny files (`<= ~2 KiB`) live **inline inside the B+tree leaf** (1 NVMe read, zero space waste); sub-block tails and `zstd`-compressed blocks allocate into the smallest matching power-of-2 slab zone (`4K..64K`) for zero intra-zone fragmentation and minimal SSD wear. Combined with the **2-barrier TXG commit protocol and CoW-only ZIL replay** (Section 4), aligned writes of `block_size` are tear-proof (`8K` PostgreSQL can safely run `full_page_writes = off` for ~2× less WAL; `16K` [LexDB](LEXDB.md) avoids `64 KiB` read-modify-write). |
| **`temperature`** | `hot` / `warm` / `general` / `cold` | Routes zone allocations to separate `16 MiB` NVMe zone pools (and NVMe FDP / Write Streams when present) so short-lived WALs / [LexWatch](LEXWATCH.md) logs (`hot`), databases (`warm`), general files (`general`), and immutable binaries (`cold`) never collide inside one SSD erase block. |
| **`mode`** | `rw` / `cas` / `worm` | Standard mutable POSIX tree (`rw`); immutable `64 KiB` `SHA-384`-indexed tree (`cas`) for instant container clones and org-scoped `SHARE_RO` frame deduplication; or monotonic-clock compliance lock (`worm`). |

**Policy evolution:** `temperature` is live-mutable at any time (new CoW writes simply allocate from the new zone pool while existing blocks keep reading cleanly). In Phase 1, **`block_size` is fixed at dataset creation** so every dataset keeps clean slab/AEAD/Merkle uniformity without ciphertext slicing or mixed-granularity read-modify-write; changing `block_size` uses an explicit create-new-dataset + stream + atomic cutover.

### Absorbing `LexCAS`: Writable Containers With `636 KiB` RAM Sharing
Today in [LexPlex](LEXPLEX.md), `LexCAS` lives *on top of* `ext4` using hardlink farms under `/mnt/var/lexcas/` — keeping incremental RAM tiny (`444–636 KiB`/container) at the cost of a read-only container rootfs and an external GC (`POST /cas/gc`).

With `mode: cas` (`block_size: 64K`, `temperature: cold`) native in LexFS:
- **Sub-millisecond container launch:** Spawning a container is a single CoW clone of a `cas` dataset — zero tarballs, zero hardlink trees, zero `overlayfs`.
- **Writable container roots without `overlayfs`:** Processes can write freely to `/etc` or `/var` via normal CoW block allocation, removing the read-only rootfs caveat vs. Docker.
- **Two-layer scoped `SHARE_RO` deduplication (fast Ring-0 lookup, zero cross-org oracle):** Ring 0 never parses B+trees or stores 48-byte `SHA-384` keys (which would bloat `LexFsDataEnt` 4× from `16 B` to `>= 64 B` and break per-inode invalidation). Instead, `SHARE_RO` splits cleanly across two layers:
  - **Ring 0 (O(1) hot path, compact):** `LexFsDataCache` stays keyed by **`(datasetId, obj_id, pageIdx) → physFrame`** with per-inode Bloom invalidation (`dataInoBits`) hashed on `(datasetId, obj_id)` and multi-dataset `PTE_FILE_RO` / VMA mappings.
  - **Ring 3 (miss/fault path, scoped dedup authority):** On a Ring-0 miss (`OP_GET_CACHE_PAGES` / `OP_READ`), the Ring-3 LexFS shard resolves the block's `SHA-384` in the CoW B+tree and looks up **`(dedupScope, sha384) → pinnedPhysFrame`**, where `dedupScope` is strictly **`orgId`** for org-owned datasets (two organisations never share physical RAM frames or dedup residency) or **`ORG_ID_SYSTEM = 0`** *exclusively* for operator-signed (`ML-DSA-87`/optional `LMS`), public, read-only `_system` base images. Ring 0 then inserts `(datasetId, obj_id, pageIdx) → physFrame` under its seqlock, so all subsequent reads and faults for containers in that org (or `_system`) hit in Ring 0 in O(1) on the exact same deduplicated 4 KiB physical frame — preserving `444–636 KiB`/container RAM sharing for shared OS/runtime libraries without exposing a cross-org existence/timing oracle.
  - *(Threat-model boundary: scoping dedup by `orgId` closes the software cross-org existence/timing oracle and shared-frame Flush+Reload surface; hardware CPU/LLC/SMT microarchitectural side-channel boundaries for mutually hostile tenants remain governed by [security-and-limits.md](lexell/docs/lexkernel/security-and-limits.md) Section 2.)*
- **Unified reclamation:** Retiring a container unlinks its dataset clone; normal CoW deadlist reclamation frees unreferenced `64 KiB` chunks automatically.

### Shared-Nothing Shards, Explicit Crash Contract & Safe `LexRing` Leases
- **One writer per dataset, exclusive zone ownership:** Each dataset owns a private CoW B+tree and exclusive ownership of its `16 MiB` zones, homed on a chiplet-local Ring-3 shard with its own NVMe queue pair. A fault stops and restarts *only* that shard (`FRR`/`FFDC`); high-isolation organisations can run dedicated Ring-3 shards so two orgs never even share a Ring-3 heap.
- **Deterministic Ring-3 shard crash contract (`mount_generation`):** Ring 0 maintains a monotonic **`mount_generation`** per mounted dataset, bumped atomically on every Ring-3 shard crash/restart. All committed TXGs and `fsync`ed ZIL records survive with zero loss via CoW-only ZIL replay, and open-but-unlinked files are reclaimed from a persistent **orphan inode list**. For uncommitted writes across PostgreSQL, JVM, and Go workloads, Ring 0 enforces one unconditional POSIX contract:
  - **Dirty `MAP_SHARED` mappings:** All writable/dirty `MAP_SHARED` PTEs bound to the crashed `mount_generation` are invalidated immediately so any subsequent load/store delivers **`SIGBUS`** (clean immutable `SHARE_RO` pages stay valid without disruption).
  - **Pre-crash dirty writable FDs:** Tracked per FD (`errseq_t`-style dirty generation); any writable FD carrying un-`fsync`ed writes from a prior `mount_generation` is permanently poisoned and returns **`-EIO`** on subsequent `write()`, `fsync()`, `fdatasync()`, and `close()` until closed and reopened (preventing database checkpointers from ever advancing past lost dirty pages).
  - **Clean & newly opened FDs:** Clean read-only FDs and newly opened FDs attach transparently to the restarted shard's new `mount_generation` once ZIL replay completes.
- **Safe `LexRing` direct-I/O boundaries:** Direct-to-NVMe `LexRing` leases operate strictly in three modes — and all outstanding DMA leases are quiesced and drained (waiting for in-flight NVMe CQEs) before any zone move or live shard hot-swap:
  1. **Direct Read Leases:** Zero-copy NVMe DMA reads of immutable committed extents.
  2. **CoW Staging Write Leases:** Writes land only in freshly pre-allocated unshared staging extents and return to the FS shard to verify/encrypt, link into the Merkle tree, and replicate atomically.
  3. **Opt-In `raw-volume` (`zvol`-style):** For trusted native engines like [LexDB](LEXDB.md) that explicitly manage their own block checksums, encryption, and WAL replication over NVMe.
- **Atomic System Environments (`beadm` × ~1 ms Kernel Hot-Swap):** Binds the Ring-0 kernel image, `lexinit`, Ring-3 drivers, and system libraries into one signed CoW root dataset so upgrades and canary auto-rollbacks are atomic across both kernel and userland.

### Kernel Integration: 128-Bit File Handles, `inotify` Events & Cache Coherence
Running filesystems in Ring 3 requires a clean VFS contract between Ring 0 and Ring-3 shards:

- **128-bit immutable File Handles (`LexFS` SHM v6):** Instead of inheriting `ext4`'s 32-bit `ino: u32` (which wraps over decades of container/temp churn and invites ABA cache-coherence bugs), Ring 0 and Ring-3 shards exchange a self-contained **128-bit `FileHandle` (`{ dataset_id: u32, obj_id: u64, generation: u32 }`)**:
  - `obj_id` is a monotonic 64-bit ID (never reused), mapping cleanly to POSIX `stat(2)` (`st_dev = (pool_id, dataset_id)`, `st_ino = obj_id`).
  - Open Ring-0 FDs reconnect statelessly after a Ring-3 shard crash or live hot-swap; handles for unlinked files fail closed with `-ESTALE`.
  - Unlocks Linux `open_by_handle_at(2)` natively.
- **Zero-IPC `inotify` + Async Ring-3 Event Ring:**
  - **Local POSIX fast path:** LexKernel's Ring-0 `inotify` watcher table (`inotify_init1`/`add_watch`/`rm_watch`, bounded per `ServiceCtx`) keys watches by **128-bit `FileHandle`** (not path strings, so `rename` and hardlinks behave accurately) and fires `IN_CREATE`, `IN_DELETE`, `IN_MOVED_*`, `IN_MODIFY`, `IN_CLOSE_WRITE`, and `IN_ATTRIB` directly at syscall time with **zero extra Ring-3 IPC**.
  - **Async Ring-3 → Ring-0 SPSC Event Ring:** Each `LexFS` shard pushes compact 64-byte events (reusing `LexWatch`'s split-ring + `wakeTokens` pattern) for mutations that bypass normal `write()` syscalls — `LexRing` staging commits, `MAP_SHARED` writebacks, GDG `(+1) → (0)` flips, quota soft-warnings, and media self-heal — delivering them straight into `inotify`, `epoll`, and `LexWatch`.
  - **Non-blocking audit boundary:** Synchronous permission-blocking `FAN_PERM` stays out of Ring 0 (preventing Ring-0 stalls on slow scanners); non-blocking CNSA 2.0 audit records stream directly into `LexWatch`'s `LifecycleControlRing`.
- **Lock-free page-cache & `MAP_SHARED` coherence:** Ring-0 `LexFsDataCache` (`SHARE_RO`) keys compact entries strictly by `(datasetId, obj_id, pageIdx) → physFrame` (with `dataInoBits` Bloom invalidation scoped by `(datasetId, obj_id)` and Ring-3 `(dedupScope, sha384)` deduplication on miss/fault); CoW commits invalidate stale writable mappings via Core-0 seqlock + targeted active-CR3 `invlpg` shootdowns, while `MAP_SHARED` dirty pages flush via `REQ_MSYNC_WRITE` so `mmap` and `read`/`write` stay strictly coherent.

---

## 2. Multi-Organisation and Multi-Team QoS, Quotas, and Isolation

[LexPlex](LEXPLEX.md) and [LexWatch](LEXWATCH.md) already treat **`(org, team)`** as a first-class security boundary (`orgName`, `orgAdmin`, `SCOPE_TEAM` / `SCOPE_ORG_ADMIN` / `SCOPE_OPERATOR`), while [team-shares.md](lexell/docs/lexplex/team-shares.md) schedules CPU, disk, and network by team weight. LexFS extends this into **true two-level `Org → Team` QoS and O(1) storage quotas** — **enforced locally** by `LexKernel` + Ring-3 `LexFS` (working standalone via `lexfsctl` / local signed policy) and **distributed cluster-wide** by `LexPlex` Raft.

```mermaid
flowchart TD
    it["Central IT Operator Root (Signed OrgGrants · System Share 400)"]
    o1["OrgGrant: acme (org_share=300 · max_storage=4T · urgent_pct=25)"]
    o2["OrgGrant: globex (org_share=300 · max_storage=4T · urgent_pct=25)"]

    t1["TeamGrant: acme/payments (share=300 · max=2T · reserved=512G · max_qos=latency-sla)"]
    t2["TeamGrant: acme/analytics (share=100 · max=1.5T · cap_mbps=400 · max_qos=batch)"]
    t3["TeamGrant: globex/trading (share=100 · max=4T · reserved=1T · max_qos=latency-sla)"]

    w1["WLM Classes: latency-sla > interactive > batch (WLM ZIL Triggers & S3-FIFO)"]
    w2["WLM Class: batch Only (Rate-Capped · Yields to All Foreground)"]
    w3["WLM Classes: latency-sla > interactive > batch (Dedicated Org Shard)"]

    it --> o1
    it --> o2
    o1 -->|"org_admin Delegated Budget (Within OrgGrant Ceiling)"| t1
    o1 -->|"org_admin Delegated Budget (Within OrgGrant Ceiling)"| t2
    o2 --> t3
    t1 --> w1
    t2 --> w2
    t3 --> w3

    classDef cIt fill:#b91c1c,stroke:#7f1d1d,color:#ffffff
    classDef cOrg fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeam fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cWlm fill:#1a7f37,stroke:#116329,color:#ffffff
    class it cIt
    class o1,o2 cOrg
    class t1,t2,t3 cTeam
    class w1,w2,w3 cWlm
```

### Policy Control Plane: Local Policy (`LexKernel`) or Signed `OrgGrant` (`LexPlex`)
- **Hard organisation ceilings:** Sets `org_id`, `org_share`, `urgent_pct`, `max_qos`, `max_storage`, `max_snapshot_storage`, `max_objects`, `max_datasets`, `max_memory`, and optional hard I/O caps (`cap_iops`, `cap_mbps`).
- **Delegated `org_admin` budgeting (`LexPlex`, Solaris `zfs allow` heritage):** An `org_admin` can slice their organisation's budget across teams inside `acme/*`, while Raft rejects any grant or dataset whose sum exceeds `acme`'s `OrgGrant` ceiling.
- **Fail-closed cross-org invisibility:** Datasets live under `<org>/<team>/<dataset>` (`acme/payments/ledger` and `globex/payments/ledger` share zero namespace, keys, or RBAC) — cross-org lookups fail closed (`403` / `-EACCES`) before checking existence.

```yaml
# acme-org-grant.yaml (local signed policy on standalone LexKernel, or Raft OrgGrant on LexPlex)
org: acme
org_id: 1
org_share: 300                  # weight against other orgs (CPU, disk, network)
urgent_pct: 25                  # max latency-sla burst ahead of org share
max_qos: latency-sla
max_storage: 4T                 # hard org capacity ceiling across all teams
max_snapshot_storage: 1T        # hard cap on snapshot + GDG retention bytes
max_objects: 50000000           # inode/object ceiling across all teams
max_datasets: 128
cap_mbps: 2000                  # optional hard bandwidth cap (SSD TBW/thermal guard)
```

### Kernel-Enforced Three-Level QoS (`LexKernel` Ring 0 + Ring-3 `LexFS`)
- **`orgId` joins `teamId` in Ring-0 `ServiceCtx` and `LexFS` request tags:** Neither Ring 0 (`diskq.lxl`) nor Ring-3 shards ever trust user-space headers for tenant attribution.
- **Anti-team-splitting fairness:** Under contention, disk server time and NVMe bandwidth divide **first between organisations by `org_share`**, then **between teams inside that organisation by `team.share`**, then **within a team by WLM class** (`latency-sla` 4× `interactive`, `interactive` 8× `batch`). Splitting `acme` into 10 teams splits `acme`'s own share — it never steals an IOPS from `globex`.
- **Work-conserving by default, optional hard caps:** An idle NVMe drive still serves 100% speed. Mirroring `cap_mbit` in `LexNet`, optional `cap_iops` / `cap_mbps` caps protect NVMe TBW endurance and thermals from runaway exporters.
- **Two-level `S3-FIFO` cache partitioning:** Bounded cache RAM partitions first by `orgId`, then by `teamId`, so sequential `batch` scans expire in the probationary FIFO without evicting foreground working sets.

### Honest O(1) CoW Quotas & Guaranteed Floors (No `btrfs qgroups` Stalls)
Tracking exact N-way shared subsets across arbitrary clone DAGs has no O(1) algorithm (which is why `btrfs qgroups` stalls). LexFS keeps quotas strictly **O(1)** via a clean tree-ownership rule:
- **Strict single-origin tree invariant (no arbitrary mutable clone DAGs):** Clones originate either from immutable `cas` datasets (billed once to the cluster/org image store, never double-billed against container datasets) or from a single-origin snapshot parent using **exclusive + deadlist accounting** (`used_by_dataset + snapshot_deadlist_bytes`).
- **Atomic TXG delta counters:** `used_bytes`, `snapshot_bytes`, and `object_count` update in O(1) on TXG commit and roll up to `(org, team)` — zero full-tree rescans.
- **Hard ceilings (`-EDQUOT`), CoW delete-slack headroom & guaranteed floors (`reserved_storage`):** Breaching `max_storage`, `max_snapshot_storage`, or `max_objects` fails *only* the offending team/org user-data write (`-EDQUOT`). To prevent CoW full-disk deadlocks (where `unlink`, `truncate`, or `snapshot destroy` must allocate new B+tree/deadlist/Uberblock blocks before freeing old extents), LexFS reserves an unconditional **5% pool metadata/delete slack** (budgeted explicitly inside the `10–15%` hidden reserve) plus small per-dataset/org delete headroom above user-visible `max_storage` exclusively for space-freeing TXGs — so `unlink`, `rmdir`, `truncate`, `snapshot destroy`, deadlist reap, and orphan cleanup remain guaranteed to commit at 100% fullness. `reserved_storage` guarantees critical `latency-sla` databases dedicated capacity out of their org's pool, governed pool-wide by:
  - `usable_online_capacity_after_op - metadata_delete_slack >= sum(all_datasets.reserved_storage * replica_factor)` — enforced on both quota/reservation updates and `storage drain`/`retire`.

---

## 3. Post-Quantum Security (CNSA 2.0)

Following the NSA's **December 2, 2026** advisory accelerating post-quantum migration — with the **January 1, 2027** CNSA 2.0 acquisition gate and **2027 Operating System** milestone arriving immediately — bolt-on disk encryption is obsolete. Stolen drives, snapshots, and intercepted replication streams face immediate **"harvest now, decrypt later" (HNDL)** exposure if keys are wrapped with classical RSA or ECC alone.

LexKernel and LexPlex already ship NIST ACVP-verified `ML-DSA-87`, `ML-KEM-1024`, `SHA-384`, `AES-256-GCM`, and `--crypto-profile=cnsa2-strict` ([control-plane-and-security.md](lexell/docs/lexplex/control-plane-and-security.md)). LexFS extends that exact envelope down to every NVMe block — working **100% standalone on `LexKernel`** and adding **Raft wrapped-key sync and `LexWire` PQC replication** on `LexPlex`:

```mermaid
flowchart TD
    root["Trust Root (ML-DSA-87 · Optional LMS/XMSS Boot Verifier)"]
    grant["Signed Policy / OrgGrant / TeamGrant & System Environment Uberblock"]
    kek["Per-Dataset Destructible KEK (HSM / KMIP / TPM · HYBRID_KEM1024 or CNSA2_MLKEM1024)"]
    dmk["Dataset Master Key (256-bit · Wrapped in Header & Optional Raft Catalog)"]
    dek["Epoch DEK (HKDF-SHA-384 Bound to uuid + lease_gen + mount_epoch + key_epoch · max 2^22 blks / 128 GiB)"]
    blk["Zone-Sized Block Encryption (4K..64K AES-256-GCM · 96-bit Domain-Separated Nonce + Location-Free AAD)"]
    merkle["Location-Independent Merkle Pointer (48-byte SHA-384 of Ciphertext Blob)"]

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

- **Zero PQC overhead on the I/O hot path:** `ML-KEM-1024` and `ML-DSA-87` run *only* on dataset mount, key rotation, Uberblock/image verification, and peer handshake — never per read or write. Bulk I/O uses `AES-256-GCM` and `SHA-384`, which are already quantum-safe under CNSA 2.0.
- **Hardened Epoch DEK derivation & crash/failover-safe 96-bit nonces:** To eliminate mid-TXG crash reuse, ZIL-vs-TXG collisions, and failover split-window collisions, every dataset persists a monotonic `mount_epoch_64` in its Uberblock and **synchronously increments and flushes it (`NVMe Flush`/`FUA`) before the first write on every mount, shard restart, or crash recovery**. Epoch DEKs are derived via domain-separated `HKDF-SHA-384`:
  - `PRK = HKDF-Extract(salt = dataset_salt_256, IKM = DMK_256)`
  - `info = "lexfs/v1/dek" || dataset_uuid_128 || lease_gen_64 || mount_epoch_64 || key_epoch_64` (`lease_gen_64 = 0` standalone, bumped by Raft on every failover)
  - `nonce_96 = domain_bit_1 || sub_stream_3 || txg_id_low_60 || block_seq_32` (`domain_bit_1 = 0` for CoW TXG blocks, `1` for Intent Log / ZIL records)
  - Full context is bound into **location-independent GCM AAD** (`crypto_profile_id || dataset_uuid_128 || lease_gen_64 || mount_epoch_64 || key_epoch_64 || domain_bit_1 || sub_stream_3 || txg_id_64 || block_seq_32 || block_size` — never `(dev_id, lba)`).
- **Strict RFC 8446 §5.5 / RFC 9001 §6.6 AEAD wear bounds:** Matching Lexell's TLS 1.3 and QUIC standards ([crypto-tls.md](lexell/design/crypto-tls.md)), `key_epoch_64` rotates fail-closed whenever **`blocks_in_epoch >= 2²²`** OR **`bytes_in_epoch >= 128 GiB` (`2³³` AES blocks)** — refusing to seal any further block rather than exceeding the bound. Each encrypted block records `(lease_gen_64, mount_epoch_64, key_epoch_64)` so historical blocks remain readable in O(1) via a bounded derived-DEK LRU cache.
- **Location-independent `SHA-384` Merkle pointers:** Every 48-byte digest hashes *only* `ciphertext_blob` — never physical `(dev_id, lba)` — so relocating extents during compaction or drive replacement never breaks frozen snapshot signatures, and satisfies CNSA 2.0 with zero `SHA-256` migration debt.
- **Key rotation & regulated crypto-shredding (zero FTL/Raft/cache leak paths):** Rotating an org/team wrapping key or switching `hybrid-pqc → cnsa2-strict` re-wraps only the ~1–2 KiB key header. However, overwriting a local NVMe header alone cannot erase copies lingering in SSD FTL remapped pages, all 4 Uberblock slots, circular ZILs, Raft WAL/snapshots, or standbys — so regulated **crypto-shredding** requires **destructible per-dataset KEKs** stored in an HSM/KMIP or TPM NV index (`DestroyObject` / `TPM2_NV_UndefineSpace` renders every historical copy across FTL, Uberblocks, ZILs, Raft, standbys, and backups unrecoverable), paired with immediate `crypto.zeroize*` RAM wiping, Ring-0 `LexFsDataCache` invalidation & zeroization, a Raft key-destruction tombstone + log/snapshot compaction scrub, standalone **`NVMe Sanitize` / `Format NVM (Crypto Erase, SES=2)`** as media backstop without an HSM/TPM, and explicit `mode: cas` scoping (shredding a container clone destroys only its private delta KEK; shared `cas` bases shred only when the base image itself is retired).
- **Firmware/boot signing ready:** A tiny (~250 LOC) NIST SP 800-208 **LMS / XMSS** hash-based verifier for offline-signed UEFI/boot environment roots directly satisfies NSA's earliest software/firmware signing mandate.

---

## 4. Performance and Multi-Decade Longevity (Zero Hot-Path Tax)

Mainframe storage is engineered around one premise: **data outlives every drive, every server, every OS release, and eventually every encryption algorithm — and performance must stay flat across all of those transitions.**

LexFS achieves day-1 speed *and* multi-decade longevity through a **strict architectural split**: foreground I/O takes the shortest possible zero-lock hardware path, while every longevity task runs out-of-band under `batch` WLM priority — never touching the 25% reserved NVMe slots, never blocking a `latency-sla` commit, and never evicting foreground `S3-FIFO` cache entries.

```mermaid
flowchart LR
    subgraph fast["Foreground Fast Path (Latency-SLA & Interactive · 0 Locks)"]
        r0["Ring-0 SHARE_RO Reads & 2 MiB Bulk SHM / Safe LexRing Leases"]
        simd["Ring-3 VAES + VPCLMULQDQ + Multi-Buffer SHA-384 (AVX-512)"]
        zil["Per-Dataset Chained ZIL (WLM Group-Commit Triggers · 2-Barrier CoW Commit)"]
        r0 --> simd --> zil
    end

    subgraph zones["NVMe Pool (Homogeneous 16 MiB Logical Zones · 10-15% Reserve)"]
        z1["Hot Zones (WALs · LexWatch Logs · Intent Logs)"]
        z2["Warm Zones (8K/16K Database Slabs)"]
        z3["General Zones (Delayed 2 MiB Extent Coalescing)"]
        z4["Cold Zones (Immutable 64K CAS Images)"]
    end

    subgraph long["Decades-Scale Longevity Plane (Strictly Batch WLM · Yields Instantly)"]
        comp["Single-Dataset Unshared-Zone rmap Compaction & Whole-Zone 16 MiB TRIM"]
        evac["Live Device Add / Drain / Retire (Zero-Downtime Media Evolution)"]
        scrub["Cold-Zone Merkle Scrub & Mirror / Plex Peer Self-Healing"]
        crypto["Lazy Cipher Migration, FDP/Calibrated SLC Pacing & Bounded Reap"]
    end

    zil -->|"2 MiB Sequential CoW Flush"| zones
    zones <-->|"Never Touches Reserved 25% NVMe Slots"| long

    classDef cFast fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cZone fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cLong fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    class r0,simd,zil cFast
    class z1,z2,z3,z4 cZone
    class comp,evac,scrub,crypto cLong
```

### Starting Fast (Day-1 Throughput & Latency)
- **Zero-copy Ring-0 reads:** Clean CoW blocks and shared libraries serve directly from `LexFsDataCache` (`SHARE_RO`) without entering Ring 3.
- **Batched `2 MiB` I/O & `LexRing` leases:** Sequential traffic amortizes Ring-3 IPC to 1 hop per `2 MiB` (`SYS_LEXELL_BLK_BATCH`), while native engines can use safe read, CoW-staging, or opt-in `raw-volume` `LexRing` leases.
- **Hardware SIMD crypto in Ring 3:** LexKernel enables full Ring-3 **AVX-512 (`XCR0 = 0xE7`)** on x86-64-v3+ CPUs — running **VAES + VPCLMULQDQ** (`AES-256-GCM` at 8–20+ GB/s/core) and multi-buffer `SHA-384` faster than Gen4/Gen5 NVMe.
- **Per-dataset causally ordered ZIL + WLM group-commit triggers:** Matching the single-writer-per-dataset model, each dataset owns **one causally ordered Intent Log (ZIL)** sequenced by strictly monotonic `(txg_id, log_seq)` — so a `latency-sla` `fsync()` on `/a/b/ledger.wal` automatically drags any causally preceding metadata in that dataset (such as an `interactive` `mkdir("/a/b")`) up to its `log_seq`, preventing broken cross-class namespaces. WLM isolation is preserved in commit triggers and NVMe queue priority: `latency-sla` `fsync()` seals and submits immediately onto reserved NVMe slots, while `interactive` and `batch` `fsync()`s use wider coalescing windows (or ride the next TXG flush) without touching the 25% reserved slots.
- **Strict 2-barrier TXG commit, self-checksummed chained ZIL & CoW-only replay (required for `full_page_writes = off`):**
  1. **2-Barrier TXG Commit:** Write all new `block_size`-aligned CoW data blocks, interior Merkle/B+tree nodes, and deadlist/remap updates to fresh zone slots → **Barrier 1** (`NVMe FLUSH` or all `FUA` completions) → write the next slot of the 4-slot Uberblock ring → **Barrier 2** (`FUA` on Uberblock write or `NVMe FLUSH`) before freeing any prior-TXG blocks.
  2. **Self-checksummed chained ZIL blocks:** Log blocks are linked by `(txg_id, log_seq, prev_block_sha384, next_lba)` and authenticated with `AES-256-GCM`/`SHA-384`; recovery stops cleanly at the first missing, mismatched-`txg_id`, or checksum-invalid link (immune to ring-wrap ambiguity and torn tail writes).
  3. **CoW-only ZIL replay:** Mount/recovery replays ZIL records strictly by building a normal CoW TXG into fresh `block_size`-aligned extents and committing via the 2-barrier Uberblock flip — **never** patching existing data blocks in place, so a crash mid-replay simply restarts cleanly from the last committed Uberblock with zero torn-page risk.

### Running for Decades (Six Longevity Invariants at Zero Hot-Path Cost)
1. **Self-describing format & live Ring-3 shard hot-swap:** Fixed-width explicit-endian control blocks with **`compat` / `ro_compat` / `incompat` feature flags** let new releases read 20-year-old volumes natively while older releases fail closed safely. Identifiers are sized for multi-century lifetimes (**128-bit IDs**, **64-bit TXGs** lasting 584M years at 1,000 TXGs/s, **signed 64-bit seconds + 32-bit nanoseconds** — zero Year-2038/2106/2262 cliffs). Like LexKernel's ~1 ms Ring-0 hot-swap, a Ring-3 shard hands off its clean quiescent state to a newly signed shard binary in milliseconds without unmounting.
2. **Decades-scale crypto agility:** Every key slot, Uberblock, and block header carries an explicit `crypto_profile_id`. Key rotation re-wraps a ~1–2 KiB header in O(1); migrating to a future cipher or hash happens **lazily on CoW writes and during `batch` zone compaction** — zero stop-the-world re-encryption.
3. **O(1) mount recovery forever & silent bit-rot defense:** A 4-slot redundant Uberblock ring plus atomic CoW root flips guarantee **~1 ms mount recovery** with **zero `fsck`** at 10 GB or 100 TB, on day 1 or year 20. Every read verifies its `SHA-384` Merkle chain for free; a rate-limited `batch` scrubber verifies cold zones on schedule and self-heals bit-rot automatically — from a local mirror on standalone `LexKernel`, or from Plex peers over `LexWire` on `LexPlex`.
4. **Preventing the CoW aging cliffs at 80% full:**
   - **Homogeneous `16 MiB` zones + 10–15% hidden reserve (including unconditional 5% metadata/delete slack):** Keeping `hot` logs out of `cold` erase blocks holds SSD write amplification near **1.0×**, keeps per-zone bitmap allocation O(1), and guarantees space-freeing TXGs (`unlink`/`truncate`/`snapshot destroy`) can never deadlock at 100% user capacity.
   - **NVMe FDP preference + proactive, drive-calibrated SLC pacing:** Where supported by the controller, **NVMe FDP / Write Streams** serve as the primary hardware isolation mechanism. On devices without FDP, instead of a static latency ceiling (which triggers too late on local SSDs and permanently starves background work on `1–2 ms` cloud NVMe), LexFS runs a **baseline-calibrated (`L_base`) latency-derivative + SMART token-bucket controller** on `batch` writes — throttling proactively on rising p95/p99 slope or SMART thermal/wear cues while maintaining a **non-zero forward-progress floor** for urgent longevity work (`storage drain` and critical low-free-zone compaction).
   - **Bounded single-dataset `rmap` compaction (zero remap-table bloat) + NVMe-aware extent coalescing:** Each zone belongs to one dataset, tracks `live_bytes` in 8 bytes, and keeps a compact per-zone reverse-map log (`slot → (obj_id, logical_off, birth_txg)`). To avoid unbounded multi-hop snapshot remap tables, **sub-zone `rmap` compaction runs strictly on unshared zones (`refcount == 1`)** — rewriting surviving extents directly in the active B+tree with **zero remap table** and issuing one `16 MiB` `DEALLOCATE` TRIM so the SSD's FTL reclaims whole erase blocks with zero internal GC. Snapshot-pinned zones (`refcount > 1`) still move physically in O(1) during `storage drain` via the `16 MiB` logical zone map and reclaim cleanly when snapshots/GDGs expire. Because NVMe has no mechanical seeks, LexFS intentionally avoids spinning-disk full-file defrag (which wastes SSD TBW and breaks snapshots); instead, **selective `batch` extent coalescing** (`lexfsctl defrag --qos=batch`) merges scattered tiny runs into `256 KiB–2 MiB` chunks *only* when a file's extent count grows excessive (preventing B+tree metadata and NVMe command explosion), skipping snapshot-pinned extents unless explicitly forced.
   - **O(1) snapshot unlink & bounded lazy reap:** Snapshots use birth-TXG deadlists instead of `btrfs` backref trees, draining reclamation in bounded `batch` slices.
5. **Multi-decade compliance (Dual-Clock WORM, Legal Hold & GDGs):** `mode: worm` enforces retention deadlines at the Uberblock level using a **dual-clock compliance model** — immune to backward RTC rollbacks, unsigned `+10 year` forward clock jumps, and power-off drift:
   - **Signed external time attestations:** Forward wall-clock progression anchors to signed **RFC 3161 Trusted Timestamping Authority (TSA)** tokens or authenticated **NTS (Network Time Security)** beacons persisted in the Uberblock (`ML-DSA-87`/TSA verified).
   - **Bounded unsigned step + coarse monotonic floor:** Any unsigned forward step exceeding a strict per-interval delta is rejected; on standalone nodes (once Ring-3 `lextpmd` / TPM 2.0 TIS/CRB ships), TPM NV counters serve strictly as a coarse-grained boot/hour floor (preserving NVRAM endurance) paired with signed TSA proofs across power-off windows.
   - **Orthogonal `legal_hold`:** A multi-hold reference count per dataset/snapshot in the Uberblock blocks reclamation and expiration independently of retention timestamps until explicitly cleared by dual-control operators.
   - Mainframe **Generation Data Groups** (`ds(+1) → ds(0) → ds(-N)`) automate versioned archives and cap snapshot depth declaratively via `ManagementClass`.
6. **Zero idle disk wear + Aged-Disk, Quota-Cliff, Crypto, WORM & Reorder-Fault CI Gates:** Strict event-driven flushes guarantee **0 idle IOPS**. Verification gates cover:
   - **`-ENOSPC` / quota-cliff torture gate:** Fill datasets to 100% `max_storage` (`-EDQUOT`) and pool to 100% user capacity (`-ENOSPC`), then assert `unlink`, `truncate`, `snapshot destroy`, and deadlist reap all succeed and recover space without deadlock.
   - **80%-full aged-pool + live-drain + cloud-latency gate:** Pre-age a multi-drive pool to 80% full with 100K+ random overwrites, 50 GDG/snapshot create/delete cycles, simulated bit-rot injection, and 100% concurrent `batch` flood; assert `storage drain` rejects reservation-violating drains and succeeds once capacity satisfies `sum(reserved_storage)`, verify `batch` drain/compaction makes forward progress without starving under simulated `1–2 ms` cloud-NVMe latency, and verify zero regression in `latency-sla` p99 or write amplification.
   - **Crypto, WORM, DR & reorder-fault gates:** Exhaustive `(derived_dek_hash, nonce_96)` uniqueness oracle across mid-TXG crashes, ZIL+TXG concurrency, and failover windows (asserting 0 duplicates and fail-closed `2²²`-block / `128 GiB` rotation), post-shred raw-media/Uberblock/ZIL/Raft/cache scan, dual-clock WORM + `legal_hold` jump/rollback tests, Ring-0 `SIGSTOP` stale-DMA fencing + `rpo0-strict` + `CATCHUP` watermark overflow tests, air-gapped `lexfs send/recv` round-trip, and the 10,000-point NVMe write-reordering & torn-write crash simulator audited offline by **`lexfs-verify`**.

---

## 5. Zero-Downtime Disk Replacement and Online Storage Expansion

Over decades of operation, every physical SSD wears out, fails suddenly, or is superseded by larger, faster drives. In LexFS, **expanding storage or replacing any drive never requires a reboot, an unmount, partition-table surgery, or a maintenance window — and never spikes foreground `latency-sla` latency.**

```mermaid
flowchart LR
    subgraph live["Live Production Traffic (0 Dropped Connections · 0 Unmounts)"]
        fg["Foreground Latency-SLA & Interactive I/O (25% Reserved NVMe Slots)"]
    end

    subgraph pool["LexFS Logical 16 MiB Zone Table (Atomic TXG Pointer Flips)"]
        zt["Zone Map: Logical Zone ID → Physical Device + Offset"]
    end

    subgraph devs["Physical NVMe Drives (Hot-Pluggable via LexVFIO / NVMe)"]
        d0["nvme0n1: DRAINING (SMART 80% TBW · 0 New Allocations)"]
        d1["nvme1n1: ONLINE (Healthy Active Pool Member)"]
        d2["nvme2n1: NEW Gen5 NVMe (Added Live · Instant Free Zones)"]
    end

    evac["Batch-Only Zone Evacuator (Copies Live Extents Only · Yields Instantly)"]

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

### Three Operational Playbooks — Zero Downtime
1. **Online Expansion & Drive-Generation Upgrades (e.g., Gen4 → Gen5 NVMe):** Hot-plug a new drive (or attach a larger cloud volume) and add it live. LexFS writes its 4-slot Uberblock header and immediately exposes its `16 MiB` zones to new allocations with zero `btrfs balance`-style rebalancing storm. Raising an org's or dataset's quota takes ~1 ms (no `resize2fs`, no unmount). Add a Gen5 drive, drain the old Gen4 drive, and retire it — upgrading hardware live with zero dropped connections.
2. **Proactive Replacement (SMART Wear Warning / Scheduled Swap):** [LexWatch](LEXWATCH.md) flags rising SMART wear or media errors before failure. Before transitioning a drive to `DRAINING`, `storage drain` verifies the pool reservation invariant (`usable_online_capacity_after_op - metadata_delete_slack >= sum(reserved_storage * replica_factor)`) and rejects oversubscribing drains by default with the exact capacity shortfall (prompting `storage add` first, with an explicit `--force-oversubscribe` emergency override for dying media that fires a high-priority `FFDC` alert and blocks new reservations until headroom is restored). Once admitted, `DRAINING` halts new allocations to the drive, evacuates **only live bytes** (`live_bytes > 0`) under `batch` WLM priority, flips logical zone-table pointers atomically on TXG commit, and transitions the drive to `RETIRED` (safe to pull physically).
3. **Sudden Drive Failure (Dead NVMe — Zero Data Loss):**
   - **Multi-drive server (local mirror):** Reads fail over transparently to the surviving copy, verify `SHA-384`, log a deduplicated `FFDC` alert, and rebuild **only live zones** onto a replacement under `batch` priority.
   - **Single-drive server in `LexPlex`:** Replicated datasets fail over to the hot standby in **`2–4 ms`** (`generation = g + 1`) with zero lost commits; once the drive is swapped, the node rejoins and receives encrypted Merkle deltas under `batch` priority without touching the active primary's p99.

### Operator Workflow: Standalone `LexKernel` (`lexfsctl`) vs. Cluster `LexPlex` (`lexctl`)

Online expansion, `batch` zone drain, drive retirement, and local mirror rebuild are **core single-server `LexFS` capabilities** requiring no cluster. On `LexPlex`, `lexctl` orchestrates the exact same operations remotely across nodes:

```bash
# Standalone LexKernel host (no LexPlex cluster required):
lexfsctl storage add /dev/nvme2n1                    # expand live pool (instant free zones, 0 unmount)
lexfsctl storage drain /dev/nvme0n1 --qos=batch      # evacuate live zones under batch WLM (0 p99 impact)
lexfsctl storage status                              # shows live_zones remaining -> RETIRED (safe to pull)
lexfsctl storage retire /dev/nvme0n1                 # cleanly drop retired drive from pool
lexfsctl storage replace /dev/nvme0n1 /dev/nvme3n1   # local mirror live-zone rebuild
lexfsctl quota set acme/payments --max-storage 4T    # instant online quota resize (no resize2fs)

# LexPlex 3-16 server cluster (fleet orchestration + cross-server standby resync):
lexctl storage drain node-1 /dev/nvme0n1 --qos=batch
lexctl storage replace node-1 /dev/nvme0n1 /dev/nvme3n1 --qos=batch
lexctl admin org update acme --max-storage 8T        # Raft-replicated org quota update in ~1 ms
```

---

## 6. Cluster Architecture (`LexPlex`: 3–16 Servers)

LexPlex intentionally refuses shared read-write POSIX network filesystems (NFS, CephFS, distributed lock managers) because distributed locking destroys tail latency and invites split-brain. LexFS preserves that discipline while delivering millisecond failover, zero-knowledge mirroring, and logical dataset management.

### Lease-Fenced Active/Standby Failover (`2–4 ms` Promotion & Ring-0 DMA Fencing)
Every replicated dataset stamps its Raft **`lease_generation`** and **`owner_node_id`** directly into its Uberblock. Because Ring-3 `SIGKILL` alone cannot stop a paused daemon (`SIGSTOP` / vCPU steal / SMM stall) or already-queued NVMe SQEs from landing after promotion, fencing is enforced **in Ring 0**:
- **Ring-0 `lease_expiry_tsc` DMA fence (`nvme.lxl` & `lexring.lxl`):** Every write submission checks `arch.rdtsc() < lease_expiry_tsc` (lock-free, calibrated from invariant `core.tscPerMs`) before ringing the NVMe SQ doorbell — failing closed with `-ESTALE` on expiry and draining/aborting in-flight CQEs. Guard bands derive from hardware TSC drift + max NVMe command timeout (not just a fixed 20 ms Ring-3 timer).
- **Optional NVMe Persistent Reservations (`PR`):** On shared or multi-path namespaces, `NVME_CMD_RESV_REGISTER`/`ACQUIRE`/`PREEMPT` keyed by `lease_generation` lets the NVMe controller itself reject stale-generation DMA.

Writes commit to local NVMe plus one synchronous encrypted `LexWire` RTT to the hot standby:

```mermaid
sequenceDiagram
    participant App as Stateful Service (Primary)
    participant N1 as Server 1 LexFS (Owner · gen=7 · Ring-0 TSC Fence)
    participant Raft as LexPlex Raft (250 ms Lease)
    participant N2 as Server 2 LexFS (Hot Standby)

    App->>N1: Commit TXG / Intent Log Write
    par Local NVMe + Encrypted Sync Mirror
        N1->>N1: Check rdtsc < lease_expiry_tsc · Write AEAD Blobs + SHA-384
        N1->>N2: Stream Encrypted Delta (LexWire · WLM Tagged · gen=7)
    end
    N2-->>N1: Durable ACK on Standby Local NVMe
    N1-->>App: Commit OK (0 Lost Transactions)

    Note over N1: Abrupt Power Cut or Stalled Ring-3 Shard
    Raft->>Raft: Wait Remaining Lease + TSC/NVMe Guard Band
    Raft->>N2: Promote Dataset (Bump generation = 8)
    N2->>N2: Flip Active Uberblock to gen=8 (2-4 ms warm / 10-100+ ms zero-knowledge)
    Note over N2: Standby Active Primary (Ring-0 Fence + gen=7 Reject Stale Writes)
```

### Standby Failure, RPO Policy & Resync State Machine
Datasets choose their durability/availability trade-off explicitly via **`durability_mode: rpo0-strict | availability-first`**, bound pinned `CATCHUP` deltas, and quarantine any divergent returning primary:

```mermaid
stateDiagram-v2
    [*] --> SYNC
    SYNC --> FAILOVER_PROMOTE: Primary Lost (Lease + Guard Band, bump gen+1)
    SYNC --> FROZEN_RPO0: Standby Timeout (rpo0-strict: Fail/Freeze Commits)
    SYNC --> DEGRADED_SOLO: Standby Timeout (availability-first: Raft Fences Standby First)
    FROZEN_RPO0 --> CATCHUP: Standby Returns
    DEGRADED_SOLO --> CATCHUP: Standby Returns (Delta Within 10% Watermark; Else Full Merkle Resync)
    CATCHUP --> SYNC: Caught Up to Live TXG (Raft Marks Standby Eligible)
    FAILOVER_PROMOTE --> DEGRADED_SOLO: Promoted Node Active Solo Until New Standby Joins
    DEGRADED_SOLO --> QUARANTINED_DIVERGENT: Stale Former Primary Returns With Unshipped TXGs
```

- **Explicit `durability_mode`:** `rpo0-strict` freezes/fails new commits (`-EROFS`/`-EIO` after configurable grace) rather than silently relaxing RPO=0 to 1-copy local writes; `availability-first` atomically marks `standby_fenced` in Raft *before* continuing locally in `DEGRADED_SOLO` with a high-severity `FFDC`/Syslog alert.
- **Bounded `CATCHUP` delta watermark (default 10% of dataset quota / pool reserve):** If pinned deadlist deltas exceed the watermark during an extended standby outage, Primary releases the pinned delta chain immediately (never risking `ENOSPC` on Primary) and marks the standby for an automatic **full Merkle snapshot resync** under `batch` WLM upon return.
- **`QUARANTINED_DIVERGENT` state:** If an isolated former primary returns holding local TXGs beyond the promoted generation's fork point, it mounts read-only/quarantined (never auto-merging or silently discarding uncommitted local history) until an operator exports a forensic diff or explicitly runs `reseed`.

### Standby Key Policy, Air-Gapped DR (`lexfs send/recv`) & Raft ICF Catalog
Because a genuinely zero-knowledge standby cannot unwrap keys locally, failover latency and standby trust boundary are declared explicitly via **`standby_keys: warm | zero-knowledge`**:
- **`standby_keys: warm` (`2–4 ms` promotion SLO):** For `latency-sla` datasets whose designated failover standby sits inside the org's trusted boundary. The standby holds an `mlock`ed, zeroizable key handle (pre-authorized wrapped DMK unwrappable locally), enabling **`2–4 ms`** promotion including Intent Log decryption and replay.
- **`standby_keys: zero-knowledge` (`10–100+ ms` key-release promotion):** For untrusted, cross-AZ, or archival standbys. The standby holds zero plaintext DMK/DEK material and no KEK private key — it stores, scrubs, and verifies `SHA-384(ciphertext_blob)` only. On promotion, it performs an authenticated HSM/KMIP or key-custodian quorum release + `ML-KEM-1024` decapsulation + ZIL replay (failing closed if the key authority is partitioned).
- **Air-gapped DR & off-cluster backups (`lexfs send` / `lexfs recv`):** Full and incremental snapshot streams ship the exact same location-independent `AES-256-GCM` ciphertext blobs + `SHA-384` Merkle roots — enabling zero-knowledge, air-gapped ransomware backups and cross-cluster DR without exposing plaintext DEKs on the transport or archive target.
- **Plex-wide bit-rot healing:** On single-drive nodes, any `SHA-384` read mismatch fetches the verified block from any Plex peer holding that hash over `LexWire`, rewrites the bad sector, and logs an `FFDC` media event.
- **Lock-free cross-node immutable snapshots & cluster GDGs:** Any node in the 3–16 server Plex can read an immutable signed snapshot `(dataset_id, txg, merkle_root_sha384)` lock-free for analytics, backups, `LexWatch` forensics, or seeding [LexDB](LEXDB.md) read replicas without touching the primary's I/O queues.
- **Mainframe ICF Catalog in Raft:** Services declare logical datasets by intent in `lex.yaml` — never `/dev/nvme*` paths or PV/PVCs:

```yaml
datasets:
  - name: ledger-data             # scoped to acme/payments/ledger-data
    block_size: 16K               # homogeneous 16 KiB tear-proof CoW zones (zero RMW)
    temperature: warm             # isolated from hot logs & cold CAS erase blocks
    mode: rw                      # standard POSIX byte-stream tree (zero schema lock-in)
    storage_class: latency-sla    # immediate ZIL commit trigger + reserved NVMe slots
    management_class: g-7-daily   # 7 immutable GDG generations, zstd
    reserved_storage: 64G         # guaranteed floor inside payments quota
    max_storage: 256G             # hard ceiling (-EDQUOT on breach)
    replication: sync-standby     # Ring-0 TSC-fenced active/standby over LexWire
    durability_mode: rpo0-strict  # rpo0-strict (freeze on standby loss) or availability-first
    encryption: team-pqc          # ML-KEM-1024 + AES-256-GCM (<= 2^22 blks / 128 GiB epoch)
    standby_keys: warm            # warm (2-4 ms failover) or zero-knowledge (HSM/quorum release)
```

---

## 7. Clean-Room and Patent Hygiene

Enterprise storage is one of the most heavily patented domains in software. LexFS stays strictly on **pre-2005 public-domain prior art and royalty-free NIST/academic standards**, avoiding active vendor patent thickets while keeping the design small:

| Design Choice | What LexFS deliberately avoids | Clean-room primitive LexFS uses instead |
|---|---|---|
| **Encryption & zero-knowledge replication** | ZFS-specific `blkptr_t` IV/MAC-in-parent layouts & proprietary encrypted backup streams | Standard NIST `AES-256-GCM` self-authenticating blobs addressed by `SHA-384(ciphertext_blob)` (Plan 9 Venti 2002 + FIPS 197 / 180-4) |
| **Deduplication** | General-purpose inline mutable dedup, rolling-hash CDC, & flash dedup indexes | Fixed `64 KiB` `SHA-384` CAS **only** for immutable `mode: cas` trees; direct CoW clones for mutable datasets |
| **Scan-resistant caching** | Post-2006 multi-tier flash-cache / ARC continuation variants | **`S3-FIFO`** (open academic SOSP 2023) or **`2Q`** (VLDB 1994) partitioned by `(org, team)` |
| **Cluster failover** | SAN path-switching / HyperSwap protocols & distributed POSIX lock managers | Classic time-bounded leases (1989) + Raft epoch fencing + single-primary delta shipping |
| **I/O fairness** | Proprietary distributed adaptive array-QoS control loops | Local Hierarchical Weighted Fair Queueing / EEVDF (1989–1995) + static 25% NVMe queue reservation |
| **Post-quantum crypto** | Non-standard or proprietary lattice schemes | NIST-cleared FIPS 203 (`ML-KEM-1024`), FIPS 204 (`ML-DSA-87`), SP 800-208 (`LMS`/`XMSS`) |

---

## At a Glance: Traditional Linux Storage Stack vs. LexFS

| What matters in production | Traditional Linux (`ext4`/`btrfs` + LUKS + `overlayfs` + Ceph) | LexFS (on [LexKernel](LEXKERNEL.md) & [LexPlex](LEXPLEX.md)) |
|---|---|---|
| **On-disk complexity** | Multiple layers, formats, & mount hacks | **1 universal POSIX CoW engine** + 3 schema-free knobs (`block_size`, `temperature`, `mode`) |
| **Filesystem crash blast radius** | Ring-0 bug panics the entire host | **1 Ring-3 dataset shard** restarts in ms; other orgs & datasets keep running |
| **Multi-core locking** | Shared VFS / extent / journal locks | **Zero locks** (shared-nothing single-writer CoW B+tree per dataset) |
| **Multi-org & team QoS / quotas** | Flat cgroups; slow `btrfs qgroups`; easy `ENOSPC` DoS | **Hierarchical `Org → Team → WLM`**, O(1) CoW quotas, guaranteed floors, optional `cap_mbps` |
| **Container rootfs & RAM** | Tarballs + `overlayfs` + duplicated page cache | **Sub-ms CoW clone** of `mode: cas`, writable rootfs, **Ring-0 `(datasetId, obj_id, pageIdx)` + Ring-3 `(orgId/_system, SHA-384)` `SHARE_RO`** |
| **Database double-writes** | Torn 4 KiB blocks force `full_page_writes` / doublewrite | **Aligned `8K/16K` CoW blocks are tear-proof** + safe `LexRing` read/staging/`raw-volume` leases |
| **Post-quantum security** | Manual multi-layer retrofits (`dm-crypt`, TPM, KMS, TLS) | **Native CNSA 2.0** (`ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM`, `SHA-384`) per `(org, team)` |
| **Cluster failover** | 10–45 s cold recovery or distributed POSIX lock manager | **`2–4 ms` Uberblock promotion** + `SYNC → DEGRADED_SOLO → CATCHUP` state machine |
| **Disk replacement & expansion** | Maintenance windows, `resize2fs`, or latency-spiking rebuilds | **Live NVMe add / `batch` zone drain / retire & ~1 ms quota resize (0 downtime)** |
| **Decades-scale longevity** | Forklift upgrades, long `fsck`, 80%-full aging cliff | **Live shard hot-swap, lazy cipher migration, O(1) mount, monotonic WORM, `batch` scrub** |
| **Idle disk wear** | Periodic journal commits & `atime` churn | **0 idle IOPS** (strictly event-driven flush) |

---

## 8. Relationship to `ext4` and `btrfs`

LexFS does not replace Linux disk interoperability — it builds directly on the Ring-3 VFS foundation already underway:

- **`ext4` (`lexfsd`) & `btrfs` (`lexbtrfsd`, both shipped today):** Keep existing Linux disks mountable across LexKernel and Linux while validating LexKernel's Ring-3 VFS ABI (`lexfs.lxl`, multi-mount, dynamic `statfs`, CoW hooks) that LexFS builds on.
- **LexFS (Phased Rollout):**
  1. **Phase 1 — Standalone Core (`~15–20K LOC`):** `LexFS` SHM v6 with 128-bit `FileHandle` + Ring-3 async event ring, deterministic Ring-0 `mount_generation` crash contract (`SIGBUS` / `-EIO`), one universal Ring-3 CoW B+tree shard over `LexFS` + `LexRing`, `orgId` + `teamId` in Ring-0 `ServiceCtx`/`diskq.lxl`, inline `<= 2 KiB` leaf data + power-of-2 slab `16 MiB` zones (fixed-at-create `block_size`, live-mutable `temperature`, `mode`), 5% unconditional metadata/delete slack, per-dataset chained ZIL with WLM group-commit triggers + 2-barrier TXG commit + CoW-only ZIL replay, location-independent `SHA-384` Merkle tree, CNSA 2.0 `ML-KEM-1024` / `AES-256-GCM` envelopes, `(org, team)` `S3-FIFO` cache, O(1) single-origin quotas, `mode: cas` writable container clones with two-layer `SHARE_RO` (Ring-0 `(datasetId, obj_id, pageIdx)` + Ring-3 `(orgId/_system, sha384)` dedup), a standalone clean-room **`lexfs-verify`** offline format/Merkle/deadlist auditor, a **cross-org dedup timing-oracle & frame-isolation gate**, the **`-ENOSPC`/quota-cliff torture gate**, and the **10,000-point NVMe write-reorder & torn-write crash simulator CI gate**.
  2. **Phase 2 — Decades Longevity & Zero-Downtime Media Ops:** Unshared-zone (`refcount == 1`) `rmap` compaction (zero remap-table bloat), NVMe FDP preference + baseline-calibrated SLC token-bucket pacing (with forward-progress floor), reservation-checked online device `add`/`drain`/`retire` + local mirror `replace` (`lexfsctl`), live Ring-3 shard hot-swap, dual-clock WORM (`RFC 3161 TSA` / `NTS` + bounded step + coarse TPM floor) + `legal_hold` + GDGs, encrypted air-gapped **`lexfs send` / `lexfs recv`** streams, Atomic System Environments (`beadm` × ~1 ms hot-swap), and the 80%-full aged-pool + live-drain + cloud-latency CI gate.
  3. **Phase 3 — `LexPlex` Cluster Storage (`~40–55K LOC` total):** Signed `OrgGrant` + `org_admin` budget delegation in Raft, ICF Dataset Catalog (`<org>/<team>/<dataset>`), Ring-0 `lease_expiry_tsc` NVMe DMA fencing (+ optional NVMe Persistent Reservations), lease-fenced `generation` Uberblocks, `durability_mode` (`rpo0-strict` / `availability-first`) + `standby_keys` (`warm` / `zero-knowledge`) + `CATCHUP` 10% delta watermark + `QUARANTINED_DIVERGENT` state over encrypted `LexWire` mirroring, lock-free cross-node snapshots, and Plex-wide Merkle self-healing.
