# LexFS

**Mainframe-inspired, post-quantum, copy-on-write storage built from first principles for [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md) — engineered to start fast on day 1, run for decades without forklift migrations, and enforce strict organisation & team isolation.**

> [!NOTE]
> **Architectural Design Proposal.** Today, LexKernel ships with crash-safe Ring-3 `ext4` (`lexfsd`) and has a `btrfs` port underway for Linux disk interchange and VFS generalization. **LexFS** is the design for a clean-room, Lexell-native filesystem (~15–25K LOC for the Phase 1 core; ~50–70K LOC across all three phases) that unifies local storage, `LexCAS` containers, hierarchical org/team QoS & quotas, CNSA 2.0 encryption, and LexPlex cluster failover into one coherent subsystem.

---

Modern server storage is an accidental stack of six separate layers that do not understand each other: a POSIX filesystem (`ext4`, `xfs`, `btrfs`), block encryption (`dm-crypt`/LUKS), container layering (`overlayfs` + tarballs), a database's own crash-protection workarounds (`full_page_writes`, doublewrite buffers), a cluster storage daemon (Ceph/NFS/Rook), and external backup/snapshot tooling.

That layered compromise creates five everyday operational problems:

- **Storage is blind to organisations, teams, and workloads** — flat per-team shares can be gamed by splitting one organisation into many teams; a single runaway `batch` job can fill a shared NVMe pool (`ENOSPC`), flush the global page cache, and spike foreground database latency for every neighbour.
- **Databases, containers, and logs fight POSIX** — databases write every page twice to survive torn 4 KiB blocks; containers unpack duplicate tarballs onto `overlayfs` (or fall back to read-only hardlink trees); log engines pay random directory and metadata overhead for strictly append-only data.
- **Filesystems are not built to run for decades** — copy-on-write filesystems benchmark well on an empty drive and then slow down 3×–10× at 80% full, while media replacements, on-disk format upgrades, cipher transitions, and silent bit-rot force maintenance windows and forklift migrations.
- **Security is bolted on afterward** — classical key wrapping exposes stolen disks and backups to "harvest now, decrypt later" quantum attacks, and multi-tenant isolation relies on fragile host permissions instead of cryptographic boundaries.
- **Cluster failover forces a bad trade-off** — teams choose between 30-second cold restarts on node failure or distributed POSIX lock managers that destroy tail latency and invite split-brain.

**LexFS** solves all five at once by applying five decades of proven mainframe and classic systems ideas — **IBM DFSMS, VSAM, System Logger, Generation Data Groups (GDGs), ICF Catalogs, Plan 9 Venti, and copy-on-write Merkle trees** — directly on top of LexKernel's zero-lock Ring-3 architecture and LexPlex's 3-to-16-server Sysplex model.

