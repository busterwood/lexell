# Bare-Metal LexSysplex Bring-Up Plan (Milestone BM1)

## Overview & Current Readiness
Roughly 70% of the bare-metal foundation is already built and verified in the codebase:
* Pure 64-bit UEFI GPT disk boot via Limine
* Static ACPI parsing (`MADT`, `MCFG`, `DMAR`, `IVRS`, `FADT`)
* Hardware TSC calibration (`CPUID 0x15`/`0x16` + ACPI PM timer fallback)
* Intel HWP and AMD CPPC power management
* VT-d and AMD-Vi IOMMU page tables
* Ring-0 NVMe driver + Ring-3 `LexVFIO` drivers (`e1000e`, `xHCI` USB 3.x)

However, Gates 47–52 currently rely on QEMU `virtio-net`, `virtio-blk` (`/dev/vda`, `/dev/vdb`), KVM `pvclock`, and PCI Bus 0 topology. Below are the **six concrete codebase gaps** required to boot a live `LexSysplex` cell across physical servers, keeping total Ring-0 additions around `~580` LOC (well within the `< 35,000` Ring-0 LOC budget).

---

## 1. The Six Bare-Metal Blockers & Fixes

### 1. PCIe Enumeration Hardcodes `bus == 0`
* **Problem:** QEMU `q35` puts virtual devices on root bus `00`, whereas physical servers place M.2 NVMe drives and PCIe NICs behind PCIe Root Ports on secondary buses (`01:00.0`, `04:00.0`, `81:00.0`).
  * `kernel/acpi.lxl` (`L447`, `L456`) checks `if ac.ecamMapped && bus == 0` and only maps Bus 0 of the `MCFG` ECAM aperture.
  * `kernel/nvme.lxl` (`L151`) only scans `slot in 0..32` on `bus = 0`.
  * `kernel/vfio.lxl` (`L326`, `L802`) rejects `SYS_LEXELL_VFIO_CLAIM` whenever `bus != 0` and only lists `bus = 0` in `/proc/pci`.
* **Fix (`+90` Ring-0 LOC):** Map the full `MCFG` `ecamStartBus..ecamEndBus` window (up to 256 MiB across buses `0..255`), remove `bus == 0` guards in `acpi.lxl` and `vfio.lxl`, and walk secondary PCIe buses for NVMe controllers and `/proc/pci`.

### 2. Ring-0 TCP (`kernel/net.lxl`) Is Hardwired to `virtio_net`
* **Problem:** `CoreNet` (`kernel/net.lxl:136`) embeds `virtio_net.CoreNetDev` directly (`allocTxBuf`, `submitTxBuf`, `pollRx` at `L610`, `L1837`). Meanwhile, `userspace/e1000e_drv.c` is a standalone test binary with its own mini UDP echo loop and never feeds packets into `kernel/net.lxl`. Without `virtio-net`, `lexplex` (`:9440` Raft, `:9441` Gossip, `:53` DNS, `:9442` Control HTTP, `:9445` `LexWire`) has no L2 Ethernet backing.
* **Fix (`+220` Ring-0 LOC + Ring-3 PMDs):**
  * Add a lock-free Ring-0 L2 Ethernet SPSC frame bridge (`SYS_LEXELL_NETDEV_ATTACH`) in `kernel/net.lxl` sharing the Ring-3 NIC driver's IOMMU-pinned DMA arena.
  * Allow `CoreNet` to push TX Ethernet frames (with checksum/TSO metadata) and drain RX frames identically whether backed by `virtio_net` or a Ring-3 `LexVFIO` NIC daemon.
  * Implement Ring-3 poll-mode drivers for target server silicon: Intel `igc` (I225/I226 2.5GbE), Intel `ixgbe`/`i40e`/`ice` (10/25GbE), or Mellanox `mlx5` / Realtek `r8125`.

