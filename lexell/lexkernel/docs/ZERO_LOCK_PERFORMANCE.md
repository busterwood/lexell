# Zero-Lock Performance: 255-Core NUMA Islands, EEVDF WLM & `LexRing` I/O

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Modern multi-core CPUs do not struggle with raw compute — they struggle with **cache-line ping-ponging on shared locks**, **polling remote cores across NUMA sockets**, **syscall boundary transitions**, and **priority inversion when batch I/O or lower-priority Ring-3 servers stall urgent work**. LexKernel eliminates all four structurally.

---

## 1. Shared-Nothing NUMA Islands (`MAX_CORES = 255`) & Zero `LOCK` Instructions

Every core (`0..254`) in LexKernel is an autonomous NUMA-aware island:
- Its own strictly disjoint **NUMA-local** `FramePool` physical memory allocator discovered from **ACPI SRAT + CPUID L3/CCD topology**, with locality-aware `CLONE_VM` placement and `/proc/cores` observability
- Its own `CoreLocal` (`45,472 B <= 64 KiB`, `CORE_SCHEMA_V3`), `CorePeerTable` (`21,032 B`), `Tcb` (`2,048 B`), `EevdfEnt` (`32 B`), timers, and `FfdcRing`
- Its own hardware VirtIO/NVMe submission/completion queue + dedicated MSI-X interrupt vector
- Its own 16 KiB stack (and **zero `[kworker]` threads**)

Cross-core communication never takes a spinlock or executes an atomic read-modify-write (`LOCK CMPXCHG`, `LOCK XADD`, or memory-operand `xchg`). Instead, cores exchange 64-byte cache-line-aligned `KernelMsg` packets over adaptive lock-free single-producer single-consumer (`SpscRing`) queues (`256` slots for `<= 64` cores, `64` slots for `65..255` cores) using plain x86-64 TSO loads and stores. Each ring header occupies three isolated 64-byte cache lines: producer `head`/`cachedTail`, consumer `tail`/`cachedHead`, and shared sleep/wake control. The sleep-wake Dekker handshake uses a dedicated per-core `CorePeerTable.wakeSeq` doorbell on its own cache line: an `MWAIT`-parked core arms `MONITOR` on `wakeSeq` and rechecks inbound work before waiting, so a sender wakes it by bumping `wakeSeq` without an APIC IPI; `HLT` sleepers and CPUs without usable `MWAIT` keep the `IPI_WAKE_VECTOR` fallback.

To avoid polling cold rings across 255 cores, each `SpscRing` maintains a `pendingBytePtr` targeting the receiver's 64-byte-aligned **`inboundPending`** summary array (Dekker `mfence` ordered). The receiver scans `inboundPending` **8 bytes at a time via `u64` loads** and visits only peers with pending traffic. TLB shootdown requests set the same summary byte, so the hot scheduler-loop `drainUrgentTlb` check also skips absent work: on 72+ cores it scans the summary words instead of every peer's `tlbReqSeq`; a host generated-kernel benchmark measured **423.8 → 17.4 cycles/call** at 72 cores (-95.9%) and **1,529.7 → 46.4 cycles/call** at 255 cores (-97.0%) for the no-pending path, while <=16-core systems keep the small direct peer scan.

Full-ring backpressure in `pushRingSpin` uses a bounded hardware wait: a 32-iteration `pause` burst, then `MONITORX`/`UMONITOR` arm on the consumer's `tail` line, a space recheck, and a timed C0 slice via AMD `MWAITX` or Intel `WAITPKG` `UMWAIT` when boot CPUID reports them (otherwise pure `PAUSE`). The TSC slice is capped to 10 µs so interrupt-disabled kernel paths still retry bounded; the hardware instructions keep the zero-`LOCK`/GPR-only invariants.

```mermaid
flowchart LR
    subgraph c0["Core 0 Island (NUMA-Local PMM • 16 KiB Stack • 0 Locks)"]
        s0["Core0Local (45,472 B)<br/>EEVDF • PMM • VFS • Net • inboundPending"]
        q0["VirtIO/NVMe Queue 0<br/>MSI-X → Core 0"]
        s0 --- q0
    end

    subgraph c1["Core N Island (up to 255 Cores • 4-word CoreMask)"]
        s1["CoreNLocal<br/>EEVDF • PMM • LexRing • inboundPending"]
        q1["VirtIO/NVMe Queue N<br/>MSI-X → Core N"]
        s1 --- q1
    end

    c0 -->|"Adaptive SPSC Ring (256/64 slots) + pendingBytePtr"| c1
    c1 -->|"Adaptive SPSC Ring (256/64 slots) + pendingBytePtr"| c0

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class s0,s1 cBlue
    class q0,q1 cGreen
    style c0 fill:none,stroke:#0969da,stroke-width:2px
    style c1 fill:none,stroke:#1a7f37,stroke-width:2px
```

