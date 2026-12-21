# LexKernel Power Management Plan: Tickless `TSC-Deadline`, `MWAIT` C-States & Hardware P-States

**Target Audience:** Autonomous Coding Agent & Systems Engineers  
**Hardware Baseline:** `x86-64-v3` (Intel Haswell+ / AMD Excavator+, Zen 2/3/4/5, Raptor Lake+)  
**Core Mandate:** Achieve server and desktop power efficiency and maximum single-core thermal turbo headroom in **~200–250 LOC of pure GPR Ring-0 code**—eliminating the 1,000 Hz periodic timer wakeup tax (`0` wakeups on idle cores) without introducing background governor threads or an in-kernel ACPI AML bytecode interpreter.

---

## 1. Motivation: Why Server & Desktop Power Management Matters Right Now

Currently, `LexKernel` configures each core's local x2APIC timer in **1 ms periodic mode (`1,000 Hz`, vector `0x20`)** and idles via shallow `sti; hlt` (`C1`). Even when a core has zero runnable tasks and zero in-flight I/O:
1. **1,000 Hz Spurious Wakeup Tax:** Every idle core wakes up 1,000 times per second just to increment `CoreLocal.ticks` and return to `hlt`, burning idle watts in cloud VMs, laptops, and homelabs.
2. **Lost Thermal Turbo Headroom on Active Cores:** Modern Intel and AMD processors share a package-level power and thermal budget across cores. Cores sitting in shallow `C1` with 1 ms wakeups cannot drop into power-gated **`C6` deep sleep**, starving active `LexDB` / `LexUI` cores of the extra 400–800 MHz single-core turbo boost headroom!
3. **Zero Governor Threads Allowed:** Linux runs complex kernel governor threads (`schedutil`, `cpufreq`) adjusting frequencies every few milliseconds. On `x86-64-v3` silicon, **the CPU hardware itself scales voltage and frequency in microseconds (`Intel HWP` / `AMD CPPC`)** once Ring 0 enables a single MSR—fitting our zero-thread architecture cleanly.

---

## 2. Pillar 1: Tickless Timekeeping via Invariant `RDTSC` + One-Shot `TSC-Deadline`

### Replacing `CoreLocal.ticks` Interrupt Counters with Invariant TSC
On `x86-64-v3`, the Time Stamp Counter (`RDTSC` / `RDTSCP`) is **invariant** (`CPUID.80000007H:EDX[8] == 1`): it ticks at a constant crystal/reference rate across all C-states (`C0..C6`), P-states, and turbo frequencies, and is synchronized across cores from reset.

1. **Boot-Time TSC Calibration (`lib/arch.lxl` / `kernel/boot.lxl`):**
   * Query `CPUID` leaf `0x15` (TSC/core crystal clock ratio) and leaf `0x16` (processor base frequency MHz) first.
   * Fallback (for QEMU/KVM without leaf `0x15` or older Zen): check KVM paravirt `CPUID` leaf `0x40000010` (`tsc_khz` in `EAX`—supported by default on QEMU/KVM!), and if absent, calibrate `RDTSC` over a 10 ms ACPI PM Timer (`FADT` port) or PIT Channel 2 window once on Core 0 at boot.
   * Store `pub tscPerUs: u64` and `pub tscPerMs: u64` in `CoreLocal` (`const`-like read-only after boot).
2. **O(1) Monotonic Clock Reads (`nowMs` / `nowNs`):**
   * Replace `CoreLocal.ticks` reads in `clock_gettime`, `gettimeofday`, `/proc/uptime`, and WLM deadline checks with `arch.rdtsc() / core.tscPerMs` (or fast fixed-point shift-multiply `(rdtsc() * mult) >> shift` to avoid 64-bit `DIV` in hot paths!).

### Switching Local x2APIC Timer from Periodic (`0x20000`) to `TSC-Deadline` (`0x40000`)
All `x86-64-v3` CPUs (and QEMU `-cpu host` / `-cpu Haswell,+tsc-deadline`) support **`IA32_TSC_DEADLINE` (`MSR 0x0000_06E0`)** (`CPUID.01H:ECX[24] == 1`):

