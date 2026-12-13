# LexKernel

**A new x86-64 operating system kernel that brings mainframe uptime, zero-reboot live upgrades, and guaranteed latency SLAs to commodity cloud & bare-metal servers — while still running unmodified Linux binaries.**

LexKernel is **not** a Linux fork, a container runtime, or a unikernel that forces you to rewrite your stack. It is a clean-slate, **shared-nothing, single-stack-per-core** kernel written in [Lexell](README.md), compiled directly to x86-64 machine code with **zero `gcc`**, **zero locks**, **zero kernel threads**, and **zero heap allocation inside Ring 0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Side-by-side comparison of Traditional Monolithic Linux vs LexKernel across fault isolation, live upgrades, locks, utilization, stacks, and I/O" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## Why should I care? (Why not just stick with Linux?)

Linux won the world because it was good enough everywhere — and because cloud teams learned to work around its limits by **over-provisioning hardware and rebooting machines when things go wrong**.

Those workarounds have a real bill attached to them:

- **You pay for twice the servers you need.** Production Linux fleets routinely autoscale at **50%–60% CPU** because beyond that point, kernel background threads (`[kworker]`), RCU stalls, lock contention, and priority-blind disk queues cause P99.9 latency to fall off a cliff.
- **One kernel bug takes down the whole machine.** In a monolithic kernel with shared mutable pointers and hundreds of suspended kernel threads, a single bounds error or null dereference panics the OS and drops every connection on every core.
- **Security patches mean rolling reboots.** Linux live-patching is fragile because hundreds of kernel threads are frozen mid-function on deep C call stacks inside old code. So most organizations drain traffic, reboot nodes, and accept the operational churn.
- **High-throughput apps fight the kernel on every I/O.** Databases and proxies bounce across the Ring 3 ↔ Ring 0 syscall boundary thousands of times per second just to read a block, verify a checksum, and forward bytes.

Fifty years ago, mainframes (IBM System/360 → z/OS, AS/400, Tandem NonStop) solved these exact problems because **rebooting was unacceptable and running expensive hardware at 50% was unthinkable**. LexKernel takes those proven mainframe principles and builds them natively into a modern x86-64 kernel — without mainframe hardware prices and without abandoning Linux software.

---

## Six things LexKernel offers that Linux fundamentally cannot

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-pillars-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-pillars-light.svg">
  <img alt="The six capabilities that set LexKernel apart: WLM Enclaves, FRR + FFDC, Channel Programs, Zero-Copy Grants, Live Hot-Swap, and Linux + Lexell compatibility" src="lexell/docs/charts/lexkernel-pillars-light.svg">
</picture>

### 1. A kernel fault kills one request — not the server
In LexKernel, each CPU core owns its own memory pool, file tables, queues, and a **single 16 KiB kernel stack**. Nothing is shared by pointer across cores. If a checked bounds trap or assertion fires while servicing a syscall, LexKernel's **Functional Recovery Routine (FRR)** captures a complete binary diagnostic record into `/proc/ffdc`, closes that task's file descriptors cleanly, reclaims its memory, resets the 16 KiB stack to empty, and keeps every other process and connection running.
→ Deep dive: **[Zero-Downtime Reliability, FRR, FFDC & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)**

### 2. Upgrade the running kernel in milliseconds — zero reboot, zero dropped connections
Because there are **no kernel threads sleeping on old call stacks**, every core's stack is 100% empty at the top of its scheduler loop, and all state lives in one flat, schema-versioned `CoreLocal` struct with **zero raw function pointers**. To patch the kernel, LexKernel maps `kernel_v2.elf` into memory, validates the schema version, and rolls cores over one by one at that empty boundary.

```mermaid
sequenceDiagram
    participant App as Running App & Streaming Pipe
    participant C0 as Core 0 (kernel v1 → v2)
    participant C1 as Core 1 (kernel v1 → v2)

    App->>C0: uname() → "0.1.0-shared-nothing"
    Note over App: Child process actively streaming 64 pipe chunks...
    App->>C0: SYS_LEXELL_KEXEC_CORE("/boot/kernel_v2.elf")
    C0->>C0: Map v2 ELF @ 0xffffffff82000000 & verify schemaVersion == 1
    C0->>C1: OP_HOTSWAP_CORE (over lock-free SPSC ring)
    C1->>C1: Empty stack → switch MSR_LSTAR → jump to v2
    C1-->>C0: OP_HOTSWAP_ACK
    C0->>C0: Patch IDT 0x20/0x30 + MSR_LSTAR → jump to v2
    C0-->>App: Returns 0 to exact same PID & open FDs
    App->>C0: uname() → "0.2.0-hotswap-v2"
    Note over App: Pipe finishes 64/64 chunks — 0 dropped bytes, 0 reboot
```

