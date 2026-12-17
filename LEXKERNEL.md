# LexKernel

**Mainframe-inspired uptime, microkernel modularity, and zero-reboot security upgrades — on standard x86-64 hardware running your existing Linux software.**

Linux powers most of the internet because it runs everywhere — and because engineering teams have learned to work around its limits by **rebooting servers for kernel updates, keeping generous headroom against tail-latency spikes, and building sprawling clusters to absorb single-driver crashes**.

Those everyday workarounds carry a real operational cost:

- **Security updates force downtime and reboots** — patching a traditional OS kernel means draining active users off the server, rebooting, and waiting minutes for apps and caches to warm back up.
- **One OS or driver bug crashes the whole machine** — with 30+ million lines of device drivers, filesystems, and core OS code sharing one privileged address space, a single bug takes down every app and user on the host.
- **Background I/O and lock contention spike tail latency** — when backups, log compaction, or analytics jobs saturate disk queues and shared kernel locks, foreground response times degrade unpredictably.

**LexKernel** combines two proven operating-system traditions — **mainframe-style fault containment and workload prioritization** with **modular microkernel isolation and self-healing user-space services** — in a clean, memory-safe kernel written in [Lexell](README.md) (**under 50,000 lines of core code**), while still running your existing Linux programs unmodified. *(And when you run multiple servers, LexKernel pairs directly with **[LexPlex](LEXPLEX.md)** to replace Kubernetes and Docker in under 1 MB of RAM.)*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Comparison of Traditional Monolithic Linux vs LexKernel across fault containment, live upgrades, lock-free scaling, background load, pluggable drivers, and service recovery" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## 1. Apply OS security patches in ~1 millisecond — zero reboot, zero dropped connections

**The problem today:** Patching a Linux kernel is risky and disruptive. Because hundreds of internal background threads sit paused mid-task inside old kernel code, live-patching is fragile — so operations teams drain customer traffic and reboot servers instead.

**How LexKernel solves it:** LexKernel runs **zero background kernel threads**. Between requests, every CPU core returns to a completely clean slate with all state stored in one compact, version-checked table. To apply a security update, LexKernel verifies the **post-quantum cryptographic signature**, loads the new kernel into memory, and rolls CPU cores onto it one by one in **~1 millisecond** — **zero reboot, zero dropped web requests, zero closed files or database connections**.

```mermaid
sequenceDiagram
    participant App as Running Apps & Active Connections
    participant C0 as CPU Core 0 (v1 → v2)
    participant C1 as CPU Core 1 (v1 → v2)

    Note over App: Actively serving web & database traffic...
    App->>C0: Apply post-quantum signed OS update (v2)
    C0->>C0: Verify post-quantum signature & ABI
    C0->>C1: Switch Core 1 cleanly between tasks
    C1-->>C0: Core 1 now running v2
    C0->>C0: Switch Core 0 cleanly between tasks
    C0-->>App: Update complete (~1 ms)
    Note over App: Traffic continues uninterrupted — 0 dropped bytes, 0 reboot
```

→ *How it works under the hood:* **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**

---

## 2. Modular, self-healing user-space services — a bug stops one service, never the server

**The problem today:** Over 70% of Linux is device drivers and filesystem code running inside the most privileged part of the operating system. If a single bug triggers anywhere inside a network driver, USB controller, or filesystem, the entire server panics and drops every connected user.

**How LexKernel solves it:** Complex subsystems live *outside* the kernel as ordinary, restartable user-space services, backed by four layers of containment:

