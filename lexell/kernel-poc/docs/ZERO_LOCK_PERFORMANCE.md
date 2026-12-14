# Zero-Lock Performance: Shared-Nothing Cores, WLM Enclaves, Channel Programs & Page Grants

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Modern multi-core CPUs do not struggle with raw compute — they struggle with **cache-line ping-ponging on shared locks**, **syscall boundary transitions**, and **priority inversion when batch I/O floods hardware queues**. LexKernel eliminates all three structurally.

---

## 1. Shared-Nothing Cores & Zero `LOCK` Instructions

Every core in LexKernel is an autonomous island:
- Its own `FramePool` physical memory allocator
- Its own `CoreLocal` scheduler, TCB array, timers, and `FfdcRing`
- Its own hardware VirtIO/NVMe submission/completion queue + dedicated MSI-X interrupt vector
- Its own 16 KiB stack (and **zero `[kworker]` threads**)

Cross-core communication never takes a spinlock or executes an atomic read-modify-write (`LOCK CMPXCHG` / `LOCK XADD`). Instead, cores exchange 64-byte cache-line-aligned `KernelMsg` packets over single-producer single-consumer (`SpscRing`) queues using plain x86-64 TSO loads and stores.

```mermaid
flowchart LR
    subgraph c0["Core 0 Island (16 KiB Stack • 0 Locks)"]
        s0["Core0Local<br/>WLM Rings • PMM • VFS • Net"]
        q0["VirtIO/NVMe Queue 0<br/>MSI-X → Core 0"]
        s0 --- q0
    end

    subgraph c1["Core 1 Island (16 KiB Stack • 0 Locks)"]
        s1["Core1Local<br/>WLM Rings • PMM • LexRing"]
        q1["VirtIO/NVMe Queue 1<br/>MSI-X → Core 1"]
        s1 --- q1
    end

    c0 -->|"Ring0To1 (64 B SPSC, plain MOV)"| c1
    c1 -->|"Ring1To0 (64 B SPSC, plain MOV)"| c0

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class s0,s1 cBlue
    class q0,q1 cGreen
    style c0 fill:none,stroke:#0969da,stroke-width:2px
    style c1 fill:none,stroke:#1a7f37,stroke-width:2px
```

Every build automatically disassembles `kernel.elf` and fails the build if **even one** `LOCK` instruction or kernel `XMM/YMM/ZMM` instruction appears.

---

## 2. End-to-End WLM Enclaves & Hardware DMA Headroom

In Linux, background backups or database compactions routinely ruin foreground P99 latency because they fill the block device's submission queue.

LexKernel tags every unit of work with a 4-byte **`EnclaveTag`** (`QOS_CRITICAL_SYS`, `QOS_LATENCY_SLA`, `QOS_INTERACTIVE`, `QOS_BATCH_BG` + relative deadline) that travels automatically across `fork`, `execve`, inter-core SPSC rings, native submission rings, and disk DMA:

1. **Tiered Per-Core Run Rings:** `critRing` (`CRITICAL_SYS` + `LATENCY_SLA`) always preempts `interRing` (`INTERACTIVE`), which always runs ahead of `batchRing` (`BATCH_BG`), with a 32 ms starvation floor so batch jobs still finish cleanly.
2. **Reserved Hardware DMA Slots:** Out of 32 VirtIO-Blk slots per core, `QOS_BATCH_BG` is capped at 24 in-flight slots. **8 hardware DMA slots stay permanently open** for `LATENCY_SLA` and `INTERACTIVE` requests — defeating I/O priority inversion at the hardware boundary.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core tiered WLM run rings, 32 VirtIO DMA slots with 8 permanently reserved SLA slots, and live KVM Gate 24B latency benchmark comparing unloaded vs 100% batch saturation" src="../../docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

---

## 3. Chained Channel Programs (`SQE_F_IO_LINK`)

Native Lexell applications attach a shared-memory submission/completion ring and a 2 MiB pre-pinned physical DMA arena once (`SYS_LEXELL_SETUP_RINGS = 450`), then run I/O with **zero syscalls under load**.

With `SQE_F_IO_LINK`, applications submit multi-step pipelines as a single declarative chain:
1. **`LXL_OP_BLK_READ_4K`** (`IO_LINK`) — DMA a 4 KiB block straight from NVMe/VirtIO into the pinned arena.
2. **`LXL_OP_VERIFY_CRC32C`** (`IO_LINK`) — verify the block's Castagnoli CRC32C checksum directly inside Core N's MSI-X IRQ handler using pure GPR instructions (0 XMM registers). If bit-rot is detected, **abort the rest of the chain immediately with `-EBADMSG (-74)`**.
3. **`LXL_OP_PIPE_WRITE` / `LXL_OP_GRANT_PAGES` / `LXL_OP_NET_SEND`** — forward only verified data onward, emitting **one single completion entry** back to user space.

Verified live on KVM (**Gate 17B**): 10 valid 3-SQE chains streamed 40,960 verified bytes across cores with `io_syscalls=0`, while an injected corrupt block aborted at step 2 with `-74` and delivered **0 corrupt bytes**.

---

