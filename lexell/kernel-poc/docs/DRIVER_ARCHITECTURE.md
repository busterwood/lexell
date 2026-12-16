# Lexell Kernel: Hardware Driver Strategy & IOMMU User-Space Architecture

**Target Audience:** Autonomous Coding Agent & Systems Engineers  
**Hardware Baseline:** x86-64-v3 (Intel Haswell 2013+ / AMD Excavator 2015+), Pure 64-bit UEFI, PCIe Gen3+, MSI-X, and IOMMU (Intel VT-d / AMD-Vi)  
**Core Mandate:** Never recreate Linux's 30-million-line Ring-0 `drivers/` monolith. Keep the Ring-0 Lexell kernel compact (**`48,217` code LOC** full / `50,815` total lines, or **`46,698` code LOC** headless `--profile server` via `virt_mod.lxl`/`desktop_mod.lxl`, with **`216` supported Linux syscalls** + `22` Lexell-native syscalls, `255`-core NUMA SMP, lock-free per-core EEVDF, `LexVM`, `LexWire`, all four Driver Milestones M1–M4, and Bare-Metal Bring-Up **BM1** live on KVM). USB host-controller, USB transport, storage-class, and input decoding stay entirely in Ring 3 — exposing `/dev/sda` via the generic Ring-3 Resource Manager (`LEXFS_MOUNT_F_RESMGR`, `kernel/lexfs.lxl`, `kernel/shmpin.lxl`), USB HID via `/run/lexinput.sock`, and PS/2 scancode decoding in Ring 3 (`ps2_decode.lxl` over 122-LOC `/dev/ps2raw`) — while running complex vendor drivers as **IOMMU-fenced Ring-3 user-space processes** over `LexRing` DMA arenas + CQ IRQ delivery (`LXL_CQE_F_IRQ`) and `SYS_LEXELL_NETDEV_ATTACH` L2 Ethernet bridging.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-vfio-iommu-light.svg">
  <img alt="LexVFIO IOMMU-fenced Ring-3 driver architecture showing hardware VT-d DMA fencing, UC MMIO BAR mapping, zero-syscall MSI-X LXL_CQE_F_IRQ delivery, and PCIe FLR auto-recovery" src="../../docs/charts/lexkernel-vfio-iommu-light.svg">
</picture>

---

## 1. Strategic Premise: Why x86-64-v3 Eliminates 85% of Driver Complexity

Traditional OS projects stall out trying to support forty years of legacy PC hardware. By enforcing an x86-64-v3 + UEFI baseline, the Lexell kernel explicitly drops:

- Legacy 16-bit BIOS, ISA bus, PS/2 scancode state machines (Ring 0 keeps only a 122-LOC raw byte stream `/dev/ps2raw` in `ps2.lxl`, omitted entirely in `--profile server`, with decoding in Ring-3 `ps2_decode.lxl`), 8259 PICs, PIT timers, and parallel/floppy controllers.
- Legacy PCI shared interrupt lines (INTx pin routing tables) in favor of pure PCIe **MSI-X per-core vector delivery**.
- 32-bit DMA bounce buffers and vendor-specific IDE/SATA/RAID register quirks.

Modern cloud hypervisors and bare-metal silicon have converged on multi-queue, ring-buffer-driven PCIe standards (**VirtIO 1.1+**, **NVMe 1.4+**, **xHCI**). These hardware interfaces map 1:1 onto Lexell's shared-nothing per-core SPSC ring architecture with zero impedance mismatch.

---

## 2. The Four-Tier Driver Architecture

### Tier 1: Standardized Silicon Core (Clean-Room Safe Lexell in Ring 0)

A small set (~6 drivers) of vendor-neutral, specification-driven drivers written in pointer-free Lexell. These protocols natively use lock-free descriptor rings in hardware and cover 100% of cloud VMs and 90% of bare-metal boot/storage/display needs:

