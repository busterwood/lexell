# Lexell Shared-Nothing Single-Stack Kernel — Agent Implementation Plan

## Objective
Build a bootable 2-core, shared-nothing, single-stack-per-core x86-64 operating system kernel written in **Lexell** (`--kernel` freestanding mode), booting via **Limine** on **QEMU/KVM** (`-smp 2`).

The kernel proves four core architectural properties:
1. **Zero Kernel Threads & Single Stack Per Core:** Exactly two 16 KiB kernel stacks across the entire 2-core OS (`32 KiB` total). No `[kworker]` threads, no blocking C stacks inside Ring 0, and zero `malloc`/`free` inside the kernel.
2. **Zero Locks / Zero Atomic `LOCK` Instructions:** All cross-core coordination uses cache-line-isolated Single-Producer Single-Consumer (`SpscRing`) queues with plain `MOV` release/acquire semantics on x86-64 TSO. Hardware VirtIO queues and MSI-X interrupts are pinned 1:1 to owning cores.
3. **Unmodified Linux ELF64 Binary Compatibility:** Loads and executes static `musl-gcc -static` Linux x86-64 ELF binaries (`PT_LOAD`, `PT_TLS` via `auxv`, `arch_prctl`, `brk`, `read`, `write`, `writev`, `pread64`, `exit_group`).
4. **Zero-Syscall Native Lexell Ring Tier:** Native Lexell workers attach shared-memory `SQ`/`CQ` rings + a 2 MiB pre-pinned physical DMA arena (`SYS_LEXELL_SETUP_RINGS = 450`), pumping VirtIO block DMA and cross-core POSIX pipe writes on natural timer/MSI-X interrupts with **zero `syscall` traps under load**.

---

## Repository Layout in This Bundle

```text
lexell-kernel-poc/
├── PLAN.md                        # Step-by-step agent execution & verification plan
├── docs/
│   ├── ARCHITECTURE.md            # Deep-dive design: SPSC mesh, VM/TLB, VirtIO, zero-syscall rings
│   ├── COMPILER_KERNEL_SPEC.md    # Required Lexell compiler delta (`--kernel`, `u16`, `[N]T`, `extern value record`)
│   └── LEXELL_CORE_SPEC.md        # Reference Lexell Draft 1 language specification (2026-11-02)
├── boot/
│   ├── kernel.ld                  # Higher-half (-2 GiB) ELF64 linker script
│   ├── limine.conf                # Limine bootloader configuration (loads kernel.elf + initrd modules)
│   ├── boot.S                     # Two-core Limine entry, per-core GDT/TSS/IDT, CR4.FSGSBASE, HHDM/SMP handoff
│   └── trap.S                     # Single-stack `syscall_entry`, `isr_apic_timer`, `isr_virtio_blk`, `lxl_resume_tcb`
├── lib/
│   └── arch.lxl                   # Library-root privileged hardware intrinsics (Port I/O, MSR, MMIO, PCI, PhysMapper)
├── kernel/
│   ├── uart.lxl                   # Core-0-exclusive 16550 UART COM1 driver (ownership-enforced)
│   ├── ring.lxl                   # Cache-aligned 64-byte lock-free inter-core SpscRing & message codecs
│   ├── pmm.lxl                    # Per-core physical frame bump + intrusive freelist allocator
│   ├── vm.lxl                     # 4-level x86-64 page-table mapper & HHDM translator
│   ├── tcb.lxl                    # Flat 224-byte TCB, SavedRegs, inline SyscallCont, and CoreLocal layout
│   ├── elf.lxl                    # Static musl-libc ELF64 loader + System V AMD64 `auxv` stack builder
│   ├── virtio_blk.lxl             # Lock-free multi-queue PCIe Modern VirtIO-Blk driver with per-core MSI-X
│   ├── lexring.lxl                # Zero-syscall shared-memory SQ/CQ ring & 2 MiB pre-pinned DMA arena ABI
│   ├── pipe.lxl                   # Core-owned lock-free cross-core POSIX pipe with rendezvous & backpressure
│   ├── sched.lxl                  # Unified single-stack syscall trap, timer preemption, VirtIO IRQ & event loop
│   └── boot.lxl                   # `bspMain` (Core 0) and `ap1Main` (Core 1) root orchestrators
├── userspace/
│   ├── hello_wc_musl.c            # Unmodified static Linux C program (`wc -l` + `printf` test for Core 0)
│   └── lexell_ring_worker.c       # Freestanding Ring-3 test worker exercising `SYS_LEXELL_SETUP_RINGS` (450) on Core 1
└── scripts/
    └── build_and_run_qemu.sh      # Build template, ISO packaging via xorriso/limine, and QEMU multi-queue test rig
```

---

## Phase-by-Phase Execution Plan for the Coding Agent