### 3. `lexfsd` & `SYS_LEXELL_BLK_BATCH` Are Hardwired to `/dev/vda` (`virtio-blk`)
* **Problem:**
  * `userspace/lexfsd.c` (`L2808`) defaults to `"/dev/vda"`, and `kernel/sched.lxl:sysBlkBatch` rejects anything except `fe.kind == tcb.FD_BLKDEV` (`!core.blkQueue.ready`), preventing `/dev/nvme0n1` (`FD_NVME_DEV`) from running batched `ext4` DMA or `lexring` `LXL_OP_BLK_READ_4K` chains.
  * `kernel/nvme.lxl` allocates at most 2 I/O queues (`iosqPhys`, `iosq2Phys`) with synchronous polling (`nvmeRwFromUser` in `fdops.lxl:2081`) rather than per-core queues.
  * `scripts/build_uefi_disk.sh` builds a fixed 82 MiB image (`46 MiB` `ext2`).
* **Fix (`+130` Ring-0 LOC + Ring-3 `lexfsd`):**
  * Allocate 1 lock-free NVMe SQ/CQ + MSI-X vector per active CPU core (`0..cpuCount`) with 25% WLM SLA slot reservation matching `virtio_blk.lxl`.
  * Route `SYS_LEXELL_BLK_BATCH` and `lexring` `LXL_OP_BLK_*_4K` operations to `FD_NVME_DEV`.
  * Auto-probe `/dev/nvme0n1` as fallback in `lexfsd.c` and support multi-gigabyte `ext4` Partition 2 expansion for `LexCAS` chunks and `LexDB` WALs.

### 4. `CLOCK_REALTIME` Starts at `1970-01-01` Without KVM `pvclock`
* **Problem:** In `kernel/syscall.lxl` (`copyTimeSpecToUser`), when `core.pvclockActive == 0`, both `CLOCK_MONOTONIC` and `CLOCK_REALTIME` (`clkId == 0`) fall back to `readTscSecAndNs` (`1970-01-01 00:00:00 + uptime`). Without real Unix epoch time and drift discipline, X.509 TLS certificates, Postgres/Go/Node timestamps, RFC 5424 Syslog correlation, and `:9442` `X-Lex-Timestamp` (+/- 60s) replay checks will fail.
* **Fix (`+50` Ring-0 LOC + Ring-3 SNTP):** Seed `wallEpochOffsetNs` at boot from the CMOS RTC / Limine UEFI boot epoch response, expose `SYS_CLOCK_SETTIME` + a lightweight ppm slew adjustment on `tscPerUs`, and run a periodic SNTP client task inside `lexplex`.

### 5. Real-Silicon Firmware Quirks: >8-Bit `x2APIC` IDs & IOMMU `RMRR`/`IVMD`
* **Problem:**
  * **8-Bit APIC ID Truncation:** `boot.lxl` (`L322`), `tcb.lxl`, and `lib/arch.lxl:programMsixVector` store `apicIds` as `byte` (`u8`). Multi-socket Xeon and multi-CCD EPYC servers routinely assign hardware `x2APIC` IDs `> 255`.
  * **Missing `RMRR` / `IVMD` Identity Mappings:** `kernel/iommu.lxl` enables `GCMD_TE` globally without parsing ACPI `DMAR` `RMRR` or AMD `IVRS` `IVMD` tables. On Dell iDRAC, HPE iLO, and Supermicro AST2500/2600 motherboards, enabling translation without 1:1 identity mappings for firmware-reserved BMC/USB DMA ranges immediately faults remote iKVM/BMC consoles or hangs USB boot handoff.
  * **Multi-IOMMU Topologies:** Server boards expose multiple `DRHD` / `IVHD` units across PCIe root complexes (one per NUMA/root bridge) rather than a single global IOMMU register base.
* **Fix (`+90` Ring-0 LOC):** Widen `apicIds` from `byte` to `u32` (with x2APIC MSI-X routing / interrupt remapping), parse `RMRR`/`IVMD` regions into 1:1 IOMMU identity mappings before setting `GCMD_TE`, and support an array of `4..8` IOMMU units matched by PCI segment/bus scope.

