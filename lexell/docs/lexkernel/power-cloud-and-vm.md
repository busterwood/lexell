# Tickless Idle, Sub-Millisecond Cloud Boot & Built-In `LexVM` Virtualization

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Whether deployed on bare-metal blades or OpenStack/KVM cloud instances, traditional Linux images pay three operational taxes: periodic `250–1,000 Hz` idle timer interrupts that waste power and steal Turbo headroom, `10–30 second` Python `cloud-init` boot scripts, and massive host hypervisor stacks whenever hardware VM isolation is needed.

LexKernel solves all three cleanly inside its compact **`74,860` code LOC** footprint (or **`73,149` code LOC** in headless `--profile server` mode).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-cloud-power-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-cloud-power-light.svg">
  <img alt="LexKernel true tickless zero-wakeup idle on the left and OpenStack/KVM cloud guest readiness (0.62 ms config-2 provisioning, pvclock, multi-queue VirtIO, graceful ACPI shutdown) on the right" src="../charts/lexkernel-cloud-power-light.svg">
</picture>

---

## 1. True Tickless Idle (`0` Wakeups/Second)

- **Completely disarmed `TSC-Deadline` timer:** When a core's run rings and timer wheel are empty, LexKernel disarms the local APIC `TSC-Deadline` timer completely and enters `HLT` / adaptive `MWAIT` — verified at **`0` timer interrupts over a full 2-second idle window** (**Gate 39**).
- **Sub-500 µs hardware IPI wake & silicon P-states:** Arriving cross-core SPSC work (`IPI_WAKE_VECTOR`) or device MSI-X interrupts wake the core in microseconds, while Intel **HWP** / AMD **CPPC** manage frequency scaling directly in hardware with zero kernel governor threads.

---

## 2. `0.62 ms` Zero-Python Cloud Provisioning & Silicon Hardening

- **Sub-millisecond OpenStack / Cloud `config-2` (`lexinit`):** Instead of booting Python and `systemd` generators for 20 seconds, `lexinit` parses the attached ISO9660 `config-2` metadata drive directly, configures instance networking and `sethostname`, seeds `/dev/urandom` from `RDSEED`/`RDRAND` + `virtio-rng`, and persists readiness in **`0.62 milliseconds`** (**Gate 44**).
- **Drift-free clocks & graceful ACPI shutdown:** Uses lock-free KVM `pvclock` on virtual machines and CMOS RTC + built-in SNTP discipline on bare metal (`Gate 60`), Multi-Queue `VIRTIO_NET_F_MQ`, and clean ACPI `system_powerdown` handling that flushes `lexfsd`'s `ext4` journal before powering off (`e2fsck -fn` exit `0`).
- **Modern CPU security controls (`Gate 42`):** Enables `CR4.SMEP`, `CR4.UMIP`, `CR4.PGE`, `CR4.PCID`, and irreversible per-task 64-bit capability drops (`SYS_LEXELL_DROP_CAPS`).

---

## 3. Built-In Hardware Virtualization (`LexVM` & `9–13 µs` `LexLink`)

When a workload requires full hardware virtual-machine isolation (such as running an untrusted third-party kernel or legacy appliance), LexKernel includes a Firecracker-style hardware hypervisor in just **`+850` lines of Ring-0 code**:

- **Single-stack AMD-V `VMRUN` + 4-level Nested Page Tables (`NPT`):** Executes 64-bit guest kernels directly on CPU virtualization extensions with zero sleeping host kernel threads and hardware 4-level guest physical memory fencing (`EXIT_NPF`).
- **Restartable Ring-3 VMM (`lexvmm`):** All virtual device models live in user space. Killing `lexvmm` (`SIGKILL`) automatically reclaims 100% of VMCB, IOPM, and 4-level NPT frames in Ring 0 (`0` leaked pages).
- **`9–13 µs` zero-copy `LexLink` guest-host IPC:** Shared-memory rings via `vmmcall` deliver **`9–13 µs`** guest-to-host round-trips even under nested KVM (**Gate 46**).

---

## 4. Modular Headless Server Profile (`--profile server`) & Trade-Offs

- **Clean module boundaries (`virt_mod.lxl` & `desktop_mod.lxl`):** Operators running headless cloud or bare-metal servers that do not need in-kernel virtualization (`lexvm.lxl`, `vm_ept.lxl`) or desktop console devices (`fb.lxl`, `lpar.lxl`, `ps2.lxl`) can build with **`--profile server`** (`73,149` code LOC). Excluded virt and desktop modules compile out completely (`0` excluded functions in `kernel.elf`) while preserving the exact same `CoreLocal` (`20,296 B <= 20 KiB`) + `CoreColdState` (`29,968 B <= 32 KiB`) and `BootInfo` ABI (`0` `LOCK`, `0` mem-`xchg`, `0` XMM/YMM/ZMM).
- **CPU virtualization extensions:** `LexVM` currently targets AMD-V (`SVM` + `NPT`, verified live on Ryzen/EPYC KVM in Gate 46), with Intel VT-x (`VMX` + `EPT`) following the exact same Ring-3 `lexvmm` architecture.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
```

*Next: [Full Verification & Live KVM Gate Matrix →](verification-and-gates.md)*
