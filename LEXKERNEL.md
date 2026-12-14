# LexKernel

**A new x86-64 operating system kernel — and built-in cluster platform — that brings mainframe uptime, zero-reboot live upgrades, and guaranteed latency to commodity servers, while still running unmodified Linux programs.**

LexKernel is **not** a Linux fork, a container wrapper, or a research toy that forces you to rewrite your software. It is a clean-slate, **shared-nothing** kernel written in [Lexell](README.md) with **zero locks**, **zero background kernel threads**, and a core kernel kept permanently **under 30,000 lines of code** (with drivers, filesystems, caches, VM device models, and cluster orchestration safely isolated in user space).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Side-by-side comparison of Traditional Monolithic Linux vs LexKernel across fault isolation, live upgrades, locks, utilization, stacks, and I/O" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## Why should I care? (Why not just stick with Linux and Kubernetes?)

Linux and Kubernetes won the cloud because they run everywhere — and because engineering teams learned to live with their limits by **over-provisioning servers, layering millions of lines of glue software, and rebooting machines when things go wrong**.

Those workarounds carry a huge hidden cost:

- **You pay for twice the servers you need.** Production Linux fleets routinely autoscale at **50%–60% CPU** because beyond that point, background kernel threads, lock contention, and priority-blind disk queues cause tail latency to spike unpredictably.
- **One kernel bug takes down the whole server.** In a monolithic kernel with shared memory and hundreds of active kernel threads, a single bug in a driver or filesystem panics the entire OS and drops every user connection.
- **Security patches mean draining traffic and rebooting.** Live-patching Linux is fragile because hundreds of kernel threads sit frozen mid-function on old code, so teams drain nodes and reboot instead.
- **High-throughput apps fight the kernel on every I/O.** Databases and proxies cross the user/kernel boundary thousands of times per second just to read a block, verify integrity, and send bytes over the network.
- **Running a small cluster requires a heavyweight stack.** Orchestrating even 3 to 16 servers today typically drags in Docker, `containerd`, Kubernetes, `etcd`, overlay networks, and sidecar proxies — burning gigabytes of RAM per server just to route traffic and restart apps.

Fifty years ago, mainframes solved these exact problems because **rebooting was unacceptable and leaving half of your hardware idle was unthinkable**. LexKernel brings those proven ideas to standard x86-64 servers — without mainframe prices and without abandoning your existing Linux software.

---

## What LexKernel can do that Linux + Kubernetes fundamentally cannot

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-pillars-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-pillars-light.svg">
  <img alt="The core capabilities that set LexKernel apart: WLM Enclaves, FRR + FFDC, Channel Programs, Zero-Copy Grants, Live Hot-Swap, and Linux + Lexell compatibility" src="lexell/docs/charts/lexkernel-pillars-light.svg">
</picture>

### 1. A kernel bug kills one request — not the server
In LexKernel, every CPU core is an isolated island with its own memory pool, file tables, queues, and a single tiny stack. Nothing is shared by pointer across cores. If a runtime check trips while servicing a request, LexKernel records a full diagnostic snapshot, cleanly shuts down **only that one task**, resets the core's stack, and keeps every other user and connection online. *(And if a fault ever occurs mid-mutation of core tables, LexKernel detects it and fences that core cleanly rather than risking silent data corruption.)*

→ Deep dive: **[Zero-Downtime Reliability, Recovery & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)**

### 2. Upgrade the running kernel in milliseconds — zero reboot, zero dropped connections
Because LexKernel has **no background kernel threads sleeping on old call stacks**, every core returns to a completely empty stack between tasks, with all state kept in one self-contained, version-checked table. To apply a security patch, LexKernel loads the new kernel into memory and rolls cores over one by one — **zero reboot, zero dropped HTTP requests, zero lost open files**.

