# Linux Binary Compatibility & Native Lexell Applications

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

A new kernel only succeeds if you can run the software you already have on day one — and incrementally opt critical services into the native zero-syscall tier. LexKernel supports **both** in the same running OS.

---

## Two execution tiers, one kernel

```mermaid
flowchart TB
    subgraph user["Ring 3 User Space (SSE / AVX Enabled with Lazy Per-TCB FPU)"]
        lin["Unmodified Linux ELF64 Binaries<br/>(Static musl • Dynamic glibc • BusyBox • Python • SQLite • pthreads)"]
        nat["Native Lexell Services (lxlc --native)<br/>(LexDB • httpd • htop • Zero-Syscall LexRing • Channel Programs)"]
    end

    lin -->|"145+ Linux x86-64 syscalls<br/>(syscall / sysretq • 82 ns getpid)"| k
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

## What Linux & Lexell software already runs unmodified today?

LexKernel implements **145+ Linux x86-64 syscalls**, static and dynamic (`PT_INTERP`) ELF64 loading, file-backed zero-copy `SHARE_RO` `mmap` and `2 MiB` `MAP_HUGETLB`, real symlinks + `#!/bin/sh` shebangs, full `/proc` virtual tree, `256` FDs per process, `256` `epoll` watches, `64` sockets with `64 KiB` sliding-window TCP, Ring-3 signal delivery (`rt_sigreturn`), 8-core `CLONE_THREAD` + lock-free `futex`, and crash-safe Ring-3 `ext4`/`ext2` (`lexfsd`).

Every item below is tested automatically on live QEMU/KVM on every build:

| Workload | Binary Type | What It Exercises |
|---|---|---|
| **Real `LexDB` (`lexdb.lxl`)** | Native Lexell (`14.85 MiB` static ELF64) | Live PostgreSQL `pgwire` v3 TCP SQL (`CREATE TABLE`, `INSERT`, `SELECT`) backed by Ring-3 `ext4` with clean `SIGTERM` WAL checkpoint (**Gate 40**) |
| **Real `httpd` (`httpd.lxl`)** | Native Lexell (`1.97 MiB` static ELF64) | Live HTTP/1.1 static file server reading `/mnt/www` from Ring-3 `ext4` (`11,131 req/s` in **Suite 8B**, **Gate 40**) |
| **100%-Lexell `busybox` & unmodified C BusyBox** | Native Lexell (`334` applets) + static C BusyBox (`410` applets) | Real symlinks, `#!/bin/sh`, `tar`/`gzip`/`awk`/`bc`/`sha256sum` pipelines on Ring-3 `ext4` producing byte-for-byte identical output (**Gates 36–37**) |
| **Native Lexell `htop --once` & `ps`/`free`/`uptime`** | Native Lexell + BusyBox | Full Linux `/proc/{stat,meminfo,loadavg,uptime,lexkernel,self,<pid>/*}` live inspection (**Gate 38**) |
| **Arch Linux `/usr/bin/bash`** | Unmodified dynamic `glibc` ELF | Loops, arithmetic, subshells, COW `fork()` + `execve` pipelines with `/bin/wc -l` |
| **Arch Linux `/usr/bin/python3`** | Unmodified dynamic `glibc` ELF (`Python 3.14` + `libpython`) | `import json, math, os`, reading/writing persistent Ring-3 `ext4`/`ext2` |
| **Arch Linux `/usr/bin/curl`** | Unmodified dynamic `glibc` ELF (**27 `.so` libs**, `libcurl` + `OpenSSL`) | Multi-segment HTTP download over `virtio-net-pci` MSI-X RX IRQs & sliding-window TCP (**23 ms**) |
| **Arch Linux `/usr/bin/lua` & `/usr/bin/sqlite3`** | Unmodified dynamic `glibc` ELF | `PT_INTERP`, file-backed `mmap`, SSE/AVX math, SQLite DB transactions passing `e2fsck -fn` |
| **Self-hosted `/bin/lxlc` + GNU `as`/`ld`** | Static `musl` + unmodified dynamic `glibc` | Compiles, assembles, links, and **live hot-swaps LexellKernel inside itself** in **225 ms total** (**Gate 23**) |
| **8-core `pthreads`, high-FD `epoll` & `256 KiB` TCP** | Unmodified static `musl` C | 12 threads on 8 vCPUs (**Gate 25**), `200` open FDs + `150` epoll watches + `24` concurrent sockets + `256 KiB` bi-directional TCP in `4 ms` (**Gate 43**) |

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
3. **Zero `gcc` native kernel compilation:** `lxlc kernel/boot.lxl -L lib --kernel --emit-obj -O` emits a pure-GPR, `-mno-red-zone`, `-mcmodel=kernel` ELF64 relocatable object directly in **~0.2 seconds**, linked straight with `as` and `ld` — verified on KVM with **0 `LOCK`** and **0 `XMM/YMM/ZMM`** instructions.

---

*See also: [Crash-Safe User-Space Storage (`lexfsd`)](STORAGE_AND_FILESYSTEMS.md) · [Tickless Idle & Cloud Guest](POWER_AND_CLOUD.md) · [Verification & Live KVM Gate Matrix](VERIFICATION_AND_GATES.md)*
