# LexKernel

**A new x86-64 operating system kernel that brings mainframe uptime, zero-reboot live upgrades, and guaranteed latency SLAs to commodity servers — while still running unmodified Linux programs.**

LexKernel is **not** a Linux fork, a container runtime, or a research toy that forces you to rewrite your software. It is a clean-slate, **shared-nothing** kernel written in [Lexell](README.md) with **zero locks**, **zero kernel threads**, and a core kernel kept permanently **under 30,000 lines of code** (governed by a strict hardware-privilege-only rule: drivers, filesystems, and caches live in user space).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Side-by-side comparison of Traditional Monolithic Linux vs LexKernel across fault isolation, live upgrades, locks, utilization, stacks, and I/O" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## Why should I care? (Why not just stick with Linux?)

Linux won the world because it works everywhere — and because cloud teams learned to work around its limits by **over-provisioning hardware and rebooting machines when things go wrong**.

Those workarounds carry a real cost:

- **You pay for twice the servers you need.** Production Linux fleets routinely autoscale at **50%–60% CPU** because beyond that point, background kernel threads, lock contention, and priority-blind disk queues cause tail latency to spike unpredictably.
- **One kernel bug takes down the whole machine.** In a monolithic kernel with shared memory and hundreds of active kernel threads, a single bug in a driver or filesystem panics the entire OS and drops every connection on every core.
- **Security patches mean rolling reboots.** Live-patching Linux is fragile because hundreds of kernel threads sit frozen mid-function on old code, so teams drain traffic and reboot nodes instead.
- **High-throughput apps fight the kernel on every I/O.** Databases and proxies cross the user/kernel boundary thousands of times per second just to read a block, check its integrity, and send bytes over the network.

Fifty years ago, mainframes solved these exact problems because **rebooting was unacceptable and leaving half of your hardware idle was unthinkable**. LexKernel brings those proven ideas to standard x86-64 hardware — without mainframe prices and without abandoning Linux software.

---

## What LexKernel can do that Linux fundamentally cannot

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
Every compiled LexKernel binary is automatically verified to contain **zero atomic `LOCK` instructions**. Instead of fighting over shared mutexes, cores exchange messages over lock-free single-producer rings and hand bulk data between apps via **zero-copy memory grants** (0 bytes copied). That eliminates cross-core lock collapse: on 4-core SMP microbenchmarks, LexKernel runs **3.7× faster than Linux 7.3.6** with **3.9× tighter P99 latency**.

For native services like [LexDB](LEXDB.md), LexKernel also supports **Chained I/O Pipelines**: an app submits a multi-step sequence (*read from disk → verify hardware checksum → send over network*) once, and the kernel executes the whole chain end-to-end without bouncing back to user space between steps.