```mermaid
sequenceDiagram
    participant App as Running App & Active Stream
    participant C0 as Core 0 (v1 → v2)
    participant C1 as Core 1 (v1 → v2)

    Note over App: Actively streaming traffic with open sockets & pipes...
    App->>C0: Request live kernel upgrade (v2)
    C0->>C0: Load & verify kernel v2 compatibility
    C0->>C1: Roll over Core 1 at empty stack boundary
    C1-->>C0: Core 1 now running v2
    C0->>C0: Roll over Core 0 at empty stack boundary
    C0-->>App: Upgrade complete (~1 ms)
    Note over App: Stream finishes cleanly — 0 dropped bytes, 0 reboot
```

### 3. Keep latency predictable even when background jobs saturate the server
Linux resource limits control CPU shares, but once disk reads or network packets enter the kernel, priority context is lost and background bulk writes clog the hardware queue. LexKernel tags every unit of work — from app to cross-core queue to disk hardware — with a **Service-Level Class** (`Critical`, `Latency SLA`, `Interactive`, or `Background`) and **permanently reserves 25% of hardware disk slots** for latency-sensitive work so background jobs can never starve urgent requests.

### 4. Zero locks, zero copies, and zero syscalls under load
Every compiled LexKernel binary is automatically verified to contain **zero atomic CPU locks**. Instead of fighting over shared mutexes, cores exchange messages over lock-free queues and hand bulk data between apps via **zero-copy memory sharing** (0 bytes copied). That eliminates cross-core lock collapse: on 4-core multi-threaded benchmarks, LexKernel scales **over 3× faster than Linux 7.3.6** with **2.6×–3.9× tighter tail latency**.

For native services like [LexDB](LEXDB.md), LexKernel also supports **Chained I/O Pipelines**: an app submits a multi-step sequence (*read from disk → verify hardware checksum → send over network*) once, and the kernel executes the whole chain end-to-end without bouncing back to the app between steps.

```mermaid
flowchart LR
    u["Native App<br/>(0 syscalls under load)"] -->|"Submit 3-step pipeline"| s1
    subgraph ring0["Executed End-to-End Without Returning to App"]
        s1["1. Read 4 KiB<br/>from Disk"] --> s2["2. Hardware Checksum<br/>Integrity Check"]
        s2 -->|"Valid ✓"| s3["3. Forward to<br/>Network or Peer App"]
        s2 -.->|"Corrupt ✕<br/>Stop immediately"| err["Return Error<br/>(0 bad bytes sent)"]
    end
    s3 -->|"1 completion"| u

    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    classDef cRed fill:#b91c1c,stroke:#991c1c,color:#ffffff
    class u cBlue
    class s1,s2 cPurple
    class s3 cGreen
    class err cRed
    style ring0 fill:none,stroke:#6d28d9,stroke-width:2px
```

→ Deep dive: **[Zero-Lock Performance, Enclaves, Pipelines & Zero-Copy Grants](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)**

### 5. Instant failover with Shadow Process Pairs
For mission-critical services, a worker on one core can mirror its completions in real time to a hot standby on another core. If the primary suffers a software fault, the standby takes over in **sub-millisecond time** — complementing multi-server replication for instant software-fault recovery.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
  <img alt="Tandem-style shadow process pairs diagram showing a primary worker mirroring completions to a hot standby on another core for sub-millisecond failover" src="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
</picture>

### 6. Drivers and filesystems that cannot crash your server
Over 70% of Linux is device drivers and filesystems — **30+ million lines of privileged C code** running inside the core OS. One memory bug in a network driver or filesystem parser takes down the whole machine.

LexKernel keeps its core kernel permanently tiny (**under 30,000 lines**) and moves complex vendor drivers (Ethernet, USB 3.x) and persistent filesystems (**standard Linux-compatible `ext4` & `ext2` with a bounded cache**) out into **ordinary, restartable user-space apps**:
- **Hardware-fenced drivers:** Modern Intel and AMD CPUs include a built-in hardware memory guard (IOMMU) that physically fences each plug-in card to its own small slice of RAM. A buggy or compromised driver cannot overwrite kernel memory or other apps.
- **Self-healing restarts & faster storage:** If a driver or filesystem process crashes, LexKernel restarts it in milliseconds, replays any journaled disk transactions automatically, and keeps the server online — while still **beating Linux's in-kernel `ext4`** on `4K + fsync`, sequential reads, and metadata workloads.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Diagram showing a hardware card fenced by the CPU IOMMU talking to a restartable user-space driver app, which hands data zero-copy to applications above a tiny under-30,000-line kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ Deep dives: **[Hardware Driver Strategy & IOMMU Architecture](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)** · **[Crash-Safe User-Space Storage & Bounded Cache](lexell/kernel-poc/docs/STORAGE_AND_FILESYSTEMS.md)**

