# Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4` Storage (`lexfsd`)

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Over 70% of the Linux kernel source tree — **more than 30 million lines of privileged C** — consists of vendor device drivers and complex filesystem parsers running in Ring 0 with unrestricted access to all physical RAM. A single memory corruption bug in a NIC driver or malformed `ext4` metadata block panics the whole host, while Linux's unbounded global page cache can silently consume server memory and trigger background reclaim stalls.

LexKernel keeps its Ring-0 core compact (**`74,860` code LOC** full / **`73,149` code LOC** headless `--profile server`, `80,263` total lines) by targeting clean ring-buffer standards (VirtIO 1.1+, per-core NVMe 1.4+, UEFI GOP) and running vendor PCIe drivers, USB storage & HID, input decoding, and persistent `ext4` filesystems as **isolated, restartable Ring-3 user-space processes**.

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

## 2. Generic Ring-3 Resource Manager (`LEXFS_MOUNT_F_RESMGR`) & Ring-3 Input

Rather than adding bespoke Ring-0 device bridges for every peripheral class, LexKernel extends its unified **32-slot pipelined `LexFS` SHM channel** (`SYS_LEXELL_FS_MOUNT = 465`, `SYS_LEXELL_FS_POLL = 466`, `sizeof(LexFsShmHdr) == 640 B`) with opt-in **`LEXFS_MOUNT_F_RESMGR`**:

- **Device Nodes in Ring 3 (`/dev/<name>`):** Any privileged user-space driver can mount a `/dev/<name>` endpoint supporting standard `open`/`fstat`/`read`/`write`, **`OP_IOCTL (29)`** (including legacy `_IO` copyout ioctls such as `BLKSSZGET`), and **`OP_POLL (30)`** + asynchronous `wakeTokens` readiness wakeups integrated directly with `poll`/`ppoll`/`epoll_wait` — verified live by **`Gate RESMGR`** (`/dev/lexres_test`).
- **Stacked Ring-3 Storage (`lexfsd → xhci_drv /dev/sda`):** `xhci_drv` owns xHCI, hub enumeration, HID input, BOT/SCSI mass storage, and fail-closed GPT boot identity in Ring 3, mounting `/dev/sda` directly through `LEXFS_MOUNT_F_RESMGR`. Ring-3 `lexfsd` mounts persistent `ext4` right on top of `/dev/sda` — proving stacked Ring-3 storage (`app → Ring-3 lexfsd (ext4) → Ring-3 xhci_drv (/dev/sda)`) end-to-end under OVMF UEFI in `test_usb_boot.py` with zero USB or bespoke Ring-3 block bridge code in Ring 0.
- **Ring-3 PS/2 & USB HID Input:** Ring 0 keeps only a tiny 122-LOC raw byte stream (`/dev/ps2raw` in `ps2.lxl`); PS/2 scancode decoding lives in Ring 3 (`lexui/host/plat_lexkernel/ps2_decode.lxl`), and `xhci_drv` streams USB HID keyboard/mouse events directly to `/run/lexinput.sock`.

---

## 3. `lexfsd`: Crash-Safe User-Space `ext4` & Bounded Caching

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-ring3-fs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-ring3-fs-light.svg">
  <img alt="LexKernel Ring-3 lexfsd ext4 filesystem with bounded Clock-LRU cache, zero-copy SHARE_RO mmap sharing, and batched NVMe/VirtIO DMA" src="../charts/lexkernel-ring3-fs-light.svg">
</picture>

**Zero lines of `ext4` parser or disk page cache live in Ring 0:**

- **100% standard Linux `ext4` on disk:** Standard volumes formatted with `mke2fs -t ext4 -b 4096` (extents, 64-byte group descriptors, 256-byte inodes, Castagnoli `metadata_csum`, 64-bit JBD2 journaling) mount cleanly on LexKernel and mount straight back on Linux (`e2fsck -fn` exit `0`).
- **Self-healing journal recovery:** If `lexfsd` is killed (`SIGKILL`) mid-workload, the supervisor restarts it in milliseconds, replays committed JBD2 journal transactions automatically, and resumes service without panicking the OS.
- **Bounded Clock-LRU Cache, `SHARE_RO` & Batching:**
  - Fixed memory budget prevents surprise global page-cache OOMs or background reclaim latency spikes.
  - Read-only `mmap(PROT_READ)` shares `lexfsd`'s physical cache frames directly across cores via kernel-managed zero-copy `SHARE_RO` (`0` bytes copied — powering [LexPlex's `444–636 KiB`/container RAM sharing](../lexplex/containers-and-lexcas.md)).
  - Batched DMA (`SYS_LEXELL_BLK_BATCH`), in-daemon dentry caching, `REQ_EXECVE BULK_RD`, and IPC weight donation keep `lexfsd` fast and free of priority inversion.