Every build (`--emit-obj`, `--emit-c`, and `--profile server`) automatically disassembles `kernel.elf` and fails the build if **even one** `LOCK`, memory-operand `xchg`, or kernel `XMM/YMM/ZMM` instruction appears.

---

## 2. Per-Core EEVDF, IPC Weight Donation & Hardware DMA Headroom

In Linux, background backups or database compactions routinely ruin foreground P99 latency because they fill the block device's submission queue, and microkernel-style user-space servers risk priority inversion when serving high-priority callers.

LexKernel schedules every core with a **lock-free per-core EEVDF scheduler** (Earliest Eligible Virtual Deadline First, pure `u64` integer math, `sizeof(EevdfEnt) == 32 B`) unifying a 4-byte **`EnclaveTag`** (`QOS_CRITICAL_SYS`, `QOS_LATENCY_SLA`, `QOS_INTERACTIVE`, `QOS_BATCH_BG`), standard Linux `setpriority`/`getpriority` (`nice`), and `ioprio_set`/`ioprio_get`:

1. **Weighted Virtual Deadlines & Lag Eligibility:** Higher-priority enclaves receive proportionally larger CPU share and tighter virtual deadlines without cross-core runqueue locks or batch starvation.
2. **IPC Weight & Enclave Donation:** When a high-priority task waits on a Ring-3 server (`LexFs` / Resource Manager exact max-active-donor recomputation) or blocks on a local UNIX/loopback socket or local pipe (bounded-lease donation), the server temporarily inherits the caller's EEVDF weight until the work finishes.
3. **Reserved Hardware DMA Slots:** Out of 32 VirtIO-Blk / NVMe slots per core, `QOS_BATCH_BG` is capped at 24 in-flight slots. **8 hardware DMA slots (25%) stay permanently open** for `LATENCY_SLA` and `INTERACTIVE` requests — defeating I/O priority inversion at the hardware boundary.
4. **Live Observability:** `/proc/<pid>/enclave` (`qos`, `weight`, `base_weight`, `donated`, `slice`, `vruntime`, `vdeadline`), `Enclave:` in `/proc/<pid>/status`, and `/proc/lexkernel` (`wlm_*`, `eevdf_picks`, `eevdf_preempts`, `eevdf_vclock`, `eevdf_donations`).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core WLM scheduling, 32 VirtIO DMA slots with 8 permanently reserved SLA slots, and tail-latency isolation under batch saturation" src="../../docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

---

## 3. Hot-Path Performance Architecture & `LexRing` I/O

- **Ring-3 ELF64 vDSO (`AT_SYSINFO_EHDR`):** Serves `clock_gettime` and `gettimeofday` directly in user space without entering Ring 0.
- **AP-Core `execve` Spreading (`nextExecCore`) & Targeted `CoreMask` TLB Shootdowns:** Spreads newly exec'd processes automatically across AP cores and targets TLB invalidation IPIs strictly to the exact cores in a task's 4-word `CoreMask` (`[4]u64`).
- **Kernel-Managed Cross-Core Zero-Copy `SHARE_RO`:** Maps identical read-only physical frames across cores (`PTE_EXT_RO`, `0` bytes copied) for `lexfsd` cached binaries/shared libraries and deduplicated `LexPlex` containers (`444–636 KiB` incremental RAM per extra `glibc` container).
- **`EPOLLONESHOT`, Multi-`epfd`, `lexfsd` Batching & Standard `sendfile`:** Multi-watcher socket `epoll`, `lexfsd` batched DMA + dentry cache + `REQ_EXECVE BULK_RD`, and Linux `sendfile` for socket transfers (verified in `Gate 17A`).
- **Focused `LexRing` DMA Arenas & CQ IRQ Delivery:** `SYS_LEXELL_SETUP_RINGS (450)` attaches shared SQ/CQ rings and pre-pinned DMA arenas for Ring-3 `LexVFIO` drivers (`LXL_CQE_F_IRQ`) and native [LexDB](../../../LEXDB.md) (`lexdb_disk.lxl`).

