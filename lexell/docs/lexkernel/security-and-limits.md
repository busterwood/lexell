# Security Model, Threat Boundaries & Known Limits

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [Fault Isolation (`FRR` / `FFDC`)](fault-isolation.md) · [Syscall Compatibility Map](syscall-compatibility.md)*

This document states the exact, code-verified security controls enabled in LexKernel today, the threat model the kernel is designed for, and an honest matrix of supported versus unsupported features.

---

## 1. Security Model & Hardware Defenses

### 1.1 CPU Mitigations & Architectural Hardening (Verified)

The table below reflects the exact control-register and MSR setup in [`boot/boot.S`](../../kernel-poc/boot/boot.S) and [`kernel/boot.lxl`](../../kernel-poc/kernel/boot.lxl):

| Control / Feature | Status | Verified Implementation |
|---|---|---|
| `CR4.SMEP` (bit 20) | **Enabled** (if supported) | Probed via `CPUID.7.0:EBX[7]` in `boot/boot.S`; blocks Ring-0 execution of Ring-3 pages. |
| `CR4.UMIP` (bit 11) | **Enabled** (if supported) | Probed via `CPUID.7.0:ECX[2]` in `boot/boot.S`; blocks Ring-3 `SGDT`/`SIDT`/`SLDT`/`SMSW`/`STR`. |
| `CR4.PCID` (bit 17) + `INVPCID` | **Enabled** (if supported) | Probed via `CPUID.1:ECX[17]` (`boot/boot.S`) and `CPUID.7.0:EBX[10]` (`kernel/boot.lxl`). `CR4.PCID` is enabled only after verifying `CR3[11:0] == 0`. |
| `CR4.PGE` (bit 7) & `CR4.FSGSBASE` (bit 16) | **Enabled** (if supported) | Probed via `CPUID.1:EDX[13]` and `CPUID.7.0:EBX[0]` in `boot/boot.S`. |
| `CR4.OSXSAVE` (bit 18) | **Enabled for Ring 3** | Probed via `CPUID.1:ECX[26]` (`boot/boot.S`) for Ring-3 SIMD. Ring-0 itself compiles GPR-only (`0` XMM/YMM/ZMM instructions). |
| `IA32_EFER.NXE` (bit 11) | **Enabled** | Set unconditionally in `boot/boot.S`; enforces non-executable data/stack mappings. |
| `CR4.SMAP` (bit 21) | **Not enabled** | Ring-0 does **not** dereference raw Ring-3 virtual pointers directly; all user-buffer copies walk the target PML4 and access RAM through the HHDM mapping in [`kernel/uaccess.lxl`](../../kernel-poc/kernel/uaccess.lxl). Enabling `CR4.SMAP` + `stac`/`clac` as defense-in-depth remains an optional future hardening item. |
| Ring-0 `uaccess` pointer checks | **Enforced** | `copyFromUser` and `copyToUserImpl` (`kernel/uaccess.lxl`) enforce `userVa < USER_CANONICAL_LIMIT` (`0x0000_8000_0000_0000`) and overflow-free `total <= USER_CANONICAL_LIMIT - userVa`, plus `PTE_USER`, `PTE_WRITABLE`, `PTE_COW`, and `PTE_DEMAND` checks on every 4 KiB page. All `kernel/vm.lxl` user mapping APIs reject addresses `>= USER_CANONICAL_LIMIT`. |
| `seccomp-bpf` | **Implemented** | Per-task [`kernel/seccomp.lxl`](../../kernel-poc/kernel/seccomp.lxl): `SECCOMP_SET_MODE_STRICT`, `SECCOMP_SET_MODE_FILTER` (stacked, refcounted filters), `SECCOMP_GET_ACTION_AVAIL`, actions `KILL_PROCESS`, `KILL_THREAD`, `TRAP`, `ERRNO`, `LOG`, and `ALLOW`. Inherited across `fork`/`clone` and released on exit. |
| Per-task sandbox mask | **Implemented** | `SYS_LEXELL_GET_SANDBOX` (`1481`) exposes active sandbox restriction bits (including `SANDBOX_NO_PTRACE` and blocking privileged Lexell-native syscalls). |
| Hardware DMA fencing (`LexVFIO`) | **Implemented** | [`kernel/iommu.lxl`](../../kernel-poc/kernel/iommu.lxl) + [`kernel/vfio.lxl`](../../kernel-poc/kernel/vfio.lxl) program Intel VT-d (SLPT) and AMD-Vi (v1 DTE) translation tables across PCIe buses `0..255` (preserving firmware `DMAR RMRR` / `IVRS IVMD` regions), restricting device DMA strictly to each Ring-3 driver's pinned DMA arena. Driver crashes trigger PCIe Function-Level Reset (`FLR`) and IOMMU teardown. |

