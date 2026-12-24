# LexKernel Public Readiness & Dogfooding Plan

**Branch:** `feat/lexkernel-public-ready`  
**Worktree:** `/home/chris/Work/lexell-public-ready`  
**Date:** 2026-12-23  
**Roles:** Planner / Designer / Reviewer (Lead) · Implementation (Helium Subagent)

---

## 1. Strategic Target & Architectural Decision Record (ADR)

### 1.1 Public v0.1 Target Wedge
Ship **Headless Server (KVM / Cloud VM + narrow bare-metal HCL)** first. Keep `LexDesk` as an experimental preview so general desktop hardware expectations (Wi-Fi, Bluetooth, GPU/DRM, USB-C docks, sleep/resume) do not delay server adoption.

Primary v0.1 target environments:
1. **KVM / Cloud VMs** (QEMU, Proxmox, Hetzner Cloud, Vultr, OpenStack) via `virtio-blk`/`virtio-net`/`virtio-rng` + `config-2`/`NoCloud`.
2. **Narrow Bare-Metal Server HCL** (x86-64 UEFI + PCIe NVMe + VT-d/AMD-Vi + Ring-3 `e1000e` / `igc` 2.5GbE / `ixgbe` 10GbE).

### 1.2 ADR: Keep the Hot Linux Syscall Personality in Ring 0 (Hot/Cold Split)
**Decision:** Do **not** move the core Linux syscall personality to Ring 3. Keep the ~35–40 hot Linux syscalls and compact bounds-checked TCP/IP stack in Ring 0; push all cold/long-tail compatibility, drivers, filesystems, storage encryption/RAID, and diagnostics to Ring 3.

**Rationale (grounded in current measurements):**
- Six of eight unmodified production runtimes currently lead Linux `7.3.6` by `1.00×–1.12×` (Rust `1.00×`, PostgreSQL/Ruby `1.03×`, Python `1.05×`, Node `1.07×`, Go `1.12×`), with `.NET 10` at `1.75×` and `OpenJDK 21` at `1.43×`. PostgreSQL executes ~200k syscalls in 0.55s (~360k/sec).
- An out-of-process Ring-3 personality server (Mach/L4Linux/gVisor Sentry model) adds 2–4 privilege crossings + IPC + CR3/TLB churn per syscall (~1–3 µs vs ~100 ns), causing 15–50% regressions that would flip most runtimes slower than Linux.
- An in-process Ring-3 library OS still traps Ring 0 on x86-64 `syscall` (unless binaries are rewritten, breaking static Go/musl/JIT unmodified ELF compatibility) and weakens isolation by sharing an address space with untrusted code.
- LexKernel is already ~64K code LOC (~0.2% of Linux) written in bounds-checked Lexell, with `0` locks, `0` kernel threads, Ring-3 `LexVFIO` drivers, Ring-3 `ext4` (`lexfsd`), and `FRR` single-task fault containment.
- **Hot/Cold boundary:**
  - **Ring 0 (Hot):** `read`/`write`/`pread`/`pwrite`/`readv`/`writev`, `epoll_*`/`poll`/`select`, `pipe`, `eventfd`, `timerfd`, `futex`, `mmap`/`mprotect`/`munmap`/`brk`/`madvise`, `membarrier`, `clone`/`fork`/`execve`/`wait4`, `rt_sigaction`/`rt_sigreturn`, `seccomp`, vDSO `clock_gettime`/`getcpu`, `socket`/`connect`/`accept4`/`send*`/`recv*`, and hardened/fuzzed TCP/IP (`net.lxl`).
  - **Ring 3 (Cold & Complex):** `ext4` (`lexfsd`), future `overlayfs`/FUSE/`dm-crypt`/RAID, all PCIe NIC/USB/audio/GPU drivers (`LexVFIO`), `lexcored`, `lexauditd`, `lexpkg`, DHCP/SNTP, and an optional future cold-syscall upcall (`lexcompatd`) for niche/long-tail Linux syscalls (`ptrace`, `fanotify`, exotic `ioctl`s) so Ring 0 stays frozen near ~64K code LOC.

