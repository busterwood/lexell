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

        for name in ("uart.lxl", "ring.lxl", "wlm.lxl"):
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
            '        Some(m) { Step.Ready(u64(m.tick)) }\n'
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

    # Phase 11A static call-graph cycle & < 12 KiB stack-depth verifier tests
    vdir = cwd / "verifier_tests"
    vdir.mkdir()
    (vdir / "direct_rec.lxl").write_text(
        'fn rec(n: int): int {\n'
        '    if n <= 0 { return 0 }\n'
        '    return rec(n - 1) + 1\n'
        '}\n'
        'fn kernelEntry(a: int): int { return rec(a) }\n'
    )
    reject(compiler, cwd, "verifier_tests/direct_rec.lxl", KERNEL, rb"--kernel prohibits recursion")

    (vdir / "mutual_rec.lxl").write_text(
        'fn ping(n: int): int {\n'
        '    if n <= 0 { return 0 }\n'
        '    return pong(n - 1)\n'
        '}\n'
        'fn pong(n: int): int {\n'
        '    if n <= 0 { return 1 }\n'
        '    return ping(n - 1)\n'
        '}\n'
        'fn kernelEntry(a: int): int { return ping(a) }\n'
    )
    reject(compiler, cwd, "verifier_tests/mutual_rec.lxl", KERNEL, rb"--kernel prohibits recursion")

    (vdir / "stack_overflow.lxl").write_text(
        'fn leaf(x: int): int {\n'
        '    var b: [2500]byte = [byte(x); 2500]\n'
        '    return int(b[0]) + int(b[2499])\n'
        '}\n'
        'fn mid(x: int): int {\n'
        '    var b: [2500]byte = [byte(x); 2500]\n'
        '    return int(b[0]) + leaf(x + 1)\n'
        '}\n'
        'fn kernelEntry(a: int): int {\n'
        '    var b: [2500]byte = [byte(a); 2500]\n'
        '    return int(b[0]) + mid(a + 1)\n'
        '}\n'
    )
    reject(compiler, cwd, "verifier_tests/stack_overflow.lxl", KERNEL,
           rb"--kernel stack depth exceeds 12288 bytes")

    (vdir / "if_else_budget.lxl").write_text(
        'fn touch(s: &[byte]): int { return int(s[0]) + int(s[len(s) - 1]) }\n'
        'fn kernelEntry(cond: int): int {\n'
        '    if cond != 0 {\n'
        '        var a: [4000]byte = [1; 4000]\n'
        '        return touch(&a)\n'
        '    } else {\n'
        '        var b: [4000]byte = [2; 4000]\n'
        '        return touch(&b)\n'
        '    }\n'
        '}\n'
    )
    ok_c = expect(run([compiler, "verifier_tests/if_else_budget.lxl", *KERNEL], cwd),
                  0, "if/else mutually-exclusive < 12 KiB branches must pass")
    if not ok_c.strip():
        raise ValueError("if_else_budget.lxl produced empty C output")

    emit_obj_tests(compiler, cc, cwd, kernel_poc)


