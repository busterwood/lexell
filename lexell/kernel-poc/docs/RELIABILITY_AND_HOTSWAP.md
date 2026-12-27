# Zero-Downtime Reliability: FRR, FFDC, Ring-3 `lexinit` Supervision & Live Hot-Swap

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Most modern server stacks treat operating system crashes and kernel upgrades as unavoidable facts of life — compensating with load balancers, redundant clusters, and rolling reboots. LexKernel combines **Ring-0 `FRR`/`FFDC`**, **Ring-3 `lexinit` supervision** (heartbeat watchdogs, crash-loop breakers & sibling guardian), and **millisecond live kernel hot-swap** so individual servers stay up through both **software faults** and **kernel upgrades** while keeping failover policy out of Ring 0.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-frr-hotswap-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-frr-hotswap-light.svg">
  <img alt="Visual diagram showing how LexKernel's single empty 16 KiB stack per core unlocks both FRR stack-unwind fault recovery and zero-reboot top-of-loop live kernel hot-swap" src="../../docs/charts/lexkernel-frr-hotswap-light.svg">
</picture>

---

## 1. Functional Recovery (FRR) & First-Failure Data Capture (FFDC)

### Why Linux panics on a minor bug
In Linux, kernel code runs on hundreds of concurrent threads sharing one mutable C heap and holding nested spinlocks and mutexes. If a bug triggers inside an `ioctl` or filesystem path, the kernel cannot safely unwind the thread without risking corrupted shared state or permanently stuck locks — so it panics the entire machine.

### How LexKernel recovers in microseconds
In LexKernel, **Core N shares zero pointers and zero locks with any other core**, and executes on a **single 16 KiB stack** with zero kernel heap allocations. When a checked array bounds error, integer overflow, or kernel assertion fires while servicing a user task:

```mermaid
flowchart TD
    trap["Ring-0 Checked Trap / Panic<br/>(bounds error, overflow, assert)"] --> check{"In user task context<br/>and not already in recovery?"}
    check -->|"No (early boot / idle / double-fault)"| halt["Safe Core Halt<br/>(UART diagnostic)"]
    check -->|"Yes (activeIdx != 0xff)"| ffdc["1. Capture FfdcRecord into CoreLocal.ffdc<br/>(tick, syscall, RIP, RSP, file:line, reason)"]
    ffdc --> clean["2. Kill ONLY the faulting TCB<br/>• Bump 16-bit generation counter<br/>• Close FDs & pipes (downstream gets EOF)<br/>• Reclaim user pages (0 leaked frames)<br/>• Wake parent wait4 with SIGABRT"]
    clean --> unwind["3. lxl_recover_to_scheduler<br/>RSP = core.kernelRsp (empty 16 KiB stack)"]
    unwind --> sched["4. Resume scheduling all surviving tasks<br/>(inspect anytime via: cat /proc/ffdc)"]

    classDef cRed fill:#b91c1c,stroke:#991b1b,color:#ffffff
    classDef cAmber fill:#d97706,stroke:#b45309,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class trap,halt cRed
    class check cAmber
    class ffdc,clean,unwind cBlue
    class sched cGreen
```

**No "please reproduce with debug logging enabled":** Because the very first failure writes a structured binary snapshot directly into the core's static 16-entry `FfdcRing`, operators can inspect the exact failing source file, line number, syscall number, QoS class, and user `RIP` immediately from user space:

```text
$ cat /proc/ffdc
seq=0 core=0 tick=3 trap=3 qos=2 pid=2 gen=0 sys=459 rip=0x0000000000401e9d where=sched.lxl:1353 msg=index out of range
seq=1 core=0 tick=5 trap=12 qos=2 pid=3 gen=2 sys=459 rip=0x0000000000401e9d where=sched.lxl:1357 msg=test frr
```

---

## 2. Ring-3 Supervision: `lexinit` Watchdog, Crash-Loop Breaker & Sibling Guardian

