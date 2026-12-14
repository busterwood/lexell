# LexKernel Production Hardening & Native `LexUI` Graphical Task Manager Spec

**Context:** Post-Gate-39 bottlenecks, PoC ceiling removal, and native `/dev/fb0` graphical Task Manager (`TASKMAN`).

---

## Wave A: Suite 5 & Suite 6 Bottleneck Fixes (Combined with Milestone F2)
1. **Fix 1A — Eliminate 1 ms Quantum Stall in `performTlbShootdown` (`kernel/proc.lxl`):**
   - Unconditionally fire `arch.sendX2ApicIpi(core.apicIds[c], IPI_WAKE_VECTOR)` (`0x21`) on `OP_TLB_SHOOTDOWN` even when `coreSleeping[c] == 0` (peer executing in Ring 3!).
   - Extend `isr_ipi_wake` (`0x21`) when interrupting Ring 3 (or idle Ring 0) to call `drainUrgentSpsc(core)` (`invlpg` + `OP_TLB_ACK`) before `iretq`.
   - Remove the `core.coreId != 0` guard for symmetric any-core shootdowns, calling `drainUrgentSpsc(core)` inside the ACK spin loop to prevent A↔B livelock.
   - **Target (`suite5_smp_scaling`, `smp4`):** `> 120,000 iter/s` and `< 25 µs` P99 (beating Linux 7.3.6 `61,761 iter/s`).
2. **Fix 1B — Upgrade `lexfsd` to Batched `lexring` DMA + 32 MiB O(1) Hashed Clock-LRU:**
   - See [RING3_FS_CACHE.md](RING3_FS_CACHE.md); pipelined JBD2 commit reduces `suite6_ext4` 1 MiB write from `518 ms` to `< 25 ms` and warm read to `< 2 ms`.

---

## Wave B: Removing PoC Ceilings (Milestone H1)
1. **Task 2A — Exploit Mitigations, Hardware Entropy & 64-Bit `Tcb.caps`:**
   - Enable `CR4.SMEP` (bit 20) and `CR4.UMIP` (bit 11) on BSP + APs when CPUID advertises them.
   - Mix `RDRAND`/`RDSEED` + `rdtsc()` into `SYS_GETRANDOM`, `/dev/urandom`, `AT_RANDOM`, and TCP ISNs.
   - Add `Tcb.caps: u64` (`CAP_SYS_HOTSWAP`, `CAP_HW_VFIO`, `CAP_SYS_MOUNT`, `CAP_NET_PRIV`, `CAP_WLM_ADMIN`) + irrevocable `SYS_LEXELL_DROP_CAPS` / `prctl` drop before running untrusted tenants.
2. **Task 2B — Per-Core Order-9 Buddy PMM, `2 MiB` HugePages & `CR4.PCID`:**
   - Replace order-0 `freeHead` in `pmm.lxl` with inline `freeHeads: [10]u64` (`4 KiB..2 MiB`) and dynamically size COW refcounts from `BootInfo` (removing the 256 MiB per-core ceiling).
   - Add `mapUserHugePage2M` (`PTE_HUGE`) in `vm.lxl` for `USER_ARENA_VADDR` (`lexring` 2 MiB arena) and `MAP_HUGETLB`.
   - Mark Ring-0 kernel mappings `PTE_GLOBAL` (`CR4.PGE`) and enable `CR4.PCID` (`pcid 1..64` + `NOFLUSH` bit 63 on `writeCr3`).
3. **Task 2C — Boot-Sized Dynamic Tables:**
   - Scale per-process FDs from `32` to `256` (inline 32 + overflow frame for >32), `MAX_EPOLL_WATCHES` from `16` to `256`, and boot-carved `Tcb`/epoll arrays from each core's `FramePool`.
4. **Task 2E — Sliding-Window TCP (`64 KiB` buffers, `64` sockets):**
   - Back socket buffers via `FramePool` (`64 KiB`), raise `MAX_SOCKETS` to `64`, and transmit multiple in-flight TCP segments up to `min(peerWindow, 32 KiB)` with cumulative ACK advancement (`sndUna..sndNxt`).

---

## Wave C: PTYs & Native `LexUI` Graphical Task Manager on `/dev/fb0` (Milestone G2)
1. **Task 2D — Pseudo-Terminals (`/dev/ptmx` & `/dev/pts/N`):**
   - `FD_PTY_MASTER` / `FD_PTY_SLAVE` (16 pairs/core), `TIOCGPTN`, `TIOCSPTLCK`, `TIOCGWINSZ`/`TIOCSWINSZ` delivering `SIGWINCH`, canonical/raw termios, `Ctrl+C` (`SIGINT`) / `Ctrl+D` (`EOF`).
2. **Native `LexUI` Graphical Task Manager (`user/lextaskman.lxl`):**
   - Double-buffered Ring-3 renderer (AVX2 enabled in Ring 3) bursting dirty rows into WC-mapped `/dev/fb0` (`1280×800×32` UEFI GOP) at 30–60 Hz, driven by PS/2 + xHCI HID input.
   - Displays live per-core CPU bars, `Kernel Threads: 0`, `Idle Wakeups/s: 0`, WLM enclave queue depths & 8 reserved DMA slots, `LexVFIO`/`lexfsd` health & cache hit rate (with live `SIGKILL` self-heal demo!), process table, and embedded `/dev/ptmx` shell pane.
   - Automated framebuffer verification gate proving non-blank rendered UI glyphs in `/dev/fb0`, `< 8 ms` frame render time, and zero Ring-0 SIMD/LOCK regressions.
