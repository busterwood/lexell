# Stage 0: Lexell on Limine

This standalone x86-64 BIOS smoke test boots one QEMU vCPU under TCG by default.
It checks that `lxlc --kernel --emit-c` exports `fn kernelEntry(a: int): int`
as the SysV symbol `kernel_entry`, and an assembly shim can call it and handle
checked overflow via `rt_kernel_panic`. The opt-in `--smp` variant repeats the
scalar call independently on two vCPUs. There is no userspace, C runtime, or
dependency on the imported kernel harness.

From the repository root (the script itself works from any directory):

```sh
lexell/kernel-poc/smoke/smoke.sh link             # ELF headers, symbols, disassembly
lexell/kernel-poc/smoke/smoke.sh link --overflow  # inspect the overflow variant
lexell/kernel-poc/smoke/smoke.sh run              # Stage 0 PASS
lexell/kernel-poc/smoke/smoke.sh run --overflow   # Stage 0 PANIC: integer overflow
lexell/kernel-poc/smoke/smoke.sh link --smp       # inspect the Limine MP variant
lexell/kernel-poc/smoke/smoke.sh run --smp        # Stage 0 SMP PASS with both results
```

The normal run checks `0x100000000 + 1` end to end. The overflow run passes
`INT64_MAX`; any return is a failure. `run` requires both the expected COM1
line and the corresponding QEMU `isa-debug-exit` status (33 or 37). A timeout,
wrong result, or panic in the normal run fails the script.

`--smp` and `--overflow` are mutually exclusive. With `--smp`, Limine's MP
request brings up and parks the application processor (AP). The bootstrap
processor (BSP) identifies the AP by its LAPIC ID and releases it through
Limine's `goto_address`. The BSP and AP use separate 4 KiB stacks and pass
`0x100000000` and `0x200000000`, respectively, to the same `kernel_entry`.
The AP publishes its result once and halts. Only the BSP uses COM1 and
`isa-debug-exit`, including when reporting an AP panic. It checks both
64-bit results and limits the AP wait to 10 million polls (not a wall-clock
interval); the host QEMU timeout still applies. The script requires the
exact `Stage 0 SMP PASS` line with both input/result pairs and status 33.
This checks AP startup and scalar calls only, not an SPSC queue or any
full-kernel SMP machinery.

`link` needs an x86-64 freestanding GCC or Clang, an ELF linker, `readelf`,
`objdump`, and a compiler with `--kernel` support. The default compiler is
`lexell/compiler/out/lxlc`; to use the temporary compiler instead, set
`LXLC="$PWD/lexell/compiler/out/lxlc-bare"` from the repository root.
Override the other commands with `CC`, `LD`, `READELF`, or `OBJDUMP` (one
executable per variable). `run` also needs `qemu-system-x86_64`, `xorriso`, `timeout`, and
Limine's `limine-bios-cd.bin` and `limine-bios.sys` with base revision 3
support. Set `QEMU`, `XORRISO`, or `LIMINE_DIR` (default `/usr/share/limine`)
for local tools or assets. `QEMU` can point to a wrapper that supplies a
firmware search path for an unpacked QEMU. `QEMU_TIMEOUT` defaults to `30s`.
The ISO boots as an El Torito CD; it does not need `limine bios-install`.

All generated files go in a private directory under `${TMPDIR:-/tmp}` and
are removed on exit. If boot tools are missing, `link` still works without
them. No package installation, KVM, or root access is required by the harness.
