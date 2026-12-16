# LexKernel

**Mainframe uptime, zero-reboot security upgrades, and twice the usable capacity per server — on standard x86-64 hardware running your existing Linux software.**

Linux powers most of the internet because it runs everywhere — and because engineering teams have learned to work around its limits by **buying twice as many servers as they need, rebooting machines for updates, and building sprawling clusters to survive crashes**.

Those everyday workarounds carry a huge hidden cost:

- **Security updates force downtime and reboots** — patching a traditional OS kernel means draining active users off the server, rebooting, and waiting minutes for apps and caches to warm back up.
- **One OS or driver bug crashes the whole machine** — with 30+ million lines of device drivers, filesystems, and core OS code sharing one giant pool of memory, a single bug takes down every app and user on the host.
- **You pay for twice the servers you actually need** — production Linux fleets routinely add new servers at **50%–60% CPU** because beyond that point, internal lock contention and background disk writes cause customer response times to spike unpredictably.

Fifty years ago, mainframes solved these exact problems because **rebooting was unacceptable and leaving half your hardware idle was unthinkable**. **LexKernel** brings those proven ideas to ordinary x86-64 servers in a clean, memory-safe kernel written in [Lexell](README.md) (**~48,000 lines of core code**, permanently capped under `50,000` LOC), without mainframe prices and without forcing you to rewrite your existing Linux programs. *(And when you run multiple servers, LexKernel pairs directly with **[LexPlex](LEXPLEX.md)** to replace Kubernetes and Docker in under 1 MB of RAM.)*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-compare-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-compare-light.svg">
  <img alt="Comparison of Traditional Monolithic Linux vs LexKernel across live upgrades, fault isolation, lock-free scaling, usable server capacity, and driver safety" src="lexell/docs/charts/lexkernel-compare-light.svg">
</picture>

---

## 1. Apply OS security patches in ~1 millisecond — zero reboot, zero dropped connections

**The problem today:** Patching a Linux kernel is risky and disruptive. Because hundreds of internal background threads sit paused mid-task inside old kernel code, live-patching is fragile — so operations teams drain customer traffic and reboot servers instead.

**How LexKernel solves it:** LexKernel runs **zero background kernel threads**. Between requests, every CPU core returns to a completely clean slate with all state stored in one compact, version-checked table. To apply a security update, LexKernel verifies the **post-quantum cryptographic signature** (`Ed25519 + ML-DSA-87` by default, or pure `ML-DSA-87` in CNSA 2.0 strict mode, over `SHA-384`), loads the new kernel into memory, and rolls CPU cores onto it one by one in **~1 millisecond** — **zero reboot, zero dropped web requests, zero closed files or database connections**.

```mermaid
sequenceDiagram
    participant App as Running Apps & Active Connections
    participant C0 as CPU Core 0 (v1 → v2)
    participant C1 as CPU Core 1 (v1 → v2)

    Note over App: Actively serving web & database traffic...
    App->>C0: Apply post-quantum signed OS update (v2)
    C0->>C0: Verify ML-DSA-87 + Ed25519 signature & ABI
    C0->>C1: Switch Core 1 cleanly between tasks
    C1-->>C0: Core 1 now running v2
    C0->>C0: Switch Core 0 cleanly between tasks
    C0-->>App: Update complete (~1 ms)
    Note over App: Traffic continues uninterrupted — 0 dropped bytes, 0 reboot
```

→ *How it works under the hood:* **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**

---

## 2. An OS or driver bug stops one request — never the whole server

**The problem today:** Over 70% of Linux is device drivers and filesystem code running inside the most privileged part of the operating system. If a single bug triggers anywhere inside a network driver, disk parser, or system call, the entire server panics and drops every connected user.

