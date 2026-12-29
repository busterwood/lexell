# Lexell Shared-Nothing Single-Stack Kernel Architecture

## 1. Core Thesis: Why Replace Monolithic Kernel Threads?
Traditional Unix/Linux kernels allocate a dedicated 16 KiB kernel C stack per user thread plus hundreds of per-CPU `[kworker]`, `[ksoftirqd]`, and standby concurrency-managed workqueue threads because internal drivers and filesystems block mid-call (`schedule()` thirty frames deep).

LexellKernel separates **user-space preemption** from **kernel-space execution** (the Fluke *Interrupt Model* / seL4 single-stack event model, combined with Barrelfish's *Multikernel* shared-nothing core isolation):

- **One 16 KiB Kernel Stack Per Physical CPU Core:** Every `syscall`, hardware MSI-X interrupt, and APIC timer tick enters at `core_stack_top`, mutates flat per-core state machines, and exits completely (`sysretq`, `iretq`, or `sti; hlt`). Nothing ever sleeps on the Ring 0 stack.
- **Zero Shared Mutable State Across Cores:** Each core owns its physical memory partition (`FramePool`), its `Tcb` table, its open `CorePipe` / socket instances, and its dedicated hardware VirtIO/NVMe queues.
- **Lock-Free SPSC Mesh ($N \times (N-1)$ Rings):** Cross-core operations (such as Core 1 writing to a POSIX pipe or file descriptor owned by Core 0, or sharded `futex` wait/wake operations) ship 64-byte cache-line messages across dedicated unidirectional Single-Producer Single-Consumer rings using plain x86-64 `MOV` release/acquire stores—zero `LOCK CMPXCHG` bus locks anywhere in `kernel.elf`.
- **GPR-Only Ring 0 (`-mgeneral-regs-only`):** Kernel code never touches `XMM`/`YMM`/`FPU` registers, eliminating 2,560-byte `XSAVE`/`XRSTOR` penalties on syscall traps.

---

## 2. Two Coexisting User-Space Tiers

### Tier A: Unmodified Linux ELF64 Binary ABI (POSIX Compatibility)
- Supports static `musl-libc` (and subset `glibc`/Go) binaries executing standard `syscall` instructions.
- On `syscall`, `trap.S` executes `swapgs`, switches `RSP` to `CoreLocal.kernelRsp`, and writes GPRs directly into `CoreLocal.tcbs[activeIdx].regs`.
- Fast-path non-blocking syscalls (`arch_prctl`, `brk`, buffered `read`/`write`) return directly to the same TCB via `sysretq` (~45–65 cycles, skipping `CR3` and `FS_BASE` reloads).
- Blocking syscalls (`pread64`, empty `pipe` `read`, `nanosleep`, remote `fd` calls) store a tiny inline `value closed` `SyscallCont` variant inside `Tcb.cont`, mark `Tcb.state = TaskState.Waiting`, and unwind to `scheduleNext`.

### Tier B: Native Lexell Zero-Syscall Shared-Memory Rings
- A native Lexell worker calls `SYS_LEXELL_SETUP_RINGS (450)` once at startup.
- The kernel maps 3 shared control/ring pages (`RingCtrlPage`, `SqEntry[64]`, `CqEntry[256]`) at `0x0000_6000_0000_0000` plus a contiguous pre-pinned physical DMA arena (2 MiB) at `0x0000_6000_0020_0000`.
- User coroutines enqueue `SqEntry` descriptors carrying `(arenaOffset, byteLen, coroPtr)` via plain memory writes.
- Every natural hardware interrupt on that core (1 ms APIC timer or VirtIO MSI-X completion) drains `SqEntry` batches directly onto that core's local VirtIO hardware queue and posts `CqEntry { coroPtr, result }` straight into the shared `CQ` page via the kernel's HHDM direct physical map.
- Under load, privilege transitions drop to **0 syscalls/sec**, and user-space coroutine wakeup is an O(1) cast of `cqe.coroPtr` with zero hash-table lookups.
- At low IOPS when quiet, user space either calls `SYS_LEXELL_PARK (451)` (after setting `needWakeup = 1`) or an optional kick doorbell if `kernelIsPolling == 0`.

---

## 3. Scaling Beyond the 2-Core Prototype

1. **Sharded `futex` (`FUTEX_WAIT` / `FUTEX_WAKE`):** Hash physical address `hash64(physAddr) % numCores` to a deterministic owning core. The owner core drains `OP_FUTEX_WAIT` and `OP_FUTEX_WAKE` sequentially from its inbound SPSC rings, checking `*HHDM(physAddr) == expected` via acquire load to eliminate lost-wakeup races without global spinlocks.
2. **Virtual Memory & Targeted TLB Shootdowns (RadixVM / Barrelfish Style):**
   - Single-threaded per-core processes (native Lexell workers) have distinct `CR3` roots whose `tlb_cores_mask` only ever has 1 bit set—`mmap`/`munmap` execute 100% locally with zero IPIs.
   - Multi-threaded `CLONE_VM` processes track per-region `tlb_cores_mask` bitmasks and quarantine unmapped physical frames in an epoch limbo list until targeted SPSC shootdown acknowledgments advance the epoch.
3. **Multi-Queue NICs & NVMe:**
   - NVMe: Allocate 1 `SQ`/`CQ` pair + MSI-X vector per core (`BAR0 + 0x1000 + (2 * QID) * stride` isolated doorbells).
   - VirtIO-Net / Modern NICs: Use Receive Side Scaling (RSS) Toeplitz hashing to steer TCP 4-tuples deterministically to their owning core's RX ring and MSI-X vector, allowing a 100% lock-free per-core TCP/IP stack.
