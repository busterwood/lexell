# Verification & Live KVM Gate Matrix (incl. Gate NUMA, Gate SMP72, Gate RESMGR & LexDesk)

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md) · [LexDesk Overview](../../../LEXDESK.md)*

Every commit compiles `LexKernel` and `LexPlex` natively with `lxlc` (**zero `gcc`** in the kernel build) and runs **67+ live QEMU/KVM virtual-machine gates** (including `Gate NUMA`, `Gate SMP72`, `Gate RESMGR`, 4-core KVM syscall fuzzer / SIGKILL race torture / Chaos Agent, `test_usb_boot.py`, `LexDesk`, `LexWatch`, and `lexinit` supervision gates), **`718` ABI static assertions** + acyclic 55-module import DAG + Page-0 `< 1024 B` + `0` direct `.cont =` structural gates (`verify_abi.py`), **20 official NIST ACVP FIPS 204 `ML-DSA` KAT vectors**, and **`1,000` randomized Raft crash/partition fuzz runs**.

---

## 1. Hard Binary & Compile-Time Invariants (Checked Every Build)

| Invariant | Verified Value | How It Is Enforced |
|---|---|---|
| **Ring-0 Kernel Size** | **`74,860` code LOC** (`80,263` total lines `--profile full`; **`73,149` code LOC** / `78,341` lines headless `--profile server`; `.text` `2,615,426 B` full / `2,563,259 B` server) | `55` modules strictly acyclic DAG (`50` in `--profile server`, `tcb.lxl` fan-in `<= 10`); includes **`211` supported Linux x86-64 syscalls** + `28` Lexell-native syscalls (`1450–1485`), dual-stack IPv6 + WAN TCP CUBIC/SACK/PAWS + `AF_NETLINK` + `SOCK_RAW` + ext4 `AF_UNIX`, `19.8 KiB` hot `CoreLocal` + `29.3 KiB` `CoreColdState`, Ring-0 **LexWatch** split SMF telemetry rings + `NetWatchSlab` (`+40.9 KiB` `.text`), **Elastic Service Core + SMT/L2/CCD/Hybrid topology**, hysteresis-triggered lock-free socket migration (`OP_SOCK_MIGRATE`), microsecond `TSC_DEADLINE` sub-ms `nanosleep`/`futex`, 1-way pipelined SPSC FD teardown, 64-byte `WaitTracker` O(1) wakeups (`0` direct `.cont =` outside `tcb.lxl`), 64-byte `AddressSpace`, unified `FD_SYNTH` & 2-tier FD table, 8-byte `WaitHead` unified O(1) push readiness, unified `CoreRpc` (`OP_RPC_ACK` + `48 B` `RpcAckCmd`) + Wait-Key `lxl_replay_syscall` (`SyscallCont` `36 → 19`), 1-message `OP_SPAWN_THREAD` handoff, 2-bit `KernelMsg.flags` + in-place `onIpiWakeFromUser`, `MAX_CORES = 255` NUMA SPSC mesh, per-core lock-free EEVDF + IPC weight donation, Ring-3 AVX-512 (`XCR0=0xE7`) + `xsaveopt64`, Ring-3 ELF64 vDSO (`clock_gettime` + `rdtscp` `getcpu`), 16,384-slot HHDM `LexFsDataCache` + `CoreLexFsCache` + 4-slot `execDirCache` + demand `PTE_FILE_RO`, transparent `2 MiB` demand huge pages (`mmap`/`MAP_SHARED`/`brk`) + active-CR3 `invlpg` shootdowns, zero-bounce loopback TCP, multi-slot 2 MiB DMA + `VIRTIO_BLK_F_FLUSH` + park-and-yield `sysBlkBatch`, Generic Ring-3 Resource Manager, `LexVFIO`, `LexWire`, and modular `virt_mod.lxl`/`desktop_mod.lxl` (`0` excluded virt/desktop functions in `--profile server`) |
| **Atomic CPU Locks in `kernel.elf`** | **`0` `LOCK`, `0` mem-`xchg`** | Hardened `objdump` verifier rejects `LOCK` and AT&T/Intel memory-operand `xchg` across `--emit-obj`, `--emit-c`, `--profile server`, and `kernel_v2.elf` |
| **Ring-0 SIMD / FPU Clobber** | **`0` `XMM/YMM/ZMM` instructions** | Pure-GPR `--kernel` codegen (`1024B XSAVE64`/`XRSTOR64` + AVX2 `ucontext_t` `_xstate` strictly for Ring-3 tasks) |
| **Kernel Call-Graph & Stack Depth** | **Acyclic, `< 12 KiB` worst-case** | Compiler static call-graph proof against the single `16 KiB` core stack |
| **`CoreLocal` Hot-Swap ABI** | **`20,296 B <= 20 KiB`** (`CORE_SCHEMA_V3`, Page-0 `CL_* <= 633 B`) | `0` raw function pointers; `718` `_Static_assert`s (`verify_abi.py`): `CoreColdState = 29,968 <= 32,768 B`, `NetWatchSlab = 31,872 B`, `WaitTracker = 64 B`, `AddressSpace = 64 B`, `WaitHead = 8 B`, `WatchExtra = 16 B`, `RpcAckCmd = 48 B`, `CoreLexFsCache = 320 B`, `Tcb = 2,048 B`, `TcpSocket = 128 B`, `EevdfEnt = 32 B`, `LexFsShmHdr = 640 B`, `CorePeerTable = 24,576 <= 24,576 B`, `BootInfo = 496 <= 512 B` |
| **Physical Memory & Disk Integrity** | **`0` leaked frames, `e2fsck -fn = 0`** | Checked across every single-VM, multi-VM, language, USB, LexDesk, fuzzer/chaos, and `SIGKILL` recovery gate |