1. **Cloud & Hypervisor (VirtIO 1.1+ Modern PCIe Only):**
   - `virtio-blk`, `virtio-net`, `virtio-console`, `virtio-gpu` / `virtio-fs`.
   - Enforce `VIRTIO_F_VERSION_1` (pure MMIO capabilities + MSI-X, zero legacy I/O ports). Covers QEMU/KVM, Proxmox, Firecracker, GCP, and DigitalOcean.
   - *Current state:* `virtio_blk.lxl` (dual MSI-X queues + 8-slot WLM headroom) and `virtio_net.lxl` (multi-queue `VIRTIO_NET_F_MQ` + MSI-X RX IRQ feeding Ring-0 TCP/IP and `LexWire`) are live-verified.
2. **All Modern Flash Storage (NVMe 1.4+):**
   - Every modern consumer, enterprise, and AWS Nitro/EBS SSD speaks the same NVMe spec.
   - Allocate **1 Submission Queue (SQ) + 1 Completion Queue (CQ) + 1 core-pinned MSI-X vector per physical CPU core**. Zero locks across cores (~600–1,500 LOC total).
   - *Current state:* `nvme.lxl` (304 LOC, Admin + single polled I/O SQ/CQ on Core 0) is live-verified; M1 upgrades it to per-core multi-queue MSI-X.
3. **All USB Peripherals (xHCI USB 3.x Host Controller):**
   - Every x86-64-v3 motherboard exposes standard xHCI, which is natively ring-based (Command Ring, Transfer Rings, Event Rings).
   - Run xHCI + standard USB Class drivers (HID keyboard/mouse, CDC-ECM/NCM USB Ethernet, BOT/UAS Mass Storage) in **Ring 3 over LexVFIO** (keeping Ring 0 small).
4. **Immediate High-Resolution Display (UEFI GOP Framebuffer):**
   - Claim the linear physical framebuffer initialized by UEFI Graphics Output Protocol (Limine framebuffer response) at boot.
   - Program `IA32_PAT` (MSR `0x277`) on every core at boot so Write-Combining (`WC`) is deterministic, and map the framebuffer BAR physical pages into a privileged Ring-3 compositor/UI process (`/dev/fb0` `mmap` with `WC` caching). Instant 4K/2K display output with zero modesetting driver code.

### Tier 2: Bare-Metal NICs & Vendor Silicon via IOMMU Ring-3 Drivers (**LexVFIO Model**)

Physical 2.5GbE–100GbE Ethernet cards diverge across vendor families (Intel `igb`/`igc`/`i40e`/`ice`, Mellanox `mlx5`, Realtek `r8125`, AWS `ena`). **Do NOT put vendor NIC drivers into Ring 0.**

Instead, expose a minimal VFIO-style capability interface (**LexVFIO**) from Ring 0 (~1,200 LOC) so drivers run as ordinary, single-core-pinned Ring-3 user-space processes:

- **Hardware DMA Isolation (Intel VT-d / AMD-Vi IOMMU):**
  - Before handing a PCIe device (`bus:slot.func`) to a Ring-3 driver process, Ring 0 programs the motherboard IOMMU second-level page tables (SLPT) for that PCIe Requestor ID (`(bus << 8) | (dev << 3) | func`).
  - The PCIe card is hardware-restricted to DMA **only** into that driver process's pre-pinned physical DMA arena pages (`IOVA -> HPA`). A buggy or malicious driver cannot overwrite Ring-0 kernel RAM or other processes via rogue DMA.
- **MMIO BAR Mapping (`mapDeviceBarToUser`):**
  - Ring 0 maps the PCIe device's MMIO BAR physical pages (`PTE_USER | PTE_WRITABLE | PTE_PCD | PTE_PWT | PTE_NX` — strictly Uncacheable MMIO) into the Ring-3 driver process's virtual address space.
- **Zero-Syscall MSI-X Forwarding via `LexRing` (`LXL_CQE_IRQ`):**
  - When the hardware MSI-X interrupt vector fires on Core $N$, Ring 0's lightweight ISR acknowledges the LAPIC EOI (and masks the vector if level/one-shot) and posts an `LXL_CQE_IRQ` completion straight into the Ring-3 driver's `LexRing` Completion Queue (CQ), waking the driver coroutine if parked.
