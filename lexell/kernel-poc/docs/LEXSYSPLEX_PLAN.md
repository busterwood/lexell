# LexSysplex Plan: Mainframe-Grade Multi-Node Orchestration Without Kubernetes

**Status:** Active Roadmap (Post-Gate 46 / Post-P6 on `main`)  
**Prerequisites (All Complete & Verified on `main`):** Gates 0–46 (`performTlbShootdown` IPI fix, `lexfsd` batched `lexring` DMA + deferred JBD2 + Clock-LRU, `Tcb.caps`, Order-9 Buddy PMM + `2 MiB` HugePages, `64 KiB` TCP sliding window + TSO4 scatter-gather, KVM `pvclock`, multi-queue `virtio-net`, `lexinit` OpenStack `config-2`, `/dev/ptmx` + `lextaskman`, `LexLPAR` nested AMD-V SVM).  
**Ring-0 LOC Budget:** Current `29,600`; strict ceiling `< 30,000` LOC (95% of `LexSysplex` runs in Ring 3; Ring 0 adds only dynamic IP/ARP + ~250 LOC lock-free `VIP` routing, `LexWire` 16-byte header, and `memLimitPages` enforcement).  
**Live Gate Mapping:** Milestones S1–S4 map to **Gates 47–50** in `lexell/kernel-poc/tests/test_sysplex_3node.py` (integrated into the verification suite).

---

## 1. Architectural Boundaries & Non-Negotiable Guardrails

1. **Blast-Radius Cell Sizing (`3` to `16` Nodes per Cell):**
   - A `LexSysplex` cell coordinates **3 to 16 servers** (physical bare-metal blades or OpenStack VMs) as a cohesive mainframe sysplex. Across separate cells, systems share nothing except standard external HTTP/SQL protocols.
2. **Embedded `lexdb_store` (`29.7K` LOC Closure), NOT the 202K-Line 3-Dialect SQL Server:**
   - `lexplex` embeds `lexdb_store.lxl` + `lexdb_page.lxl` + `lexdb_disk.lxl` + `lexdb_repl.lxl` directly (18 pure-Lexell modules, `< 400 KiB` compiled footprint, `< 4 MiB` RAM budget, pinned to `QOS_CRITICAL_SYS`).
   - Never co-locate application database tables inside the `sysplex.db` control instance. Full 3-dialect `LexDB` (`pgwire`/`TDS`/`TNS`) runs as an isolated **tenant workload** on top of the cluster.
3. **Separate Desired State (Raft) from Ephemeral Telemetry (UDP Gossip):**
   - **Raft (`lexdb_store`):** Stores *only* low-frequency declarative state (`nodes`, `services`, `placements`, `cas_manifests`, `vip_routes`, `secrets_meta`, `kernel_releases`). Zero heartbeats or metrics ever write to Raft disk logs!
   - **In-Memory SWIM/UDP Gossip (10 ms tick):** Broadcasts 64-byte lock-free node health, per-core `busyTscTotal`, `WLM` queue depths, and free NVMe/VirtIO DMA slots (`0` disk I/O).
4. **Refuse the Distributed Read-Write POSIX Filesystem Trap:**
   - **Immutable Code & Assets:** Distributed globally via **`LexCAS`** (content-addressed, read-only, eager-pinned to local NVMe, shared across tasks in RAM via `GRANT_MODE_SHARE_RO`).
   - **Mutable Shared State:** Lives strictly in **replicated `LexDB` WAL streams** across local NVMe drives, or 1:1 raw block volumes (OpenStack Cinder) attached to a single lease-fenced primary. **Zero shared read-write POSIX network mounts (no NFS/CephFS in Ring 0 or Ring 3).**
5. **Ring-0 Ceiling Remains Sacred (`< 30,000` LOC):**
   - 95% of `LexSysplex` (`lexplex`, Raft, `LexCAS`, gossip, ingress distributor, rollout controller) runs in **Ring 3**. Ring 0 gains only multi-node IP/ARP, the lock-free `VIP` socket translation table, `LexWire` 16-byte header encapsulation, and `memLimitPages` enforcement.

---

## 2. Pillar 1: Distributed `lexdb_store` Raft Control Plane (`lexdb_repl_net.lxl`)

Extend `lexdb_repl` for multi-server TCP quorum replication (~550 LOC pure Lexell):
- **CoW Checkpoint Snapshot Transfer:** Joining or lagging peers receive a live pinned CoW checkpoint (`Store.hold(ckpt)`, `0` write stalls), streamed 4 KiB pages verified by `crc32q` into `sysplex.db.tmp`, atomically renamed, then transition seamlessly to live `F <batch>` WAL streaming.
- **3- or 5-Node Raft Quorum & Uncommitted Tail Rollback:** Wrap every `F <batch>` frame in a 24-byte Raft header `(term: u64, index: u64, prevTerm: u64, prevIndex: u64)`. Commit on 2-of-3 durable NVMe acks; divergent uncommitted tails roll back cleanly to the last durable CoW checkpoint root.
- **Deterministic `SimNet` + `SimFs` Fuzz Harness:** Extend `Fs.Sim` (`lexdb_disk.lxl`) with an in-memory `SimNet` packet dropper/partitioner and verify `1,000` randomized leader kills, asymmetric network splits, and torn-sector crashes with `0` split-brain commits or B+tree checksum errors.
- **Typed `lexdb_store` Control Catalog:** `nodes`, `services`, `placements`.

