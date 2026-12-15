# Linux Binary Compatibility (194 Syscalls) & Native Execution Tiers

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md) · [Syscall Compatibility Map](syscall-compatibility.md)*

Clean-slate operating systems almost always stall on an adoption cliff: teams cannot rewrite PostgreSQL, Node.js, Go microservices, Python scripts, and CLI tooling just to deploy on a safer kernel.

LexKernel implements **two execution tiers inside the same `< 37,000`-LOC kernel** — running **unmodified Linux x86-64 ELF binaries** (`glibc` dynamic and `musl`/Go static) side by side with **zero-syscall native Lexell services**.

```mermaid
flowchart TB
    subgraph user["User Space (SSE / AVX2 Enabled with Lazy Per-Task 1024B XSAVE64/XRSTOR64)"]
        lin["Unmodified Linux x86-64 Binaries<br/>(Go 1.27 • PostgreSQL 18.7 • Node.js v26 • Python 3.14 • Bash • curl • SQLite)"]
        nat["Native Lexell Services (import lexkernel)<br/>(LexDB on LexRing • lexplex • lexctl • httpd.lxl • BusyBox • Taskman)"]
    end

    lin -->|"194 Linux x86-64 syscalls + lexrun WLM wrapper<br/>(syscall / sysretq • 81 ns getpid)"| k
    nat -->|"Shared SQ/CQ rings + 2 MiB DMA arena<br/>(0 I/O syscalls under load + Chained Pipelines)"| k

    k["LexKernel (36,280 LOC • Shared-Nothing 64-Core • 0 Locks • 16 KiB Stack/Core)"]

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

With **194 Linux x86-64 `SYS_*` calls** — including `clone3` multi-threading across cores, shared `CLONE_FILES`, `futex` timeouts, demand-paged `sigaltstack` + full `1024 B` `XSAVE64`/`XRSTOR64` AVX2 YMM signal & context-switch preservation, `PTE_SHARED` zero-copy cross-`fork()` memory, SysV `shmget`/`shmat`, `AF_UNIX` stream sockets, `epoll` (`EPOLLET`), `timerfd_*`, `memfd_create`, `64 GiB` `PROT_NONE` V8 JIT cages, `MADV_DONTNEED`, dynamic `PT_INTERP` (`ld-linux-x86-64.so.2`), real `uid`/`gid` credentials, and a rich `/proc` tree — unmodified production runtimes boot and pass automated end-to-end workloads:

| Unmodified Software | Packaging | Automated Live KVM Verification |
|---|---|---|
| **Go `1.27.4` (`net/http` + JSON)** | `10.05 MiB` static ELF64 (`GOMAXPROCS=2`) | `clone3` threads, `12` parallel goroutine `/compute` requests, SHA-256 `/echo`, graceful shutdown on `ext4` in **`0.60 s`** (**Gate 53**) |
| **PostgreSQL `18.7` (`initdb` + `postgres` + `psql`)** | Dynamic `glibc` (`37` `.so` libraries) | Non-root `uid=1000` `initdb` bootstrap (`1,458` `ext4` files), multi-process `postgres` (`SysV shm` + `PTE_SHARED`), `psql` TCP `:5432` ACID transaction (`BEGIN/UPDATE/COMMIT`), clean `SIGTERM` checkpoint in **`4.74 s`** (`192,632` syscalls, `e2fsck=0`, **Gate 54**) |
| **Node.js `v26.14.0` (V8 JIT + `libuv`)** | `145 MiB` dynamic `glibc` ELF64 (`8` `.so` libs) | `64 GiB` `PROT_NONE` cage + RWX V8 JIT compilation (`9× /jit` prime sieve), `libuv` `epoll` + async `fs.promises` worker threads + `crypto` SHA-256 in **`1.46 s`** (**Gate 55**) |
| **[LexDB](../../../LEXDB.md) (`lexdb.lxl`)** | Native Lexell (`LXL_LEXRING=1`) | PostgreSQL `pgwire` TCP SQL + crash WAL replay (**Gate 40**); **`46,468 QPS`** OLTP (**+22% faster than Linux 7.3.6**, **Suite 7A**) |
| **Arch Linux Userland & Lexell CLI/GUI** | Dynamic `glibc` + native Lexell | `bash`, `python3` (`3.14`), `curl` (`27` `.so` libs + OpenSSL), `lua`, `sqlite3`, 334-applet Lexell `busybox`, `httpd.lxl`, and graphical `/dev/fb0` `lextaskman` (**Gates 35–45**) |

---

## 2. Three Progressive Developer Rungs

1. **Rung 1 — Unmodified Linux binaries (Day 1):** Package existing Go, Node.js, Python, or PostgreSQL Linux services straight via **`lexctl up`** or **`lexctl import oci`** (`4 ms` deduplicated deploys, `2–4 ms` failover, zero-reboot host patching) with **zero source-code changes**.
2. **Rung 2 — Zero-code WLM & sandbox opt-in (`lexrun`):** Wrap any unmodified Linux binary with **`lexrun`** to attach a WLM SLA enclave, memory cap, and dropped kernel capabilities without touching source code:
   ```bash
   lexrun --qos latency-sla --deadline-us 5000 --mem 512M --drop-caps -- /usr/bin/node app.js
   ```
3. **Rung 3 — Native Lexell SDK (`import "lexkernel"` with automatic POSIX fallback):** Drop in [LexDB](../../../LEXDB.md) or write latency-critical services in [Lexell](../../../README.md) using `lexell/lib/lexkernel.lxl` (`setEnclave`, `dropCaps`, `openRing` with `readVerifiedBlock` / `sendVerifiedFilePage`, `shareReadOnly`, `LexLink`). The exact same source code runs natively over `LexRing` on LexKernel and falls back automatically to standard POSIX I/O on Linux/macOS developer laptops.

→ *Full multi-team `lex.yaml` & `lexctl` walkthrough:* **[Developer Experience, `lexctl` & Multi-Team Enclaves](../lexplex/developer-experience-and-teams.md)**

---

## 3. Trade-Offs & Boundaries

- **Targeted server syscall surface (194 syscalls, not desktop legacy):** LexKernel implements the modern x86-64 server ABI needed by Go, JVM/V8-style JITs, PostgreSQL, Python, and POSIX tools — intentionally omitting legacy 32-bit `ia32` emulation, `io_uring` kernel complexity (native apps use simpler, lock-free `LexRing`), and Linux-specific `ebpf`/netfilter subsystems.
- **Complete syscall map:** See **[LexKernel Linux x86-64 Syscall Compatibility Map](syscall-compatibility.md)** for all 386 Linux x86-64 ABI calls marked supported or unsupported, the `-ENOSYS` behavior on unhandled calls, known Lexell-native number collisions, and native alternatives (`LexRing`, `lexfsd`, `SYS_LEXELL_KEXEC_CORE`, etc.).

```bash
python3 lexell/kernel-poc/tests/test_server_software.py
```

*Next: [Tickless Idle, Sub-Millisecond Cloud Boot & Built-In `LexVM` Virtualization →](power-cloud-and-vm.md)*