### 7. Silent idle CPUs, sub-millisecond cloud startup & built-in lightweight virtualization
- **Zero wasted idle power:** Unlike traditional kernels that wake idle cores hundreds of times per second with background timer ticks, LexKernel disarms idle timers completely (**0 wakeups per second**), saving cloud power and preserving Turbo headroom for active cores while waking in under half a millisecond when work arrives.
- **Instant cloud provisioning:** Standard cloud VMs spend **10 to 30 seconds** running Python setup scripts on boot. LexKernel reads cloud metadata, configures networking, seeds hardware randomness, and is ready to serve in **under 1 millisecond** — and flushes disks cleanly on cloud stop signals.
- **Built-in bare-metal virtualization:** LexKernel can also host isolated 64-bit hardware virtual machines directly — with zero legacy device bloat in the kernel and **sub-15-microsecond** memory-speed communication between guests and host services.

→ Deep dive: **[Tickless Idle, Cloud Readiness, Security Hardening & Built-In Virtualization](lexell/kernel-poc/docs/POWER_AND_CLOUD.md)**

### 8. Replace Kubernetes, Docker & Envoy across 3–16-server cells in under 1 MB (`LexSysplex`)
Running a resilient multi-server cluster shouldn't cost gigabytes of RAM and millions of lines of control-plane plumbing. **LexSysplex** coordinates rack-sized cells of **3 to 16 servers** (up to thousands of cores and tens of terabytes of RAM in a single blast-radius-isolated cell — scale further by running independent cells side by side) with a single **`652 KiB` daemon** and a tiny built-in routing table:
- **Built-in DNS & zero-overlay networking:** Services get automatic stable cluster IPs and local UDP `:53` DNS (`payments.lex`, resolved in **~1.7 ms** with zero CoreDNS or Envoy sidecars) — unmodified apps talk over standard sockets with zero port collisions, automatic priority propagation across servers, and built-in stale-route protection so packets can never leak across tenants.
- **4-millisecond deduplicated deployments:** Shared binaries and Linux libraries are stored once across services (`99.5%` deduplicated live across two dynamic Linux containers, adding just **`636 KiB` RAM per extra running container**) and verified locally before traffic switches over, with strict per-service memory limits.
- **Automatic failover when a server dies:** If a server loses power (`kill -9` on an entire VM), a quorum-fenced hot standby takes over in **2 to 4 milliseconds** with **zero lost committed transactions** — while stateless workers on other nodes ride through network splits uninterrupted.
- **Self-reverting fleet kernel updates:** Operator-signed kernel upgrades roll out one canary server at a time in **~1.7 ms** with **zero dropped connections** — and if the canary detects a kernel fault, it automatically rolls back in **~1.6 ms** and halts the rollout before any other server is touched.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-sysplex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-sysplex-light.svg">
  <img alt="LexSysplex 3-node architecture diagram showing embedded 652 KiB Raft control plane, 5 ms deployments, zero-overlay VIP routing with SLA tags, 2-4 ms hard failover, and 1.6 ms signed canary kernel hot-swaps" src="lexell/docs/charts/lexkernel-sysplex-light.svg">
</picture>

→ Deep dive: **[LexSysplex: Mainframe Multi-Node Orchestration Without Kubernetes](lexell/kernel-poc/docs/LEXSYSPLEX.md)**

### 9. Keep your existing Linux software — adopt native features at your own pace
You do not have to throw away your existing ecosystem. LexKernel runs **unmodified Linux x86-64 binaries** (static and dynamic) alongside native zero-syscall Lexell services — including real [`LexDB`](LEXDB.md), a production HTTP server (**beating Linux 7.3.6 head-to-head**), a full BusyBox shell environment, a live graphical task manager, and standard Arch Linux `bash`, `python3`, `curl`, `lua`, and `sqlite3`.