- **Pluggable user-space resource managers:** Filesystems (`ext4`), USB storage, input decoding, and custom devices register paths cleanly into the normal POSIX namespace behind one uniform, pipelined shared-memory channel — even stacking on top of each other (such as user-space `ext4` running over user-space USB storage) without adding bloat to the core kernel.
- **Hardware-fenced drivers:** Network cards, USB controllers, and storage devices talk to their user-space drivers through a CPU hardware memory fence (IOMMU) that physically blocks any misbehaving card from touching the OS or other applications.
- **Self-healing supervision in user space:** Rather than cramming failover policy into the kernel, the system supervisor watches every service with active heartbeats, restarts crashed or stalled drivers in milliseconds, breaks crash loops automatically, and runs alongside a sibling guardian that monitors the supervisor itself.
- **Task-only kernel fault recovery & modular builds:** Every CPU core operates as an independent island; an unexpected kernel fault records a diagnostic snapshot and stops **only that one task**. Headless server builds also strip out desktop and virtualization modules completely.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Hardware cards fenced by CPU memory protection talking to restartable user-space driver and filesystem processes above a compact core kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ *How it works under the hood:* **[Task-Only Fault Isolation & Ring-3 Supervision](lexell/docs/lexkernel/fault-isolation.md)** · **[Hardware-Fenced Drivers, Pluggable Resource Managers & Crash-Safe `ext4`](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**

---

## 3. Predictable tail latency even under heavy background load

**The problem today:** On mixed workloads, foreground response times often spike well before a server runs out of CPU — a background backup, build, or compaction job floods the SSD hardware queue, or starves a shared filesystem process, leaving urgent customer requests stuck behind bulk work.

**How LexKernel solves it:** Priorities follow work end-to-end from the application across user-space servers all the way down to flash silicon:

- **Fair deadline scheduling:** Every task runs under a lock-free per-core fair-deadline scheduler (`EEVDF`) unified with explicit service classes (*Critical*, *Latency-Sensitive*, *Interactive*, and *Background*) and standard Linux priorities — giving urgent work fast response times without starving background jobs.
- **Automatic priority inheritance across services:** When an urgent request calls into a user-space filesystem, device manager, or local server, its scheduling weight temporarily travels with the request so background traffic can never cause priority inversion inside user-space OS services.
- **Elastic ("borrowable") Service Core & declarative cache-coupling policy:** Extending the same work-conserving headroom model from disk to CPU — inspired by IBM z/OS *HiperDispatch* and modern OS research (*FlexSC*, *fos/Barrelfish*, *Shenango*, and *Caladan*) — Core 0 (and its Hyper-Threading/SMT sibling) acts as an elastic home for OS services (`lexfsd`, `lexnetd`, `lexplex`, `lexinit`) on any 2–255 core machine, while a 2-bit `EnclaveTag` `PlacementHint` (`auto`, `packed`, `spread`, `reactor` — also configurable per container via `coupling:` in `lex.yaml`) lets services declare vertical L2/L3 chiplet packing, horizontal cross-CCD/NUMA spreading, or dedicated event-loop reactor isolation with zero code changes. Background jobs stay off Core 0, interactive and SLA threads fill app cores first and smoothly **borrow** Core 0 under full saturation for 100% CPU utilization, OS daemons **reclaim** Core 0 in microseconds the instant I/O arrives, and an uncontested Core 0 runs zero-waste adaptive polling (`0` IPIs, dropping to tickless idle when quiet).
- **Reserved hardware SSD headroom:** Out of every storage queue, **25% of hardware slots remain permanently reserved** for urgent requests — keeping foreground P99 latency steady even while background jobs saturate disk and CPU at 100%.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Per-core EEVDF scheduling, priority inheritance, and 25% permanently reserved hardware SSD slots keeping foreground tail latency flat under 100% background saturation" src="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

→ *How it works under the hood:* **[End-to-End WLM EEVDF Scheduling, Elastic Service Core, Topology & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**

---

## 4. Zero-lock scaling across modern multi-socket servers

**The problem today:** As servers grow to dozens or hundreds of CPU cores across multiple NUMA sockets, traditional kernels spend increasing time contending on internal spinlocks, bouncing cache lines across sockets, and polling idle queues.

**How LexKernel solves it:** Every LexKernel build is automatically verified to contain **zero internal CPU locks**. Up to **255 CPU cores** each operate as an independent shared-nothing island backed by their own local NUMA memory pool, hardware-topology-aware placement (**SMT physical-core-first**, **Core-0 SMT sibling protection**, **shared-L2 cluster spreading**, **1-NUMA multi-CCD L3 locality**, and **Intel hybrid P-core / E-core WLM mapping**), and a compact **`19.4 KiB` hot `CoreLocal`** (with all assembly trap fields packed under `640 B` in Page 0 and cold device state carved into a separate `CoreColdState` slab), coordinating through lock-free peer queues with a 2-bit header urgency flag, unified `CoreRpc`, `WaitHead` readiness, `lxl_replay_syscall`, 1-way pipelined FD teardown, hysteresis-triggered lock-free socket ownership migration, microsecond `TSC_DEADLINE` `nanosleep`/`futex` timers, and O(1) `WaitTracker` wakeups. Fast user-space timekeeping (`clock_gettime` + `rdtscp` `getcpu`), Ring-3 AVX-512 (`XCR0 = 0xE7`) + `xsaveopt64`, active-CR3 TLB shootdowns, transparent `2 MiB` demand huge pages (including `MAP_SHARED` & `brk`), in-kernel HHDM read-only page cache (`LexFsDataCache`), zero-bounce loopback TCP, and direct DMA I/O rings keep throughput high — letting **all 8 of 8 unmodified production runtimes** (**`.NET 10` Kestrel `1.75×`**, **OpenJDK 21 LTS `1.43×`**, **Go 1.27 `1.12×`**, **Node.js v26 `1.07×`**, **Python 3.14 `1.05×`**, **PostgreSQL 18.7 `1.03×`**, **Ruby 3.4 `--yjit` `1.03×`**, and **Rust `tokio` `1.00×`**) beat Linux 7.3.6 on identical KVM hardware.

→ *How it works under the hood:* **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**

---

## 5. Run your existing Linux software today — no rewrites required

**The problem today:** Clean-slate microkernels and experimental operating systems almost always stumble on the same real-world obstacle: nobody wants to rewrite years of battle-tested applications, runtimes, and databases just to adopt a better OS.

**How LexKernel solves it:** LexKernel runs **unmodified Linux x86-64 binaries** out of the box alongside native Lexell applications — including **Rust**, **OpenJDK 21 LTS**, **.NET 10**, **Ruby 3.4**, **Python 3.14**, **Git**, **Go**, **PostgreSQL**, **Node.js**, **SQLite**, `bash`, `curl`, and BusyBox — reading and writing standard Linux `ext4` disks that mount cleanly on both LexKernel and Linux. Head-to-head on identical KVM hardware against Linux `7.3.6`, **all 8 of 8 unmodified scaled runtimes beat Linux** — **`.NET 10.0.14` Kestrel (`1.75×` faster workload, `1.18×` faster cold VM)**, **OpenJDK 21 LTS (`1.43×` faster workload, `1.27×` faster cold VM)**, **Go 1.27 (`25,000` reqs, `1.12×` faster)**, **Node.js v26 (`1.07×` faster)**, **Python 3.14 (`1.05×` faster)**, **PostgreSQL 18.7 (`1.03×` faster)**, **Ruby 3.4 `--yjit` (`1.03×` faster)**, and **Rust `tokio` (`1,000` TLS 1.3 reqs, `1.00×` faster)**.

→ *How it works under the hood:* **[Linux Binary Compatibility (217 Syscalls) & Benchmarks vs. Linux 7.3.6](lexell/docs/lexkernel/linux-compatibility.md)** · **[Full Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**

---

## 6. Silent idle CPUs, sub-millisecond cloud startup & built-in virtual machines

**The problem today:** Standard cloud servers wake idle CPU cores hundreds of times per second just to check timers, spend 10 to 30 seconds running cloud startup scripts before accepting traffic, and require heavy extra stacks to host isolated virtual machines.

**How LexKernel solves it:**
- **Zero wakeups when idle:** Idle CPU cores turn off periodic timers completely (**0 wakeups per second**), saving datacenter power and preserving thermal Turbo headroom for busy cores while waking in under half a millisecond when traffic arrives.
- **Sub-millisecond cloud boot:** Built-in cloud setup configures networking, hostnames, and hardware randomness in **0.62 milliseconds** — and flushes disks cleanly on cloud power-down signals.
- **Optional built-in virtualization:** Hosts isolated hardware virtual machines with memory-speed guest-to-host communication (and compiles out completely in headless server builds).

→ *How it works under the hood:* **[Tickless Idle, Sub-Millisecond Cloud Boot, Server Profile & Built-In `LexVM`](lexell/docs/lexkernel/power-cloud-and-vm.md)**

---

## Running more than one server? Meet LexPlex

When you scale from a single machine to a rack of **3 to 16 servers**, **[LexPlex](LEXPLEX.md)** builds directly on LexKernel to replace Kubernetes, Docker, `etcd`, CoreDNS, and Envoy in a single **`652 KB` daemon** — adding **2–4 ms automatic server failover**, **zero-reboot post-quantum signed canary OS rollouts**, **4 ms deduplicated Linux container deployments**, **mandatory post-quantum cryptography**, and **built-in `*.lex` DNS with cross-server priority routing**.

→ **[Explore LexPlex (Top-Level Cluster Overview)](LEXPLEX.md)**

---

## At a glance: Traditional Linux vs. LexKernel

| What matters in production | Traditional Monolithic Linux | LexKernel |
|---|---|---|
| **OS kernel security updates** | Drain traffic & reboot (or fragile livepatch) | **~1 ms post-quantum signed live update** (`0` dropped requests, `0` reboot) |
| **OS or driver bug blast radius** | Whole server panics & drops all users | **1 task stopped**; user-space drivers & `ext4` restart in milliseconds |
| **Driver & filesystem architecture** | 30M+ lines of privileged kernel code | **Pluggable user-space resource managers** above a **`~55,000`-code-LOC core** (`55,149` full / `53,680` server) |
| **Service health & recovery** | External tools; crashed kernel drivers need reboot | **Self-healing user-space watchdog & guardian** recover stalled services in ms |
| **Tail latency under background load** | Requires careful tuning to avoid queue stalls | **Bounded P99 under saturation** via EEVDF + priority inheritance + 25% reserved SSD slots |
| **Multi-core internal locks** | Thousands of contended spinlocks & mutexes | **Zero locks** (NUMA-aware scaling up to `255` cores, verified every build) |
| **Post-quantum security** | Manual opt-in; classical crypto by default | **Mandatory Hybrid PQC** + fail-closed kernel network fencing |
| **Idle CPU wakeups** | Hundreds of timer ticks per second | **Zero wakeups/sec** (true tickless idle) |
| **Cloud VM provisioning** | 10 – 30 s Python `cloud-init` boot scripts | **0.62 ms** built-in cloud provisioning |
| **Existing Linux applications** | Native | **Unmodified Linux x86-64 binaries** (.NET 10, OpenJDK, Rust, Go, PostgreSQL, Node.js, Python, Ruby) |

---

## Try it yourself

Every commit compiles directly with Lexell (`0` GCC required for the kernel) and runs a full suite of live QEMU/KVM verification gates and head-to-head runtime benchmarks against Linux 7.3.6:

```bash
# Run single-server live QEMU/KVM verification gates (core, NUMA, 72-vCPU, resource managers)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run unmodified Go, PostgreSQL, Node.js & 16-core scaling tests
python3 lexell/kernel-poc/tests/test_server_software.py

# Run bare-metal PCIe NVMe + hardware-fenced Intel Ethernet driver test
python3 lexell/kernel-poc/tests/test_bare_metal.py

# Run 8-runtime head-to-head LexKernel vs. Linux 7.3.6 KVM benchmarks
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py

# Build and test a pure-UEFI USB stick image (stacked user-space ext4 over user-space USB storage)
bash lexell/kernel-poc/scripts/build_usb_image.sh /tmp/lexell-usb.img
python3 lexell/kernel-poc/tests/test_usb_boot.py

# Test the LexOS supervisor (watchdog, crash-loop protection & sibling guardian)
python3 lexell/kernel-poc/tests/test_lexdesk_lexinit.py
```

---

## Engineering Deep Dives (Level 2)

1. **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**
2. **[Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision](lexell/docs/lexkernel/fault-isolation.md)**
3. **[End-to-End WLM EEVDF Scheduling, IPC Weight Donation & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**
4. **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**
5. **[Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4`](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**
6. **[Linux Binary Compatibility (216 Syscalls) & Runtime Benchmarks](lexell/docs/lexkernel/linux-compatibility.md)** · **[Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**
7. **[Tickless Idle, Sub-Millisecond Cloud Boot, Modular Server Profile & Built-In `LexVM`](lexell/docs/lexkernel/power-cloud-and-vm.md)**
8. **[Full Verification & Live KVM Gate Matrix](lexell/docs/lexkernel/verification-and-gates.md)** · **[LexPlex Multi-Server Platform](LEXPLEX.md)** · **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)**
9. **[LexDesk & LexOS: Native Desktop on LexellKernel](LEXDESK.md)** — bootable UEFI/GPT image, pure-Lexell `lexinit` supervisor, `lexpkg`/LexCAS, user-space input & multi-head display ([technical reference](lexell/kernel-poc/docs/LEXDESK.md)).
