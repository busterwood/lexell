# LexKernel

**Mainframe-inspired uptime, microkernel isolation, and zero-reboot security upgrades — on standard x86-64 hardware running your existing Linux software faster than Linux.**

Linux powers most of the internet because it runs everywhere — and because engineering teams have learned to work around its limits by **rebooting servers for kernel updates, keeping generous headroom against latency spikes, and building sprawling clusters to absorb single-driver crashes**.

Those everyday workarounds carry a real operational cost:

- **Security updates force downtime and reboots** — patching a traditional OS kernel means draining active users off the server, rebooting, and waiting minutes for apps and caches to warm back up.
- **One OS or driver bug crashes the whole machine** — with 30+ million lines of device drivers, filesystems, and core OS code sharing one privileged address space, a single bug takes down every app and user on the host.
- **Background I/O and lock contention spike response times** — when backups, log compaction, or analytics jobs saturate disk queues and shared kernel locks, foreground response times degrade unpredictably.

**LexKernel** combines two proven operating-system traditions — **mainframe-style fault containment and workload prioritization** with **modular microkernel isolation and self-healing user-space services** — in a compact, memory-safe core written in [Lexell](README.md) (roughly **0.2% the size of Linux**), while running your existing Linux programs unmodified. *(And when you run multiple servers, LexKernel pairs directly with **[LexPlex](LEXPLEX.md)** to replace Kubernetes and Docker in under 1 MB of RAM.)*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Comparison of Traditional Monolithic Linux vs LexKernel across fault containment, live upgrades, lock-free scaling, background load, pluggable drivers, and service recovery" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## 1. Apply OS security patches in ~1 millisecond — zero reboot, zero dropped connections

**The problem today:** Patching a Linux kernel is risky and disruptive. Because hundreds of internal background threads sit paused mid-task inside old kernel code, live-patching is fragile — so operations teams drain customer traffic and reboot servers instead.

**How LexKernel solves it:** LexKernel runs **zero background kernel threads**. Between requests, every CPU core returns to a completely clean slate with all system state kept in one compact, organized memory layout. To apply a security update, LexKernel verifies the **post-quantum cryptographic signature**, loads the new kernel into memory, and rolls CPU cores onto it one by one in **~1 millisecond** — **zero reboot, zero dropped web requests, zero closed files or database connections**.

```mermaid
sequenceDiagram
    participant App as Running Apps & Active Connections
    participant C0 as CPU Core 0 (v1 → v2)
    participant C1 as CPU Core 1 (v1 → v2)

    Note over App: Actively serving web & database traffic...
    App->>C0: Apply post-quantum signed OS update (v2)
    C0->>C0: Verify quantum-safe signature & compatibility
    C0->>C1: Switch Core 1 cleanly between tasks
    C1-->>C0: Core 1 now running v2
    C0->>C0: Switch Core 0 cleanly between tasks
    C0-->>App: Update complete (~1 ms)
    Note over App: Traffic continues uninterrupted — 0 dropped bytes, 0 reboot
```

→ *Technical deep dive:* **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**

---

## 2. Modular, self-healing user-space services — a bug stops one service, never the server

**The problem today:** Over 70% of Linux is device drivers and filesystem code running inside the most privileged part of the operating system. If a single bug triggers anywhere inside a network driver, USB controller, or filesystem, the entire server panics and drops every connected user.

**How LexKernel solves it:** Complex subsystems live *outside* the kernel as ordinary, restartable user-space services, backed by four layers of containment:

- **Pluggable filesystems and drivers:** Filesystems (`ext4` via `lexfsd`, clean-room pure-Lexell [`btrfs`](lexell/docs/lexkernel/btrfs.md) via `lexbtrfsd`, and native post-quantum [`LexFS`](LEXFS.md) via `lexfsd_native`), USB storage, input devices, and custom hardware plug cleanly into normal file paths — even stacking on top of each other (such as `ext4` running over a USB drive) — without bloating or endangering the core kernel.
- **Hardware-fenced drivers:** Network cards, USB controllers, and storage devices talk to their user-space drivers through a CPU hardware memory fence (IOMMU) that physically blocks any misbehaving card from touching the OS or other applications.
- **Self-healing supervision:** A dedicated user-space supervisor watches every system service with active heartbeats, restarts crashed or stalled drivers in milliseconds, breaks crash loops automatically, and runs alongside a sibling guardian that watches the supervisor itself.
- **Task-only fault containment & lean server builds:** Every CPU core operates as an independent island; an unexpected kernel fault captures a diagnostic snapshot and stops **only that one task**. Headless server builds also strip out desktop and virtualization modules completely.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Hardware cards fenced by CPU memory protection talking to restartable user-space driver and filesystem processes above a compact core kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ *Technical deep dives:* **[Task-Only Fault Isolation & Ring-3 Supervision](lexell/docs/lexkernel/fault-isolation.md)** · **[Hardware-Fenced Drivers, Pluggable Resource Managers & Crash-Safe `ext4`](lexell/docs/lexkernel/userspace-drivers-and-storage.md)** · **[Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)](lexell/docs/lexkernel/btrfs.md)** · **[Native Post-Quantum CoW Filesystem (`LexFS`)](LEXFS.md)**