1. **Initialization (`arch.initX2ApicTscDeadlineTimer(vector: byte)`):**
   * Configure `MSR_X2APIC_LVT_TMR (0x832)` with mode bits `[18:17] = 0b10` (`0x0004_0000` = **TSC-Deadline mode**) + `vector` (`0x20`).
   * Serialize with `mfence` / `lfence` (or `wrmsr` ordering in x2APIC mode) before writing the first deadline to `MSR_IA32_TSC_DEADLINE (0x6E0)`.
   * *(Fallback safety: if running under a custom QEMU CPU model lacking `CPUID.01H:ECX[24]`, fall back cleanly to x2APIC **One-Shot mode** `[18:17] = 0b00` writing `MSR_X2APIC_INIT_CNT = 0x838`).*
2. **Dynamic Next-Event Programming (`programNextTimerInterrupt` in `kernel/sched.lxl`):**
   * **Case A — Multiple Runnable Tasks on Core (`readyCount >= 1` while resuming a task):** Program `IA32_TSC_DEADLINE = nowTsc + core.tscPerMs` (standard 1 ms preemption quantum) or the earliest `SleepUntil` / `epoll_wait` / `futex` timeout if sooner.
   * **Case B — Single Runnable Task & Zero Pending Timers (Optional No-Hz Full):** If only 1 task is runnable on the core and no other task or timer is waiting, you can stretch the quantum to `10–50 ms` (or disarm entirely for dedicated pinned `LexDB` workers!) so Ring 3 runs with **zero** timer-interrupt jitter!
   * **Case C — Core Going Idle (`readyCount == 0` in `scheduleNext`):**
     * Scan active timer deadlines (`earliestWakeTsc`).
     * **If no task has a timer pending (`earliestWakeTsc == 0`):** Write **`0` to `MSR_IA32_TSC_DEADLINE` (disarms the timer completely!)**. The core sleeps indefinitely with **0 timer interrupts/sec** until an external hardware MSI-X IRQ (`virtio`, `nvme`, `e1000e`, `xhci`, keyboard) or cross-core wake event arrives!
     * **If a timer is pending (`earliestWakeTsc > nowTsc`):** Write `earliestWakeTsc` to `MSR_IA32_TSC_DEADLINE`. The core sleeps uninterrupted right up to the exact microsecond that timer expires.

---

## 3. Pillar 2: Deep Idle C-States (`MWAIT`) & Zero-IPI SPSC Wakeups

### Why `MONITOR` / `MWAIT` Fits Our Shared-Nothing SPSC Rings Uniquely Well
With periodic 1 ms ticks gone, an idle core sleeping indefinitely in `hlt` or `mwait` must wake up immediately when **another core pushes a message onto its inbound `SpscRing`** (or when user space kicks `lexring`)!

Look at what `MONITOR` + `MWAIT` (`CPUID.01H:ECX[3]`) gives us on bare metal:
1. **Deeper Package C-States (`C3` / `C6`) Than `HLT`:** Passing target C-state hints in `EAX` to `mwait` (`ECX = 1` to allow wake-on-masked-interrupt / `sti; mwait`) lets physical Intel/AMD cores enter deep power-gated `C6` sleep, unlocking maximum thermal turbo boost on active sibling cores.
2. **Sub-Microsecond Cache-Line Wakeup (Zero IPI Required on Single Socket!):** If Core 1 executes `monitor` on `&rxFromCore0.head` (its inbound SPSC ring producer cache line!) and checks `rxFromCore0.head == rxFromCore0.tail` before executing `mwait`, **the instant Core 0 writes `rxFromCore0.head = h + 1`, the CPU's cache-coherency snooper wakes Core 1 out of `mwait` automatically in hardware without Core 0 even sending an APIC IPI!**

