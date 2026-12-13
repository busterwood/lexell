#!/usr/bin/env python3
"""Automated live QEMU/KVM end-to-end verification suite for LexellKernel (Gates 0-6)."""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
CC = os.environ.get("CC") or "cc"
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
NM = os.environ.get("NM") or "nm"
OBJDUMP = os.environ.get("OBJDUMP") or "objdump"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

REQUIRED_KERNEL_SYMBOLS = [
    "_start_bsp",
    "bspMain",
    "ap1Main",
    "onSyscallTrap",
    "onTimerPreempt",
    "onVirtioBlkIrq",
    "syscall_entry",
    "isr_apic_timer",
    "isr_virtio_blk",
    "lxl_resume_tcb",
    "rt_kernel_panic",
]

DISK_LINE = b"lexell shared-nothing single-stack kernel line test 0123456789!\n"


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged_env = os.environ.copy()
    if env:
        merged_env.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged_env,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def run_qemu_iso(iso_path: Path, disk_path: Path, *, timeout: int = 60) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    clean_log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        clean_log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, clean_log


def build_limine_iso(iso_root: Path, iso_out: Path) -> None:
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
    shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
    run_checked([
        XORRISO, "-as", "mkisofs",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        str(iso_root), "-o", str(iso_out),
    ])
    subprocess.run(
        [LIMINE, "bios-install", str(iso_out)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
    )


def extract_function_disasm(disasm_text: str, symbol: str) -> str:
    pattern = re.compile(rf"^[0-9a-fA-F]+\s+<{re.escape(symbol)}>:\s*$", re.MULTILINE)
    m = pattern.search(disasm_text)
    if not m:
        raise RuntimeError(f"Could not find <{symbol}> in disassembly")
    rest = disasm_text[m.start():]
    next_fn = re.search(r"\n[0-9a-fA-F]+\s+<[^>]+>:\s*\n", rest[len(m.group(0)):])
    if next_fn:
        return rest[:len(m.group(0)) + next_fn.start()]
    return rest


def test_gate0_and_gate1() -> None:
    print("[Gate 0/1] Running smoke & stage1 QEMU checks...")
    for args in (["run"], ["run", "--overflow"], ["run", "--smp"]):
        res = run_checked([str(KERNEL_POC / "smoke" / "smoke.sh"), *args])
        last_line = [ln for ln in res.stdout.strip().splitlines() if ln.strip()][-1]
        print(f"  PASS smoke {' '.join(args)}: {last_line}")

    res = run_checked([str(KERNEL_POC / "stage1" / "stage1.sh"), "run"])
    print("  PASS stage1 run:", ", ".join(
        ln.strip() for ln in res.stdout.splitlines() if "PASS" in ln or "AP online" in ln
    ))


def test_kernel_invariants(tmpdir: Path) -> Path:
    print("[Invariants] Building full kernel.elf via build_and_run_qemu.sh --link-only...")
    kbuild = tmpdir / "kernel_build"
    res = run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")

    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    disasm_path = kbuild / "kernel.disasm.txt"
    disasm = disasm_path.read_text()

    if re.search(r"\t(.*[ \t])?lock\b", disasm, re.IGNORECASE):
        raise RuntimeError("Unexpected LOCK instruction found in kernel.elf")
    if re.search(r"\b[xyz]mm[0-9]+\b", disasm, re.IGNORECASE):
        raise RuntimeError("Unexpected XMM/YMM/ZMM instruction found in kernel.elf")

    syms = run_checked([NM, "-P", "-g", "--defined-only", str(kernel_elf)]).stdout
    for sym in REQUIRED_KERNEL_SYMBOLS:
        if not re.search(rf"^{re.escape(sym)}\s+T\s", syms, re.MULTILINE):
            raise RuntimeError(f"Missing required text symbol in kernel.elf: {sym}")

    resume_disasm = extract_function_disasm(disasm, "lxl_resume_tcb")
    if not re.search(r"\bsar\s+rax,\s*(?:0x2f|47)\b", resume_disasm, re.IGNORECASE):
        raise RuntimeError(
            "lxl_resume_tcb missing CVE-2012-0217 non-canonical RCX check (`sar rax, 0x2f` / `47`):\n"
            + resume_disasm
        )
    print("  VERIFIED: CVE-2012-0217 non-canonical RCX check (`sar rax, 0x2f`) present in lxl_resume_tcb")
    return kbuild


def test_gates_3_5_6_streaming(tmpdir: Path, kbuild: Path) -> None:
    print("[Gates 3, 5, 6] Running 64 MiB live 2-core KVM streaming benchmark...")
    bench_dir = tmpdir / "bench_64m"
    iso_root = bench_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "hello_wc_musl.elf", boot_dir / "hello_wc_musl.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexell_ring_worker.elf", boot_dir / "lexell_ring_worker.elf")
    shutil.copy2(KERNEL_POC / "boot" / "limine.conf", boot_dir / "limine.conf")

    disk_path = bench_dir / "disk.raw"
    with disk_path.open("wb") as f:
        chunk = DISK_LINE * 16384  # 1 MiB
        for _ in range(64):
            f.write(chunk)

    iso_path = bench_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90)
    if rc != 33:
        raise RuntimeError(f"64 MiB streaming QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "[musl user @ core 0] uname: LexellKernel 0.1.0-shared-nothing (x86_64)",
        "[lexell worker @ core 1] ring complete: blocks=16384 bytes=67108864 io_syscalls=0 setup_syscalls=1",
        "stream complete: 67108864 bytes, 1048576 lines counted via zero-lock cross-core pipe in",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in 64 MiB streaming log:\n{log}")

    m = re.search(
        r"stream complete: 67108864 bytes, 1048576 lines counted via zero-lock cross-core pipe in (\d+) ms!",
        log,
    )
    if not m:
        raise RuntimeError(f"Could not parse elapsed ms from streaming log:\n{log}")
    elapsed_ms = int(m.group(1))
    mib_per_s = (64.0 / (elapsed_ms / 1000.0)) if elapsed_ms > 0 else float("inf")

    tel = re.search(r"^\[core 0\] telemetry:.*$", log, re.MULTILINE)
    print(f"  PASS 64 MiB streaming: QEMU exit=33, elapsed={elapsed_ms} ms, throughput={mib_per_s:.2f} MiB/s")
    if tel:
        print(f"  {tel.group(0)}")


def test_gates_2_4_compat_preempt(tmpdir: Path, kbuild: Path) -> None:
    print("[Gates 2 & 4] Running dual-task preemption + lazy FPU + pwrite64/pread64 + Linux compat...")
    compat_dir = tmpdir / "compat_preempt"
    iso_root = compat_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "linux_compat_test.c"),
        "-o", str(boot_dir / "linux_compat_test.elf"),
    ])
    run_checked([
        CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
        "-DTOTAL_BLOCKS_TO_STREAM=2",
        str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
        "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
    ])
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "preempt_worker.c"),
        "-o", str(boot_dir / "preempt_worker.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/linux_compat_test.elf\n"
        "    module_cmdline: linux_compat_test\n"
        "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
        "    module_cmdline: lexell_ring_worker_2blk\n"
        "    module_path: boot():/boot/preempt_worker.elf\n"
        "    module_cmdline: preempt_worker\n"
    )

    disk_path = compat_dir / "disk.raw"
    disk_path.write_bytes(DISK_LINE * 16384)  # 1 MiB

    iso_path = compat_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    rc, log = run_qemu_iso(iso_path, disk_path, timeout=60)
    if rc != 33:
        raise RuntimeError(f"Compat/preempt QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[compat test @ core 0] ALL LINUX COMPAT + PWRITE64/PREAD64 + SSE CHECKS PASSED!",
        "[preempt worker @ core 0] pid=2 SSE/preempt loop PASSED",
        "[lexell worker @ core 1] ring complete: blocks=2 bytes=8192 io_syscalls=0 setup_syscalls=1",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in compat/preempt log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in compat/preempt log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs = (int(x) for x in tel_m.groups())
    if preempts <= 0 or virtio_irqs <= 0:
        raise RuntimeError(
            f"Expected preempts > 0 and virtio_irqs > 0, got preempts={preempts}, virtio_irqs={virtio_irqs}\n{log}"
        )

    for line in log.splitlines():
        if any(tag in line for tag in ("[compat test", "[preempt worker", "[lexell worker", "[core 0] telemetry:")):
            print(f"  {line}")
    print(f"  PASS Gates 2 & 4: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}")


def main() -> int:
    had_build_dir = (KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-kvm-e2e-") as tmp:
        tmpdir = Path(tmp)
        test_gate0_and_gate1()
        kbuild = test_kernel_invariants(tmpdir)
        test_gates_3_5_6_streaming(tmpdir, kbuild)
        test_gates_2_4_compat_preempt(tmpdir, kbuild)

    if not had_build_dir and (KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")

    print("ALL LIVE KVM E2E GATES (0-6) PASSED!")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
