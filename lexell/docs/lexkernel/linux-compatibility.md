# Linux Binary Compatibility (211 Syscalls) & Native Execution Tiers

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md) · [Syscall Compatibility Map](syscall-compatibility.md)*

Clean-slate operating systems almost always stall on an adoption cliff: teams cannot rewrite Rust services, OpenJDK apps, Ruby/Python backends, PostgreSQL, Node.js, or Go microservices just to deploy on a safer kernel.

LexKernel implements **two execution tiers inside the same compact `74,860` code-LOC kernel** (`73,149` headless `--profile server`) — running **unmodified Linux x86-64 ELF binaries** (`glibc` dynamic and `musl`/Go static) side by side with **native Lexell services**.

```mermaid
flowchart TB
    subgraph user["User Space (SSE / AVX2 Enabled with Lazy Per-Task 1024B XSAVE64/XRSTOR64)"]
        lin["Unmodified Linux x86-64 Binaries<br/>(Rust tokio • Ruby YJIT • Python 3.14 • OpenJDK 21 • .NET 10 • Git 2.56 • Go 1.27 • PostgreSQL 18.7 • Node.js v26)"]
        nat["Native Lexell Services (import lexkernel)<br/>(LexDB on LexRing • lexplex • lexctl • httpd.lxl • BusyBox • Taskman)"]
    end

    lin -->|"211 Linux x86-64 syscalls + Ring-3 vDSO + lexrun WLM wrapper"| k
    nat -->|"27 Lexell-native syscalls (1450–1484) + LexRing DMA arenas & CQ IRQ delivery"| k

    k["LexKernel (74,860 code LOC • 19.8 KiB CoreLocal • 255-Core NUMA • EEVDF • 0 Locks)"]

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class lin cBlue
    class nat cPurple
    class k cGreen
    style user fill:none,stroke:#64748b,stroke-width:1.5px
```

---

## 1. Production Linux Runtimes Proven Live on Every Commit

With **211 supported Linux x86-64 `SYS_*` calls** (plus `27` Lexell-native syscalls `1450–1484`) — including true multi-core `clone3` / `CLONE_THREAD` with `65,536`-FD `TgidFdTable` + SPSC proxying, owner-core lock-free `futex` (`WAIT_BITSET`/`WAKE_BITSET`/`CMP_REQUEUE`/`WAKE_OP`/`set_robust_list`), full Linux `ucontext_t` + `_xstate` `SIGSEGV` register rewrite (`REG_RIP`/`REG_RSP`), `1..64` `SIGRTMIN..SIGRTMAX`, `sys_membarrier`, `inotify_{init,init1,add_watch,rm_watch}`, `MSG_PEEK` + cross-core `sendmsg`/`recvmsg`, `sendfile`, `setpriority`/`getpriority` + `ioprio_set`/`ioprio_get` wired to per-core EEVDF, verified sealed `memfd` (`MFD_ALLOW_SEALING`, `F_ADD_SEALS`/`F_GET_SEALS`, `PTE_SEALED_RO`), `AF_UNIX` `SOCK_SEQPACKET` binary IPC framing + `SCM_RIGHTS` (`MSG_CMSG_CLOEXEC`/`MSG_TRUNC`/`MSG_CTRUNC`), `MADV_DONTNEED`, child-process `seccomp-bpf` (`SYS_seccomp` 317 + `PR_SET_SECCOMP`/`PR_GET_SECCOMP`, stacked cBPF filters, `SECCOMP_RET_ERRNO`/`TRAP`/`KILL_*`, `fork`/`clone` inheritance & `execve` preservation), `2 MiB` `MAP_NORESERVE` & `MAP_32BIT`, `/sys/fs/cgroup` v2 wired to `ServiceCtx`, `32`-mount VFS (`PATH_MAX = 4,096`), `flock`/`fcntl` byte-range locks + `ext4` `xattr`, `PTE_SHARED`, `SysV shm*`, `epoll` (`EPOLLET`, `EPOLLONESHOT`, `65,536` watches), and full `1024 B` `XSAVE64`/`XRSTOR64` AVX2 state — unmodified production runtimes boot and pass automated end-to-end workloads:

