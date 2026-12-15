# LexKernel & LexPlex: Enterprise Hardening & Full Language Matrix Plan (Gates 61–76)

*Permanent engineering blueprint saved alongside `lexell/kernel-poc/docs/VERIFICATION_AND_GATES.md`.*

---

## 0. Non-Negotiable Architectural Invariants (Enforced Every Commit)

1. **Zero `LOCK` prefixes AND zero implicit-lock memory-operand `xchg` in Ring 0:** Disassemble both `kernel.elf` and `kernel_v2.elf` (`objdump -d`) on every gate; fail on `\block\b` and on memory-operand `xchg` (AT&T `\bxchg[bwlq]?\s+.*\(` and Intel `\bxchg\s+.*\[`).
2. **Compiler & Intrinsic Freeze:** `git diff lexell/compiler/ lexell/kernel-poc/lib/arch.lxl` MUST stay empty across Gates 61–76.
3. **Strict Single-Core Memory Ownership:** Never write to — or read non-atomic multi-word structs from — another core's `CoreLocal`, `Tcb`, `TcpSocket`, `FdEntry`, `EpollInst`, or `FramePool` slabs via HHDM/`virtSliceMut`/`dynArenaBase`. Every cross-core thread/FD/socket/futex mutation passes 64-byte messages over the `SpscRing` mesh so only `ownerCore` mutates its own slabs. Only established single-word acquire-loads on immutable/append-only words (`tlbReqSeq`, `sharedCr3Mask`, `TgidFdTable` `FdTarget` u64 entries, and `VipRoutePage` seqlock) are permitted cross-core.
4. **Park-and-Yield, Never Spin-Lock:** Never use software spinlocks or unbounded busy loops in Ring 0 waiting on another core's reply. Enqueue the SPSC message, park in `TaskState.Waiting` (e.g., `SyscallCont.WaitFdProxy`), and yield immediately to `scheduleNext`.
5. **Zero background kernel threads & empty `16 KiB` Ring-0 stack at quiescent boundaries:** Preserve `~1 ms` live `sys_kexec_core` hot-swap and `FRR`/`FFDC` single-task containment. Bump `CORE_SCHEMA_V2` → `CORE_SCHEMA_V3` once in Gate 61 and keep Gate 14 + Gate 50 hot-swap passing.
6. **Ring-0 LOC ceiling `~50,000` LOC with Ring-3-first split:** Cryptography, RAID-1 mirroring, 10/25/100GbE drivers, VLAN/LACP bonding, SIEM formatting, SSH, TPM, and core-dump compression live in Ring-3 Lexell daemons.
7. **Zero regressions on Gates 0–60 (and existing PQC/Multi-Team Gates 61–62b in `test_lexplex_3node.py`).**
8. **Production runtime rule:** Execute unmodified upstream/Arch Linux x86-64 binaries (`rustc`/`tokio`/`axum`, `python3` 3.14, `ruby --yjit` 3.4+, OpenJDK 21/25 LTS, .NET 9/10 `CoreCLR` Kestrel) packaged via `lexpack` with Mozilla CA root bundle + loopback TLS 1.3 certs under `/etc/ssl/certs/ca-certificates.crt`.

---

## Wave 1: Kernel & VFS Unlocks (Gates 61–63)

