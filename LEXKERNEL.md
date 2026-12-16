# LexKernel

**Mainframe-inspired uptime, zero-reboot security upgrades, and predictable tail latency under load — on standard x86-64 hardware running your existing Linux software.**

Linux powers most of the internet because it runs everywhere — and because engineering teams have learned to work around its limits by **leaving large CPU/I/O headroom margins, rebooting machines for kernel updates, and building sprawling clusters to survive crashes**.

Those everyday workarounds carry a real operational cost:

- **Security updates force downtime and reboots** — patching a traditional OS kernel means draining active users off the server, rebooting, and waiting minutes for apps and caches to warm back up.
- **One OS or driver bug crashes the whole machine** — with 30+ million lines of device drivers, filesystems, and core OS code sharing one giant pool of memory, a single bug takes down every app and user on the host.
- **Background I/O and lock contention spike tail latency** — when backups, log compaction, or analytics jobs saturate disk queues and shared kernel locks, foreground P99 latency degrades unless you keep generous spare headroom on every server.

Fifty years ago, mainframes tackled these problems because **rebooting was unacceptable and foreground SLAs had to hold even under heavy batch load**. **LexKernel** brings those proven ideas to ordinary x86-64 servers in a clean, memory-safe kernel written in [Lexell](README.md) (**`48,217` code LOC** full / **`46,698` code LOC** headless `--profile server`, `50,815` total lines), without mainframe prices and without forcing you to rewrite your existing Linux programs. *(And when you run multiple servers, LexKernel pairs directly with **[LexPlex](LEXPLEX.md)** to replace Kubernetes and Docker in under 1 MB of RAM.)*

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

**How LexKernel solves it:** Four layers of fault isolation keep the machine online:
- **Isolated CPU cores (`FRR` / `FFDC`):** Every CPU core operates as an independent island with its own NUMA-local memory pool. If an unexpected error occurs while handling a request, LexKernel saves a complete diagnostic snapshot to `/proc/ffdc`, terminates **only that one task**, and keeps every other user and application running (or cleanly fences the core with `[FFDC TAINTED]` if a fault occurs mid-commit).
- **Ring-3 supervision (`lexinit` Watchdog & Sibling Guardian):** Rather than bloating Ring 0 with failover policy, `lexinit` runs per-service heartbeat watchdogs (`SIGTERM → SIGKILL → respawn`), crash-loop breakers, atomic `/run/lexinit/status` reporting, and a mutual-supervision sibling guardian (`lexinit --guardian`) — paired with [LexPlex](LEXPLEX.md) `FenceOnLeaseExpiry` for `2–4 ms` cross-server failover.
- **Restartable user-space drivers & filesystems:** Complex hardware drivers (network cards, USB mass storage & HID) and standard Linux `ext4` disk storage run *outside* the core kernel as hardware-fenced Ring-3 processes over the generic Ring-3 Resource Manager (`LEXFS_MOUNT_F_RESMGR`). If a driver or filesystem ever crashes, LexKernel restarts it in milliseconds, replays any pending disk journal entries, and stays online.
- **Fail-closed kernel network fencing:** Multi-team services are isolated directly in Ring 0 with per-route access bitmasks (`-EACCES` on unauthorized cross-team or management traffic) — zero firewall rule bloat and zero proxy sidecars.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="Hardware cards fenced by CPU memory protection talking to restartable user-space driver apps above a tiny under-50,000-line core kernel" src="lexell/docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