```mermaid
flowchart LR
    u["Native App<br/>(0 syscalls under load)"] -->|"Submit 3-step pipeline"| s1
    subgraph ring0["Executed End-to-End Without Returning to App"]
        s1["1. Read 4 KiB<br/>from Disk"] --> s2["2. Hardware CRC<br/>Integrity Check"]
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
For mission-critical services, a worker on one core can mirror its completions in real time to a hot standby on another core. If the primary suffers a software fault, the standby takes over in **sub-millisecond time** — complementing multi-node replication for instant software-fault recovery.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
  <img alt="Tandem-style shadow process pairs diagram showing a primary worker mirroring completions to a hot standby on another core for sub-millisecond failover" src="lexell/docs/charts/lexkernel-shadow-pairs-light.svg">
</picture>

### 6. Drivers and filesystems that cannot crash your server
Over 70% of Linux is device drivers and filesystems — **30+ million lines of privileged C code** running inside the core OS. One memory bug in an Ethernet driver or filesystem parser takes down the whole machine.

LexKernel keeps its core kernel permanently tiny (**currently ~29,935 lines** — including its built-in hardware hypervisor and multi-node `LexWire` VIP routing!) and moves complex vendor drivers (Intel Ethernet, USB 3.x), virtual machine device emulation (`lexvmm`), cluster orchestration (`lexplex`), and persistent filesystems (**crash-safe `ext4` & `ext2` with a bounded 16 MiB cache**) out into **ordinary, restartable user-space apps**:
- **Hardware-fenced drivers (IOMMU):** Every modern Intel and AMD CPU includes a hardware memory guard (**IOMMU** — Intel VT-d / AMD-Vi) that physically fences each plug-in card to its own small slice of RAM. A buggy or compromised driver cannot overwrite kernel memory or other apps.
- **Self-healing restarts & zero-copy caching:** If a network driver, USB driver, or `ext4` filesystem daemon crashes, LexKernel resets it, replays any journaled disk transactions automatically, and brings it back in milliseconds. Warm cached reads map **zero-copy read-only** directly into apps (**12× faster** with zero kernel page-cache bloat).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Diagram showing a hardware card fenced by the CPU IOMMU talking to a restartable user-space driver app, which hands data zero-copy to applications above a tiny under-30,000-line kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ Deep dives: **[Hardware Driver Strategy & IOMMU Architecture](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)** · **[Crash-Safe User-Space Storage & Bounded Cache (`lexfsd`)](lexell/kernel-poc/docs/STORAGE_AND_FILESYSTEMS.md)**

### 7. Zero-wakeup idle, sub-millisecond cloud boot & built-in `LexLPAR` virtualization
LexKernel runs **completely tickless** when idle — disarming its timer so sleeping cores generate **0 wakeups per second** while waking in under `0.5 ms` when real work arrives. In OpenStack and KVM clouds, it provisions directly from a `config-2` drive in **0.62 milliseconds** (no Python `cloud-init`), syncs drift-free time over KVM `pvclock`, scales across multi-queue VirtIO networking, enforces `SMEP`/`UMIP` and capability drops, and flushes `ext4` cleanly on cloud power-down.

LexKernel also acts as a **mainframe-style bare-metal hypervisor (`LexLPAR`)** in just `+850` lines of Ring-0 code: hardware AMD-V `SVM` / 4-level `NPT` (plus Intel `EPT`), Firecracker-style Ring-3 `lexvmm` (zero legacy device emulation in Ring 0), and **`9–13 µs` zero-copy `HiperSockets`** guest-to-host IPC.

→ Deep dive: **[Tickless Idle, Hardware Hardening, Cloud Guest & `LexLPAR`](lexell/kernel-poc/docs/POWER_AND_CLOUD.md)**

### 8. Mainframe Multi-Node Orchestration Without Kubernetes (`LexSysplex`)
Instead of layering Docker, `containerd`, Kubernetes, `etcd`, CNI overlays, and Envoy sidecars on top of Linux, **LexSysplex** coordinates 3 to 16 servers with a single **`652 KiB` pure-Lexell daemon (`lexplex`)** and a tiny Ring-0 VIP routing table:
- **Zero-overlay `LexWire` VIPs:** Unmodified apps use standard `bind()`/`connect()` across servers while carrying `QOS_LATENCY_SLA` priority tags and stale-generation protection end-to-end (`MSS = 1360`, OpenStack-safe).
- **`5 ms` deduplicated deploys (`LexCAS`):** Content-addressed 64 KiB SHA-256 chunks pinned locally with per-service RAM quotas (`memLimitPages`).
- **`2–4 ms` hard-failover & `1.7 ms` signed fleet hot-swaps:** Proven live on a 3-VM KVM cluster — surviving `kill -9` on an entire VM with **0 lost committed transactions**, rolling out Ed25519-signed kernel upgrades with **0 dropped connections**, and automatically rolling back a faulty canary in **`1.6 ms`**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-sysplex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-sysplex-light.svg">
  <img alt="LexSysplex 3-node architecture diagram showing embedded 652 KiB Raft control plane, LexCAS 5 ms deployments, 16-byte LexWire VIP routing with SLA tags, 2-4 ms kill -9 hot standby failover, and 1.6 ms signed canary kernel hot-swaps" src="lexell/docs/charts/lexkernel-sysplex-light.svg">
</picture>

→ Deep dive: **[LexSysplex: Mainframe Multi-Node Orchestration Without Kubernetes](lexell/kernel-poc/docs/LEXSYSPLEX.md)**

### 9. Keep your existing Linux software — adopt native features at your own pace
You do not have to throw away your existing ecosystem. LexKernel runs **unmodified Linux x86-64 binaries** (static and dynamic) alongside native zero-syscall Lexell services — including real [`LexDB`](LEXDB.md), `httpd`, `lexell/busybox` and unmodified C BusyBox (`>200` applets), native `htop`, and Arch Linux `bash`, `python3`, `curl`, `lua`, and `sqlite3`.

→ Deep dive: **[Linux Binary Compatibility & Native Lexell Apps](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)**

---

## At a glance: Linux vs. LexKernel

| | Traditional Linux | LexKernel |
|---|---|---|
| **Kernel bug blast radius** | Whole server panics & reboots | **1 task terminated**; server stays online |
| **Kernel security upgrades** | Reboot or fragile multi-stack livepatch | **Live per-core rollover** (~1 ms, 0 dropped traffic) |
| **Kernel locks** | Thousands of spinlocks & mutexes | **0 atomic `LOCK` instructions** (verified every build) |
| **Background kernel threads** | Hundreds of worker threads | **0 kernel threads**; one empty 16 KiB stack per core |
| **Idle CPU wakeups** | Periodic background timer ticks | **0 wakeups/sec** (true tickless `TSC-Deadline`) |
| **QoS under heavy disk load** | Background writes clog shared queues | **End-to-end SLA tags** + 25% reserved disk queue slots |
| **Cross-core bulk IPC** | Byte copies + locks | **Zero-copy memory grants** (0 bytes copied) |
| **Drivers & filesystems** | 30M+ lines inside privileged kernel | **Restartable user-space apps** (`< 30K`-line core kernel) |
| **Cloud guest provisioning** | 10–30 s Python `cloud-init` | **0.62 ms** built-in OpenStack `config-2` |
| **Built-in VM hypervisor** | Heavyweight KVM + QEMU stack | **`+850`-line `LexLPAR`** + Ring-3 `lexvmm` (`9–13 µs` `HiperSockets`) |
| **Multi-node orchestration** | 3M+ LOC K8s + `etcd` + Docker + Envoy (~1.5 GiB) | **`652 KiB` `LexSysplex`** (7 ms election, 2–4 ms failover, 1.7 ms fleet hot-swap) |
| **Existing Linux programs** | Native | **Unmodified Linux x86-64 binaries** supported |

---

## Head-to-Head KVM Benchmarks: LexKernel vs. Linux 7.3.6

Measured on identical QEMU/KVM virtual machines at **fixed 3.8 GHz (`cpu-boost off`)** via [`run_vs_linux.py`](lexell/kernel-poc/benchmarks/run_vs_linux.py):

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on cross-core IPC latency, verified disk-to-CRC-to-TCP serving, and saturated disk SLA P99 latency" src="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-wave1-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-wave1-light.svg">
  <img alt="Wave 1 head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on syscalls (4.3x faster), pipe ping-pong (3.1x faster), mmap fault/munmap (7.4x faster), 4-core SMP scaling (3.7x faster), and Ring-3 ext4 I/O" src="lexell/docs/charts/lexkernel-bench-wave1-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-wave2-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-wave2-light.svg">
  <img alt="Wave 2 head-to-head KVM benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on LexDB CRC32C page-store OLTP + concurrent compaction and real Lexell userland BusyBox pipeline + live httpd.lxl HTTP/1.1 serving" src="lexell/docs/charts/lexkernel-bench-wave2-light.svg">
</picture>

→ Full 8-suite measurements & analysis: **[Zero-Lock Performance, Enclaves, Pipelines & Wave 1/2 Benchmarks](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)**

---

## Working live today (51 automated KVM gates)

Every commit is verified across **51 automated QEMU/KVM end-to-end tests** (47 single-node gates + 4 live 3-VM `LexSysplex` cluster gates) — compiled directly by Lexell with **zero `gcc`**:

- **Live 3-VM `LexSysplex` clusters (Gates 47–50):** Embedded `lexdb_store` Raft (`7–8 ms` election, `652 KiB` RSS, `1,000`-run crash/partition fuzz test with `0` split-brain), `5 ms` `LexCAS` deploys, OpenStack-safe 16-byte `LexWire` VIP routing with SLA propagation, `lxlc --deterministic` stateful actors surviving full-VM `kill -9` in **`2–4 ms`** with **`0` lost transactions**, Ed25519-signed fleet canary hot-swaps (`1.7 ms`, `60/60` zero-drop load) with automatic `1.6 ms` `FFDC` rollback, Prometheus `/metrics`, and RFC 5424 Syslog.
- **Boots on real 64-bit UEFI, OpenStack clouds & runs nested hardware VMs (`LexLPAR`):** Pure 64-bit UEFI GPT disk image (`lexell-os.img`), self-healing `lexinit` supervisor, tickless `0`-wakeup idle, KVM `pvclock`, multi-queue `virtio-net`, `virtio-rng`, **`0.62 ms`** `config-2` provisioning, graceful ACPI power-button shutdown, and **live nested AMD-V `SVM` + 4-level `NPT` hardware virtualization** (`8–13 µs` zero-copy `HiperSockets`).
- **Runs real production Lexell services, GUI task manager & unmodified Linux software:** Real [`LexDB`](LEXDB.md) (serving PostgreSQL SQL over TCP onto Ring-3 `ext4`), `httpd` HTTP/1.1 static server (**beating Linux 7.3.6 at `69 µs` / `14,050 req/s`**), double-buffered **`lextaskman` graphical task manager** on `1280×800×32` `/dev/fb0` (`2.1 ms` frames) with embedded `/dev/ptmx` pseudo-terminals, 100%-Lexell & unmodified C BusyBox (`>200` applets), native `htop --once` via `/proc`, Arch Linux `bash`, `python3`, `curl`, `lua`, `sqlite3`, multi-core `pthreads`, `256` FDs/`epoll` + `64 KiB` sliding-window TCP, and self-hosted `lxlc` compiling and live-upgrading LexKernel inside itself in **0.2 seconds**.
- **Cached, crash-safe user-space `ext4` & `ext2` (`lexfsd`) — beating Linux on `4K+fsync`, reads & `unlink`:** Bounded 16 MiB Clock-LRU cache, deferred group JBD2 commits, zero-copy `SHARE_RO` `mmap`, 256 KiB coalesced disk I/O, extents, and metadata checksums running cleanly in Ring 3 — passing host `e2fsck -fn` with zero errors.
- **Hardware-fenced Ring-3 drivers & security:** Restartable Intel Ethernet (`e1000e` with live DHCP) and USB 3.x (`xHCI` keyboard & storage) fenced by **both Intel VT-d and AMD-Vi** hardware IOMMUs, paired with `SMEP`/`UMIP`, capability drops, and `2 MiB` `MAP_HUGETLB` HugePages.
- **Zero-downtime mainframe guarantees proven live:** Zero-drop HTTP across live kernel hot-swap, sub-millisecond shadow-pair failover, and isolated fault recovery with zero leaked memory frames.

→ Full gate-by-gate engineering measurements & invariants: **[Verification & Live KVM Gate Matrix](lexell/kernel-poc/docs/VERIFICATION_AND_GATES.md)**

---

## Try it yourself

```bash
# Run all 47 single-node live QEMU/KVM verification gates (Gates 0–46)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run all 4 LexSysplex 3-VM live KVM cluster gates + 1,000-run Raft fuzz test (Gates 47–50)
python3 lexell/kernel-poc/tests/test_sysplex_3node.py

