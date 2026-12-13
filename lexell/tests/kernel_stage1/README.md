# Stage 1 kernel compiler smoke test

Run from the repository root with a compiler that implements Stage 1:

```sh
flock -s ~/tpch/.bench.lock python3 lexell/tests/kernel_stage1/run.py \
  --compiler lexell/compiler/out/lxlc
```

`--compiler` defaults to `$LXLC` or `lexell/compiler/out/lxlc`. The runner
uses Python 3, a GCC-compatible host C compiler (`$CC` or `cc`), `nm`, and
`readelf`. It is Linux x86_64 only (exit 77 on other hosts); the quick and full
suites in `lexell/tools/gate.sh` include it on supported hosts. The runner
neither builds `lxlc` nor requires QEMU or any files from the kernel PoC.

The runner captures `lxlc smoke.lxl --kernel --emit-c` from stdout, checks
alternate flag order and CLI and subset rejections, and compiles the generated C
in a temporary directory. It checks that the object exports `kernel_entry` and has exactly one
undefined symbol, `rt_kernel_panic`. A static `-nostdlib` link uses a test `_start`
and direct Linux syscalls, not a C runtime. The executable checks normal signed
64-bit input/output and separately triggers checked addition of `INT64_MAX + 1`.
The panic hook must receive an overflow message (using its explicit byte length)
and source location, then exit without returning.
