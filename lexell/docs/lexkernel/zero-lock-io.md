# Zero-Lock 255-Core NUMA Scaling, Zero-Copy Sharing & `LexRing` I/O

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

Modern multi-core servers rarely bottleneck on raw arithmetic — they bottleneck on **cache-line ping-ponging across shared kernel spinlocks** (such as Linux's `mmap_lock`, dentry locks, and socket locks), **polling remote cores across NUMA sockets**, **user/kernel syscall transitions**, and **redundant `memcpy()` buffer copies**.

LexKernel removes these bottlenecks structurally: **every build (`--emit-obj`, `--emit-c`, and `--profile server`) disassembles `kernel.elf` and fails if even a single atomic `LOCK`, memory-operand `xchg`, or kernel `XMM/YMM/ZMM` instruction exists in the kernel binary.**

---

## 1. Shared-Nothing NUMA Islands (`MAX_CORES = 255`) & Zero-Lock Pending Summary

Every CPU core (`0..254`, scaling to **`MAX_CORES = 255`** via boot-carved `CorePeerTable = 21,032 B` and 4-word `CoreMask` `[4]u64`) owns private, lock-free resources:
- Its own strictly disjoint **NUMA-local** `Order-9` Buddy physical frame pool (`4 KiB` frames up to `2 MiB` `MAP_HUGETLB` HugePages), discovered from **ACPI SRAT + CPUID L3/CCD topology** with locality-aware `CLONE_VM` placement and live topology inspection via `/proc/cores`
- Its own `CoreLocal` (`45,472 B <= 64 KiB`, `CORE_SCHEMA_V3`) + boot-carved `Tcb` (`2,048 B`), `EevdfEnt` (`32 B`), `TcpSocket`, and `VfsNode` slabs
- Its own dedicated NVMe / VirtIO hardware submission & completion queue + core-pinned MSI-X interrupt vector
- Its own `16 KiB` execution stack (**zero `[kworker]` threads**)

When Core A coordinates with Core B, it writes a 64-byte cache-line-aligned `KernelMsg` into an adaptive lock-free single-producer single-consumer (`SpscRing`) queue (`256` slots for `<= 64` cores, `64` slots for `65..255` cores) using plain x86-64 TSO loads and stores (`0` atomic `LOCK` bus stalls).

To scale cleanly to 255 cores without polling cold peer rings on every tick, each `SpscRing` updates a `pendingBytePtr` inside the receiver's 64-byte-aligned **`inboundPending`** summary array (ordered with Dekker `mfence`). The receiving core scans `inboundPending` **8 bytes at a time via `u64` loads** and touches only the exact peer rings that actually have queued messages.

---

## 2. Hot-Path Performance Architecture & `LexRing` I/O

- **Ring-3 ELF64 vDSO (`AT_SYSINFO_EHDR`):** Executes `clock_gettime` and `gettimeofday` directly in user space without trapping into Ring 0.
- **AP-Core `execve` Process Spreading & Targeted TLB Shootdowns:** New processes spread automatically across AP cores (`nextExecCore`), and address-space invalidations send IPIs strictly to the exact cores in each task's 4-word `CoreMask` rather than broadcasting globally.
- **Kernel-Managed Cross-Core Zero-Copy `SHARE_RO`:** Read-only shared mappings (`PTE_EXT_RO`) map identical physical frames across cores with zero bytes copied — powering `lexfsd` cached executables/shared libraries and [LexPlex's `444–636 KiB`/container RAM deduplication](../lexplex/containers-and-lexcas.md).
- **High-Concurrency I/O & `lexfsd` Acceleration:** `EPOLLONESHOT`, multi-epfd socket watching, `lexfsd` batched DMA + dentry caching + `REQ_EXECVE BULK_RD`, and standard Linux **`sendfile`** for socket transfers (verified in `Gate 17A`).
- **Focused `LexRing` DMA Arena & CQ IRQ Delivery:** `LexRing` (`SYS_LEXELL_SETUP_RINGS = 450`) provides pre-pinned DMA arenas and zero-syscall Completion Queue (`LXL_CQE_F_IRQ`) delivery for hardware-fenced Ring-3 `LexVFIO` drivers and native storage engines like [LexDB](../../../LEXDB.md) (`lexdb_disk.lxl`), without duplicating checksum or network-chaining complexity in Ring 0.

---

## 3. Verified Live Scaling & Head-to-Head Runtime Performance

- **`Gate NUMA` (2-Node QEMU `-numa` KVM):** Verifies ACPI SRAT + CPUID L3/CCD discovery, strictly disjoint NUMA-local physical RAM pools per core, locality-aware `CLONE_VM` placement, and `/proc/cores` + `/proc/lexkernel` (`numa_nodes`) with `0` leaked frames (`live_pages == 22`).
- **`Gate SMP72` (72-vCPU Live KVM):** Boots **72 online vCPUs** (`71` APs) past the 64-core boundary with 4-word `CoreMask[4]u64`, adaptive `64`-slot SPSC rings (`ring_slots=64`), 8-byte `inboundPending` scans, `72` `/proc/cores` entries, cross-core futexes and targeted TLB shootdowns (`live_pages == 22`).
- **Unmodified Runtimes vs. Linux 7.3.6 (Fixed 3.8 GHz KVM):** Across the 8-runtime benchmark suite ([`run_runtimes_vs_linux.py`](../../kernel-poc/benchmarks/run_runtimes_vs_linux.py) — full table in [Linux Binary Compatibility](linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz)), unmodified **`.NET 10.0.14` Kestrel beats Linux `7.3.6` (`1.15×` faster workload, `1.03×` faster total VM)** and **OpenJDK 21 LTS** runs at `1.14×` Linux workload time.

---

## 4. Trade-Offs & Boundaries

- **Shared-nothing multi-process preference:** Like Lexell itself, LexKernel performs best with shared-nothing worker processes (`SO_REUSEPORT` / per-core workers) rather than dozens of threads mutating one shared anonymous heap across NUMA nodes.
- **Ring-3 `ext4` trade-offs:** Keeping `ext4` in Ring-3 `lexfsd` isolates filesystem crashes and bounds cache RAM deterministically, while workloads doing heavy small-file write storms (`PostgreSQL 18.7`, `Python 3.14` `sqlite3`) still trail Linux's in-kernel VFS page cache (see [Linux Binary Compatibility](linux-compatibility.md#2-head-to-head-runtime-benchmarks-vs-linux-736-fixed-38-ghz)).

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
python3 lexell/kernel-poc/benchmarks/run_runtimes_vs_linux.py
```

*Next: [Hardware-Fenced User-Space Drivers (`LexVFIO`), Generic Resource Manager & Crash-Safe `ext4` Storage (`lexfsd`) →](userspace-drivers-and-storage.md)*