### 3. Protect latency SLAs even when background work saturates the box
Linux `cgroups` cap CPU percentages, but once a disk read or packet enters the kernel, priority context is lost and background bulk writes clog the hardware queue. LexKernel attaches a 4-byte **`EnclaveTag`** (`CRITICAL_SYS`, `LATENCY_SLA`, `INTERACTIVE`, `BATCH_BG`) to every task, inter-core message, and disk DMA request:
- Three lock-free per-core run rings strictly prioritize SLA work while preventing batch starvation.
- **8 of 32 hardware DMA slots are permanently reserved** for SLA and interactive traffic — background batch writes can never fill the drive queue.

### 4. Zero locks, zero kernel threads, zero syscalls under load
The entire compiled `kernel.elf` binary is statically checked on every build to contain **0 atomic `LOCK` instructions** and **0 kernel SIMD/XMM instructions**. Cross-core communication uses cache-line-isolated SPSC rings with plain x86-64 acquire/release loads and stores.

For native services like [LexDB](LEXDB.md), LexKernel goes further with IBM System/360-style **Chained Channel Programs** and AS/400-style **Zero-Copy Page Grants**:

```mermaid
flowchart LR
    u["Native App (Ring 3)<br/>0 syscalls under load"] -->|"Write 3 linked SQEs<br/>to shared ring"| s1
    subgraph ring0["Core Event Loop & MSI-X IRQ (Zero Ring-3 Round-Trips)"]
        s1["SQE 0: BLK_READ_4K<br/>DMA into pinned arena"] -->|"IO_LINK"| s2["SQE 1: VERIFY_CRC32C<br/>Pure-GPR checksum"]
        s2 -->|"Valid ✓"| s3["SQE 2: PIPE_WRITE /<br/>GRANT_PAGES / NET_SEND"]
        s2 -.->|"Bit-rot ✕<br/>Abort chain"| err["Single CQE: -EBADMSG<br/>0 corrupt bytes sent"]
    end
    s3 -->|"1 final CQE"| u

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cRed fill:#b91c1c,stroke:#991b1b,color:#ffffff
    class u cBlue
    class s1,s2 cPurple
    class s3 cGreen
    class err cRed
    style ring0 fill:none,stroke:#6d28d9,stroke-width:2px
```

→ Deep dive: **[Zero-Lock Performance, WLM Enclaves, Channel Programs & Page Grants](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)**

### 5. Sub-millisecond Shadow Process Pairs for mission-critical services
Inspired by Tandem NonStop, a native service can opt into `ENCLAVE_F_SHADOW_PAIR`. Every completion posted to the primary on Core 1 is deterministically teed across a lock-free ring to a hot standby on Core 0. If the primary faults, the standby promotes immediately — live-verified on KVM with **0 ms tick failover delta**.

### 6. Keep your existing Linux software — upgrade only what matters
You do not have to throw away your existing tools to adopt LexKernel. LexKernel runs **unmodified Linux x86-64 ELF binaries** — both static `musl` and dynamically linked `glibc` programs — right alongside native zero-syscall Lexell services.
- **Already running live on KVM today:** unmodified Arch Linux `/usr/bin/lua`, unmodified Arch Linux `/usr/bin/sqlite3` on persistent `ext2`, static & dynamic `musl` `.so` (`dlopen`), 4-core `pthreads`, `epoll` TCP/HTTP servers, outbound TCP/UDP/`AF_UNIX`, and self-hosted `/bin/lxlc` compiling native binaries inside the guest in **27 ms**.
→ Deep dive: **[Linux Binary Compatibility & Native Lexell Apps](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)**

---

## Side-by-side summary