| Unmodified Software | Packaging | Automated Live KVM Verification |
|---|---|---|
| **Rust (`tokio` `rt-multi-thread` + `axum` + `rustls` + `parking_lot`)** | Dynamic `glibc` ELF64 | `500/500` concurrent HTTP + TLS 1.3 requests (`114` CA roots) across `5–6` CPUs, async `ext4`, `parking_lot` contention & `51` live `LexDB` `pgwire` queries in **`2.07–2.14 s`** (**Gate 64**) |
| **Ruby `3.4.13 --yjit` & Python `3.14.10`** | Side-by-side `glibc` containers (`18` `LexCAS`-hardlinked shared files) | Ruby `--yjit` (`538k–549k` YJIT insns, `200/200` HTTP+TLS 1.3, `50/50` `ext4` `File#flock`) + Python `3.14` (`asyncio` + OpenSSL 3.5 `TLSv1.3` + `sqlite3` `50/50`, `200/200`) concurrently in **`2.34–2.45 s`** (**Gate 65**) |
| **OpenJDK `21.0.13.1` LTS (HotSpot C1/C2 + G1GC + Virtual Threads)** | Unmodified `java` + `libjvm.so` (`jlink` runtime) | Auto-sizes heap from `/sys/fs/cgroup/memory.max` (`512 MiB` cap), **`1,000/1,000` concurrent HTTP + TLS 1.3 requests** across `1,004` Virtual Threads (`EPOLLONESHOT` + multi-watcher `epfd`), `240` caught JIT implicit-null `SIGSEGV` `NullPointerException`s, `30–40` G1GC collections & `61` `LexDB` `pgwire` commits in **`3.11 s`** (**`1.22×` faster than Linux `7.3.6`**, **Gate 66**) |
| **`.NET 10.0.14` (`CoreCLR` + RyuJIT + Server GC + ASP.NET Core Kestrel)** | Unmodified self-contained `linux-x64` (`libcoreclr.so`, `libclrjit.so`, `libssl.so.3`) | CoreCLR PAL + `inotify` `FileSystemWatcher` + vDSO `clock_gettime`/`getcpu` + Ring-3 AVX-512 (`XCR0=0xE7`) + `xsaveopt64` + AP-core parallel `execve` + transparent `2 MiB` demand huge pages + Server GC (`sys_membarrier`, `GC.Collect(2)` `gen2=4`) + Tiered RyuJIT + Kestrel **`1,000/1,000` concurrent HTTP + TLS 1.3 requests** (`500` HTTP + `500` TLS 1.3) + `50` async `ext4` ops across `8` vCPUs in **`1.29 s`** (**`1.75×` faster than Linux `7.3.6`**, `live_pages=22`, `e2fsck=0`, **Gate 67**) |
| **Multi-Process Browser Sandbox** | Unmodified static `musl` parent + renderer child ELF64 | Verified sealed `memfd` (`F_SEAL_SHRINK\|GROW\|WRITE\|SEAL`, `EBUSY` on active RW `MAP_SHARED`, `EACCES` on `mprotect` via `PTE_SEALED_RO`), `AF_UNIX` `SOCK_SEQPACKET` 4-frame binary IPC + `SCM_RIGHTS` (`MSG_CMSG_CLOEXEC`, `MSG_TRUNC`, 0-byte frames), `MADV_DONTNEED` (zeroes anon `MAP_PRIVATE`, preserves `MAP_SHARED` `memfd`), and child `seccomp-bpf` blocking `socket`/`openat`-write/`fork`/`vfork`/`clone`/`execve` with `EPERM`, `SIGSYS` kill, and `execve` filter preservation in **`0.58 s`** (`live_pages=22`, **Browser Sandbox Gate**) |
| **Git `2.56.1` (`git` + `git-remote-https` + `git-http-backend`)** | Dynamic `glibc` (`44` `.so` libs + OpenSSL/libcurl) | `init`/`config`/symlinks/`#!/bin/sh` pre-commit hook, branch/`merge --no-ff`/`stash`/`rebase`, multi-threaded `pack.threads=4` `repack`/`gc`/`fsck --full --strict`, `bundle` + `file://` clones, and smart HTTPS TLS 1.3 (`X25519MLKEM768`) `clone` / `commit` / `push` / `fetch` via `git-http-backend` in **`2.60–2.69 s`** (`e2fsck=0`, **Git Gate**) |
| **Go `1.27.4` (`net/http` + JSON)** | `10.05 MiB` static ELF64 (`GOMAXPROCS=2`) | `clone3` threads, `12` parallel goroutine `/compute` requests, SHA-256 `/echo`, graceful shutdown on `ext4` in **`0.60 s`** (**Gate 53**) |
| **PostgreSQL `18.7` (`initdb` + `postgres` + `psql`)** | Dynamic `glibc` (`37` `.so` libraries) | Non-root `uid=1000` `initdb` bootstrap (`1,458` `ext4` files), multi-process `postgres` (`SysV shm` + `PTE_SHARED`), `psql` TCP `:5432` ACID transaction (`BEGIN/UPDATE/COMMIT`), clean `SIGTERM` checkpoint in **`2.42–4.74 s`** (`192k–200k` syscalls, `e2fsck=0`, **Gate 54**) |
| **Node.js `v26.14.0` (V8 JIT + `libuv`)** | `145 MiB` dynamic `glibc` ELF64 (`8` `.so` libs) | `64 GiB` `PROT_NONE` cage + RWX V8 JIT compilation (`9× /jit` prime sieve), `libuv` `epoll` + async `fs.promises` worker threads + `crypto` SHA-256 in **`0.84–1.46 s`** (**Gate 55**) |
| **[LexDB](../../../LEXDB.md) (`lexdb.lxl`)** | Native Lexell (`LXL_LEXRING=1`) | PostgreSQL `pgwire` TCP SQL + `LexRing` DMA arena & crash WAL replay (**Gate 40**) |
| **Arch Linux Userland & Lexell CLI/GUI** | Dynamic `glibc` + native Lexell | `bash`, `curl` (`27` `.so` libs + OpenSSL), `lua`, `sqlite3`, 334-applet Lexell `busybox`, `httpd.lxl`, and native `LexDesk` / `lextaskman` (**Gates 35–45 + LexDesk**) |