- **IOMMU & Generic Resource Manager Boundaries:**
  - Every PCIe device's DMA arena stays pinned inside its IOMMU SLPT for the lifetime of the Ring-3 driver, avoiding IOTLB flushes on the hot path.
  - Device services (such as `/dev/sda` in `xhci_drv`) attach cleanly via the **32-slot pipelined `LexFS` SHM channel** with **`LEXFS_MOUNT_F_RESMGR`** (`OP_IOCTL (29)`, `OP_POLL (30)` + async `wakeTokens`), while network drivers bridge directly into Ring-0 TCP/IP via lock-free L2 rings (`SYS_LEXELL_NETDEV_ATTACH = 475`) and read-only shared pages use kernel-managed cross-core `SHARE_RO`.
- **Reusing Battle-Tested C Drivers Safely (DPDK PMD / `ixy` Bridge):**
  - Because Ring-3 driver processes run in standard user space with Lexell's `extern "c"` interop and `musl` Linux ABI, native Lexell Poll-Mode Drivers or BSD-licensed C PMDs run completely isolated from Ring 0.
- **Mainframe Self-Healing:** If a Ring-3 NIC or USB driver crashes, FRR/FFDC captures its crash record, Ring 0 revokes its IOMMU context entry, issues a **PCIe Function Level Reset (FLR)**, bumps the capability generation, and lets `lexinit` respawn the driver cleanly in `< 5 ms` without rebooting the OS.

### Tier 3: GPUs (Compute / AI / Vulkan) & Wi-Fi Pragmatism

- **Modern GPUs (Compute-First User-Space Rings):**
  - **NVIDIA (Turing / Ampere / Ada / Hopper+):** Modern NVIDIA GPUs offload initialization/power management onto the onboard RISC-V GSP; the host layer is a ring-buffer RPC shim wrapped in a Ring-3 LexVFIO process.
  - **AMD (RDNA2 / RDNA3 / CDNA):** Openly documented PCIe BAR apertures + SDMA/Compute PM4/AQL command rings run in Ring-3 LexVFIO user space paired with UEFI GOP scanout blitting.
- **Laptop Wi-Fi / Bluetooth Escape Hatch ("Driver Micro-VM"):**
  - Never port `iwlwifi` or `cfg80211` by hand into Ring 0. Isolate a stripped 16 MiB Linux appliance inside a 1-core hardware-virtualized (VMX/SVM + IOMMU PCIe passthrough) sandbox exposing a clean `virtio-net` SPSC queue to LexellOS.

### Tier 4: Motherboard Plumbing (ACPI)

- **Boot & Routing (Ring-0 Static Table Parser, ~400 LOC Lexell):** Request Limine's RSDP response in `boot.S` and parse read-only static ACPI tables (`RSDT`/`XSDT`):
  - **MADT (`APIC`) & SRAT:** Local APIC IDs, IOAPICs, interrupt source overrides, and NUMA proximity domains for strictly disjoint NUMA-local per-core physical RAM pools (up to `MAX_CORES = 255`).
  - **MCFG:** PCIe Enhanced Configuration Access Mechanism (ECAM) MMIO base addresses — replacing global-latch legacy `0xCF8`/`0xCFC` I/O ports with lock-free per-`(bus, dev, func, reg)` MMIO addressing (`ecamBase + ((bus << 20) | (dev << 15) | (func << 12) | reg)`).
  - **DMAR / IVRS:** Intel VT-d / AMD-Vi IOMMU register unit base addresses and device scope entries.
  - **FADT (`FACP`):** ACPI PM timer & S5 soft power-off registers.
- **Full AML Bytecode (Deferred Ring-3 Daemon):** Only if dynamic laptop battery/thermal/hotplug AML evaluation is needed later, embed MIT-licensed `uACPI` inside a privileged Ring-3 power daemon rather than Ring 0.

---

## 3. Architectural Guardrails (Enforced on Every Commit)