### Safe Implementation Pattern (Works Identically on Bare Metal & KVM)
> **KVM Virtualization Note:** By default, QEMU/KVM intercepts or disables `MONITOR`/`MWAIT` in guest `CPUID` (`CPUID.01H:ECX[3] == 0`) unless `-overcommit cpu-pm=on` is passed. Therefore, combine **an explicit wake-needed flag + x2APIC IPI doorbell** with **optional `MWAIT` C-state entry** when `CPUID.01H:ECX[3] == 1`!

1. **Add `consumerSleeping: u32` on the Ring Wake Line + Per-Core `CorePeerTable.wakeSeq` Doorbell:**
   * `SpscRing` keeps producer (`head`/`cachedTail`), consumer (`tail`/`cachedHead`), and shared sleep/wake control on three separate 64-byte cache lines, so a producer push never invalidates the consumer's hot index line. Sleep states are `0 = awake`, `1 = HLT` (IPI wake), `2 = MWAIT` (doorbell wake).
   * Before Core $N$ goes idle in `scheduleNext`:
     1. Sample the current `CorePeerTable.wakeSeq` value, then set every inbound ring's `consumerSleeping` to `SLEEP_MWAIT` (or `SLEEP_HLT` when `MWAIT` or the peer table is unavailable). Set `ctrl[0].kernelAwake = 0` for `lexring`.
     2. Issue `arch.mfence()` (ensures the sleep state is visible before re-reading `SpscRing.head` and `lexring.sqTail`—prevents lost-wakeup races!).
     3. Re-check all inbound `SpscRing` heads/`inboundPending` and `lexring.sqTail`. If any work arrived, set `consumerSleeping = 0` and loop immediately without sleeping!
     4. Otherwise program `IA32_TSC_DEADLINE` to `earliestWakeTsc` (or `0` if none). For `SLEEP_MWAIT`, arm `MONITOR` on `wakeSeq`, compare it to the sampled value (if it changed, return without waiting), and execute `sti; mwait` with `ECX = 1`. For `SLEEP_HLT`, execute `sti; hlt`.
2. **Producer Cross-Core Doorbell (`SpscRing.tryPush` + Wake Check):**
   * After Core $A$ advances `r.head = h +% 1` on `Ring[A -> B]`, issue `mfence`, then load `consumerSleeping`.
   * **Only if `consumerSleeping != 0`:** Clear it to `0`. If it was `SLEEP_MWAIT` and `consumerWakeSeqPtr != 0`, bump the target core's `wakeSeq` doorbell (one plain release store; `MONITOR` wakes on the cache-line write without an IPI). Otherwise send the x2APIC **IPI** (`MSR_X2APIC_ICR` vector `0x21 = IPI_WAKE_VECTOR`, empty ISR + EOI).
   * The monitor arm → wakeSeq check → `mwait` sequence closes the race with a sender that pushes between the receiver's recheck and `mwait`: a store before `MONITOR` is seen by the post-`MONITOR` load, and a store after it triggers the monitor.
   * Under load, `consumerSleeping` is `0`, so `tryPush` sends **0 IPIs**; when Core $B$ is sleeping ticklessly with its APIC timer disarmed (`IA32_TSC_DEADLINE = 0`), Core $A$'s doorbell wakes it in hardware, with the IPI fallback covering HLT and CPUs without usable `MONITOR`/`MWAIT`. On the 2-core path (`SLEEP_MWAIT_RING`), the single inbound ring's `head` is monitored directly, so the producer's existing `head` store is the wake event and the extra `wakeSeq` doorbell write is skipped; multi-peer rings retain the central doorbell.
   * Full-ring producer backpressure uses the same hybrid wait in `SpscRing.pushSpin`: 32 `pause` retries, then `MONITORX`/`UMONITOR` on the consumer `tail` line, recheck, and a bounded 10 µs `MWAITX`/`UMWAIT` C0 slice. Boot CPUID selects AMD `MWAITX` or Intel `WAITPKG` (`wait=` in the tickless boot line); the `PAUSE` loop remains the fallback.
