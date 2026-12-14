# LexKernel Virtualization Spec: Enterprise Guest Readiness (OpenStack/ESXi/Nitro) & `LexLPAR` Host Engine

**Hardware Baseline:** `x86-64-v3` (Pure 64-bit UEFI, `Intel VT-x`/`EPT` + `VT-d`, `AMD-V`/`NPT` + `AMD-Vi`)  
**Status Note:** AMD-Vi `IVRS` IOMMU (`Gate 35`), `CPUID 0x40000010` probing (`Gate 39`), and static `FADT`/`_S5_` soft power-off (`Gate 39`) are already implemented and live-verified on `main`.

---

## Phase 1: Enterprise Cloud Guest Readiness (Milestone C1 — OpenStack, KVM, ESXi, Nitro)

1. **Hypervisor Discovery & Drift-Free KVM `pvclock` (`lib/arch.lxl` / `boot.S`):**
   - Probe `CPUID.01H:ECX[31]` + `0x40000000` vendor signature (`KVMKVMKVM`, `VMwareVMware`, `Microsoft Hv`) and instant `0x40000010` (`tsc_khz`, `apic_bus_khz`).
   - Activate KVM `pvclock` (`MSR_KVM_SYSTEM_TIME_NEW = 0x4b564d01`, `MSR_KVM_WALL_CLOCK_NEW = 0x4b564d00`) with lock-free even-`version` seqlock reads so monotonic & wall clocks survive OpenStack `nova live-migration` / vMotion with zero drift.
2. **Lock-Free Multi-Queue `virtio-net` (`VIRTIO_NET_F_MQ`):**
   - Negotiate `VIRTIO_NET_F_MQ (bit 22)` + `VIRTIO_NET_F_CTRL_VQ (bit 17)` + `VIRTIO_NET_F_CSUM` + `VIRTIO_NET_F_MAC` in `kernel/virtio_net.lxl`.
   - Issue `VIRTIO_NET_CTRL_MQ_VQ_PAIRS_SET` with `min(maxPairs, activeCores)` and pin `RX[c]`/`TX[c]` MSI-X vectors directly to Core `c`'s APIC ID (0 locks, 0 cross-core packet forwarding).
3. **Zero-Python OpenStack Provisioning (`Config-Drive` in Ring-3 `lexinit`):**
   - Detect OpenStack `config-2` / `cidata` secondary block device (ISO9660/FAT32) and parse `/openstack/latest/meta_data.json` + `network_data.json` (with 500 ms bounded fallback to `http://169.254.169.254/...`).
   - Apply static IP/CIDR/gateway/DNS, hostname, `random_seed`, keys/certs, and `user_data` services in `< 50 ms` with zero Python `cloud-init`.
4. **ACPI Power-Button SCI & `virtio-rng`:**
   - Wire ACPI SCI (`FADT.SCI_INT`, `PM1a_STS` `PWRBTN_STS`) so QEMU `system_powerdown` / `openstack server stop` notifies `lexinit`, flushes `lexfsd` & `LexDB`, and invokes `SYS_REBOOT(LINUX_REBOOT_CMD_POWER_OFF)`.
   - Mix `RDRAND`/`RDSEED` + `virtio-rng` (`PCI 0x1044`) into `SYS_GETRANDOM` and `/dev/urandom`.
5. **Ring-3 Cloud NIC Portability (`LexVFIO`):**
   - Keep VMware `vmxnet3` (`PCI 15ad:07b0`) and AWS `ENA` (`PCI 1d0f:ec20`) 100% in Ring 3 over `kernel/vfio.lxl` — zero vendor NIC code in Ring 0.

---

## Phase 2: `LexLPAR` Mainframe `PR/SM` Hardware Partitioning Host (Milestone V1 — Post-G2)

- **Core Principle:** Ring 0 provides **only** CPU virtualization containers (`Intel VMX` `VMCS` / `AMD SVM` `VMCB`), 4-level `EPT`/`NPT` nested page tables (`kernel/vm_ept.lxl`), and `iommu.lxl` VF passthrough (`~2,000–2,500 LOC`). Zero legacy device emulation in Ring 0; all virtual devices (`virtio-console`, `virtio-blk`, `virtio-net`) live in Firecracker-style Ring-3 `lexvmm`.
- **Single-Stack vCPU Dispatch (`EntryMode.GuestVcpu`):** `VMCS.HOST_RSP = core.kernelRsp`; on any `VM-Exit`, hardware restores Core $K$'s empty 16 KiB stack, handles native IRQs directly, or forwards MMIO/PIO exits to Ring-3 `lexvmm` with zero sleeping kernel stacks and zero locks.
- **`HiperSockets` Zero-Copy VM-to-Host IPC:** `lexvmm` backs the guest's `virtio-net`/`virtio-vsock` rings directly with `LexKernel` `SpscRing` + `LXL_OP_GRANT_PAGES` (`SHARE_RO`/`MOVE`) for `< 30 µs` memory-speed guest-to-`LexDB` IPC.
- **Hardware L3 Cache Isolation (`Intel CAT` / `AMD PQoS`):** Program `IA32_L3_MASK_0..2` (`0xC90..0xC92`) and switch `MSR_IA32_PQR_ASSOC (0xC8F)` by `EnclaveTag` so noisy LPAR guests or batch jobs cannot evict `LexDB`'s hot L3 cache ways.