[Design Intent](#design-intent) · [Where Each Feature Lives](#where-each-feature-lives-lexkernel-vs-lexfs-vs-lexplex) · [Single-Server Architecture (LexKernel)](#1-single-server-architecture-lexkernel) · [Cluster Architecture (LexPlex)](#2-cluster-architecture-lexplex) · [Org & Team QoS, Quotas & Isolation](#3-multi-organisation-and-multi-team-qos-quotas-and-isolation) · [Post-Quantum Security (CNSA 2.0)](#4-post-quantum-security-cnsa-20) · [Run for Decades — Without Hurting Performance](#5-built-to-run-for-decades--without-hurting-performance) · [Zero-Downtime Disk Replacement & Expansion](#6-zero-downtime-disk-replacement-and-online-storage-expansion) · [Clean-Room & Patent Hygiene](#7-clean-room-and-patent-hygiene) · [Traditional Stack vs. LexFS](#at-a-glance-traditional-linux-storage-stack-vs-lexfs) · [Phased Path](#8-how-lexfs-fits-with-ext4-and-btrfs)

---

## Design Intent

Every decision in LexFS follows six non-negotiable rules:

1. **Zero locks, blast-radius contained:** Every dataset is a single-writer copy-on-write B+tree (mirroring [LexDB](LEXDB.md)) running in Ring 3 — zero Ring-0 filesystem parsers, zero internal CPU locks, and a fault in one dataset shard restarts *only* that shard.
2. **Hierarchical `Org → Team → WLM Class` isolation & quotas:** Both [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md) enforce signed organisation ceilings, delegated team budgets, O(1) CoW storage quotas, guaranteed floors, and three-level fair I/O scheduling all the way to NVMe queues.
3. **Built to run for decades — with zero hot-path tax:** Online media replacement, forward/backward-compatible control blocks, live Ring-3 shard upgrades, lazy cipher migration, O(1) mount recovery, and background bit-rot scrubbing all run strictly out-of-band under `batch` WLM priority so foreground latency never moves.
4. **Unmodified Linux apps work; native workloads fly:** Every dataset projects cleanly into standard POSIX paths for unmodified Linux x86-64 binaries (PostgreSQL, Go, Node.js, JVM, .NET), while native engines (`LexDB`, `LexWatch`, `LexPlex`) can use typed datasets and direct `LexRing` extent leases.
5. **End-to-end CNSA 2.0 post-quantum security from day one:** Reusing the NIST ACVP-verified `ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM`, and `SHA-384` primitives already built into [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md).
6. **Clean-room simplicity & patent hygiene:** Built exclusively on well-established pre-2005 public prior art and open NIST/academic standards — avoiding both vendor patent thickets and unnecessary complexity.

### Where Each Feature Lives (`LexKernel` vs. `LexFS` vs. `LexPlex`)

A core Lexell rule is that **Ring 0 stays tiny (~75K LOC, 0 locks)** and **a single standalone `LexKernel` server works completely without `LexPlex`**. Adding `LexPlex` layers cluster coordination, signed fleet policy, and `2–4 ms` cross-server failover cleanly on top:

| Capability | `LexKernel` Ring 0 (Tiny, 0 Locks) | Ring-3 `LexFS` (Standalone Single Server) | `LexPlex` (3–16 Server Cluster) |
|---|---|---|---|
| **Data Path & Caching** | `LexFsDataCache` (`SHARE_RO` by `SHA-384`), `2 MiB` `LexFS` SHM, `LexRing` DMA/leases | Single-writer CoW B+tree shards, typed `DataClass`es, Intent Logs, `S3-FIFO` cache | — *(reads & writes stay 100% local NVMe speed)* |
| **Containers & Boot** | `chroot` / `ServiceCtx`, ~1 ms Ring-0 live hot-swap | `CAS-IMAGE` CoW clones, local Atomic System Environments (`beadm`) | Cluster `CAS` delta push, fleet canary OS rollouts & auto-rollback |
| **Org/Team QoS & Quotas** | `orgId` + `teamId` tags in `ServiceCtx` & `diskq.lxl`, 25% reserved NVMe slots | 3-level WLM I/O scheduler, `cap_iops`/`cap_mbps`, O(1) quotas (`-EDQUOT`), floors (`lexfsctl`) | Signed `OrgGrant` + `TeamGrant` in Raft, `org_admin` delegation, ICF catalog |
| **CNSA 2.0 Security** | `ML-DSA-87` / optional `LMS` boot & hot-swap verify | `ML-KEM-1024` header wrap, `HKDF-SHA-384` epoch DEKs, `AES-256-GCM`, `SHA-384` Merkle | Cluster trust root, Raft wrapped key catalog, `LexWire` PQC replication |
| **Longevity & Media Ops** | `LexVFIO` NVMe hot-plug & DMA lease quiesce/drain | 16 MiB zones, `rmap` compaction, online `add`/`drain`/`retire`, local mirror heal, live shard hot-swap, local WORM/GDGs | `SYNC → DEGRADED_SOLO → CATCHUP` mirroring, `2–4 ms` failover, Plex peer self-healing, Raft WORM clock, `lexctl` fleet CLI |

---

## 1. Single-Server Architecture (`LexKernel`)

Instead of one monolithic kernel filesystem (or one global `lexfsd` bottleneck), LexFS treats the **Dataset** as the unit of isolation, policy, concurrency, and failure recovery.

```mermaid
flowchart LR
    subgraph apps["Applications & Services"]
        linux["Unmodified Linux Binaries (PostgreSQL, Go, Node, JVM)"]
        native["Native Lexell Engines (LexDB, LexWatch, LexPlex)"]
    end

    subgraph r0["LexKernel Ring 0 (0 Locks · Shared-Nothing · ServiceCtx orgId+teamId)"]
        cache["HHDM LexFsDataCache (Zero-Copy SHARE_RO by SHA-384)"]
        chan["LexFS SHM Channel (2 MiB Bulk Slots · Org/Team/WLM Tags)"]
        lease["LexRing Extent Leases (Hardware-Fenced Direct NVMe)"]
    end

    subgraph shards["Ring-3 Dataset Shards (Per-Chiplet Elastic Service Cores)"]
        s1["Shard A: acme/payments PAGE-STORE (S3-FIFO · Latency-SLA ZIL)"]
        s2["Shard B: _system CAS-IMAGE (64 KiB SHA-384 Merkle)"]
        s3["Shard C: globex/analytics POSIX-TREE (Batch Queue · Capped Cache)"]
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

### Shared-Nothing Dataset Shards & Explicit Crash Contract
- **One writer per dataset, zero locks:** Each dataset owns a private CoW B+tree and **exclusive ownership of its allocated `16 MiB` zones**, homed on a chiplet-local Ring-3 shard process with its own NVMe submission/completion queue pair. Cross-core lock contention disappears completely.
- **Per-dataset & per-org fault containment (`FRR`/`FFDC`):** A bug or malformed block inside one shard stops and restarts *only* that shard in milliseconds; the OS root dataset and other organisations' shards stay online untouched. High-isolation tenants can run dedicated Ring-3 shards per organisation so two orgs never even share a Ring-3 heap or event loop.
- **Explicit shard crash contract:** All committed TXGs and `fsync`ed Intent Log records survive a shard crash with zero loss. Uncommitted dirty buffers (`write()` before `fsync` / `MAP_SHARED`) either live in kernel-pinned SHM pages that outlive the shard or follow a strict per-dataset power-cut contract (returning `-EIO`/`SIGBUS` to affected uncommitted writers — never silent corruption). Open-but-unlinked files are tracked in a persistent **orphan inode list** replayed on mount so space never leaks across decades.

### Mainframe DFSMS Policies: Declare Intent, Not Mount Flags
Inspired by IBM's Data Facility Storage Management Subsystem (DFSMS, 1988), every dataset declares three policies instead of relying on ad-hoc mount options and cron jobs:

| Policy | What it declares | Concrete behavior in LexFS |
|---|---|---|
| **`DataClass`** | Access geometry & object type | Picks one of four typed layouts (below) and fixes the dataset's homogeneous power-of-2 zone block size (`8 KiB`, `16 KiB`, or `64 KiB`). |
| **`StorageClass`** | Latency tier & WLM isolation | Maps directly to LexKernel WLM (`latency-sla`, `interactive`, `batch`) — separate Intent Logs, separate commit groups, and reserved NVMe slots. |
| **`ManagementClass`** | Lifecycle & retention | Controls compression (`zstd`), immutable **Generation Data Group** depth (`generations: N`), WORM retention locks, and cold-zone scrub cadence. |

#### Typed Datasets (`DataClass`) & Safe `LexRing` Direct-I/O Rules
Every dataset mounts cleanly into standard POSIX paths so existing Linux tools work unchanged, and every `16 MiB` zone is **homogeneous by block size** — matching AEAD encryption and `SHA-384` Merkle granularity directly to the dataset's block size (avoiding `64 KiB` read-modify-write amplification on `8 KiB` database pages and eliminating intra-zone fragmentation):

1. **`POSIX-TREE`** (`4 KiB`–`64 KiB` power-of-2 slab zones) — General files and directories with instant CoW clones, snapshots, and file-structured metadata forks (Solaris `O_XATTR` style — useful for attaching signatures, indexes, or crash diagnostics without 4 KiB `xattr` limits).
2. **`PAGE-STORE`** *(mainframe VSAM heritage; `8 KiB` or `16 KiB` homogeneous zones)* — Aligned CoW pages with **atomic single-write semantics** (no torn pages). PostgreSQL (`8 KiB`) can disable `full_page_writes` (~2× less WAL write volume), and [LexDB](LEXDB.md) (`16 KiB`) avoids double copy-on-write without 64 KiB write amplification.
3. **`APPEND-LOG`** *(mainframe System Logger `IXGLOGR` heritage)* — Immutable, checksummed append-only streams with built-in ring retention and adjacent index forks. Built for Raft logs, database WALs, and [LexWatch](LEXWATCH.md) `zstd`+Bloom logs — zero read-modify-write and zero directory churn.
4. **`CAS-IMAGE`** *(Plan 9 Venti heritage; `64 KiB` homogeneous zones)* — Immutable `64 KiB` `SHA-384`-addressed Merkle trees for container roots, shared libraries, and packages.

**`LexRing` Extent Lease Boundaries (Never Breaking CoW, Crypto, or Replication):** Direct-to-NVMe `LexRing` leases operate strictly in three well-defined modes — and all outstanding DMA leases are quiesced and drained (waiting for in-flight NVMe CQEs) before any zone compaction, evacuation, or live shard hot-swap:
- **Direct Read Leases:** Zero-copy NVMe DMA reads of immutable committed extents.
- **CoW Staging Write Leases:** Writes land only in freshly pre-allocated, unshared staging extents and are handed back to the FS shard to verify/encrypt, link atomically into the Merkle tree, and mirror to the standby.
- **Opt-In `RAW-VOLUME` (`zvol`-style):** For trusted native engines such as [LexDB](LEXDB.md) that explicitly manage their own block checksums, encryption, and WAL replication directly over NVMe.

### Absorbing `LexCAS`: Writable Containers With `636 KiB` RAM Sharing
Today in [LexPlex](LEXPLEX.md), `LexCAS` sits *on top of* `ext4` using hardlink trees under `/mnt/var/lexcas/` — which keeps container RAM tiny (`444–636 KiB`/container) but requires a read-only container rootfs and an external mark-and-sweep GC (`POST /cas/gc`).

With `CAS-IMAGE` built straight into LexFS:
- **Sub-millisecond container launch:** Spawning a container is a single CoW dataset clone of its `CAS-IMAGE` root — zero hardlink farm creation, zero tarballs, zero `overlayfs`.
- **Writable container roots without `overlayfs`:** Containers can write freely to `/etc` or `/var` via normal CoW block allocation, removing the read-only rootfs caveat vs. Docker.
- **Content-addressed `SHARE_RO`:** Keying LexKernel's Ring-0 `LexFsDataCache` by **`SHA-384` block digest** (rather than `(dev, ino)`) means unmodified pages across different containers, snapshots, and teams still map to the exact same physical 4 KiB RAM pages.
- **Unified reclamation:** Retiring an old deployment unlinks its dataset clone; normal CoW deadlist reclamation frees unreferenced `64 KiB` chunks automatically.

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

### Standby Failure & Resync State Machine (Raft-Fenced Availability)
A synchronous standby must never turn a single standby failure into a primary outage — nor allow a stale standby to be promoted with missing writes. Every replicated dataset runs an explicit four-state Raft-fenced machine:

```mermaid
stateDiagram-v2
    [*] --> SYNC
    SYNC --> FAILOVER_PROMOTE: Primary Lost (Lease + 20ms Guard Band, bump gen+1)
    SYNC --> DEGRADED_SOLO: Standby Timeout (Raft Fences Standby Epoch First)
    DEGRADED_SOLO --> CATCHUP: Standby Returns (Stream Dirty TXG Deltas Under Batch)
    CATCHUP --> SYNC: Caught Up to Live TXG (Raft Marks Standby Eligible)
    FAILOVER_PROMOTE --> DEGRADED_SOLO: Promoted Node Active Solo Until New Standby Joins
```

- **Never block the primary indefinitely:** If Server 2 dies or stalls past a strict timeout, Raft **atomically records `standby_fenced`** (disqualifying Server 2 from promotion) *before* Server 1 transitions to `DEGRADED_SOLO` and continues serving writes locally.
- **Deterministic catch-up:** When Server 2 returns (or a replacement joins), Server 1 streams only encrypted CoW deltas since the last common TXG under `batch` WLM priority (`CATCHUP`), re-entering `SYNC` once Raft verifies zero lag.

### Zero-Knowledge Standbys & Plex-Wide Self-Healing
- **Zero-knowledge replication:** Every encrypted `64 KiB` block is stored as a self-authenticating `AES-256-GCM` ciphertext blob addressed by `SHA-384(ciphertext_blob)`. A standby or backup server can receive, store, verify, and scrub a tenant's dataset **without ever holding the decryption key** until promoted.
- **Cluster self-healing without local RAID overhead:** On servers with only 1–2 NVMe drives, if a local read detects silent bit-rot (a `SHA-384` mismatch against its parent Merkle pointer), the shard fetches the exact verified block from any Plex peer holding that hash over `LexWire`, rewrites the bad sector, and emits a deduplicated [LexWatch](LEXWATCH.md) `FFDC` media-health event.

### Lock-Free Cross-Node Snapshots & Mainframe Generation Data Groups (GDGs)
- **Single writer, any-node immutable readers:** Only one node holds the mutable write lease, but any node in the 3–16 server Plex can read or stream an immutable signed snapshot `(dataset_id, txg, merkle_root_sha384)` lock-free — for analytics, backups, `LexWatch` forensics, or seeding [LexDB](LEXDB.md) read replicas without touching the primary's cache or I/O queues.
- **First-class GDGs:** Batch pipelines, checkpoints, and compliance archives write into generation `(+1)` and atomically commit it to `(0)` on close, while `(-1)..(-N)` stay immutable, space-shared, and automatically pruned by `ManagementClass`.

### Mainframe ICF Catalog in LexPlex Raft
Just as IBM's Integrated Catalog Facility (ICF) decouples logical dataset names from physical disk addresses, LexPlex's Raft catalog tracks logical datasets under strict `<org>/<team>/<dataset>` namespaces. Teams declare what they need in `lex.yaml` — never device paths, PV/PVCs, or backup scripts:

```yaml
datasets:
  - name: ledger-data             # scoped to acme/payments/ledger-data
    data_class: page-store        # 16 KiB atomic pages, no torn writes
    storage_class: latency-sla    # dedicated ZIL + reserved NVMe queue slots
    management_class: g-7-daily   # 7 immutable GDG generations, zstd
    reserved_storage: 64G         # guaranteed floor inside payments quota
    max_storage: 256G             # hard ceiling (-EDQUOT on breach)
    replication: sync-standby     # lease-fenced active/standby over LexWire
    encryption: team-pqc          # ML-KEM-1024 wrapped, zero-knowledge standby
```

---

## 3. Multi-Organisation and Multi-Team QoS, Quotas, and Isolation

[LexPlex](LEXPLEX.md) and [LexWatch](LEXWATCH.md) already treat **`(org, team)`** as a first-class security boundary (`orgName`, `orgAdmin`, `SCOPE_TEAM` / `SCOPE_ORG_ADMIN` / `SCOPE_OPERATOR`), while [team-shares.md](lexell/docs/lexplex/team-shares.md) schedules CPU, disk, and network by team weight. LexFS extends this model into **true two-level `Org → Team` QoS and O(1) storage quotas** with a clean split: **enforcement** lives inside `LexKernel` + Ring-3 `LexFS` (working standalone via local signed policy / `lexfsctl`), while **`LexPlex`** supplies cluster-wide Raft distribution and `org_admin` delegation.

```mermaid
flowchart TD
    it["Central IT Operator Root (Signed OrgGrants · System Share 400)"]
    o1["OrgGrant: acme (org_share=300 · max_storage=4T · urgent_pct=25)"]
    o2["OrgGrant: globex (org_share=300 · max_storage=4T · urgent_pct=25)"]

    t1["TeamGrant: acme/payments (share=300 · max=2T · reserved=512G · max_qos=latency-sla)"]
    t2["TeamGrant: acme/analytics (share=100 · max=1.5T · cap_mbps=400 · max_qos=batch)"]
    t3["TeamGrant: globex/trading (share=100 · max=4T · reserved=1T · max_qos=latency-sla)"]

    w1["WLM Classes: latency-sla > interactive > batch (Isolated ZIL & S3-FIFO)"]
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

### Signed `OrgGrant` Above `TeamGrant` (`LexPlex` Control Plane & Delegation)
- **Central IT issues `OrgGrant`:** On a `LexPlex` cluster, Central IT sets the organisation's hard ceilings in Raft — `org_id`, `org_share`, `urgent_pct`, `max_qos`, `max_storage`, `max_snapshot_storage`, `max_objects`, `max_datasets`, `max_memory`, and optional hard I/O caps (`cap_iops`, `cap_mbps`). On a standalone `LexKernel` host, the exact same fields are applied locally via signed host policy (`lexfsctl`).
- **`org_admin` slices their own org's budget:** Inspired by Solaris `zfs allow` and matching LexWatch's `SCOPE_ORG_ADMIN`, an `org_admin` can create teams and assign `TeamGrant` budgets within `acme/*`, but Raft rejects any grant or dataset whose sum exceeds `acme`'s `OrgGrant` ceiling.
- **Fail-closed cross-org invisibility:** Requests for `acme/payments/ledger` and `globex/payments/ledger` are completely disjoint in namespace, keys, and catalog RBAC — cross-org lookups fail closed (`403` / `-EACCES`) before checking existence.

```yaml
# acme-org-grant.yaml (issued by Central IT)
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
- **Anti-team-splitting fairness:** Under contention, disk server time and NVMe bandwidth divide **first between organisations by `org_share`**, then **between teams inside that organisation by `team.share`**, then **within a team by WLM class** (`latency-sla` 4× `interactive`, `interactive` 8× `batch`). Creating 10 teams inside `acme` splits `acme`'s own share — it never steals a single IOPS from `globex`.
- **Work-conserving by default, optional hard caps when needed:** An idle NVMe drive still delivers 100% speed to whoever needs it. Mirroring `cap_mbit` in `LexNet` ([team-shares.md](lexell/docs/lexplex/team-shares.md)), optional `cap_iops` / `cap_mbps` caps prevent a solo analytics or export job from burning SSD write endurance (TBW) or causing thermal throttling.
- **Two-level `S3-FIFO` cache partitioning:** Cache RAM budgets are divided first by `orgId`, then by `teamId`, so ten teams in Org A cannot crowd out Org B's hot working set.

### O(1) CoW Storage Quotas & Guaranteed Floors (No `btrfs qgroups` Stalls)
Traditional CoW quota systems (`btrfs qgroups`) stall because tracking exact N-way shared subsets across arbitrary clone DAGs has no O(1) solution. LexFS achieves strict **O(1)** quotas by enforcing a clean tree-ownership invariant:
- **Strict single-origin tree invariant (no arbitrary mutable clone DAGs):** Clones originate either from immutable `CAS-IMAGE` trees (billed once to the cluster/org image pool, never double-billed against container datasets) or from a single-origin snapshot parent using **exclusive + deadlist accounting** (`used_by_dataset + snapshot_deadlist_bytes`), never N-way shared-subset graph walks.
- **Delta counters on TXG commit:** Every dataset maintains exact `used_bytes`, `snapshot_bytes`, and `object_count` counters updated atomically as extents are allocated or reaped in its deadlist, rolled up to `(org, team)` on commit — zero full-tree rescans.
- **Hard ceilings (`-EDQUOT`):** Breaching `max_storage`, `max_snapshot_storage`, or `max_objects` fails *only* the offending team/org write immediately with `-EDQUOT`; neighbour teams and organisations are completely unaffected.
- **Guaranteed floors (`reserved_storage`):** Critical `latency-sla` datasets (such as `acme/payments/ledger-data`) reserve dedicated capacity out of their org's pool so `batch` jobs inside the same org can never trigger `ENOSPC` against a ledger or database.

---

## 4. Post-Quantum Security (CNSA 2.0)

Following the NSA's **December 2, 2026** advisory accelerating post-quantum migration — with the **January 1, 2027** CNSA 2.0 acquisition gate and **2027 Operating System** milestone arriving immediately — bolt-on encryption is no longer enough. Stolen drives, snapshots, and intercepted replication streams face immediate **"harvest now, decrypt later" (HNDL)** exposure if keys are wrapped with classical RSA or ECC alone.

LexKernel and LexPlex already ship NIST ACVP-verified `ML-DSA-87`, `ML-KEM-1024`, `SHA-384`, `AES-256-GCM`, and `--crypto-profile=cnsa2-strict` ([control-plane-and-security.md](lexell/docs/lexplex/control-plane-and-security.md)). LexFS extends that exact envelope down to every block on NVMe — working **100% standalone on `LexKernel`** (local PQC key wrapping, block AEAD, Merkle verification, and signed boot environments) and adding **Raft wrapped-key catalog sync and `LexWire` PQC replication** when paired with `LexPlex`:

```mermaid
flowchart TD
    root["Cluster / Operator Trust Root (ML-DSA-87 · Optional LMS/XMSS Boot Verifier)"]
    grant["Signed OrgGrant, TeamGrant & System Environment Uberblock"]
    kek["Per-(Org, Team) Key Wrapping (HYBRID_KEM1024 or CNSA2_MLKEM1024)"]
    dmk["Dataset Master Key (256-bit · Wrapped in Header & Raft Catalog)"]
    dek["Epoch DEK (Derived via HKDF-SHA-384 every 2^28 Blocks)"]
    blk["Zone-Sized Block Encryption (8K/16K/64K AES-256-GCM · Monotonic CoW Nonce)"]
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

- **Zero PQC overhead on the I/O hot path:** `ML-KEM-1024` and `ML-DSA-87` run *only* on dataset mount, key rotation, Uberblock/image verification, and peer handshake — never per read or write. Bulk data uses hardware-accelerated `AES-256-GCM` and `SHA-384`, which are already quantum-safe under CNSA 2.0.
- **CoW-safe nonces eliminate GCM wear limits:** Random 96-bit GCM nonces hit collision bounds after ~2³² writes under one key. Because CoW never overwrites a block in place, LexFS uses strictly monotonic `(txg_id || block_seq)` nonces paired with `HKDF-SHA-384` epoch subkeys.
- **Native `SHA-384` (strictly location-independent):** Standardizing on 48-byte `SHA-384(ciphertext_blob)` digests satisfies CNSA 2.0 directly with zero `SHA-256` migration debt. Because Merkle hashes cover *only* the ciphertext blob — never physical `(dev_id, lba)` — moving extents during zone compaction or drive replacement never breaks the cryptographic signature of frozen snapshots.
- **Instant key rotation & cryptographic shredding:** Rotating an org/team's PQC key, switching `hybrid-pqc → cnsa2-strict`, or provably erasing a retired dataset re-wraps or destroys only a ~1–2 KiB header — never rewriting terabytes of flash.
- **Firmware/boot signing ready:** Supporting a tiny (~250 LOC) NIST SP 800-208 **LMS / XMSS** hash-based verifier for offline-signed UEFI/boot environment roots directly satisfies NSA's earliest software/firmware signing mandate.

---

## 5. Built to Run for Decades — Without Hurting Performance

Mainframe storage is engineered around a simple premise: **the data outlives every drive, every server, every OS release, and eventually every encryption algorithm — and the system must never slow down or require a forklift migration to survive those transitions.**

The key to achieving multi-decade longevity *without* hurting day-1 speed is a **strict architectural split**: foreground I/O takes the shortest possible zero-lock hardware path, while every longevity mechanism runs out-of-band under `batch` WLM priority — never touching the 25% reserved NVMe slots, never blocking a `latency-sla` commit, and never evicting foreground `S3-FIFO` cache entries.

```mermaid
flowchart LR
    subgraph fast["Foreground Fast Path (Latency-SLA & Interactive · 0 Locks)"]
        r0["Ring-0 SHARE_RO Reads & 2 MiB Bulk SHM / LexRing Leases"]
        simd["Ring-3 VAES + VPCLMULQDQ + Multi-Buffer SHA-384 (AVX-512)"]
        zil["Per-Class Circular Intent Log (1 Sequential NVMe Write · Group Commit)"]
        r0 --> simd --> zil
    end

    subgraph zones["NVMe Pool (Temperature-Separated 16 MiB Logical Zones · 10-15% Reserve)"]
        z1["Hot Zones: APPEND-LOG & ZIL"]
        z2["Warm Zones: PAGE-STORE"]
        z3["Mixed Zones: POSIX-TREE"]
        z4["Cold Zones: CAS-IMAGE"]
    end

    subgraph long["Decades-Scale Longevity Plane (Strictly Batch WLM · Yields Instantly)"]
        comp["Zone Compaction & Whole-Zone 16 MiB TRIM (O(1) live_bytes)"]
        evac["Live Device Add / Drain / Retire (Zero-Downtime Media Evolution)"]
        scrub["Cold-Zone Merkle Scrub & Plex Peer Self-Healing"]
        crypto["Lazy Cipher / Hash Migration & Bounded Snapshot Reap"]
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
- **Zero-copy Ring-0 reads:** Hot clean CoW blocks and shared libraries are served directly from `LexFsDataCache` (`SHARE_RO`) without entering Ring 3.
- **Batched `2 MiB` I/O & `LexRing` leases:** Sequential traffic amortizes Ring-3 IPC to 1 hop per `2 MiB` (`SYS_LEXELL_BLK_BATCH`), while `PAGE-STORE` and `APPEND-LOG` databases can use capability-fenced `LexRing` extent leases directly to NVMe.
- **Hardware SIMD crypto in Ring 3:** LexKernel enables full Ring-3 **AVX-512 (`XCR0 = 0xE7`)** on x86-64-v3+ hardware — running **VAES + VPCLMULQDQ** (`AES-256-GCM` at 8–20+ GB/s/core) and multi-buffer `SHA-384` faster than Gen4/Gen5 NVMe.
- **One sequential write per `fsync()`:** Each WLM class writes `fsync` records to a dedicated circular **Intent Log** with **group commit** (coalescing concurrent syncs in the same event-loop turn), while the CoW B+tree absorbs dirty blocks asynchronously in contiguous `2 MiB` batches.

### Running for Decades (Six Longevity Invariants at Zero Hot-Path Cost)

1. **Zero-Downtime Rolling Hardware & Media Evolution:**
   Because every dataset lives in logical **16 MiB Zones** mapped through a compact zone table, replacing aging NVMe drives (or moving from Gen4 → Gen5 → Gen6 → FDP/ZNS) is simply **online device add, `batch`-priority zone evacuation, and device retire** — zero unmount, zero reboot, zero foreground latency impact. Across a cluster, whole servers rotate out seamlessly via `2–4 ms` hot-standby promotion.
2. **Self-Describing On-Disk Format & Live Ring-3 Shard Hot-Swap:**
   Every Uberblock and dataset header uses fixed-width explicit-endian control blocks with **`compat` / `ro_compat` / `incompat` feature bitmasks** — new releases read 20-year-old volumes natively while older releases fail closed on unknown incompatible features. All identifiers are sized for multi-century lifetimes from day one (**128-bit dataset/object IDs**, **64-bit TXG counters** lasting 584 million years at 1,000 TXGs/s, and **signed 64-bit seconds + 32-bit nanoseconds** with zero Year-2038 / 2106 / 2262 cliffs). Just like LexKernel's ~1 ms Ring-0 hot-swap, a Ring-3 LexFS shard can hand off its clean quiescent state to a newly signed shard binary in milliseconds without unmounting.
3. **Decades-Scale Crypto Agility Without Stop-the-World Re-Encryption:**
   Every key slot, Uberblock signature, and block header carries an explicit **`crypto_profile_id`**. Key rotation re-wraps a ~1–2 KiB header in O(1); migrating to a future cipher or hash standard years from now happens **lazily on CoW writes and opportunistically during `batch` zone compaction** — never requiring a maintenance window.
4. **O(1) Mount Recovery Forever & Continuous Silent-Corruption Defense:**
   A 4-slot redundant Uberblock ring plus atomic CoW root flips guarantee **O(1) crash recovery (~1 ms)** with **zero `fsck`** — whether the volume is 10 GB or 100 TB, on day 1 or year 20. Every read verifies its `SHA-384` Merkle chain for free; a rate-limited `batch` scrubber verifies cold zones on a `ManagementClass` schedule and self-heals bit-rot automatically — from a local mirror on standalone `LexKernel`, or from Plex peers over `LexWire` on `LexPlex`.
5. **Preventing the CoW Aging Cliffs (Staying Flat at 80% Full):**
   - **Temperature- & block-size-homogeneous 16 MiB zones + 10–15% hidden headroom:** Keeping hot `APPEND-LOG` writes out of cold `CAS-IMAGE` erase blocks (tagged with NVMe FDP / Write Streams when available) holds SSD write amplification near **1.0×** and keeps per-zone bitmap allocation O(1).
   - **SSD SLC-cache feedback pacing:** Because reserving 25% of host NVMe queue slots alone cannot stop `batch` writes from saturating an SSD's internal SLC write cache, LexFS dynamically throttles `batch` write rates whenever measured `latency-sla` NVMe completion p99 rises above target (e.g., `250 µs`).
   - **O(1) compaction via single-dataset zones & per-zone reverse maps (`rmap`):** Each zone belongs to a single dataset, tracks `live_bytes` in 8 bytes, and keeps a compact per-zone reverse-map log (`slot → (obj_id, logical_off, birth_txg)`). When live bytes drop below 40%, compaction relocates only surviving extents without scanning the filesystem, updates frozen snapshot references via an indirect zone-remap table (preserving location-independent Merkle signatures), and issues a single 16 MiB `DEALLOCATE` TRIM.
   - **O(1) snapshot unlink & bounded lazy reap:** Snapshots use birth-TXG deadlists instead of `btrfs`-style backref trees, so unlinking is O(1) and reclamation drains in bounded `batch` slices.
   - **Native WORM retention locks (monotonic compliance clock) & bounded GDGs:** Regulated records lock datasets at the Uberblock level until a retention deadline enforced by a **monotonic compliance clock** — anchored to a hardware/TPM monotonic counter on standalone `LexKernel` or Raft quorum uptime on `LexPlex` (immune to NTP/RTC wall-clock jumps and impossible to bypass early even by an `org_admin`) — while `ManagementClass` caps non-archival snapshot growth declaratively.
6. **Zero Idle Disk Wear + Aged-Disk & Reorder-Fault CI Verification Gates:**
   Strict event-driven flushes guarantee **0 idle IOPS** — extending NVMe flash lifespan across decades. Alongside `test_power_loss_durability.py` and `run_runtimes_vs_linux.py`, LexFS verification gates will test **pre-aged volumes** (80% full, 100K+ random overwrites, 50 snapshot create/delete cycles, simulated media-drain + bit-rot injection, **power-loss write-reordering fault injection** proving an Uberblock can never land ahead of its Merkle children, and concurrent 100% `batch` flood) and fail the build if aged throughput, `latency-sla` `fsync` p99, or write amplification regresses.

---

## 6. Zero-Downtime Disk Replacement and Online Storage Expansion

On a server built to run for decades, every physical SSD will eventually wear out, fail suddenly, or be outgrown by larger, faster drives. In LexFS, **expanding storage or replacing any drive never requires a reboot, an unmount, partition-table surgery, or a maintenance window — and never spikes foreground `latency-sla` response times.**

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

1. **Online Storage Expansion & Hardware-Generation Upgrades (e.g., Gen4 → Gen5 NVMe):**
   - Hot-plug a new NVMe drive (or attach a larger cloud volume) and add it to the live pool. LexFS writes its 4-slot Uberblock header and immediately exposes its `16 MiB` zones to the allocator.
   - **Immediate capacity, zero rebalancing storm:** New CoW writes begin landing on the new drive immediately; older data spreads across it opportunistically during normal `batch` compaction (never triggering a `btrfs balance`-style latency cliff).
   - **Instant quota expansion:** Once pool capacity grows, raising an org's or dataset's `max_storage` in Raft takes **~1 ms** — no `resize2fs`, no `lvextend`, no unmount.
   - **Live drive-generation migration:** Add the new Gen5 drive, drain the old Gen4 drive, and retire it — every drive in a server can be upgraded to a newer generation while live traffic flows uninterrupted.
2. **Proactive Disk Replacement (SMART Wear Warning / Scheduled Swap):**
   - [LexWatch](LEXWATCH.md) monitors NVMe SMART health, media error counters, and `FFDC` checksum retries, alerting operators before a drive fails.
   - Marking a drive `DRAINING` stops all new allocations to it immediately, then copies **only live extents** (`live_bytes > 0` — never empty terabytes) sequentially onto healthy drives strictly under `batch` WLM priority.
   - As each `16 MiB` zone finishes copying, its logical zone pointer flips atomically on the next TXG commit. Once live bytes reach `0`, the drive transitions to `RETIRED` and is physically safe to pull.
3. **Sudden Drive Failure (Dead NVMe — Zero Data Loss):**
   - **Multi-drive server (local mirror / redundant pool):** Reads transparently fail over to the surviving copy, verify the `SHA-384` Merkle digest, and log a deduplicated `FFDC` alert. Inserting a fresh replacement rebuilds **only live zones** under `batch` WLM priority.
   - **Single-drive server in a `LexPlex` cluster (3–16 nodes):** Because replicated datasets mirror synchronously to a hot standby over `LexWire`, a sudden NVMe death triggers automatic **`2–4 ms` hot-standby failover** onto the standby server (`generation = g + 1`) with zero lost committed transactions. After swapping the dead NVMe, the node rejoins as a fresh standby and receives encrypted Merkle deltas in the background under `batch` priority without affecting the active primary's p99 latency.

### Operator Workflow: Standalone `LexKernel` (`lexfsctl`) vs. Cluster `LexPlex` (`lexctl`)

Online expansion, `batch` zone drain, drive retirement, and local mirror rebuild are **core single-server `LexFS` capabilities** requiring no cluster. On a `LexPlex` cluster, `lexctl` orchestrates the exact same local operations remotely across nodes and adds `2–4 ms` cross-server failover for single-drive servers:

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

## 7. Clean-Room and Patent Hygiene

Enterprise storage is one of the most heavily patented domains in software. LexFS is intentionally shaped to stay on **pre-2005 public-domain prior art and royalty-free NIST/academic standards**, avoiding active vendor patent thickets *and* simplifying the implementation at the same time:

| Design Choice | What LexFS deliberately avoids | Clean-room primitive LexFS uses instead |
|---|---|---|
| **Encryption & zero-knowledge replication** | ZFS-specific `blkptr_t` IV/MAC-in-parent layouts & proprietary encrypted backup streams | Standard NIST `AES-256-GCM` self-authenticating blobs addressed by `SHA-384(ciphertext_blob)` (Plan 9 Venti 2002 + FIPS 197 / 180-4) |
| **Deduplication** | General-purpose inline mutable dedup, rolling-hash CDC, & flash dedup indexes | Fixed `64 KiB` `SHA-384` CAS **only** for immutable `CAS-IMAGE` trees; direct CoW clones for mutable datasets |
| **Scan-resistant caching** | Post-2006 multi-tier flash-cache / ARC continuation variants | **`S3-FIFO`** (open academic SOSP 2023) or **`2Q`** (VLDB 1994) partitioned by `(org, team)` |
| **Cluster failover** | SAN path-switching / HyperSwap protocols & distributed POSIX lock managers | Classic time-bounded leases (1989) + Raft epoch fencing + single-primary delta shipping |
| **I/O fairness** | Proprietary distributed adaptive array-QoS control loops | Local Hierarchical Weighted Fair Queueing / EEVDF (1989–1995) + static 25% NVMe queue reservation |
| **Post-quantum crypto** | Non-standard or proprietary lattice schemes | NIST-cleared FIPS 203 (`ML-KEM-1024`), FIPS 204 (`ML-DSA-87`), SP 800-208 (`LMS`/`XMSS`) |

---

## At a Glance: Traditional Linux Storage Stack vs. LexFS

| What matters in production | Traditional Linux (`ext4`/`btrfs` + LUKS + `overlayfs` + Ceph) | LexFS (on [LexKernel](LEXKERNEL.md) & [LexPlex](LEXPLEX.md)) |
|---|---|---|
| **Filesystem crash blast radius** | Ring-0 bug panics the entire host | **1 Ring-3 dataset shard** restarts in ms; other orgs & datasets keep running |
| **Multi-core locking** | Shared VFS / extent / journal locks | **Zero locks** (shared-nothing single-writer CoW B+tree per dataset) |
| **Multi-org & team QoS / quotas** | Flat cgroups; slow `btrfs qgroups`; easy `ENOSPC` DoS | **Signed `OrgGrant` → `TeamGrant` → WLM**, O(1) CoW quotas, guaranteed floors, optional `cap_mbps` |
| **Container rootfs & RAM** | Tarballs + `overlayfs` + duplicated page cache | **Sub-ms CoW clone** of `CAS-IMAGE`, writable rootfs, **`SHARE_RO` by `SHA-384`** |
| **Database double-writes** | Torn 4 KiB blocks force `full_page_writes` / doublewrite | **`PAGE-STORE`** atomic aligned pages + direct `LexRing` extent leases |
| **Post-quantum security** | Manual multi-layer retrofits (`dm-crypt`, TPM, KMS, TLS) | **Native CNSA 2.0** (`ML-KEM-1024`, `ML-DSA-87`, `AES-256-GCM`, `SHA-384`) per `(org, team)` |
| **Cluster failover** | 10–45 s cold recovery or distributed POSIX lock manager | **`2–4 ms` Uberblock promotion** under Raft lease + zero-knowledge standby |
| **Disk replacement & expansion** | Maintenance windows, `resize2fs`, or latency-spiking rebuilds | **Live NVMe add / `batch` zone drain / retire & ~1 ms quota resize (0 downtime)** |
| **Decades-scale longevity** | Forklift upgrades, long `fsck`, 80%-full aging cliff | **Live shard hot-swap, lazy cipher migration, O(1) mount, WORM, `batch` scrub** |
| **Idle disk wear** | Periodic journal commits & `atime` churn | **0 idle IOPS** (strictly event-driven flush) |

---

## 8. How LexFS Fits With `ext4` and `btrfs`

LexFS does not replace Linux disk interoperability — it builds directly on the foundation already underway:

- **`ext4` (`lexfsd`, shipped today):** Keeps existing Linux root disks and USB sticks mountable seamlessly across LexKernel and Linux.
- **`btrfs` (port in progress):** Adds Linux-compatible CoW snapshots/compression and drives the Ring-3 VFS ABI generalization (`lexfs.lxl`, multi-mount, dynamic `statfs`, CoW hooks) that LexFS will also run on.
- **LexFS (Phased Rollout):**
  1. **Phase 1 — Single-Node Core & Org/Team Foundation:** Shared-nothing Ring-3 CoW B+tree shard over `LexFS` + `LexRing`, `orgId` + `teamId` in Ring-0 `ServiceCtx`/`diskq.lxl`, 16 MiB versioned zones with `compat`/`incompat` flags, `SHA-384` Merkle tree, CNSA 2.0 `ML-KEM-1024` / `AES-256-GCM` envelopes, `(org, team)` `S3-FIFO` cache, O(1) CoW quotas, and `CAS-IMAGE` container clones with content-hash `SHARE_RO`.
  2. **Phase 2 — Typed Datasets, Decades Longevity & Aged-Disk Gates:** `PAGE-STORE`, `APPEND-LOG`, per-class group-committed Intent Logs, `LexRing` direct extent leases, GDGs & WORM retention locks, online device add/drain/retire, live Ring-3 shard hot-swap, Atomic System Environments (`beadm` × ~1 ms hot-swap), and Aged-Disk CI performance gates.
  3. **Phase 3 — LexPlex Cluster Storage & `OrgGrant` Delegation:** Signed `OrgGrant` + `org_admin` budget delegation in Raft, ICF Dataset Catalog (`<org>/<team>/<dataset>`), lease-fenced `generation` Uberblocks, encrypted `LexWire` sync-standby delta replication (`2–4 ms` failover), lock-free cross-node snapshots, and Plex-wide Merkle self-healing.