### 1.3 Non-Negotiable Architectural Invariants (Enforced Every Milestone)
1. **Zero `LOCK` prefixes and zero memory-operand `xchg`** in `kernel.elf` (`full` & `server`, `--emit-obj` & `--emit-c`, `kernel_v2.elf`).
2. **Zero `XMM/YMM/ZMM` instructions in Ring 0.**
3. **Single `16 KiB` stack per core, zero background kernel threads, acyclic call graph.**
4. **Disjoint per-core `FramePool` ownership** — cross-core mutations travel strictly via `SpscRing` / `CoreRpc` (park-and-yield, never spin-lock).
5. **Zero direct `.cont =` writes outside `kernel/tcb.lxl`** (`verify_abi.py` green, `CoreLocal <= 20 KiB`, Page-0 `<= 640 B`, acyclic module import DAG).
6. **Zero leaked physical frames (`live_pages == 22`) and `e2fsck -fn == 0`** across all live KVM gates.
7. **Zero regression** on the 8-runtime benchmark suite vs. Linux `7.3.6`.

---

## 2. Engineering Milestones (P0 → P3)

### Milestone 1 (P0): Syscall ABI De-Collision & Writable `MAP_SHARED` File `mmap`

#### M1A — Eliminate Linux x86-64 Syscall Number Collisions (`450–472`)
- **Problem:** Lexell-native syscalls currently occupy `450..481`, colliding with 18 Linux x86-64 syscall numbers (`450..472`: `set_mempolicy_home_node`, `cachestat`, `fchmodat2`, `map_shadow_stack`, `futex_wake`, `futex_wait`, `mseal`, `listmount`, `statmount`, etc.). Modern `glibc 2.39+`, Go, and Rust probe these expecting `-ENOSYS`; today they invoke Lexell-native handlers.
- **Design:**
  - Relocate all Lexell-native syscalls to **`1450..1481`** (`SYS_LEXELL_BASE = 1450`, preserving the exact `+1000` offset from `450..481`: e.g. `450 → 1450`, `465 → 1465`, `480 → 1480`).
  - Rationale: zero overlap with Linux x86-64 (`0..999`, safe for 100+ years) or x32 (`0x40000000`), fits cleanly in `u16`/`i32` for `seccomp-bpf` filters, and trivial to audit visually.
  - Update:
    - Kernel constants & dispatch (`sysno >= 1450`) in `kernel/syscall.lxl`, `kernel/lexring.lxl`, `kernel/lexfs.lxl`, `kernel/vfio.lxl`, `kernel/virt_mod.lxl`, `kernel/sched.lxl`, `kernel/syscall_net.lxl`.
    - Native SDK `lexell/lib/lexkernel.lxl` and its tests (`lexell/tests/lexkernel_sdk_test.lxl`).
    - All userspace callers in `lexell/kernel-poc/userspace/`, `lexell/kernel-poc/user/`, `lexell/kernel-poc/tests/`, `lexell/cmd/` (`lexrun.lxl`, `lexctl.lxl`, etc.), and `lexui/` if any.
    - Generator `lexell/kernel-poc/tools/gen_syscall_compat.py` and regenerate `lexell/docs/lexkernel/syscall-compatibility.md` (must report **`0` Linux numbers shadowed**).
  - **Verification:**
    - `python3 lexell/kernel-poc/tools/gen_syscall_compat.py --check` shows `0` collisions.
    - Live KVM test verifying Linux syscalls `450`, `451`, `452`, `462` (`mseal`), `465` return `-ENOSYS` while `1450..1481` work identically.
    - `verify_abi.py`, `test_kernel_subsystems.py`, `test_kvm_e2e.py`, `test_browser_sandbox.py`, `lexkernel_sdk_test.lxl` all pass.

