# Millisecond Live Kernel Hot-Swap & In-Guest Self-Compilation

*[← Back to LexKernel Overview](../../../LEXKERNEL.md) · [LexPlex Overview](../../../LEXPLEX.md)*

In Linux, every system call, page fault, and background `[kworker]` runs on its own kernel stack, and subsystems hold internal function pointers and mutexes across hundreds of sleeping threads. Because threads sit frozen mid-function on old machine code, kernel `kpatch`/`livepatch` can only safely patch narrow leaf functions — forcing production teams to drain traffic and reboot hosts for real kernel upgrades.

LexKernel eliminates sleeping kernel stacks completely, allowing the **entire running kernel image** to be replaced in **`~1 millisecond`** with **zero reboot, zero dropped TCP connections, and zero lost file descriptors**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-frr-hotswap-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-frr-hotswap-light.svg">
  <img alt="How LexKernel's single empty 16 KiB stack per core unlocks both FRR stack-unwind fault recovery and zero-reboot top-of-loop live kernel hot-swap" src="../charts/lexkernel-frr-hotswap-light.svg">
</picture>

---

## 1. The Two Structural Invariants That Make Full Hot-Swap Trivial

Every time any CPU core in LexKernel reaches the top of `scheduleNext`:

1. **Its single 16 KiB kernel stack is 100% empty.** Because LexKernel has **zero background kernel threads** and non-blocking state-machine completions, zero call frames from the old kernel binary exist anywhere on the core.
2. **100% of persistent kernel state lives in `CoreLocal` (`20,296` bytes `<= 20 KiB`, `CORE_SCHEMA_V3`) + boot-carved slabs (`CoreColdState = 29,968 B <= 32 KiB`, `CorePeerTable = 24,576 B`, `Tcb = 2,048 B`, `EevdfEnt = 32 B`, `LexFsShmHdr = 640 B`) — with zero raw function pointers.** Automated ABI checks (`verify_abi.py`) guarantee that no stale code addresses are cached inside `CoreLocal`, `Tcb`, `TcpSocket`, or `VfsNode` tables. Live kernel version, hot-swap count, and ABI schema are exposed directly via `/proc/lexkernel` (`kernel_ver`, `hotswaps`, `schema`).

---

## 2. Step-by-Step Rollover Protocol (`SYS_LEXELL_KEXEC_CORE`)

1. **Verify post-quantum signature & map `kernel_v2.elf`:** In fleet rollouts, `lexplex` first verifies the candidate ELF's mandatory **post-quantum signature** (`HYBRID_DSA87` `Ed25519 + ML-DSA-87`, or pure `CNSA2_MLDSA87` under `cnsa2-strict`, over `SHA-384(kernel_v2.elf)`). Core 0 then maps the new kernel ELF into higher-half virtual memory (`0xffffffff82000000`), immediately visible across all address spaces via the shared upper-half PML4, validates the `HotSwapHeader` magic (`"LXLHSWAP"`), and checks `expectedSchemaVersion == core.schemaVersion`.
2. **Roll secondary cores at empty stack boundary:** Core 0 sends `OP_HOTSWAP_CORE` across lock-free SPSC rings to Cores `1..N-1`. Each core finishes its current micro-turn, reaches `scheduleNext` (stack empty), updates `MSR_LSTAR` to `v2`'s `syscall_entry`, replies `OP_HOTSWAP_ACK`, and jumps directly into `v2`'s `scheduleNext` against its live `CoreLocal`.
3. **Switch Core 0 & IDT vectors:** Core 0 updates shared IDT interrupt vectors (`0x20`, `0x21`, `0x30+`), updates its own `MSR_LSTAR`, and jumps into `v2` — returning `0` to user space with every PID, memory mapping, open socket, and pipe untouched.

---

## 3. Self-Compiling & Self-Upgrading Inside Itself in `225 ms` (Zero `gcc`)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexkernel-selfhost-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexkernel-selfhost-light.svg">
  <img alt="In-guest self-compiling and live self-hot-swapping pipeline: /bin/lxlc 198 ms, GNU as 14 ms, GNU ld 12 ms, SYS_LEXELL_KEXEC_CORE 1 ms for 225 ms total with zero GCC and zero reboot" src="../charts/lexkernel-selfhost-light.svg">
</picture>

Compiled with `lxlc --kernel --emit-obj -O` (which statically rejects call-graph recursion and proves worst-case stack depth `< 12 KiB` against the `16 KiB` core stack), LexKernel can compile a new version of itself *inside a running LexKernel VM* (`/bin/lxlc` `198 ms` + `as` `14 ms` + `ld` `12 ms`) and live hot-swap onto the newly compiled kernel in **`1 ms`** (`225 ms` end-to-end, `0` GCC, `0` reboot).

---

## 4. Trade-Offs & Boundaries

- **Same-schema vs. cross-schema changes:** Any security patch, protocol optimization, or syscall addition that preserves `CoreLocal`'s `CORE_SCHEMA_V3` struct layout hot-swaps live in `~1 ms` (incrementing `hotswaps` and updating `kernel_ver` in `/proc/lexkernel`). Architectural upgrades that rearrange `CoreLocal` fields increment `schemaVersion`; `SYS_LEXELL_KEXEC_CORE` cleanly refuses incompatible schemas (`-EINVAL`) so operators roll nodes sequentially via [LexPlex](../lexplex/fleet-upgrades-and-ops.md) instead.

---

## 5. Verified Live Telemetry (Gates 19B, 23, 24 & 50)

- **Gate 19B (Active Pipe Stream Across Swap):** `uname().release` transitioned live from `0.1.0-shared-nothing` to `0.2.0-hotswap-v2` while a child process streamed 64 pipe chunks across the swap (`0` dropped bytes, `0` leaked frames).
- **Gate 23 (In-Guest Self-Host Loop):** Full in-guest `lxlc` compile + link + live hot-swap completed in **`225 ms`**.
- **Gate 24 (Live HTTP Under Load):** **`50/50` HTTP `200 OK`** served mid-hot-swap with `0` dropped connections.
- **Gate 50 (3-Node Post-Quantum Signed Fleet Canary):** `~1.7 ms` `HYBRID_DSA87`-signed rollout across 3 VMs (`60/60` live requests) and `~1.6 ms` automatic rollback on injected canary fault.

```bash
python3 lexell/kernel-poc/tests/test_kvm_e2e.py
```

*Next: [Task-Only Fault Isolation (`FRR` / `FFDC`) & Ring-3 `lexinit` Supervision →](fault-isolation.md)*
