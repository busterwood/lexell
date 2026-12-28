# Tickless Idle, Hardware Hardening & Enterprise Cloud Guest

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

A modern server OS needs to behave like a good citizen in both bare-metal datacenters and multi-tenant clouds (OpenStack, KVM, QEMU): it should burn **zero wasted CPU cycles when idle**, boot and configure itself in **milliseconds**, protect itself with modern CPU hardware defenses, and shut down cleanly without corrupting disk state when the cloud orchestrator stops the instance.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-cloud-power-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-cloud-power-light.svg">
  <img alt="Side-by-side diagram showing LexKernel's true tickless zero-wakeup idle on the left and OpenStack/KVM enterprise cloud guest features (6.6 ms config-2 provisioning, pvclock, multi-queue net, graceful ACPI shutdown) on the right" src="../../docs/charts/lexkernel-cloud-power-light.svg">
</picture>

---

## 1. True Tickless Idle: Zero Wakeups Per Second

Most kernels run a periodic background timer tick (250–1,000 Hz) that repeatedly wakes idle CPU cores just to check if there is anything to do — wasting power, heating laptops, and stealing Turbo Boost thermal headroom from busy cores.

LexKernel runs **completely tickless**:
- **Disarmed timer when idle:** When a core has no runnable tasks or pending timers, it disarms its hardware `TSC-Deadline` timer completely and sleeps in `HLT` / adaptive `MWAIT`. Live verification (**Gate 39**) measured **0 timer wakeups on an idle core over a full 2-second window**.
- **Sub-500 µs hardware wakeup:** When another core sends work over an SPSC ring or an I/O interrupt arrives, a dedicated wake interrupt (`IPI_WAKE_VECTOR`) snaps the sleeping core awake immediately.
- **Hardware-managed CPU frequency:** Instead of running software frequency-governor threads in the kernel, LexKernel delegates P-state scaling directly to Intel **HWP** / AMD **CPPC** silicon.

---

## 2. Ready for OpenStack & KVM Clouds

Cloud images often spend **10 to 30 seconds** booting a heavyweight Python `cloud-init` stack just to set a hostname and seed randomness. LexKernel replaces that entire chain with lightweight, built-in cloud plumbing verified live in **Gate 44**:

- **0.62 ms zero-Python OpenStack `config-2` provisioning:** Reads the attached ISO9660 `config-2` metadata drive (`/dev/vdb`) directly in C, applies the instance hostname (`sethostname`), seeds `/dev/urandom`, and persists `/mnt/etc/cloud_provisioned.txt` in **0.62 milliseconds** (verified live in **Gate 44**).
- **Drift-free KVM `pvclock`:** Discovers the hypervisor via `CPUID 0x40000000` and reads host-synchronized monotonic and wall-clock time straight from the lock-free KVM paravirtualized clock page — zero backward jumps even under host load or VM migration.
- **Multi-queue VirtIO networking (`VIRTIO_NET_F_MQ`):** Negotiates per-core RX/TX queue pairs with MSI-X steering so network interrupts scale horizontally across CPU cores without locks.
- **Hardware entropy (`virtio-rng` + `RDSEED`/`RDRAND`):** Seeds each core's ChaCha20 generator from the CPU's RNG instructions and, on core 0, `virtio-rng-pci`. With neither, the kernel warns that its keys are guessable ([Security Model](../../docs/lexkernel/security-and-limits.md)).
- **Graceful cloud shutdown (`system_powerdown`):** Listens for the virtual ACPI power button, signals PID 1 (`SIGTERM`), waits for `lexfsd` to cleanly flush the `ext4` journal to disk, and powers off cleanly via ACPI `S5` (verified with `QEMU rc=0` and `e2fsck -fn` exit `0`).

---

## 3. Modern CPU Security Hardening

Verified live in **Gate 42** without adding a single `LOCK` instruction or kernel thread:

- **Hardware CPU defenses enabled at boot:** `CR4.SMEP` (prevents the kernel from executing user-space memory), `CR4.UMIP` (blocks unprivileged processes from leaking kernel descriptor addresses), global kernel page mappings (`CR4.PGE`), and `CR4.PCID` where advertised by silicon.
- **Least-privilege capability drops:** Every task carries a 64-bit capability bitmask (`SYS_LEXELL_DROP_CAPS`), allowing daemons and sandboxed workers to irreversibly drop privileged operations (`CAP_VFIO`, `CAP_KEXEC`, `CAP_FS_MOUNT`, `CAP_REBOOT`) right after startup.
- **Per-core isolated memory pools:** `Order-9` Buddy allocation (`4 KiB` up to `2 MiB` HugePages) runs completely lock-free inside each core's own memory partition, with strict ownership verification on every page release.

---

## 4. Built-In Bare-Metal Hypervisor (`LexVM` & `LexLink`)

Verified live under nested AMD-V KVM (`-cpu host,+svm`) in **Gate 46**, LexKernel adds hardware virtualization in just **`+850` lines of Ring-0 code** (zero legacy device emulation in Ring 0):

- **Single-stack hardware `VMRUN` + 4-level `NPT` / `EPT`:** Runs 64-bit guest micro-kernels directly on hardware virtualization with zero sleeping kernel stacks and strict 4-level nested page-table memory isolation (`EXIT_NPF` trapped cleanly on out-of-bounds guest access).
- **Firecracker-style Ring-3 VMM (`lexvmm`):** All virtual consoles, storage, and networking live safely in Ring 3 — if `lexvmm` crashes or receives `SIGKILL`, Ring 0 automatically reclaims all VMCB, IOPM, and 4-level NPT frames with zero leaks (`live_pages == 22`).
- **`9–13 µs` zero-copy `LexLink` IPC:** Guests share zero-copy ring memory with `lexvmm` via `vmmcall`, achieving **`9–13 µs`** guest-to-host round-trips even under nested virtualization.
- **Hardware L3 Cache Isolation (`CAT` / `PQoS`):** Probes CPUID leaf `0x10` and partitions L3 cache ways by `EnclaveTag` on bare-metal silicon that exposes `RDT-A` MSRs.

---

*See also: [Tickless Power Management Design](POWER_MANAGEMENT.md) · [Enterprise Guest & LexVM Virtualization Plan](VIRTUALIZATION_AND_LEXVM.md) · [Verification & Live KVM Gate Matrix](VERIFICATION_AND_GATES.md)*