#### M1B — Writable `MAP_SHARED` File `mmap` Writeback & Real `SYS_MSYNC`
- **Problem:** `SYS_MSYNC` in `kernel/syscall.lxl` currently returns `0` without writing dirty pages back to `lexfsd`, and writable `MAP_SHARED` mappings of `FD_LEXFS_FILE` never persist modifications back to `ext4`. This silently loses writes in SQLite WAL (`-shm`), LMDB, BoltDB/bbolt, and RocksDB mmap mode.
- **Design:**
  - Add a compact fixed-size per-process tracking array (`MAX_SHARED_FILE_MAPS = 16`) in `CoreColdState` (keeping hot `CoreLocal` unchanged!) indexed by TCB slot (or per-core table of active `SharedFileMap` records `{ active, mmSlot, cr3, vaddr, length, fileOffset, ino, lid, ownerCore, ownerSlot }`).
  - When `mmap(PROT_WRITE | MAP_SHARED)` maps an `FD_LEXFS_FILE` (up to `MAX_SHARED_FILE_MMAP_BYTES`, e.g. `16 MiB`, writable FD required — return `-EACCES` on `O_RDONLY` FD!):
    - Load the file's pages into writable mapped frames (`PTE_WRITABLE | PTE_SHARED`, clear `PTE_DIRTY` initially so only actually written pages flush!).
    - Register a `SharedFileMap` record for `(mmIdx, baseVa, alignedLen, fileOffset, ino, ...)`.
    - If a second mapping in the same process/fork or `msync`/`munmap`/process-exit occurs, flush dirty pages (`(pte & PTE_DIRTY) != 0`) back to `lexfsd` via `OP_WRITE` (using a clean park-and-yield continuation `WaitMsyncWrite` routed through `setCont`/`parkTask`/`wakeTask`!) and clear `PTE_DIRTY` + `invlpg`.
    - Also invalidate any stale `LexFsDataCache` entries for the flushed inode/pages so subsequent `read()`/`mmap()` immediately sees the written bytes!
    - If a workload requests an unsupported case (e.g. >16 concurrent writable shared file maps on a core, or remote-owner writeback outside supported bounds), return `-EOPNOTSUPP` / `-ENOMEM` explicitly rather than silently dropping writes.
  - **Verification:**
    - New live KVM gate (`test_mmap_shared_writeback` in `test_kvm_e2e.py` or dedicated `test_public_readiness.py`):
      1. `mmap(PROT_READ|PROT_WRITE, MAP_SHARED)` on `ext4` file → modify bytes → `msync(MS_SYNC)` → verify `read()` and fresh reopen after `munmap` see modified bytes.
      2. Modify bytes → `munmap` (without explicit `msync`) → verify persisted on disk after reboot + `e2fsck -fn == 0`.
      3. Modify bytes → `exit` → verify persisted on disk.
      4. Reject `mmap(PROT_WRITE, MAP_SHARED)` on `O_RDONLY` FD with `-EACCES`.
      5. `live_pages == 22` (`0` leaked frames).

---

### Milestone 2 (P0): Memory Reclaim, Deterministic OOM & Power-Loss Durability

#### M2A — Clean Page-Cache Eviction (`lexfsd` LRU + Kernel `LexFsDataCache` Shrinker)
- **Problem:** Unbounded file reads/writes exhaust RAM over multi-day uptime because `lexfsd` cache entries stay pinned/unreclaimed and `LexFsDataCache` pages are never returned to `FramePool` under low memory.
- **Design:**
  - **`lexfsd.c`:** Track LRU clock/recency on unpinned clean page-cache blocks; evict oldest unpinned clean blocks when cache usage hits the configured soft ceiling (or on a new `OP_SHRINK_CACHE` hint).
  - **Kernel `lexfs.lxl` / `pmm.lxl`:** Add a lock-free single-core `shrinkDataCache(core, pm, targetPages)` pass that evicts clean, unmapped (`refcount == 0` / not pinned in any user PTE) `LexFsDataCache` frames back to Core 0's `FramePool` when free pages drop below a low-memory watermark (`< 5%` or `< 256` pages). Preserve seqlock (`seqBegin`/`seqEnd`) protocol and `0` locks.
- **Verification:** Live KVM low-RAM gate (`-m 256M`) reading/writing `> 128 MiB` of unique files in a loop without hitting `-ENOMEM`, exiting with `live_pages == 22` and `e2fsck -fn == 0`.

#### M2B — Deterministic Per-Core OOM Protection
- **Problem:** Under true memory exhaustion (e.g., runaway allocation), tasks either stall or fail unpredictably without protecting PID 1 (`lexinit`), `lexfsd`, and system daemons.
- **Design:**
  - Add a `TASK_F_OOM_PROTECT` flag set automatically on PID 1 (`lexinit`), `lexfsd`, and `QOS_SYS_CRITICAL` services.
  - When a user demand-fault or `mmap`/`brk` fails allocation even after `shrinkDataCache`, run `oomSelectVictim(core)`: pick the non-protected task on this core with lowest WLM priority (`QOS_BATCH_BG` first, then `QOS_INTERACTIVE`), breaking ties by highest `mm.memUsedPages`.
  - Deliver immediate fatal `SIGKILL` to the victim (reclaiming all its pages via standard teardown) and record a structured `FFDC_REASON_OOM` entry in `/proc/ffdc`. If no non-protected victim exists, return `-ENOMEM` cleanly (never panic Ring 0).