1. **Compact Ring-0 Footprint (`48,217` code LOC full / `46,698` code LOC `--profile server`):** Track `kernel/*.lxl` LOC and module boundaries (`virt_mod.lxl` for `lexvm`/`vm_ept`, `desktop_mod.lxl` for `fb`/`lpar`/`ps2`) on every build. New vendor drivers, USB classes, input decoders, and filesystems belong in Ring 3 via `LexVFIO` and `LEXFS_MOUNT_F_RESMGR`; `--profile server` verifies `0` excluded virt/desktop functions in `kernel.elf` while preserving the exact `CoreLocal`/`BootInfo` ABI.
2. **Clean Message/Ring Driver Boundaries:** All storage/network/input drivers communicate with VFS/syscalls strictly through explicit ring submission + completion descriptors (`IoWaiter` / `SqEntry` / `CqEntry`).
3. **Lock-Free PCIe ECAM (`MCFG`) Over Legacy `0xCF8`/`0xCFC`:** Prefer ECAM MMIO whenever `MCFG` is present (falling back to boot-time BSP `0xCF8`/`0xCFC` only on legacy `pc` machines without `MCFG`).
4. **Strict Caching & Isolation Flags in `vm.lxl`:**
   - Program `IA32_PAT` (`MSR 0x277`) on every core at boot with deterministic UC (`PTE_PCD | PTE_PWT`) and WC (`PTE_PWT` or PAT slot) entries.
   - `mapDeviceBarToUser` always forces `PTE_USER | PTE_WRITABLE | PTE_PCD | PTE_PWT | PTE_NX` for control BARs (never executable, never cached).
5. **Preserve Core Invariants:** `0` `LOCK` instructions, `0` kernel `XMM/YMM/ZMM`, `0` raw function pointers in `CoreLocal`/driver structs, acyclic `< 12 KiB` static stack proof, `0` leaked physical frames.

---

## 4. Sequenced Hardware Bring-Up Roadmap (ALL DONE — Live KVM `q35` + `intel-iommu` Gates 26–29 & Bare-Metal Gate 60)

| Milestone | Gate | Status | Target Hardware / QEMU `q35` Setup | Verified Deliverables | Where Drivers Run |
|---|---|---|---|---|---|
| **Driver M1** | **Gate 26** | **DONE** | QEMU `q35` + multi-queue `nvme` + `virtio-blk` + GOP FB | Limine RSDP + static ACPI parser (`MADT`, `MCFG`/ECAM `98` reads, `DMAR` `0xfed90000`, `FADT`), `IA32_PAT` WC/UC (`0x0007010600070106`), Ring-3 `/dev/fb0` `mmap` (WC), 2-queue MSI-X NVMe (`17` IRQs across Cores 0 & 1, `32 KiB` host disk verified) | Ring 0 (`kernel/acpi.lxl`, `nvme.lxl`) + Ring 3 FB client |
| **Driver M2** | **Gate 27** | **DONE** | QEMU `q35` + `-device intel-iommu,intremap=on` + 2× NVMe | **LexVFIO** (`kernel/iommu.lxl` + `kernel/vfio.lxl`): VT-d 3/4-level SLPT DMA fencing, UC BAR0 `mapDeviceBarToUser`, `LXL_CQE_F_IRQ` MSI-X delivery (`0` syscalls), hardware rogue-DMA rejection (`fault=0x200000 sid=0x0028 reason=0x05`), `SIGSEGV` → PCIe FLR → gen bump `1→2→3` → respawn (`live_pages=33`) | Ring 0 + Ring 3 VFIO driver |
| **Driver M3** | **Gate 28** | **DONE** | QEMU `q35` + `intel-iommu` + Intel 82574L `e1000e` PCIe NIC | First **Ring-3 IOMMU-fenced bare-metal NIC driver** (**0 `e1000e` LOC in Ring 0**) using `LexRing` VFIO DMA arenas + MSI-X `LXL_CQE_F_IRQ` + `SIGKILL`/FLR/respawn, serving `6` live host UDP echoes (`faults=0`, `live_pages=27`) | Ring 3 (`userspace/e1000e_drv.c`) |
| **Driver M4** | **Gate 29** + `test_usb_boot.py` + `Gate RESMGR` | **DONE** | QEMU `q35` + `intel-iommu` + 3× `qemu-xhci` (3-controller non-boot/duplicate topology, nested hubs, fail-closed boot identity, OVMF UEFI USB boot) | **Ring-3 xHCI/USB subsystem** (`userspace/xhci_drv.c`): nested USB 2.0/3.x hub enumeration, status-driven port reset/power, TT inheritance, multi-controller per-controller candidate selection, fail-closed boot-disk identity bound to the exact GPT partition GUID (`/etc/usb_root_id` + `--require-boot-id`), HID keyboard/mouse (streaming to `/run/lexinput.sock` in desktop mode or kernel TTY injection `SYS_LEXELL_TTY_INJECT=478` in console mode), and BOT mass storage mounted at `/dev/sda` via the **generic Ring-3 Resource Manager** (`SYS_LEXELL_FS_MOUNT=465` with `LEXFS_MOUNT_F_RESMGR`, `SYS_LEXELL_FS_POLL=466`, `OP_IOCTL (29)`, `OP_POLL (30)` + `wakeTokens`; `sizeof(LexFsShmHdr) == 640 B`) supporting stacked Ring-3 storage (`app → lexfsd ext4 → xhci_drv /dev/sda`). Ring 0 contains no xHCI, USB descriptor, BOT/SCSI, hub, boot-identity, or bespoke Ring-3 block bridge code. `faults=0`, host `e2fsck -fn` clean. | Ring 3 (`userspace/xhci_drv.c`, `userspace/usb_init.c`, `userspace/lexfsd.c`, `userspace/scsi_cdb.h`) |

