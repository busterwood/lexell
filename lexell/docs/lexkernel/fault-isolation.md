# Task-Only Fault Isolation (`FRR` / `FFDC`) & Tandem-Style Shadow Pairs

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

In a monolithic C kernel, hundreds of threads mutate shared global structures under nested spinlocks. When an unexpected bounds bug or null dereference fires inside a syscall path, the kernel cannot tell which locks are half-mutated — so its only safe choice is `panic()`, crashing the entire physical machine and every tenant on it.

LexKernel borrows **Functional Recovery Routines (`FRR`)** and **First-Failure Data Capture (`FFDC`)** from IBM z/OS, and **Shadow Process Pairs** from Tandem NonStop, so a software fault stops **one request** instead of the server.

---

## 1. Functional Recovery (`FRR`) & The `inCommitSection` Fence

Because LexKernel is written in memory-safe [Lexell](../../../README.md) (bounds-checked slices, checked integer overflow, `Option` instead of nulls) and **Core N shares zero pointers and zero locks with Core M**, almost every syscall prepares work against isolated task state before committing a brief table update:

```mermaid
flowchart TD
    trap["Ring-0 Checked Trap / Assertion<br/>(bounds check, integer overflow, invariant)"] --> check{"In user task context AND<br/>inCommitSection == 0?"}
    check -->|"No (mid-mutation or boot/idle)"| halt["Flush FFDC + Fence Core Cleanly<br/>([FFDC TAINTED] — 0 silent corruption)"]
    check -->|"Yes (safe pre-commit syscall work)"| ffdc["1. Write binary FfdcRecord into CoreLocal.ffdc<br/>(tick, core, syscall, QoS, RIP, file:line, msg)"]
    ffdc --> clean["2. Terminate ONLY the faulting task (TCB)<br/>• Bump 16-bit TCB generation<br/>• Close FDs & pipes (clean EOF)<br/>• Free all user pages (0 leaked frames)<br/>• Notify parent wait4 with SIGABRT"]
    clean --> unwind["3. lxl_recover_to_scheduler<br/>Reset RSP to top of empty 16 KiB stack"]
    unwind --> sched["4. Resume all surviving tasks on Core N<br/>(inspect live via: cat /proc/ffdc)"]

    classDef cRed fill:#b91c1c,stroke:#991b1b,color:#ffffff
    classDef cAmber fill:#d97706,stroke:#b45309,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class trap,halt cRed
    class check cAmber
    class ffdc,clean,unwind cBlue
    class sched cGreen
```

### Instant diagnostics without "reproduce with debug logging" (`FFDC`)
Every core keeps a pre-allocated 16-slot binary `FfdcRing`. On the very first fault, the exact Lexell file, line number, syscall ID, task PID/generation, and user `RIP` are captured in nanoseconds and readable immediately via `/proc/ffdc`:

```text
$ cat /proc/ffdc
seq=0 core=0 tick=3 trap=3 qos=2 pid=2 gen=0 sys=459 rip=0x0000000000401e9d where=sched.lxl:1353 msg=index out of range
```

*(As seen in [LexPlex Canary Rollouts](../lexplex/fleet-upgrades-and-ops.md), `/proc/ffdc` also drives automatic `1.6 ms` kernel rollbacks if a new kernel image ever trips a single FRR trap in production.)*

---

## 2. Tandem-Style Shadow Process Pairs (`ENCLAVE_F_SHADOW_PAIR`)

Isolating a crash to one process keeps the server alive, but critical stateful workers also want sub-millisecond continuity:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-shadow-pairs-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-shadow-pairs-light.svg">
  <img alt="Tandem-style shadow process pairs diagram showing Core 1 primary mirroring completion ring entries over a lock-free queue to a Core 0 hot standby for sub-millisecond failover" src="../charts/lexkernel-shadow-pairs-light.svg">
</picture>

1. A primary worker on Core 1 registers `ENCLAVE_F_SHADOW_PAIR` (`SYS_LEXELL_SET_ENCLAVE = 452`).
2. Every completion posted to the primary's ring is deterministically teed (`OP_SHADOW_CQE`) across a lock-free SPSC queue to a warm standby process on Core 0 parked in `SYS_LEXELL_SHADOW_RECV (455)`.
3. If the primary hits either a user-space crash (`SIGSEGV` / `#GP`) or a Ring-0 FRR trap, Core 1 emits `OP_SHADOW_PROMOTE` during task teardown.
4. The standby on Core 0 takes over at the exact last committed sequence number within **the same scheduler tick (`failover_ms = 0`)**.

---

## 3. Trade-Offs & Boundaries

- **Mid-commit safety fence (`inCommitSection == 1`):** LexKernel never gambles with half-written core tables. Around brief in-place slab/table mutations, kernel code sets `CoreLocal.inCommitSection = 1`. If an assertion ever fired inside that narrow window, LexKernel flushes FFDC and cleanly fences that core (`[FFDC TAINTED]`) rather than resuming potentially inconsistent state.
- **Single-machine vs. hardware power loss:** Cross-core Shadow Pairs protect against software/task crashes in `< 1 ms` on one host; pair with [LexPlex `FenceOnLeaseExpiry`](../lexplex/failover-and-partitions.md) for `2–4 ms` cross-server failover when an entire physical blade loses power.

---

## 4. Verified Live Telemetry (Gates 15, 19A & 33)

- **Gates 15 & 33 (`FRR` + `inCommitSection`):** Injected Ring-0 index-out-of-bounds traps and panics cleanly killed only the offending task (`SIGABRT`, downstream pipe `EOF`, `0` leaked physical frames, `live_pages == 22`) while sibling processes continued uninterrupted; injected mid-commit traps deterministically fenced the core with `[FFDC TAINTED]`.
- **Gate 19A (Shadow Pair Promotion):** Hard crash of Core 1 primary promoted Core 0 hot standby at the exact sequence boundary with **`failover_ms = 0`**.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
```

*Next: [End-to-End WLM SLA Priority & Reserved Hardware Disk Headroom →](sla-scheduling.md)*
