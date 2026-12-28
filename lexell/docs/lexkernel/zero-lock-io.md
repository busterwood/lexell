# Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Modern multi-core servers rarely bottleneck on raw arithmetic — they bottleneck on **cache-line ping-ponging across shared kernel spinlocks** (such as Linux's `mmap_lock`, dentry locks, and socket locks), **polling remote cores across NUMA sockets**, **user/kernel syscall transitions**, and **redundant `memcpy()` buffer copies**.

LexKernel removes these bottlenecks structurally: **every build (`--emit-obj`, `--emit-c`, and `--profile server`) disassembles `kernel.elf` and fails if even a single atomic `LOCK`, memory-operand `xchg`, or kernel `XMM/YMM/ZMM` instruction exists in the kernel binary.**

---

## 1. Shared-Nothing NUMA Islands (`MAX_CORES = 255`) & Compact Cache-Hot State

Every CPU core (`0..254`, scaling to **`MAX_CORES = 255`** via boot-carved `CorePeerTable` `<= 24,576 B` and 4-word `CoreMask` `[4]u64`) owns private, lock-free resources:
- **NUMA-local Buddy allocator (`Order-9`):** Strictly disjoint `4 KiB` to `2 MiB` (`MAP_HUGETLB` and transparent `2 MiB` demand huge pages, including `MAP_SHARED` and `brk`) physical frame pools per core, discovered from **ACPI SRAT + CPUID SMT/L2/L3-CCD/Hybrid topology** (`corePhysId`, `coreL2Group`, `coreTopoFlags`, `coreType` — live in `/proc/cores`) with **SMT physical-core-first**, **Core-0 SMT sibling protection**, **shared-L2 cluster spreading**, **1-NUMA multi-CCD L3 locality**, and **Intel hybrid P-core / E-core WLM mapping** (see [WLM Scheduling & Topology](sla-scheduling.md)).
- **Compact `19.8 KiB` hot `CoreLocal` + cold slab split:** Hot per-core state fits in **`20,296 B <= 20,480 B`** with all assembly trap/syscall fields packed under `640 B` in Page 0 (`CL_* < 1024 B`), while cold device and framebuffer state is carved into a separate **`CoreColdState`** (`29,968 B <= 32,768 B`) slab alongside boot-carved `Tcb` (`2,048 B`), `EevdfEnt` (`32 B`), `TcpSocket` (`128 B`), `WaitTracker` (`64 B`), `AddressSpace` (`64 B`), `WaitHead` (`8 B`), `NetWatchSlab` (`31,872 B`), and `VfsNode` slabs.
- **Per-core I/O & single execution stack:** Dedicated NVMe / VirtIO hardware submission & completion queues, core-pinned MSI-X interrupt vector, and a single `16 KiB` execution stack (**zero `[kworker]` threads**).

### Lock-Free SPSC Messaging, 2-Bit Urgency & Zero-Poll Pending Summary

When Core A coordinates with Core B, it writes a 64-byte cache-line-aligned `KernelMsg` into an adaptive lock-free single-producer single-consumer (`SpscRing`) queue (`256` slots for `<= 64` cores, `64` slots for `65..255` cores) using plain x86-64 TSO loads and stores (`0` atomic `LOCK` bus stalls):
- **2-bit header urgency (`KernelMsg.flags`):** Distinguishes immediate preemption (`MSG_F_URGENT`), multiplexed wakeup (`MSG_F_MUX_URGENT`), and non-urgent piggybacked ops (`0`, avoiding unnecessary KVM/APIC IPIs) with in-place `onIpiWakeFromUser` fast wakeups.
- **8-byte `inboundPending` summary:** Each `SpscRing` updates a `pendingBytePtr` inside the receiver's 64-byte-aligned `inboundPending` array (ordered with Dekker `mfence`). The receiving core scans `inboundPending` **8 bytes at a time via `u64` loads** and touches only the exact peer rings that have queued messages — scaling cleanly to 255 cores with zero cold-ring polling.
- **Unified `CoreRpc`, `WaitHead`, `WaitTracker` & Wait-Key Replay:** Cross-core synchronous RPCs share one `CoreRpc` (`OP_RPC_ACK`, `RpcAckCmd = 48 B`) channel, readiness notifications push in O(1) through unified 8-byte `WaitHead` + 64-byte `WaitTracker` (`tzcnt` bitmask wakeups), and blocking syscalls resume cleanly via Wait-Key `lxl_replay_syscall` (`SyscallCont` table reduced from `36 → 19`).

---

## 2. Hot-Path Performance Architecture & `LexRing` I/O