---

## 2. Highlight Gates Across LexKernel & LexPlex

| Gate(s) | Subsystem | Live KVM Proof & Measured Result |
|---|---|---|
| **15, 33 & `lexinit`** | Fault Isolation & Ring-3 Supervision | Ring-0 bounds/panic traps write `/proc/ffdc` and kill **only 1 task** (`0` leaked frames); mid-commit traps fence core (`[FFDC TAINTED]`); `test_lexdesk_lexinit.py` verifies `watchdog_ms` (`SIGTERM → SIGKILL → respawn`), `max_restarts`/`restart_window_ms` crash-loop breaker, atomic `/run/lexinit/status`, and `lexinit --guardian` + `guardian.alert`. |
| **19B, 23, 24** | Millisecond Live Hot-Swap | `v1 → v2` kernel swap updates `/proc/lexkernel` (`kernel_ver`, `hotswaps`, `schema`) and streams 64 pipe chunks + **`50/50` HTTP `200 OK`** with `0` dropped bytes; self-compiles + live-swaps inside itself in **`225 ms`**. |
| **17A & 24B** | WLM EEVDF, IPC Donation, Headroom & `sendfile` | Per-core lock-free EEVDF combining `EnclaveTag`, `nice`, and `ioprio`; `/proc/<pid>/enclave` & `/proc/lexkernel` (`eevdf_*`); IPC weight donation for Ring-3 servers & local sockets/pipes; `sendfile(tcp_sock, vfs_file)` verified; 25% reserved SSD DMA headroom under saturation (`live_pages == 22`). |
| **Elastic Service Core & Topology** | Borrowable Core 0 + SMT/L2/CCD/Hybrid (`test_elastic_service_core.py`) | Live **2, 4, 8 vCPU & 8 vCPU SMT (`4c/8t`)** KVM gates prove `0` `QOS_BATCH_BG` hits on Core 0 or its SMT sibling, smooth Core-0 borrowing under saturation, **`122–123` instant reclaims** keeping 40 `ext4` ops at **`2.88–3.18 ms`** under 100% CPU saturation, **`480–522` zero-IPI adaptive poll hits**, SMT physical-core-first placement, shared-L2 spreading, 1-NUMA multi-CCD L3, and Intel P/E hybrid WLM mapping (`/proc/cores` + `/proc/lexkernel`, `live_pages == 22`, `e2fsck -fn = 0`). |
| **Enclave PlacementHint** | Declarative HiperDispatch Cache-Coupling (`test_enclave_placement.py` + Step 40) | Zero-struct-growth (`sizeof(EnclaveTag) == 4 B`) 2-bit `PlacementHint` (`AUTO`, `PACK_CACHE`, `SPREAD_BW`, `ISOLATE_REACTOR`) + `lex.yaml` `coupling:` & `/proc/<pid>/enclave` (`placement=`). Host Step 40 verifies 16-core 2-NUMA/4-CCD/shared-L2/SMT placement; live **2-NUMA `-smp 8`** KVM proves `PACK_CACHE` stays strictly on Node 0 (`mask=0xe`) while `SPREAD_BW` fans evenly across both nodes (`mask=0x36`, 2+2); live **4-vCPU** KVM proves `ISOLATE_REACTOR` protects both the AP reactor core and Service Core 0 (`mask=0xc`, `live_pages == 22`, `e2fsck -fn = 0`). |
| **Socket Migration** | Lock-Free Hysteresis Ownership Transfer (`test_socket_migration.py`) | Live **4-vCPU** KVM suite verifies `sizeof(TcpSocket) == 128 B` unchanged, 2-phase reserve-then-cutover + FIFO peer-quiesce + `SOCK_MIGRATED` tombstone forwarding across all 3 peer topologies: sticky 500-RT migration (`migrations=+1`, byte-exact FNV-1a), multi-hop 300-RT (`+2`), short 2-op & 40-hop alternating ping-pong non-thrashing (`+0`), concurrent LT+ET `epoll` (8 conns × 150 msgs, `+8`), 24-round close/shutdown race stress, and 256-msg pipelined full-duplex mid-migration (`live_pages == 22`, `e2fsck -fn = 0`). |
| **`NUMA` & `SMP72`** | 255-Core Scaling & ACPI SRAT NUMA | **`Gate NUMA`:** 2-node QEMU `-numa` KVM with ACPI SRAT + CPUID L3/CCD disjoint local RAM pools, locality-aware `CLONE_VM`, and `/proc/cores`. **`Gate SMP72`:** Live **72-vCPU KVM** (`MAX_CORES = 255`, `CoreMask[4]u64`, adaptive `64`-slot SPSC rings, 8-byte `inboundPending` scan, `72` `/proc/cores` lines, `live_pages == 22`). |
| **`RESMGR` & `test_usb_boot.py`** | Generic Ring-3 Resource Manager & Stacked USB Storage | **`Gate RESMGR`:** Live `/dev/lexres_test` over `LEXFS_MOUNT_F_RESMGR` (`OP_IOCTL`, `OP_POLL` + `wakeTokens`, `poll`/`epoll`, cross-core AP client, `live_pages == 22`). **`test_usb_boot.py`:** Pure OVMF UEFI stacked Ring-3 storage (`app → Ring-3 lexfsd ext4 → Ring-3 xhci_drv /dev/sda`, `e2fsck -fn = 0`). |
| **34–46** | `lexfsd`, `LexVFIO`, Cloud & `LexVM` | `SIGKILL`-resilient Ring-3 `ext4` with JBD2 replay & cross-core `SHARE_RO`; `0` idle wakeups; `0.62 ms` cloud `config-2` boot; `9–13 µs` nested `LexVM` guest IPC; live `LexDB` WAL replay. |
| **Btrfs (`lexbtrfsd`)** | Clean-Room Pure-Lexell Ring-3 Btrfs ([`btrfs.md`](btrfs.md)) | 6 dedicated verification suites (`test_btrfs_phase1_read.py`, `test_btrfs_phase2_write.py`, `test_btrfs_phase3_cow.py`, `test_btrfs_torture.py`, `test_btrfs_posix_conformance.py`, `test_kvm_btrfs.py`) + `lexkernel-run --fs btrfs --fsck`: `0` `--borrow-report` warnings, `0` `LXL_CHECK=1` leaks, static ELFs (`lexbtrfsd.elf`/`btrfsctl.elf`), all 4 checksums, `ZSTD`/`ZLIB`/`LZO`, `FICLONE`/`FICLONERANGE`, `RW`/`RO` subvolumes & snapshots, multi-seed `btrfs_fsx` host+KVM, deterministic barrier & 24 torn/reordered crash replays, 23 adversarial/fail-closed fuzz vectors, dual `ext4`+`btrfs` mounts, hard QEMU `SIGKILL` power-loss recovery, and host `btrfs check --readonly == 0` + `btrfs restore` byte-exact verification. |
| **47, 56, 57** | `LexPlex` Raft, Scaling & Auth | `1,000`-run `SimNet` fuzz (`0` split-brain); `4–8 ms` 3-VM election at **`16.5 MiB` (`16,860 KiB`) live KVM RSS** (`2.4 MB` `-Os --strip` binary); live 4-VM online learner join & `73–95 ms` auto-promotion; mandatory `HYBRID_DSA87` (`Ed25519 + ML-DSA-87`) `:9442` replay ring + Ring-0 `9440..9442` `-EACCES` fence. |
| **48, 51, 59** | `LexCAS` Linux Containers & GC | `99.5%` dynamic `glibc` chunk dedup (**`4 ms` warm deploy**, `17 KiB` delta); **`636 KiB` RAM/extra container** across 8 concurrent containers; `uid 10000+` / `/proc` / signal / bind / fork-bomb fencing + `POST /cas/gc`. |
| **49, 50, 52** | `2–4 ms` Failover, Canary & DNS | Hard `kill -9` on Primary VM promotes hot standby in **`2–4 ms`** (`25/25` ledger txns, **`0` lost commits**); `~1.7 ms` post-quantum signed canary kernel rollout & **`~1.6 ms` FFDC auto-rollback**; `1.71 ms` `payments.lex` UDP `:53` DNS. |
| **53, 54, 55** | Unmodified Go, Postgres & Node | Unmodified **Go `1.27.4`** (`0.60 s`), **PostgreSQL `18.7`** (`initdb` + `postgres` + `psql` ACID TCP, `4.74 s`), and **Node.js `v26.14.0`** (`145 MiB` V8 JIT + `libuv`, `1.46 s`). |
| **58A, 58B, 60** | 16–64 Core Scale & Bare Metal | Boot-carved 64-core slabs live on **`-smp 16`** running **`331` sockets + `512` `LexWire` VIPs** (`0.87 s`); **zero-virtio** `q35` + PCIe NVMe + VT-d Ring-3 `e1000e` + `GARP` + SNTP (`0.67 s`). |
| **61** | Mandatory Hybrid PQC & CNSA 2.0 | 20/20 NIST ACVP `ML-DSA-65`/`87` KATs (`LXL_CHECK=1`, `0` leaks); live 3-VM `HYBRID_DSA87` + `HYBRID_KEM1024` + `AES-256-GCM` `:9440` (`0` plaintext frames), `84 B` `HMAC-SHA-384` `:9441` gossip, `POST /auth/session`, and `cnsa2-strict` rejecting `0x01`/`sha256`. |
| **62a, 62b** | Multi-Team Enclaves & `lexctl` UX | `HYBRID_DSA87`-signed `TeamGrant`s (`payments` + `checkout`), `lexctl up` deploying live **PostgreSQL 18.7 + Go 1.27 + Node.js v26.14** across 3 KVM VMs, Ring-0 fail-closed `-EACCES` on unauthorized VIP/underlay traffic, encrypted `/run/team-secrets`, `lexrun`, `lexctl status`/`top`/`logs`/`exec`/`quota`, and **`444 KiB`/extra container** cross-team `SHARE_RO` (`0` leaked frames). |
| **EW1: 61–63** | `N×N` SPSC Mesh, `ucontext` `SIGSEGV`, `futex`, Cgroups & V4 `lexfsd` | Hardened `xchg` verifier + `CORE_SCHEMA_V3` + 64 signals (`SIGRTMIN..SIGRTMAX`); `-smp 8` 16-thread `glibc` (`16,384` FDs, `8,192` epoll, `749–787%` CPU); `10,000` `SIGSEGV` `REG_RIP`/XMM/YMM rewrites; owner-core `futex` + `robust_list` `EOWNERDEAD`; `MAP_NORESERVE` / `/sys/fs/cgroup` v2; 32-mount `lexfsd` V4 (`PATH_MAX=4096`, `128 MiB` stream, `flock`/`fcntl` kill recovery, `xattr`, `e2fsck=0`). |
| **EW2: 64–67** | Rust `tokio`, Ruby `3.4 --yjit`, Python `3.14`, OpenJDK `21` & `.NET 10` | **8 / 8 scaled runtimes beat Linux `7.3.6`:** Unmodified **Rust** (`tokio`+`axum`+`rustls` `1,000` reqs + `LexDB`, **`1.00×` faster**); **Ruby `3.4 --yjit`** (`800` reqs, **`1.03×` faster**) + **Python `3.14`** (**`1.05×` faster**); **PostgreSQL `18.7`** (**`1.03×` faster**); **Node.js `v26.14`** (`2,500` JIT + `500` FS, **`1.07×` faster**); **Go `1.27.4`** (`25,000` reqs, **`1.12×` faster**); **OpenJDK `21` LTS** (`1,000` Virtual Threads, `1.93 s` workload / `2.70 s` VM, **`1.43×` faster workload / `1.27×` faster VM**); **`.NET 10.0.14` CoreCLR Kestrel** (`503.6 ms` workload / `1.29 s` VM, **`1.75×` faster workload / `1.18×` faster VM**, `live_pages=22`). |
| **Browser Sandbox** | Sealed `memfd`, `SOCK_SEQPACKET`, `SCM_RIGHTS`, `MADV_DONTNEED`, `seccomp-bpf` | Parent/renderer live KVM gate: `F_SEAL_SHRINK\|GROW\|WRITE\|SEAL` + `EBUSY` + `PTE_SEALED_RO` `mprotect` guard; `SOCK_SEQPACKET` 4-frame binary IPC (`MSG_TRUNC`, 0-byte frames, `EPROTOTYPE`) + `SCM_RIGHTS` (`MSG_CMSG_CLOEXEC`); `MADV_DONTNEED` anon zeroing + shared `memfd` preservation; `SYS_seccomp` (317) + `PR_SET_SECCOMP` blocking `socket`/`openat`-write/`fork`/`vfork`/`clone`/`execve` with `EPERM`, `SIGSYS` kill, and `execve` preservation (**`0.58 s`**, `live_pages=22`). |
| **LexDesk** | Native Desktop, Multi-Head & Ring-3 Input | Bootable GPT/UEFI `LexOS` (`lexinit` PID 1 + watchdog/guardian + `lexpkg`), `1280×800` Taskman/LexBar desktop (`2.72 s`), Ring-3 PS/2 (`/dev/ps2raw` + `ps2_decode.lxl`) & USB HID (`/run/lexinput.sock`), dual-head GOP + DP MST `LexLink` hot-attach, AMD-Vi USB HID/mouse (`5.13 s`), ACPI power-button `SIGTERM` shutdown (`e2fsck=0`). |

