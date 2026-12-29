# Lexell Kernel: Mainframe Reliability, SLA Control & Zero-Stop Architecture

- **Target Audience:** Autonomous Coding Agent & Systems Engineers
- **Context:** Post-Phase 12 Lexell Kernel (actively expanding Linux ABI / BusyBox & host-binary compatibility)
- **Core Mandate:** Integrate proven mainframe architectural pillars (IBM z/OS, System/360, AS/400, Tandem NonStop) into Lexell's shared-nothing, single-stack-per-core coroutine kernel. Split execution strictly into **Phase A (Immediate Structural Hooks & Guardrails during Linux ABI / BusyBox work)** and **Phase B (Deferred Policy Engines & Advanced Subsystems post-BusyBox)**.

---

## 1. Motivation & Historical Context: Why Mainframe Ideas Belong Here

Unix and Linux were built around a 1970s minicomputer philosophy ("worse is better") and later adapted to cloud computing via a "cattle, not pets" mindset: when a kernel panics, hits lock contention, or runs out of RAM, external orchestrators simply kill or reboot the machine. Consequently:

- **Unbounded Tail-Latency Collapse:** Linux servers routinely panic-autoscale at 50%–60% CPU utilization because kernel background threads (`[kworker]`), RCU stalls, and priority-blind I/O queues cause P99.9 latency explosions under load.
- **Fragile Monolithic Fault Domains:** Because kernel threads share a single mutable C pointer heap and leave deep call stacks frozen mid-syscall, a minor bounds bug or null dereference in an `ioctl` taints or panics the entire OS, dropping every connection across all cores.
- **High-Friction Syscall Micromanagement:** POSIX applications micromanage multi-step I/O (`read` -> verify -> `write`) by bouncing repeatedly across the Ring 3 / Ring 0 boundary.

Mainframes (IBM System/360 through z/OS, IBM i, and Tandem NonStop) solved these exact problems fifty years ago under an uncompromising constraint: **rebooting is unacceptable, and hardware must run safely at 95%–100% sustained utilization without violating latency SLAs.**

Because the Lexell kernel is shared-nothing across cores, uses a single empty 16 KiB kernel stack per core, bans raw pointers and Ring 0 heap allocations, and routes all cross-core and hardware work over explicit 64-byte SPSC ring descriptors, mainframe primitives map onto Lexell far more cleanly than they ever could onto monolithic Linux.

---

## 2. The Five Mainframe Architectural Pillars in Lexell

### Pillar 1: End-to-End Goal-Oriented Workload Management (WLM Enclaves)
- **Mainframe Origin:** IBM z/OS Workload Manager (WLM). Unlike Linux cgroups (which blindly cap CPU/RAM percentages per process and lose priority context once packets or disk blocks enter kernel queues), z/OS attaches an **Enclave Token** to every unit of work from network ingress through IPC, filesystem, and disk DMA. The OS dynamically arbitrates queues to meet latency SLAs even at 99% CPU saturation.
- **Lexell Design:** Every `Tcb`, `KernelMsg` (inter-core SPSC), `SqEntry` (native ring), and `IoWaiter` (VirtIO/NVMe DMA slot) carries a 32-bit `EnclaveTag` encoding Quality-of-Service class (`CRITICAL_SYS`, `LATENCY_SLA`, `INTERACTIVE`, `BATCH_BG`) and a relative deadline / enclave ID.

