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
- **64 KiB `GRANT_MODE_SHARE_RO` (100 timed iterations, calibrated `RDTSC`):** **`4 µs` P50 / `13 µs` P99** (**`0` bytes copied**, hardware `SIGSEGV` RO verified) vs. Linux 7.3.6 cross-core `pipe()` on identical KVM hardware at **`16 µs` P50 / `144 µs` P99** (`19.66 MiB` copied) — **4.0× faster P50** and **11.1× tighter P99 tail latency**.
- **32 KiB `GRANT_MODE_MOVE` (32 timed iterations):** **`4 µs` P50 / `6 µs` P99** (`0` bytes copied, `0` leaked frames) vs. Linux 7.3.6 `pipe()` at **`12 µs` P50 / `76 µs` P99** — **12.7× tighter P99**.
- **Verified Disk → HW `CRC32Q` → TSO4 Zero-Copy TCP (`100 × 4 KiB`):** **`45 µs` P50** (`0` I/O syscalls/req, host TCP RTT **`77 µs` P50**) vs. GCC `-O2` Linux 7.3.6 at **`90 µs` P50** (`3` syscalls/req, host TCP RTT **`156 µs` P50**) — **2.0× faster P50**.
- **WLM Saturation (`64 × 4 KiB` reads under 2 saturating write+CPU workers):** **`22 → 27 µs` P50** and **`50 µs` saturated P99** (`343` batch ops) vs. Linux 7.3.6 `O_DIRECT` + `nice(19)` at **`24 → 27 µs` P50** and **`59 µs` saturated P99** (`293` batch ops).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 across cross-core IPC, verified disk-to-TCP serving, and WLM saturation" src="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

---

## 5. Wave 1 Benchmarks (Post-PM1): Syscalls, Multi-Core SMP Scaling & Ring-3 `ext4`

Measured at **fixed 3.8 GHz (`cpu-boost off`)** using identical static `musl-gcc -static -O2` binaries on both LexKernel and Linux 7.3.6 (QEMU 11.1.3 KVM, median of 3 runs via `benchmarks/run_vs_linux.py`):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-wave1-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-wave1-light.svg">
  <img alt="Wave 1 post-PM1 head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 across raw getpid syscalls, pipe ping-pong context switches, 4 KiB mmap+fault+munmap, 2-to-4 vCPU SMP scaling with IPI_WAKE_VECTOR, and persistent Ring-3 ext4 durability" src="../../docs/charts/lexkernel-bench-wave1-light.svg">
</picture>

| Suite | Workload | LexKernel | Linux 7.3.6 | Notes |
|---|---|---:|---:|---|
| **4A. Raw Syscall** | 50,000 × `SYS_getpid` (avg / P50 / P99) | 1,030 / 1,021 / 1,031 ns | **347 / 341 / 441 ns** | Post-PM1 per-exit `IA32_TSC_DEADLINE` MSR write adds ~960 ns (was 68 ns) |
| **4B. Context Switch** | `fork()` + 2 pipes, 1,000 round-trips (P50 / P99) | 6.05 / 13 µs (`6 / 13 µs`) | 5.78 / 11 µs (`6 / 11 µs`) | 1,000 round-trips (2,000 switches) |
| **4C. VM Fault Cycle** | 500 × `mmap(4K)` + page fault + `munmap` (P50 / P99) | **2.66 / 4 µs** (`3 / 4 µs`) | 4.70 / 11 µs (`5 / 11 µs`) | **1.8× faster P50 / 2.8× tighter P99** zero-lock page mapping |
| **5. SMP Scaling (2 vCPU)** | 2 threads × 200 × (`mmap(16K)`+4 faults+`munmap`+50 `getpid`) | 57 / 66 µs (**17,922/s**) | 33 / 53 µs (56,831/s) | Post-PM1 `IPI_WAKE_VECTOR (0x21)` TLB shootdown |
| **5. SMP Scaling (4 vCPU)** | 4 threads × 200 × (`mmap(16K)`+4 faults+`munmap`+50 `getpid`) | **53 / 76 µs** (**34,644/s**, **1.93×**) | 59 / 115 µs (63,146/s, 1.11×) | **8.8× faster** vs. pre-PM1 (`3,936/s`); **1.5× tighter P99** than Linux `mmap_lock` |
| **6A. `ext4` 4K + `fsync`** | 32 × create + 4 KiB write + `fsync` + close (P50 / P99) | 22,193 / 31,508 µs | **1,636 / 5,183 µs** | Ring-3 `lexfsd` isolation vs. Ring-0 `ext4` |
| **6B. `ext4` 1 MiB Seq** | 1 MiB sequential write+`fsync` / 1 MiB read | 524.55 ms / 8.30 ms | **2.60 ms / 0.46 ms** | `e2fsck -fn` passes (exit 0) on all LexKernel runs |
| **6C. `ext4` Metadata** | 32 × `stat` + `unlink` (P50 / P99) | 13,790 / 22,952 µs | **12 / 38 µs** | Uncached 60 KiB SHM RPC vs. Linux dcache |