### 6. Bare-Metal Provisioning & Physical Switch L2 Failover
* **Problem:** `gate47_init.c` reads node identity/keys from QEMU's `/dev/vdb` `config-2` drive and embeds Gate 48–52 test logic. Physical Top-of-Rack switches also take 1–3 seconds for link training / STP forwarding and cache L2 MACs for external VIPs.
* **Fix (`0` Ring-0 LOC — Ring-3 `lexinit` & `lexplex`):**
  * Replace `gate47_init.c` with production `lexinit` probing config sources in order:
    1. **iPXE / UEFI HTTP Boot Initrd:** BMC/PXE loads `kernel.elf`, `lexfsd.elf`, `lexinit.elf`, and node identity into RAM; `lexinit` mounts local NVMe `ext4` for `/var/lexcas` and `/mnt/sysplex.db` while keeping `/run/secrets` strictly in `tmpfs`.
    2. **GPT Partition 3 (`LEXCFG`) or USB Flash Drive (`cidata` label via `xhci_drv`)** for standalone appliance deployments.
  * Emit Gratuitous ARP (`GARP`) announcements from `Sysplex Distributor` whenever an external North-South ingress VIP fails over between physical servers (east-west `100.64.0.0/10` VIPs already route over `LexWire` node IPs without L2 ARP movement).

---

## 2. Engineering Summary Table (`Milestone BM1`)

| Component | Layer | Est. Ring-0 LOC | Key Files Affected |
| :--- | :--- | :--- | :--- |
| **Full PCIe Bus `0..255` ECAM Scan** | Ring 0 | `+90` LOC | `kernel/acpi.lxl`, `kernel/nvme.lxl`, `kernel/vfio.lxl` |
| **Ring-0 TCP <-> Ring-3 NIC L2 Bridge** | Ring 0 + Ring 3 | `+220` LOC | `kernel/net.lxl`, `userspace/igc_drv.c`, `ixgbe_drv.c`, `e1000e_drv.c` |
| **Per-Core NVMe Backend for `lexfsd` & `lexring`** | Ring 0 + Ring 3 | `+130` LOC | `kernel/nvme.lxl`, `kernel/sched.lxl`, `kernel/lexring.lxl`, `userspace/lexfsd.c` |
| **IOMMU `RMRR`/`IVMD`, Multi-Unit & `u32` x2APIC** | Ring 0 | `+90` LOC | `kernel/iommu.lxl`, `kernel/acpi.lxl`, `kernel/tcb.lxl`, `lib/arch.lxl` |
| **CMOS/UEFI Wall Clock & SNTP Sync** | Ring 0 + Ring 3 | `+50` LOC | `kernel/syscall.lxl`, `kernel/boot.lxl`, `user/lexplex*.lxl` |
| **Production `lexinit`, iPXE & Ingress GARP** | Ring 3 | `0` LOC | `userspace/lexinit.c`, `scripts/build_uefi_disk.sh`, `user/lexplex_ingress.lxl` |
| **Total Estimated Ring-0 Impact** | | **`+580` LOC** | Fits comfortably inside `< 35,000` Ring-0 LOC ceiling |

---

## 3. Recommended First Hardware Validation Target
Before racking 16 high-core EPYC/Xeon blades, bring up a **3-node x86-64 mini-PC bench cluster**:
* **Hardware:** 3x x86-64 mini-PCs with M.2 NVMe SSDs + Intel I225/I226 (`igc`) 2.5GbE NICs + unmanaged 2.5GbE switch + 1x USB-to-UART serial console (or UEFI GOP display).
* **Why this target first:** Intel `igc` has clean open register specs (4 TX/RX descriptor rings + MSI-X, structurally close to `e1000e_drv.c`), forces secondary PCIe bus enumeration (`01:00.0` / `02:00.0`), exercises real BIOS VT-d / AMD-Vi `RMRR`/`IVMD` tables, and validates physical patch-cord-pull failover in `2–4 ms`.