**How LexKernel solves it:** Three layers of fault isolation keep the machine online:
- **Isolated CPU cores:** Every CPU core operates as an independent island with its own memory pool. If an unexpected error occurs while handling a request, LexKernel saves a complete diagnostic snapshot, terminates **only that one task**, and keeps every other user and application running.
- **Sub-millisecond hot-standby processes:** Critical services can mirror their progress to a live shadow partner on another core that takes over instantly if the primary crashes.
- **Restartable user-space drivers & filesystems:** Complex hardware drivers (network cards, USB) and standard Linux `ext4` disk storage run *outside* the core kernel as ordinary, hardware-fenced applications. If a driver or filesystem ever crashes, LexKernel restarts it in milliseconds, replays any pending disk journal entries, and stays online.
- **Fail-closed kernel network fencing:** Multi-team services are isolated directly in Ring 0 with per-route access bitmasks (`-EACCES` on unauthorized cross-team or management traffic) — zero firewall rule bloat and zero proxy sidecars.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Hardware cards fenced by CPU memory protection talking to restartable user-space driver apps above a tiny under-50,000-line core kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ *How it works under the hood:* **[Task-Only Fault Recovery & Shadow Pairs](lexell/docs/lexkernel/fault-isolation.md)** · **[Hardware-Fenced User-Space Drivers & Crash-Safe `ext4` Storage](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**

---

## 3. Cut your server bill in half — predictable speed even at high load

**The problem today:** Most cloud fleets buy twice as many servers as their average traffic requires so CPUs hover around 50% utilization. Why? Because as soon as a background backup, log compaction, or analytics job kicks in, it floods the solid-state drive queue — forcing urgent customer requests to wait behind bulk background writes.

**How LexKernel solves it:** Every piece of work in LexKernel carries an explicit **Service-Level Priority** (*Critical*, *Latency-Sensitive*, *Interactive*, or *Background*) all the way from the application down to the physical storage drive. LexKernel **permanently reserves 25% of hardware SSD slots** exclusively for urgent requests — so even when background jobs run flat-out at 100%, customer response times stay fast and predictable.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Priority queues and 25% permanently reserved hardware SSD slots keeping customer tail latency flat even under 100% background disk saturation" src="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

→ *How it works under the hood:* **[End-to-End SLA Priority & Reserved Hardware Disk Headroom](lexell/docs/lexkernel/sla-scheduling.md)**

---

## 4. Over 3× faster multi-core scaling — zero internal locks, zero wasted copies

**The problem today:** As servers add more CPU cores, traditional kernels spend more and more time waiting on internal locks (`spinlocks` and `mutexes`) and copying data back and forth between applications and the OS on every disk read and network send.

**How LexKernel solves it:** Every LexKernel build is automatically verified to contain **zero CPU lock instructions**. Cores coordinate through fast, lock-free message queues and pass large buffers between applications by **sharing physical memory pages directly (zero bytes copied)**. High-throughput apps like [LexDB](LEXDB.md) can even submit a complete *read from disk → verify data checksum → send to network* pipeline in a single step without crossing back and forth across the OS boundary. In head-to-head virtual machine benchmarks at fixed 3.8 GHz, LexKernel scales **3.3× faster across cores than Linux 7.3.6** and runs [LexDB](LEXDB.md) OLTP queries **22% faster**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
  <img alt="Head-to-head benchmark chart at fixed 3.8 GHz comparing LexKernel vs Linux 7.3.6 on cross-core IPC, verified disk-to-network serving, and tail latency under disk saturation" src="lexell/docs/charts/lexkernel-bench-vs-linux-light.svg">
</picture>

→ *How it works under the hood:* **[Zero-Lock Cores, Zero-Copy Memory Sharing, Chained I/O & Linux 7.3.6 Benchmarks](lexell/docs/lexkernel/zero-lock-io.md)**

---

## 5. Run your existing Linux software today — no rewrites required

**The problem today:** Experimental operating systems almost always fail an obvious real-world test: nobody wants to throw away years of battle-tested applications, databases, and tools just to get a better kernel.

**How LexKernel solves it:** LexKernel runs **unmodified Linux x86-64 programs** out of the box alongside native Lexell applications, while cleanly preserving full 256-bit AVX2 vector state (`XSAVE64`) and Linux `ucontext_t` `SIGSEGV` register recovery per user task so workloads like **Rust (`tokio`/`axum`/`rustls`)**, **OpenJDK 21 LTS (HotSpot C1/C2 + G1GC + Virtual Threads)**, **.NET 10 (`CoreCLR` + RyuJIT + Server GC + ASP.NET Core Kestrel)**, **Ruby 3.4 `--yjit`**, **Python 3.14 (`asyncio` + `sqlite3`)**, **Git 2.56 (`git-remote-https` TLS 1.3 + `git-http-backend`)**, **Go 1.27**, multi-process **PostgreSQL 18.7**, **Node.js v26** (V8 JavaScript engine), `bash`, `curl`, `sqlite3`, BusyBox, and native [LexDB](LEXDB.md) run cleanly without touching SIMD registers inside the kernel — reading and writing standard Linux `ext4` disks (with `flock`/`fcntl` byte-range locks and `xattr`) that mount cleanly on both LexKernel and Linux. All 8 major unmodified runtimes are benchmarked head-to-head against Linux `7.3.6` on identical KVM hardware in **[Linux Binary Compatibility — Head-to-Head Runtime Benchmarks](lexell/docs/lexkernel/linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz)** — with unmodified **`.NET 10.0.14` Kestrel beating Linux `7.3.6` (`1.34×` faster workload, `1.08×` faster total VM)**, **OpenJDK 21 LTS (`1.02×`)** at parity, and **Node.js v26 (`1.19×`)**, **Rust (`1.19×`)**, **PostgreSQL 18.7 (`1.22×`)**, **Go 1.27 (`1.28×`)**, and **Python 3.14 (`1.36×`)** all close behind.

→ *How it works under the hood:* **[Linux Binary Compatibility (214 Syscalls) & Native Execution Tiers](lexell/docs/lexkernel/linux-compatibility.md)** · **[Full Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**

---

## 6. Silent idle CPUs, `< 1 ms` cloud startup & built-in virtual machines

**The problem today:** Standard cloud servers waste energy waking idle CPU cores hundreds of times per second just to run timer checks, spend **10 to 30 seconds** running Python startup scripts before a new cloud VM can accept traffic, and require heavy software stacks to host virtual machines.

**How LexKernel solves it:**
- **Zero wakeups when idle:** Idle CPU cores turn off periodic timers completely (**0 wakeups per second**), saving datacenter power and leaving maximum thermal Turbo headroom for busy cores while waking in under half a millisecond when traffic arrives.
- **Sub-millisecond cloud boot:** Built-in cloud setup configures networking, hostnames, and hardware randomness in **0.62 milliseconds** — and flushes disks cleanly on cloud power-down signals.
- **Built-in lightweight virtualization:** Hosts isolated hardware virtual machines directly with memory-speed (`9–13 µs`) guest-to-host communication.

→ *How it works under the hood:* **[Tickless Idle, Sub-Millisecond Cloud Boot & Built-In `LexVM` Virtualization](lexell/docs/lexkernel/power-cloud-and-vm.md)**

---

## Running more than one server? Meet LexPlex

When you scale from a single machine to a rack of **3 to 16 servers**, **[LexPlex](LEXPLEX.md)** builds directly on LexKernel to replace Kubernetes, Docker, `etcd`, CoreDNS, and Envoy in a single **`652 KB` daemon** — adding **2–4 ms automatic server failover**, **zero-reboot post-quantum signed canary OS rollouts**, **4 ms deduplicated Linux container deployments**, **mandatory post-quantum cryptography (`Ed25519 + ML-DSA-87`, `X25519 + ML-KEM-1024`, plus one-switch `cnsa2-strict` CNSA 2.0 mode)**, and **built-in `*.lex` DNS with cross-server priority routing**.

→ **[Explore LexPlex (Top-Level Cluster Overview)](LEXPLEX.md)**

---

## At a glance: Traditional Linux vs. LexKernel

| What matters in production | Traditional Monolithic Linux | LexKernel |
|---|---|---|
| **OS kernel security updates** | Drain traffic & reboot (or fragile livepatch) | **~1 ms post-quantum signed live update** (`0` dropped requests, `0` reboot) |
| **OS or driver bug blast radius** | Whole server panics & drops all users | **1 task stopped**; drivers & `ext4` restart in milliseconds |
| **Safe server CPU utilization** | Often capped at 50–60% to protect tail latency | **High utilization** via end-to-end SLA priority + 25% reserved SSD slots |
| **Multi-core internal locks** | Thousands of contended spinlocks & mutexes | **Zero locks** (automatically verified on every build) |
| **Core kernel codebase size** | 30,000,000+ lines in privileged kernel mode | **~52,000 lines** (`52,352` total LOC / `49,731` code LOC; drivers & filesystems in user space) |
| **Post-quantum security** | Manual opt-in; classical crypto by default | **Mandatory Hybrid PQC (`ML-DSA-87` + `ML-KEM-1024`, CNSA 2.0 ready)** + fail-closed Ring-0 ACLs |
| **Idle CPU wakeups** | Hundreds of timer ticks per second | **Zero wakeups/sec** (true tickless idle) |
| **Cloud VM provisioning** | 10 – 30 s Python `cloud-init` boot scripts | **0.62 ms** built-in cloud provisioning |
| **Existing Linux applications** | Native | **Unmodified Linux x86-64 binaries** (Rust, Go, Ruby, Python, OpenJDK, PostgreSQL, Node.js) |

---

## Try it yourself

Every commit compiles directly with Lexell (`0` GCC required for the kernel) and runs **67+ live virtual-machine verification gates** (plus native LexDesk/USB/multi-head gates) and **8 head-to-head benchmark suites against Linux 7.3.6**:

```bash
# Run all 47 single-server live QEMU/KVM verification gates (Gates 0–46)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run unmodified Go 1.27, PostgreSQL 18.7, Node.js v26.14 & 16-core scaling tests (Gates 53–55, 58)
python3 lexell/kernel-poc/tests/test_server_software.py

# Run bare-metal PCIe NVMe + hardware-fenced Intel Ethernet driver test (Gate 60)
python3 lexell/kernel-poc/tests/test_bare_metal.py

# Run all 8 head-to-head LexKernel vs. Linux 7.3.6 KVM benchmark suites + 8-runtime comparison (fixed 3.8 GHz)
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py

# Build a bootable 64-bit UEFI disk image & boot an interactive console
bash lexell/kernel-poc/scripts/build_uefi_disk.sh /tmp/lexell-os.img
bash lexell/kernel-poc/scripts/run_interactive.sh

# Build a pure-UEFI USB stick image (persistent ext4 rootfs + BusyBox shell +
# USB hub/HID keyboard + xHCI BOT mass-storage /dev/sda) and test it in OVMF
bash lexell/kernel-poc/scripts/build_usb_image.sh /tmp/lexell-usb.img
python3 lexell/kernel-poc/tests/test_usb_boot.py

# Build and validate a bootable LexOS desktop image (LexDesk native /dev/fb0 + /dev/input0)
bash lexell/kernel-poc/scripts/build_lexos_image.sh \
  --size 512M --mode desktop --resolution 1280x800x32 --out /tmp/lexos.img
bash lexell/kernel-poc/scripts/build_lexos_image.sh --check --out /tmp/lexos.img
python3 lexell/kernel-poc/tests/test_kvm_lexdesk.py
```

---

## Engineering Deep Dives (Level 2)

1. **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**
2. **[Task-Only Fault Isolation (`FRR` / `FFDC`) & Tandem-Style Shadow Pairs](lexell/docs/lexkernel/fault-isolation.md)**
3. **[End-to-End WLM SLA Priority & Reserved Hardware Disk Headroom](lexell/docs/lexkernel/sla-scheduling.md)**
4. **[Zero-Lock Cores, Zero-Copy Page Grants, Chained I/O & Linux 7.3.6 Benchmarks](lexell/docs/lexkernel/zero-lock-io.md)**
5. **[Hardware-Fenced User-Space Drivers (`LexVFIO`) & Crash-Safe `ext4` Storage (`lexfsd`)](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**
6. **[Linux Binary Compatibility (214 Syscalls) & Native Execution Tiers](lexell/docs/lexkernel/linux-compatibility.md)** · **[Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**
7. **[Tickless Idle, Sub-Millisecond Cloud Boot & Built-In `LexVM` Virtualization](lexell/docs/lexkernel/power-cloud-and-vm.md)**
8. **[Full Verification & Live KVM Gate Matrix (Gates 0–66 + LexDesk)](lexell/docs/lexkernel/verification-and-gates.md)** · **[LexPlex Multi-Server Platform](LEXPLEX.md)** · **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)**
9. **[LexDesk & LexOS: Native Desktop on LexellKernel](LEXDESK.md)** — bootable UEFI/GPT image, pure-Lexell `lexinit` PID 1, `lexpkg`/LexCAS, `/dev/fb0` + `/dev/input0`, multi-head GOP/DP MST and `--desk` keybindings ([technical reference](lexell/kernel-poc/docs/LEXDESK.md)).
