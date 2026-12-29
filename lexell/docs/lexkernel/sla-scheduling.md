# End-to-End WLM EEVDF Scheduling, Elastic Service Core, Topology & Reserved SSD Headroom

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

This page is about priority **classes** and where threads run. When several teams share a
machine, the choice between teams comes first: see
**[Team Shares: CPU, Disk and Network](../lexplex/team-shares.md)**.

Mixed production servers often suffer foreground tail-latency spikes well before hardware is exhausted: once a background backup, log compaction, or bulk analytics scan floods the NVMe/VirtIO hardware submission queue, urgent foreground queries can stall behind bulk I/O (**hardware priority inversion**) unless carefully throttled. Likewise, in microkernel-style systems with user-space filesystems and drivers, a high-priority request can stall if the Ring-3 server handling it runs at a lower priority (**IPC priority inversion**) or shares a core's L1/L2 caches with noisy background compute.

Inspired by IBM z/OS Workload Manager (`WLM`) and work-conserving core-borrowing OS research, LexKernel combines a **lock-free per-core EEVDF scheduler**, **IPC weight donation** for Ring-3 servers, an **Elastic ("Borrowable") Service Core with hardware topology awareness**, and **permanently reserved hardware SSD slots** — all driven by a unified 4-byte `EnclaveTag`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core tiered WLM run rings, 32 hardware DMA slots with 8 permanently reserved SLA slots, and live KVM saturation latency comparison" src="../charts/lexkernel-wlm-dma-light.svg">
</picture>

---

## 1. Per-Core Lock-Free EEVDF & WLM Service Classes (`EnclaveTag`)

Every task carries a 4-byte `EnclaveTag` (`qosClass` + relative deadline) and a compact **`32 B` `EevdfEnt` sidecar** (`sizeof(EevdfEnt) == 32 B`), inherited automatically across `fork()`, `execve()`, cross-core SPSC messages and `LexRing` submissions. Between servers, a connection to a service is handled in that service's class ([`LexWire`](../lexplex/networking-and-lexwire.md#11-cross-node-routing-and-lexwire)). Standard Linux `setpriority`/`getpriority` (`nice`) and `ioprio_set`/`ioprio_get` map cleanly into the same `EnclaveTag` weights and deadlines so unmodified Linux software participates automatically.

A deployed service has a class **ceiling**, the one it was deployed with (`interactive` if it names none): its programs may go below it and come back, never above it. Teams are never `critical`.

| Class | Typical Workloads | EEVDF CPU Scheduling | Elastic Service Core & Topology | Hardware Disk Queue Access (32 slots/core) |
|---|---|---|---|---|
| **`QOS_CRITICAL_SYS`** | `lexfsd`, `lexplex` Raft/lease, Ring-3 NIC/USB drivers | Highest weight & tightest virtual deadline | Home on Service Core (instant reclaim); P-cores on hybrid CPUs | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_LATENCY_SLA`** | Customer OLTP queries, checkout APIs, auth | High weight + short virtual slice/deadline | App P-cores first; borrows Core 0 under saturation | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_INTERACTIVE`** | Standard CLI shells, dev tools, monitoring | Baseline EEVDF weight (`nice` adjusted) | App physical cores first; borrows Core 0 & E-cores under saturation | All **32 / 32** DMA slots |
| **`QOS_BATCH_BG`** | Backups, database compaction, bulk ETL, builds | Lower EEVDF weight (starvation-free lag eligibility) | **Excluded from Core 0 & its SMT sibling** (`nCpus >= 2`); E-cores preferred | Capped at **24 / 32** in-flight slots (**25% reserved for SLA**) |

---

## 2. Lock-Free EEVDF, IPC Weight Donation & Reserved Hardware Headroom