## 4. Zero-Copy Arena Page Transfer IPC (`LXL_OP_GRANT_PAGES`)

Moving 64 KiB–2 MiB buffers between processes on Linux typically copies bytes into kernel pipes or sockets and back out again. LexKernel adds AS/400-style capability page transfer:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-grant-ipc-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-grant-ipc-light.svg">
  <img alt="Zero-copy arena page transfer IPC diagram showing Core 1 producer passing a 64-byte Ring1To0 descriptor so Core 0 maps the exact same physical RAM frames with hardware RO or RW protection" src="../../docs/charts/lexkernel-grant-ipc-light.svg">
</picture>

- **`GRANT_MODE_SHARE_RO`:** Core 1 flips the sender's arena PTEs to read-only, sends the physical frame descriptor across `Ring1To0`, and Core 0 maps those **exact same physical RAM pages** read-only into the receiver's address space (`0x6100_0000_0000`). Writing from the receiver triggers hardware `#PF` (`SIGSEGV`); zero bytes are copied.
- **`GRANT_MODE_MOVE`:** Core 1 detaches the pages from the sender and grants exclusive read-write ownership to the receiver, returning frames cleanly to the originating core's pool on release.

Verified live on KVM (**Gates 18 & 30**, fixed **3.8 GHz `cpu-boost off`**, median of 3 runs via `benchmarks/run_vs_linux.py`):
- **64 KiB `GRANT_MODE_SHARE_RO` (100 timed iterations, calibrated `RDTSC`):** **`3 µs` P50 / `38 µs` P99** (**`0` bytes copied**, hardware `SIGSEGV` RO verified) vs. Linux 7.3.6 cross-core `pipe()` on identical KVM hardware at **`16 µs` P50 / `140 µs` P99** (`19.66 MiB` copied) — **5.3× faster P50** and **3.7× tighter P99 tail latency**.
- **32 KiB `GRANT_MODE_MOVE` (32 timed iterations):** **`3 µs` P50 / `12 µs` P99** (`0` bytes copied, `0` leaked frames) vs. Linux 7.3.6 `pipe()` at **`12 µs` P50 / `73 µs` P99** — **4.0× faster P50 / 6.1× tighter P99**.
- **Verified Disk → HW `CRC32Q` → TSO4 Zero-Copy TCP (`100 × 4 KiB`):** **`44 µs` P50** (`0` I/O syscalls/req, host TCP RTT **`77 µs` P50**) vs. GCC `-O2` Linux 7.3.6 at **`84 µs` P50** (`3` syscalls/req, host TCP RTT **`134 µs` P50**) — **1.9× faster P50**.
- **WLM Saturation (`64 × 4 KiB` reads under 2 saturating write+CPU workers):** **`22 → 25 µs` P50** and **`56 µs` saturated P99** (`389` batch ops) vs. Linux 7.3.6 `O_DIRECT` + `nice(19)` at **`24 → 27 µs` P50** and **`80 µs` saturated P99** (`306` batch ops).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 across cross-core IPC, verified disk-to-TCP serving, and WLM saturation" src="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

---

## 5. Wave 1 Benchmarks (Milestone P5): Syscalls, Multi-Core SMP Scaling & Ring-3 `ext4`

Measured at **fixed 3.8 GHz (`cpu-boost off`)** using identical static `musl-gcc -static -O2` binaries on both LexKernel and Linux 7.3.6 (QEMU 11.1.3 KVM, median of 3 runs via `benchmarks/run_vs_linux.py`):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-wave1-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-wave1-light.svg">
  <img alt="Wave 1 head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 across raw getpid syscalls, pipe ping-pong context switches, 4 KiB mmap+fault+munmap, 2-to-4 vCPU SMP scaling with symmetric 0x21 TLB shootdowns, and persistent Ring-3 ext4 durability" src="../../docs/charts/lexkernel-bench-wave1-light.svg">
</picture>