### Pillar 2: Functional Recovery Routines (FRR) & First-Failure Data Capture (FFDC)
- **Mainframe Origin:** IBM MVS/z/OS Functional Recovery Routines (FRR/ESTAE) and FFDC. Mainframes treat software faults as localized, recoverable exceptions rather than whole-machine panics, capturing complete binary state snapshots on the very first failure so bugs never require reproduction with debug logging enabled.
- **Lexell Design:** Because Core $N$ shares zero pointers or spinlocks with other cores—and holds zero frozen kernel thread stacks—a bounds trap, arithmetic overflow, or subsystem fault while servicing a task (`activeIdx != 0xff`) must never halt the kernel. Instead, Core $N$:
  1. Writes a binary snapshot (`Tcb` registers, `Where` `file:line`, syscall args, fault context) into a static per-core `FfdcCrashRing`.
  2. Terminates only the faulting `Tcb` (bumping its 16-bit `generation` counter so any cross-core SPSC or pipe peers automatically see a stale capability handle and receive `-EPIPE` / `-EIO`).
  3. Resets `RSP = core.kernelRsp` (emptying the single per-core stack) and jumps directly back into `scheduleNext`.

### Pillar 3: Declarative Channel Programs (Chained Native SQ Pipelines)
- **Mainframe Origin:** IBM System/360 Channel I/O Controllers & Channel Command Words (CCWs). Mainframe CPUs submit multi-step I/O pipelines in memory and let the I/O subsystem execute data movement, checksums, and forwarding autonomously without CPU round-trips.
- **Lexell Design:** Extend Stage 5's zero-syscall `SqEntry` ring beyond single operations into linked command chains (e.g., `READ_4K` from VirtIO-Blk into pinned Arena -> `VERIFY_CRC32C` -> `PIPE_WRITE` / `NET_SEND`), executed end-to-end inside the core's kernel event loop without bouncing back to Ring 3 between steps.

