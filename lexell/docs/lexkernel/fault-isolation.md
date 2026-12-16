# Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

In a monolithic C kernel, hundreds of threads mutate shared global structures under nested spinlocks. When an unexpected bounds bug or null dereference fires inside a syscall path, the kernel cannot tell which locks are half-mutated — so its only safe choice is `panic()`, crashing the entire physical machine and every tenant on it.

LexKernel combines **Functional Recovery Routines (`FRR`)** and **First-Failure Data Capture (`FFDC`)** in Ring 0 with **Ring-3 `lexinit` supervision** (heartbeat watchdogs, crash-loop breakers, and a mutual-supervision sibling guardian) so a software fault stops **one request** instead of the server, while keeping failover policy cleanly out of Ring 0.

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

## 2. Ring-3 Supervision: `lexinit` Heartbeat Watchdog, Crash-Loop Breaker & Sibling Guardian

Isolating a crash to one task keeps the kernel alive; keeping single-host services healthy without bloating Ring 0 belongs in **Ring-3 supervision** (`userspace/lexinit.lxl`, **`0` Ring-0 LOC**):

- **Per-Service Heartbeat Watchdog (`watchdog_ms`):** Supervised services touch the heartbeat path exposed via `LEXINIT_WATCHDOG_PATH`. If a service deadlocks or stops beating within `watchdog_ms`, `lexinit` escalates cleanly through `SIGTERM → SIGKILL → respawn` to recover stalled workers automatically.
- **Crash-Loop Circuit Breaker (`max_restarts` / `restart_window_ms`):** Prevents runaway restart storms by tripping a bounded breaker when a service fails repeatedly inside its configured window, rather than burning CPU in an infinite respawn loop.
- **Atomic Live Status (`/run/lexinit/status`):** Publishes atomic supervision snapshots so operators and probes inspect service state, restart counts, and watchdog status without partial reads.
- **Mutual-Supervision Sibling Guardian (`lexinit --guardian`):** A dedicated sibling guardian monitors PID 1 `lexinit` itself and writes `guardian.alert` on supervisor failure, closing the single-host supervision loop entirely in user space.

*(For multi-server resilience when an entire physical host loses power, pair Ring-3 `lexinit` with [LexPlex `FenceOnLeaseExpiry`](../lexplex/failover-and-partitions.md) for `2–4 ms` cross-server hot-standby failover.)*

---

## 3. Trade-Offs & Boundaries

- **Mid-commit safety fence (`inCommitSection == 1`):** LexKernel never gambles with half-written core tables. Around brief in-place slab/table mutations, kernel code sets `CoreLocal.inCommitSection = 1`. If an assertion ever fired inside that narrow window, LexKernel flushes FFDC and cleanly fences that core (`[FFDC TAINTED]`) rather than resuming potentially inconsistent state.
- **Single-machine vs. hardware power loss:** Ring-0 `FRR`/`FFDC` + Ring-3 `lexinit` watchdogs and guardians keep single-host software faults isolated and self-healing without kernel policy bloat; pair with [LexPlex `FenceOnLeaseExpiry`](../lexplex/failover-and-partitions.md) for `2–4 ms` cross-server failover when an entire physical blade loses power.

---

## 4. Verified Live Telemetry (Gates 15 & 33 + `test_lexdesk_lexinit.py`)

- **Gates 15 & 33 (`FRR` + `inCommitSection`):** Injected Ring-0 index-out-of-bounds traps and panics cleanly killed only the offending task (`SIGABRT`, downstream pipe `EOF`, `0` leaked physical frames, `live_pages == 22`) while sibling processes continued uninterrupted; injected mid-commit traps deterministically fenced the core with `[FFDC TAINTED]`.
- **Ring-3 Supervision (`test_lexdesk_lexinit.py`):** Verified per-service `watchdog_ms` stall recovery (`SIGTERM → SIGKILL → respawn`), `max_restarts`/`restart_window_ms` crash-loop breaking, atomic `/run/lexinit/status`, and mutual-supervision `lexinit --guardian` + `guardian.alert`.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
python3 lexell/kernel-poc/tests/test_lexdesk_lexinit.py
```

*Next: [End-to-End WLM EEVDF Scheduling, IPC Weight Donation & Reserved SSD Headroom →](sla-scheduling.md)*