> **USB hardware scope note:** the `test_usb_boot.py` gate exercises QEMU `qemu-xhci` with USB 2.0 hub/device topologies, HID keyboard interrupt-IN/GET_REPORT input, BOT mass storage, multi-controller reclaim, fail-closed/malformed/wrong-partition/duplicate boot-identity rejection, killed-waiter TCB reuse, 64 KiB-spanning I/O, SCSI CDB boundary selection, controller teardown, and a host-VFIO/IOMMU (Intel VT-d) configuration. It also boots the standalone image builder's no-BusyBox `mini_sh` fallback. USB 3.x hub descriptors (type `0x2A`), `SET_HUB_DEPTH`, hub slot-context fields, multi-TT handling, 64-bit SCSI READ/WRITE(16), SYNCHRONIZE CACHE, and AMD-Vi IOMMU attachment are implemented in the Ring-3 driver and generic Ring-0 bridge but have not been verified on physical SuperSpeed hubs or physical AMD-Vi hardware; controllers requiring more than 112 4 KiB scratchpad buffers, unsupported page sizes, or MMIO beyond the mapped BAR window are rejected explicitly; controllers without MSI-X use event-ring polling. The VFIO DMA arena is 512 KiB so conservative HCSPARAMS2 over-provisioning (including a 65-page hedge for the Dell Latitude 5590) fits alongside the fixed control layout. Interactive BusyBox shell behavior remains builder/check-level rather than an automated interactive assertion.
| **Bare-Metal BM1** | **Gate 60** | **DONE** | **Zero-VirtIO** QEMU `q35` + `intel-iommu` + `pcie-root-port` -> `nvme` (`01:00.0`) & `e1000e` (`02:00.0`), `-cpu host,-kvmclock` | Full PCIe Bus `0..255` ECAM scan, per-core NVMe queues + `SYS_LEXELL_BLK_BATCH`/`lexring` + `lexfsd` `/dev/nvme0n1` auto-probe, lock-free Ring-0 ↔ Ring-3 L2 NIC bridge (`SYS_LEXELL_NETDEV_ATTACH=475`) with `e1000e_drv --bridge` + Intel I225/I226 `igc_drv.c`, CMOS RTC + `SYS_CLOCK_SETTIME` + SNTP, `u32` `x2APIC` (`> 255`), up to 8 IOMMU units + `DMAR RMRR`/`IVRS IVMD` 1:1 identity maps, production `lexinit` + `SIOCLEXGARP` (`virtio_irqs=0`, `tcp_http=200 OK`, `e2fsck=0`, `0.67 s`) | Ring 0 (`nvme`, `acpi`, `iommu`, `net` bridge) + Ring 3 (`e1000e_drv`, `igc_drv`, `lexfsd`, `lexinit`) |