- **Verification:** Live KVM gate launching a `QOS_BATCH_BG` memory hog alongside a protected service; verifies the hog is OOM-killed cleanly, `/proc/ffdc` logs the OOM event, the protected service stays alive and serves requests, and `live_pages == 22`.

#### M2C — Hard Power-Loss Durability Gate (`tests/test_power_loss_durability.py`)
- **Problem:** Existing gates verify `e2fsck -fn == 0` after clean ACPI shutdown or `lexfsd` `SIGKILL`, not abrupt host/VM power loss mid-write.
- **Design:**
  - Build a dedicated live KVM test (`tests/test_power_loss_durability.py`) that boots a LexKernel VM with an `ext4` disk, writes a sequence of `fsync`-committed records alongside un-flushed churn writes, abruptly `SIGKILL`s the QEMU process mid-write (3+ randomized rounds), reboots the same disk image, and asserts:
    1. `e2fsck -fn` exits `0` after JBD2 journal replay.
    2. Every `fsync`-acknowledged record prior to the kill is intact and byte-exact (zero corruption, zero torn commits).
    3. Fix any `VIRTIO_BLK_F_FLUSH` / JBD2 barrier ordering gaps exposed by this test.

---

### Milestone 3 (P1): Public-Internet Hardening, Packet Fuzzing & Signed Packages

#### M3A — Host-Side WAN Packet-Parser Fuzzer (`tests/test_net_packet_fuzz.py`)
- **Problem:** `kernel/net.lxl` (7.5K LOC) parses untrusted Ethernet, ARP, IPv4, IPv6, NDP, ICMP/ICMPv6, UDP, and TCP (options, SACK, PAWS, SYN cookies, OOO) frames directly in Ring 0.
- **Design:**
  - Add a deterministic + randomized mutation fuzz harness compiled natively with `lxlc` (with bounds checks & overflow checks active) that feeds **50,000+ adversarial frames** (truncated headers, bad IHL/ext-header loops, overlapping fragments, bogus TCP option lengths `len=0`/`len=255`, malformed SACK blocks, invalid NDP/RA/NS packets, SYN-cookie storms, zero-length/oversized payloads) directly into `net.lxl` parsing/ingress functions using a mock `PhysMapper`/`CoreNet`.
  - Fix every panic, OOB slice, infinite loop, or integer wrap surfaced by the fuzzer.

#### M3B — `lexpkg` Cryptographic Package Signing (`lexell/cmd/lexpkg.lxl`)
- **Problem:** `lexpkg` currently validates `sha256`/`sha384` hashes but does not enforce cryptographic signatures (`LEXDESK.md` open item).
- **Design:**
  - Use existing pure-Lexell `crypto_ed25519` + `crypto_pq_mldsa` (`ML-DSA-87`) modules to add:
    - `lexpkg keygen --out <prefix>` (generates hybrid signing keypair).
    - `lexpkg sign <bundle-dir> --key <privkey>` (writes `manifest.sig` covering canonical manifest bytes with hybrid `Ed25519 + ML-DSA-87`).
    - `lexpkg install [--pubkey <pubkey>] [--require-signed] <bundle-dir>` (verifies hybrid signature before unpacking/installing; rejects tampered manifests, tampered payloads, or missing signatures when `--require-signed` is set).
  - Extend `lexell/cmd/lexpkg_gate.py` to test sign/verify/tamper-reject/missing-sig-reject end-to-end.

#### M3C — CPU Hardening Audit & Public Security/Limits Documentation
- Audit `CR4.SMEP`, `CR4.SMAP` (verify whether `SMAP` + `stac`/`clac` in `uaccess.lxl` is enabled or document roadmap), `CR4.UMIP`, and `uaccess.lxl` user-pointer canonical/range checks.
- Publish `lexell/docs/lexkernel/security-and-limits.md` stating:
  - Threat model (single-tenant / trusted multi-team enclaves vs hostile multi-tenant VMs; Spectre/MDS/KPTI stance).
  - Honest "Supported vs Unsupported" Linux compatibility summary (x86-64 only, `LexCAS` vs Linux namespaces/Docker, `LexRing` vs `io_uring`, supported cloud/bare-metal hardware).