### Gate 61 — Disassembly Guardrail Upgrade, All-to-All SPSC Mesh, Multi-Core `CLONE_THREAD`, RAM-Scaled Slabs & `CORE_SCHEMA_V3`
- Harden `objdump -d` verifier in `tests/test_kvm_e2e.py` (lines ~170, ~1832, ~2145) against memory-operand `xchg` (AT&T & Intel) in addition to `LOCK`.
- Replace Core-0 star SPSC topology with an `N × N` boot-allocated SPSC ring matrix (`head`/`tail` cache-line isolated, lazy IPI doorbell coalescing). Lift `nvme.lxl` `MAX_IO_QUEUES` from `16` to `MAX_CORES` (proxying `core >= hwQueues` via SPSC) and allow `vfio.lxl` / `NETDEV_ATTACH` on any `ownerCore`.
- True multi-core `CLONE_THREAD | CLONE_FILES` via single-writer `TgidFdTable` (2-level page directory, up to `65,536` FDs/process, immutable 64-bit `FdTarget = (gen:u16<<48)|(kind:u8<<40)|(ownerCore:u8<<32)|resId:u32`, mutated only by `leaderCore`) + park-and-yield `OP_FD_PROXY_REQ`/`OP_FD_PROXY_ACK` + `SO_REUSEPORT`/`accept4` core distribution.
- RAM-scaled per-core slabs up to `16,384` sockets/core, `4,096` TCBs/core, `1,024` epolls/core, and O(1) dynamic slab-allocated `epoll` interest nodes (`65,536` watches/epoll).
- Bump `CORE_SCHEMA_V2` → `CORE_SCHEMA_V3` once and widen signals to `1..64` (`SIGRTMIN..SIGRTMAX`).
- Verification: `tests/test_enterprise_wave1.py --gate 61` (16-thread `glibc` pthread across 8 vCPUs, `16,384` FDs + `8,192` epoll watches, `> 650%` CPU, non-Core-0 VFIO/NVMe, `0` LOCK / `0` mem-`xchg`, `CORE_SCHEMA_V3` hot-swap).

### Gate 62 — `ucontext_t` `SIGSEGV` Mutation, Advanced `futex`, `MAP_NORESERVE` & `/sys/fs/cgroup` v2
- ABI-accurate Linux x86-64 `rt_sigframe` + `ucontext_t` (`SA_SIGINFO`, `CR2`, `SEGV_MAPERR`/`SEGV_ACCERR`, `gregs`, `_fpstate`) with `sys_rt_sigreturn` reloading mutated `gregs` (`REG_RIP`/`REG_RSP`) and FP/AVX state.
- Lock-free owner-core-hashed `FUTEX_WAIT_BITSET`/`WAKE_BITSET` (`CLOCK_MONOTONIC`/`REALTIME`), `FUTEX_CMP_REQUEUE`, `FUTEX_WAKE_OP`, `set_robust_list`/`get_robust_list` exit walk over Gate-61 SPSC mesh (park-and-yield).
- `MAP_NORESERVE`, `MAP_32BIT`, immediate zeroing `madvise(MADV_DONTNEED)` with cross-core TLB shootdowns, `sys_membarrier(PRIVATE_EXPEDITED)`, `sched_getaffinity`, accurate `/proc/self/maps` + `/proc/self/mountinfo`, synthetic read-only `/sys/fs/cgroup/{memory.max,memory.current,cpu.max,pids.max}` wired to `ServiceCtx`.
- Verification: `tests/test_enterprise_wave1.py --gate 62`.

### Gate 63 — Multi-Mount VFS, Per-Core 32-Slot Zero-Copy `lexfsd`, `4,096`-B Paths & `flock`/`fcntl`
- 32-entry seqlock-replicated `MountTable` callable from any core (`/`, `/tmp`, `/run`, `/var/data`, `/proc`, `/sys`, `/dev`).
- Per-core `LexFsChannel` (`32` inflight slots/core, park-and-yield), `PATH_MAX = 4,096`, zero-copy `GRANT_MODE_MOVE`/`SHARE_RO` bulk page transfers, dynamic RAM-proportional `lexfsd` page cache (up to 25% RAM), quota-bounded `tmpfs` (`> 16 MiB` files).
- Ring-3 `lexfsd` `flock()` + byte-range `fcntl(F_SETLK/F_SETLKW/F_GETLK)` (auto-cleaned on `OP_FS_PROC_EXIT`) + `ext4` `xattr`.
- Verification: `tests/test_enterprise_wave1.py --gate 63`.

---

## Wave 2: Complete Server Language Matrix (Gates 64–67)

Shared CA bundle (`/etc/ssl/certs/ca-certificates.crt`) + loopback TLS 1.3 certs in rootfs builder.
- **Gate 64 (`tests/test_languages.py --gate 64`):** Unmodified Rust `tokio` (`rt-multi-thread`) + `axum` + `rustls` (`500` concurrent HTTP + TLS 1.3 requests, async file I/O, `parking_lot`, `LexDB`/pgwire).
- **Gate 65 (`tests/test_languages.py --gate 65`):** Unmodified Ruby 3.4+ (`--yjit`, `RubyVM::YJIT.enabled? == true`, non-zero `jit_exec`) + Python 3.14 concurrent HTTP + TLS 1.3 + `ext4` file locking + `LexCAS` sharing.
- **Gate 66 (`tests/test_languages.py --gate 66`):** Unmodified OpenJDK 21 LTS (`java` HTTP + TLS 1.3 + `/sys/fs/cgroup` sizing + C1/C2 JIT + caught implicit-null `SIGSEGV` `NullPointerException` + G1GC safepoints + Virtual Threads + JDBC/pgwire).
- **Gate 67 (`tests/test_languages.py --gate 67`):** Unmodified .NET 10 (`CoreCLR` ASP.NET Core Kestrel HTTP/HTTPS 1.3, RyuJIT, Server GC `sys_membarrier`, `SIGRTMIN` suspension, Gen-2 GC).

