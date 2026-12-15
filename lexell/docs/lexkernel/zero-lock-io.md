# Zero-Lock Cores, Zero-Copy Page Grants, Chained I/O & Linux 7.3.6 Benchmarks

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Modern multi-core servers rarely bottleneck on raw arithmetic — they bottleneck on **cache-line ping-ponging across shared kernel spinlocks** (such as Linux's `mmap_lock`, dentry locks, and socket locks), **user/kernel syscall transitions**, and **redundant `memcpy()` buffer copies**.

LexKernel removes all three structurally: **every build disassembles `kernel.elf` and fails if even a single atomic `LOCK` instruction exists in the kernel binary.**

---

## 1. Shared-Nothing Per-Core Islands (`MAX_CORES = 64`)

Every CPU core (`0..63`) owns private, lock-free resources:
- Its own `Order-9` Buddy physical frame pool (`4 KiB` frames up to `2 MiB` `MAP_HUGETLB` HugePages)
- Its own `CoreLocal` (`45 KiB`) + boot-carved `Tcb` (`256`/core), `TcpSocket` (`512`/core = `32,768`/blade), and `VfsNode` (`480`/core) slabs
- Its own dedicated NVMe / VirtIO hardware submission & completion queue + core-pinned MSI-X interrupt vector
- Its own `16 KiB` execution stack (**zero `[kworker]` threads**)

When Core A needs to coordinate with Core B, it writes a 64-byte cache-line-aligned `KernelMsg` into a lock-free single-producer single-consumer (`SpscRing`) queue using plain x86-64 TSO loads and stores (`MOV`, `0` atomic `LOCK` bus stalls).

---

## 2. Zero-Copy Page Grants (`LXL_OP_GRANT_PAGES`) & Chained I/O (`SQE_F_IO_LINK`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-grant-ipc-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-grant-ipc-light.svg">
  <img alt="Zero-copy arena page transfer IPC showing Core 1 producer passing a 64-byte descriptor so Core 0 maps the exact same physical RAM frames with hardware RO or RW protection" src="../charts/lexkernel-grant-ipc-light.svg">
</picture>

- **Zero-Copy Page Transfer (`SHARE_RO` & `MOVE`):** Instead of copying 64 KiB buffers into a kernel pipe and back out, `GRANT_MODE_SHARE_RO` flips the sender's PTEs read-only and maps those **exact physical RAM frames** read-only into the receiver across cores (`0` bytes copied; **`3 µs` P50 vs. `16 µs` on Linux `pipe()` — 5.3× faster**). `GRANT_MODE_MOVE` transfers exclusive read-write ownership (`6.1×` tighter P99 than Linux).
- **Zero-Syscall `LexRing` & Chained Channel Programs:** Native apps like [LexDB](../../../LEXDB.md) attach shared SQ/CQ rings and a pre-pinned 2 MiB DMA arena once (`SYS_LEXELL_SETUP_RINGS`), then execute linked multi-step chains (`BLK_READ_4K → HW CRC32Q Integrity Check → TSO4 Zero-Copy TCP Send`) end-to-end inside Ring 0 with **`0` I/O syscalls per request** — immediately aborting with `-EBADMSG (-74)` and sending `0` corrupt bytes if disk bit-rot is detected.

---

## 3. Head-to-Head KVM Benchmarks vs. Linux 7.3.6 (Fixed 3.8 GHz)

All 8 benchmark suites run on identical QEMU 11.1.3 / KVM virtual machines at **fixed 3.8 GHz (`cpu-boost off`)**, median of 3 runs via [`run_vs_linux.py`](../../kernel-poc/benchmarks/run_vs_linux.py) (Suites 4–6 run the **exact same static `musl-gcc -O2` ELF binary** on both kernels):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-bench-wave1-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-bench-wave1-light.svg">
  <img alt="Wave 1 head-to-head KVM benchmarks comparing LexKernel vs Linux 7.3.6 on syscalls, pipe ping-pong, mmap/munmap, 4-core SMP scaling, and user-space ext4" src="../charts/lexkernel-bench-wave1-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-bench-wave2-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-bench-wave2-light.svg">
  <img alt="Wave 2 head-to-head KVM benchmarks comparing LexKernel vs Linux 7.3.6 on LexDB CRC32C OLTP under compaction, BusyBox pipelines, and live HTTP/1.1 serving" src="../charts/lexkernel-bench-wave2-light.svg">
</picture>

| Suite & Workload | LexKernel | Linux 7.3.6 | Comparison |
|---|---:|---:|---|
| **Cross-Core 64 KiB IPC (`SHARE_RO` vs `pipe`)** | **`3 µs` P50 / `38 µs` P99** | `16 µs` P50 / `140 µs` P99 | **5.3× faster P50, 3.7× tighter P99** (`0` bytes copied) |
| **Verified Disk → `CRC32Q` → TCP (`100 × 4K`)** | **`44 µs` P50** (`77 µs` RTT) | `84 µs` P50 (`134 µs` RTT) | **1.9× faster P50** (`0` vs `3` syscalls/req) |
| **4A. Raw Syscall (`50,000 × getpid`)** | **`81 ns` avg / `80 ns` P99** | `345 ns` avg / `351 ns` P99 | **4.3× faster** |
| **4B. Context Switch (`pipe` ping-pong)** | **`1.63 µs` P50 / `2 µs` P99** | `5.78 µs` P50 / `11 µs` P99 | **3.5× faster P50, 5.5× tighter P99** |
| **4C. `mmap(4K)` + Page Fault + `munmap`** | **`551 ns` P50 / `1 µs` P99** | `4,508 ns` P50 / `10 µs` P99 | **8.2× faster P50, 10× tighter P99** |
| **5. 4-vCPU Multi-Thread SMP Scaling** | **`203,170 ops/s`** (`46 µs` P99) | `62,234 ops/s` (`118 µs` P99) | **3.3× higher throughput, 2.6× tighter P99** (no `mmap_lock`) |
| **7A. `LexDB` OLTP + `CRC32C` (under compaction)** | **`46,468 QPS`** (`53 µs` max) | `38,072 QPS` (`79 µs` max) | **+22% higher QPS, 1.5× lower max latency** (`LXL_KICK_F_WAIT_ONE`) |
| **7B. `LexDB` 16 KiB Range Scan + 4× `CRC32C`** | **`75 µs` P50 / `85 µs` P99** | `103 µs` P50 / `116 µs` P99 | **27% faster P50 & P99** |
| **8B. Live `httpd.lxl` HTTP/1.1 (`4 KiB` GET)** | **`14,050 req/s`** (`111 µs` P99) | `12,866 req/s` (`149 µs` P99) | **+9.2% faster QPS, `38 µs` tighter P99** (TSO4 scatter-gather) |

---

## 4. Where Linux Still Leads (Candid Trade-Offs)

- **Large sequential buffered `ext4` writes & micro-shell fork storms:** On `1 MiB` sequential `ext4` write + `fsync` (Suite 6B), Linux's in-kernel `ext4` completes in `2.44 ms` vs. LexKernel's Ring-3 `lexfsd` at `5.88–6.14 ms` (while LexKernel *beats* Linux on `4K + fsync` at `1,532 vs 1,596 µs`, `1 MiB` sequential read at `0.16–0.23 vs 0.40 ms`, and `stat + unlink` at `7 vs 12 µs`). On `BusyBox` 3-process shell pipelines (Suite 8A), Linux edges ahead slightly (`3.24 ms` vs `3.46 ms`).
- **Shared-nothing multi-process preference:** Like Lexell itself, LexKernel performs best with shared-nothing worker processes (`SO_REUSEPORT` / per-core workers) rather than 64 threads mutating one shared anonymous heap across cores.

```bash
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py
```

*Next: [Hardware-Fenced User-Space Drivers (`LexVFIO`) & Crash-Safe `ext4` Storage (`lexfsd`) →](userspace-drivers-and-storage.md)*
