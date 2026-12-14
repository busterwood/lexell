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
In LexKernel, each CPU core owns its own memory pool, file tables, queues, and a **single 16 KiB kernel stack**. Nothing is shared by pointer across cores. If a checked bounds trap or assertion fires while servicing a syscall, LexKernel's **Functional Recovery Routine (FRR)** captures a complete binary diagnostic record into `/proc/ffdc`, closes that task's file descriptors cleanly, reclaims its memory, resets the 16 KiB stack to empty, and keeps every other process and connection running. To prevent silent data corruption if a fault ever occurs mid-mutation, critical multi-field state commits are wrapped in an **`inCommitSection` commit fence**: pre-commit traps kill only the faulting task, whereas mid-commit traps flush FFDC and fence that core cleanly (`[FFDC TAINTED]`) rather than resuming on half-mutated tables.
→ Deep dive: **[Zero-Downtime Reliability, FRR, FFDC & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)**

### 2. Upgrade the running kernel in milliseconds — zero reboot, zero dropped connections
Because there are **no kernel threads sleeping on old call stacks**, every core's stack is 100% empty at the top of its scheduler loop, and all state lives in one flat, schema-versioned `CoreLocal` struct with **zero raw function pointers**. To patch the kernel, LexKernel maps `kernel_v2.elf` into memory, validates the schema version, and rolls cores over one by one at that empty boundary. Live hot-swap targets **same-schema live kernel patches** (`schemaVersion` verified; zero struct-migration shims), while Ring-3 LexVFIO handles independent device driver restarts.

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

For native services like [LexDB](LEXDB.md), LexKernel goes further with IBM System/360-style **Chained Channel Programs** and AS/400-style **Zero-Copy Page Grants** (Ring-0 `SQ` opcodes stay strictly scoped to **DMA I/O + optional pure-GPR `crc32q`**, with zero eBPF or parsing compute creep in Ring 0):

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
Inspired by Tandem NonStop, a native service can opt into `ENCLAVE_F_SHADOW_PAIR`. Every completion posted to the primary on Core 1 is deterministically teed across a lock-free ring to a hot standby on Core 0. If the primary faults, the standby promotes immediately — live-verified on KVM with **0 ms tick failover delta**. Same-box shadow pairs provide **sub-millisecond software-fault failover**, complementing (not replacing) multi-node replication for hardware or power loss.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
  <img alt="Tandem-style shadow process pairs diagram showing Core 1 primary teeing OP_SHADOW_CQE checkpoints over lock-free Ring1To0 to Core 0 hot standby and promoting with 0 ms tick failover on crash" src="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
</picture>

### 6. Keep your existing Linux software — upgrade only what matters
You do not have to throw away your existing tools to adopt LexKernel. LexKernel runs **unmodified Linux x86-64 ELF binaries** — both static `musl` and dynamically linked `glibc` programs — right alongside native zero-syscall Lexell services.
- **Already running live on KVM today:** unmodified Arch Linux `/usr/bin/bash`, `/usr/bin/python3` (3.14.10), `/usr/bin/curl`, `/usr/bin/lua`, `/usr/bin/sqlite3` on persistent `ext2`, 8-core `pthreads`, `epoll` TCP/HTTP servers, and self-hosted `/bin/lxlc` compiling and live-upgrading LexKernel inside itself in **225 ms**.
→ Deep dive: **[Linux Binary Compatibility & Native Lexell Apps](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)**

### 7. Hardware drivers that cannot crash your server
Over 70% of Linux is device drivers — more than **30 million lines of privileged C code** running inside the core OS. If a network card or USB driver has a single memory bug, the entire machine crashes.