Two clear architectural insights emerge from Wave 1 (post-PM1):
- **PM1 `IPI_WAKE_VECTOR` (`0x21`) unlocked 8.8× faster 4-vCPU SMP scaling:** Replacing the 1 ms APIC timer-poll TLB shootdown wait with a dedicated APIC IPI vector cut 4-vCPU iteration P99 by **13.2×** (`1,005 → 76 µs`, beating Linux 7.3.6's `115 µs` P99) and pushed throughput from `3,936/s` to **`34,644/s`** (`1.93×` scaling from 2 → 4 vCPUs vs. Linux `1.11×` on `mmap_lock`). Meanwhile, programming `IA32_TSC_DEADLINE` on every syscall exit explains the `SYS_getpid` increase (`68 → 1,030 ns`), which can be narrowed to context switches only.
- **Ring-3 `lexfsd` (`ext4` + JBD2 + `metadata_csum`) proves crash-safe fault isolation** (`e2fsck -fn` exit 0, zero `ext4` lines in Ring 0) at an honest IPC/writeback cost (`~22 ms` per `4K+fsync`, `524.55 ms` per `1 MiB` sync write) compared to Linux's in-kernel page-cached `ext4`. Batching SHM requests and adding a writeback cache inside `lexfsd` is straightforward future work.

---

## 6. Wave 2 Benchmarks: `LexDB` CRC32C OLTP & Real Userland Apps (`BusyBox` & `httpd`)

Measured at **fixed 3.8 GHz (`cpu-boost off`)** on identical QEMU 11.1.3 KVM guests (median of 3 runs via `benchmarks/run_vs_linux.py`):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-wave2-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-wave2-light.svg">
  <img alt="Wave 2 head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 on Suite 7 LexDB CRC32C page-store OLTP + concurrent compaction and Suite 8 real lexell/busybox pipeline + httpd.lxl HTTP/1.1 serving" src="../../docs/charts/lexkernel-bench-wave2-light.svg">
</picture>

| Suite | Workload | LexKernel | Linux 7.3.6 | Notes |
|---|---|---:|---:|---|
| **7A. `LexDB` OLTP Lookup** | 500 × 4 KiB B+tree lookup + HW `crc32q` under compaction | **35,116 QPS** (`27 / 48 / 62 µs` P50/P99/max) | 38,201 QPS (`26 / 36 / 59 µs`) | **0 I/O syscalls/query** (`38` bg pages) vs. `O_DIRECT` (`975` bg pages) |
| **7B. `LexDB` 4-Page Scan** | 100 × 16 KiB range scan + 4× HW `crc32q` verification | **88 / 112 µs** (P50 / P99) | 103 / 116 µs (P50 / P99) | **15% faster P50** via batched `BLK_READ_4K → VERIFY_CRC32C` SQEs |
| **8A. `BusyBox` Pipeline** | 20 × `/bin/sh -c "cat /data.txt \| grep needle \| wc -l"` | 32.41 / 34.09 ms (P50 / P99) | **3.13 / 3.33 ms** (P50 / P99) | Identical `lexell/busybox`: eager ELF/`.so` loading vs. Linux page cache |
| **8B. Real `httpd.lxl`** | 50 × 4 KiB HTTP/1.1 GET over live VirtIO-Net TCP | 90 / 134 µs (**10,453 req/s**) | **61 / 123 µs** (14,941 req/s) | Identical `lexell/cmd/httpd.lxl` binary (**70% of Linux throughput**) |

---

*Next: [Linux Binary Compatibility & Native Lexell Applications →](LINUX_COMPAT_AND_APPS.md)*
