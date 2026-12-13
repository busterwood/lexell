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
| **Arch Linux `/usr/bin/bash`** | Unmodified dynamic `glibc` ELF | Loops, arithmetic, subshells, COW `fork()` + `execve` pipelines with `/bin/wc -l` |
| **Arch Linux `/usr/bin/python3`** | Unmodified dynamic `glibc` ELF (`Python 3.14.10` + `libpython3.14.so.1.0`) | `import json, math, os`, reading/writing persistent `ext2` `/mnt/py_out.json` |
| **Arch Linux `/usr/bin/curl`** | Unmodified dynamic `glibc` ELF (**27 `.so` libs**, `libcurl` + `OpenSSL`) | Multi-segment 8 KiB HTTP download over `virtio-net-pci` MSI-X RX IRQs & dynamic TCP windowing (**23 ms**) |
| **Arch Linux `/usr/bin/lua`** | Unmodified dynamic `glibc` ELF (`ld-linux-x86-64.so.2`, `libc.so.6`, `libm.so.6`) | `PT_INTERP`, file-backed `mmap`, `MAP_FIXED` `.bss`, SSE/AVX math |
| **Arch Linux `/usr/bin/sqlite3`** | Unmodified dynamic `glibc` ELF (6 `.so` dependencies) | Real SQLite DB creation, `INSERT`/`SELECT`/`SUM` on `e2fsck`-clean persistent `ext2` |
| **Dynamic `musl` + `dlopen`** | Dynamically linked `musl` + custom `.so` (`ld-musl-x86_64.so.1`) | Runtime shared library loading, `statx`, `sched_getaffinity`, `sysinfo` |
| **Self-hosted `/bin/lxlc` + GNU `as`/`ld`** | Static `musl` + unmodified dynamic `glibc` | Compiles, assembles, links, and **live hot-swaps LexellKernel inside itself** in **225 ms total** |
| **8-core `pthreads` & PCIe NVMe** | Unmodified static `musl` C | 12 threads across 8 dynamic vCPUs (O(1) futex, TLB shootdowns), `/dev/nvme0n1` 4 KiB I/O, 1280×800×32 framebuffer |
| **Live TCP / HTTP & `epoll`** | Unmodified static `musl` C | 50/50 zero-drop HTTP hot-swap, outbound `connect()`, `epoll_wait`, `eventfd2`, loopback TCP/UDP, `AF_UNIX` |
| **Native Lexell apps** | `lxlc --native` ELF64 | Recursive quicksort, SHA-256, `/tmp`, persistent `ext2`, `/proc/ffdc`, zero-syscall LexRing |

---

## Built without `gcc` — and self-compiling inside itself

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-selfhost-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-selfhost-light.svg">
  <img alt="In-guest self-compiling and live self-hot-swapping pipeline: /bin/lxlc 198 ms, GNU as 14 ms, GNU ld 12 ms, SYS_LEXELL_KEXEC_CORE 1 ms for 225 ms total with zero GCC and zero reboot" src="../../docs/charts/lexkernel-selfhost-light.svg">
</picture>

Unlike C kernels where stack overflow and recursion bugs are caught only when a production server crashes, LexKernel's `--kernel` compiler target ([COMPILER_KERNEL_SPEC.md](COMPILER_KERNEL_SPEC.md)) enforces safety at compile time:

1. **Static call-graph cycle rejection:** Any direct or mutual recursion inside kernel code is a compile error.
2. **Static `< 12 KiB` stack-depth verification:** The compiler computes the structural worst-case call-chain stack depth across every kernel entry point and rejects builds that could threaten the 16 KiB single stack.
3. **Zero `gcc` native kernel compilation:** `lxlc kernel/boot.lxl -L lib --kernel --emit-obj` emits a pure-GPR, `-mno-red-zone`, `-mcmodel=kernel` ELF64 relocatable object directly in **0.15 seconds**, linked straight with `as` and `ld` — verified on KVM (**Gate 21**) with **0 `LOCK`** and **0 `XMM/YMM/ZMM`** instructions.

---

*See also: [Mainframe Reliability & Zero-Stop Architecture Spec](MAINFRAME_ARCHITECTURE.md) · [Core Architecture](ARCHITECTURE.md) · [Implementation Plan & Gate Status](../PLAN.md)*