→ Deep dive: **[Linux Binary Compatibility & Native Lexell Applications](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)**

---

## At a glance: Linux + Kubernetes vs. LexKernel + LexSysplex

| | Traditional Linux + Kubernetes | LexKernel + LexSysplex |
|---|---|---|
| **Kernel bug blast radius** | Whole server panics & reboots | **1 task terminated**; server stays online |
| **Kernel security upgrades** | Drain traffic & reboot (or risky livepatch) | **Signed rolling hot-swap** (~1.7 ms, 0 dropped traffic, auto-rollback) |
| **Kernel locks** | Thousands of spinlocks & mutexes | **Zero locks** (automatically verified every build) |
| **Background kernel threads** | Hundreds of worker threads | **Zero kernel threads**; one empty 16 KiB stack per core |
| **Idle CPU wakeups** | Periodic background timer ticks | **Zero wakeups/sec** (true tickless idle) |
| **Latency under heavy load** | Background writes clog shared queues | **End-to-end SLA priority** + 25% reserved disk slots |
| **Cross-core bulk IPC** | Byte copies + locks | **Zero-copy memory sharing** (0 bytes copied) |
| **Drivers & filesystems** | 30M+ lines inside privileged kernel | **Restartable user-space apps** (`< 30K`-line core kernel) |
| **Cloud VM startup** | 10–30 s Python setup scripts | **< 1 ms** built-in cloud provisioning |
| **Built-in VM virtualization** | Heavyweight host virtualization stack | **Tiny built-in hypervisor** with memory-speed guest IPC |
| **Cluster control plane** | 3M+ lines (K8s + `etcd` + Docker + Envoy, ~1.5 GiB) | **Single `652 KiB` daemon** (7 ms election, 2–4 ms failover) |
| **Existing Linux programs** | Native | **Unmodified Linux x86-64 binaries** supported |

---

## Head-to-Head KVM Benchmarks: LexKernel vs. Linux 7.3.6

Measured on identical QEMU/KVM virtual machines at **fixed 3.8 GHz (CPU boost off)** via [`run_vs_linux.py`](lexell/kernel-poc/benchmarks/run_vs_linux.py):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on cross-core IPC latency, verified disk-to-CRC-to-TCP serving, and saturated disk SLA P99 latency" src="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-wave1-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-wave1-light.svg">
  <img alt="Wave 1 head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on syscalls, pipe ping-pong, mmap fault/munmap, 4-core SMP scaling, and user-space ext4 I/O" src="lexell/docs/charts/lexkernel-bench-wave1-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-wave2-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-wave2-light.svg">
  <img alt="Wave 2 head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on LexDB OLTP + concurrent compaction, BusyBox pipelines, and live HTTP/1.1 serving" src="lexell/docs/charts/lexkernel-bench-wave2-light.svg">
</picture>

→ Full 8-suite measurements & analysis: **[Zero-Lock Performance, Enclaves, Pipelines & Wave 1/2 Benchmarks](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)**

---

## Proven live today (53 automated KVM tests)

Every commit is compiled directly by Lexell with **zero `gcc`** and verified automatically across **53 live virtual-machine tests** (47 single-server tests + 6 live 3-server cluster tests):

- **Single-server mainframe reliability:** Isolated task-only fault recovery, zero-drop live kernel hot-swaps, sub-millisecond shadow-pair failover, and self-compiling + live-upgrading itself in **0.2 seconds**.
- **Real Linux & Lexell workloads:** Production [`LexDB`](LEXDB.md) SQL serving, live HTTP/1.1 serving (**faster than Linux 7.3.6**), BusyBox shell pipelines, a native graphical task manager, and unmodified Arch Linux `bash`, `python3`, `curl`, `lua`, and `sqlite3`.
- **Crash-safe user-space storage & fenced drivers:** Standard Linux-compatible `ext4`/`ext2` running in user space (beating Linux on `4K + fsync`, reads, and metadata), plus hardware-fenced Ethernet and USB 3.x drivers on both Intel and AMD silicon.
- **Cloud-ready & bare-metal virtualization:** Pure 64-bit UEFI disk boot, zero-wakeup idle, sub-millisecond cloud provisioning, clean power-button shutdown, and nested hardware VMs with microsecond host IPC.
- **Live 3-server `LexSysplex` clusters:** `1,000`-run fault/partition fuzz verification (`0` split-brain), `4 ms` deduplicated multi-file Linux container deploys (`99.5%` dedup, **`636 KiB`/extra container** across 8 live instances), auto-assigned cluster IPs & built-in `1.7 ms` UDP `:53` DNS (`payments.lex`) over zero-overlay priority networking, `2–4 ms` hard-failover after killing an entire server VM (`0` lost transactions), and signed canary kernel rollouts with automatic `1.6 ms` rollback.