---

## 4. Verified Scaling Gates & Unmodified Runtime Performance vs. Linux 7.3.6

- **`Gate 17A` (WLM EEVDF + IPC Donation + `sendfile`):** Verifies `nice`/`ioprio` → `EnclaveTag`, `/proc/self/enclave`, `/proc/lexkernel` (`eevdf_*`), EEVDF weighted CPU shares, IPC weight donation, and `sendfile(tcp_sock, vfs_file)` (`live_pages == 22`).
- **`Gate NUMA` (2-Node QEMU `-numa` KVM):** Verifies ACPI SRAT + CPUID L3/CCD topology, strictly disjoint NUMA-local physical RAM pools, locality-aware `CLONE_VM` placement, and `/proc/cores` (`live_pages == 22`).
- **`Gate SMP72` (72-vCPU Live KVM):** Verifies **72 online cores** (`71` APs) with `MAX_CORES = 255`, 4-word `CoreMask[4]u64`, adaptive `64`-slot SPSC rings (`ring_slots=64`, 192-byte 3-line header), 8-byte `inboundPending` scans, `72` `/proc/cores` lines, cross-core futexes, and targeted TLB shootdowns (`live_pages == 22`).
- **SPSC queue layout microbenchmark:** On a two-thread pinned host run (2M messages, 5-run interleaved medians), moving shared sleep/wake control to its own cache line and using the `wakeSeq` doorbell reduced producer/consumer ping-pong from **172.9 ms to 115.2 ms** with the wake-check active (91 → 60 ns/message, ~33% faster), and from **103.8 ms to 90.0 ms** even with wake checks disabled.
- **Timed ring-backpressure wait:** On a two-thread pinned host benchmark of the generated kernel `SpscRing.pushSpin` (capacity 8, 5-run wall medians and 3-run `perf` medians), the bounded `MONITORX`/`MWAITX` wait reduced waiter cost versus the pure PAUSE fallback:
  * prompt backpressure (100k messages, ~0.8 µs consumer work): wall 81.36 → 81.20 ms, cycles 750M → 702M (-6.5%), instructions 234M → 193M (-17.4%);
  * delayed consumer (20k messages, ~8 µs work before pop): wall 159.16 → 159.15 ms, cycles 1.452B → 805M (-44.6%), instructions 447M → 116M (-74.0%);
  * long-delayed consumer (2k messages, ~79 µs work before pop): wall 158.34 → 158.32 ms, cycles 1.461B → 757M (-48.2%), instructions 438M → 90M (-79.5%).
  Wall throughput stays consumer-limited while the waiting producer burns far fewer cycles and instructions. The 3-line ring/doorbell and live KVM gates used the `wait=0` PAUSE fallback under default KVM CPUID; the timed path is selected automatically when boot CPUID exposes AMD `MWAITX` or Intel `WAITPKG`.
- **Single-peer direct ring monitor:** On the 2-core path (`SLEEP_MWAIT_RING`), the idle core monitors its single inbound ring's `head` directly, so the producer's existing `head` store is the wake event and no `wakeSeq` doorbell bump is made; multi-peer systems keep the central doorbell. In a host wake benchmark of the generated kernel ring (20k single-message wake/consume round trips, CPUs 4/5, 5-run medians), direct ring monitoring reduced wall time **8.66 → 7.39 ms (-14.7%)**, measured wake latency **712.5 → 536.3 cycles (-24.7%)**, user cycles **81.6M → 73.9M (-9.4%)**, instructions **6.74M → 6.35M (-5.8%)**, and `wakeSeq` bumps **20,000 → 0**.
- **Head-to-Head Unmodified Runtimes vs. Linux 7.3.6 (`benchmarks/run_runtimes_vs_linux.py`, fixed 3.8 GHz KVM):** Unmodified **`.NET 10.0.14` Kestrel beats Linux `7.3.6` (`1.15×` faster workload, `1.03×` faster total VM)**, with **OpenJDK 21 LTS** at `1.14×` workload time — see the full 8-runtime table in [`lexell/docs/lexkernel/linux-compatibility.md`](../../docs/lexkernel/linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz).

---

*Next: [Linux Binary Compatibility & Native Execution Tiers →](../../docs/lexkernel/linux-compatibility.md)*