---

## 3. Predictable response times — even under heavy background load

**The problem today:** On mixed workloads, foreground response times often spike well before a server runs out of CPU — a background backup, build, or compaction job floods the SSD queue, crowds out system services, or stalls shared filesystem workers, leaving urgent customer requests stuck in line.

**How LexKernel solves it:** Priorities follow every request end-to-end — across CPU cores, user-space services, and all the way down to flash storage:

- **Fair, priority-aware scheduling:** Every workload gets a clear service tier (*Critical*, *Latency-Sensitive*, *Interactive*, or *Background*) — giving urgent customer requests fast response times without ever starving background jobs.
- **Automatic priority hand-off across services:** When an urgent request calls into a user-space filesystem or driver, its priority travels with the request automatically so background traffic can never cause stalls inside shared OS services.
- **Borrowable OS service core & workload placement:** Instead of letting noisy background jobs crowd out system services, LexKernel keeps a protected home core for OS services — yet lets foreground apps **borrow** its spare capacity whenever the server is busy, and reclaims it in microseconds the moment system I/O arrives. Teams can also tag apps with a simple placement preference (*packed* for tightly shared databases, *spread* for stateless web services, or *isolated* for event loops) so the OS matches each service to the CPU's cache layout with zero code changes.
- **Reserved hardware SSD headroom:** Out of every storage queue, **25% of hardware slots are kept from background (`batch`) work** — keeping foreground response times flat even while background jobs saturate disk and CPU at 100%.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Priority-aware per-core scheduling, priority hand-off, and 25% permanently reserved hardware SSD slots keeping foreground tail latency flat under 100% background saturation" src="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