**Branch status:** All compiler freestanding prerequisites (`u16`, inline `[N]T`
arrays and `[expr; N]` literals, `extern value record`, `--kernel --emit-c` and
direct native `--kernel --emit-obj` GPR-only ELF64 object emission with static
call-graph cycle & `< 12 KiB` stack-depth verification, `extern "intrinsic"`
lowering, and assembly-callable `bspMain`/`ap1Main`/`onSyscallTrap`/
`onTimerPreempt`/`onVirtioBlkIrq`/`onUserFault`) and all kernel phases
(**Phases 0–14 + Phase A + Phase B1–B4 + Phase 11A–11B, Gates 0–21**) are
implemented and live-verified on QEMU/KVM. Both the C-lowered `kernel.elf` and
zero-GCC native `kernel_native.elf` build with **0 `LOCK` instructions**,
**0 kernel XMM/YMM/ZMM instructions**, `CoreLocal` `117,688 <= 131,072` bytes
(144 `_Static_assert`s, 0 raw function pointers), 16 KiB single stack per core
(up to 4 cores), 134 Linux syscalls (+ native Lexell ring/WLM/grant/shadow/hotswap
syscalls), and the CVE-2012-0217 non-canonical `RCX` check in `lxl_resume_tcb`.
Live QEMU/KVM runs verify **Gates 0–21** (including unmodified dynamic host
`/usr/bin/lua` & `/usr/bin/sqlite3` on persistent `ext2`, `poll`/`select`/`epoll`/
`eventfd2` + Ring-3 signals/`rt_sigreturn`, Mainframe FRR/FFDC `/proc/ffdc`,
outbound TCP `connect()`/UDP/`AF_UNIX` + nested `ext2` subdirs, WLM tiered SLA
scheduler + 8-slot DMA headroom + chained `IO_LINK`/`CRC32C` channel programs,
zero-copy `LXL_OP_GRANT_PAGES` `SHARE_RO`/`MOVE` IPC, Tandem shadow process pairs
with 0 ms tick failover, live per-core `kernel_v2.elf` hot-swap over a streaming
pipe, native Lexell Ring-3 app over `ext2`, and full zero-GCC native
`kernel_native.elf` boot). Live highlights include:
- **Gates 3, 5, 6:** 64 MiB zero-lock cross-core streaming (32-coroutine
  `lexell_ring_worker.c` on Core 1 with `io_syscalls=0, setup_syscalls=1` feeding
  `hello_wc_musl.c` on Core 0 across `CorePipe` to count 67,108,864 bytes /
  1,048,576 lines at ~41.7 MiB/s).
- **Gates 2 & 4:** Dual-task Core 0 timer preemption with lazy FPU
  (`fxsave64`/`fxrstor64`), `pwrite64`/`pread64` VirtIO-Blk DMA, and POSIX
  syscalls (`mmap`, `mprotect`, `munmap`, `mremap`, `fstat`, `lseek`, `uname`,
  `getrandom`, `fcntl`, `getpid`, `gettid`, `sched_yield`, `nanosleep`, `close`).
- **Gate 7:** Ring-3 exception isolation (`SIGSEGV` kills only the faulting TCB),
  4 MiB demand user stack growth, real `SYS_MUNMAP` + full `freeUserAddressSpace`
  reclamation, `fork`/`clone`/`vfork`, `execve`, `wait4`, `kill`, and 200-fork +
  100 `mmap`/`munmap` zero-frame-leak stress (`live_pages == 22`).
- **Gate 8 (+ Interactive COM1 TTY + Phase 11 native Lexell Ring-3):** Per-TCB
  `FdTable[16]`, 96-node `CoreVfs` (16 MiB `tmpfs` + zero-copy POSIX `ustar`
  `initramfs`), refcounted local `pipe2`/`dup2`, multi-arg `argv`+`envp`
  `execve`, COM1 serial RX + TTY line discipline (`scripts/run_interactive.sh`),
  static `musl` POSIX shell (`mini_sh`) + `/bin/ls`, `/bin/cat`, `/bin/wc`
  pipelines, and a native Lexell ELF64 binary (`/bin/hello_lexell` compiled with
  `lxlc --native`) running in Ring 3 with `OSXSAVE`/AVX (`live_pages == 22`).
- **Gate 9 (Self-Hosted `lxlc` on LexellKernel):** Static `/bin/lxlc` compiles
  `/tmp/app.lxl` with the Lexell standard library into a native x86-64 ELF64
  binary `/tmp/app` in **27 ms** *inside* LexellKernel, executes `/tmp/app` in
  Ring 3 (`factorial(10)=3628800 sumSq=385`), and reclaims back to `live_pages == 22`.
- **Gate 10 (Persistent Linux `ext2` on VirtIO-Blk):** Auto-mounts a 4 KiB-block
  `ext2` disk at `/mnt` (`kernel/ext2.lxl`), reads/lists/creates/writes 60 KiB
  direct+indirect files and unlinks cleanly, passing post-boot host `e2fsck -fn`
  (0 errors) and `debugfs` verification.
- **Gate 11 (4-Core `-smp 4` + `CLONE_THREAD` + Lock-Free `futex` + Targeted TLB
  Shootdowns):** Boots all 4 cores on independent 16 KiB stacks, runs 6
  unmodified static `musl` POSIX `pthread`s across all 4 cores (`pthread_mutex`,
  `pthread_cond_broadcast`/`FUTEX_REQUEUE`, `pthread_join`, SSE checksums,
  targeted SPSC TLB shootdowns, `live_pages == 22`).
- **Gate 12 (`virtio-net-pci` + Lock-Free IPv4/ARP/ICMP/TCP + Live HTTP Server):**
  Auto-initializes modern PCIe `virtio-net-pci` (`kernel/virtio_net.lxl`,
  `kernel/net.lxl`), handles Linux socket syscalls (`socket`, `bind`, `listen`,
  `accept`/`accept4`, `sendto`, `recvfrom`, `setsockopt`, `shutdown`), and serves
  live `HTTP/1.1 200 OK` responses from `userspace/http_server_musl.c` to real
  host TCP clients over QEMU user networking.