---

### Milestone 4 (P2/P3): Operability, Diagnostics, Lock-Free Balancing, Cloud Image & CI

#### Progress & Remaining Items (2026-12-23)

| Milestone | Scope | Status |
|---|---|---|
| **M1A** | Syscall ABI de-collision (`1450..1481`, `0` shadowed Linux numbers) | **Implemented & Verified** |
| **M1B** | Writable `MAP_SHARED` file `mmap` writeback & real `SYS_MSYNC` | **Implemented & Verified** |
| **M2A** | Clean page-cache eviction (`lexfsd` LRU + kernel `LexFsDataCache` shrinker) | **Implemented & Verified** |
| **M2B** | Deterministic per-core OOM protection (`TASK_F_OOM_PROTECT` + `FFDC_REASON_OOM`) | **Implemented & Verified** |
| **M2C** | Hard power-loss durability gate (`tests/test_power_loss_durability.py`) | **Implemented & Verified** |
| **M3A** | Host-side WAN packet-parser fuzzer (`tests/test_net_packet_fuzz.py`) | **Implemented & Verified** |
| **M3B** | `lexpkg` hybrid `Ed25519 + ML-DSA-87` cryptographic package signing | **Implemented & Verified** |
| **M3C** | CPU hardening audit & `security-and-limits.md` publication | **Implemented & Verified** |
| **M4A** | `lexdiag` pure-Lexell support-bundle CLI (`lexell/cmd/lexdiag.lxl`) | **Implemented & Verified** |
| **M4B** | `lexkernel-run` 1-command runner + `build_server_qcow2.sh` cloud image builder | **Implemented & Verified** |
| **M4C** | GitHub Actions `lexkernel-ci` non-KVM verification job (`.github/workflows/ci.yml`) | **Implemented & Verified** |
| **M5A** | User `%gs` TLS (`ARCH_SET_GS`/`ARCH_GET_GS`, Gate 40 green) | **Implemented & Verified** |
| **M5B** | Ordered-data NVMe flush barrier in `lexfsd` | **Implemented & Verified** |
| **M6** | Ring-3 DHCPv4/SNTP `lexnetcfg`, `SIOCGIFADDR`/`HWADDR` & live SLIRP KVM gate | **Implemented & Verified** |
| **M7** | Structured user crash capture (`/proc/crash` + 8-frame RBP unwinder), Ring-3 `lexcored` ELF64 `ET_CORE` generator & `lexdiag` integration | **Implemented & Verified** |
| **M8A** | Hybrid-PQC remote admin (`lexremote`) & first-boot GPT+ext4 auto-expander (`lexgrowfs`) | **Implemented & Verified** |
| **M8B** | Lock-free push-on-overload idle-core thread migration (`OP_THREAD_MOVED`, `SpawnThreadHandoff` + FPU/TLS/`%gs`/`robustList`/`sigPending` state, `thread_migrations` in `/proc/lexkernel`, `test_idle_migration.py`) | **Implemented & Verified** |

**Remaining pre-GA / dogfood items:**
- Production SLAAC/IPv6 + continuous SNTP daemon loop
- Stages 1–4 Dogfooding execution (14-day KVM VPS, 72h self-hosted `lxlc` CI loop, 3-node bare-metal mini-PC rack, external beta)

#### M4A — Production Networking & Diagnostics (`lexinit`, DHCP/SNTP, `lexdiag`, Core Dumps)
- Wire production **DHCPv4** + `/etc/resolv.conf` generation + periodic **SNTP** wall-clock discipline into `lexinit`/Ring-3 net daemon (no manual static IP required on KVM/cloud VPSes).
- Add **`lexdiag`** utility collecting `/proc/ffdc`, `/proc/lexkernel`, `/proc/cores`, `/run/lexinit/status`, and recent logs into a single support bundle for user bug reports.
- Add minimal Ring-3 **ELF64 core dump** / crash backtrace writer (`lexcored` / enhanced `/proc/ffdc` user register + stack dump) so users can diagnose crashes in unmodified Linux binaries.
- Add first-boot `LexOSRoot` partition/ext4 auto-expand support for cloud disk images.