Even when the OS survives a task crash via Ring-0 FRR/FFDC, single-host daemons need stall detection, bounded restart policies, and supervisor self-monitoring. Rather than bloating Ring 0 with failover policy, LexKernel runs supervision strictly in Ring 3 (`userspace/lexinit.lxl`, **`0` Ring-0 LOC**):

1. **Per-Service Heartbeat Watchdog (`watchdog_ms`):** Supervised services update their heartbeat file (`LEXINIT_WATCHDOG_PATH`). If a worker hangs or misses its deadline, `lexinit` escalates through `SIGTERM → SIGKILL → respawn` automatically.
2. **Crash-Loop Circuit Breaker (`max_restarts` / `restart_window_ms`):** Halts runaway crash loops cleanly inside the configured window instead of burning CPU in an infinite respawn storm.
3. **Atomic `/run/lexinit/status`:** Exposes live per-service health, restart counts, and watchdog state via atomic rename so monitors never observe torn files.
4. **Mutual-Supervision Sibling Guardian (`lexinit --guardian`):** Watches PID 1 `lexinit` itself and writes `guardian.alert` on supervisor loss — verified end-to-end by `test_lexdesk_lexinit.py`.

*(For multi-server failover across physical power loss, pair single-host `lexinit` supervision with LexPlex `FenceOnLeaseExpiry` for `2–4 ms` cross-node hot-standby promotion.)*

---

## 3. Top-of-Loop Per-Core Live Kernel Hot-Swap (`SYS_LEXELL_KEXEC_CORE`)

Every time a LexKernel core is at the top of `scheduleNext`, two things hold:
1. **Its 16 KiB kernel stack is empty.** No frame of the old kernel is on it.
2. **The kernel's state is in `CoreLocal` and in frames from its pool, with no function pointers and no stored string literals.** A new kernel reads it where it is. `/proc/lexkernel` says the version, the number of swaps, the schema, and why the last swap was refused (`kernel_ver`, `hotswaps`, `schema`, `swap_refused`).

So the running kernel can be replaced, any number of times, while programs run:
1. **Stage.** Core 0 checks the whole image and copies it into frames and page tables of its own. Nothing is copied over the running kernel. A refusal here (`-EINVAL`, or `-ENOMEM`) frees it all, says why on the serial console, and changes nothing.
2. **Hold.** Each core is asked to stop at the top of its scheduler, where nothing is half done. If not all have stopped within 2 s, they are let go (`-ETIMEDOUT`).
3. **Switch.** In a trampoline outside every image, with interrupts off, core 0 points the eight page directory entries of `0xffffffff82000000` to `0xffffffff83000000` at the new frames. Every core flushes its whole TLB and enters the new kernel.
4. **Enter.** Each core writes the vectors and loads the interrupt table. Core 0 frees the old image's frames. The call returns `0` in the new kernel, to a process with its memory, files and pipes as they were.

**What is refused.** An image is taken only if its header has version 4, the state mark of the running kernel and the flag that it writes its own interrupt vectors. The mark is a hash, computed when a kernel is built (`scripts/state_mark.py`), of the layouts of everything a kernel reads from memory it did not make. It covers layouts, not meanings: a field that keeps its type and gets another meaning has to be seen by a person. Kernels built before this have no mark, so **going from them to this one needs a reboot**.

**No way back after the switch.** The old image's frames are freed. Going back is another upgrade, to the former image.

**What it costs.** While it swaps, the memory of one more image (about 2.7 MiB). From the first swap on, two pages and one page table. In QEMU/KVM (virtual-only numbers), all cores are stopped together for 7 to 100 us, and the calling program is busy for 2 to 4 ms, most of it staging while the other cores run.

`tests/test_kvm_e2e.py --only 19c` takes a kernel through three swaps and three refused images on 1 and 4 cores, with programs computing, forking, writing with `fsync`, holding file locks and talking over TCP; `e2fsck` is clean afterwards.

---

*Next: [Zero-Lock Performance: 255-Core NUMA Islands, EEVDF WLM & `LexRing` I/O →](ZERO_LOCK_PERFORMANCE.md)*