---

## Wave 3: Enterprise Storage & Datacenter Networking (Gates 68–71)

- **Gate 68 (`tests/test_enterprise_storage_net.py --gate 68`):** Ring-3 `lexfsd` AES-256-XTS (`AES-NI`) encryption-at-rest + dual-NVMe software RAID-1 with live degraded failover & Syslog/Prometheus alerts.
- **Gate 69 (`tests/test_enterprise_storage_net.py --gate 69`):** WAN-grade TCP (RFC 7323 Window Scaling up to 4 MiB page-chained buffers, TSopt/PAWS, RFC 2018 4-block SACK, TSC-paced BBRv1 + CUBIC fallback, 16-byte `TIME_WAIT` recycling).
- **Gate 70 (`tests/test_enterprise_storage_net.py --gate 70`):** Dual-Stack IPv6 (`AF_INET6`, `IPV6_V6ONLY`, `::ffff:`, ICMPv6 `NS`/`NA`/Unsolicited `NA`), `LexWire v2` (`fd6c:6578::/48` ULA VIPv6, `AAAA` on `:53`, `MSS=1340`), 3-VM failover.
- **Gate 71 (`tests/test_enterprise_storage_net.py --gate 71`):** Ring-3 `lexnetd` Intel `ixgbe` 10GbE PMD over multi-queue `LexVFIO` + `802.1Q` VLAN trunking + `802.3ad` LACP active-active bonding (`< 10 ms` zero-drop failover).

---

## Wave 4: Big-Iron NUMA, CISO Security, SRE Diagnostics & Dual-Vendor `LexVM` (Gates 72–76)

- **Gate 72 (`tests/test_enterprise_ops.py --gate 72`):** `CpuMask256` (`[4]u64`), ACPI `SRAT`/`SLIT` NUMA-local `pmm` pools, `/sys/devices/system/node/node*`, `85%` soft memory-pressure `lexfsd` shrinker, `-smp 128` 2-NUMA boot.
- **Gate 73 (`tests/test_enterprise_ops.py --gate 73`):** Per-core lock-free `64 KiB` Ring-0 audit SPSC rings (`kernel/audit.lxl`), cluster-toggleable `STRICT_SIGNED_EXEC`, Ring-3 `lexauditd` (OCSF/CEF/OTel JSON + RFC 5424 Syslog).
- **Gate 74 (`tests/test_enterprise_ops.py --gate 74`):** Short-lived CA-signed Ed25519/Hybrid RBAC operator certificates (`viewer|deployer|admin`, Raft CRL), Ring-3 `lextpmd` (TPM 2.0 `TIS`/`CRB` + software-fallback mock when `swtpm` absent, PCR seal/unseal, `/cluster/attest`), optional cert-only `lexsshd`.
- **Gate 75 (`tests/test_enterprise_ops.py --gate 75`):** ELF64 core dumps (`coredump.lxl` + Ring-3 `lexcored`, verified by `readelf -n`), `99 Hz` PMU `RBP` profiler (`pmu.lxl` + `lexplex ctl profile`), Hardware RAS (`mca.lxl` `#MC` page quarantine + `SIGBUS BUS_MCEERR_AR` + `INIT-SIPI` core revive).
- **Gate 76 (`tests/test_lexvm_dual_vendor.py --gate 76`):** Intel `VT-x` (`VMX` + 4-level `EPT` `2 MiB` pages, `MAX_LEXVMS = 64`) in `kernel/lexvm_vmx.lxl` behind unified boot-selected `CPUID` dispatch alongside AMD `SVM`, wired into `LexPlex` `IsolationMode.MicroVM`.