### 1.2 Ring-0 Memory Safety, Concurrency & Fault Containment

- **Memory-safe Ring-0 core:** Written in Lexell with bounds-checked slices and checked integer arithmetic (verified active in host fuzzing: `rt_kernel_panic` fires on out-of-bounds access).
- **Zero locks, zero kernel threads, single stack per core:** Every core owns disjoint physical frames (`FramePool`), sockets, VFS tables, and a single `16 KiB` stack (`IST = 0`). Cross-core mutations travel exclusively through `SpscRing`/`CoreRpc` (park-and-yield, never spin-lock). Verified on every build for `0` `LOCK` prefixes, `0` memory-operand `xchg`, and `0` Ring-0 `XMM/YMM/ZMM` instructions.
- **Task-only fault containment (`FRR` / `FFDC`):** Outside narrow `inCommitSection == 1` fences, Ring-0 checked traps kill only the faulting task (`SIGABRT`, clean FD/page teardown, `0` leaked frames), log exact file:line/syscall/RIP metadata into the pre-allocated per-core `FfdcRing` (`/proc/ffdc`), and resume all sibling tasks. Mid-commit traps flush FFDC and fence that core (`[FFDC TAINTED]`) rather than risking silent corruption. See [Fault Isolation (`FRR` / `FFDC`)](fault-isolation.md).
- **WAN packet-parser fuzzing:** `kernel/net.lxl` is continuously exercised by a host-side native `lxlc` fuzzer ([`tests/test_net_packet_fuzz.py`](../../kernel-poc/tests/test_net_packet_fuzz.py)) feeding **63,971+ deterministic and PRNG-mutated Ethernet frames** (truncated/oversized frames, malformed ARP, IPv4 IHL/length/fragmentation & LexWire, IPv6 cyclic/deep extension headers, ICMPv4/ICMPv6/NDP zero-length option traps, UDP/DNS, TCPv4/TCPv6 options/SYN-cookies/PAWS/OOO/SACK against closed, `LISTEN`, `SYN_RCVD`, `SYN_SENT`, `ESTABLISHED`, `UDP`, and `RAW` sockets) with bounds checks active (`0` panics, `0` loops, `0` leaked frames; also clean under ASan+UBSan).

### 1.3 Mandatory Post-Quantum Cryptography

LexKernel rejects legacy Ed25519-only (`0x01`) signatures unconditionally across its cryptographic envelope ([`lib/crypto_hybrid.lxl`](../../lib/crypto_hybrid.lxl)). Only two profiles are accepted:

- **`hybrid-pqc` (default):** `Ed25519 + ML-DSA-87` (`SUITE_HYBRID_DSA87 = 0x03`) + `X25519 + ML-KEM-1024` (`SUITE_HYBRID_KEM1024 = 0x11`).
- **`cnsa2-strict` (optional):** `ML-DSA-87 + SHA-384` (`SUITE_CNSA2_MLDSA87 = 0x04`) + `ML-KEM-1024` (`SUITE_CNSA2_MLKEM1024 = 0x12`).

Applied uniformly to:
- **LexPlex control plane & signed kernel hot-swap** (`CTX_KERNEL`, `CTX_NODECERT`, `CTX_TEAMGRANT`, `CTX_API`).
- **`lexpkg` package bundles** (`CTX_PACKAGE = "lexpkg.bundle.v1"`): `lexpkg keygen`, `lexpkg sign`, and `lexpkg install --pubkey <pub> --require-signed` bind signatures to the canonical `manifest.json` and every regular file's chunk hashes (`sha256`/`sha384`). Tampering a single byte of the manifest or any payload fails verification before anything is installed.

---

## 2. Explicit Threat Model & Scope