*(For the exhaustive per-gate engineering log and low-level specifications, see [`lexell/lexkernel/docs/VERIFICATION_AND_GATES.md`](../../lexkernel/docs/VERIFICATION_AND_GATES.md).)*

---

## 3. Reproduce the Entire Verification Suite Locally

```bash
# 1. Verify kernel struct ABI offsets, sizes & static assertions
python3 lexell/lexkernel/tests/verify_abi.py

# 2. Run FIPS 204 ML-DSA KATs, Hybrid PQC envelope & LexKernel SDK tests (0 leaks)
LXL_CHECK=1 LXL_LIB=$PWD/lexell/lib lexell/compiler/out/lxlc lexell/tests/crypto_pq_mldsa_test.lxl -O --run
LXL_CHECK=1 LXL_LIB=$PWD/lexell/lib lexell/compiler/out/lxlc lexell/tests/lexkernel_sdk_test.lxl -O --run

# 3. Run host-side subsystem unit tests (IOMMU RMRR/IVMD, x2APIC, lexfsd, Ring-0 VIP ACLs)
python3 lexell/lexkernel/tests/test_kernel_subsystems.py

# 4. Run single-server live QEMU/KVM gates (incl. Gate 17A EEVDF, Gate NUMA, Gate SMP72, Gate RESMGR)
python3 lexell/lexkernel/tests/test_kvm_e2e.py

# 5. Run LexPlex multi-VM cluster gates + 1,000-run Raft fuzz (Gates 47–52, 56–57, 59, 61–62)
python3 lexell/lexkernel/tests/test_lexplex_3node.py

# 6. Run unmodified Go 1.27, PostgreSQL 18.7, Node.js v26.14 & 16-vCPU gates (Gates 53–55, 58)
python3 lexell/lexkernel/tests/test_server_software.py

# 7. Run Enterprise Wave 1 (SPSC mesh, ucontext SIGSEGV, futex, cgroups, V4 lexfsd; Gates 61–63)
python3 lexell/lexkernel/tests/test_enterprise_wave1.py

# 8. Run Wave 2 Language Matrix (Gates 64–67), Git 2.56 Gate & Browser Sandbox Gate
python3 lexell/lexkernel/tests/test_languages.py
python3 lexell/lexkernel/tests/test_git.py
python3 lexell/lexkernel/tests/test_browser_sandbox.py

# 9. Run zero-virtio bare-metal PCIe NVMe + VT-d e1000e + GARP + SNTP gate (Gate 60) & UEFI USB gate
python3 lexell/lexkernel/tests/test_bare_metal.py
python3 lexell/lexkernel/tests/test_usb_boot.py

# 10. Run LexDesk native desktop, multi-head & lexinit watchdog/guardian gates
python3 lexell/lexkernel/tests/test_kvm_lexdesk.py
python3 lexell/lexkernel/tests/test_kvm_lexdesk_multihead.py
python3 lexell/lexkernel/tests/test_lexdesk_lexinit.py

# 11. Run clean-room pure-Lexell Ring-3 Btrfs suites & live KVM runner check
python3 lexell/lexkernel/tests/test_btrfs_phase1_read.py
python3 lexell/lexkernel/tests/test_btrfs_phase2_write.py
python3 lexell/lexkernel/tests/test_btrfs_phase3_cow.py
python3 lexell/lexkernel/tests/test_btrfs_torture.py
python3 lexell/lexkernel/tests/test_btrfs_posix_conformance.py
python3 lexell/lexkernel/tests/test_kvm_btrfs.py
lexell/lexkernel/scripts/lexkernel-run --cpus 2 --mem 512M --fs btrfs --fsck /usr/bin/env

# 12. Run 8-runtime head-to-head LexKernel vs. Linux 7.3.6 KVM benchmarks (fixed 3.8 GHz)
python3 lexell/lexkernel/benchmarks/run_runtimes_vs_linux.py
```