#### M4B — Lock-Free Idle-Core Thread Migration
- Add low-frequency, strictly lock-free SPSC task migration: when a core has been idle for `>= N` ticks and observes a peer core with `eevdfReadyCount > 1` (via lightweight summary bits), send a single SPSC pull/push handoff request so uneven CPU bursts spread across idle cores with **0 locks** and **0 hot-path overhead**.
- Verify with a live multi-core bursty-thread KVM gate (`test_idle_migration`) showing uneven threads spawned on one core spread cleanly across idle cores while keeping `live_pages == 22`.

#### M4C — CI Integration, Repeatable Server `.qcow2` & 1-Command Runner
- Add a **`lexkernel-ci`** job to `.github/workflows/ci.yml` running fast, non-KVM gates on every push/PR:
  1. `verify_abi.py` (ABI assertions + import DAG + `0` direct `.cont =`)
  2. `gen_syscall_compat.py --check` (`0` shadowed Linux syscalls)
  3. Kernel `--profile full` & `--profile server` builds + zero-`LOCK` / zero-mem-`xchg` / zero-SIMD disassembly audit
  4. `test_kernel_subsystems.py` + `test_net_packet_fuzz.py`
  5. `lexpkg_gate.py` + `crypto_pq_mldsa_test.lxl` + `lexkernel_sdk_test.lxl`
- Add `scripts/build_server_qcow2.sh` (repeatable headless cloud image with `config-2`/`NoCloud` support) and `scripts/lexkernel-run` (1-command local QEMU/KVM runner: `./lexkernel-run --port 8080 ./my-linux-binary`).

---

## 3. Four-Stage Dogfooding Playbook (Before Public Launch)

| Stage | Workload & Environment | Duration | Exit Criteria (Must Hold Before Next Stage) |
|---|---|---|---|
| **Stage 1: Internet-Facing Single VM** | Host `lexmail` (Go + TLS + persistent store) or `lexell-site` + PostgreSQL on a real KVM VPS (Hetzner/Vultr/Proxmox) behind public traffic | **14 days** continuous | Zero crashes/panics; flat `live_pages` & slab occupancy (no leaks); **14/14 daily live kernel hot-swaps** with `0` dropped connections; clean ACME/SNTP clock stability |
| **Stage 2: Self-Hosted Build/CI Runner** | Run `lxlc` self-builds, `lexdb` stress tests, and `git` clone/build loops inside `-smp 8` LexKernel VM | **72 hours** continuous | Zero slab/FD/page leaks across >1M `fork`/`execve` cycles; clean cache eviction under disk churn; balanced multi-core utilization |
| **Stage 3: 3-Node Bare-Metal Mini-PC Lab** | 3× x86-64 mini-PCs (M.2 NVMe + Intel `igc` 2.5GbE + switch + USB-UART) running `LexPlex` + Postgres/`lexmail` | **7 days** + chaos drills | Boot cleanly on real UEFI/BIOS (`RMRR`/`IVMD`, secondary PCIe buses); survive **physical power-cord pull** (`e2fsck=0`, `0` lost committed txns) & **physical Ethernet pull** (`< 10 ms` failover); live signed canary OS rollout |
| **Stage 4: Controlled External Beta** | 5–10 external systems engineers running *their* Go/Rust/Node/Python/Postgres/.NET app via `lexos-server.qcow2` + `lexkernel-run` | **14 days** | Every tester boots and runs their app in `< 10 min` using docs only; every filed bug/FFDC bundle resolved; 8/8 runtime benchmarks remain faster than Linux `7.3.6` |

---

## 4. Execution & Review Protocol

For each milestone:
1. **Design (Lead):** Produce an exact specification covering affected files, data structures, ABI/invariant constraints, and acceptance tests.
2. **Implement (Helium Subagent):** Execute code + test changes in `/home/chris/Work/lexell-public-ready`, run local checks, and report exact diffs + test outputs.
3. **Review & Verify (Lead):** Audit every diff line against the 7 non-negotiable invariants (`0 LOCK`, `0 mem-xchg`, `0 Ring-0 SIMD`, `0 direct .cont =`, `verify_abi.py`, `live_pages == 22`, `e2fsck == 0`), run verification gates independently, and commit clean milestone commits to `feat/lexkernel-public-ready`.
