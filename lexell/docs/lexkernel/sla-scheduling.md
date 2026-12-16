# End-to-End WLM EEVDF Scheduling, IPC Weight Donation & Reserved SSD Headroom

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Why do production Linux servers routinely autoscale at **50%–60% CPU utilization**? Because Linux `cgroups` and `nice` priorities stop at the user/kernel boundary. Once a background backup, log compaction, or bulk analytics scan submits thousands of dirty 4 KiB pages into the block layer, those background writes fill the NVMe/VirtIO hardware submission queue — forcing an urgent foreground user query to stall behind bulk I/O (**hardware priority inversion**). Likewise, in microkernel-style systems with user-space filesystems and drivers, a high-priority request can stall if the Ring-3 server handling it runs at a lower priority (**IPC priority inversion**).

Inspired by IBM z/OS Workload Manager (`WLM`), LexKernel combines a **lock-free per-core EEVDF scheduler**, **IPC weight donation** for Ring-3 servers, and **permanently reserved hardware SSD slots** driven by a unified 4-byte `EnclaveTag`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core tiered WLM run rings, 32 hardware DMA slots with 8 permanently reserved SLA slots, and live KVM saturation latency comparison" src="../charts/lexkernel-wlm-dma-light.svg">
</picture>

---

## 1. Per-Core Lock-Free EEVDF & WLM Service Classes (`EnclaveTag`)

Every task carries a 4-byte `EnclaveTag` (`qosClass` + relative deadline) and a compact **`32 B` `EevdfEnt` sidecar** (`sizeof(EevdfEnt) == 32 B`), inherited automatically across `fork()`, `execve()`, cross-core SPSC messages, `LexRing` submissions, and **across servers via [LexWire's 16-byte packet header](../lexplex/networking-and-lexwire.md)**. Standard Linux `setpriority`/`getpriority` (`nice`) and `ioprio_set`/`ioprio_get` map cleanly into the same `EnclaveTag` weights and deadlines so unmodified Linux software participates automatically:

| Class | Typical Workloads | EEVDF CPU Scheduling | Hardware Disk Queue Access (32 slots/core) |
|---|---|---|---|
| **`QOS_CRITICAL_SYS`** | `lexfsd`, `lexplex` Raft/lease, Ring-3 NIC/USB drivers | Highest weight & tightest virtual deadline | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_LATENCY_SLA`** | Customer OLTP queries, checkout APIs, auth | High weight + short virtual slice/deadline | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_INTERACTIVE`** | Standard CLI shells, dev tools, monitoring | Baseline EEVDF weight (`nice` adjusted) | All **32 / 32** DMA slots |
| **`QOS_BATCH_BG`** | Backups, database compaction, bulk ETL, builds | Lower EEVDF weight (starvation-free lag eligibility) | Capped at **24 / 32** in-flight slots (**25% reserved for SLA**) |

---

## 2. Lock-Free EEVDF, IPC Weight Donation & Reserved Hardware Headroom

1. **Lock-Free Per-Core EEVDF (Pure `u64` Integer Math):** Each core schedules its own runnable tasks with Earliest Eligible Virtual Deadline First (`EEVDF`) using pure `u64` integer arithmetic (`0` floating-point/SIMD registers, `0` cross-core runqueue locks). Higher-weight SLA tasks receive proportionally larger CPU shares and tighter virtual deadlines while lag-based eligibility prevents background starvation.
2. **IPC Weight & Enclave Donation (No Ring-3 Priority Inversion):** When a high-priority client blocks waiting on a Ring-3 server, LexKernel temporarily elevates the server's effective EEVDF weight:
   - **`LexFs` & Ring-3 Resource Manager servers (`lexfsd`, `xhci_drv`, `/dev/*`):** Exact max-active-donor recomputation across all in-flight requests so a `QOS_LATENCY_SLA` read immediately boosts the server and drops back cleanly the instant the request completes.
   - **Local UNIX/loopback sockets & local pipes:** Bounded-lease weight donation transfers the blocked caller's priority to the peer reader/writer without risking permanent elevation.
3. **25% Permanently Reserved SSD DMA Slots:** Out of 32 hardware VirtIO-Blk / per-core NVMe descriptor slots, `QOS_BATCH_BG` admissions pause whenever `inFlight >= 24`. **Eight hardware DMA slots remain permanently open** so a `QOS_LATENCY_SLA` B+tree read dispatches straight to flash silicon in microseconds — even while background workers saturate the disk at 100%.
4. **Optional Bare-Metal L3 Cache Partitioning (`CAT` / `PQoS`):** On physical x86-64 CPUs advertising Intel RDT / AMD PQoS (`CPUID 0x10`), LexKernel maps `EnclaveTag` classes onto hardware L3 cache ways so bulk batch scans cannot evict hot OLTP working sets.

---

## 3. Live Observability & Verified KVM Telemetry (Gates 17A & 24B)

Operators and diagnostics inspect live EEVDF and WLM state directly through `/proc`:

- **`/proc/<pid>/enclave`**: `qos`, `weight`, `base_weight`, `donated`, `slice`, `vruntime`, `vdeadline`
- **`/proc/<pid>/status`**: includes the `Enclave:` summary line for every task
- **`/proc/lexkernel`**: exports `wlm_*`, `eevdf_picks`, `eevdf_preempts`, `eevdf_vclock`, and `eevdf_donations`

**Verified live in `test_kvm_e2e.py`:**
- **Gate 17A (WLM + EEVDF + IPC Donation):** Verifies Linux `nice`/`ioprio` mapping onto `EnclaveTag`, `/proc/self/enclave` and `/proc/lexkernel` telemetry, EEVDF weighted CPU share enforcement, IPC weight donation across local IPC/servers, and `WLM_SLA_PASS` (`live_pages == 22`).
- **Gate 24B (WLM Saturation P99):** Exercises `QOS_LATENCY_SLA` storage reads under 100% concurrent `QOS_BATCH_BG` disk+CPU saturation, proving the 25% reserved SSD DMA headroom keeps foreground tail latency bounded.

---

## 4. Trade-Offs & Boundaries

- **Single-batch peak queue depth:** When *only* a `QOS_BATCH_BG` job is running on an otherwise idle server, capping its per-core queue depth at `24` (instead of `32`) trades a tiny fraction of peak synthetic `QD=32` queue depth on one core so an arriving `QOS_LATENCY_SLA` request never waits behind 32 in-flight bulk writes. (Across multiple cores, 24 slots/core easily saturates modern NVMe bandwidth.)

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
```

*Next: [Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O →](zero-lock-io.md)*
