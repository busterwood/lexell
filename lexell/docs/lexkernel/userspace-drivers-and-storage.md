# Hardware-Fenced User-Space Drivers (`LexVFIO`) & Crash-Safe `ext4` Storage (`lexfsd`)

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Over 70% of the Linux kernel source tree — **more than 30 million lines of privileged C** — consists of vendor device drivers and complex filesystem parsers running in Ring 0 with unrestricted access to all physical RAM. A single memory corruption bug in a NIC driver or malformed `ext4` metadata block panics the whole host, while Linux's unbounded global page cache can silently consume server memory and trigger background reclaim stalls.

LexKernel keeps its Ring-0 core permanently **under 37,000 lines of code (`36,280` LOC)** by targeting clean ring-buffer standards (VirtIO 1.1+, per-core NVMe 1.4+, UEFI GOP) and running vendor PCIe drivers and persistent `ext4` filesystems as **isolated, restartable Ring-3 user-space applications**.

---

## 1. `LexVFIO`: Hardware IOMMU-Fenced User-Space Drivers

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-vfio-iommu-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-vfio-iommu-light.svg">
  <img alt="LexVFIO IOMMU-fenced Ring-3 driver architecture showing Intel VT-d / AMD-Vi DMA isolation, MMIO BAR mapping, zero-syscall MSI-X IRQ delivery, L2 TCP bridge, and PCIe FLR auto-recovery" src="../charts/lexkernel-vfio-iommu-light.svg">
</picture>

How does a network card or USB controller driver run as an ordinary unprivileged user process without sacrificing safety or speed?

1. **Hardware DMA Fencing (Intel VT-d / AMD-Vi IOMMU):** Across all PCIe buses (`0..255` ECAM, supporting multi-IOMMU sockets and firmware `DMAR RMRR` / `IVRS IVMD` identity regions), Ring 0 programs second-level IOMMU page tables for the PCIe device (`bus:slot.func`). The physical PCIe card can DMA **only** into that driver process's pre-pinned physical DMA arena — rogue hardware or a buggy C driver is physically blocked by CPU silicon from touching kernel or tenant RAM.
2. **Zero-Syscall MSI-X Interrupts & Lock-Free L2 TCP Bridge:** Hardware MSI-X interrupts deliver `LXL_CQE_IRQ` directly into the driver's shared `lexring` completion queue, and `SYS_LEXELL_NETDEV_ATTACH (475)` wires user-space Ethernet drivers (Intel `e1000e` 1GbE, Intel I225/I226 `igc` 2.5GbE, USB 3.x `xHCI`) straight into LexKernel's Ring-0 TCP/IP and `LexWire` stack via lock-free L2 rings.
3. **PCIe FLR Self-Healing:** If a user-space driver crashes, Ring 0 automatically triggers a PCIe Function-Level Reset (`FLR`), clears IOMMU mappings with zero leaked frames, and lets `lexinit` respawn the driver in milliseconds.

The USB subsystem follows the same boundary: `xhci_drv` owns xHCI, hub enumeration, HID input, BOT/SCSI mass storage, and fail-closed GPT boot identity in Ring 3. It exposes `/dev/sda` directly through the generic Ring-3 Resource Manager (`SYS_LEXELL_FS_MOUNT` with `LEXFS_MOUNT_F_RESMGR`, sharing `kernel/lexfs.lxl` and `kernel/shmpin.lxl` with `lexfsd`'s `ext4` path) — zero USB-specific or bespoke Ring-3 block bridge code in Ring 0.

---

## 2. `lexfsd`: Crash-Safe User-Space `ext4` & Bounded Caching

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-ring3-fs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-ring3-fs-light.svg">
  <img alt="LexKernel Ring-3 lexfsd ext4 filesystem with bounded 16 MiB Clock-LRU cache, zero-copy SHARE_RO mmap sharing, and 24-block batched NVMe/VirtIO DMA" src="../charts/lexkernel-ring3-fs-light.svg">
</picture>

**Zero lines of `ext4` parser or disk page cache live in Ring 0:**

- **100% standard Linux `ext4` on disk:** Standard volumes formatted with `mke2fs -t ext4 -b 4096` (extents, 64-byte group descriptors, 256-byte inodes, Castagnoli `metadata_csum`, 64-bit JBD2 journaling) mount cleanly on LexKernel and mount straight back on Linux (`e2fsck -fn` exit `0`).
- **Self-healing journal recovery:** If `lexfsd` is killed (`SIGKILL`) mid-workload, the supervisor restarts it in milliseconds, replays committed JBD2 journal transactions automatically, and resumes service without panicking the OS.
- **Bounded 16 MiB Clock-LRU Cache + Faster-Than-Linux Reads & `fsync`:**
  - Fixed memory budget prevents surprise global page-cache OOMs or background reclaim latency spikes.
  - Read-only `mmap(PROT_READ)` shares `lexfsd`'s physical cache frames directly into applications via zero-copy `SHARE_RO` (`0` bytes copied — powering [LexPlex's `636 KiB`/container RAM sharing](../lexplex/containers-and-lexcas.md)).
  - Batched 24-block DMA (`SYS_LEXELL_BLK_BATCH`) + deferred group JBD2 commits **beat in-kernel Linux 7.3.6 `ext4`** on `4K + fsync` (**`1,532 vs 1,596 µs`**), `1 MiB` sequential read (**`0.16–0.23 vs 0.40 ms`**), and `stat + unlink` metadata (**`7 vs 12 µs`**).

---

## 3. Trade-Offs & Boundaries

- **x86-64-v3 + UEFI modern baseline:** By intentionally dropping 1980s/1990s legacy PC baggage (16-bit BIOS, ISA bus, 8259 PIC, INTx shared IRQ lines, legacy IDE), LexKernel eliminates 85% of legacy driver complexity while supporting modern cloud VMs (KVM, OpenStack, Proxmox) and PCIe Gen3+ bare-metal servers.

---

## 4. Verified Live Telemetry (Gates 27–29, 34, 41 & 60)

- **Gates 34 & 41 (`lexfsd` Crash Recovery):** Mid-write `SIGKILL` of `lexfsd` auto-restarted, replayed JBD2 journal cleanly, and passed host `e2fsck -fn` with `0` errors.
- **Gate 60 (Zero-VirtIO Bare-Metal `q35` + VT-d):** Booted with **`virtio_irqs = 0`** over secondary-bus PCIe NVMe (`01:00.0`) + VT-d-fenced Ring-3 `e1000e` (`02:00.0`), serving live HTTP `200 OK`, UDP, SNTP, and Gratuitous ARP in **`0.67 s`** (`e2fsck = 0`, `live_pages = 30`).

```bash
python3 lexell/kernel-poc/tests/test_bare_metal.py
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
```

*Next: [Linux Binary Compatibility (194 Syscalls) & Native Execution Tiers →](linux-compatibility.md)*
