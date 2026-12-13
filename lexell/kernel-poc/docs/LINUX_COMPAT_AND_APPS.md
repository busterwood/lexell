# Linux Binary Compatibility & Native Lexell Applications

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

A new kernel only succeeds if you can run the software you already have on day one — and incrementally opt critical services into the native zero-syscall tier. LexKernel supports **both** in the same running OS.

---

## Two execution tiers, one kernel

```mermaid
flowchart TB
    subgraph user["Ring 3 User Space (SSE / AVX Enabled with Lazy Per-TCB FPU)"]
        lin["Unmodified Linux ELF64 Binaries<br/>(Static musl • Dynamic glibc • Lua • SQLite • pthreads)"]
        nat["Native Lexell Services (lxlc --native)<br/>(Zero-Syscall LexRing • Channel Programs • WLM Enclaves)"]
    end

    lin -->|"134 Linux x86-64 syscalls<br/>(syscall / sysretq)"| k
    nat -->|"Shared SQ/CQ rings + 2 MiB DMA arena<br/>(0 syscalls under load)"| k

    k["LexKernel (Shared-Nothing • 0 Locks • 16 KiB Stack/Core • Acyclic < 12 KiB Verified)"]

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class lin cBlue
    class nat cPurple
    class k cGreen
    style user fill:none,stroke:#64748b,stroke-width:1.5px
```

---

## What Linux software already runs unmodified today?

LexKernel implements **134 Linux x86-64 syscalls** plus a full static and dynamic (`PT_INTERP`) ELF64 loader, file-backed `mmap` (`MAP_PRIVATE` / `MAP_FIXED`), `ext2` persistence, `tmpfs` + POSIX `ustar` `initramfs`, `poll`/`select`/`epoll`/`eventfd2`, Ring-3 signal delivery (`rt_sigreturn`), 4-core `CLONE_THREAD` + lock-free `futex`, and a lock-free IPv4/ARP/ICMP/TCP/UDP/`AF_UNIX` stack.

Every item below is tested automatically on live QEMU/KVM on every build:

| Workload | Binary Type | What It Exercises |
|---|---|---|
| **Arch Linux `/usr/bin/lua`** | Unmodified dynamic `glibc` ELF (`ld-linux-x86-64.so.2`, `libc.so.6`, `libm.so.6`) | `PT_INTERP`, file-backed `mmap`, `MAP_FIXED` `.bss`, SSE/AVX math |
| **Arch Linux `/usr/bin/sqlite3`** | Unmodified dynamic `glibc` ELF (6 `.so` dependencies) | Real SQLite DB creation, `INSERT`/`SELECT`/`SUM` on `e2fsck`-clean persistent `ext2` |
| **Dynamic `musl` + `dlopen`** | Dynamically linked `musl` + custom `.so` (`ld-musl-x86_64.so.1`) | Runtime shared library loading, `statx`, `sched_getaffinity`, `sysinfo` |
| **Self-hosted `/bin/lxlc`** | Static `musl` Lexell compiler | Compiles `.lxl` + stdlib into a 27 KiB native ELF64 binary in **27 ms inside LexellKernel**, then executes it |
| **Multi-core `pthreads`** | Unmodified static `musl` C | 6 threads across 4 vCPUs, `pthread_mutex`/`pthread_cond` (`futex`), targeted TLB shootdowns |
| **Live TCP / HTTP & `epoll`** | Unmodified static `musl` C | Inbound HTTP server, outbound `connect()` to host, `epoll_wait`, `eventfd2`, loopback TCP/UDP, `AF_UNIX` `socketpair` |
| **Interactive POSIX shell** | Static `musl` `mini_sh` + `ls`/`cat`/`wc` | COM1 TTY line discipline, `fork`/`execve`/`wait4`, pipes, `/proc/ffdc` |
| **Native Lexell apps** | `lxlc --native` ELF64 | Recursive quicksort, SHA-256, `/tmp`, persistent `ext2`, `/proc/ffdc` |

---

## Built without `gcc` — and mathematically stack-checked

Unlike C kernels where stack overflow and recursion bugs are caught only when a production server crashes, LexKernel's `--kernel` compiler target ([COMPILER_KERNEL_SPEC.md](COMPILER_KERNEL_SPEC.md)) enforces safety at compile time:

1. **Static call-graph cycle rejection:** Any direct or mutual recursion inside kernel code is a compile error.
2. **Static `< 12 KiB` stack-depth verification:** The compiler computes the structural worst-case call-chain stack depth across every kernel entry point and rejects builds that could threaten the 16 KiB single stack.
3. **Zero `gcc` native kernel compilation:** `lxlc kernel/boot.lxl -L lib --kernel --emit-obj` emits a pure-GPR, `-mno-red-zone`, `-mcmodel=kernel` ELF64 relocatable object directly in **0.15 seconds**, linked straight with `as` and `ld` — verified on KVM (**Gate 21**) with **0 `LOCK`** and **0 `XMM/YMM/ZMM`** instructions.

---

*See also: [Mainframe Reliability & Zero-Stop Architecture Spec](MAINFRAME_ARCHITECTURE.md) · [Core Architecture](ARCHITECTURE.md) · [Implementation Plan & Gate Status](../PLAN.md)*