- **1-Way Pipelined Cross-Core FD Teardown & Lock-Free Fast Paths:** High-frequency cross-core `TgidFdTable` operations (`FD_OP_SOCK_OPT`, `FD_OP_SHUTDOWN_ASYNC`, `FD_OP_EPOLL_CTL_ASYNC` `DEL`, and non-urgent `FD_OP_CLOSE_FD`) execute asynchronously over the ordered SPSC pipe with exact per-core dirty-FD tracking and FIFO retirement (hardened with `tgid`/`fdTableL0Phys`/`ackTick` generation checks), alongside lock-free `fcntl(F_GETFD/F_GETFL)`, established IPv4 `getsockname`/`getpeername`, and `tryFastRemoteAcceptEagain`.
- **Hysteresis-Triggered Lock-Free Socket Ownership Migration (`OP_SOCK_MIGRATE`):** When a TCP socket is consistently driven by a remote core (e.g., work-stealing `tokio` or worker-pool threads), a hysteresis counter (`4` consecutive remote hits, or `64` when moving away from a co-located `epoll` watcher) triggers a lock-free 2-phase reserve-then-cutover migration with FIFO peer-quiesce and `SOCK_MIGRATED` tombstone forwarding across all peer topologies (`sizeof(TcpSocket) == 128 B` unchanged; observable via `/proc/lexkernel` `sock_migrations` / `sock_mig_forwards`).
- **Zero-Bounce Direct-SPSC Loopback TCP & Microsecond `TSC_DEADLINE` Timers:** Local TCP bypasses virtual NIC rings via direct cross-core SPSC delivery, and sub-millisecond (`< 1 ms`) `nanosleep` and `FUTEX_WAIT`/`FUTEX_WAIT_BITSET` arm exact microsecond `TSC_DEADLINE` interrupts instead of waiting on a coarse `1 ms` tick.
- **Ring-3 ELF64 vDSO, AVX-512 & Active-CR3 TLB Shootdowns:** User-space vDSO (`AT_SYSINFO_EHDR`) runs `clock_gettime`, `gettimeofday`, and `rdtscp` `getcpu` without entering Ring 0; Ring-3 tasks get full **AVX-512 (`XCR0 = 0xE7`)** with lazy `xsaveopt64` state saving; and seqlock-tracked **active-CR3 TLB shootdowns** send targeted `invlpg` IPIs strictly to cores actively running that address space.
- **In-Kernel HHDM Read-Only Page Cache (`LexFsDataCache`) & Zero-Copy `SHARE_RO`:** A 16,384-slot lock-free HHDM read-only page cache (`LexFsDataCache`), 64B-aligned per-core `CoreLexFsCache`, 4-slot `execDirCache`, and demand `PTE_FILE_RO` serve repeated reads and shared libraries straight from RAM with zero copies — powering `lexfsd` cached binaries and [LexPlex's `444–636 KiB`/container RAM deduplication](../lexplex/containers-and-lexcas.md).
- **High-Concurrency Storage & `LexRing` DMA Arenas:** Multi-slot `2 MiB` contiguous `virtio-blk` DMA, `VIRTIO_BLK_F_FLUSH`, single-batch JBD2 v3 & per-inode `fsync`/`fdatasync`, FIFO `flock` scheduling in `lexfsd`, `EPOLLONESHOT`, multi-epfd socket watching, and standard Linux `sendfile` accelerate unmodified Linux software; native storage engines like [LexDB](../../../LEXDB.md) (`lexdb_disk.lxl`) and Ring-3 `LexVFIO` drivers additionally use `LexRing` (`SYS_LEXELL_SETUP_RINGS = 450`) pre-pinned DMA arenas with zero-syscall Completion Queue (`LXL_CQE_F_IRQ`) delivery.

---

## 3. Verified Live Scaling & Head-to-Head Runtime Performance

- **`Gate NUMA` (2-Node QEMU `-numa` KVM):** Verifies ACPI SRAT + CPUID L3/CCD discovery, strictly disjoint NUMA-local physical RAM pools per core, locality-aware `CLONE_VM` placement, and `/proc/cores` + `/proc/lexkernel` (`numa_nodes`) with `0` leaked frames (`live_pages == 22`).
- **`Gate SMP72` (72-vCPU Live KVM):** Boots **72 online vCPUs** (`71` APs) past the 64-core boundary with 4-word `CoreMask[4]u64`, adaptive `64`-slot SPSC rings (`ring_slots=64`), 8-byte `inboundPending` scans, `72` `/proc/cores` entries, cross-core futexes and targeted TLB shootdowns (`live_pages == 22`).
- **Socket Ownership Migration Gate (`test_socket_migration.py`):** Verifies live 4-vCPU KVM hysteresis migration, tombstone forwarding, zero leaked RX frames, and `/proc/lexkernel` telemetry (`live_pages == 22`, `e2fsck -fn = 0`).
- **8 / 8 Unmodified Runtimes vs. Linux 7.3.6 (Fixed 3.8 GHz KVM):** Across the scaled 8-runtime benchmark suite ([`run_runtimes_vs_linux.py`](../../kernel-poc/benchmarks/run_runtimes_vs_linux.py) — full table in [Linux Binary Compatibility](linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz)), **all 8 of 8 unmodified production runtimes beat Linux `7.3.6`**: **`.NET 10.0.14` Kestrel (`1.75×` faster)**, **OpenJDK 21 LTS (`1.43×` faster)**, **Go 1.27 (`1.12×` faster)**, **Node.js v26 (`1.07×` faster)**, **Python 3.14 (`1.05×` faster)**, **PostgreSQL 18.7 (`1.03×` faster)**, **Ruby 3.4 `--yjit` (`1.03×` faster)**, and **Rust `tokio` (`1.00×` faster)** — with `24/24` runs exiting cleanly (`live_pages == 22`, `e2fsck = 0`).

---

## 4. Trade-Offs & Boundaries

- **Shared-nothing multi-process preference:** Like Lexell itself, LexKernel performs best with shared-nothing worker processes (`SO_REUSEPORT` / per-core workers) or explicit cache-coupling hints (`PlacementHint`) rather than dozens of threads heavily mutating one shared anonymous heap across NUMA sockets.
- **Ring-3 `ext4` isolation vs. raw write-heavy metadata storms:** Keeping `ext4` in Ring-3 `lexfsd` isolates filesystem crashes and bounds cache RAM deterministically. While HHDM `LexFsDataCache`, batched `virtio-blk` DMA, and FIFO `flock` now let both `PostgreSQL 18.7` and `Python 3.14` `sqlite3` beat Linux `7.3.6` on end-to-end workloads, pure metadata-write microbenchmarks still cross a Ring-3 IPC boundary compared to an in-kernel VFS.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
python3 lexell/kernel-poc/tests/test_socket_migration.py
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py
```

*Next: [Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4` Storage (`lexfsd`) →](userspace-drivers-and-storage.md)*