→ *How it works under the hood:* **[Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision](lexell/docs/lexkernel/fault-isolation.md)** · **[Hardware-Fenced User-Space Drivers, Generic Resource Manager & Crash-Safe `ext4` Storage](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**

---

## 3. Predictable tail latency even under heavy background load

**The problem today:** On mixed workloads, foreground P99 latency often degrades well before a server reaches peak utilization — once a background backup, log compaction, or analytics job floods the SSD hardware queue or starves a shared server process, urgent customer requests stall behind bulk work.

**How LexKernel solves it:** Every piece of work in LexKernel runs under a **lock-free per-core EEVDF scheduler** (Earliest Eligible Virtual Deadline First, pure `u64` integer math) that unifies explicit **WLM Service Classes** (`QOS_CRITICAL_SYS`, `QOS_LATENCY_SLA`, `QOS_INTERACTIVE`, `QOS_BATCH_BG`), standard Linux `nice` / `ioprio`, and **IPC weight donation** for Ring-3 servers (so urgent requests never stall behind background work inside `lexfsd`, Resource Managers, or local sockets/pipes). Down at the storage layer, LexKernel **permanently reserves 25% of hardware SSD slots** exclusively for urgent requests — keeping foreground P99 latency essentially flat in live KVM saturation gates (`Gate 17A`, `Gate 24B`) even while background jobs saturate disk and CPU at 100%.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexkernel-wlm-dma-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
  <img alt="Priority queues and 25% permanently reserved hardware SSD slots keeping customer tail latency flat even under 100% background disk saturation" src="lexell/docs/charts/lexkernel-wlm-dma-light.svg">
</picture>

→ *How it works under the hood:* **[End-to-End WLM EEVDF Scheduling, IPC Weight Donation & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**

---

## 4. Zero-lock scaling up to 255 NUMA-aware cores — zero internal locks, zero wasted copies

**The problem today:** As servers add more CPU cores and NUMA sockets, traditional kernels spend more and more time waiting on internal locks (`spinlocks` and `mutexes`), polling remote cache lines, and copying data back and forth between applications and the OS on every disk read and network send.

**How LexKernel solves it:** Every LexKernel build is automatically verified to contain **zero atomic `LOCK` instructions**, **zero memory-operand `xchg`**, and **zero kernel `XMM/YMM/ZMM` instructions**. Up to **`255` CPU cores** (proven live on 72-vCPU KVM in `Gate SMP72`) each run over strictly disjoint **ACPI SRAT + CPUID L3/CCD NUMA-local physical RAM pools** (`Gate NUMA`), coordinating through adaptive lock-free SPSC rings with an 8-byte-at-a-time `inboundPending` summary scan that eliminates polling cold peer rings. Ring-3 ELF64 **vDSO** (`clock_gettime`/`gettimeofday`), AP-core `execve` process spreading, kernel-managed cross-core zero-copy **`SHARE_RO`**, targeted per-task `CoreMask` TLB shootdowns, `EPOLLONESHOT`, `LexRing` DMA arenas + CQ IRQ delivery, and standard Linux `sendfile` keep hot paths lock-free — letting unmodified **`.NET 10.0.14` Kestrel beat Linux `7.3.6`** (`1.15×` faster workload, `1.03×` faster total VM) and powering native [LexDB](LEXDB.md) directly over `LexRing`.

→ *How it works under the hood:* **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**

---

## 5. Run your existing Linux software today — no rewrites required

**The problem today:** Experimental operating systems almost always fail an obvious real-world test: nobody wants to throw away years of battle-tested applications, databases, and tools just to get a better kernel.

**How LexKernel solves it:** LexKernel runs **unmodified Linux x86-64 programs** out of the box alongside native Lexell applications, while cleanly preserving full 256-bit AVX2 vector state (`XSAVE64`) and Linux `ucontext_t` `SIGSEGV` register recovery per user task so workloads like **Rust (`tokio`/`axum`/`rustls`)**, **OpenJDK 21 LTS (HotSpot C1/C2 + G1GC + Virtual Threads)**, **.NET 10 (`CoreCLR` + RyuJIT + Server GC + ASP.NET Core Kestrel)**, **Ruby 3.4 `--yjit`**, **Python 3.14 (`asyncio` + `sqlite3`)**, **Git 2.56 (`git-remote-https` TLS 1.3 + `git-http-backend`)**, **Go 1.27**, multi-process **PostgreSQL 18.7**, **Node.js v26** (V8 JavaScript engine), `bash`, `curl`, `sqlite3`, BusyBox, and native [LexDB](LEXDB.md) run cleanly without touching SIMD registers inside the kernel — reading and writing standard Linux `ext4` disks (with `flock`/`fcntl` byte-range locks and `xattr`) that mount cleanly on both LexKernel and Linux. All 8 major unmodified runtimes are benchmarked head-to-head against Linux `7.3.6` on identical KVM hardware in **[Linux Binary Compatibility — Head-to-Head Runtime Benchmarks](lexell/docs/lexkernel/linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz)** — with unmodified **`.NET 10.0.14` Kestrel already beating Linux `7.3.6` (`1.15×` faster workload, `1.03×` faster total VM)** and **OpenJDK 21 LTS (`1.14×`)** close behind.

→ *How it works under the hood:* **[Linux Binary Compatibility (216 Syscalls) & Native Execution Tiers](lexell/docs/lexkernel/linux-compatibility.md)** · **[Full Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**

---

## 6. Silent idle CPUs, `< 1 ms` cloud startup & built-in virtual machines

**The problem today:** Standard cloud servers waste energy waking idle CPU cores hundreds of times per second just to run timer checks, spend **10 to 30 seconds** running Python startup scripts before a new cloud VM can accept traffic, and require heavy software stacks to host virtual machines.

**How LexKernel solves it:**
- **Zero wakeups when idle:** Idle CPU cores turn off periodic timers completely (**0 wakeups per second**), saving datacenter power and leaving maximum thermal Turbo headroom for busy cores while waking in under half a millisecond when traffic arrives.
- **Sub-millisecond cloud boot:** Built-in cloud setup configures networking, hostnames, and hardware randomness in **0.62 milliseconds** — and flushes disks cleanly on cloud power-down signals.
- **Built-in lightweight virtualization & modular headless profile:** Hosts isolated hardware virtual machines directly with memory-speed (`9–13 µs`) guest-to-host communication — or compile with `--profile server` (`virt_mod.lxl` / `desktop_mod.lxl` boundaries) to omit virtualization and desktop code entirely (`46,698` code LOC) while preserving the exact same `CoreLocal`/`BootInfo` ABI.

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
| **Tail latency under background load** | Requires careful `cgroup` + `io.latency` tuning to avoid queue stalls | **Bounded P99 under saturation** via per-core EEVDF + IPC weight donation + 25% reserved SSD slots |
| **Multi-core internal locks** | Thousands of contended spinlocks & mutexes | **Zero locks** (`0` `LOCK`, `0` mem-`xchg`, NUMA-aware up to `255` cores) |
| **Core kernel codebase size** | 30,000,000+ lines in privileged kernel mode | **`48,217` code LOC** (`50,815` total lines full; **`46,698`** headless `--profile server`; drivers & filesystems in user space) |
| **Post-quantum security** | Manual opt-in; classical crypto by default | **Mandatory Hybrid PQC (`ML-DSA-87` + `ML-KEM-1024`, CNSA 2.0 ready)** + fail-closed Ring-0 ACLs |
| **Idle CPU wakeups** | Hundreds of timer ticks per second | **Zero wakeups/sec** (true tickless idle) |
| **Cloud VM provisioning** | 10 – 30 s Python `cloud-init` boot scripts | **0.62 ms** built-in cloud provisioning |
| **Existing Linux applications** | Native | **Unmodified Linux x86-64 binaries** (Rust, Go, Ruby, Python, OpenJDK, PostgreSQL, Node.js) |

---

## Try it yourself

Every commit compiles directly with Lexell (`0` GCC required for the kernel) and runs **live QEMU/KVM verification gates** (including `Gate NUMA`, `Gate SMP72`, `Gate RESMGR`, `test_usb_boot.py`, and `LexDesk` / `lexinit` gates) plus **8 head-to-head unmodified runtime benchmarks against Linux 7.3.6**:

```bash
# Run single-server live QEMU/KVM verification gates (incl. Gate 17A EEVDF, Gate NUMA, Gate SMP72, Gate RESMGR)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# Run unmodified Go 1.27, PostgreSQL 18.7, Node.js v26.14 & 16-core scaling tests (Gates 53–55, 58)
python3 lexell/kernel-poc/tests/test_server_software.py

# Run bare-metal PCIe NVMe + hardware-fenced Intel Ethernet driver test (Gate 60)
python3 lexell/kernel-poc/tests/test_bare_metal.py

# Run 8-runtime head-to-head LexKernel vs. Linux 7.3.6 KVM benchmarks (fixed 3.8 GHz)
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py

# Build a bootable 64-bit UEFI disk image & boot an interactive console
bash lexell/kernel-poc/scripts/build_uefi_disk.sh /tmp/lexell-os.img
bash lexell/kernel-poc/scripts/run_interactive.sh

# Build a pure-UEFI USB stick image (persistent ext4 rootfs + BusyBox shell +
# USB hub/HID keyboard + xHCI BOT mass-storage /dev/sda over LEXFS_MOUNT_F_RESMGR) and test it in OVMF
bash lexell/kernel-poc/scripts/build_usb_image.sh /tmp/lexell-usb.img
python3 lexell/kernel-poc/tests/test_usb_boot.py

# Build and validate a bootable LexOS desktop image (LexDesk native /dev/fb0 + Ring-3 PS/2 & USB HID input)
bash lexell/kernel-poc/scripts/build_lexos_image.sh \
  --size 512M --mode desktop --resolution 1280x800x32 --out /tmp/lexos.img
bash lexell/kernel-poc/scripts/build_lexos_image.sh --check --out /tmp/lexos.img
python3 lexell/kernel-poc/tests/test_kvm_lexdesk.py
python3 lexell/kernel-poc/tests/test_lexdesk_lexinit.py
```

---

## Engineering Deep Dives (Level 2)

1. **[Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation](lexell/docs/lexkernel/live-hotswap.md)**
2. **[Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision](lexell/docs/lexkernel/fault-isolation.md)**
3. **[End-to-End WLM EEVDF Scheduling, IPC Weight Donation & Reserved SSD Headroom](lexell/docs/lexkernel/sla-scheduling.md)**
4. **[Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O](lexell/docs/lexkernel/zero-lock-io.md)**
5. **[Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4` Storage (`lexfsd`)](lexell/docs/lexkernel/userspace-drivers-and-storage.md)**
6. **[Linux Binary Compatibility (216 Syscalls) & Native Execution Tiers](lexell/docs/lexkernel/linux-compatibility.md)** · **[Syscall Compatibility Map](lexell/docs/lexkernel/syscall-compatibility.md)**
7. **[Tickless Idle, Sub-Millisecond Cloud Boot, Modular Server Profile & Built-In `LexVM` Virtualization](lexell/docs/lexkernel/power-cloud-and-vm.md)**
8. **[Full Verification & Live KVM Gate Matrix (incl. Gate NUMA, Gate SMP72, Gate RESMGR & LexDesk)](lexell/docs/lexkernel/verification-and-gates.md)** · **[LexPlex Multi-Server Platform](LEXPLEX.md)** · **[Developer Experience, `lexctl` & Multi-Team Enclaves](lexell/docs/lexplex/developer-experience-and-teams.md)**
9. **[LexDesk & LexOS: Native Desktop on LexellKernel](LEXDESK.md)** — bootable UEFI/GPT image, pure-Lexell `lexinit` PID 1 (heartbeat watchdog & sibling guardian), `lexpkg`/LexCAS, `/dev/fb0` + Ring-3 PS/2 (`/dev/ps2raw`) & USB HID (`/run/lexinput.sock`) input, multi-head GOP/DP MST and `--desk` keybindings ([technical reference](lexell/kernel-poc/docs/LEXDESK.md)).