### 2.1 Designed For
- **Single-tenant production servers** (dedicated cloud VMs or bare-metal nodes running your organization's workloads).
- **Trusted multi-team enclaves** (multiple internal teams sharing a LexPlex cluster with cryptographic `TeamGrant` quotas, `seccomp-bpf`, per-task sandbox masks, and `LexVFIO`-isolated drivers).

### 2.2 Out of Scope for v0.1
- **Hostile, mutually untrusted multi-tenant VMs / public serverless code execution:** LexKernel does **not** currently implement full KPTI dual-page-table melting mitigation or an exhaustive suite of speculative-execution mitigations (`retpoline`, IBPB/STIBP, MDS/TAA/L1TF buffer clears on every Ring-3↔Ring-0 boundary). Do not run arbitrary untrusted hostile tenants side-by-side on shared physical cores without an external hardware VM boundary.
- **Side-channel resistance against co-located attackers** sharing L1/L2/LLC caches or SMT sibling threads.
- **Untrusted Ring-0 kernel modules:** There are no loadable third-party kernel modules; drivers run in Ring 3 behind VT-d/AMD-Vi IOMMUs.
- **Desktop/laptop peripheral threat surface:** `LexDesk` is an experimental preview; public v0.1 focuses on headless servers.

---

## 3. Compatibility & Known Limits Matrix

### 3.1 Platform, ABI & Feature Matrix

| Area | Supported in v0.1 | Not Supported / Limit |
|---|---|---|
| **CPU architecture** | `x86-64` (`x86-64-v3` baseline; UEFI boot) | No `ARM64`, `RISC-V`, 32-bit `ia32` emulation, or legacy 16-bit BIOS/ISA/8259 PIC/IDE. |
| **Linux x86-64 syscalls** | **`211` / `386`** dispatched syscalls in the generated [`syscall-compatibility.md`](syscall-compatibility.md) map (`0` shadowed numbers). | `175` unsupported Linux syscalls return `-ENOSYS` (38). Some supported calls implement the subset of flags used by server runtimes. |
| **Lexell-native syscalls** | `24` syscalls in **`1450–1481`**, completely disjoint from Linux x86-64 (`0–472`) and x32 (`0x40000000`). | Applications using legacy pre-decollision numbers (`450–481`) must rebuild against current `lib/lexkernel.lxl`. |
| **Containers & isolation** | **`LexCAS` + `lexctl`** immutable content-addressed rootfs bundles, `TeamGrant` resource/egress quotas, `seccomp-bpf`, and sandbox masks. | No Docker daemon compatibility, no full Linux namespaces (`pid`/`mount`/`net`/`user` ns), no `overlayfs`, and no `cgroups v2` hierarchy. |
| **Async I/O** | **`LexRing`** zero-syscall shared-memory SQ/CQ rings (`1450`/`1451`/`1457`), plus `epoll`/`poll`/`select`. | No Linux **`io_uring`** (`425–427` return `-ENOSYS`); no legacy Linux AIO (`206–210` return `-ENOSYS`). |
| **Debugging / tracing** | `/proc/ffdc` binary First-Failure Data Capture, `/proc/lexkernel`, `/proc/cores`, `lexinit` status snapshots. | No **`ptrace`** (`101`), no **`eBPF`** verifier/JIT, no `netfilter`/`iptables` stack, no `fanotify`. |
| **Filesystems** | Ring-3 `lexfsd` (`ext4` with extents, `metadata_csum`, JBD2 journaling, `e2fsck -fn == 0`), in-memory `tmpfs`, `/proc`, `/dev` via `LEXFS_MOUNT_F_RESMGR`. | No `btrfs`/`xfs`/`zfs`/`FUSE` in v0.1; no `dm-crypt` or software RAID. |
| **KVM / Cloud hardware** | QEMU/KVM, Proxmox, Hetzner Cloud, Vultr, OpenStack via `virtio-blk`, `virtio-net`, `virtio-rng`, `config-2`/`NoCloud`. | Paravirtualized Xen/Hyper-V/VMware-specific drivers are not shipped. |
| **Bare-metal server HCL** | `x86-64` UEFI + PCIe NVMe + Intel VT-d / AMD-Vi + Ring-3 `LexVFIO` drivers (`e1000e` 1GbE, `igc` 2.5GbE, `xHCI` USB). | Narrow HCL only; no general consumer Wi-Fi, Bluetooth, Thunderbolt/USB-C docks, GPU DRM modesetting (preview only), or S3/S4 sleep/resume guarantees. |

### 3.2 Architecture Decision Summary: Hot/Cold Linux ABI Split

LexKernel intentionally keeps the hot Linux syscall personality (~35–40 hot syscalls covering `read`/`write`, `epoll`/`poll`, `futex`, `mmap`/`brk`, `clone`/`execve`/`wait4`, signals, `seccomp`, vDSO clocks, and sockets + compact bounds-checked TCP/IP) **in Ring 0**, while pushing complex/cold functionality (`ext4` via `lexfsd`, PCIe/USB drivers via `LexVFIO`, `lexpkg`, diagnostics, and future cold-syscall helpers) **to Ring 3**.

- An out-of-process Ring-3 syscall personality server (Mach/L4Linux/gVisor Sentry style) would add 2–4 privilege crossings + IPC + TLB churn per syscall (~1–3 µs vs ~100 ns), erasing the `1.00×–1.12×` runtime lead measured against Linux `7.3.6` on six of eight unmodified server runtimes (PostgreSQL alone drives ~360k syscalls/sec).
- Keeping the hot path inside a compact, bounds-checked, zero-lock Ring-0 core preserves unmodified ELF compatibility and performance while containing driver and filesystem complexity in restartable Ring-3 processes.
