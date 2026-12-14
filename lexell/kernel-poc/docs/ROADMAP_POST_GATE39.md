# LexKernel Master Roadmap (Post-Gate-39)

**Agreed Ring-0 Guardrails (User-Approved):**
- **Ring-0 LOC Ceiling:** **`< 30,000` LOC** (`< 27,500` core OS + `< 2,500` `LexLPAR` hypervisor), paired with a **strict Ring-0 Privilege Rule**:
  - *Allowed in Ring 0:* hardware-privileged mechanisms only (MMU/EPT/NPT, IOMMU VT-d/AMD-Vi, APIC/MSI-X/TSC/HWP/pvclock, `VMX`/`SVM`, minimal Tier-1 VirtIO/NVMe rings, single-stack scheduler, POSIX syscall bridges).
  - *Permanently Ring 3:* vendor NIC/USB/GPU drivers, on-disk filesystems (`ext2`/`ext4`), page caches, ACPI AML, `cloud-init`, VM device models. *(Optional future LOC valve: moving `net.lxl`+`syscall_net.lxl` `~3,078` LOC to Ring-3 `lexnetd`.)*
- **Non-Negotiable Binary Invariants (Checked Every Gate):** `0` `LOCK` instructions, `0` kernel `XMM/YMM/ZMM`, `0` raw function pointers in state structs, static acyclic `< 12 KiB` stack proof (post-`-O`), `0` leaked physical frames, fixed **3.8 GHz (`LXL_BOOST=off`)** KVM benchmarks.

---

## Completed Milestones (on `main` through `6cd5bbb0`, Gates 0–39)
- **F1 (`dc403d07`, Gate 34):** Deleted Ring-0 `ext2.lxl` (`-1,917` LOC), added non-blocking `kernel/lexfs.lxl` + static Ring-3 `lexfsd` (`ext2` + crash-safe `ext4` extents/`metadata_csum`/JBD2 replay, `e2fsck -fn` exit 0).
- **P4A/P4B (`f228c690` / `51c52362`):** Crushed `suite3_chain` P99 (`695 -> 106 µs`), tuned `suite1_wlm` & `suite2_ipc` (`2/3 µs` 64 KiB zero-copy), split `sched.lxl` into 4 modules, added Wave 1 Linux benchmarks (Suites 4–6).
- **D5 (`786ffd9c`, Gate 35):** AMD-Vi (`IVRS`) IOMMU backend in `kernel/iommu.lxl` live-verified on QEMU `-device amd-iommu,dma-remap=on`.
- **U1 (`a251cabc`, Gates 36–37):** Symlinks, `signalfd4`, shebang `execve`, BusyBox POSIX ABI; live `lexell/busybox` (334 applets) & unmodified C BusyBox (410 applets) on Ring-3 `ext4` with byte-for-byte matching output.
- **G1 (`12216bf6`, Gate 38):** Full Linux `/proc` tree (`/proc/stat`, `meminfo`, `loadavg`, `uptime`, `lexkernel`, `/proc/<pid>/*`) + native Lexell `htop --once` + BusyBox `ps`/`free`/`uptime`.
- **PM1 (`6cd5bbb0`, Gate 39):** Tickless `IA32_TSC_DEADLINE`, `IPI_WAKE_VECTOR (0x21)`, adaptive `MWAIT`, `Intel HWP`/`AMD CPPC`, static `FADT`/`_S5_` reboot/power-off (`dc0=1, dc1=0` wakeups over 2.0 s; Suite 5 boosted 8.9×).

---

## Queued Milestones (Exact Execution Order)

1. **Milestone A1 *(in flight)* — Real `LexDB` + `httpd` (Gate 40) & Wave 2 Benchmarks (Suites 7–8):**
   - Live `lexell/cmd/lexdb.lxl` (`pgwire` SQL on Ring-3 `ext4`) + `lexell/cmd/httpd.lxl`.
   - Suite 7 (`LexDB` `lexring` CRC32C OLTP + compaction) & Suite 8 (`lexell/busybox` pipeline + `httpd` HTTP/1.1) vs. Linux 7.3.6 at fixed 3.8 GHz + refreshed charts & docs.
2. **Milestone F2 + Wave A — Suite 5 IPI TLB Fix + Ring-3 `lexfsd` Clock-LRU Cache & `SHARE_RO` `mmap` (Gate 41):**
   - Full spec: [RING3_FS_CACHE.md](RING3_FS_CACHE.md) & [PRODUCTION_HARDENING_AND_GUI.md](PRODUCTION_HARDENING_AND_GUI.md) (Wave A).
   - Unconditional Vector `0x21` TLB shootdown + Ring-3 `drainUrgentSpsc` + symmetric any-core shootdown (`suite5_smp_scaling` `> 120K iter/s`, `< 25 µs` P99).
   - `lexfsd` 32 MiB O(1) hashed Clock-LRU cache + batched `lexring` DMA + pipelined JBD2 + `SHARE_RO` `mmap` + `/proc/meminfo` `Cached:` (`suite6_ext4` 1 MiB write `< 25 ms`, warm read `< 2 ms`, 0-IOPS warm cache proof).
3. **Milestone H1 (Wave B) — Production Hardening (Gate 42):**
   - Full spec: [PRODUCTION_HARDENING_AND_GUI.md](PRODUCTION_HARDENING_AND_GUI.md) (Wave B).
   - `CR4.SMEP` + `CR4.UMIP`, `RDRAND`/`RDSEED` entropy, 64-bit `Tcb.caps` + `SYS_LEXELL_DROP_CAPS`.
   - Order-9 Buddy PMM (`4 KiB..2 MiB`, dynamic COW refcounts), `2 MiB` `PTE_HUGE`, `CR4.PCID` + `PTE_GLOBAL`.
   - `256` FDs/process, `256` `epoll` watches, `64 KiB` sliding-window TCP (`64` sockets).
4. **Milestone C1 (Phase 1 Virtualization) — Enterprise Cloud Guest Readiness (Gate 43):**
   - Full spec: [VIRTUALIZATION_AND_LPAR.md](VIRTUALIZATION_AND_LPAR.md) (Phase 1).
   - `CPUID 0x40000000` + KVM `pvclock`, multi-queue `virtio-net` (`VIRTIO_NET_F_MQ`), `virtio-rng`, ACPI power-button SCI clean shutdown, and zero-Python OpenStack `config-2` provisioning in `lexinit`.
5. **Milestone G2 (Wave C) — `/dev/ptmx` PTYs & Native `LexUI` Graphical Task Manager on `/dev/fb0` (Gate 44):**
   - Full spec: [PRODUCTION_HARDENING_AND_GUI.md](PRODUCTION_HARDENING_AND_GUI.md) (Wave C).
   - `/dev/ptmx` + `/dev/pts/N` (`TIOCGWINSZ`/`SIGWINCH`, `Ctrl+C`), plus double-buffered Ring-3 `LexUI` Graphical Task Manager on `/dev/fb0` with live per-core bars, `0` kernel threads, `0` idle wakeups/s, WLM headroom, driver health, and embedded shell pane.
6. **Milestone V1 (Phase 2 Virtualization, Post-G2) — `LexLPAR` Mainframe `PR/SM` Host & `HiperSockets` (Gate 45):**
   - Full spec: [VIRTUALIZATION_AND_LPAR.md](VIRTUALIZATION_AND_LPAR.md) (Phase 2).
   - `Intel VMX`/`AMD SVM` + `EPT`/`NPT` + `HiperSockets` (`virtio` over `SpscRing` + `SHARE_RO`) + `Intel CAT`/`AMD PQoS` + Ring-3 `lexvmm`.