| Capability | Traditional Linux | LexKernel |
|---|---|---|
| **Fault blast radius (Ring-0 trap)** | Kernel panic (whole host down) | **1 task terminated**, `/proc/ffdc` logged, OS stays up |
| **Live kernel upgrades** | Reboot or risky multi-stack livepatch | **Top-of-loop per-core hot-swap**, 0 reboot, 0 dropped bytes |
| **Atomic `LOCK` instructions in kernel** | Thousands (spinlocks, refcounts, mutexes) | **0** (verified by `objdump` on every build) |
| **Kernel threads / stacks** | Hundreds of `[kworker]` threads | **0 kernel threads**; one empty 16 KiB stack per core |
| **Stack overflow proof** | Runtime guard pages only | **Static compiler proof**: acyclic call graph & **< 12 KiB** depth |
| **QoS / SLA under saturation** | `cgroups` (loses priority in I/O queues) | End-to-end **`EnclaveTag`** + **8 reserved hardware DMA slots** |
| **Cross-core bulk IPC** | Byte copies + locks | **Zero-copy page-table grants** (`SHARE_RO` / `MOVE`) |
| **Build toolchain** | Massive C codebase + GCC/Clang | **Native `lxlc --kernel --emit-obj`** (0.15 s build, **zero `gcc`**) |
| **Linux binaries** | Native | **Unmodified static & dynamic ELF64** (134 syscalls and growing) |

---

## What is verified live today — and what benchmarks are coming next

> **A note on performance claims:** We will not publish head-to-head throughput or P99.9 latency speedup numbers against Linux until our apples-to-apples benchmark suite (WLM P99.9 under 100% batch saturation + zero-drop HTTP hot-swap under continuous load) lands and is measured reproducibly on fixed hardware.

What **is** already implemented and automatically verified on every run of `python3 lexell/kernel-poc/tests/test_kvm_e2e.py` (**22 live QEMU/KVM gates, Gates 0–21**):

- **Compile-time & binary invariants:** `0` atomic `LOCK` instructions, `0` kernel `XMM/YMM/ZMM` instructions, `0` raw function pointers in kernel state, `144` ABI `_Static_assert`s, static acyclic call graph with `< 12 KiB` worst-case stack depth, and **zero leaked physical frames** across every test gate.
- **Zero-GCC native kernel compilation:** `lxlc --kernel --emit-obj` compiles the full kernel directly to a 553 KiB ELF64 image in **0.15 s** and boots live on KVM.
- **Unmodified Linux userland:** dynamically linked `musl` (`.so` + `dlopen`), unmodified Arch Linux `/usr/bin/lua`, unmodified Arch Linux `/usr/bin/sqlite3` on `e2fsck`-clean persistent `ext2`, 4-core `pthreads` + lock-free `futex`, `poll`/`select`/`epoll`/`eventfd2`, Ring-3 signals (`rt_sigreturn`), outbound TCP `connect()`, UDP, `AF_UNIX`, and live HTTP serving.
- **Mainframe capabilities live on KVM:** Ring-0 FRR recovery + `/proc/ffdc`, WLM tiered scheduler + 8-slot DMA headroom, 3-SQE chained `BLK_READ → CRC32C → PIPE_WRITE` channel programs (`0` I/O syscalls, `-EBADMSG` abort on bit-rot), 64 KiB `SHARE_RO` + 32 KiB `MOVE` zero-copy page grants, Tandem shadow pair failover (`0 ms` tick delta), and live `v1 → v2` kernel hot-swap over a streaming pipe (`64/64` chunks, `0` dropped).

**Actively in progress next:** Copy-on-Write `fork()`, multi-group `ext2`, unmodified `/usr/bin/bash` + `/usr/bin/python3` + `/usr/bin/curl`, in-guest self-compiling + self-hot-swapping `LexellKernel`, zero-syscall `LXL_OP_NET_RECV`/`SEND` + head-to-head WLM P99.9 & zero-drop HTTP hot-swap benchmarks, dynamic 8+ core SMP, PCIe NVMe, and framebuffer console.

---

## Try it yourself

```bash
# Run all 22 automated live QEMU/KVM gates (0–21)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Boot an interactive LexellKernel serial console
bash lexell/kernel-poc/scripts/run_interactive.sh
```

## Further reading

- **Concept deep dives:**
  - [Zero-Downtime Reliability: FRR, FFDC, Shadow Pairs & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)
  - [Zero-Lock Performance: Shared-Nothing Cores, WLM Enclaves, Channel Programs & Page Grants](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)
  - [Linux Compatibility & Native Lexell Applications](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)
- **Engineering & design specifications:**
  - [Mainframe Reliability & Zero-Stop Architecture Spec](lexell/kernel-poc/docs/MAINFRAME_ARCHITECTURE.md)
  - [Core Kernel Architecture](lexell/kernel-poc/docs/ARCHITECTURE.md)
  - [Compiler `--kernel` Freestanding Specification](lexell/kernel-poc/docs/COMPILER_KERNEL_SPEC.md)
  - [Implementation Plan & Gate Status](lexell/kernel-poc/PLAN.md)
