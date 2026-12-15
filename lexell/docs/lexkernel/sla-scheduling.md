# End-to-End WLM SLA Priority & Reserved Hardware Disk Headroom

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Why do production Linux servers routinely autoscale at **50%–60% CPU utilization**? Because Linux `cgroups` and `nice` priorities stop at the user/kernel boundary. Once a background backup, log compaction, or bulk analytics scan submits thousands of dirty 4 KiB pages into the block layer, those background writes fill the NVMe/VirtIO hardware submission queue — forcing an urgent foreground user query to stall behind bulk I/O (**hardware priority inversion**).

Inspired by IBM z/OS Workload Manager (`WLM`), LexKernel propagates an explicit **4-byte `EnclaveTag`** from the application all the way down to **permanently reserved hardware SSD slots**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core tiered WLM run rings, 32 hardware DMA slots with 8 permanently reserved SLA slots, and live KVM saturation latency comparison" src="../charts/lexkernel-wlm-dma-light.svg">
</picture>

---

## 1. The Four WLM Service Classes (`EnclaveTag`)

Every task carries a 4-byte `EnclaveTag` (`qosClass` + relative deadline) inherited automatically across `fork()`, `execve()`, cross-core SPSC messages, `LexRing` submissions, and even **across servers via [LexWire's 16-byte packet header](../lexplex/networking-and-lexwire.md)**:

| Class | Typical Workloads | CPU Run Ring | Hardware Disk Queue Access (32 slots/core) |
|---|---|---|---|
| **`QOS_CRITICAL_SYS`** | `lexfsd`, `lexplex` Raft/lease, Ring-3 NIC drivers | `critRing` (Tier 0) | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_LATENCY_SLA`** | Customer OLTP queries, checkout APIs, auth | `critRing` (Tier 0) | All **32 / 32** DMA slots (incl. 8 reserved headroom slots) |
| **`QOS_INTERACTIVE`** | Standard CLI shells, dev tools, monitoring | `interRing` (Tier 1) | All **32 / 32** DMA slots |
| **`QOS_BATCH_BG`** | Backups, database compaction, bulk ETL, builds | `batchRing` (Tier 2, 32 ms floor) | Capped at **24 / 32** in-flight slots (**25% reserved for SLA**) |

---

## 2. How Hardware Queue Reservation Defeats Tail-Latency Spikes

1. **O(1) Tiered Per-Core Run Rings:** Each core drains `critRing` ahead of `interRing` and `batchRing` in O(1) without red-black tree lock contention, while enforcing a **32 ms starvation guard** so background compaction and garbage collection always make steady forward progress.
2. **25% Permanently Reserved SSD DMA Slots:** Out of 32 hardware VirtIO-Blk / per-core NVMe descriptor slots, `QOS_BATCH_BG` admissions pause whenever `inFlight >= 24`. **Eight hardware DMA slots remain permanently open** so a `QOS_LATENCY_SLA` B+tree read dispatches straight to flash silicon in microseconds — even while background workers saturate the disk at 100%.
3. **Optional Bare-Metal L3 Cache Partitioning (`CAT` / `PQoS`):** On physical x86-64 CPUs advertising Intel RDT / AMD PQoS (`CPUID 0x10`), LexKernel maps `EnclaveTag` classes onto hardware L3 cache ways so bulk batch scans cannot evict hot OLTP working sets.

---

## 3. Measured Proof Under 100% Disk + CPU Saturation (Fixed 3.8 GHz KVM)

Measured head-to-head against Linux 7.3.6 (`O_DIRECT` + `nice(19)` background workers) on identical QEMU/KVM guests at fixed 3.8 GHz (`benchmarks/run_vs_linux.py`, Suite 1 & Gate 17):

| Metric (`64 × 4 KiB` SLA reads under 2 saturating write+CPU workers) | LexKernel (`WLM`) | Linux 7.3.6 (`O_DIRECT` + `nice 19`) | Advantage |
|---|---:|---:|---|
| **Unloaded → Saturated P50 Latency** | **`22 → 25 µs`** | `24 → 27 µs` | Virtually zero P50 degradation (`+3 µs`) |
| **Saturated P99 Tail Latency** | **`56 µs`** | `80 µs` | **30% tighter P99 tail latency** |
| **Concurrent Background Batch Throughput** | **`389` batch ops** | `306` batch ops | **+27% more background work completed** simultaneously |

---

## 4. Trade-Offs & Boundaries

- **Single-batch peak queue depth:** When *only* a `QOS_BATCH_BG` job is running on an otherwise idle server, capping its per-core queue depth at `24` (instead of `32`) trades a tiny fraction of peak synthetic `QD=32` queue depth on one core so an arriving `QOS_LATENCY_SLA` request never waits behind 32 in-flight bulk writes. (Across multiple cores, 24 slots/core easily saturates modern NVMe bandwidth.)

```bash
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py
```

*Next: [Zero-Lock Cores, Zero-Copy Page Grants, Chained I/O & Linux 7.3.6 Benchmarks →](zero-lock-io.md)*