LexKernel keeps its core kernel permanently tiny (**under 25,000 lines**) and runs complex vendor drivers (like Intel Ethernet cards and USB 3.x controllers) as **ordinary user-space apps**. To make that completely safe, it uses the **IOMMU** (*Input–Output Memory Management Unit* — called **Intel VT-d** on Intel CPUs and **AMD-Vi** on AMD CPUs): a hardware security guard built into every modern PC and server CPU that fences each plug-in card to its own small slice of RAM.
- **Rogue hardware writes are physically blocked:** Even if a driver has a bug or is compromised, the CPU's IOMMU stops the hardware card from touching kernel memory or any other app's data.
- **Instant self-healing without a reboot:** If a network or USB driver crashes, LexKernel automatically resets the card, revokes its memory access, and restarts a fresh copy in milliseconds while the rest of the OS keeps running.
- **No microkernel slowdown:** Classic user-space drivers were slow because every packet had to be copied through the kernel multiple times. LexKernel hands data directly from the driver to your app via **zero-copy page grants** (0 bytes copied).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Diagram showing a hardware card fenced by the CPU IOMMU (Intel VT-d / AMD-Vi) talking to a restartable user-space driver app, which hands data zero-copy to applications above a tiny under-25,000-line kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ Technical deep dive: **[Hardware Driver Strategy & IOMMU User-Space Architecture](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)**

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
| **Vendor device drivers** | 30M+ LOC in kernel (1 bug panics OS) | **Hardware-fenced user-space apps** (IOMMU; core kernel `< 25K` LOC) |
| **Linux binaries** | Native | **Unmodified static & dynamic ELF64** (134 syscalls and growing) |

---

## Head-to-Head KVM Benchmarks: LexKernel vs. Linux 7.3.6

Measured at **fixed 3.8 GHz (`cpu-boost off`)** on identical QEMU 11.1.3 KVM guests (`-enable-kvm -cpu host -smp 2 -m 512M`, identical `virtio-blk-pci`, median of 3 runs via [`run_vs_linux.py`](lexell/kernel-poc/benchmarks/run_vs_linux.py)):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart at fixed 3.8 GHz (cpu-boost off) comparing LexKernel vs Linux 7.3.6 on 64 KiB and 32 KiB cross-core IPC latency (26 us vs 134 us and 17 us vs 71 us P99), verified disk-to-CRC32C-to-TCP serving (61 us with 0 syscalls vs 78 us with 3 syscalls — 22% faster), and WLM disk read latency under load (87 us vs 93 us P99)" src="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

---

## What is verified live today (34 automated KVM gates, Gates 0–33)

Every run of `python3 lexell/kernel-poc/tests/test_kvm_e2e.py` builds the kernel with **zero `gcc`** (`lxlc --kernel --emit-obj` + `as` + `ld`, plus `--emit-c` cross-check) and proves the following live on QEMU/KVM:

| Capability | Live KVM Measurement (Gates 0–33) |
|---|---|
| **Compile-time & binary invariants** | `0` `LOCK` instructions, `0` kernel `XMM/YMM/ZMM`, `0` raw function pointers, `179` `_Static_assert`s, static acyclic `< 12 KiB` stack proof (post-`-O`), **`24,470` Ring-0 LOC (< 25K ceiling)**, `0` leaked frames across all recovery gates |
| **FRR + `inCommitSection` commit fence** | **Gates 15 & 33:** Pre-commit Ring-0 bounds traps & `panic()` kill only the faulting task (`SIGABRT`, pipe EOF, `/proc/ffdc`, `live_pages == 22`); mid-commit traps (`inCommitSection == 1`) flush FFDC and fence the core (`[FFDC TAINTED]`) without resuming userspace |
| **Zero-GCC native kernel build (`-O`)** | Full kernel compiled directly to optimized x86-64 ELF64 (`lxlc --kernel --emit-obj -O` + HW `crc32q`) in **~0.2 s** (`580 KiB`) |
| **In-guest self-compile & live self-hot-swap** | Inside LexellKernel: `lxlc` (**198 ms**) + `as` (**14 ms**) + `ld` (**12 ms**) + live `SYS_LEXELL_KEXEC_CORE` (**1 ms**) upgrades `0.1.0-shared-nothing` → `0.3.0-self-compiled-in-guest` with **0 reboot** |
| **Zero-drop live HTTP hot-swap under load** | **50/50 HTTP 200 OK** across a live `v1 → v2` kernel swap mid-stream (**0 dropped requests**, **0 dropped tasks**) |
| **WLM SLA latency under 100% batch saturation** | Fixed 3.8 GHz: `QOS_LATENCY_SLA` **`39 → 40 µs` P50 (+1 µs)** and **`87 µs` saturated P99** (beating Linux 7.3.6 `O_DIRECT` + `nice(19)` at **`93 µs` saturated P99**), 0 batch starvation |
| **Chained Disk → CRC32C → Net channel** | Fixed 3.8 GHz: `BLK_READ_4K → HW CRC32Q → TSO4 Zero-Copy NET_SEND`: **`61 µs` P50** (**22% faster than Linux 7.3.6** at **`78 µs` P50**), **0 I/O syscalls/req**, corrupt CRC aborted with `-74` (`-EBADMSG`) and **0 corrupt bytes sent** |
| **Zero-copy page-grant IPC & Shadow Pairs** | Fixed 3.8 GHz (**Gate 30**): 64 KiB `SHARE_RO` = **`17 µs` P50 / `26 µs` P99** (`0` B copied, **5.2× tighter P99** than Linux 7.3.6 `pipe()` at `134 µs`); 32 KiB `MOVE` = **`17 µs` P50 / `17 µs` P99** (**4.2× tighter P99** than Linux `71 µs`); hardware `SIGSEGV` RO verified; Tandem shadow failover in **0 ms tick delta** |
| **Dynamic N-core SMP & bare-metal hardware** | **8-core `-smp 8`** dynamic boot arenas (12 `musl` pthreads, O(1)-bucketed lock-free futex, TLB shootdowns, `live_pages=22`); **ACPI (`MADT`/`MCFG` ECAM/`DMAR`/`IVRS`/`FADT`)**, `IA32_PAT` WC+UC, **`/dev/fb0` WC `mmap`**, **2-queue MSI-X NVMe** (`17` IRQs across Cores 0 & 1) |
| **Intel VT-d IOMMU & LexVFIO Ring-3 drivers** | **Gate 27:** VT-d blocked rogue DMA (`fault=0x200000 sid=0x0028 reason=0x05`) + Ring-3 NVMe via `LXL_CQE_F_IRQ` + crash/FLR/respawn (`gen 1→2→3`). **Gate 28:** Ring-3 Intel `e1000e` NIC (**0 NIC LOC in Ring 0**) with zero-copy `SQE_F_GRANT_VFIO_DMA` + `SIGKILL`/respawn (`6` live UDP echoes, `faults=0`). **Gate 29:** Ring-3 xHCI USB 3.x (**0 USB LOC in Ring 0**) HID + BOT mass storage (`33` IRQs, `faults=0`) |
| **Pure-64-bit UEFI Appliance & Self-Healing Init** | **Gate 31:** PID 1 `lexinit` auto-respawns `SIGKILL`'d `e1000e_drv` (MSI-X steered to Core 1: `vfio_c1=11`) with real RFC 2131 DHCP (`10.0.2.15`) + concurrent `xhci_drv`. **Gate 32:** Real 82 MiB GPT UEFI disk (`lexell-os.img`) booted under **pure 64-bit OVMF UEFI** (zero BIOS, zero ISO), mounts GPT Partition 2 `ext2`, runs DHCP + UDP + xHCI, persists `/mnt/uefi_boot_ok.txt` (`e2fsck=0`) |
| **Unmodified Linux userland** | Arch Linux **`/usr/bin/bash`**, **`/usr/bin/python3` (3.14.10)**, **`/usr/bin/curl`** (27 `.so` libs, 8 KiB HTTP in 23 ms), **`/usr/bin/lua`**, **`/usr/bin/sqlite3`**, COW `fork()`, 4-group 5 MiB double-indirect `ext2` (`e2fsck=0`), `epoll`, Ring-3 signals |

---

## Try it yourself

```bash
# Run all 34 automated live QEMU/KVM gates (0–33)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run head-to-head LexKernel vs. Linux KVM benchmarks
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py

# Build a bootable 64-bit UEFI GPT disk image (lexell-os.img)
bash lexell/kernel-poc/scripts/build_uefi_disk.sh /tmp/lexell-os.img

# Boot an interactive LexellKernel serial console
bash lexell/kernel-poc/scripts/run_interactive.sh
```

## Further reading

- **Concept deep dives:**
  - [Zero-Downtime Reliability: FRR, FFDC, Shadow Pairs & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)
  - [Zero-Lock Performance: Shared-Nothing Cores, WLM Enclaves, Channel Programs & Page Grants](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)
  - [Linux Compatibility & Native Lexell Applications](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)
  - [Hardware Driver Strategy & IOMMU User-Space Architecture (LexVFIO)](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)
- **Engineering & design specifications:**
  - [Mainframe Reliability & Zero-Stop Architecture Spec](lexell/kernel-poc/docs/MAINFRAME_ARCHITECTURE.md)
  - [Core Kernel Architecture](lexell/kernel-poc/docs/ARCHITECTURE.md)
  - [Compiler `--kernel` Freestanding Specification](lexell/kernel-poc/docs/COMPILER_KERNEL_SPEC.md)
  - [Implementation Plan & Gate Status](lexell/kernel-poc/PLAN.md)
