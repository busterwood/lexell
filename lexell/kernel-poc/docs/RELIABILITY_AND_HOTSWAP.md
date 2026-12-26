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

Every time a LexKernel core enters `scheduleNext`, two architectural guarantees hold:
1. **Its single 16 KiB kernel stack is 100% empty.** No function frames from old kernel code exist anywhere on the core.
2. **100% of kernel state lives in `CoreLocal` (`45,472 B <= 64 KiB`, `CORE_SCHEMA_V3`) + boot-carved slabs with zero raw function pointers** (verified automatically by `verify_abi.py`) and an explicit `schemaVersion: u32`. Live kernel version, hot-swap counter, and schema are readable via `/proc/lexkernel` (`kernel_ver`, `hotswaps`, `schema`).

That makes live kernel upgrades remarkably simple and deterministic:
1. Map the newly compiled `kernel_v2.elf` into higher-half memory (`0xffffffff82000000`), visible immediately across every process's shared upper-half PML4.
2. Validate the `HotSwapHeader` magic (`"LXLHSWAP"`) and confirm `expectedSchemaVersion == core.schemaVersion`.
3. Send `OP_HOTSWAP_CORE` to Core 1 (and other APs). Each core waits until its stack is empty, updates its `MSR_LSTAR` to `v2`'s `syscall_entry`, sends `OP_HOTSWAP_ACK`, and jumps into `v2`'s `scheduleNext` with the exact same `CoreLocal`.
4. Core 0 updates its own `MSR_LSTAR` and jumps into `v2` — returning `0` to the calling process with its PID, memory, open files, and active pipes completely untouched.
5. Every core writes all of the shared IDT from `v2`'s own list of vectors as it enters `v2`, with interrupts off: exceptions, timer, wake-up IPI and device interrupts. No vector is left leading into the old kernel. The writes are the same on every core, and each gate changes by aligned 8-byte stores, so a core that takes an interrupt meanwhile gets the old handler or the new one.

An image that does not write its own vectors says so by the flag it lacks in its header (`+48`). The running kernel refuses it (`-EINVAL`, with the reason on the serial console) before it changes anything. Kernels built before this cannot be swapped or rolled back to.

Verified live on KVM (**Gate 19B**): a running process observed `uname().release` transition from `"0.1.0-shared-nothing"` to `"0.2.0-hotswap-v2"` while a forked child streamed 64 pipe chunks across the upgrade with **0 dropped bytes and 0 leaked user frames**.

---

*Next: [Zero-Lock Performance: 255-Core NUMA Islands, EEVDF WLM & `LexRing` I/O →](ZERO_LOCK_PERFORMANCE.md)*