→ *Technical deep dive:* **[End-to-End WLM EEVDF Scheduling, Elastic Service Core, Topology & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**

---

## 4. Zero-lock scaling built for modern multi-core servers

**The problem today:** Traditional operating systems were designed around a single CPU sharing one pool of memory. As servers scaled to dozens or hundreds of cores across chiplets and sockets, kernels piled on thousands of internal locks — burning CPU time waiting on locks, bouncing cache lines across sockets, and fighting hardware layout.

**How LexKernel solves it:** LexKernel is designed from day one for modern multi-core hardware using a **shared-nothing architecture** — automatically verified on every build to contain **zero internal CPU locks**:

- **Independent CPU islands (up to 255 cores):** Each core owns its own local memory pool and hardware I/O queues, coordinating with other cores through lightweight lock-free queues instead of shared global locks.
- **Hardware-aware by default:** Automatically understands modern CPU layouts — Hyper-Threading siblings, shared cache chiplets, multi-socket memory, and hybrid Performance/Efficiency cores — placing work where it stays fast and cache-local.
- **Zero-copy fast paths:** Built-in read-only memory sharing, transparent huge pages, fast user-space clocks, and direct-to-hardware I/O rings cut wasted data copies and system-call overhead across both native and unmodified Linux workloads.

→ *Technical deep dive:* **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**

---

## 5. Run your existing Linux software today — faster, with no rewrites

**The problem today:** Clean-slate operating systems almost always stall on the same real-world obstacle: nobody wants to rewrite years of battle-tested applications, runtimes, and databases just to adopt a safer OS.

**How LexKernel solves it:** LexKernel runs **unmodified Linux x86-64 programs** out of the box alongside native Lexell services — including **.NET 10, OpenJDK 21, Go, Node.js, Python, Ruby, Rust, PostgreSQL, Git, SQLite**, `bash`, `curl`, and BusyBox — reading and writing standard Linux `ext4` disks that mount cleanly on both LexKernel and Linux.

Head-to-head on identical KVM hardware against Linux 7.3.6, **all 8 of 8 unmodified production runtimes run faster on LexKernel** — up to **1.75× faster** on `.NET 10` and **1.43× faster** on `OpenJDK 21`:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-runtimes-8of8-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-runtimes-8of8-light.svg">
  <img alt="Head-to-head KVM benchmark chart showing all 8 unmodified Linux runtimes running faster on LexKernel than Linux 7.3.6: .NET 10 1.75x, OpenJDK 21 1.43x, Go 1.27 1.12x, Node.js 26 1.07x, Python 3.14 1.05x, PostgreSQL 18.7 1.03x, Ruby 3.4 YJIT 1.03x, and Rust tokio 1.00x" src="lexell/docs/charts/lexkernel-runtimes-8of8-light.svg">
</picture>

→ *Technical deep dives:* **[Linux Binary Compatibility (211 Syscalls) & Full Benchmarks vs. Linux 7.3.6](lexell/docs/lexkernel/linux-compatibility.md)** · **[Full Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**

---

## 6. Silent idle CPUs, instant cloud startup & optional built-in VMs

**The problem today:** Standard cloud servers wake idle CPU cores hundreds of times per second just to check timers, spend 10 to 30 seconds running cloud startup scripts before accepting traffic, and require heavy extra stacks to host isolated virtual machines.

**How LexKernel solves it:**
- **Zero wakeups when idle:** Idle CPU cores turn off periodic timers completely (**0 wakeups per second**), saving datacenter power and preserving thermal Turbo headroom for busy cores while waking in under half a millisecond when traffic arrives.
- **Sub-millisecond cloud boot:** Built-in cloud setup configures networking, hostnames, and hardware randomness in **0.62 milliseconds** — and flushes disks cleanly on cloud power-down signals.
- **Optional built-in virtualization:** Hosts isolated hardware virtual machines with memory-speed guest-to-host communication (and compiles out completely in headless server builds).

→ *Technical deep dive:* **[Tickless Idle, Sub-Millisecond Cloud Boot, Server Profile & Built-In `LexVM`](lexell/docs/lexkernel/power-cloud-and-vm.md)**

---

## 7. A network and fair shares that the kernel enforces

**The problem today:** Network rules usually live in a separate stack of overlays, firewalls and proxies, and one busy tenant can take the CPU, disk and network from the others unless somebody tunes limits for every container.

**How LexKernel solves it:** The kernel holds the rules and the shares itself. [LexPlex](LEXPLEX.md) sets them for the services it deploys:

- **A private network by default:** each team service has its own `127.0.0.1`, and another team cannot connect to it until it is let in.
- **Rules by address:** which services may connect, what a service may reach outside the cluster, and who may come in from outside. Open TCP connections that a new rule forbids are ended.
- **Shares between teams:** when teams compete, the CPU, the file server and each node's network link are divided by team weight, then by priority class. A share is not a speed limit, and it is per machine.

→ *Technical deep dives:* **[Networking: Who Can Reach What](lexell/docs/lexplex/networking-and-lexwire.md)** · **[Team Shares: CPU, Disk and Network](lexell/docs/lexplex/team-shares.md)**

---

## Running more than one server? Meet LexPlex

When you scale from a single machine to a rack of **3 to 16 servers**, **[LexPlex](LEXPLEX.md)** builds directly on LexKernel to replace Kubernetes, Docker, `etcd`, CoreDNS, and Envoy in a single **`2.4 MB` binary (`16.5 MiB` live KVM RSS)** — adding **2–4 ms automatic server failover**, **zero-reboot post-quantum signed canary OS rollouts**, **4 ms deduplicated Linux container deployments**, **mandatory post-quantum cryptography**, and **built-in `*.lex` DNS with cross-server priority routing**.

→ **[Explore LexPlex (Top-Level Cluster Overview)](LEXPLEX.md)**

---

## At a glance: Traditional Linux vs. LexKernel

| What matters in production | Traditional Monolithic Linux | LexKernel |
|---|---|---|
| **OS kernel security updates** | Drain traffic & reboot (or fragile livepatch) | **~1 ms post-quantum signed live update** (`0` dropped requests, `0` reboot) |
| **OS or driver bug blast radius** | Whole server panics & drops all users | **1 task stopped**; user-space drivers & `ext4` restart in milliseconds |
| **Driver & filesystem architecture** | 30M+ lines of privileged kernel code | **Pluggable user-space drivers** above a **compact ~75K-line core** (~0.25% of Linux) |
| **Service health & recovery** | External tools; crashed kernel drivers need reboot | **Self-healing user-space watchdog & guardian** recover stalled services in ms |
| **Tail latency under background load** | Requires careful tuning to avoid queue stalls | **Bounded P99 under saturation** via priority scheduling, borrowable OS core & 25% reserved SSD slots |
| **Multi-core internal locks** | Thousands of contended spinlocks & mutexes | **Zero locks** (hardware-aware scaling up to `255` cores, verified every build) |
| **Unmodified Linux runtime speed** | Baseline (Linux 7.3.6) | **8 / 8 production runtimes faster** on identical KVM (up to **`1.75×` faster**) |
| **Post-quantum security** | Manual opt-in; classical crypto by default | **Mandatory post-quantum security** & fail-closed network isolation |
| **Idle CPU wakeups** | Hundreds of timer ticks per second | **Zero wakeups/sec** (true tickless idle) |
| **Cloud VM provisioning** | 10 – 30 s Python `cloud-init` boot scripts | **0.62 ms** built-in cloud provisioning |
| **Existing Linux applications** | Native | **Unmodified Linux x86-64 binaries** (.NET 10, OpenJDK, Rust, Go, PostgreSQL, Node.js, Python, Ruby) |

---

## Try it yourself

Every commit compiles directly with Lexell (`0` GCC required for the kernel) and runs a full suite of live QEMU/KVM verification gates and head-to-head runtime benchmarks against Linux 7.3.6:

```bash
# Run any unmodified Linux binary on LexKernel in one command (auto-stages ldd closure)
lexell/lexkernel/scripts/lexkernel-run --cpus 2 --mem 512M /usr/bin/env

# Run public readiness gates (MAP_SHARED writeback, cache reclaim, deterministic OOM, lexkernel-run)
python3 lexell/lexkernel/tests/test_public_readiness.py

# Run hard power-loss durability gate (QEMU SIGKILL mid-write + JBD2 replay + e2fsck)
python3 lexell/lexkernel/tests/test_power_loss_durability.py

# Run adversarial WAN packet-parser fuzzer against Ring-0 net.lxl
python3 lexell/lexkernel/tests/test_net_packet_fuzz.py

# Run single-server live QEMU/KVM verification gates (core, NUMA, 72-vCPU, resource managers)
python3 lexell/lexkernel/tests/test_kvm_e2e.py

# Run unmodified Go, PostgreSQL, Node.js & 16-core scaling tests
python3 lexell/lexkernel/tests/test_server_software.py

# Run bare-metal PCIe NVMe + hardware-fenced Intel Ethernet driver test
python3 lexell/lexkernel/tests/test_bare_metal.py

# Run 8-runtime head-to-head LexKernel vs. Linux 7.3.6 KVM benchmarks
python3 lexell/lexkernel/benchmarks/run_runtimes_vs_linux.py

# Build and test a pure-UEFI USB stick image (stacked user-space ext4 over user-space USB storage)
bash lexell/lexkernel/scripts/build_usb_image.sh /tmp/lexell-usb.img
python3 lexell/lexkernel/tests/test_usb_boot.py

# Test the LexOS supervisor (watchdog, crash-loop protection & sibling guardian)
python3 lexell/lexkernel/tests/test_lexdesk_lexinit.py
```

---

## Engineering Deep Dives (Level 2)

1. **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**
2. **[Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision](lexell/docs/lexkernel/fault-isolation.md)**
3. **[End-to-End WLM EEVDF Scheduling, Elastic Service Core, Topology & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**
4. **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**
5. **[Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4`](lexell/docs/lexkernel/userspace-drivers-and-storage.md)** · **[Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)](lexell/docs/lexkernel/btrfs.md)** · **[Native Post-Quantum CoW Filesystem (`LexFS`)](LEXFS.md)**
6. **[Linux Binary Compatibility (211 Syscalls) & Runtime Benchmarks](lexell/docs/lexkernel/linux-compatibility.md)** · **[Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**
7. **[Tickless Idle, Sub-Millisecond Cloud Boot, Modular Server Profile & Built-In `LexVM`](lexell/docs/lexkernel/power-cloud-and-vm.md)**
8. **[Full Verification & Live KVM Gate Matrix](lexell/docs/lexkernel/verification-and-gates.md)** · **[LexPlex Multi-Server Platform](LEXPLEX.md)** · **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)**
9. **[LexDesk & LexOS: Native Desktop on LexellKernel](LEXDESK.md)** — bootable UEFI/GPT image, pure-Lexell `lexinit` supervisor, `lexpkg`/LexCAS, user-space input & multi-head display ([technical reference](lexell/lexkernel/docs/LEXDESK.md)).
10. **[Security Model, Threat Boundaries & Known Limits](lexell/docs/lexkernel/security-and-limits.md)** — verified CPU mitigations (`SMEP`/`UMIP`/`PCID`/`NXE`, HHDM `uaccess`, `seccomp-bpf`, `LexVFIO` IOMMU), mandatory post-quantum signing, threat scope, and honest compatibility matrix.
11. **[Networking: Who Can Reach What, DNS, Encryption and `LexWire`](lexell/docs/lexplex/networking-and-lexwire.md)** · **[Team Shares: CPU, Disk and Network](lexell/docs/lexplex/team-shares.md)**
12. **[LexWatch: Hardened Zero-Agent Observability](LEXWATCH.md)** — Ring-0 split SMF telemetry rings (`SYS_LEXELL_WATCH_ATTACH`/`CTL`), zero-lock L4/L7 golden signals & M:N-safe `WLM` attribution, `PTE_MMIO`-safe `%rbp` walks, `DAE`/`FFDC` crash deduplication, and `BatchBg` triage console.