3. **`arch.enterIdle` Dispatch (`lib/arch.lxl`):**
   * At boot, detect `hasMwait = (cpuid(1).ecx & (1 << 3)) != 0` and inspect `CPUID` leaf `0x05` supported C-substates.
   * If `hasMwait` and expected sleep duration `> 200 µs` (deep sleep break-even threshold): enter deep C-state via `monitor` + `sti; mwait` (`EAX = 0x20` for `C3` / `0x50` for `C6` when leaf `0x05` reports support).
   * If expected sleep duration `< 200 µs` or `!hasMwait` (default KVM guest): execute fast `sti; hlt` (`C1`, `< 1 µs` exit latency so `suite3_chain` P99 stays razor-sharp!).

---

## 4. Pillar 3: Hardware-Autonomous P-States (`Intel HWP` & `AMD CPPC`)

Do **not** write periodic OS frequency-scaling loops. Let the CPU's internal Power Control Unit (PCU / SMU) scale per-core voltage and frequency autonomously in hardware:

1. **Intel Hardware P-States (`HWP`, Skylake+):**
   * Check `CPUID.06H:EAX[7] == 1` (`HWP` supported).
   * Write `1` to `IA32_PM_ENABLE (MSR 0x770)` to activate autonomous HWP.
   * Read `IA32_HWP_CAPABILITIES (MSR 0x771)` (`Lowest_Performance` in `[31:24]`, `Highest_Performance` in `[7:0]`).
   * Write `IA32_HWP_REQUEST (MSR 0x774)` per core:
     * `Minimum_Performance` = `Lowest`, `Maximum_Performance` = `Highest`,
     * **Energy Performance Preference (`EPP`, bits `[31:24]`):**
       * Default interactive/latency cores: `0x20`–`0x40` (bias toward instant turbo frequency ramp, `< 1 ms` hardware transition!).
       * Dedicated `QOS_BATCH_BG` / power-saver cores (optional WLM tie-in!): `0x80` (balanced energy efficiency).
2. **AMD Autonomous `CPPC` (Zen 2 / Zen 3 / Zen 4+):**
   * Check `CPUID.80000008H:EBX[27] == 1` (Collaborative Processor Performance Control MSR support).
   * Enable `MSR_AMD_CPPC_ENABLE (0xC001_02B1) = 1`, and program `MSR_AMD_CPPC_REQ (0xC001_02B3)` with `[MaxPerf, MinPerf, EPP = 0x20]` matching the Intel HWP profile above.
3. **Graceful No-Op Under VMs:** In QEMU/KVM guests, `CPUID.06H:EAX[7]` and `CPUID.80000008H:EBX[27]` report `0` (the host hypervisor controls physical P-states), so `initHardwarePStates()` cleanly skips MSR writes with zero `#GP` traps.

---

## 5. Pillar 4: Clean System Power-Off & Reboot (Static `FADT`, Zero AML)

Keep system shutdown and reboot 100% AML-free (~40 LOC in `kernel/acpi.lxl`):
1. **Reboot (`SYS_REBOOT` `LINUX_REBOOT_CMD_RESTART`):**
   * First try ACPI `FADT.ResetReg` / `ResetValue` (if `FADT` flags bit 10 `RESET_REG_SUP` is set).
   * Fallback 1: PCI Reset Control Register (`outb(0x0CF9, 0x06)`).
   * Fallback 2: 8042 Keyboard Controller pulse (`outb(0x64, 0xFE)`).
2. **Soft Power-Off (`SYS_REBOOT` `LINUX_REBOOT_CMD_POWER_OFF`):**
   * QEMU/KVM fast exit: `outw(0x604, 0x2000)` (QEMU `q35`/`pc` ACPI PM1a shutdown) and `outw(0xB004, 0x2000)` (Bochs/older QEMU).
   * Bare-metal static `\_S5` scan: locate the 4-byte signature `"_S5_"` inside the raw `DSDT` byte slice (simple ~25-line byte-pattern matcher for the AML `Package` literal following `"_S5_"`—no AML interpreter required!) and write `(SLP_TYPa << 10) | (1 << 13)` (`SLP_EN`) to `FADT.PM1a_CNT_BLK`.