### Pillar 4: Capability Handles & Zero-Copy Typed Page Ownership
- **Mainframe Origin:** IBM AS/400 (System i) capability addressing & VSAM structured records (versus Unix's forgeable integer pointers and unstructured byte-copy streams).
- **Lexell Design:** Every kernel reference across syscalls and SPSC messages uses a forge-proof Generational Handle (`ownerCore: u8`, `slotIdx: u16`, `generation: u16` or packed `u32`/`u64`). Native IPC between Lexell workers transfers arena page ownership (remapping or sharing read-only physical frames) rather than copying unstructured byte streams.

### Pillar 5: Top-of-Loop Per-Core Live Kernel Hot-Swap
- **Mainframe Origin:** z/OS dynamic module replacement and multi-year zero-downtime operation. Linux livepatch is notoriously brittle because hundreds of kernel threads sleep mid-function on deep C stacks inside old code.
- **Lexell Design:** At the top of `scheduleNext(core: mut &CoreLocal)`, a core's single 16 KiB kernel stack is 100% empty, and 100% of that core's state resides in the flat, self-contained `CoreLocal` value tree. As long as `CoreLocal` stores no raw function pointers and carries a `schemaVersion: u32`, a core can drain in-flight traps, jump to a newly loaded `v2.scheduleNext(mut &CoreLocal)`, and hot-upgrade its kernel code in sub-microseconds without dropping a single process or socket.

---

## 3. Execution Strategy: What to Build NOW vs. What to Defer

> **CRITICAL RULE FOR THE CODING AGENT:**
>
> We are actively expanding the Linux syscall ABI to boot and run BusyBox (`/bin/sh`, core utilities, pipelines, VFS, process lifecycle) and host Linux binaries.
>
> - **Do NOT** pause Linux ABI / BusyBox work to build full SLA schedulers, chained DMA channel engines, or ELF hot-reloaders right now.
> - **DO immediately implement the Phase A Structural Hooks & Guardrails below.** Retrofitting struct metadata (`EnclaveTag`), handle discipline, or fault-recovery unwinding after writing 150+ POSIX syscalls requires touching every file in the kernel. Adding the 3 structural hooks right now (~150 lines of Lexell + ~25 lines of assembly) makes every syscall written from today onward automatically mainframe-compliant—and FFDC + FRR will actively speed up debugging crashes!

---

## 4. PHASE A: Immediate Implementation Spec (Execute NOW Alongside Linux ABI / BusyBox)

### Task A1: Add & Propagate `EnclaveTag` Across All Work Descriptors

Define `EnclaveTag` in a shared core module (`kernel/wlm.lxl`) as a copy value record packing cleanly into 32 bits:

```lexell
// kernel/wlm.lxl
pub const QOS_CRITICAL_SYS: byte = 0   // Kernel housekeeping / fault recovery
pub const QOS_LATENCY_SLA:  byte = 1   // Strict deadline-bound transactions (e.g. LexDB queries)
pub const QOS_INTERACTIVE:  byte = 2   // Default interactive shells / BusyBox foreground tools
pub const QOS_BATCH_BG:     byte = 3   // Background compactions, bulk transfers, builds

pub type EnclaveTag = extern value record {
    pub qosClass: byte        // One of QOS_* constants above (default: QOS_INTERACTIVE = 2)
    pub flags: byte           // Reserved for tracing / shadow-pair teeing bit
    pub deadlineTicks: u16    // Relative SLA budget in ms/ticks (0 = no explicit deadline)
}

pub fn (EnclaveTag) defaultInteractive(): EnclaveTag {
    return EnclaveTag{qosClass: QOS_INTERACTIVE, flags: 0, deadlineTicks: 0}
}
```

#### Required Struct Updates & Propagation Rule
- **`Tcb` (`kernel/tcb.lxl`):** Add `pub enclave: wlm.EnclaveTag` (initialize to `wlm.EnclaveTag.defaultInteractive()` on initial ELF load).
  - **Warning:** Place `enclave` after byte offset `+160` (`entryMode`) in `Tcb` so `trap.S` assembly register offsets (`+0..+160`) do not change!
- **`KernelMsg` (`kernel/ring.lxl`):** Replace `pub reserved: u16` / pack `pub enclave: wlm.EnclaveTag` into the header while keeping `sizeof(KernelMsg) == 64` exact (adjust `payload` / padding if needed; verify with `verify_abi.py` static size assertion).
- **`SqEntry` (`kernel/lexring.lxl`):** Carve 4 bytes from `pad: [32]byte` (`pad: [28]byte`) to add `pub enclave: wlm.EnclaveTag`. If `e.enclave.qosClass == 0` from untrusted user space, clamp to the owning `Tcb`'s `enclave.qosClass`.
- **`IoWaiter` (`kernel/virtio_blk.lxl` and any new drivers):** Include `enclave: wlm.EnclaveTag` in `PosixTcb` and `NativeRing` variants.

#### Propagation Invariant (Enforce in all syscalls)
- On `fork` / `vfork` / `clone`: child `Tcb` inherits `parent.enclave`.
- On `execve`: preserve `tcb.enclave` across image replacement.
- On any cross-core `SpscRing` message or VirtIO submission initiated by `tcbs[idx]`: copy `tcbs[idx].enclave` into the outgoing `KernelMsg` / `IoWaiter`.

---

### Task A2: Implement Per-Core Functional Recovery (FRR) & FFDC Crash Ring

Upgrade the kernel trap handler (`rt_kernel_panic` / runtime traps: bounds error exit 3, integer overflow exit 10, panic/assert exit 12) so task-context faults capture full diagnostics and recover cleanly without bringing down the core or OS.

#### 1. Static Per-Core `FfdcCrashRing` (`kernel/ffdc.lxl`)

Allocate a fixed 16-entry circular buffer inline inside `CoreLocal` (or in per-core `.bss` passed to `CoreLocal` at boot — `16 * ~208 B ≈ 3.3 KiB` per core):

```lexell
// kernel/ffdc.lxl
pub const FFDC_RING_SIZE = 16
pub const FFDC_RING_MASK = 15

pub type FfdcRecord = extern value record {
    pub tick: u64
    pub coreId: byte
    pub activeTcbIdx: byte
    pub trapCode: byte         // 3=bounds, 10=overflow, 12=panic, 14=user-fault, etc.
    pub qosClass: byte
    pub tcbId: u16
    pub tcbGeneration: u16
    pub lastSyscallNo: u64     // Saved at syscall_entry before rax is modified
    pub userRip: u64
    pub userRsp: u64
    pub faultArg0: u64
    pub faultArg1: u64
    pub whereText: [64]byte    // Copied from Lexell `Where` ("file.lxl:line")
    pub msgText: [80]byte      // Panic / trap reason string
}

pub type FfdcRing = extern value record {
    pub writeSeq: u32          // Monotonic counter of total captured faults on this core
    pub pad: u32
    pub entries: [16]FfdcRecord
}
```

#### 2. Non-Nesting Stack Reset & Task Cleanup (`boot/trap.S` + `kernel/sched.lxl`)

Add a 6-instruction assembly helper `lxl_recover_to_scheduler(rdi = mut &CoreLocal): never` in `boot/trap.S`:

```asm
/* trap.S -- Unwinds abandoned Ring 0 call chain by resetting RSP to top of single stack */
.global lxl_recover_to_scheduler
.align 16
lxl_recover_to_scheduler:
    cli
    mov rsp, qword ptr [rdi + CL_KERNEL_RSP]   /* Wipe abandoned frames off single 16 KiB stack */
    and rsp, -16
    call scheduleNextFromRecovery              /* Returns `never` */
```

#### 3. Recovery Rules Inside `onKernelSoftTrap(trapCode: byte, msg: &str, whereStr: &str): never`

1. Obtain `core: mut &CoreLocal` via `rdgsbase`.
2. Always write an `FfdcRecord` into `core.ffdc.entries[int(core.ffdc.writeSeq) & FFDC_RING_MASK]`, increment `core.ffdc.writeSeq`, and emit a concise 1-line `[FFDC core N seq M]` alert over UART COM1 (or `OP_LOG_LINE` on Core > 0).
3. Check Fault Context:
   - If `core.activeIdx == 0xff` (fault occurred during early boot or idle kernel loop with no active user task) **OR** `core.inRecovery` is already `true` (double-fault inside recovery cleanup itself): halt safely via `arch.haltForever()`.
   - If `core.activeIdx != 0xff` (fault occurred while servicing a user task syscall):
     1. Set `core.inRecovery = true`.
     2. Run `killAndCleanupFaultedTcb(core, core.activeIdx)`:
        - Increment `tcbs[idx].generation +%= 1` immediately (invalidates all in-flight SPSC / pipe / futex tokens pointing to this TCB).
        - Close open FDs / pipes owned by this TCB (marking write-ends EOF so downstream pipeline stages don't hang forever!).
        - Reclaim exclusive user physical frames if not shared (`CLONE_VM`), or mark address space terminated.
        - Notify parent (`waitStatus = 6` / `SIGABRT` or `11` / `SIGSEGV`, waking `WaitChild` / posting `SIGCHLD`) if parent exists, else mark slot `TaskState.Free`.
        - Set `tcbs[idx].cont = SyscallCont.None` and `core.activeIdx = 0xff`.
     3. Set `core.inRecovery = false`.
     4. Call `lxl_recover_to_scheduler(core)` to reset `RSP` and resume normal scheduling of all surviving tasks!
4. Expose `/proc/ffdc` in the VFS read handler so user space can run `cat /proc/ffdc` to inspect captured kernel soft-traps.

---

### Task A3: Mandatory Guardrails for All New Linux ABI / BusyBox Code

Enforce these four architectural invariants on every commit:

1. **Zero Raw Function Pointers in State Structs (Hot-Swap Readiness):**
   - Never store `fn(...)` pointers or vtables inside `CoreLocal`, `FdEntry`, `VfsNode`, or driver records.
   - Dispatch VFS/FD backends via closed tags / `value closed` sum types (`FileBackend`). Closed tags remain 100% valid across virtual address relocations when hot-swapping kernel images later.
2. **Root Everything in `CoreLocal` + Add `schemaVersion: u32`:**
   - Keep `pub schemaVersion: u32` at a fixed header offset in `CoreLocal` (`pub const CORE_SCHEMA_V1: u32 = 1`).
   - Zero hidden module-level mutable state. Every table (OpenFile/FD table, PID/TCB table, Pipe arena, VFS/Inode cache, Epoll, Net, FFDC) lives inside `CoreLocal` (or frames explicitly indexed from `CoreLocal`).
3. **Generational Handles Everywhere:**
   - Every file descriptor entry, pipe reference, child-process wait handle (`wait4`), and futex waiter carries `(ownerCore: byte, slotIdx: u16, generation: u16)` (or generational validation). Never assume a slot index is still the same process or file after an async round-trip.
4. **Never Block the Single Kernel Stack:**
   - Every blocking syscall (`wait4`, `read` on TTY/pipe/socket, `nanosleep`, `poll`/`select`/`epoll_wait`, `futex`) encodes its wait parameters into `Tcb.cont` (`SyscallCont` variant), sets `tcb.state = TaskState.Waiting`, and returns to `scheduleNext`.
   - Verify with `objdump -d kernel.elf | grep -w lock` that zero `LOCK`-prefixed instructions exist.

---

## 5. PHASE B: Post-BusyBox Policy Engines & Advanced Mainframe Subsystems

**Trigger Condition:** Begin Phase B after Linux ABI / interactive shell / core utilities milestones (Phases 13–14) are green and `cat /proc/ffdc` + multi-process pipelines run cleanly without leaks or hangs.

### Milestone B1: Active Goal-Oriented WLM Scheduler & I/O Slot Reservation
Because Task A1 already threaded `EnclaveTag` through every `Tcb`, `KernelMsg`, `SqEntry`, and `IoWaiter`, turning on active SLA management requires touching only `sched.lxl` and `virtio_blk.lxl`:
- **Tiered Per-Core Run Rings:** Replace the single `readyRing: [64]byte` in `CoreLocal` with three lock-free per-core rings:
  - `critAndSlaRing` (`QOS_CRITICAL_SYS` + `QOS_LATENCY_SLA`, ordered or promoted as `now >= arrivalTick + deadlineTicks - slack`)
  - `interactiveRing` (`QOS_INTERACTIVE`, standard 1 ms quantum round-robin)
  - `batchRing` (`QOS_BATCH_BG`, drained only when higher rings are empty, with a starvation floor of 1 quantum every 32 ms)
- **Hardware DMA Queue Headroom Reservation (Defeating I/O Priority Inversion):**
  - In `CoreBlkQueue.trySubmit4k` (32 total VirtIO slots per core): allow `QOS_BATCH_BG` requests to consume at most 24 of the 32 slots (`popcount(inFlightMask) < 24`).
  - Keep 8 hardware DMA slots permanently available for `QOS_LATENCY_SLA` and `QOS_INTERACTIVE` reads so a background bulk write storm can never add queueing latency to an SLA-bound read!
- **Syscall / Ring API to Set Enclaves:** Add `SYS_LEXELL_SET_ENCLAVE (452)` so native services (and a tiny CLI wrapper `wlm-run --sla-ms 10 ./app` for POSIX binaries) can classify workloads dynamically.

### Milestone B2: Chained SQ Channel Programs (`LXL_SQE_CHAIN`)
Upgrade `kernel/lexring.lxl` so native Lexell applications (such as LexDB) can submit multi-step I/O pipelines in a single zero-syscall batch:
- **Flags & Register Forwarding in `SqEntry`:** Define `SQE_F_IO_LINK: u32 = 1 << 0` and `SQE_F_PASS_LEN: u32 = 1 << 1` inside `SqEntry`:
  - When entry `i` has `SQE_F_IO_LINK` set, the kernel does not emit a `CqEntry` when entry `i` completes (unless entry `i` fails with `< 0`, which immediately aborts the remaining chain and posts the error `CqEntry`!).
  - Instead, Core $N$'s completion handler immediately launches linked entry `i + 1` right inside the MSI-X interrupt handler!
- **In-Kernel Data Verification Opcodes:** Add fast GPR hardware CRC32C (`crc32q` — pure GPR instruction, touches zero XMM/YMM SIMD registers!):
  - `LXL_OP_VERIFY_CRC32C`: computes hardware `crc32q` over `[arenaOffset .. arenaOffset + byteLen)` and verifies against `sectorOrArg` expected checksum.
- **Example 3-step Zero-Trap Channel Program:**
  1. `SQE[0]`: `LXL_OP_BLK_READ_4K` (`SQE_F_IO_LINK`) -> DMA 4 KiB page from disk into `arena + 0x8000`
  2. `SQE[1]`: `LXL_OP_VERIFY_CRC32C` (`SQE_F_IO_LINK`) -> Hardware `crc32q` check in Ring 0 (~150 cycles); abort with `-EBADMSG` on bit-rot
  3. `SQE[2]`: `LXL_OP_PIPE_WRITE` / `LXL_OP_NET_SEND` -> Forward verified physical page directly out NIC or cross-core channel, posting one final `CqEntry` to user space.

### Milestone B3: Zero-Copy Arena Page Transfer IPC (`LXL_OP_GRANT_PAGES`)
Replace byte-copy IPC between native Lexell workers with AS/400-style capability page handoff:
- Allow Producer on Core 1 to submit `LXL_OP_GRANT_PAGES { targetChannel, arenaOffset, pageCount, mode: MOVE | SHARE_RO }`.
- For `SHARE_RO`: Core 1 marks its PTEs read-only and sends the physical frame list over `Ring1To0`; Core 0 maps those exact physical frames read-only (`PTE_PRESENT | PTE_USER | PTE_NX`, without `PTE_WRITABLE`) into the Consumer's CR3 receive window. Zero bytes copied across 4 KiB–2 MiB payloads!

### Milestone B4: Tandem-Style Shadow Process Pairs & Per-Core Live Kernel Hot-Swap
- **Deterministic Ring Teeing (Process Pairs):** When a native worker opts into `ENCLAVE_F_SHADOW_PAIR`, Core $A$'s kernel loop mirrors inbound `CqEntry` completions across `Ring[A][B]` to a standby replica on Core $B$. If FFDC/FRR catches a fatal crash in Core $A$'s worker, Core $B$'s replica promotes to Primary in `< 100` microseconds.
- **Per-Core Live Kernel Hot-Swap (`SYS_LEXELL_KEXEC_CORE`):**
  - Load a newly compiled position-independent/relocated kernel text image (`kernel_v2.elf`) into reserved physical frames, verifying its expected `CORE_SCHEMA_V1` version.
  - Quiesce Core $N$ at the top of `scheduleNext` (where `RSP == core.kernelRsp` and zero stack frames exist), reload Core $N$'s IDT gate offsets to v2's trap stubs, and jump directly into `v2_scheduleNext(mut &CoreNLocal)`. Roll across Cores `0..K-1` one core at a time with zero dropped tasks, zero lost TCP connections, and zero reboot.

---

## 6. Agent Verification Checklist

### Phase A Acceptance Criteria (Verify Alongside Linux ABI / BusyBox Milestone)
- [ ] `EnclaveTag` (4 bytes) exists in `Tcb`, `KernelMsg` (still 64 bytes exact), `SqEntry` (still 64 bytes exact), and `IoWaiter`.
- [ ] `fork` / `clone` / `execve` / SPSC messages / VirtIO submissions preserve the caller's `EnclaveTag`.
- [ ] `CoreLocal.schemaVersion == CORE_SCHEMA_V1 (1)` at a verified ABI offset, and zero raw function pointers exist inside `CoreLocal` or VFS state structs.
- [ ] Triggering a deliberate bounds error or `panic("test frr")` inside a test syscall handler while a sibling task / shell is running on Core 0:
  - Logs an `[FFDC]` entry into `CoreLocal.ffdc` with exact `file:line`, syscall number, and user RIP,
  - Kills only the faulting child process (reclaiming frames, bumping `generation`, returning signal status to parent `wait4`), and
  - Leaves the parent shell / sibling tasks alive and responsive!
- [ ] `cat /proc/ffdc` prints the captured `FfdcRecord` cleanly from user space.
- [ ] `objdump -d kernel.elf | grep -w lock` remains 0 lines and kernel XMM/YMM/ZMM instructions remain 0.

### Phase B Acceptance Criteria (Post-BusyBox)
- [ ] **WLM SLA Test:** Under a background `QOS_BATCH_BG` worker saturating Core 1 with 100% continuous 4 KiB disk writes, a `QOS_LATENCY_SLA` task issuing periodic 4 KiB reads on the same core maintains P99 read latency within `< 2x` unloaded baseline (via 8 reserved VirtIO DMA slots and tiered `critAndSlaRing`).
- [ ] **Channel Program Test:** A 3-SQE `IO_LINK` chain (`BLK_READ_4K -> VERIFY_CRC32C -> PIPE_WRITE`) completes end-to-end with 0 syscalls and 1 CQE, and intentionally flipping a disk byte aborts at `SQE[1]` with `-EBADMSG` without executing `SQE[2]`.
- [ ] **Hot-Swap Test:** Updating a version banner string inside `kernel_v2` and hot-swapping Core 1, then Core 0, upgrades the running kernel while an active pipeline continues streaming without interruption.

---

## 7. Post-Implementation Audit Refinements

1. **`CoreLocal.inCommitSection` FRR Commit Fence (`+149`):**
   - Multi-field kernel state commits (`SYS_CLONE`/`SYS_FORK`, `SYS_MMAP`/`SYS_MUNMAP`, `SYS_PIPE`/`SYS_PIPE2`, `SYS_LEXELL_VFIO_CLAIM`/`SYS_LEXELL_VFIO_RELEASE`, and mutating `ext2` operations in `fdops.lxl`) set `core.inCommitSection = 1` strictly around the post-validation state commit and clear it on every return path (as well as at `syscall_entry`, `scheduleNext`, and `scheduleNextFromRecovery`).
   - Inside `onKernelSoftTrap`, `FfdcRecord` is always captured and emitted first. If `core.activeIdx == 0xff || core.inCommitSection != 0 || wasInRecovery`, FRR emits `[FFDC TAINTED core N seq M] mid-commit trap; fencing core` and halts the core via `arch.haltForever()` rather than resuming on half-mutated tables (Gate 33).
2. **Pure-GPR Optional `crc32q` & Zero Ring-0 Compute Creep:**
   - Chained `lexring` SQ opcodes remain strictly bounded to DMA I/O (`BLK_READ_4K`, `NET_SEND`, `PIPE_WRITE`, `GRANT_PAGES`) plus optional pure-GPR hardware `crc32q` verification (`LXL_OP_VERIFY_CRC32C`), with zero eBPF VM, protocol parsing, or XMM/YMM/ZMM instructions in Ring 0.
3. **Strictly $O(1)$ WLM Scheduling:**
   - Workload management uses fixed-size per-core run rings (`critRing`, `interRing`, `batchRing`) with a 32 ms batch starvation guard and 8 reserved VirtIO DMA slots — strictly $O(1)$ per dispatch with no heap allocation or cross-core lock.
4. **Same-Schema Hot-Swap & Shadow-Pair Scope:**
   - `SYS_LEXELL_KEXEC_CORE` targets same-schema live kernel patches (`schemaVersion == CORE_SCHEMA_V1`, zero struct-migration shims), while Ring-3 LexVFIO handles device-driver restarts.
   - `ENCLAVE_F_SHADOW_PAIR` provides sub-millisecond same-box software-fault failover across cores, complementing (not replacing) multi-node replication for hardware or power loss.