---

## 3. Pillar 2: `LexCAS` — Deduplicated Binary & Manifest Distribution

- **4 KiB Merkle Root Manifests (`LexManifest`):** Identified by 32-byte `SHA-256` hash listing immutable POSIX paths and `64 KiB` content-addressed chunks under `/var/lexcas/chunks/<aa>/<hash>`, plus a 1-entry fast-path for single static ELF64 binaries and a `lexpack` host helper.
- **Eager Local Pinning Before `READY`:** `QOS_CRITICAL_SYS` and `QOS_LATENCY_SLA` services fetch & verify 100% of missing `64 KiB` chunks locally before transitioning to `Active`.
- **Zero-Copy RAM Deduplication (`GRANT_MODE_SHARE_RO`) & Quota Enforcement:** Shared binaries/libraries map the exact same read-only physical frames across containers, and `pmm.lxl` enforces `tcb.memUsedPages <= tcb.memLimitPages`.

---

## 4. Pillar 3: Zero-Overlay `VIP` Socket Routing & OpenStack-Safe `LexWire`

- **Lock-Free Per-Core 4 KiB `VipRoutePage` (`kernel/syscall_net.lxl`):** Updated atomically by `lexplex` via seqlock/page-flip. Translates `sys_bind` to core-local ephemeral wire ports while preserving logical `getsockname()`, and translates `sys_connect(100.64.0.0/10)` in O(1) using live `WLM` SLA headroom weights.
- **16-Byte `LexWire` Header & `1,360`-Byte OpenStack MTU Clamp:** Clamps cluster `TCP_MAX_MSS = 1360` (`1416 < 1442` OpenStack VXLAN MTU), stamps `qosClass`, `enclaveId`, `targetServiceId`, and `generation`, returning fast `LEXWIRE_STALE_ROUTE` NACKs on stale placement generations and propagating `QOS_LATENCY_SLA` across switches that strip DSCP.
- **North-South External Ingress (`Sysplex Distributor`):** Ring-3 L4 distributor steering external TCP traffic to the lowest-latency `WLM` node/core.

---

## 5. Pillar 4: Partition Policies & Compiler-Verified NonStop Failover

- **Explicit `PartitionPolicy`:** `Survive` (static stability for stateless workers) vs. `FenceOnLeaseExpiry` (`250 ms` monotonic TSC lease renewed every `50 ms` by 2-of-3 Raft quorum with `20 ms` guard band guaranteeing zero split-brain before `generation + 1` promotion).
- **Two-Tier `< 10 ms` Cross-Server Hot Failover:**
  1. **Native `LexDB` Quorum-WAL Hot Standby** over `LexWire` (`QOS_CRITICAL_SYS`).
  2. **`lxlc --deterministic` Actor Shadow Pairs** (~80 LOC compiler check rejecting raw `asm`, shared-memory `clone`, and POSIX signals so deterministic actors replicate input rings cleanly with zero `#GP` traps).

---

## 6. Pillar 5: Cryptographic Trust, Enterprise Edge & Canary Hot-Swaps

- **Day-0 Ed25519 Identity & Signed `SYS_LEXELL_KEXEC_CORE`:** Root Ed25519 public key + node key injected via OpenStack `config-2` into `/run/secrets` (`tmpfs`), mutual Ed25519 + ChaCha20-Poly1305 peer auth (`lexell/lib/crypto*.lxl`), operator-signed `kernel_v2.elf` canary rollouts with automatic `1 ms` `FFDC` rollback.
- **Enterprise Border Protocols:** Prometheus/OpenMetrics `GET /metrics` and outbound RFC 5424 Syslog / OpenTelemetry JSON stream.

---

## 7. Implementation Sequence & 3-VM Automated Gates (`tests/test_sysplex_3node.py`)

| Milestone | Gate | Deliverable |
|---|---|---|
| **S1** | **Gate 47** | Multi-node dynamic IP/ARP + `SIOCSIFADDR` (`net.lxl`), embedded `lexdb_store` Raft control plane (`lexdb_repl_net.lxl`, Ed25519 peer auth, CoW snapshot sync, 2-of-3 quorum, `SimNet`+`SimFs` 1,000-run fuzz test), 10 ms `WLM` UDP gossip, 3-VM KVM cluster boot (`10.42.0.11..13`), leader election `< 100 ms` |
| **S2** | **Gate 48** | `LexCAS` deduplicated 64 KiB chunk store + `lexpack` + eager pinning, Ring-0 `VipRoutePage` + 16-byte `LexWire` (`MSS=1360`, `EnclaveTag` end-to-end SLA, `generation` stale-route NACK) + `Tcb.memLimitPages`, 3-VM cross-node deploy (`< 15 ms`) & saturated SLA verification |
| **S3** | **Gate 49** | `PartitionPolicy.FenceOnLeaseExpiry` vs. `Survive`, `lxlc --deterministic` actor check, `Sysplex Distributor` ingress, hard `kill -9` on Node 1 QEMU VM proving `< 10 ms` post-guard-band promotion on Node 2 with `0` lost committed transactions |
| **S4** | **Gate 50** | Operator Ed25519-signed `SYS_LEXELL_KEXEC_CORE` fleet canary rollout (0 dropped TCP sockets, 0 process restarts), automatic `1 ms` `FFDC` rollback on `kernel_bad.elf`, Prometheus `/metrics` & RFC 5424 Syslog export |