def emit_obj_tests(compiler, cc, cwd, kernel_poc):
    obj_dir = cwd / "emit_obj"
    obj_dir.mkdir()
    shutil.copyfile(HERE / "smoke.lxl", obj_dir / "smoke.lxl")

    reject(compiler, obj_dir, "smoke.lxl", ["--emit-obj"], rb"--emit-obj.*--kernel")
    reject(compiler, obj_dir, "smoke.lxl", ["--kernel", "--emit-c", "--emit-obj"], rb"--kernel.*--emit-c")
    reject(compiler, obj_dir, "smoke.lxl", ["--kernel", "--emit-obj", "--run"], rb"--kernel.*--emit-c")
    reject(compiler, obj_dir, "smoke.lxl", ["--kernel", "--emit-c", "-O"], rb"--kernel.*--emit-c")

    expect(run([compiler, "smoke.lxl", "--kernel", "--emit-obj", "-o", "smoke_obj.o"], obj_dir),
           0, "emit smoke.lxl native .o")
    expect(run([compiler, "smoke.lxl", "--kernel", "--emit-obj", "-O", "-o", "smoke_opt.o"], obj_dir),
           0, "emit smoke.lxl native .o -O")
    opt_disasm = expect(run(["objdump", "-d", "smoke_opt.o"], obj_dir), 0, "disassemble smoke_opt.o")
    if re.search(rb"\block\b", opt_disasm, re.IGNORECASE) or re.search(rb"%[xyz]mm\d+", opt_disasm, re.IGNORECASE):
        raise ValueError("smoke_opt.o must contain zero LOCK and zero XMM/YMM/ZMM instructions")
    expect(run([compiler, "smoke.lxl", "--kernel", "--emit-obj", "-Os", "-o", "smoke_optsize.o"], obj_dir),
           0, "emit smoke.lxl native .o -Os")
    expect(run(["readelf", "-a", "smoke_obj.o"], obj_dir), 0, "readelf smoke_obj.o")

    undefined = expect(run(["nm", "-P", "-u", "smoke_obj.o"], obj_dir), 0, "smoke_obj.o undef")
    if [line.split()[:2] for line in undefined.splitlines()] != [[b"rt_kernel_panic", b"U"]]:
        raise ValueError(f"smoke_obj.o must leave only rt_kernel_panic undefined, got {undefined!r}")
    defined = expect(run(["nm", "-P", "-g", "--defined-only", "smoke_obj.o"], obj_dir), 0, "smoke_obj.o def")
    if [b"kernel_entry", b"T"] not in [line.split()[:2] for line in defined.splitlines()]:
        raise ValueError(f"smoke_obj.o must export kernel_entry, got {defined!r}")

    disasm = expect(run(["objdump", "-d", "smoke_obj.o"], obj_dir), 0, "disassemble smoke_obj.o")
    if re.search(rb"\block\b", disasm, re.IGNORECASE):
        raise ValueError("smoke_obj.o must contain zero LOCK instructions")
    if re.search(rb"%[xyz]mm\d+", disasm, re.IGNORECASE):
        raise ValueError("smoke_obj.o must contain zero XMM/YMM/ZMM instructions")

    expect(run([*cc, *CFLAGS, "-static", "-no-pie", "-nostdlib", "-Wl,-e,_start",
                HERE / "start.S", HERE / "host.c", "smoke_obj.o", "-o", "smoke_obj"], obj_dir),
           0, "link smoke_obj without libc")
    expect(run(["./smoke_obj"], obj_dir), 0, "smoke_obj normal")
    ovf = run(["./smoke_obj", "overflow"], obj_dir)
    expect(ovf, 91, "smoke_obj overflow")
    lines = ovf.stderr.splitlines()
    if ovf.stdout or len(lines) != 2 or b"overflow" not in lines[0] or not re.search(rb"(?:^|/)smoke\.lxl:\d+$", lines[1]):
        raise ValueError(f"bad smoke_obj overflow payload: stdout={ovf.stdout!r}, stderr={ovf.stderr!r}")

    if (kernel_poc / "lib" / "arch.lxl").is_file():
        lib_root = str(kernel_poc / "lib")
        expect(run([compiler, "../ktest/boot_test.lxl", "--kernel", "--emit-obj", "-L", lib_root,
                    "-o", "boot_test_obj.o"], obj_dir), 0, "emit boot_test.lxl native .o")
        expect(run(["readelf", "-a", "boot_test_obj.o"], obj_dir), 0, "readelf boot_test_obj.o")
        k_def = expect(run(["nm", "-P", "-g", "--defined-only", "boot_test_obj.o"], obj_dir), 0, "boot_test_obj.o def")
        k_syms = {(cols[0], cols[1]) for cols in (line.split()[:2] for line in k_def.splitlines())}
        for sym in (b"bspMain", b"ap1Main", b"onSyscallTrap", b"onTimerPreempt", b"onVirtioBlkIrq"):
            if (sym, b"T") not in k_syms:
                raise ValueError(f"boot_test_obj.o must export {sym.decode()}, got {k_def!r}")
        k_disasm = expect(run(["objdump", "-d", "boot_test_obj.o"], obj_dir), 0, "disassemble boot_test_obj.o")
        if re.search(rb"\block\b", k_disasm, re.IGNORECASE):
            raise ValueError("boot_test_obj.o must contain zero LOCK instructions")
        if re.search(rb"%[xyz]mm\d+", k_disasm, re.IGNORECASE):
            raise ValueError("boot_test_obj.o must contain zero XMM/YMM/ZMM instructions")

        # Boot Stage 0 smoke and Stage 1 SPSC logger directly via lxlc --kernel --emit-obj -> ld (0 gcc!)
        limine_dir = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")
        if (shutil.which("qemu-system-x86_64") and shutil.which("xorriso")
                and (limine_dir / "limine-bios.sys").is_file()
                and (limine_dir / "limine-bios-cd.bin").is_file()):
            # Stage 0 smoke (--emit-obj -> ld)
            s0_src = kernel_poc / "smoke"
            expect(run([compiler, str(s0_src / "kernel.lxl"), "--kernel", "--emit-obj", "-o", "s0_kernel.o"], obj_dir),
                   0, "Stage 0 --emit-obj")
            s0_dis = expect(run(["objdump", "-d", "s0_kernel.o"], obj_dir), 0, "disasm s0_kernel.o")
            if re.search(rb"\block\b", s0_dis, re.IGNORECASE) or re.search(rb"%[xyz]mm\d+", s0_dis, re.IGNORECASE):
                raise ValueError("s0_kernel.o must contain zero LOCK and zero XMM/YMM/ZMM")

            for variant, cpp_flags, vcpus, expected_status, expected_line in (
                ("normal", [], "1", 33, b"Stage 0 PASS"),
                ("overflow", ["-DSMOKE_OVERFLOW"], "1", 37, b"Stage 0 PANIC: integer overflow"),
                ("smp", ["-DSMOKE_SMP"], "2", 33, b"Stage 0 SMP PASS: BSP 0x100000000 -> 0x100000001; AP 0x200000000 -> 0x200000001"),
            ):
                vdir = obj_dir / f"s0_{variant}"
                (vdir / "iso" / "boot").mkdir(parents=True)
                expect(run([*cc, "-E", *cpp_flags, str(s0_src / "boot.S"), "-o", "boot.s"], vdir), 0, f"cpp s0 {variant}")
                expect(run(["as", "--64", "boot.s", "-o", "boot.o"], vdir), 0, f"as s0 {variant}")
                expect(run(["ld", "-m", "elf_x86_64", "-nostdlib", "-static", "--no-undefined",
                            "-z", "max-page-size=0x1000", "-T", str(s0_src / "kernel.ld"),
                            "boot.o", str(obj_dir / "s0_kernel.o"), "-o", "iso/boot/kernel.elf"], vdir),
                       0, f"ld s0 {variant}")
                shutil.copyfile(s0_src / "limine.conf", vdir / "iso/boot/limine.conf")
                shutil.copyfile(limine_dir / "limine-bios.sys", vdir / "iso/boot/limine-bios.sys")
                shutil.copyfile(limine_dir / "limine-bios-cd.bin", vdir / "iso/boot/limine-bios-cd.bin")
                expect(run(["xorriso", "-as", "mkisofs", "-R", "-b", "boot/limine-bios-cd.bin",
                            "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
                            "iso", "-o", "smoke.iso"], vdir), 0, f"xorriso s0 {variant}")
                qres = subprocess.run(
                    ["qemu-system-x86_64", "-accel", "tcg", "-smp", vcpus, "-m", "128M",
                     "-boot", "d", "-cdrom", "smoke.iso", "-display", "none", "-monitor", "none",
                     "-serial", "stdio", "-no-reboot", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04"],
                    cwd=vdir, stdin=subprocess.DEVNULL, capture_output=True, timeout=30,
                )
                if qres.returncode != expected_status or expected_line not in qres.stdout.replace(b"\r", b"").splitlines():
                    raise ValueError(f"Stage 0 {variant} QEMU failed: rc={qres.returncode}, stdout={qres.stdout!r}")

            # Stage 1 SPSC logger (--emit-obj -> ld, zero gcc)
            s1_src = kernel_poc / "stage1"
            s1_dir = obj_dir / "s1"
            (s1_dir / "iso" / "boot").mkdir(parents=True)
            expect(run([compiler, str(s1_src / "logger.lxl"), "--kernel", "--emit-obj",
                        "-L", lib_root, "-o", "kernel.o"], s1_dir), 0, "Stage 1 --emit-obj")
            s1_dis = expect(run(["objdump", "-d", "kernel.o"], s1_dir), 0, "disasm s1 kernel.o")
            if re.search(rb"\block\b", s1_dis, re.IGNORECASE) or re.search(rb"%[xyz]mm\d+", s1_dis, re.IGNORECASE):
                raise ValueError("Stage 1 kernel.o must contain zero LOCK and zero XMM/YMM/ZMM")
            expect(run(["as", "--64", str(s1_src / "boot.S"), "-o", "boot.o"], s1_dir), 0, "as s1 boot.S")
            expect(run(["ld", "-m", "elf_x86_64", "-nostdlib", "-static", "--no-undefined",
                        "-z", "max-page-size=0x1000", "-T", str(s1_src / "kernel.ld"),
                        "boot.o", "kernel.o", "-o", "iso/boot/kernel.elf"], s1_dir),
                   0, "ld s1 kernel.elf")
            shutil.copyfile(s1_src / "limine.conf", s1_dir / "iso/boot/limine.conf")
            shutil.copyfile(limine_dir / "limine-bios.sys", s1_dir / "iso/boot/limine-bios.sys")
            shutil.copyfile(limine_dir / "limine-bios-cd.bin", s1_dir / "iso/boot/limine-bios-cd.bin")
            expect(run(["xorriso", "-as", "mkisofs", "-R", "-b", "boot/limine-bios-cd.bin",
                        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
                        "iso", "-o", "stage1.iso"], s1_dir), 0, "xorriso s1")
            qres = subprocess.run(
                ["qemu-system-x86_64", "-accel", "tcg", "-smp", "2", "-m", "128M",
                 "-boot", "d", "-cdrom", "stage1.iso", "-display", "none", "-monitor", "none",
                 "-serial", "stdio", "-no-reboot", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04"],
                cwd=s1_dir, stdin=subprocess.DEVNULL, capture_output=True, timeout=30,
            )
            clean_s1 = qres.stdout.replace(b"\r", b"").splitlines()
            if (qres.returncode != 33
                    or b"[core 1] AP online on independent 16 KiB stack" not in clean_s1
                    or b"[core 0] Stage 1 SPSC PASS" not in clean_s1):
                raise ValueError(f"Stage 1 QEMU failed: rc={qres.returncode}, stdout={qres.stdout!r}")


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
