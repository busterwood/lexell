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
- **64 KiB `GRANT_MODE_SHARE_RO` (100 timed iterations, calibrated `RDTSC`):** **`17 µs` P50 / `26 µs` P99** (**`0` bytes copied**, hardware `SIGSEGV` RO verified) vs. Linux 7.3.6 cross-core `pipe()` on identical KVM hardware at **`16 µs` P50 / `134 µs` P99** (`19.66 MiB` copied) — **5.2× tighter P99 tail latency**.
- **32 KiB `GRANT_MODE_MOVE` (32 timed iterations):** **`17 µs` P50 / `17 µs` P99** (`0` bytes copied, `0` leaked frames) vs. Linux 7.3.6 `pipe()` at **`12 µs` P50 / `71 µs` P99** — **4.2× tighter P99**.
- **Verified Disk → HW `CRC32Q` → TSO4 Zero-Copy TCP (`100 × 4 KiB`):** **`61 µs` P50** (`0` I/O syscalls/req) vs. GCC `-O2` Linux 7.3.6 at **`78 µs` P50** (`3` syscalls/req) — **22% faster P50**.
- **WLM Saturation (`64 × 4 KiB` reads under 2 saturating write+CPU workers):** **`39 → 40 µs` P50 (+1 µs)** and **`87 µs` saturated P99** vs. Linux 7.3.6 `O_DIRECT` + `nice(19)` at **`93 µs` saturated P99**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart comparing LexKernel vs Linux 7.3.6 across cross-core IPC, verified disk-to-TCP serving, and WLM saturation" src="../../docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

---

*Next: [Linux Binary Compatibility & Native Lexell Applications →](LINUX_COMPAT_AND_APPS.md)*