---

## 2. Head-to-Head Runtime Benchmarks vs. Linux 7.3.6 (Fixed 3.8 GHz)

Every unmodified runtime above is benchmarked apples-to-apples against **Linux `7.3.6`** on identical QEMU 11.1.3 / KVM virtual hardware (`-enable-kvm -cpu host`, fixed **3.8 GHz** `performance` governor with CPU boost off, identical `virtio-blk-pci` `ext4` disk images, and a single dual-OS static `musl` launcher applying matching `chroot` / UID / `cgroup2` `memory.max` caps), median of 3 runs via [`run_runtimes_vs_linux.py`](../../kernel-poc/benchmarks/run_runtimes_vs_linux.py) ([`runtime_results_latest.json`](../../kernel-poc/benchmarks/runtime_results_latest.json)):

| Unmodified Runtime Workload | VM Config | LexKernel Workload (ms) | Linux 7.3.6 Workload (ms) | Workload Ratio | LexKernel Total VM (ms) | Linux 7.3.6 Total VM (ms) | Total VM Ratio |
|---|---|---:|---:|---|---:|---:|---|
| **`.NET 10.0.14`** (Kestrel + Server GC + 1,000 HTTP/TLS 1.3 + 50 `ext4`) | 8 vCPU / 2048M | **503.6** | 882.8 | **`1.75×` faster** | **1,288.0** | 1,525.0 | **`1.18×` faster** |
| **OpenJDK 21 LTS** (G1GC + VThreads + 1,000 HTTP/TLS 1.3 + 240 NPE + LexDB) | 8 vCPU / 2048M | **1,928.6** | 2,755.6 | **`1.43×` faster** | **2,696.7** | 3,423.7 | **`1.27×` faster** |
| **Go 1.27.4** (`net/http` **25,000** reqs) | 4 vCPU / 1024M | **350.3** | 391.7 | **`1.12×` faster** | **1,052.3** | 1,030.4 | `1.02×` |
| **Node.js v26.14** (2,500 V8 JIT + 500 `fs.promises`) | 4 vCPU / 1536M | **389.5** | 416.1 | **`1.07×` faster** | **1,102.4** | 1,065.2 | `1.03×` |
| **Python 3.14.10** (`asyncio` + OpenSSL 3.5 TLS 1.3 + `sqlite3`, 200 reqs) | 4 vCPU / 1024M | **347.4** | 363.4 | **`1.05×` faster** | **1,071.7** | 1,015.5 | `1.06×` |
| **PostgreSQL 18.7** (`initdb` + `postgres` + `psql` ACID SQL) | 4 vCPU / 1024M | **552.8** | 571.9 | **`1.03×` faster** | **1,509.1** | 1,228.9 | `1.23×` |
| **Ruby 3.4 `--yjit`** (**800** HTTP/TLS 1.3 + `flock`) | 4 vCPU / 1024M | **513.1** | 528.2 | **`1.03×` faster** | **1,248.9** | 1,164.6 | `1.07×` |
| **Rust** (`tokio` + `axum` + `rustls` TLS 1.3, **1,000** reqs + LexDB) | 4 vCPU / 1024M | **468.7** | 469.2 | **`1.00×` faster** | **1,163.9** | 1,121.1 | `1.04×` |