| Suite | Workload | LexKernel | Linux 7.3.6 | Notes |
|---|---|---:|---:|---|
| **4A. Raw Syscall** | 50,000 × `SYS_getpid` (avg / P50 / P99) | **82 / 80 / 80 ns** | 352 / 352 / 352 ns | **4.3× faster** (`armedDeadlineTsc` skips redundant `wrmsr`) |
| **4B. Context Switch** | `fork()` + 2 pipes, 1,000 round-trips (P50 / P99) | **1.70 / 2 µs** (`2 / 2 µs`) | 5.76 / 12 µs (`6 / 12 µs`) | **3.4× faster P50 / 6.0× tighter P99** |
| **4C. VM Fault Cycle** | 500 × `mmap(4K)` + page fault + `munmap` (P50 / P99) | **541 ns / 1 µs** (`1 / 1 µs`) | 4,518 ns / 10 µs (`5 / 10 µs`) | **8.4× faster P50 / 10× tighter P99** zero-lock page mapping |
| **5. SMP Scaling (2 vCPU)** | 2 threads × 200 × (`mmap(16K)`+4 faults+`munmap`+50 `getpid`) | **10 / 38 µs** (**150,835/s**) | 33 / 51 µs (57,673/s) | **2.6× faster** than Linux; symmetric `0x21` TLB shootdown |
| **5. SMP Scaling (4 vCPU)** | 4 threads × 200 × (`mmap(16K)`+4 faults+`munmap`+50 `getpid`) | **15 / 34 µs** (**228,469/s**) | 61 / 113 µs (63,845/s) | **3.6× faster** throughput & **3.3× tighter P99** vs. Linux `mmap_lock` |
| **6A. `ext4` 4K + `fsync`** | 32 × create + 4 KiB write + `fsync` + close (P50 / P99) | **1,563 / 2,694 µs** | 1,640 / 2,363 µs | **Beats Linux** (`3.8×` faster vs. pre-P5 `5,986 µs`) via deferred JBD2 |
| **6B. `ext4` 1 MiB Seq** | 1 MiB sequential write+`fsync` / 1 MiB read | 5.88 ms / **0.16 ms** | **2.44 ms** / 0.40 ms | **2.5× faster read than Linux**; **10.9× faster write** vs. pre-P5; `e2fsck -fn` OK |
| **6C. `ext4` Metadata** | 32 × `stat` + `unlink` (P50 / P99) | **8 / 31 µs** | 12 / 34 µs | **Beats Linux** (**397× faster** vs. pre-P5 `3,175 µs`) |

Two clear architectural breakthroughs emerge from Milestones F2 + P5:
- **`armedDeadlineTsc` + Symmetric Vector `0x21` TLB Shootdowns:** Skipping redundant `IA32_TSC_DEADLINE` MSR writes while the 1 ms preemption quantum is already armed keeps `SYS_getpid` at **`82 ns`** (**4.3× Linux**), `pipe()` ping-pong at **`1.70 µs`** (**3.4× Linux**), and `mmap`+fault+`munmap` at **`541 ns`** (**8.4× Linux**). Paired with symmetric per-core lock-free TLB shootdowns, 4-vCPU SMP scaling reaches **`228,469 iter/s`** (**3.6× Linux**).
- **Ring-3 `lexfsd` 16 MiB Clock-LRU + Deferred Group JBD2 Commits + 256 KiB Coalesced VirtIO-Blk:** Keeping dirty blocks in `lexfsd`'s bounded 16 MiB Clock-LRU cache across mutations and coalescing JBD2 commits on `fsync()`/`OP_SYNC` makes our **100% user-space `ext4` beat in-kernel Linux `ext4`** on `4K+fsync` (`1,563` vs `1,640 µs`), `1 MiB` sequential read (`0.16` vs `0.40 ms` — **2.5× faster**), and `stat+unlink` (`8` vs `12 µs` — **397× faster** than pre-P5), while cutting `1 MiB` write+`fsync` **10.9×** (`64.31 → 5.88 ms`) with `e2fsck -fn` exit `0` on every run.

---

## 6. Wave 2 Benchmarks (Milestone P5): `LexDB` CRC32C OLTP & Real Userland Apps (`BusyBox` & `httpd`)

Measured at **fixed 3.8 GHz (`cpu-boost off`)** on identical QEMU 11.1.3 KVM guests (median of 3 runs via `benchmarks/run_vs_linux.py`):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-wave2-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-wave2-light.svg">
  <img alt="Wave 2 head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 on Suite 7 LexDB CRC32C page-store OLTP + concurrent compaction and Suite 8 real lexell/busybox pipeline + httpd.lxl HTTP/1.1 serving" src="../../docs/charts/lexkernel-bench-wave2-light.svg">
</picture>

| Suite | Workload | LexKernel | Linux 7.3.6 | Notes |
|---|---|---:|---:|---|
| **7A. `LexDB` OLTP Lookup** | 500 × 4 KiB B+tree lookup + HW `crc32q` under compaction | 32,667 QPS (`27 / 58 / 91 µs` P50/P99/max) | **37,063 QPS** (`27 / 35 / 73 µs`) | **0 I/O syscalls/query** (`38` bg pages) vs. `O_DIRECT` (`969` bg pages) |
| **7B. `LexDB` 4-Page Scan** | 100 × 16 KiB range scan + 4× HW `crc32q` verification | **92 / 130 µs** (P50 / P99) | 104 / 125 µs (P50 / P99) | **12% faster P50** via batched `BLK_READ_4K → VERIFY_CRC32C` SQEs |
| **8A. `BusyBox` Pipeline** | 20 × `/bin/sh -c "cat /data.txt \| grep needle \| wc -l"` | 4.10 / 4.17 ms (P50 / P99) | **3.11 / 3.38 ms** (P50 / P99) | **7.9× speedup** vs. pre-P5 (`32.23 ms`) via shared RO ELF cache |
| **8B. Real `httpd.lxl`** | 50 × 4 KiB HTTP/1.1 GET over live VirtIO-Net TCP | 85 / 127 µs (10,924 req/s) | **60 / 107 µs** (16,041 req/s) | Identical `lexell/cmd/httpd.lxl` binary (**68% of Linux throughput**) |

---

*Next: [Linux Binary Compatibility & Native Lexell Applications →](LINUX_COMPAT_AND_APPS.md)*
