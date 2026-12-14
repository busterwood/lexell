# LexKernel: Verification & Live KVM Gate Matrix

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Every build and test run of `python3 lexell/kernel-poc/tests/test_kvm_e2e.py` compiles LexKernel with **zero `gcc`** (`lxlc --kernel --emit-obj -O` + `as` + `ld`, plus an `--emit-c` cross-check) and proves the invariants and capabilities below live under QEMU/KVM.

---

## Live KVM Verification Matrix (Gates 0–44)

| Area | Live KVM Proof & Exact Measurements |
|---|---|
| **Compile-time & binary invariants** | `0` atomic `LOCK` instructions, `0` kernel `XMM/YMM/ZMM` instructions, `0` raw function pointers in `CoreLocal`/VFS state, **`230` kernel `_Static_assert`s** (`verify_abi.py`), `CoreLocal = 190,744 <= 196,608`, `BootInfo = 256`, static acyclic `< 12 KiB` stack depth proof (post-`-O`), **`27,084` Ring-0 LOC** (`< 30,000` ceiling), `0` leaked physical frames across all 45 gates |
| **FRR + `inCommitSection` commit fence** | **Gates 15 & 33:** Pre-commit Ring-0 bounds traps & `panic()` capture a binary `FfdcRecord` into `/proc/ffdc`, kill only the faulting task (`SIGABRT`, pipe EOF, `live_pages == 22`), and keep surviving tasks running; mid-commit traps (`CoreLocal.inCommitSection == 1`, offset `+149`) flush FFDC and cleanly fence the core (`[FFDC TAINTED]`) without resuming userspace |
| **Zero-GCC native kernel build (`-O`)** | Full kernel compiled directly from Lexell to optimized x86-64 ELF64 (`lxlc --kernel --emit-obj -O` + pure-GPR hardware `crc32q`) in **~0.2 s** |
| **In-guest self-compile & live self-hot-swap** | **Gate 23:** Inside LexellKernel, `/bin/lxlc` (**198 ms**) + `as` (**14 ms**) + `ld` (**12 ms**) + live `SYS_LEXELL_KEXEC_CORE` (**1 ms**) upgrades `0.1.0-shared-nothing` → `0.3.0-self-compiled-in-guest` with **0 reboot** |
| **Zero-drop live HTTP hot-swap under load** | **Gate 24:** **50/50 HTTP 200 OK** across a live same-schema (`CORE_SCHEMA_V1`) `v1 → v2` kernel swap mid-stream (**0 dropped requests**, **0 dropped tasks**) |
| **WLM SLA latency under 100% batch saturation** | **Gate 17 & Suite 1 (fixed 3.8 GHz):** `EnclaveTag` + 8 reserved VirtIO DMA slots + tiered O(1) run rings keep `QOS_LATENCY_SLA` at **`22 → 25 µs` P50** and **`56 µs` saturated P99** (`389` batch ops, vs. Linux 7.3.6 `O_DIRECT` + `nice(19)` at **`24 → 27 µs` P50** and **`80 µs` P99**, `306` batch ops), with a 32 ms batch starvation guard |
| **Chained Disk → CRC32C → Net channel** | **Gate 17 & Suite 3 (fixed 3.8 GHz):** `LXL_OP_BLK_READ_4K → LXL_OP_VERIFY_CRC32C` (HW `crc32q`) `→ LXL_OP_NET_SEND` (TSO4 zero-copy scatter-gather): **`44 µs` P50** (**1.9× faster than Linux 7.3.6** at `84 µs` P50; host TCP RTT **`77 µs` vs `134 µs`**), **0 I/O syscalls/req**; bit-rot aborts at SQE[1] with `-74` (`-EBADMSG`) and **0 corrupt bytes sent** |
| **Zero-copy page-grant IPC & Shadow Pairs** | **Gates 18, 19 & 30 (fixed 3.8 GHz):** 64 KiB `SHARE_RO` = **`3 µs` P50 / `38 µs` P99** (`0` B copied, **5.3× faster P50** / **3.7× tighter P99** than Linux 7.3.6 `pipe()` at `16 / 140 µs`); 32 KiB `MOVE` = **`3 µs` P50 / `12 µs` P99** (**6.1× tighter P99** than Linux `12 / 73 µs`); hardware `SIGSEGV` on RO write verified; Tandem `ENCLAVE_F_SHADOW_PAIR` promotes Core 0 standby in **0 ms tick delta** |
| **Syscalls, Context Switch, SMP Scaling & Ring-3 `ext4` (F2 + Wave A)** | **Suites 4–6 (fixed 3.8 GHz, identical static `musl` binaries):** **4A `SYS_getpid`** = **`82 ns` avg** (`armedDeadlineTsc` skips redundant `wrmsr`, **4.3× faster** than Linux `351 ns`); **4B `pipe()` ping-pong** = **`1.89 µs` P50 / `2 µs` P99** (**3.1× faster** than `5.77 / 11 µs`); **4C `mmap`+fault+`munmap`** = **`611 ns` P50** (**7.4× faster** than `4,508 ns`); **5 SMP 2→4 vCPU** = **`156,168 → 231,135/s`** (**`14 µs` P50 / `33 µs` P99**, **3.7× faster** than Linux `61,837/s` & **3.9× tighter P99** via symmetric `0x21` TLB shootdowns); **6 Ring-3 `ext4`** = `5,986 µs` `4K+fsync` P50, `64.31 ms` 1 MiB write, **`0.70 ms` 1 MiB read**, `3,175 µs` `stat+unlink` P50, **`e2fsck -fn` exit 0** on all runs |
| **`LexDB` OLTP & Real Userland Apps (Wave 2)** | **Suites 7–8 (fixed 3.8 GHz):** **7 `LexDB` OLTP+Compaction** = **`36,158 QPS`** (`26 / 52 / 68 µs`, **0 I/O syscalls/q** vs. Linux `37,954 QPS`) and **`86 µs` P50** 4-page verified scan (**17% faster** than Linux `103 µs`); **8A `lexell/busybox` pipeline** = `32.23 / 32.38 ms` (vs. Linux `3.21 / 3.36 ms`); **8B Real `httpd.lxl` HTTP/1.1** = `83 / 135 µs` (**11,131 req/s**, **74% of Linux** `15,074 req/s`) |
| **Ring-3 Filesystem Server (`lexfsd`: `ext2` + crash-safe `ext4` + Clock-LRU + `SHARE_RO`)** | **Gates 10, 13, 16, 20–22, 32, 34 & 41:** `ext2` removed completely from Ring 0 (`-1,917` LOC) and replaced with non-blocking `kernel/lexfs.lxl` SHM (`SYS_LEXELL_FS_MOUNT=465`, `SYS_LEXELL_FS_POLL=466`, `SYS_LEXELL_BLK_BATCH=467`, 68 KiB pinned SHM) + Ring-3 `lexfsd` (16 MiB O(1) hashed Clock-LRU cache, `0` Ring-0 page cache lines). Gate 34 verifies `ext4` + JBD2 crash replay; **Gate 41** proves 0-miss warm cache reads (`12.1×` faster), zero-copy `SHARE_RO` `mmap` (`OP_GET_CACHE_PAGES=18`) with hardware `SIGSEGV` protection across `fork()`, `SIGKILL` crash-restart durability, `live_pages == 22`, and host `e2fsck -fn` exit 0 |
| **Dynamic N-core SMP & bare-metal plumbing** | **Gates 25 & 26:** **8-core `-smp 8`** dynamic boot arenas (12 `musl` pthreads, O(1)-bucketed lock-free futex, TLB shootdowns, `live_pages=22`); static **ACPI (`MADT`, `MCFG` PCIe ECAM, `DMAR`, `IVRS`, `FADT`)**, `IA32_PAT` WC+UC (`0x0007010600070106`), Ring-3 `/dev/fb0` WC `mmap`, **2-queue MSI-X NVMe** (`vector 0x34`, `17` IRQs across Cores 0 & 1) |
| **Intel VT-d + AMD-Vi IOMMU & LexVFIO Ring-3 drivers** | **Gate 27 (VT-d) & Gate 35 (AMD-Vi):** Hardware IOMMU blocked rogue DMA (`VT-d fault=0x200000 sid=0x0028 reason=0x05`; `AMD-Vi IO_PAGE_FAULT reason=0x02 sid=0x0030`) + Ring-3 NVMe Identify via zero-syscall `LXL_CQE_F_IRQ` + `SIGSEGV`/FLR/respawn (`gen 1→2→3`). **Gate 28:** Ring-3 Intel `e1000e` NIC (**0 NIC LOC in Ring 0**) with `SQE_F_GRANT_VFIO_DMA` + `SIGKILL`/respawn (`6` live UDP echoes, `faults=0`). **Gate 29:** Ring-3 xHCI USB 3.x (**0 USB LOC in Ring 0**) HID + BOT mass storage (`33` IRQs, `faults=0`) |
| **Pure-64-bit UEFI Appliance & Self-Healing Init** | **Gate 31:** PID 1 `lexinit` auto-respawns `SIGKILL`'d `e1000e_drv` (MSI-X steered to Core 1: `vfio_c1=10`) with real RFC 2131 DHCP (`10.0.2.15`) + concurrent `xhci_drv`. **Gate 32:** Real 82 MiB GPT UEFI disk (`lexell-os.img`) booted under **pure 64-bit OVMF UEFI** (zero BIOS, zero ISO), mounts GPT Partition 2 via Ring-3 `lexfsd` (LBA `71680`), runs DHCP + UDP + xHCI, persists `/mnt/uefi_boot_ok.txt` (`e2fsck -fn` exit 0) |
| **Unmodified Linux userland, BusyBox, `/proc` + `htop` & Tickless Idle** | **Gates 13, 22, 23 & 36–39:** Unmodified Arch Linux **`bash`**, **`python3`**, **`curl`**, **`lua`**, **`sqlite3`**; **Gates 36–37:** 100%-Lexell `busybox.lxl` vs. unmodified C BusyBox (`>200` applets, `#!/bin/sh`, `tar`/`gzip`/`awk`/`bc`/`sha256sum` on Ring-3 `ext4`, byte-for-byte identical output, `e2fsck -fn` exit 0); **Gate 38:** `/proc/{stat,meminfo,loadavg,uptime,lexkernel,self}` + native Lexell `htop --once` + `busybox ps/free/uptime`; **Gate 39:** Tickless TSC-Deadline zero-wakeup idle (`dc0=1, dc1=0` wakeups over 2 s) + `IPI_WAKE_VECTOR (0x21)` sub-500 µs cross-core wakeup & TLB shootdown |
| **Real production `httpd.lxl` + `lexdb.lxl` on Ring-3 `ext4`** | **Gate 40:** Compiled `lexell/cmd/httpd.lxl` serves static files from Ring-3 `ext4` (`/mnt/www`) over `10.0.2.15:8080` (`HTTP 200 OK`), and compiled `lexell/cmd/lexdb.lxl` (`LXL_URING=0`) serves live PostgreSQL `pgwire` v3 SQL (`CREATE TABLE`, `INSERT` 3 rows, `SELECT COUNT(*), SUM(val) -> 3, 1000`), cleanly checkpoints WAL/pages on `SIGTERM`, passes host `e2fsck -fn` exit 0 with `live_pages=58` |
| **Hardening, Capabilities, Order-9 Buddy PMM & `2 MiB` HugePages (H1A)** | **Gate 42:** Verifies `CR4.SMEP=1`, `CR4.UMIP=1`, `RDRAND=1` boot entropy seeding, `SYS_LEXELL_DROP_CAPS (468)` irreversible capability enforcement (`-EPERM`), and 16× `2 MiB` `MAP_HUGETLB` allocation/recycling (`32 MiB`) with `live_pages == 22` |
| **High-FD Scaling, `epoll` & `64 KiB` Sliding-Window TCP (H1B)** | **Gate 43:** Verifies `200` open FDs (`max_fd=203`) via lazy overflow FD frame, `150` live `epoll` watches, `24` concurrent sockets, and `256 KiB` bi-directional SHA-256 + CRC32C verified sliding-window TCP transfer in **`4 ms` (~128 MiB/s)** with `live_pages == 58` |
| **Enterprise Cloud Guest: `pvclock`, MQ Net, `virtio-rng`, `config-2` & ACPI Powerdown (C1)** | **Gate 44:** Verifies `CPUID 0x40000000` (`hv=kvm`), drift-free KVM `pvclock` (`CLOCK_MONOTONIC` + `CLOCK_REALTIME`), 2-pair multi-queue `virtio-net` (`net_mq_pairs=2`), `virtio-rng` (`virtio_rng=1`), **`6.6 ms`** zero-Python OpenStack `config-2` ISO provisioning from `/dev/vdb`, and graceful QEMU `system_powerdown` → `SIGTERM` → `lexfsd` flush → ACPI `S5` power-off (`QEMU rc=0`, `e2fsck -fn` clean) |

---

## Reproducing Locally

```bash
# 1. Verify kernel struct ABI offsets, sizes, and assembly constants (230 _Static_asserts)
python3 lexell/kernel-poc/tests/verify_abi.py

# 2. Run host-side kernel subsystem unit tests + Ring-3 lexfsd build check
python3 lexell/kernel-poc/tests/test_kernel_subsystems.py

# 3. Run all 45 live QEMU/KVM end-to-end gates (Gates 0–44)
python3 lexell/kernel-poc/tests/test_kvm_e2e.py

# 4. Run head-to-head LexKernel vs. Linux 7.3.6 KVM benchmarks (all 8 suites, fixed 3.8 GHz)
python3 lexell/kernel-poc/benchmarks/run_vs_linux.py
```