*Performance notes:* Native LexRing services beat Linux (`LexDB` OLTP **+22% faster**, zero-copy grants **2.8–5.0× faster**, disk-to-net **1.8× faster** — see [Zero-Lock 255-Core NUMA Scaling & `LexRing` I/O](zero-lock-io.md)). On unmodified Linux runtimes, **all 8 of 8 scaled runtimes beat Linux `7.3.6`** — **`.NET 10.0.14` (`1.75×` faster workload, `1.18×` faster cold VM)**, **OpenJDK 21 LTS (`1.43×` faster workload, `1.27×` faster cold VM)**, **Go 1.27.4 (`25,000` reqs, `1.12×` faster)**, **Node.js v26.14 (`1.07×` faster)**, **Python 3.14.10 (`1.05×` faster)**, **PostgreSQL 18.7 (`1.03×` faster)**, **Ruby 3.4 `--yjit` (`1.03×` faster)**, and **Rust `tokio` (`1,000` TLS 1.3 reqs, `1.00×` faster)**. Key drivers: `19.8 KiB` hot `CoreLocal` (`CoreColdState` cold slab + Page-0 `< 640 B` trap prefix), **Elastic ("Borrowable") Service Core + SMT/L2/CCD/Hybrid topology**, microsecond `TSC_DEADLINE` sub-ms `nanosleep`/`futex`, strictly work-conserving `0`-spin FD proxy + 1-way pipelined SPSC teardown (`FD_OP_CLOSE_FD`/`FD_OP_SHUTDOWN_ASYNC`/`FD_OP_EPOLL_CTL_ASYNC`/`FD_OP_SOCK_OPT`), hysteresis-triggered lock-free socket ownership migration (`OP_SOCK_MIGRATE`), FIFO `flock` scheduling + listening-reactor worker offload, 64-byte `WaitTracker` O(1) `tzcnt` wakeups + 64-byte `AddressSpace` + unified `FD_SYNTH` & 2-tier FD table, 8-byte `WaitHead` unified O(1) push readiness, unified `CoreRpc` (`OP_RPC_ACK`) + Wait-Key `lxl_replay_syscall` (`SyscallCont` `36 → 19`), 1-message `OP_SPAWN_THREAD` handoff, 2-bit `KernelMsg.flags` (`MSG_F_URGENT`/`MSG_F_MUX_URGENT`) + in-place `onIpiWakeFromUser`, Ring-3 AVX-512 (`XCR0=0xE7`) + `xsaveopt64`, Ring-3 ELF64 vDSO (`clock_gettime` + `rdtscp` `getcpu`), active-CR3-only seqlock TLB shootdowns + local/remote `invlpg`, transparent `2 MiB` demand huge pages (including `MAP_SHARED` & `brk`), 16,384-slot lock-free HHDM `LexFsDataCache` + 64B-aligned `CoreLexFsCache` + 4-slot `execDirCache` + demand `PTE_FILE_RO`, multi-slot 2 MiB contiguous `virtio-blk` DMA + `VIRTIO_BLK_F_FLUSH` + park-and-yield `sysBlkBatch` + single-batch JBD2 v3 & per-inode `fsync`/`fdatasync`, and zero-bounce direct-SPSC loopback TCP. Every benchmark run (24/24) exits with `live_pages=22` (`0` leaked frames).