1. **Lock-Free Per-Core EEVDF (Pure `u64` Integer Math):** Each core schedules its own runnable tasks with Earliest Eligible Virtual Deadline First (`EEVDF`) using pure `u64` integer arithmetic (`0` floating-point/SIMD registers, `0` cross-core runqueue locks). Higher-weight SLA tasks receive proportionally larger CPU shares and tighter virtual deadlines while lag-based eligibility prevents background starvation. While threads of more than one team wait, the team is chosen first, by its share over the whole machine, and `EEVDF` then picks among that team's threads; `critical` threads and the system daemons of Core 0 go before both.
2. **IPC Weight & Enclave Donation (No Ring-3 Priority Inversion):** When a high-priority client blocks waiting on a Ring-3 server, LexKernel temporarily elevates the server's effective EEVDF weight:
   - **`LexFs` & Ring-3 Resource Manager servers (`lexfsd`, `xhci_drv`, `/dev/*`):** Exact max-active-donor recomputation across all in-flight requests so a `QOS_LATENCY_SLA` read immediately boosts the server and drops back cleanly the instant the request completes.
   - **Local UNIX/loopback sockets & local pipes:** Bounded-lease weight donation transfers the blocked caller's priority to the peer reader/writer without risking permanent elevation.
3. **25% of SSD DMA slots kept from batch work:** Out of 32 hardware VirtIO-Blk / per-core NVMe descriptor slots, `QOS_BATCH_BG` admissions pause whenever `inFlight >= 24`. **Eight slots stay open to the other classes**, so a `QOS_LATENCY_SLA` B+tree read is not queued behind background writes.
   Requests to the file server (`lexfsd`) are also ordered between teams and classes ([Team Shares](../lexplex/team-shares.md#5-disk)).
4. **Optional Bare-Metal L3 Cache Partitioning (`CAT` / `PQoS`):** On physical x86-64 CPUs advertising Intel RDT / AMD PQoS (`CPUID 0x10`), LexKernel maps `EnclaveTag` classes onto hardware L3 cache ways so bulk batch scans cannot evict hot OLTP working sets.

---

## 3. Elastic ("Borrowable") Service Core & Hardware Topology

Traditional general-purpose kernels inherited a single-core assumption: every core time-shares user code, interrupts, filesystems, and housekeeping daemons alike. Fifteen years of multi-core OS research explored alternatives — **FlexSC** (*OSDI 2010*, exception-less syscall cores), **Corey** (*OSDI 2008*), **fos** (*MIT 2009*), and **Barrelfish** (*SOSP 2009*) showed that space-sharing stateful OS services onto dedicated cores keeps hot caches intact and removes jitter from app cores, while **Shenango** (*NSDI 2019*) and **Caladan** (*OSDI 2020*) demonstrated why static core isolation (`isolcpus`) wastes compute on smaller servers and how **work-conserving core borrowing with microsecond reclamation** delivers both tight tail latency and 100% CPU utilization.

LexKernel applies that exact work-conserving headroom philosophy to CPU cores across **all multi-core topologies (`2` to `255` cores, with no arbitrary small-VM cliff)**:

1. **WLM-Aware Elastic Core-0 Placement (`nCpus >= 2`):**
   - **`QOS_BATCH_BG` stays off Core 0 (and its SMT sibling):** Background compaction, backups, and builds run strictly on App Cores `1..N-1`, so bulk workloads never thrash `lexfsd`/`lexnetd`/`lexplex` L1/L2 caches or compete with control-plane traffic.
   - **Elastic borrowing for `QOS_INTERACTIVE` & `QOS_LATENCY_SLA`:** App Cores `1..N-1` fill first; once saturated, foreground threads smoothly **borrow Core 0's spare cycles** so even a 2-core or 4-core VM reaches 100% peak compute throughput with zero wasted cores.
2. **Instant Microsecond Reclaim (`popReadySlot` + `MSG_F_URGENT`):**
   - Whenever an AP core sends an urgent `LexFS` / FD-proxy request or an IRQ wakes a Core-0 OS service daemon (`isDaemon`, e.g., `lexfsd`), `MSG_F_URGENT` preempts any borrowed user task on Core 0 and `popReadySlot` immediately runs the daemon (right after `QOS_CRITICAL_SYS`, preserving Gate 17A `QOS_LATENCY_SLA` IPC donation), handing Core 0 straight back to the borrowed task the instant the OS burst finishes.
3. **Zero-Waste Adaptive Service-Core Polling (`serviceCoreIdlePoll`):**
   - Strictly entered **only when `popReadySlot() == None`** (zero runnable borrowed tasks — zero wasted spin cycles). When Core 0 is uncontested while AP cores or storage/network queues are active, Core 0 polls cross-core SPSC rings, VirtIO-blk, NVMe CQ, `LexRing` SQ, and VirtIO-net RX for a short ~25–35 µs burst window — servicing requests with **zero IPIs** — and drops cleanly into tickless `mwait`/`hlt` (`0%` idle CPU) as soon as the burst subsides.
4. **Hardware Topology-Aware Placement (SMT, Shared L2, Multi-CCD L3 & Hybrid P/E):**
   - At boot (`boot/boot.S` + `kernel/boot.lxl`), LexKernel probes **SMT siblings** (`CPUID 0x1F`/`0x0B`/AMD `0x8000001E`), **shared L2 & L3/CCD groups** (`CPUID 0x04`/`0x8000001D`), and **Intel Hybrid P-core / E-core types** (`CPUID 0x07/0 EDX[15]` + `CPUID 0x1A`) into `CorePeerTable` (`<= 24,576 B`, `0` extra `BootInfo` bytes).
   - **SMT physical-core-first + Core-0 sibling protection:** Threads spread across distinct App physical cores first → borrow Core 0's physical core → fill App SMT siblings → borrow **Core 0's SMT sibling (`TOPO_F_SVC_SIBLING`) last**, preventing noisy app threads from contending for Core 0's shared L1/L2/execution ports.
   - **Shared L2 & 1-NUMA multi-CCD L3:** Uncoupled tasks spread across less-busy L2 clusters; tightly coupled `CLONE_VM` threads prefer same NUMA + same L3 CCD + same L2 even on single-NUMA multi-CCD CPUs (e.g., dual-CCD Ryzen).
   - **Hybrid P/E WLM mapping:** On Intel hybrid CPUs, `QOS_CRITICAL_SYS` / `QOS_LATENCY_SLA` prefer **P-cores**, `QOS_BATCH_BG` prefers **E-cores**, and `QOS_INTERACTIVE` fills P-cores first before overflowing cleanly onto E-cores.

### 3.1 Declarative `EnclaveTag` `PlacementHint` (HiperDispatch Cache-Coupling Policy)

Inspired by IBM z/OS **`HiperDispatch`** vertical vs. horizontal core polarization, LexKernel encodes a declarative 2-bit **`PlacementHint`** directly inside bits `2..3` of `EnclaveTag.flags` (`sizeof(EnclaveTag) == 4 B` unchanged, zero struct growth) via `SYS_LEXELL_SET_ENCLAVE` (1452), `lexkernel.setEnclavePlacement()`, `lexrun --coupling`, or `lex.yaml` (`coupling: auto|packed|spread|reactor` in `LexPlex`):

| Hint (`EnclaveTag.flags` bits `2..3`) | `lex.yaml` / `/proc` Name | Polarization & Core Placement Policy | Ideal Workloads |
|---|---|---|---|
| **`PLACE_AUTO` (`0`)** | `auto` *(default)* | Exact default WLM + Elastic Service Core + topology heuristic | General-purpose / unspecified workloads |
| **`PLACE_PACK_CACHE` (`1`)** | `packed` | **Vertical polarization:** packs threads tightly inside the caller's shared L2 → shared L3 CCD → local NUMA node (filling idle physical cores then SMT siblings inside the local chiplet before ever spilling across a CCD or NUMA boundary) | Stateful, lock-heavy, shared-heap / shared-`CR3` databases & caches |
| **`PLACE_SPREAD_BW` (`2`)** | `spread` | **Horizontal polarization:** fans threads across distinct physical cores (heavy SMT sibling penalty), distinct NUMA nodes, distinct L3 CCDs, and least-loaded L2 clusters, and allows clean `execve` migration off Core 0 | Stateless HTTP/TLS handlers, crypto, AI, video & memory-bandwidth workers |
| **`PLACE_ISOLATE_REACTOR` (`3`)** | `reactor` | **Reactor + worker pool isolation:** strongly protects the caller's event-loop core (and its SMT sibling) plus Service Core 0, offloading spawned blocking workers cleanly onto sibling App Cores | Event-loop reactors + blocking pools (e.g. Python `asyncio` + `ThreadPoolExecutor`, `libuv`, `tokio`) |

All four modes strictly preserve `QOS_BATCH_BG` exclusion from Core 0 (and its SMT sibling), inherit cleanly across `fork()`, `clone()`, and `execve()` (including cross-core `MIGRATE_EXEC` and unmodified OCI containers deployed by `LexPlex` with `coupling:`), and survive `setpriority()` / `ioprio_set()` updates untouched. Inspect live placement policy via `/proc/<pid>/enclave` (`placement=auto|packed|spread|reactor`) and `/proc/<pid>/status` (`Placement:`).

---

## 4. Live Observability & Verified KVM Telemetry (Gates 17A, 24B & Elastic Service Core)

Operators and diagnostics inspect live EEVDF, WLM, Elastic Service Core, and hardware topology state directly through `/proc`:

- **`/proc/<pid>/enclave`**: `qos`, `ceiling` (in a service), `weight`, `base_weight`, `donated`, `slice`, `vruntime`, `vdeadline`, `placement=auto|packed|spread|reactor`
- **`/proc/<pid>/status`**: includes `Enclave:` and `Placement:` summary lines for every task
- **`/proc/lexkernel`**: exports `wlm_*`, `eevdf_picks`, `eevdf_preempts`, `eevdf_vclock`, `eevdf_donations`, `service_core_borrows`, `service_core_reclaims`, `service_core_poll_hits`, `service_core_poll_spins`, and `service_core_poll_misses`
- **`/proc/cores`**: exports per-core `apic=`, `numa=`, `l3=`, `l2=`, `phys=`, `smt=`, and (on hybrid CPUs) `type=P|E`

**Verified live in `test_kvm_e2e.py` and `test_elastic_service_core.py`:**
- **Gate 17A (WLM + EEVDF + IPC Donation):** Verifies Linux `nice`/`ioprio` mapping onto `EnclaveTag`, `/proc/self/enclave` and `/proc/lexkernel` telemetry, EEVDF weighted CPU share enforcement, IPC weight donation across local IPC/servers, and `WLM_SLA_PASS` (`live_pages == 22`).
- **Gate 24B (WLM Saturation P99):** Exercises `QOS_LATENCY_SLA` storage reads under 100% concurrent `QOS_BATCH_BG` disk+CPU saturation, proving the 25% reserved SSD DMA headroom keeps foreground tail latency bounded.
- **Elastic Service Core & SMT Topology Gate (`test_elastic_service_core.py`):** Verified live across **2, 4, and 8 vCPUs + 8 vCPU SMT (`4c/8t`)** — `0` `QOS_BATCH_BG` placements on Core 0 or its SMT sibling, `0` borrows under `N-1` light load, smooth Core-0 borrowing under saturation, **`480–522` zero-IPI adaptive poll hits**, **`122–123` instant reclaims** keeping 40 `ext4` operations at **`2.88–3.18 ms`** even under 100% CPU saturation, and exact SMT physical-core-first placement (`live_pages == 22`, `e2fsck -fn = 0`).
- **Adaptive idle-poll budget:** `serviceCoreIdlePoll` scales its role/device spin budget (base 2400/900/1200/600) from full (`256`) down to `32` (`150`-spin floor) after misses and doubles it back on hits; when total active tasks across cores exceed twice the online CPUs it clamps to at most `300` spins. On a live 2-vCPU miss-heavy workload (300 one-millisecond idle sleeps with an active AP task), adaptive polling cut idle-poll spins from **273,374 to 50,421 (-81.6%)** across the same ~300 misses while preserving the elastic-service poll-hit count and `ext4` latency envelope; `/proc/lexkernel` now reports `service_core_poll_spins` and `service_core_poll_misses`.
- **Declarative `EnclaveTag` `PlacementHint` Gate (`test_enclave_placement.py` + `test_kernel_subsystems.py` Step 40):** Verified on simulated 16-core 2-NUMA / 4-CCD / shared-L2 / SMT topologies and live **2-NUMA `-smp 8`** + **4-vCPU** KVM — proving `PLACE_PACK_CACHE` keeps threads strictly on the caller's NUMA node (`mask=0xe`), `PLACE_SPREAD_BW` spreads evenly across both NUMA nodes (`mask=0x36`, 2+2), and `PLACE_ISOLATE_REACTOR` keeps both the AP reactor core and Service Core 0 uncontended (`mask=0xc`, `live_pages == 22`, `e2fsck -fn = 0`).

---

## 5. Trade-Offs & Boundaries

- **Single-batch peak queue depth:** When *only* a `QOS_BATCH_BG` job is running on an otherwise idle server, capping its per-core queue depth at `24` (instead of `32`) trades a tiny fraction of peak synthetic `QD=32` queue depth on one core so an arriving `QOS_LATENCY_SLA` request never waits behind 32 in-flight bulk writes. (Across multiple cores, 24 slots/core easily saturates modern NVMe bandwidth.)
- **Threads mostly stay where they started:** No core takes work from another. With more than two cores, an overloaded core may hand a waiting thread to an idle one; otherwise elastic borrowing happens at spawn/`execve` granularity and relies on microsecond EEVDF/`MSG_F_URGENT` preemption to reclaim Core 0 whenever an OS service wakes. A team therefore gets CPU only on cores where it has threads.

### Future Multi-Chiplet & Big-Iron Extensions (`16–255` Cores)

Building on the SMT, L2, L3/CCD, and P/E topology table already in `CorePeerTable`, four natural extensions target multi-CCD / multi-socket servers (Ryzen 9 / Threadripper / EPYC / Xeon):

1. **Per-Chiplet / Per-NUMA Elastic Service Cores:** Promote 1 Elastic Service Core per L3 chiplet or NUMA node (local `lexnetd` RSS queue, local NVMe queue, local `LexFsDataCache` shard) so 95%+ of OS service IPC stays inside the local L3 chiplet without crossing Infinity Fabric / UPI.
2. **Chiplet-Scoped `ServiceCtx` Enclaves:** Pack all threads of a service (plus co-located sidecars like `LexDB`) into a single L3 chiplet whenever they fit — keeping shared `CR3` page tables, `TgidFdTable`, futexes, and loopback buffers resident in one L3 while isolating neighboring tenants on separate chiplets.
3. **Receiver-NUMA `SpscRing` Placement:** Allocate each peer `SpscRing` (`ring[src][dst]`) from receiver `dst`'s NUMA/chiplet RAM rather than one contiguous Core-0 block, reducing cross-socket cache coherence traffic on every cross-core message.
4. **Shared-L2 Producer/Consumer Affinity:** Optionally co-locate tightly coupled ping-pong IPC pairs inside one shared L2 cluster while continuing to spread memory-bandwidth-bound threads across distinct L2 clusters.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
python3 lexell/kernel-poc/tests/test_elastic_service_core.py
python3 lexell/kernel-poc/tests/test_enclave_placement.py
```

*Next: [Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O →](zero-lock-io.md)*