---

## 6. Observability for `htop` & `LexUI` Task Manager (`/proc/stat` & `/proc/lexpower`)

Tickless kernels cannot compute CPU utilization by merely counting 1 ms timer interrupts! Update per-core accounting in `CoreLocal` using `RDTSC` deltas (~6 lines on transitions):

1. Track `pub busyTscTotal: u64`, `pub idleTscTotal: u64`, `pub lastTransitionTsc: u64`, and `pub idleWakeups: u64` inside `CoreLocal`.
2. Right before entering `arch.enterIdle()`, add `now - lastTransitionTsc` to `busyTscTotal`; right on waking from idle (in `scheduleNext` after `enterIdle()` returns), add the slept delta to `idleTscTotal` and increment `idleWakeups += 1`.
3. Expose exact `busy` vs. `idle` `USER_HZ` (1/100s `jiffies`) in **`/proc/stat`** so unmodified Linux `htop` displays **0.0% CPU** when idle and accurate per-core utilization bars under load—and expose `idleWakeups/sec`, `tscMHz`, `cStateMode`, and `hwpEnabled` in **`/proc/lexkernel`** so your graphical `LexUI` Task Manager can prominently display **`Idle Wakeups: 0 / sec`**!

---

## 7. Implementation Sequence & Verification Gates

Execute this **after** the Ring-3 `ext2` migration, P99 `SYS_LEXELL_KICK` fix, and `htop` `/proc` virtual files are green:

1. **Step 1 — Invariant `RDTSC` Clock & Accounting:** Calibrate `tscPerUs`/`tscPerMs` at boot (via KVM leaf `0x40000010` / Intel leaf `0x15` / PM timer fallback), switch `clock_gettime` and `/proc/stat` busy/idle accounting to `RDTSC`, keeping the 1 ms timer temporarily to confirm identical timing behavior across all 32+ gates.
2. **Step 2 — Cross-Core `IPI_WAKE_VECTOR (0x21)` + `TSC-Deadline` One-Shot Mode:** Wire IDT vector `0x21` (`isr_ipi_wake` in `trap.S`), add the Dekker-fenced `coreSleeping` flag on idle entry + conditional x2APIC IPI on `SpscRing.tryPush`, and switch `LVT_TMR` from periodic (`0x20000`) to `TSC-Deadline` (`0x40000`, with x2APIC one-shot fallback).
3. **Step 3 — Adaptive `MWAIT` + `HWP`/`CPPC` MSRs:** Add CPUID feature checks in `lib/arch.lxl` enabling `HWP`/`CPPC` EPP hints and `MWAIT` deep C-states on bare metal when sleep horizon `> 200 µs`.

### Acceptance Criteria (`Gate 34: Tickless Zero-Wakeup Idle`)
* [ ] All existing functional and benchmark gates pass with `0` regressions (and `suite3_chain` P99 stays `< 110 µs` because short/active sleeps use `< 1 µs` `C1` / `kernelAwake` doorbell).
* [ ] **Zero-Wakeup Idle Proof:** Booting a 2-core guest to idle and waiting 5.0 seconds (`sleep 5` from `/bin/sh`, or idle prompt) records **`< 5` total timer/IPI wakeups on Core 1 over 5 seconds** (down from **`5,000` wakeups** under the old 1,000 Hz periodic tick!).
* [ ] Cross-core SPSC wakeup latency test: Core 0 pushing an `OP_PING` to a ticklessly sleeping Core 1 (`IA32_TSC_DEADLINE == 0`) wakes Core 1 via `IPI_WAKE_VECTOR (0x21)` and receives `OP_PONG` in **`< 15 µs`**.
* [ ] `/proc/stat` reports accurate per-core busy/idle ratios to `htop`, and Ring-0 binary checks (`0` `LOCK`, `0` `XMM/YMM`, `< 25,000` LOC) remain green.