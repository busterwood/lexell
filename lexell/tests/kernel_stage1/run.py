#!/usr/bin/env python3
"""Black-box smoke test of lxlc's Stage 1 freestanding C interface."""

import argparse
import os
import platform
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
COMPILER = HERE.parent.parent / "compiler" / "out" / "lxlc"
CFLAGS = ["-m64", "-std=gnu11", "-O2", "-ffreestanding", "-fno-stack-protector",
          "-fno-pic", "-fno-pie", "-mno-red-zone", "-mgeneral-regs-only", "-mcmodel=kernel"]
KERNEL = ["--kernel", "--emit-c"]


def run(args, cwd):
    return subprocess.run(args, cwd=cwd, capture_output=True, timeout=20)


def expect(result, status, case):
    if result.returncode != status:
        raise ValueError(f"{case}: expected exit {status}, got {result.returncode}\n"
                         f"  {shlex.join(map(str, result.args))}\n"
                         f"  stdout={result.stdout[:1000]!r}\n  stderr={result.stderr[:1000]!r}")
    return result.stdout


def reject(compiler, cwd, fixture, flags, reason):
    result = run([compiler, fixture, *flags], cwd)
    expect(result, 1, f"reject {fixture} {' '.join(flags)}")
    if result.stdout or not re.search(reason, result.stderr, re.IGNORECASE):
        raise ValueError(f"{fixture} {' '.join(flags)}: expected no C and a diagnostic "
                         f"matching {reason!r}, got stdout={result.stdout[:1000]!r}, "
                         f"stderr={result.stderr[:1000]!r}")