# Run head-to-head LexKernel vs. Linux KVM benchmarks (all 8 suites, fixed 3.8 GHz)
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py

# Build a bootable 64-bit UEFI GPT disk image (lexell-os.img)
bash lexell/kernel-poc/scripts/build_uefi_disk.sh /tmp/lexell-os.img

# Boot an interactive LexKernel serial console
bash lexell/kernel-poc/scripts/run_interactive.sh
```

---

## Deep Dives & Technical Documentation

- **Architecture guides (reader-friendly):**
  - [Zero-Downtime Reliability: FRR, FFDC, Shadow Pairs & Live Hot-Swap](lexell/kernel-poc/docs/RELIABILITY_AND_HOTSWAP.md)
  - [Zero-Lock Performance: Shared-Nothing Cores, WLM Enclaves, Channel Programs & Page Grants](lexell/kernel-poc/docs/ZERO_LOCK_PERFORMANCE.md)
  - [Hardware Driver Strategy & IOMMU User-Space Architecture (LexVFIO)](lexell/kernel-poc/docs/DRIVER_ARCHITECTURE.md)
  - [Crash-Safe User-Space Storage, Filesystems & Bounded Caching (`lexfsd`)](lexell/kernel-poc/docs/STORAGE_AND_FILESYSTEMS.md)
  - [Tickless Idle, Hardware Hardening, Cloud Guest & `LexLPAR`](lexell/kernel-poc/docs/POWER_AND_CLOUD.md)
  - [LexSysplex: Mainframe Multi-Node Orchestration Without Kubernetes](lexell/kernel-poc/docs/LEXSYSPLEX.md)
  - [Linux Compatibility & Native Lexell Applications](lexell/kernel-poc/docs/LINUX_COMPAT_AND_APPS.md)
  - [Verification & Live KVM Gate Matrix (Gates 0–50)](lexell/kernel-poc/docs/VERIFICATION_AND_GATES.md)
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