---

## 3. Three Progressive Developer Rungs

1. **Rung 1 — Unmodified Linux binaries (Day 1):** Package existing Go, Node.js, Python, or PostgreSQL Linux services straight via **`lexctl up`** or **`lexctl import oci`** (`4 ms` deduplicated deploys, `2–4 ms` failover, zero-reboot host patching) with **zero source-code changes**.
2. **Rung 2 — Zero-code WLM & sandbox opt-in (`lexrun`):** Wrap any unmodified Linux binary with **`lexrun`** to attach a WLM SLA enclave, memory cap, and dropped kernel capabilities without touching source code:
   ```bash
   lexrun --qos latency-sla --deadline-us 5000 --mem 512M --drop-caps -- /usr/bin/node app.js
   ```
3. **Rung 3 — Native Lexell SDK (`import "lexkernel"` with automatic POSIX fallback):** Drop in [LexDB](../../../LEXDB.md) or write latency-critical services in [Lexell](../../../README.md) using `lexell/lib/lexkernel.lxl` (`setEnclave`, `dropCaps`, `openRing` DMA arenas, `LexLink`). The exact same source code runs natively over `LexRing` on LexKernel and falls back automatically to standard POSIX I/O on Linux/macOS developer laptops.

→ *Full multi-team `lex.yaml` & `lexctl` walkthrough:* **[Developer Experience, `lexctl` & Multi-Team Enclaves](../lexplex/developer-experience-and-teams.md)**

---

## 4. Trade-Offs & Boundaries

- **Targeted server & sandbox syscall surface (211 syscalls, not desktop legacy):** LexKernel implements the modern x86-64 server and process-sandbox ABI needed by Rust, Ruby, Python, OpenJDK, .NET CoreCLR, Git, Go, V8, PostgreSQL, browser renderers (`memfd` sealing, `SOCK_SEQPACKET`, `SCM_RIGHTS`, `seccomp-bpf`), and POSIX tools — intentionally omitting legacy 32-bit `ia32` emulation, `io_uring` kernel complexity (native apps use simpler, lock-free `LexRing`), and Linux-specific `ebpf`/netfilter subsystems.
- **Complete syscall map:** See **[LexKernel Linux x86-64 Syscall Compatibility Map](syscall-compatibility.md)** for the full generated Linux x86-64 ABI compatibility table (`211` supported Linux syscalls + `27` Lexell-native syscalls `1450–1484`), `-ENOSYS` behavior on unhandled calls, and native alternatives (`LexRing`, `lexfsd`, `SYS_LEXELL_KEXEC_CORE`, `SYS_LEXELL_WATCH_ATTACH`, etc.).

```bash
python3 lexell/kernel-poc/tests/test_server_software.py
python3 lexell/kernel-poc/tests/test_languages.py
python3 lexell/kernel-poc/tests/test_git.py
python3 lexell/kernel-poc/tests/test_browser_sandbox.py
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py
```

*Next: [Tickless Idle, Sub-Millisecond Cloud Boot & Built-In `LexVM` Virtualization →](power-cloud-and-vm.md)*
