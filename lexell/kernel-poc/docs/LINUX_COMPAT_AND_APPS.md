# Linux Binary Compatibility & Native Lexell Applications

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

A new kernel only succeeds if you can run the software you already have on day one — and incrementally opt critical services into the native zero-syscall tier. LexKernel supports **both** in the same running OS.

---

## Two execution tiers, one kernel

```mermaid
flowchart TB
    subgraph user["Ring 3 User Space (SSE / AVX Enabled with Lazy Per-TCB FPU)"]
        lin["Unmodified Linux ELF64 Binaries<br/>(Go 1.27 • PostgreSQL 18.7 • Node.js 26 • BusyBox • Python • SQLite • pthreads)"]
        nat["Native Lexell Services (lxlc --native)<br/>(LexDB on LexRing • httpd • htop • Zero-Syscall LexRing • Channel Programs)"]
    end

    lin -->|"214 Linux x86-64 syscalls<br/>(syscall / sysretq • 81–90 ns getpid)"| k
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

LexKernel implements **214 Linux x86-64 syscalls** (`clone3`, multi-core `CLONE_THREAD` + `65,536`-FD `TgidFdTable`, owner-core lock-free `futex`, `ucontext_t` + AVX2 `SIGSEGV`, `1..64` `SIGRTMIN..SIGRTMAX`, `sys_membarrier`, `inotify_{init,init1,add_watch,rm_watch}`, `MSG_PEEK` + cross-core `sendmsg`/`recvmsg`, verified sealed `memfd_create` (`MFD_ALLOW_SEALING`, `F_ADD_SEALS`/`F_GET_SEALS`, `PTE_SEALED_RO`), `AF_UNIX` `SOCK_SEQPACKET` binary IPC framing + `SCM_RIGHTS` (`MSG_CMSG_CLOEXEC`/`MSG_TRUNC`/`MSG_CTRUNC`), `seccomp` (317) + `prctl(PR_SET_SECCOMP/PR_GET_SECCOMP)` cBPF filters, `timerfd_*`, SysV `shm*`, `PTE_SHARED` cross-`fork()` shared memory, `MAP_NORESERVE`/`MAP_32BIT`/`MADV_DONTNEED`, `TCP_NODELAY`/`SO_ERROR`/`SHUT_WR`, `capget`, `sysinfo`, `close_range`, `copy_file_range`, `flock`/`fcntl` byte-range locks, `ext4` `xattr`, `4,096`-byte `LexFs` paths), static and dynamic (`PT_INTERP`) ELF64 loading up to `256 MiB`, `64 GiB` `PROT_NONE` virtual reservations + zero-copy `SHARE_RO` `mmap` and `2 MiB` `MAP_HUGETLB`, real per-TCB `uid`/`gid` credentials, `/proc` + `/sys/fs/cgroup` v2 virtual trees, **`64`-core SMP** with `N×N` SPSC mesh, RAM-scaled slabs up to **`4,096` tasks & `16,384` sockets/core**, **`65,536` FDs/process**, **`65,536` `epoll` watches**, `64 KiB` sliding-window TCP, `AF_UNIX` `SOCK_STREAM`/`SOCK_SEQPACKET` servers, and crash-safe 32-mount Ring-3 `ext4`/`ext2` (`lexfsd`).

For all 386 Linux x86-64 ABI calls — supported/unsupported status, `-ENOSYS` behavior, number collisions, and native alternatives — see the **[LexKernel Linux x86-64 Syscall Compatibility Map](../../docs/lexkernel/syscall-compatibility.md)**.

Every item below is tested automatically on live QEMU/KVM on every build:

| Workload | Binary Type | What It Exercises |
|---|---|---|
| **Unmodified Rust (`tokio` `rt-multi-thread` + `axum` + `rustls`)** | Dynamic `glibc` ELF64 | `500/500` HTTP + TLS 1.3 requests (`114` CA roots) across `5–6` CPUs, `parking_lot`, async `ext4`, `51` `LexDB` `pgwire` queries in **`2.14 s`** (**Gate 64**) |
| **Unmodified Ruby `3.4 --yjit` & Python `3.14`** | Dynamic `glibc` (`18` `LexCAS` hardlinks) | Ruby `--yjit` (`538k+` YJIT insns, `50/50` `ext4` `flock`, `200/200` HTTP+TLS 1.3) + Python `3.14` (`asyncio` + OpenSSL 3.5 `TLSv1.3` + `sqlite3` `50/50`, `200/200`) in **`2.34–2.45 s`** (**Gate 65**) |
| **Unmodified OpenJDK `21` LTS (HotSpot C1/C2 + G1GC)** | Unmodified `java` + `libjvm.so` (`jlink`) | `/sys/fs/cgroup/memory.max` auto-sizing, `1,000/1,000` HTTP + TLS 1.3 Virtual Threads, `240` caught JIT NPE `SIGSEGV`, `30–34` G1GC, `61` `LexDB` commits in **`7.94–10.27 s`** (**Gate 66**) |
| **Unmodified `.NET 10.0.14` (`CoreCLR` + ASP.NET Core Kestrel)** | Self-contained `linux-x64` (`libcoreclr.so`, `libclrjit.so`, `libssl.so.3`) | CoreCLR PAL, `inotify` `FileSystemWatcher`, vDSO `clock_gettime`/`getcpu`, Ring-3 AVX-512 + `xsaveopt64`, AP-core `execve` spreading, transparent `2 MiB` demand huge pages, Tiered RyuJIT, Server GC (`sys_membarrier`, `gen2=4`), Kestrel `1,000/1,000` HTTP + TLS 1.3 + `50` async `ext4` ops across `8` vCPUs in **`1.29 s`** (**`1.75×` faster than Linux `7.3.6`**, **Gate 67**) |
| **Multi-Process Browser Sandbox** | Unmodified static `musl` parent + renderer child ELF64 | Verified sealed `memfd` (`F_SEAL_SHRINK\|GROW\|WRITE\|SEAL`, `EBUSY` on RW `MAP_SHARED`, `PTE_SEALED_RO` `mprotect` guard), `AF_UNIX` `SOCK_SEQPACKET` 4-frame binary IPC + `SCM_RIGHTS` (`MSG_CMSG_CLOEXEC`, `MSG_TRUNC`), `MADV_DONTNEED` anon zeroing + shared `memfd` preservation, and child `seccomp-bpf` (`SYS_seccomp` 317 + `PR_SET_SECCOMP`) blocking `socket`/`openat`-write/`fork`/`vfork`/`clone`/`execve` with `EPERM`, `SIGSYS` kill & `execve` preservation in **`0.58 s`** (**Browser Sandbox Gate**) |
| **Unmodified Git `2.56.1` (`git` + `git-remote-https` + `git-http-backend`)** | Dynamic `glibc` (`44` `.so` libs + OpenSSL/libcurl) | `#!/bin/sh` pre-commit hook on chrooted `ext4`, symlinks, branch/`merge --no-ff`/`stash`/`rebase`, multi-threaded `pack.threads=4` `repack`/`gc`/`fsck --full --strict`, `bundle` + `file://` clones, and smart HTTPS TLS 1.3 `clone` / `commit` / `push` / `fetch` via `git-http-backend` in **`2.60–2.69 s`** (`e2fsck=0`, **Git Gate**) |
| **Unmodified Go 1.27 (`net/http` + JSON)** | Static `CGO_ENABLED=0` Go `1.27.4` (`10 MiB` ELF64) | `GOMAXPROCS=2`, `clone3`, shared `CLONE_FILES`, `futex` timeouts, `sigaltstack`, sparse `munmap`/`MADV_DONTNEED`, 12 parallel goroutine compute + SHA-256 `/echo` + graceful shutdown in **`0.60 s`** (**Gate 53**) |
| **Unmodified PostgreSQL 18.7 (`initdb` + `postgres` + `psql`)** | Dynamic `glibc` (`37` shared libs + `/usr/share/postgresql`) | Non-root `uid=1000`, `initdb` catalog bootstrap on Ring-3 `ext4`, multi-process `postgres` with `PTE_SHARED` + SysV `shm*` + `AF_UNIX` + TCP `:5432`, `psql` ACID transaction (`BEGIN/CREATE/INSERT/UPDATE/COMMIT/SELECT`), `SIGTERM` checkpoint shutdown (`192,632` syscalls, `e2fsck=0`, **`4.74 s`**, **Gate 54**) |
| **Unmodified Node.js v26.14.0 (V8 JIT + `libuv`)** | Dynamic `glibc` (`145 MiB` ELF64 + `8` shared libs) | `256 MiB` `REQ_EXECVE`, V8 `4 GiB+` `PROT_NONE` cage + RWX/W^X JIT `mprotect`, `libuv` `epoll` + async `fs.promises` worker pool, `crypto` SHA-256, `capget`/`sysinfo`/`/proc/cpuinfo`, `9×` JIT prime sieve + graceful shutdown in **`1.46 s`** (**Gate 55**) |
| **Real `LexDB` (`lexdb.lxl`)** | Native Lexell (`LXL_LEXRING=1` native backend) | Live PostgreSQL `pgwire` v3 TCP SQL (`CREATE TABLE`, `INSERT`, `SELECT`) on Ring-3 `ext4` + raw `LexRing` `SIGKILL` WAL replay (**Gate 40**); **`46,468 QPS`** verified OLTP (**+22% over Linux 7.3.6**, **Suite 7**) |
| **Real `httpd` (`httpd.lxl`)** | Native Lexell (`1.97 MiB` static ELF64) | Live HTTP/1.1 static file server reading `/mnt/www` from Ring-3 `ext4` (**Gate 40**, **Suite 8B**) |
| **100%-Lexell `busybox` & unmodified C BusyBox** | Native Lexell (`334` applets) + static C BusyBox (`410` applets) | Real symlinks, `#!/bin/sh`, `tar`/`gzip`/`awk`/`bc`/`sha256sum` pipelines on Ring-3 `ext4` producing byte-for-byte identical output (**Gates 36–37**) |
| **Native Lexell `htop --once` & `ps`/`free`/`uptime`** | Native Lexell + BusyBox | Full Linux `/proc/{stat,meminfo,loadavg,uptime,cpuinfo,lexkernel,self,<pid>/*}` live inspection (**Gate 38**) |
| **Arch Linux `/usr/bin/bash`** | Unmodified dynamic `glibc` ELF | Loops, arithmetic, subshells, COW `fork()` + `execve` pipelines with `/bin/wc -l` |
| **Arch Linux `/usr/bin/python3`** | Unmodified dynamic `glibc` ELF (`Python 3.14` + `libpython`) | `import json, math, os`, reading/writing persistent Ring-3 `ext4`/`ext2` |
| **Arch Linux `/usr/bin/curl`** | Unmodified dynamic `glibc` ELF (**27 `.so` libs**, `libcurl` + `OpenSSL`) | Multi-segment HTTP download over `virtio-net-pci` MSI-X RX IRQs & sliding-window TCP (**23 ms**) |
| **Arch Linux `/usr/bin/lua` & `/usr/bin/sqlite3`** | Unmodified dynamic `glibc` ELF | `PT_INTERP`, file-backed `mmap`, SSE/AVX math, SQLite DB transactions passing `e2fsck -fn` |
| **Self-hosted `/bin/lxlc` + GNU `as`/`ld`** | Static `musl` + unmodified dynamic `glibc` | Compiles, assembles, links, and **live hot-swaps LexellKernel inside itself** in **225 ms total** (**Gate 23**) |
| **16-core `pthreads`, 331 sockets & 512 VIP routes** | Unmodified static `musl` C | 16 vCPUs online (`apReadyMask=0xffff`, **Gate 58A**), `331` concurrent TCP sockets + `512` O(1) VIP routes over `LexWire` (**Gate 58B**), `200` open FDs + `150` epoll watches + `256 KiB` TCP in `4 ms` (**Gate 43**) |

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