→ Full test-by-test engineering telemetry & invariants: **[Verification & Live KVM Gate Matrix (Gates 0–52)](lexell/kernel-poc/docs/VERIFICATION_AND_GATES.md)**

---

## Try it yourself

```bash
# Run all 47 single-server live QEMU/KVM verification tests (Gates 0–46)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run all 6 LexSysplex 3-server live KVM cluster tests + 1,000-run Raft fuzz (Gates 47–52)
python3 lexell/kernel-poc/tests/test_sysplex_3node.py

# Run head-to-head LexKernel vs. Linux KVM benchmarks (all 8 suites, fixed 3.8 GHz)
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py

# Build a bootable 64-bit UEFI disk image (lexell-os.img)
bash lexell/kernel-poc/scripts/build_uefi_disk.sh /tmp/lexell-os.img

# Boot an interactive LexKernel serial console
bash lexell/kernel-poc/scripts/run_interactive.sh
```

---

## Deep Dives & Technical Documentation

- **Architecture guides (reader-friendly):**
  - [Zero-Downtime Reliability: Recovery, Shadow Pairs & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)
  - [Zero-Lock Performance: Shared-Nothing Cores, SLA Enclaves, Pipelines & Benchmarks](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)
  - [Hardware Driver Strategy & IOMMU User-Space Architecture](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)
  - [Crash-Safe User-Space Storage, Filesystems & Bounded Caching](lexell/kernel-poc/docs/STORAGE_AND_FILESYSTEMS.md)
  - [Tickless Idle, Cloud Readiness, Security Hardening & Built-In Virtualization](lexell/kernel-poc/docs/POWER_AND_CLOUD.md)
  - [LexSysplex: Mainframe Multi-Node Orchestration Without Kubernetes](lexell/kernel-poc/docs/LEXSYSPLEX.md)
  - [Linux Binary Compatibility & Native Lexell Applications](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)
  - [Verification & Live KVM Gate Matrix (Gates 0–52)](lexell/kernel-poc/docs/VERIFICATION_AND_GATES.md)
- **Engineering specifications & roadmap:**
  - [LexSysplex Multi-Node Orchestration Spec](lexell/kernel-poc/docs/LEXSYSPLEX_PLAN.md)
  - [Mainframe Reliability & Zero-Stop Architecture Spec](lexell/kernel-poc/docs/MAINFRAME_ARCHITECTURE.md)
  - [Tickless Power Management Spec](lexell/kernel-poc/docs/POWER_MANAGEMENT.md)
  - [Ring-3 Cache & Zero-Copy `mmap` Spec](lexell/kernel-poc/docs/RING3_FS_CACHE.md)
  - [Enterprise Guest & `LexLPAR` Virtualization Plan](lexell/kernel-poc/docs/VIRTUALIZATION_AND_LPAR.md)
  - [Production Hardening & Graphical Task Manager Plan](lexell/kernel-poc/docs/PRODUCTION_HARDENING_AND_GUI.md)
  - [Core Kernel Architecture](lexell/kernel-poc/docs/ARCHITECTURE.md)
  - [Compiler `--kernel` Freestanding Specification](lexell/kernel-poc/docs/COMPILER_KERNEL_SPEC.md)
  - [Post-Gate 39 Master Roadmap](lexell/kernel-poc/docs/ROADMAP_POST_GATE39.md)