def smoke(compiler, cc, cwd):
    for fixture in HERE.glob("*.lxl"):
        shutil.copyfile(fixture, cwd / fixture.name)
    sources = set(cwd.iterdir())

    emitted = expect(run([compiler, "smoke.lxl", *KERNEL], cwd), 0, "emit freestanding C")
    for args in (["smoke.lxl", "--emit-c", "--kernel"], ["--emit-c", "--kernel", "smoke.lxl"]):
        output = expect(run([compiler, *args], cwd), 0, f"emit with {' '.join(args)}")
        if output != emitted:
            raise ValueError(f"{' '.join(args)}: reordering flags changed the generated C")
    if not emitted.strip() or set(cwd.iterdir()) != sources:
        raise ValueError("--kernel --emit-c must write C to stdout without creating artifacts")

    for fixture, reason in (
        ("missing_entry.lxl", rb"--kernel.*kernelEntry"),
        ("wrong_entry.lxl", rb"--kernel.*kernelEntry"),
        ("float.lxl", rb"--kernel.*(?:float|non-scalar)"),
        ("boxed.lxl", rb"--kernel.*(?:boxed|heap|non-scalar)"),
        ("hosted.lxl", rb"--kernel.*(?:hosted|runtime|external)"),
        ("global.lxl", rb"--kernel.*global"),
    ):
        reject(compiler, cwd, fixture, KERNEL, reason)
    reject(compiler, cwd, "smoke.lxl", ["--kernel"], rb"--kernel.*--emit-c")
    reject(compiler, cwd, "smoke.lxl", [*KERNEL, "--run"], rb"--kernel.*--emit-c")
    if set(cwd.iterdir()) != sources:
        raise ValueError("rejected kernel invocations must not create artifacts")

    (cwd / "generated.c").write_bytes(emitted)
    expect(run([*cc, *CFLAGS, "-c", "generated.c", "-o", "generated.o"], cwd), 0, "compile emitted C")
    undefined = expect(run(["nm", "-P", "-u", "generated.o"], cwd), 0, "inspect undefined symbols")
    if [line.split()[:2] for line in undefined.splitlines()] != [[b"rt_kernel_panic", b"U"]]:
        raise ValueError(f"generated.o must leave only rt_kernel_panic undefined, got {undefined!r}")
    defined = expect(run(["nm", "-P", "-g", "--defined-only", "generated.o"], cwd), 0,
                     "inspect exported symbols")
    if [b"kernel_entry", b"T"] not in [line.split()[:2] for line in defined.splitlines()]:
        raise ValueError(f"generated.o must export kernel_entry as code, got {defined!r}")

    expect(run([*cc, *CFLAGS, "-static", "-no-pie", "-nostdlib", "-Wl,-e,_start",
                HERE / "start.S", HERE / "host.c", "generated.o", "-o", "smoke"], cwd),
           0, "link without libc or startup files")
    segments = expect(run(["readelf", "-lW", "smoke"], cwd), 0, "inspect ELF segments")
    if re.search(rb"^\s*(?:INTERP|DYNAMIC)\s", segments, re.MULTILINE):
        raise ValueError("linked smoke program must not use a dynamic loader or libraries")

    normal = run(["./smoke"], cwd)
    expect(normal, 0, "normal: check signed 64-bit kernel_entry results")
    if normal.stdout or normal.stderr:
        raise ValueError(f"unexpected normal output: stdout={normal.stdout!r}, stderr={normal.stderr!r}")
    overflow = run(["./smoke", "overflow"], cwd)
    expect(overflow, 91, "overflow: reach the noreturn kernel panic hook")
    lines = overflow.stderr.splitlines()
    if (overflow.stdout or len(lines) != 2 or b"\x00" in overflow.stderr or b"overflow" not in lines[0]
            or not re.search(rb"(?:^|/)smoke\.lxl:\d+$", lines[1])):
        raise ValueError(f"bad overflow payload: stdout={overflow.stdout!r}, stderr={overflow.stderr!r}")

    kernel_poc = HERE.parent.parent / "kernel-poc"
    if (kernel_poc / "lib" / "arch.lxl").is_file():
        kdir = cwd / "ktest"
        kdir.mkdir()
        (kdir / "intrinsic_nonlib.lxl").write_text(
            'extern "intrinsic" fn lxl_pause()\n'
            'fn kernelEntry(a: int): int {\n'
            '    lxl_pause()\n'
            '    return a\n'
            '}\n'
        )
        reject(compiler, cwd, "ktest/intrinsic_nonlib.lxl", KERNEL,
               rb'extern "intrinsic" is only allowed in library-root modules')

        for name in ("uart.lxl", "ring.lxl"):
            shutil.copyfile(kernel_poc / "kernel" / name, kdir / name)
        (kdir / "boot_test.lxl").write_text(
            'import "arch"\n'
            'import "./uart"\n'
            'import "./ring"\n'
            '\n'
            'pub type Step = value closed {\n'
            '    Idle\n'
            '    Ready(u64)\n'
            '}\n'
            '\n'
            'fn checkedStep(v: int): Result[u16, &str] {\n'
            '    if v < 0 { return Err("neg") }\n'
            '    return Ok(u16(v))\n'
            '}\n'
            '\n'
            'pub fn bspMain(tx: mut &ring.SpscRing, rx: mut &ring.SpscRing, hhdm: u64, phys: u64, modVa: u64, modLen: u64): int {\n'
            '    let u = uart.Uart16550.initCom1()\n'
            '    u.writeStr("[core 0] boot\\n")\n'
            '    u.writeU64(42)\n'
            '    let pm = arch.PhysMapper.new(hhdm)\n'
            '    let words = pm.sliceMut[u64](phys, 8)\n'
            '    words[0] = 0x100\n'
            '    let modBytes = arch.bootModuleSlice(modVa, modLen)\n'
            '    if len(modBytes) > 0 { u.writeByte(modBytes[0]) }\n'
            '    let msg = ring.KernelMsg.log(0, words[0], "hi")\n'
            '    let pushed = tx.tryPush(msg)\n'
            '    if !pushed { return -1 }\n'
            '    let st = match rx.tryPop() {\n'
            '        Some(m) { Step.Ready(m.tick) }\n'
            '        None { Step.Idle }\n'
            '    }\n'
            '    match st {\n'
            '        Step.Ready(t) {\n'
            '            match checkedStep(int(t)) {\n'
            '                Ok(x) { return int(byte(x)) }\n'
            '                Err(e) {\n'
            '                    u.writeStr(e)\n'
            '                    return -2\n'
            '                }\n'
            '            }\n'
            '        }\n'
            '        Step.Idle {\n'
            '            let mask: u64 = 0x100\n'
            '            return mask.trailingZeros()\n'
            '        }\n'
            '    }\n'
            '}\n'
            '\n'
            'pub fn ap1Main(tx: mut &ring.SpscRing): never {\n'
            '    let addr = arch.addrOf[ring.SpscRing](tx)\n'
            '    let sent = tx.tryPush(ring.KernelMsg.pipeAck(1, addr, i32(-1)))\n'
            '    if !sent { arch.haltForever() }\n'
            '    arch.waitForInterrupt()\n'
            '    arch.haltForever()\n'
            '}\n'
            '\n'
            'pub fn onSyscallTrap(a: int): int { return a + 1 }\n'
            'pub fn onTimerPreempt(a: int): int { return a + 2 }\n'
            'pub fn onVirtioBlkIrq(a: int): int { return a + 3 }\n'
        )
        lib_root = str(kernel_poc / "lib")
        k_c_l = expect(run([compiler, "ktest/boot_test.lxl", *KERNEL, "-L", lib_root], cwd),
                       0, "emit multi-entry kernel C (-L)")
        k_c_lr = expect(run([compiler, "--kernel", "--lib-root", lib_root, "--emit-c", "ktest/boot_test.lxl"], cwd),
                        0, "emit multi-entry kernel C (--lib-root)")
        if k_c_l != k_c_lr:
            raise ValueError("-L and --lib-root emitted different kernel C")
        (cwd / "kernel_multi.c").write_bytes(k_c_l)
        expect(run([*cc, *CFLAGS, "-c", "kernel_multi.c", "-o", "kernel_multi.o"], cwd),
               0, "compile multi-entry kernel C")
        k_def = expect(run(["nm", "-P", "-g", "--defined-only", "kernel_multi.o"], cwd),
                       0, "inspect multi-entry kernel exported symbols")
        k_syms = {(cols[0], cols[1]) for cols in (line.split()[:2] for line in k_def.splitlines())}
        for sym in (b"bspMain", b"ap1Main", b"onSyscallTrap", b"onTimerPreempt", b"onVirtioBlkIrq"):
            if (sym, b"T") not in k_syms:
                raise ValueError(f"kernel_multi.o must export {sym.decode()}, got {k_def!r}")
        k_undef = expect(run(["nm", "-P", "-u", "kernel_multi.o"], cwd),
                         0, "inspect multi-entry kernel undefined symbols")
        if [line.split()[:2] for line in k_undef.splitlines()] != [[b"rt_kernel_panic", b"U"]]:
            raise ValueError(f"kernel_multi.o must leave only rt_kernel_panic undefined, got {k_undef!r}")
        disasm = expect(run(["objdump", "-d", "kernel_multi.o"], cwd), 0, "disassemble kernel_multi.o")
        if re.search(rb"\block\b", disasm, re.IGNORECASE):
            raise ValueError("kernel_multi.o must contain zero LOCK instructions")
        if re.search(rb"%[xyz]mm\d+", disasm, re.IGNORECASE):
            raise ValueError("kernel_multi.o must contain zero XMM/YMM/ZMM instructions")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", default=os.environ.get("LXLC") or str(COMPILER),
                        help="lxlc executable (default: $LXLC or compiler/out/lxlc)")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        print("SKIP: Stage 1 kernel smoke requires Linux x86_64")
        return 77
    compiler = shutil.which(args.compiler)
    if not compiler:
        parser.error(f"cannot execute compiler: {args.compiler}")
    cc = shlex.split(os.environ.get("CC") or "cc")
    try:
        with tempfile.TemporaryDirectory(prefix="lxl-kernel-stage1-") as directory:
            smoke(os.path.abspath(compiler), cc, Path(directory))
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        print(f"FAIL: Stage 1 kernel smoke: {exc}", file=sys.stderr)
        return 1
    print("PASS: Stage 1 kernel smoke (CLI, subset, symbols, no-libc link, return, overflow)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
