# Zero-Downtime Reliability: FRR, FFDC, Shadow Pairs & Live Hot-Swap

*[← Back to LexKernel Overview](../../../LEXKERNEL.md)*

Most modern server stacks treat operating system crashes and kernel upgrades as unavoidable facts of life — compensating with load balancers, redundant clusters, and rolling reboots. LexKernel borrows three battle-tested ideas from IBM z/OS and Tandem NonStop so individual servers stay up through both **software faults** and **kernel upgrades**.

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

## 2. Tandem-Style Shadow Process Pairs (`ENCLAVE_F_SHADOW_PAIR`)

Even when the OS survives a task crash, a mission-critical stateful service still wants instant failover. LexKernel builds Tandem NonStop-style process pairs directly into the kernel's completion ring:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../docs/charts/lexkernel-shadow-pairs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../../docs/charts/lexkernel-shadow-pairs-light.svg">
  <img alt="Tandem-style shadow process pairs diagram showing Core 1 primary teeing OP_SHADOW_CQE checkpoints over lock-free Ring1To0 to Core 0 hot standby and promoting with 0 ms tick failover on crash" src="../../docs/charts/lexkernel-shadow-pairs-light.svg">
</picture>

1. A primary service on Core 1 sets the `ENCLAVE_F_SHADOW_PAIR` flag via `SYS_LEXELL_SET_ENCLAVE (452)`.
2. Every completion posted to the primary's ring is **deterministically teed** (`OP_SHADOW_CQE`) across a lock-free SPSC ring to a hot standby replica on Core 0 waiting in `SYS_LEXELL_SHADOW_RECV (455)`.
3. If the primary suffers a fatal Ring-3 fault (`#PF`, `#GP`, `#UD`) or a Ring-0 FRR soft-trap, Core 1 immediately pushes `OP_SHADOW_PROMOTE` before tearing down the primary.
4. The standby on Core 0 promotes to primary with the exact last committed sequence number — verified live on KVM (**Gate 19A**) with **`failover_ms=0`**.

---

## 3. Top-of-Loop Per-Core Live Kernel Hot-Swap (`SYS_LEXELL_KEXEC_CORE`)

Every time a LexKernel core enters `scheduleNext`, two architectural guarantees hold:
1. **Its single 16 KiB kernel stack is 100% empty.** No function frames from old kernel code exist anywhere on the core.
2. **100% of kernel state lives in `CoreLocal` with zero raw function pointers** (verified automatically by `verify_abi.py`) and an explicit `schemaVersion: u32`.

That makes live kernel upgrades remarkably simple and deterministic:
1. Map the newly compiled `kernel_v2.elf` into higher-half memory (`0xffffffff82000000`), visible immediately across every process's shared upper-half PML4.
2. Validate the `HotSwapHeader` magic (`"LXLHSWAP"`) and confirm `expectedSchemaVersion == core.schemaVersion`.
3. Send `OP_HOTSWAP_CORE` to Core 1 (and other APs). Each core waits until its stack is empty, updates its `MSR_LSTAR` to `v2`'s `syscall_entry`, sends `OP_HOTSWAP_ACK`, and jumps into `v2`'s `scheduleNext` with the exact same `CoreLocal`.
4. Core 0 patches the shared IDT timer/VirtIO vectors (`0x20`, `0x30`), updates its own `MSR_LSTAR`, and jumps into `v2` — returning `0` to the calling process with its PID, memory, open files, and active pipes completely untouched.

Verified live on KVM (**Gate 19B**): a running process observed `uname().release` transition from `"0.1.0-shared-nothing"` to `"0.2.0-hotswap-v2"` while a forked child streamed 64 pipe chunks across the upgrade with **0 dropped bytes and 0 leaked user frames**.

---

*Next: [Zero-Lock Performance: Shared-Nothing Cores, WLM Enclaves, Channel Programs & Page Grants →](ZERO_LOCK_PERFORMANCE.md)*