Automated verification commands:
`python3 lexell/kernel-poc/tests/verify_abi.py`,
`python3 lexell/kernel-poc/tests/test_kernel_subsystems.py`,
`bash lexell/kernel-poc/scripts/run_interactive.sh --smoke`, and
`python3 lexell/kernel-poc/tests/test_kvm_e2e.py`.
Interactive shell command:
`bash lexell/kernel-poc/scripts/run_interactive.sh`

### Phase 0: Compiler Prerequisite Check (`docs/COMPILER_KERNEL_SPEC.md`)
Before compiling `lib/*.lxl` and `kernel/*.lxl`, inspect the Lexell compiler (`compiler/`) and implement or verify the four minimal freestanding extensions detailed in `docs/COMPILER_KERNEL_SPEC.md`:
1. **`u16` primitive integer type** (unsigned 16-bit integer, copy type, conversions `u16(x)` / `int(x)` / `u32(x)` / `u64(x)`).
2. **Inline fixed-capacity array `[N]T` and repeat literal `[expr; N]`** (stored inline by value; `&arr` and `mut &arr` coerce to `&[T]` and `mut &[T]`; bitmask bounds-check elision on `arr[idx & MASK]` when `MASK < N`).
3. **`extern value record`** layout modifier (locks field declaration order and standard C ABI alignment/offsets with zero field reordering, enabling exact struct sharing with `boot.S`, `trap.S`, VirtIO descriptors, and SPSC cache lines).
4. **`--kernel` Freestanding Target Flag & `extern "intrinsic"` Lowering:**
   - Rejects heap/boxed types (`record`, `closed`, `[]T`, `str`, `rc T`, `box I`, `box fn`), `float`, `vector[T]`, and mutable `var`/`once` globals.
   - Emits integer-only code (`-mgeneral-regs-only -mno-red-zone -mcmodel=kernel -ffreestanding` if lowering via C backend, or GPR-only register allocation in native backend).
   - Routes checked-arithmetic / bounds panic stops to `kpanic(msg: &str, w: Where): never` over COM1 + `cli; hlt`.
   - Lowers the `lxl_*` functions in `lib/arch.lxl` inside library-root modules (following Section 15's `intoPtr`/`fromPtr` gating rule).

*Verification Gate 0:* Unit-test `SpscRing`, `SavedRegs`, and `CoreLocal` `sizeof` / `offsetof` assertions against the `.equ` constants in `boot/trap.S`.

---

### Phase 1: Stage 1 — Two-Core Limine Boot & Lock-Free SPSC Serial Logger
1. Assemble `boot/boot.S` and compile `lib/arch.lxl`, `kernel/uart.lxl`, `kernel/ring.lxl`, and a Stage-1 minimal `kernel/boot.lxl`.
2. Verify `boot.S` enables:
   - `CR4.FSGSBASE` (bit 16) on both BSP (Core 0) and AP (Core 1) so `rdgsbase`/`wrfsbase` execute in 1 cycle.
   - `IA32_EFER.NXE` (bit 11) and `IA32_EFER.SCE` (bit 0) so `PTE_NX` page mappings and `syscall`/`sysretq` work without `#PF` or `#UD`.
3. Boot `kernel.iso` on QEMU (`-smp 2 -serial stdio`).

*Verification Gate 1:*
- Core 0 prints boot banner on COM1.
- Core 1 wakes on its independent 16 KiB stack, sends `OP_LOG_LINE` and `OP_PONG` across `Ring1To0`, and Core 0 prints them cleanly without a single spinlock (`objdump -d kernel.elf | grep -i lock` returns 0 instructions).

---

### Phase 2: Stage 2 — Flat TCB Context Switcher & Ring 3 Preemption
1. Link `boot/trap.S` (`syscall_entry`, `isr_apic_timer`, `lxl_resume_tcb`) with `kernel/tcb.lxl` and `kernel/sched.lxl`.
2. Double-check `CoreLocal` field offsets against `trap.S` `.equ` constants (`CL_TICKS=0`, `CL_KERNEL_RSP=8`, `CL_ACTIVE_TCB=16`, `CL_SCRATCH_RSP=24`, `CL_ACTIVE_CR3=32`, `CL_ACTIVE_FS=40`).
3. Create two 4 KiB Ring 3 test pages on Core 0 executing tight loops (`syscall` yield + infinite loop) and let the 1 ms x2APIC timer preempt between `tcbs[0]` and `tcbs[1]`.

*Verification Gate 2:*
- Both user tasks time-slice across 100,000+ timer interrupts.
- Kernel `RSP` resets to `core0_stack_top` on every `lxl_resume_tcb` exit (zero stack growth).
- Canonical `RCX` check before `sysretq` is verified.

---

### Phase 3: Stage 3 — Per-Core PMM, 4-Level Paging & Unmodified Static `musl` ELF64
1. Wire Limine's `limine_memmap_req` and `limine_module_req` in `boot.S` to pass usable physical memory bounds and boot-module `(physAddr, byteLen)` pairs into `bspMain`.
2. Partition usable RAM 50/50 between `Core0Local.pool` (`FramePool`) and `Core1Local.pool`.
3. Compile `userspace/hello_wc_musl.c` on the Linux host with `musl-gcc -static -O2`.
4. Load it via `elf.loadStaticElf` on Core 0 and handle `arch_prctl(158)`, `set_tid_address(218)`, `brk(12)`, `ioctl(16)`, `write(1)`, `writev(20)`, `clock_gettime(228)`, and `exit_group(231)`.

*Verification Gate 3:*
- Unmodified `hello_wc_musl` ELF binary boots in Ring 3, initializes `musl` TLS (`%fs:0` + `AT_RANDOM` canary), allocates via `malloc`/`brk`, and prints to COM1 via `printf` (`SYS_WRITEV`).

---

### Phase 4: Stage 4 — Multi-Queue PCIe VirtIO-Blk with Core-Pinned MSI-X
1. Launch QEMU with `-drive file=disk.raw,if=none,id=nvm,format=raw -device virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on`.
2. Run `virtio_blk.initDualQueuesOnBsp` on Core 0 to configure `vq[0]` (MSI-X entry 1 -> Core 0 APIC ID, vector `0x30`) and `vq[1]` (MSI-X entry 2 -> Core 1 APIC ID, vector `0x30`), passing `core1Queue` to Core 1 during SMP init.
3. Wire `isr_virtio_blk` (vector `0x30`) in `boot.S` IDT and `trap.S` to invoke `onVirtioBlkIrq`.
4. Test `SYS_PREAD64 (17)` from the static `musl` binary reading sectors from `/dev/vda` (`fd = 3`), verifying stackless `Tcb` suspension while Core 0 runs another ready task.

*Verification Gate 4:*
- `pread64` suspends `tcbs[0]` without holding Core 0's kernel stack, vector `0x30` fires on DMA completion, and `tcbs[0]` resumes with verified disk bytes.

---

### Phase 5: Stage 5 — Zero-Syscall Shared-Memory Ring Worker on Core 1
1. Enable `SYS_LEXELL_SETUP_RINGS (450)` and `SYS_LEXELL_PARK (451)` from `kernel/lexring.lxl`.
2. Load `userspace/lexell_ring_worker` onto Core 1. It invokes syscall `450` once, mapping `RingCtrlPage`, `SqEntry[64]`, `CqEntry[256]` at `0x0000_6000_0000_0000` and the 2 MiB contiguous DMA arena at `0x0000_6000_0020_0000`.
3. Verify `lexring.drainNativeSq` runs automatically on Core 1's timer ticks and VirtIO MSI-X `0x30` interrupts.

*Verification Gate 5:*
- Core 1 worker reads 16,384 4-KiB blocks (64 MiB) with 16 concurrent user-space coroutines in flight and reports `total_syscalls == 1` (or `<= 5` including final idle park).

---

### Phase 6: Stage 6 — Lock-Free Cross-Core POSIX Pipe (`Core 1 Native -> Core 0 musl`)
1. Allocate `Core0Local.pipes[0]` (`pipe.CorePipe.create`) and attach its read end to `fd = 0` (`stdin`) of `hello_wc_musl` on Core 0.
2. Pass the packed capability handle `(generation << 16) | pipeIdx` to Core 1's worker.
3. Have Core 1's coroutines submit `LXL_OP_PIPE_WRITE` directly from their VirtIO DMA arena offsets, followed by `LXL_OP_PIPE_CLOSE` on completion.

*Verification Gate 6 (Final End-to-End Milestone):*
- Core 1 streams 64 MiB from `virtio-blk` Queue 1 across `Ring1To0` into Core 0's `hello_wc_musl` `stdin`.
- `hello_wc_musl` prints the exact matching newline count of `disk.raw` on COM1 and exits cleanly with code `0`.

---

## Next Phases (Post-PoC Roadmap: Phases 7–11)

### Phase 7: Fault Isolation, Real Memory Reclamation & Process Lifecycle
1. **Ring-3 Exception Isolation:** In `boot/boot.S` and `boot/trap.S`, check `CS & 3` on CPU exceptions (`#PF`, `#GP`, `#UD`, `#DE`): terminate only the offending Ring-3 TCB (and print its diagnostic fault summary) instead of halting the core, while keeping Ring-0 faults fatal. Support demand-allocated user stack growth and anonymous `mmap` pages where appropriate.
2. **Per-Process VMA Table & Real `munmap` / Teardown:** Track mapped user ranges and page-table allocations per `Tcb`, unmap PTEs + flush TLB on `SYS_MUNMAP` (returning freed frames to `core.pool`), and walk PML4 `0..255` on process exit (`SYS_EXIT` / `SYS_EXIT_GROUP` / Ring-3 fault) to reclaim every user page, page-table frame, and attached native ring cleanly.
3. **Dynamic Process Creation & Reaping:** Implement `SYS_CLONE` (process / `CLONE_VFORK` / fork) or `SYS_FORK`, `SYS_EXECVE`, `SYS_WAIT4`, and basic signal status encoding (`WIFEXITED` / `WIFSIGNALED`, `SIGSEGV`, `SIGKILL`, `SIGTERM`).

*Verification Gate 7:*
- A Ring-3 task that dereferences NULL (`*(volatile int*)0 = 1`) is terminated cleanly with `SIGSEGV` while a sibling task on the same core finishes with exit `0`.
- Spawning and reaping 200+ child processes and `mmap`/`munmap` cycles returns `core.pool` frame accounting to baseline (zero physical frame leaks).

---

### Phase 8: Per-TCB File Descriptor Table, VFS, Initramfs & Interactive `musl` Shell
1. **Per-TCB `FdTable[32]`:** Replace hardcoded `fd 0..3` dispatch in `sched.lxl` with per-process open file descriptors (`Serial`, `PipeRead`, `PipeWrite`, `BlkDev`, `RamFile`, `Ext2File`, `Dir`) plus `openat`, `dup`/`dup2`/`dup3`, `pipe2`, `newfstatat`, `getdents64`, `getcwd`, `chdir`, `mkdirat`, `unlinkat`, `readv`, `faccessat`, and `rt_sigaction`/`rt_sigprocmask`.
2. **Initramfs (tar/cpio) & `tmpfs`:** Load a single Limine boot archive mounting `/bin`, `/etc`, `/dev`, `/tmp`, replacing the fixed 3-slot `mod0`/`mod1`/`mod2` module layout.
3. **Persistent Block Filesystem (`ext2` or `FAT32`):** Mount a read/write filesystem over VirtIO-Blk `vq[0]`/`vq[1]` with a core-owned block cache.

*Verification Gate 8:*
- Boot an unmodified static `musl` shell (e.g. BusyBox `ash` or static `musl` init + utilities) on QEMU/KVM, run pipelines (`ls /bin`, `echo hi > /tmp/a`, `cat /tmp/a | wc -l`) via `pipe2` + `clone`/`execve`/`wait4`, and read/write files on a persistent VirtIO-Blk filesystem.

---

### Phase 9: N-Core Scaling, Sharded `futex`, `CLONE_VM` Threads & Targeted TLB Shootdowns
1. **Generalize 2 Cores -> N Cores (`-smp 4` / `-smp 8`):** Replace static `Core0Local`/`Core1Local`/`Ring0To1`/`Ring1To0` with dynamically sized per-core arenas and an $N \times (N-1)$ SPSC ring mesh allocated from boot RAM based on Limine's MP response.
2. **Sharded Lock-Free `SYS_FUTEX`:** Route `FUTEX_WAIT`/`FUTEX_WAKE` by `hash64(physAddr) % numCores` over SPSC rings with acquire-load validation (zero spinlocks, zero `LOCK` instructions).
3. **`CLONE_VM | CLONE_THREAD` & Targeted TLB Shootdowns:** Track `tlb_cores_mask` per address space and quarantine unmapped frames until SPSC shootdown acknowledgments advance the epoch (single-core processes pay 0 IPIs).

*Verification Gate 9:*
- Unmodified static `musl` `pthread` program spawns 8 threads across `-smp 4`, stressing `pthread_mutex`/`pthread_cond` (`futex`) and concurrent `mmap`/`munmap` with 0 `LOCK` instructions in `kernel.elf`.

---

### Phase 10: Multi-Queue `virtio-net-pci`, Lock-Free TCP/IP & `epoll`
1. **Modern PCIe `virtio-net-pci`** with RSS multi-queue (1 TX/RX virtqueue + MSI-X vector per core).
2. **Lock-free per-core IPv4 / ARP / UDP / TCP stack** over pre-pinned DMA arenas with SPSC flow handoff only when required.
3. **Linux socket & event-loop syscalls:** `socket`, `bind`, `listen`, `accept4`, `connect`, `sendto`, `recvfrom`, `setsockopt`, `shutdown`, `epoll_create1`, `epoll_ctl`, `epoll_wait`, `eventfd2`, `timerfd_*`.
4. **Zero-syscall LexRing network opcodes:** `LXL_OP_NET_RECV`, `LXL_OP_NET_SEND`.

*Verification Gate 10:*
- Unmodified static `musl` HTTP server (and native zero-syscall LexRing server) serves live HTTP traffic across 2–4 cores over QEMU networking with `curl` from the host.

---

### Phase 11: Native Lexell Userspace & Compiler `--kernel` Hardening
1. **Run native Lexell ELF64 binaries (`lxlc --native`) directly in Ring 3 on LexellKernel**, including a native Lexell zero-syscall ring worker.
2. **Static call-graph cycle & stack-frame depth verifier (`< 12 KiB`)** in `lexell/compiler/bare.lxl` enforcing the 16 KiB per-core stack budget (`COMPILER_KERNEL_SPEC.md` §2.4).
3. **Direct native `--kernel` object emission** in `lexell/compiler/x64gen.lxl` (GPR-only, `-mno-red-zone`, `-mcmodel=kernel`) to eliminate the `gcc` step for kernel builds.

---

## Extended Roadmap: Linux ABI Expansion & Mainframe Reliability (`docs/MAINFRAME_ARCHITECTURE.md`)

### Phase 12 (DONE — Gate 13): Dynamic ELF64 (`PT_INTERP`), File-Backed `mmap`, & Host Linux Binaries
- `CoreLocal` expanded to 128 KiB/core (`FdTable[32]`, `CoreVfs[160]`, 2-pass POSIX ustar symlinks).
- `PT_INTERP` dynamic loader (`INTERP_BASE = 0x7e00_0000_0000`, `AT_BASE`, `AT_PHDR`, `AT_ENTRY`, `AT_UID..AT_SECURE`) + file-backed `mmap` + `MAP_FIXED` zeroing + ~18 Linux startup/FS syscalls (`statx`, `fsync`/`fdatasync`, `fcntl` locking, `sched_getaffinity`, `prctl`, `gettimeofday`, `sysinfo`, `/dev/urandom`, etc.).
- **Gate 13 verified:** Dynamic `musl` `.so` + `dlopen`, unmodified host `/usr/bin/lua` (`glibc`), and unmodified host `/usr/bin/sqlite3` (`glibc`) writing persistent `/mnt/gate13.db` (`e2fsck -fn` rc=0, `live_pages == 24`).

### Phase 13 (DONE — Gate 14): Event Multiplexing (`poll`/`select`/`epoll`/`eventfd2`), `O_NONBLOCK`, & User Signals (`rt_sigreturn`)
- Lock-free stackless `poll`/`ppoll`/`select`/`pselect6`/`epoll_create1`/`epoll_ctl`/`epoll_wait`/`epoll_pwait`/`eventfd2`, real `O_NONBLOCK` (`-EAGAIN`), `WNOHANG`, and full Ring-3 signal delivery (`rt_sigaction`, `rt_sigprocmask`, `rt_sigreturn`, `setitimer`/`alarm`, `SIGINT`/`SIGUSR1`/`SIGUSR2`/`SIGPIPE`/`SIGCHLD`/`SIGALRM`).
- **Gate 14 verified:** `O_NONBLOCK` pipes + `poll`/`select`, `eventfd2` + 12-byte packed `epoll`, live `virtio-net-pci` `epoll_wait` TCP server (`GET /epoll -> EPOLL_NET_OK`), and Ring-3 signals + `rt_sigreturn` (`live_pages == 58`).

### Phase A (DONE — Gate 15): Mainframe Structural Hooks, FRR & FFDC (`docs/MAINFRAME_ARCHITECTURE.md` §4)
1. **Task A1 (`EnclaveTag` Propagation):** 4-byte `EnclaveTag` (`kernel/wlm.lxl`: `QOS_CRITICAL_SYS`, `QOS_LATENCY_SLA`, `QOS_INTERACTIVE`, `QOS_BATCH_BG`, `flags`, `deadlineTicks`) threaded through `Tcb`, `KernelMsg` (64 B exact), `SqEntry` (64 B exact), `IoWaiter`, `fork`/`clone`/`execve`/SPSC/VirtIO.
2. **Task A2 (FRR & FFDC Crash Ring):** `kernel/ffdc.lxl` (16-entry `FfdcRing` inline in `CoreLocal`), `lxl_recover_to_scheduler` in `boot/trap.S`, task-context `rt_kernel_panic` soft-trap recovery in `boot/boot.S`, and `/proc/ffdc` readable from userspace.
3. **Task A3 (Hot-Swap & Capability Guardrails):** `CoreLocal.schemaVersion = CORE_SCHEMA_V1 (1)`, automated zero raw function-pointer verification in `verify_abi.py` (134 `_Static_assert`s), generational handle discipline, and 0 `LOCK` / 0 kernel `XMM/YMM/ZMM`.
- **Gate 15 verified:** Deliberate Ring-0 bounds trap and `panic("test frr")` (`SYS_LEXELL_TEST_SOFT_TRAP = 459`) inside children with pipes + `mmap` recovered cleanly via FRR without halting Core 0, emitted `[FFDC]`, served `/proc/ffdc`, and returned `live_pages == 22`.

### Phase 14 (DONE — Gate 16): Outbound Networking (`connect`, UDP, `127.0.0.1`, `AF_UNIX`) & Persistent `ext2` Subdirectories
- Outbound TCP `connect()` via ARP + SYN/SYN-ACK + retransmission, loopback `127.0.0.1` TCP & UDP, `AF_UNIX` `socketpair`, `getsockname`/`getpeername`/`sendmsg`/`recvmsg` (**134 Linux syscalls** + native Lexell ring/diagnostic syscalls), and persistent `ext2` nested `mkdir`/`rmdir` (`bg_used_dirs_count` + `ENOTEMPTY`).
- **Gate 16 verified:** Live outbound TCP `connect(10.0.2.2)` talking to host echo server via `sendmsg`/`recvmsg`, loopback TCP/UDP, `AF_UNIX` `socketpair` + `epoll_wait`, and nested `/mnt/work/sub/hello.txt` (`e2fsck -fn` rc=0, `live_pages == 60`).

### Phase B (ALL DONE — Gates 17–19, `docs/MAINFRAME_ARCHITECTURE.md` §5)
1. **Milestone B1 (DONE — Gate 17A):** Active Goal-Oriented WLM tiered per-core run rings (`critRing`, `interRing`, `batchRing` with 32 ms starvation floor), 8 reserved VirtIO-Blk DMA slots (`inFlight < 24` cap for `QOS_BATCH_BG`), and `SYS_LEXELL_SET_ENCLAVE (452)`.
2. **Milestone B2 (DONE — Gate 17B):** Chained SQ Channel Programs (`SQE_F_IO_LINK`, `SQE_F_PASS_LEN`, pure-GPR Castagnoli `LXL_OP_VERIFY_CRC32C` with 0 XMM/YMM), verified end-to-end with 3-SQE `BLK_READ_4K -> VERIFY_CRC32C -> PIPE_WRITE` (`io_syscalls=0`, 1 CQE/chain) and `-EBADMSG (-74)` abort on corrupt checksums (`live_pages == 22`).
3. **Milestone B3 (DONE — Gate 18):** Zero-Copy Arena Page Transfer IPC (`LXL_OP_GRANT_PAGES` with `GRANT_MODE_SHARE_RO` hardware RO page-table handoff + `GRANT_MODE_MOVE` exclusive RW transfer, `SYS_LEXELL_RECV_GRANT = 453`, `SYS_LEXELL_RELEASE_GRANT = 454`, verified with 64 KiB `SHARE_RO` + `SIGSEGV` RO probe + 32 KiB `MOVE` at `live_pages == 22`).
4. **Milestone B4 (DONE — Gate 19):** Tandem Shadow Process Pairs (`ENCLAVE_F_SHADOW_PAIR` deterministic `OP_SHADOW_CQE` teeing + `SYS_LEXELL_SHADOW_RECV = 455` + `failover_ms=0` `OP_SHADOW_PROMOTE` on Core 1 crash) and Top-of-Loop Per-Core Live Kernel Hot-Swap (`SYS_LEXELL_KEXEC_CORE = 456`, separately compiled `kernel_v2.elf` at `0xffffffff82000000`, rolling Core 1 -> Core 0 across empty 16 KiB single stack, live `uname` `"0.1.0-shared-nothing"` -> `"0.2.0-hotswap-v2"` with 64/64 streaming pipe chunks delivered and 0 dropped).
5. **Phase 11 Compiler Hardening & Zero-GCC Native Kernel Backend (DONE — Gates 20–21):**
   - **Phase 11A (Gate 20):** Static call-graph cycle detector (3-color DFS, zero recursion), indirect-call rejection, and `< 12 KiB` structural worst-case stack-depth verifier in `lexell/compiler/bare.lxl` (eliminating `sched.lxl` signal-kill cycle and large stack buffers; entry frames 24–3,288 B), plus native Lexell Ring-3 app (`userspace/lexell_native_app.lxl` exercising recursive quicksort, SHA-256, `/tmp`, persistent `ext2`, `/proc/ffdc`, `live_pages == 24`).
   - **Phase 11B (Gate 21):** Direct native `--kernel --emit-obj` GPR-only ELF64 `ET_REL` object backend in `lexell/compiler/{x64,x64gen,elf,main}.lxl` compiling the full `LexellKernel` in `0.15s` with **zero `gcc`** (`kernel_native.elf`, 0 `LOCK`, 0 `XMM/YMM/ZMM`), verified live on QEMU/KVM for 64 MiB 2-core streaming (`live_pages == 22`) and `lexell_native_app` over persistent `ext2` (`e2fsck=0`, `live_pages == 24`).

### Phases 16–20 (ALL DONE — Gates 22–25): Production Hardening, Real Userland, Benchmarks & Bare-Metal Hardware
- **Phase 16:** Switched default build scripts to zero-GCC `--emit-obj` (preserving `--emit-c` cross-check) and modularized `sched.lxl` into a 5-module acyclic DAG (`uaccess`, `fdops`, `signals`, `syscall_net`, `sched`).
- **Phase 17 (Gate 22):** Lock-free per-core Copy-on-Write `fork()` (`PTE_COW` + 64 KiB refcount table), multi-block-group + double-indirect (`i_block[13]`) `ext2` (5 MiB file on 4-group 16 MiB disk, `e2fsck=0`), and unmodified host `/usr/bin/bash` + `/usr/bin/python3` (`3.14.10` with `json`/`math`/`os` on `/mnt`, `live_pages == 24`).
- **Phase 18 (Gate 23):** `virtio-net-pci` MSI-X RX IRQ (`vector 0x30`), dynamic TCP sliding window + window-update ACKs + retransmission, unmodified host `/usr/bin/curl` (27 `.so` libs, 8 KiB HTTP in 23 ms, `live_pages == 58`), and **in-guest self-compiling + live self-hot-swapping `LexellKernel`** (`/bin/lxlc` 198 ms + `/usr/bin/as` 14 ms + `/usr/bin/ld` 12 ms + live `SYS_LEXELL_KEXEC_CORE` 1 ms → `0.3.0-self-compiled-in-guest`, `live_pages == 22 + 125`).
- **Phase 19 (Gate 24):** Zero-syscall `LXL_OP_NET_RECV`/`LXL_OP_NET_SEND` + chained `BLK_READ_4K -> VERIFY_CRC32C -> NET_SEND` (`io_syscalls=0`, `-EBADMSG` abort), live WLM P99 benchmark (unloaded 25/38 µs vs. saturated 40/59 µs under 274 batch ops), and **50/50 zero-drop HTTP 200 OK live hot-swap** across `v1 -> v2`.
- **Phase 20 (Gate 25):** Dynamic N-core SMP scaling (`MAX_CORES = 16`, 256 KiB/core boot-carved arenas, verified live on **`-smp 8`** with 12 `musl` pthreads + O(1)-bucketed futex + TLB shootdowns, `live_pages == 22`), native **PCIe NVMe** driver (`/dev/nvme0n1`, 4 × 4 KiB read/write verified on host disk), **Limine 1280×800×32 framebuffer console** (`/proc/fb`), and **PS/2 i8042 keyboard** driver (`kernel/kbd.lxl`).

---

## Hardware Driver & IOMMU User-Space Architecture (ALL DONE — Gates 26–29, `docs/DRIVER_ARCHITECTURE.md`)

**Core Mandate:** Keep Ring-0 permanently under **~25,000 LOC** (achieved: **`24,037` LOC** with all four milestones M1–M4 live-verified!) by targeting modern ring-buffer silicon natively (Tier 1) and running complex vendor drivers in **IOMMU-fenced Ring-3 processes (LexVFIO)** over zero-syscall `lexring` SPSC queues + `LXL_OP_GRANT_PAGES`.

- **Driver M1 (DONE — Gate 26 — ACPI/ECAM, PAT WC/UC, `/dev/fb0`, Multi-Queue NVMe):**
  - Limine RSDP request + static ACPI parser (`kernel/acpi.lxl`: `MADT`, `MCFG` PCIe ECAM MMIO config space `98` reads, `DMAR` `0xfed90000`, `FADT` `0x608`) + `/proc/acpi`.
  - `IA32_PAT` MSR initialization on every core (`0x0007010600070106`) for deterministic UC (MMIO) + WC (framebuffer), `PTE_MMIO` guard, Ring-3 `/dev/fb0` WC `mmap` + `FBIOGET_*SCREENINFO`, and 2-queue per-core MSI-X NVMe (`17` IRQs across Cores 0 & 1, `32 KiB` host disk verified, `live_pages=30`).
- **Driver M2 (DONE — Gate 27 — Intel VT-d IOMMU & LexVFIO Ring-3 Driver Framework):**
  - Ring-0 Intel VT-d DMA remapping (`kernel/iommu.lxl`, 409 LOC) + LexVFIO capability syscalls `460..463` (`kernel/vfio.lxl`, 796 LOC) + `/proc/pci` + MSI-X vector `0x35` (`LXL_CQE_F_IRQ`) + automatic VT-d revoke & PCIe FLR on process exit/crash.
  - Gate 27 live on QEMU `q35` + `-device intel-iommu,intremap=on`: Ring-3 NVMe Identify (`SN='VFIO0001'`) via `LXL_CQE_F_IRQ` (`0` syscalls), hardware VT-d rogue-DMA rejection (`faults=1 addr=0x200000 sid=0x0028 reason=0x05`), `SIGSEGV` → FLR → gen bump `1→2→3` → clean re-claim (`live_pages=33`).
- **Driver M3 (DONE — Gate 28 — Ring-3 IOMMU-Fenced Bare-Metal Intel `e1000e` NIC Driver):**
  - 100% Ring-3 Intel 82574L (`e1000e`) driver (`userspace/driver_m3_e1000e.c`, **0 `e1000e` LOC in Ring 0**) over LexVFIO + Core 1 app worker (`userspace/driver_m3_app.c`) exchanging RX/TX frames zero-copy via `SQE_F_GRANT_VFIO_DMA` (`GRANT_MODE_SHARE_RO`/`MOVE`), serving `6` live host UDP echoes across mid-stream `SIGKILL`/respawn (`faults=0`, `live_pages=27`, `0.43s`).
- **Driver M4 (DONE — Gate 29 — Ring-3 xHCI USB 3.x Host Controller + HID/Mass Storage):**
  - 100% Ring-3 xHCI USB 3.x host controller + USB HID boot keyboard + USB BOT mass storage (`userspace/xhci_drv.c`) over LexVFIO on QEMU `q35` + `intel-iommu` + `qemu-xhci` (`33` MSI-X IRQs, `INQUIRY`/`READ(10)`/`WRITE(10)` verified on host `usb.img`, `faults=0`, `live_pages=27`, `0.54s`). Ring 0 contains only the generic protocol-agnostic `kernel/blk3*.lxl`/`shmpin.lxl` Ring-3 block frontend and TTY injection (no USB-specific block, hub, BOT/SCSI, or boot-identity code); see `test_usb_boot.py` for the newer multi-controller/nested-hub/fail-closed identity gate.

---

## Head-to-Head Benchmarks & Bootable Pure-UEFI Appliance (ALL DONE — Gates 30–32)

- **Milestone P1 (DONE — Gate 30 + `benchmarks/run_vs_linux.py`):**
  - Calibrated `RDTSC` microbenchmark for `LXL_OP_GRANT_PAGES`: 64 KiB `SHARE_RO` = **`13 µs` P50 / `20 µs` P99** (**6.45× tighter P99** than Linux 7.3.6 `pipe()` `129 µs`, `0` B copied), 32 KiB `MOVE` = **`13 µs` P50 / `18 µs` P99** (**3.7× tighter P99** than Linux `67 µs`), `live_pages=22`.
  - Identical KVM head-to-head suite (`Linux 7.3.6` vs `LexKernel`, median of 3 runs, saved in `benchmarks/results_latest.json`): Verified 100 × 4 KiB Disk → CRC32C → TCP = `65 µs` P50 (`0` I/O syscalls/req) vs Linux `61 µs` (`3` syscalls/req); WLM saturation = `30→33 µs` P50 (`80 µs` P99). Fixed `net.lxl` unsigned ACK wraparound (`0` net Ring-0 LOC).
- **Milestone P2 (DONE — Gate 31 — AMD-Vi `IVRS`, Multi-Core LexVFIO, Self-Healing `lexinit` & RFC 2131 DHCP):**
  - Added AMD-Vi `IVRS` ACPI parser (`kernel/acpi.lxl`, unit-verified), multi-core LexVFIO MSI-X affinity (`OP_VFIO_IRQ` lock-free SPSC forwarding, `vfio_c0=25 vfio_c1=11`), PID 1 self-healing driver supervisor (`userspace/lexinit.c`), and standalone Ring-3 `e1000e_drv` (real RFC 2131 DHCP acquiring `10.0.2.15` twice across `SIGKILL` auto-respawn) + `xhci_drv` (`live_pages=27`).
- **Milestone P3 (DONE — Gate 32 — Native GPT Partition 2 `ext2` & Pure-64-bit OVMF UEFI Appliance Disk):**
  - Added GPT `"EFI PART"` Partition 2 detection in `kernel/ext2.lxl` (Ring-0 total: **`24,210` LOC**, strictly `< 25,000`), rootless FAT32 ESP generator (`scripts/make_fat32_esp.py`, EDK2 `>= 65,525` clusters compliant), and `scripts/build_uefi_disk.sh` producing an 82 MiB GPT UEFI disk (`lexell-os.img`).
  - Gate 32 verified live under **real 64-bit OVMF UEFI (`OVMF_CODE.4m.fd`, zero BIOS, zero ISO)**: Limine `BOOTX64.EFI` → `LexellKernel` → GPT Partition 2 `ext2` at LBA `71680` → `lexinit` launches `/mnt/bin/{xhci_drv,e1000e_drv}` → Core 1 MSI-X (`vfio_c1=6`) + DHCP + live UDP echoes + persistent `/mnt/uefi_boot_ok.txt` (`e2fsck -fn` rc=0, `live_pages=31`).