### 3.1 `lexbtrfsd`: Clean-Room Pure-Lexell Ring-3 Btrfs

Alongside `lexfsd` (`ext4`), LexKernel ships a clean-room Apache-2.0 pure-Lexell Ring-3 Btrfs daemon (**`lexbtrfsd`**) and companion static admin CLI (**`btrfsctl`**) over the exact same 32-slot LexFS v5 SHM channel (`0` lines of Btrfs parser in Ring 0):

- **On-disk compatibility & self-healing:** Supports `mkfs.btrfs v7.3` defaults (`block-group-tree`, `free-space-tree`, `no-holes`, `skinny-metadata`, `extref`, `big-metadata`, `metadata-uuid`) and legacy layouts, all 4 checksums (`CRC32C`, `XXHASH64`, `SHA-256`, `BLAKE2b-256`), `SINGLE`/`DUP` failover & dual-stripe writes, backup superblock failover, and startup `ORPHAN_ITEM` cleanup — verified by host `btrfs check --readonly == 0` and `btrfs restore`.
- **CoW superpowers & zero-copy caching:** Supports `NONE`/`ZSTD`/`ZLIB` read/write compression (`LZO` read-only), `FICLONE`/`FICLONERANGE` reflinks, dynamic `RW`/`RO` subvolumes & multi-level snapshots (`btrfsctl`), two-tier bounded caching (`NodeCache` + 4 KiB `SHARE_RO` `PageCache`), persistent 2 MiB `SYS_LEXELL_BLK_BATCH` DMA arena, and two-phase barrier CoW commits.
- **Fail-closed limits:** Single-device (`num_devices == 1`), `sectorsize = 4096`; writable mounts fail closed on multi-device, dirty Linux `LOG_TREE`, `MIXED_GROUPS`, or unsupported `compat_ro` features.

→ *Full architecture, CLI, benchmarks & limits reference:* **[Ring-3 Pure-Lexell Btrfs (`lexbtrfsd` & `btrfsctl`)](btrfs.md)**

---

## 4. Modular Server Profile & Trade-Offs

- **Headless `--profile server` build:** Clean `virt_mod.lxl` (`lexvm`/`vm_ept`) and `desktop_mod.lxl` (`fb`/`lpar`/`ps2`) module boundaries allow compiling a headless server kernel (`73,149` code LOC, `0` excluded virt/desktop functions in `kernel.elf`) with the exact same `CoreLocal`/`BootInfo` ABI.
- **x86-64-v3 + UEFI modern baseline:** By intentionally dropping 1980s/1990s legacy PC baggage (16-bit BIOS, ISA bus, 8259 PIC, INTx shared IRQ lines, legacy IDE), LexKernel eliminates 85% of legacy driver complexity while supporting modern cloud VMs (KVM, OpenStack, Proxmox) and PCIe Gen3+ bare-metal servers.

---

## 5. Verified Live Telemetry (Gates 27–29, 34, 41, 60, `RESMGR` & `test_usb_boot.py`)

- **Gate `RESMGR` (`/dev/lexres_test`):** Proves `open`, `fstat`, `read`/`write`, `OP_IOCTL`, `OP_POLL` + `wakeTokens` (`poll`/`epoll`), cross-core AP client access, and clean teardown with `0` leaked frames (`live_pages == 22`).
- **`test_usb_boot.py` (OVMF UEFI Stacked Ring-3 Storage):** Boots a pure-UEFI USB image where Ring-3 `lexfsd` (`ext4`) runs over Ring-3 `xhci_drv` (`/dev/sda` on `LEXFS_MOUNT_F_RESMGR`) with fail-closed GPT boot identity and clean host `e2fsck -fn`.
- **Gates 34 & 41 (`lexfsd` Crash Recovery):** Mid-write `SIGKILL` of `lexfsd` auto-restarted, replayed JBD2 journal cleanly, and passed host `e2fsck -fn` with `0` errors.
- **Gate 60 (Zero-VirtIO Bare-Metal `q35` + VT-d):** Booted with **`virtio_irqs = 0`** over secondary-bus PCIe NVMe (`01:00.0`) + VT-d-fenced Ring-3 `e1000e` (`02:00.0`), serving live HTTP `200 OK`, UDP, SNTP, and Gratuitous ARP in **`0.67 s`** (`e2fsck = 0`, `live_pages = 30`).

```bash
python3 lexell/lexkernel/tests/test_bare_metal.py
python3 lexell/lexkernel/tests/test_usb_boot.py
python3 lexell/lexkernel/tests/test_kvm_e2e.py
```

*Next: [Linux Binary Compatibility (216 Syscalls) & Native Execution Tiers →](linux-compatibility.md)*
