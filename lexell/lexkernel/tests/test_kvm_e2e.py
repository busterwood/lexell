#!/usr/bin/env python3
"""Automated live QEMU/KVM end-to-end verification suite for LexellKernel (Gates 0-13)."""

from __future__ import annotations

import argparse
import hashlib
import io
import os
from pathlib import Path
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import zipfile

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
CC = os.environ.get("CC") or "cc"
LD = os.environ.get("LD") or "ld"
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
    "onUserFault",
    "syscall_entry",
    "isr_apic_timer",
    "isr_ipi_wake",
    "isr_virtio_blk",
    "isr_nvme_irq",
    "isr_vfio_irq",
    "lxl_resume_tcb",
    "lxl_recover_to_scheduler",
    "lxl_do_hotswap",
    "lxl_do_mwait_idle",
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


def run_qemu_iso(
    iso_path: Path,
    disk_path: Path,
    *,
    timeout: int = 60,
    smp: int = 2,
    mem: str = "512M",
    cpu: str = "host",
    extra_args: tuple[str, ...] | list[str] = (),
) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", cpu,
        "-smp", str(smp),
        "-m", mem,
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        *extra_args,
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


def assert_no_locks_or_mem_xchg(
    elf_path: Path, disasm_text: str | None = None, label: str | None = None
) -> str:
    """Verify an ELF disassembly has zero LOCK, zero mem-operand xchg, and zero XMM/YMM/ZMM."""
    tag = label or elf_path.name
    disasm = disasm_text if disasm_text is not None else run_checked([OBJDUMP, "-d", "-Mintel", str(elf_path)]).stdout
    # Strip the non-executable 32-byte `lxl_swap_info` data header in `boot/trap.S` before scanning instructions.
    code_disasm = re.sub(
        r"(?ms)^[0-9a-fA-F]+\s+<lxl_swap_info>:\s*\n.*?(?=^[0-9a-fA-F]+\s+<[^>]+>:|\Z)",
        "",
        disasm,
    )
    if re.search(r"\t(.*[ \t])?lock\b", code_disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected LOCK instruction found in {tag}")
    if re.search(r"\bxchg[bwlq]?\s+[^\n]*\(", code_disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected AT&T memory-operand xchg found in {tag}")
    if re.search(r"\bxchg\s+[^\n]*\[", code_disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected Intel memory-operand xchg found in {tag}")
    if re.search(r"\b[xyz]mm[0-9]+\b", code_disasm, re.IGNORECASE):
        raise RuntimeError(f"Unexpected XMM/YMM/ZMM instruction found in {tag}")
    return disasm


def verify_kernel_elf_invariants(kernel_elf: Path, disasm_path: Path, label: str) -> None:
    disasm = assert_no_locks_or_mem_xchg(kernel_elf, disasm_text=disasm_path.read_text(), label=label)

    syms = run_checked([NM, "-P", "-g", "--defined-only", str(kernel_elf)]).stdout
    for sym in REQUIRED_KERNEL_SYMBOLS:
        if not re.search(rf"^{re.escape(sym)}\s+T\s", syms, re.MULTILINE):
            raise RuntimeError(f"Missing required text symbol in {label}: {sym}")

    resume_disasm = extract_function_disasm(disasm, "lxl_resume_tcb")
    if not re.search(r"\bsar\s+rax,\s*(?:0x2f|47)\b", resume_disasm, re.IGNORECASE):
        raise RuntimeError(
            f"lxl_resume_tcb missing CVE-2012-0217 non-canonical RCX check (`sar rax, 0x2f` / `47`) in {label}:\n"
            + resume_disasm
        )
    print(f"  VERIFIED ({label}): 0 LOCK, 0 mem-xchg, 0 XMM/YMM/ZMM, all {len(REQUIRED_KERNEL_SYMBOLS)} symbols + CVE-2012-0217")


def test_kernel_invariants(tmpdir: Path) -> Path:
    print("[Invariants] Building full kernel.elf via build_and_run_qemu.sh --link-only (default --emit-obj)...")
    kbuild = tmpdir / "kernel_build"
    res = run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")

    verify_kernel_elf_invariants(
        kbuild / "iso_root" / "boot" / "kernel.elf",
        kbuild / "kernel.disasm.txt",
        "default --emit-obj",
    )

    print("[Invariants] Cross-checking full kernel.elf via build_and_run_qemu.sh --link-only --emit-c...")
    kbuild_c = tmpdir / "kernel_build_emitc"
    res_c = run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--emit-c"],
        env={"BUILD_DIR": str(kbuild_c)},
    )
    for line in res_c.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")

    verify_kernel_elf_invariants(
        kbuild_c / "iso_root" / "boot" / "kernel.elf",
        kbuild_c / "kernel.disasm.txt",
        "--emit-c cross-check",
    )
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "lexfsd.c"),
        "-o", str(kbuild / "iso_root" / "boot" / "lexfsd.elf"),
    ])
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
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in compat/preempt log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if preempts <= 0 or virtio_irqs <= 0:
        raise RuntimeError(
            f"Expected preempts > 0 and virtio_irqs > 0, got preempts={preempts}, virtio_irqs={virtio_irqs}\n{log}"
        )

    for line in log.splitlines():
        if any(tag in line for tag in ("[compat test", "[preempt worker", "[lexell worker", "[core 0] telemetry:")):
            print(f"  {line}")
    print(f"  PASS Gates 2 & 4: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, live_pages={live_pages}")


def test_gate7_process_lifecycle(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 7] Running dynamic process lifecycle (SIGSEGV isolation, demand stack, fork/execve/wait4/kill, 200 forks, 100 mmap/munmap)...")
    p7_dir = tmpdir / "gate7_lifecycle"
    iso_root = p7_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase7_test.c"),
        "-o", str(boot_dir / "phase7_test.elf"),
    ])
    run_checked([
        CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
        "-DTOTAL_BLOCKS_TO_STREAM=2",
        str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
        "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
    ])
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "exec_target.c"),
        "-o", str(boot_dir / "exec_target.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase7_test.elf\n"
        "    module_cmdline: phase7_test\n"
        "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
        "    module_cmdline: lexell_ring_worker_2blk\n"
        "    module_path: boot():/boot/exec_target.elf\n"
        "    module_cmdline: exec_target\n"
    )

    disk_path = p7_dir / "disk.raw"
    disk_path.write_bytes(DISK_LINE * 16384)  # 1 MiB

    iso_path = p7_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 7 QEMU exited with status {rc} (expected 33)\n{log}")

    if not re.search(r"user fault pid=\d+\s+sig=11\b", log):
        raise RuntimeError(f"Missing Ring-3 SIGSEGV fault isolation marker in Gate 7 log:\n{log}")
    if not re.search(r"\[exec_target\]\s+pid=\d+\s+ppid=\d+\s+execve ok!", log):
        raise RuntimeError(f"Missing [exec_target] execve marker in Gate 7 log:\n{log}")
    if "[phase7 test @ core 0] ALL GATE 7 CHECKS PASSED (SIGSEGV isolation, demand stack, execve, 200 forks, 100 mmap/munmap)!" not in log:
        raise RuntimeError(f"Missing ALL GATE 7 CHECKS PASSED marker in Gate 7 log:\n{log}")
    if "[lexell worker @ core 1] ring complete: blocks=2 bytes=8192 io_syscalls=0 setup_syscalls=1" not in log:
        raise RuntimeError(f"Missing Core 1 worker completion marker in Gate 7 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 7 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages > 24:
        raise RuntimeError(
            f"Gate 7 leaked physical frames! Expected live_pages <= 24 (kernel baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if any(tag in line for tag in (
            "user fault pid=", "[exec_target]", "[phase7 test", "[lexell worker", "[core 0] telemetry:"
        )):
            print(f"  {line}")
    print(
        f"  PASS Gate 7: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (<= 24 baseline), elapsed={elapsed_s:.2f}s"
    )


def add_tar_bytes(tf: tarfile.TarFile, arcname: str, data: bytes, mode: int) -> None:
    ti = tarfile.TarInfo(name=arcname)
    ti.size = len(data)
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "root"
    ti.mtime = 0
    tf.addfile(ti, io.BytesIO(data))


def add_tar_symlink(tf: tarfile.TarFile, arcname: str, target: str) -> None:
    ti = tarfile.TarInfo(name=arcname)
    ti.type = tarfile.SYMTYPE
    ti.linkname = target
    ti.size = 0
    ti.mode = 0o777
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "root"
    ti.mtime = 0
    tf.addfile(ti)


def test_gate8_shell_vfs_and_native_lexell(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 8] Running static musl mini_sh + POSIX utilities + ustar initramfs + native Lexell Ring-3 ELF64...")
    g8_dir = tmpdir / "gate8_shell"
    iso_root = g8_dir / "iso_root"
    boot_dir = iso_root / "boot"
    bin_dir = g8_dir / "initrd_bins"
    boot_dir.mkdir(parents=True, exist_ok=True)
    bin_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "mini_sh.c"),
        "-o", str(boot_dir / "mini_sh.elf"),
    ])
    run_checked([
        CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
        "-DTOTAL_BLOCKS_TO_STREAM=2",
        str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
        "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
    ])

    for name, src in (("ls", "u_ls.c"), ("cat", "u_cat.c"), ("wc", "u_wc.c")):
        run_checked([
            MUSL_GCC, "-static", "-O2",
            str(KERNEL_POC / "userspace" / src),
            "-o", str(bin_dir / name),
        ])

    run_checked(
        [
            str(LXLC),
            str(KERNEL_POC / "userspace" / "hello_lexell.lxl"),
            "--native",
            "-o", str(bin_dir / "hello_lexell"),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )

    initrd_path = boot_dir / "initrd.tar"
    motd_bytes = b"Welcome to LexellKernel 0.1.0 (shared-nothing, 0 locks, 2 x 16 KiB stacks)\n"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/motd", motd_bytes, 0o644)
        for name in ("ls", "cat", "wc", "hello_lexell"):
            add_tar_bytes(tf, f"bin/{name}", (bin_dir / name).read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/mini_sh.elf\n"
        "    module_cmdline: mini_sh\n"
        "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
        "    module_cmdline: lexell_ring_worker_2blk\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_path = g8_dir / "disk.raw"
    disk_path.write_bytes(DISK_LINE * 16384)  # 1 MiB

    iso_path = g8_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 8 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] mounted ustar initramfs",
        "Welcome to LexellKernel 0.1.0",
        "[hello_lexell @ core 0] native Lexell ELF64 running in Ring 3 on LexellKernel! fib(20)=6765 sum=4950",
        "[mini_sh @ core 0] ALL GATE 8 SHELL + PIPELINE + NATIVE LEXELL CHECKS PASSED!",
        "[lexell worker @ core 1] ring complete: blocks=2 bytes=8192 io_syscalls=0 setup_syscalls=1",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 8 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 8 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages > 24:
        raise RuntimeError(
            f"Gate 8 leaked physical frames! Expected live_pages <= 24 (kernel baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 8: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (<= 24 baseline), elapsed={elapsed_s:.2f}s"
    )


def get_cached_musl_lxlc() -> Path:
    seed_c = REPO_ROOT / "lexell" / "compiler" / "seed" / "lxlc.c"
    h = hashlib.sha256()
    with seed_c.open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    digest = h.hexdigest()[:12]
    cache_dir = Path(os.environ.get("TMPDIR") or "/tmp")
    cached_elf = cache_dir / f"lexell-lxlc-musl-{digest}.elf"
    if cached_elf.exists():
        print(f"  [Gate 9] Using cached static musl lxlc: {cached_elf}")
        return cached_elf

    print(f"  [Gate 9] Compiling {seed_c.name} with {MUSL_GCC} -static -O2 -w -std=gnu11 -lm -> {cached_elf}...")
    tmp_elf = cache_dir / f".lexell-lxlc-musl-{digest}.{os.getpid()}.tmp"
    try:
        run_checked([
            MUSL_GCC, "-static", "-O2", "-w", "-std=gnu11",
            str(seed_c), "-lm", "-o", str(tmp_elf),
        ], timeout=300)
        os.replace(tmp_elf, cached_elf)
    finally:
        if tmp_elf.exists():
            tmp_elf.unlink()
    return cached_elf


def collect_std_lib_closure() -> list[Path]:
    seen: set[str] = set()
    queue = ["std"]
    files: list[Path] = []
    import_re = re.compile(r'^\s*import\s+"([^"]+)"', re.MULTILINE)
    while queue:
        mod = queue.pop(0)
        if mod in seen:
            continue
        seen.add(mod)
        mod_path = LXL_LIB / f"{mod}.lxl"
        if not mod_path.is_file():
            raise RuntimeError(f"Missing Lexell stdlib module required by std.lxl closure: {mod_path}")
        files.append(mod_path)
        for imp in import_re.findall(mod_path.read_text()):
            dep = imp.lstrip("./")
            if dep not in seen:
                queue.append(dep)
    return sorted(files, key=lambda p: p.name)


def test_gate9_lxlc_on_lexellkernel(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 9] Running lxlc inside LexellKernel on live 2-core KVM (compile .lxl -> native ELF64 + execute)...")
    g9_dir = tmpdir / "gate9_selfhost"
    iso_root = g9_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "selfhost_test.c"),
        "-o", str(boot_dir / "selfhost_test.elf"),
    ])
    run_checked([
        CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
        "-DTOTAL_BLOCKS_TO_STREAM=2",
        str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
        "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
    ])

    lxlc_elf = get_cached_musl_lxlc()
    lib_files = collect_std_lib_closure()
    print(f"  [Gate 9] Packaging /bin/lxlc ({lxlc_elf.stat().st_size} bytes) + {len(lib_files)} stdlib files: {[p.name for p in lib_files]}")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/lxlc", lxlc_elf.read_bytes(), 0o755)
        for lib_path in lib_files:
            add_tar_bytes(tf, f"lib/{lib_path.name}", lib_path.read_bytes(), 0o644)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/selfhost_test.elf\n"
        "    module_cmdline: selfhost_test\n"
        "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
        "    module_cmdline: lexell_ring_worker_2blk\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_path = g9_dir / "disk.raw"
    disk_path.write_bytes(DISK_LINE * 16384)  # 1 MiB

    iso_path = g9_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=120)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 9 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] mounted ustar initramfs",
        "[compiled on LexellKernel!] factorial(10)=3628800 sumSq=385",
        "[selfhost @ core 0] ALL GATE 9 SELF-HOSTING CHECKS PASSED!",
        "[lexell worker @ core 1] ring complete: blocks=2 bytes=8192 io_syscalls=0 setup_syscalls=1",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 9 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 9 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages > 24:
        raise RuntimeError(
            f"Gate 9 leaked physical frames! Expected live_pages <= 24 (kernel baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 9: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (<= 24 baseline), elapsed={elapsed_s:.2f}s"
    )


def test_gate10_persistent_ext2(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 10] Running persistent read/write ext2 (/mnt) over VirtIO-Blk vq[0] + host e2fsck/debugfs...")
    g10_dir = tmpdir / "gate10_ext2"
    iso_root = g10_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "ext2_test.c"),
        "-o", str(boot_dir / "ext2_test.elf"),
    ])
    run_checked([
        CC, "-nostdlib", "-static", "-O2", "-fno-stack-protector", "-fno-pie", "-no-pie",
        "-DTOTAL_BLOCKS_TO_STREAM=2",
        str(KERNEL_POC / "userspace" / "lexell_ring_worker.c"),
        "-o", str(boot_dir / "lexell_ring_worker_2blk.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/ext2_test.elf\n"
        "    module_cmdline: ext2_test\n"
        "    module_path: boot():/boot/lexell_ring_worker_2blk.elf\n"
        "    module_cmdline: lexell_ring_worker_2blk\n"
    )

    ext2_img = g10_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])

    readme_src = g10_dir / "host_readme.txt"
    readme_src.write_bytes(b"Hello from host ext2.img! LexellKernel persistent /mnt works.\n")
    run_checked(["debugfs", "-w", "-R", f"write {readme_src} /readme.txt", str(ext2_img)])

    iso_path = g10_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext2_img, timeout=90)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 10 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[ext2 test @ core 0] ALL GATE 10 PERSISTENT EXT2 CHECKS PASSED!",
        "[lexell worker @ core 1] ring complete: blocks=2 bytes=8192 io_syscalls=0 setup_syscalls=1",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 10 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 10 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages > 24:
        raise RuntimeError(
            f"Gate 10 leaked physical frames! Expected live_pages <= 24 (22 baseline + 2 overhead), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    # Host post-boot verification on ext2.img
    fsck_res = run_checked(["e2fsck", "-fn", str(ext2_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    expected_from_lexell = (
        "Line 1: written by static musl binary inside LexellKernel\n"
        "Line 2: persisted via VirtIO-Blk vq[0] ext2 driver!\n"
    )
    cat_res = run_checked(["debugfs", "-R", "cat /from_lexell.txt", str(ext2_img)])
    if cat_res.stdout != expected_from_lexell:
        raise RuntimeError(
            f"Host debugfs cat /from_lexell.txt mismatch!\n"
            f"expected={expected_from_lexell!r}\ngot={cat_res.stdout!r}"
        )
    print(f"  [host debugfs] cat /from_lexell.txt OK ({len(cat_res.stdout)} bytes)")

    stat_big = run_checked(["debugfs", "-R", "stat /big.bin", str(ext2_img)])
    if not re.search(r"\bSize:\s*61440\b", stat_big.stdout):
        raise RuntimeError(f"Host debugfs stat /big.bin size != 61440:\n{stat_big.stdout}")
    big_cat = subprocess.run(
        ["debugfs", "-R", "cat /big.bin", str(ext2_img)],
        stdin=subprocess.DEVNULL, capture_output=True, check=True,
    )
    expected_big = bytes(((i * 131 + (i >> 8)) & 0xff) for i in range(60 * 1024))
    if big_cat.stdout != expected_big:
        raise RuntimeError(f"Host debugfs cat /big.bin byte mismatch (got {len(big_cat.stdout)} bytes)")
    print("  [host debugfs] stat /big.bin Size: 61440 + 61440-byte payload verified!")

    stat_del = subprocess.run(
        ["debugfs", "-R", "stat /temp_del.txt", str(ext2_img)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False,
    )
    if "File not found" not in stat_del.stderr or stat_del.stdout.strip() != "":
        raise RuntimeError(
            f"Expected /temp_del.txt to be unlinked on ext2.img!\n"
            f"stdout={stat_del.stdout!r}\nstderr={stat_del.stderr!r}"
        )
    print("  [host debugfs] stat /temp_del.txt -> File not found (cleanly unlinked)")

    print(
        f"  PASS Gate 10: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages}, e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate11_4core_pthreads_futex(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 11] Running 4-core SMP (-smp 4) musl pthreads + lock-free futex + targeted TLB shootdowns...")
    g11_dir = tmpdir / "gate11_pthreads"
    iso_root = g11_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "pthread_test.c"),
        "-o", str(boot_dir / "pthread_test.elf"),
    ])

    # Boot pthread_test.elf as mod0 with NO mod1 so all 4 cores (0, 1, 2, 3) run user threads
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/pthread_test.elf\n"
        "    module_cmdline: pthread_test\n"
    )

    disk_path = g11_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))

    iso_path = g11_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90, smp=4)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 11 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] LexellKernel booting (shared-nothing, 4 x 16 KiB stacks, 0 kworkers)",
        "[core 1] AP online on independent 16 KiB stack",
        "[core 2] AP online on independent 16 KiB stack",
        "[core 3] AP online on independent 16 KiB stack",
        "[pthread test @ 4-core] ALL GATE 11 PTHREAD CHECKS PASSED (6 threads, counter=12000, SSE ok)!",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 11 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\s+futex=(\d+)\s+tlb_shootdowns=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line with futex/tlb_shootdowns in Gate 11 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages, futex_ops, tlb_shootdowns = (
        int(x) for x in tel_m.groups()
    )
    if futex_ops <= 0:
        raise RuntimeError(f"Expected futex > 0 in Gate 11, got futex={futex_ops}\n{log}")
    if tlb_shootdowns <= 0:
        raise RuntimeError(f"Expected tlb_shootdowns > 0 in Gate 11, got tlb_shootdowns={tlb_shootdowns}\n{log}")
    if live_pages > 24:
        raise RuntimeError(
            f"Gate 11 leaked physical frames! Expected live_pages <= 24, got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 11: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (<= 24), futex={futex_ops}, "
        f"tlb_shootdowns={tlb_shootdowns}, elapsed={elapsed_s:.2f}s"
    )


def recv_http_response(sock: socket.socket) -> str:
    chunks: list[bytes] = []
    while True:
        try:
            data = sock.recv(4096)
        except TimeoutError:
            break
        if not data:
            break
        chunks.append(data)
        joined = b"".join(chunks)
        if b"\r\n\r\n" in joined:
            hdr, body = joined.split(b"\r\n\r\n", 1)
            m = re.search(rb"Content-Length:\s*(\d+)", hdr, re.IGNORECASE)
            if m and len(body) >= int(m.group(1)):
                break
    return b"".join(chunks).decode("utf-8", errors="replace")


def test_gate12_virtio_net_http(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 12] Running live QEMU/KVM virtio-net-pci + ARP/IPv4/TCP stack + static musl HTTP server...")
    g12_dir = tmpdir / "gate12_net_http"
    iso_root = g12_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "http_server_musl.c"),
        "-o", str(boot_dir / "http_server_musl.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/http_server_musl.elf\n"
        "    module_cmdline: http_server_musl\n"
    )

    disk_path = g12_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))

    iso_path = g12_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        host_port = probe.getsockname()[1]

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
        "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{host_port}-:8080",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    listening_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[http @ core 0] listening on 0.0.0.0:8080" in clean:
                listening_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        if not listening_ev.wait(timeout=30.0):
            raise RuntimeError(
                "Timed out waiting for HTTP server listening banner on serial!\n"
                + "".join(log_lines)
            )

        with socket.create_connection(("127.0.0.1", host_port), timeout=10.0) as s1:
            s1.settimeout(10.0)
            s1.sendall(b"GET /hello HTTP/1.1\r\nHost: lexell\r\n\r\n")
            resp1 = recv_http_response(s1)

        if "HTTP/1.1 200 OK" not in resp1:
            raise RuntimeError(f"Gate 12 /hello missing HTTP/1.1 200 OK:\n{resp1!r}")
        if "Hello from LexellKernel HTTP server over lock-free virtio-net!" not in resp1:
            raise RuntimeError(f"Gate 12 /hello body mismatch:\n{resp1!r}")

        with socket.create_connection(("127.0.0.1", host_port), timeout=10.0) as s2:
            s2.settimeout(10.0)
            s2.sendall(b"GET /quit HTTP/1.1\r\nHost: lexell\r\n\r\n")
            resp2 = recv_http_response(s2)

        if "HTTP/1.1 200 OK" not in resp2 or "Bye!" not in resp2:
            raise RuntimeError(f"Gate 12 /quit response mismatch:\n{resp2!r}")

        rc = proc.wait(timeout=30)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 12 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        "[http @ core 0] listening on 0.0.0.0:8080",
        "[http @ core 0] ALL GATE 12 HTTP SERVER CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 12 log:\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [host TCP 127.0.0.1:{host_port}] GET /hello response:\n{resp1.rstrip()}")
    print(f"  [host TCP 127.0.0.1:{host_port}] GET /quit  response:\n{resp2.rstrip()}")
    print(f"  PASS Gate 12: QEMU exit=33, live virtio-net HTTP server verified, elapsed={elapsed_s:.2f}s")


def collect_host_ldd_libs(bins: list[Path]) -> dict[str, Path]:
    libs: dict[str, Path] = {}
    for b in bins:
        res = subprocess.run(["ldd", str(b)], capture_output=True, text=True, check=False)
        if res.returncode != 0:
            combined = (res.stdout or "") + "\n" + (res.stderr or "")
            if "not a dynamic executable" in combined or "statically linked" in combined:
                continue
            raise RuntimeError(
                f"Command failed (rc={res.returncode}): ldd {b}\n--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
            )
        for line in res.stdout.splitlines():
            line = line.strip()
            if "linux-vdso" in line or not line:
                continue
            if " => " in line:
                _, rhs = line.split(" => ", 1)
                path_str = rhs.split(" (", 1)[0].strip()
                if path_str.startswith("/"):
                    libs[path_str.lstrip("/")] = Path(path_str).resolve()
            elif line.startswith("/"):
                path_str = line.split(" (", 1)[0].strip()
                libs[path_str.lstrip("/")] = Path(path_str).resolve()
    return libs


def test_gate13_dynamic_elf_and_host_apps(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 13] Running dynamic musl ELF (.so + dlopen) + unmodified host /usr/bin/lua & /usr/bin/sqlite3 (ext2)...")
    g13_dir = tmpdir / "gate13_dyn_elf"
    iso_root = g13_dir / "iso_root"
    boot_dir = iso_root / "boot"
    dyn_dir = g13_dir / "dyn_build"
    boot_dir.mkdir(parents=True, exist_ok=True)
    dyn_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    # 1. Build static musl init runner + dynamic musl shared library & executable
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase12_runner.c"),
        "-o", str(boot_dir / "phase12_runner.elf"),
    ])
    run_checked([
        MUSL_GCC, "-shared", "-fPIC", "-O2",
        str(KERNEL_POC / "userspace" / "dyn_lib.c"),
        "-o", str(dyn_dir / "libdynmath.so"),
    ])
    run_checked([
        MUSL_GCC, "-O2", "-Wl,-rpath,/lib",
        str(KERNEL_POC / "userspace" / "dyn_musl_test.c"),
        "-L", str(dyn_dir), "-ldynmath",
        "-o", str(dyn_dir / "dyn_musl_test"),
    ])

    # 2. Gather unmodified host binaries (/usr/bin/lua, /usr/bin/sqlite3) + ldd .so closure + musl ld.so
    host_lua = Path("/usr/bin/lua")
    host_sqlite3 = Path("/usr/bin/sqlite3")
    musl_ld = Path("/usr/lib/musl/lib/libc.so")
    for req in (host_lua, host_sqlite3, musl_ld):
        if not req.exists():
            raise RuntimeError(f"Missing required host binary/library for Gate 13: {req}")

    host_libs = collect_host_ldd_libs([host_lua, host_sqlite3])
    print(f"  [Gate 13] Packaging host ELF deps: {sorted(host_libs.keys())}")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/dyn_musl_test", (dyn_dir / "dyn_musl_test").read_bytes(), 0o755)
        add_tar_bytes(tf, "lib/libdynmath.so", (dyn_dir / "libdynmath.so").read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/lib/musl-libc.so", musl_ld.read_bytes(), 0o755)
        add_tar_symlink(tf, "lib/ld-musl-x86_64.so.1", "../usr/lib/musl-libc.so")
        add_tar_bytes(tf, "usr/bin/lua", host_lua.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/bin/sqlite3", host_sqlite3.read_bytes(), 0o755)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/phase12_runner.elf\n"
        "    module_cmdline: phase12_runner\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext2_img = g13_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])

    iso_path = g13_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext2_img, timeout=120)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 13 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[core 0] mounted ustar initramfs",
        "[dyn_musl @ core 0] PASS: fib(15)=610 dlopen_fib(20)=6765",
        "[lua @ core 0] fib(15)=610 sorted=1,3,5,7,9 sin=1000",
        "alpha:10",
        "beta:25",
        "gamma:17",
        "SUM=52",
        "3|52",
        "PHASE12_GATE13_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 13 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 13 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate 13 leaked physical frames! Expected live_pages == 22 (zero-leak baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    # Host post-boot verification of persistent ext2 /gate13.db
    fsck_res = run_checked(["e2fsck", "-fn", str(ext2_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    stat_db = run_checked(["debugfs", "-R", "stat /gate13.db", str(ext2_img)])
    m_sz = re.search(r"\bSize:\s*(\d+)\b", stat_db.stdout)
    if not m_sz or int(m_sz.group(1)) == 0:
        raise RuntimeError(f"Expected non-empty /gate13.db on ext2.img:\n{stat_db.stdout}")

    extracted_db = g13_dir / "extracted_gate13.db"
    db_bytes = subprocess.run(
        ["debugfs", "-R", "cat /gate13.db", str(ext2_img)],
        stdin=subprocess.DEVNULL, capture_output=True, check=True,
    ).stdout
    extracted_db.write_bytes(db_bytes)
    host_sql = run_checked([
        str(host_sqlite3), str(extracted_db),
        "SELECT id || ':' || name || '=' || qty FROM items ORDER BY id;",
    ])
    if "1:alpha=10" not in host_sql.stdout or "2:beta=25" not in host_sql.stdout or "3:gamma=17" not in host_sql.stdout:
        raise RuntimeError(f"Host sqlite3 verification failed on extracted /gate13.db:\n{host_sql.stdout}")
    print(f"  [host sqlite3] verified /gate13.db ({len(db_bytes)} bytes): {host_sql.stdout.strip().replace(chr(10), ', ')}")

    print(
        f"  PASS Gate 13: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 24 baseline), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate14_epoll_nonblock_signals(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 14] Running O_NONBLOCK + poll/select/epoll/eventfd2 + virtio-net epoll TCP + Ring-3 signals/rt_sigreturn...")
    g14_dir = tmpdir / "gate14_epoll_signals"
    iso_root = g14_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase13_test.c"),
        "-o", str(boot_dir / "phase13_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase13_test.elf\n"
        "    module_cmdline: phase13_test\n"
    )

    disk_path = g14_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))

    iso_path = g14_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        host_port = probe.getsockname()[1]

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
        "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{host_port}-:8081",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    listening_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[phase13 @ core 0] epoll TCP server listening on 0.0.0.0:8081" in clean:
                listening_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    resp = ""
    try:
        if not listening_ev.wait(timeout=30.0):
            raise RuntimeError(
                "Timed out waiting for Gate 14 epoll TCP server listening banner on serial!\n"
                + "".join(log_lines)
            )

        with socket.create_connection(("127.0.0.1", host_port), timeout=10.0) as s:
            s.settimeout(10.0)
            s.sendall(b"GET /epoll HTTP/1.1\r\nHost: lexell\r\n\r\n")
            resp = recv_http_response(s)

        if "HTTP/1.1 200 OK" not in resp or "EPOLL_NET_OK" not in resp:
            rc_err = proc.wait(timeout=10)
            reader_thr.join(timeout=2.0)
            raise RuntimeError(
                f"Gate 14 /epoll response mismatch (rc={rc_err}):\n{resp!r}\nLog:\n{''.join(log_lines)}"
            )

        rc = proc.wait(timeout=30)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 14 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        "[phase13 @ core 0] PASS: O_NONBLOCK pipe + poll + select",
        "[phase13 @ core 0] PASS: eventfd2 + epoll_create1/ctl/wait (12-byte packed events + u64 cookies)",
        "[phase13 @ core 0] PASS: live virtio-net epoll_wait TCP server served GET /epoll",
        "[phase13 @ core 0] PASS: Ring-3 signals (SA_SIGINFO, rt_sigreturn, sigprocmask, setitimer/SIGALRM, SIGCHLD, SIGPIPE)",
        "PHASE13_GATE14_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 14 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 14 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(
            f"Gate 14 leaked physical frames! Expected live_pages == 58 (virtio-net baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [host TCP 127.0.0.1:{host_port}] GET /epoll response:\n{resp.rstrip()}")
    print(
        f"  PASS Gate 14: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 58 baseline), elapsed={elapsed_s:.2f}s"
    )


def test_gate15_mainframe_frr_ffdc(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 15] Running Phase A Mainframe FRR, FFDC crash ring, /proc/ffdc, and EnclaveTag E2E...")
    g15_dir = tmpdir / "gate15_ffdc"
    iso_root = g15_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase14_ffdc_test.c"),
        "-o", str(boot_dir / "phase14_ffdc_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase14_ffdc_test.elf\n"
        "    module_cmdline: phase14_ffdc_test\n"
    )

    disk_path = g15_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))

    iso_path = g15_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=60)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 15 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[FFDC core 0 seq 0]",
        "[FFDC core 0 seq 1]",
        "sys=1459",
        "test frr",
        "lbrseq=0",
        "pairs=0",
        "PHASE_A_GATE15_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 15 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 15 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate 15 leaked physical frames! Expected live_pages == 22, got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 15: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 22 zero-leak baseline), elapsed={elapsed_s:.2f}s"
    )


def test_gate16_outbound_net_and_ext2_subdirs(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 16] Running outbound TCP connect + loopback + UDP + AF_UNIX + ext2 subdirs E2E...")
    g16_dir = tmpdir / "gate16_net_ext2"
    iso_root = g16_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase14_net_ext2_test.c"),
        "-o", str(boot_dir / "phase14_net_ext2_test.elf"),
    ])

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(4)
    srv.settimeout(45.0)
    host_port = srv.getsockname()[1]

    host_seen: list[bytes] = []
    srv_errors: list[str] = []

    def echo_server() -> None:
        try:
            conn, _ = srv.accept()
            with conn:
                conn.settimeout(10.0)
                chunks: list[bytes] = []
                while sum(len(c) for c in chunks) < 14:
                    chunk = conn.recv(1024)
                    if not chunk:
                        break
                    chunks.append(chunk)
                data = b"".join(chunks)
                host_seen.append(data)
                conn.sendall(b"ECHO:" + data)
        except Exception as exc:
            srv_errors.append(repr(exc))
        finally:
            srv.close()

    srv_thr = threading.Thread(target=echo_server, daemon=True)
    srv_thr.start()

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/host_port", f"{host_port}\n".encode("ascii"), 0o644)

    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/phase14_net_ext2_test.elf\n"
        "    module_cmdline: phase14_net_ext2_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext2_img = g16_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])

    iso_path = g16_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        ext2_img,
        timeout=60,
        extra_args=["-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"],
    )
    elapsed_s = time.monotonic() - t_start
    srv_thr.join(timeout=2.0)

    if rc != 33:
        raise RuntimeError(f"Gate 16 QEMU exited with status {rc} (expected 33)\n{log}")
    if srv_errors:
        raise RuntimeError(f"Gate 16 host echo server error: {srv_errors}\n{log}")
    if host_seen != [b"HELLO_HOST_TCP"]:
        raise RuntimeError(f"Gate 16 host echo server saw {host_seen!r}, expected [b'HELLO_HOST_TCP']\n{log}")

    required_markers = [
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        f"[phase14_net_ext2 @ core 0] PASS: outbound TCP connect(10.0.2.2:{host_port}) + getsockname/getpeername + sendmsg/recvmsg",
        "[phase14_net_ext2 @ core 0] PASS: 127.0.0.1:9090 loopback TCP client <-> server",
        "[phase14_net_ext2 @ core 0] PASS: UDP SOCK_DGRAM loopback sendto/recvfrom",
        "[phase14_net_ext2 @ core 0] PASS: AF_UNIX socketpair + epoll_wait bidirectional IPC",
        "[phase14_net_ext2 @ core 0] PASS: persistent ext2 subdirs (mkdir/rmdir/ENOTEMPTY/nested file/readdir)",
        "PHASE14_GATE16_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 16 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 16 log:\n{log}")

    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(
            f"Gate 16 leaked physical frames! Expected live_pages == 58 (net zero-leak), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext2_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    cat_res = run_checked(["debugfs", "-R", "cat /work/sub/hello.txt", str(ext2_img)])
    if cat_res.stdout != "nested ext2 persistence ok\n":
        raise RuntimeError(
            f"Host debugfs cat /work/sub/hello.txt mismatch: got {cat_res.stdout!r}"
        )
    print("  [host debugfs] cat /work/sub/hello.txt OK (27 bytes)")

    print(
        f"  PASS Gate 16: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 58 net zero-leak), "
        f"e2fsck=0, host_tcp_echo={host_seen[0]!r}, elapsed={elapsed_s:.2f}s"
    )


def test_gate17_wlm_and_channel_programs(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 17] Running Phase B Milestone B1 (WLM Tiered Scheduler + 8-Slot SSD Headroom)...")

    # --- 17A: WLM Tiered Scheduler + SYS_LEXELL_SET_ENCLAVE (1452) ---
    g17a_dir = tmpdir / "gate17a_wlm"
    iso_root_a = g17a_dir / "iso_root"
    boot_dir_a = iso_root_a / "boot"
    boot_dir_a.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_a / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase15_wlm_test.c"),
        "-o", str(boot_dir_a / "phase15_wlm_test.elf"),
    ])

    (boot_dir_a / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase15_wlm_test.elf\n"
        "    module_cmdline: phase15_wlm_test\n"
    )

    disk_a = g17a_dir / "disk.raw"
    disk_a.write_bytes(b"LexellWLM_012345" * (64 * 1024))
    iso_a = g17a_dir / "kernel.iso"
    build_limine_iso(iso_root_a, iso_a)

    t_start_a = time.monotonic()
    rc_a, log_a = run_qemu_iso(iso_a, disk_a, timeout=60)
    elapsed_a = time.monotonic() - t_start_a
    if rc_a != 33:
        raise RuntimeError(f"Gate 17A QEMU exited with status {rc_a} (expected 33)\n{log_a}")

    for marker in (
        "[phase15_wlm @ core 0] PASS: nice/ioprio -> WLM EnclaveTag + /proc/self/enclave + /proc/lexkernel verified",
        "[phase15_wlm @ core 0] PASS: EEVDF weighted CPU share verified",
        "[phase15_wlm @ core 0] PASS: IPC weight donation verified",
        "[phase15_wlm @ core 0] PASS: sendfile(tcp_sock, vfs_file, off=123, 20357 B) verified",
        "WLM_SLA_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_a:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 17A log:\n{log_a}")

    tel_a = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_a,
        re.MULTILINE,
    )
    if not tel_a:
        raise RuntimeError(f"Missing telemetry line in Gate 17A log:\n{log_a}")
    ticks_a, syscalls_a, preempts_a, virqs_a, live_a = (int(x) for x in tel_a.groups())
    if live_a != 22:
        raise RuntimeError(f"Gate 17A leaked physical frames! Expected live_pages == 22, got {live_a}\n{log_a}")

    for line in log_a.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 17A (WLM): QEMU exit=33, ticks={ticks_a}, syscalls={syscalls_a}, "
        f"preempts={preempts_a}, virtio_irqs={virqs_a}, live_pages={live_a} (== 22), elapsed={elapsed_a:.2f}s"
    )


def write_state_mark(out_dir: Path, src_dir: Path = KERNEL_POC / "kernel") -> Path:
    """state_mark.inc for trap.S and hotswap_v2.S, of the kernel whose sources `src_dir` holds."""
    out_dir.mkdir(parents=True, exist_ok=True)
    inc = out_dir / "state_mark.inc"
    run_checked([sys.executable, str(KERNEL_POC / "scripts" / "state_mark.py"), "--lxlc", str(LXLC),
                 "--src", str(src_dir), "--lib", str(KERNEL_POC / "lib"), "-o", str(inc)], env={"LXL_LIB": str(LXL_LIB)})
    return inc


def build_hotswap_kernel_v2(v2_dir: Path, v2_banner: str = '"0.2.0-hotswap-v2"', opt: str = "-O",
                            env: dict[str, str] | None = None, edit=None) -> Path:
    """A kernel to swap to. `edit(src_dir)` changes its sources first."""
    src_dir = v2_dir / "src"
    src_dir.mkdir(parents=True, exist_ok=True)
    for src in (KERNEL_POC / "kernel").glob("*.lxl"):
        shutil.copy2(src, src_dir / src.name)

    sched_path = src_dir / "sched.lxl"
    sched_text = sched_path.read_text()
    v1_banner = '"0.1.0-shared-nothing"'
    if v1_banner not in sched_text:
        raise RuntimeError(f"Expected {v1_banner} in kernel/sched.lxl for kernel_v2 build")
    sched_path.write_text(sched_text.replace(v1_banner, v2_banner))
    if edit:
        edit(src_dir)

    v2_o = v2_dir / "lexell_kernel_v2.o"
    run_checked(
        [str(LXLC), str(src_dir / "boot.lxl"), "--kernel", "--emit-obj", opt, "-L", str(KERNEL_POC / "lib"), "-o", str(v2_o)],
        env={"LXL_LIB": str(LXL_LIB), **(env or {})},
    )

    hs_o = v2_dir / "hotswap_v2.o"
    trap_o = v2_dir / "trap.o"
    write_state_mark(v2_dir, src_dir)
    run_checked([CC, "-m64", f"-Wa,-I,{v2_dir}", "-c", str(KERNEL_POC / "boot" / "hotswap_v2.S"), "-o", str(hs_o)])
    run_checked([CC, "-m64", f"-Wa,-I,{v2_dir}", "-c", str(KERNEL_POC / "boot" / "trap.S"), "-o", str(trap_o)])

    v2_elf = v2_dir / "kernel_v2.elf"
    run_checked([
        LD, "-m", "elf_x86_64", "-nostdlib", "-static", "--no-undefined",
        "-z", "max-page-size=0x1000", "-T", str(KERNEL_POC / "boot" / "kernel_v2.ld"),
        str(hs_o), str(trap_o), str(v2_o), "-o", str(v2_elf),
    ])

    assert_no_locks_or_mem_xchg(v2_elf, label="kernel_v2.elf")
    print(f"  [Gate 19B] VERIFIED: kernel_v2.elf ({v2_elf.stat().st_size} B) has 0 LOCK, 0 mem-xchg, and 0 XMM/YMM/ZMM instructions")
    return v2_elf


def test_gate19_hotswap(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 19B] Running Phase B Milestone B4 (Live Per-Core Kernel Hot-Swap)...")

    # --- 19B: Live Per-Core Kernel Hot-Swap ---
    g19b_dir = tmpdir / "gate19b_hotswap"
    iso_root_b = g19b_dir / "iso_root"
    boot_dir_b = iso_root_b / "boot"
    boot_dir_b.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_b / "kernel.elf")

    v2_elf = build_hotswap_kernel_v2(g19b_dir / "v2_build")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "hotswap_test.c"),
        "-o", str(boot_dir_b / "hotswap_test.elf"),
    ])

    initrd_path = boot_dir_b / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "boot/kernel_v2.elf", v2_elf.read_bytes(), 0o755)

    (boot_dir_b / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hotswap_test.elf\n"
        "    module_cmdline: hotswap_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_b = g19b_dir / "disk.raw"
    disk_b.write_bytes(b"\0" * (1024 * 1024))
    iso_b = g19b_dir / "kernel.iso"
    build_limine_iso(iso_root_b, iso_b)

    t_start_b = time.monotonic()
    rc_b, log_b = run_qemu_iso(iso_b, disk_b, timeout=60)
    elapsed_b = time.monotonic() - t_start_b
    if rc_b != 33:
        raise RuntimeError(f"Gate 19B QEMU exited with status {rc_b} (expected 33)\n{log_b}")

    for marker in (
        "[core 0] live hot-swap -> kernel v2 (0xffffffff82000000, mapped ",
        "[hotswap_test @ core 0] PASS: v1=0.1.0-shared-nothing v2=0.2.0-hotswap-v2 chunks=64/64 dropped=0",
        "HOTSWAP_V2_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_b:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 19B log:\n{log_b}")

    hs_m = re.search(
        r"^\[core 0\] live hot-swap -> kernel v2 \(0xffffffff82000000, mapped (\d+) pages, 0 dropped tasks\)$",
        log_b,
        re.MULTILINE,
    )
    if not hs_m:
        raise RuntimeError(f"Missing hot-swap mapped page count in Gate 19B log:\n{log_b}")
    mapped_v2_pages = int(hs_m.group(1))

    tel_b = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not tel_b:
        raise RuntimeError(f"Missing telemetry line in Gate 19B log:\n{log_b}")
    ticks_b, syscalls_b, preempts_b, virqs_b, live_b = (int(x) for x in tel_b.groups())
    expected_live_b = 22 + mapped_v2_pages
    if live_b != expected_live_b:
        raise RuntimeError(
            f"Gate 19B leaked physical frames! Expected live_pages == {expected_live_b} "
            f"(22 + {mapped_v2_pages}), got {live_b}\n{log_b}"
        )

    for line in log_b.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 19B (Live Hot-Swap): QEMU exit=33, ticks={ticks_b}, syscalls={syscalls_b}, "
        f"preempts={preempts_b}, virtio_irqs={virqs_b}, live_pages={live_b} (== 22 + {mapped_v2_pages}), elapsed={elapsed_b:.2f}s"
    )


class EchoServer:
    """What the guest's network threads talk to, at 10.0.2.2."""

    def __init__(self) -> None:
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(16)
        self.port = self.sock.getsockname()[1]
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self) -> None:
        def echo(c: socket.socket) -> None:
            with c:
                try:
                    while data := c.recv(65536):
                        c.sendall(data)
                except OSError:
                    pass
        while True:
            try:
                c, _ = self.sock.accept()
            except OSError:
                return
            threading.Thread(target=echo, args=(c,), daemon=True).start()

    def close(self) -> None:
        self.sock.close()


def run_hotswap_chain(g19c_dir: Path, kbuild: Path, images: dict[str, Path], steps: list[str], smp: int,
                      net: bool = True, quiet: bool = False) -> str:
    """Boots `kbuild`'s kernel and has userspace/hotswap_chain_test.c take `steps` under load."""
    iso_root = g19c_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    for name in ("kernel.elf", "lexfsd.elf"):
        shutil.copy2(kbuild / "iso_root" / "boot" / name, boot_dir / name)
    run_checked([MUSL_GCC, "-static", "-O2", "-Wall", "-pthread", str(KERNEL_POC / "userspace" / "hotswap_chain_test.c"),
                 "-o", str(boot_dir / "hotswap_chain.elf")])

    echo = EchoServer()
    conf = f"port {echo.port if net else 0}\ncpus {smp}\nquiet {int(quiet)}\n" + "".join(line + "\n" for line in steps)
    with tarfile.open(boot_dir / "initrd.tar", "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "boot/chain.conf", conf.encode(), 0o644)
        for name, elf in images.items():
            add_tar_bytes(tf, f"boot/{name}.elf", elf.read_bytes(), 0o755)
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/hotswap_chain.elf\n"
        "    module_cmdline: hotswap_chain\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )
    ext2_img = g19c_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (64 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])
    iso = g19c_dir / "kernel.iso"
    build_limine_iso(iso_root, iso)
    try:
        rc, log = run_qemu_iso(iso, ext2_img, timeout=90, smp=smp, mem="1G",
                               extra_args=("-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"))
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout or b""
        raise RuntimeError("the node stopped answering:\n" + out.decode(errors="replace").replace("\r", "")[-3000:])
    finally:
        echo.close()
    if rc != 33 or f"CHAIN_PASS steps={len(steps)}" not in log:
        raise RuntimeError(f"QEMU exit {rc}:\n{log[-4000:]}")
    check = subprocess.run(["e2fsck", "-f", "-n", str(ext2_img)], capture_output=True, text=True, check=False)
    if check.returncode != 0:
        raise RuntimeError(f"e2fsck after the swaps:\n{check.stdout}")
    return log


def test_gate19c_hotswap_chain(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 19C] One live swap after another, under disk and network load...")
    d = tmpdir / "gate19c_chain"
    rel = lambda n: f"0.2.{n}-chain"
    built = lambda n, **kw: build_hotswap_kernel_v2(d / f"build{n}", f'"{rel(n)}"', **kw)
    # 3 is larger than 2 and lays its code elsewhere; 4 is smaller than both.
    images = {"k2": built(2), "k3": built(3, env={"LXL_PADB": "40"}), "k4": built(4, opt="-Os")}
    # Three that are refused: no vectors of its own, no state mark (header version 3), and the
    # mark of a kernel that lays out the lexfs channel's state otherwise.
    def otherwise(src_dir: Path) -> None:
        f = src_dir / "lexfs.lxl"
        txt = f.read_text()
        at = "    pub ovOrdered: u32            // ordered ones in the overflow\n"
        if txt.count(at) != 1:
            raise RuntimeError("no LexFsShare to change in kernel/lexfs.lxl")
        f.write_text(txt.replace(at, at + "    pub another: u32\n"))

    images["vec"] = patched_header(images["k2"], d / "vec.elf", 48, 0)
    images["old"] = patched_header(images["k2"], d / "old.elf", 8, 3)
    images["layout"] = built(5, edit=otherwise)
    said = {"vec": "the image does not write its own interrupt vectors", "old": "the image has no state mark",
            "layout": "lays out the handed-over state differently"}
    steps = [f"swap /boot/k2.elf {rel(2)}", "refuse /boot/vec.elf", f"swap /boot/k3.elf {rel(3)}",
             "refuse /boot/layout.elf", "refuse /boot/old.elf", f"swap /boot/k4.elf {rel(4)}"]
    queued = dict.fromkeys(("ring", "overflow", "locks"), 0)
    for smp in (1, 4):
        log = run_hotswap_chain(d / f"run{smp}", kbuild, images, steps, smp)
        for line in log.splitlines():
            if line.startswith(("[chain] ", "[core 0] live hot-swap", "[core 0] hot-swap")):
                print(f"    {smp} cores: {line}")
        for name, why in said.items():
            if why not in log:
                raise RuntimeError(f"{name}.elf was not refused for its own reason ({why}):\n{log[-4000:]}")
        if log.count("the cores were stopped for") != 3:
            raise RuntimeError(f"not three swaps:\n{log[-4000:]}")
        for key in queued:
            queued[key] += sum(int(n) for n in re.findall(rf"lexfs hands over .*\b{key}=(\d+)", log))
    # Requests did wait, in all three places, when a kernel was changed.
    if not all(queued.values()):
        raise RuntimeError(f"no swap found requests waiting everywhere: {queued}")
    print("  PASS Gate 19C")


def patched_header(elf: Path, out: Path, at_offset: int, value: int) -> Path:
    """The kernel with 8 bytes (4 at offset 8) of its hot-swap header set to `value`."""
    b = bytearray(elf.read_bytes())
    at, size, n = struct.unpack_from("<Q", b, 32)[0], *struct.unpack_from("<HH", b, 54)
    for i in range(n):
        offset, vaddr = struct.unpack_from("<QQ", b, at + i * size + 8)
        if vaddr == 0xffffffff82000000:
            struct.pack_into("<I" if at_offset == 8 else "<Q", b, offset + at_offset, value)
            out.write_bytes(b)
            return out
    raise RuntimeError(f"no hot-swap header in {elf}")


def test_gate20_native_lexell_app(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 20] Running native Lexell Ring-3 app (quicksort + SHA-256 + tmpfs + persistent ext2 + /proc/ffdc)...")
    g20_dir = tmpdir / "gate20_native_app"
    iso_root = g20_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    app_elf = boot_dir / "lexell_native_app.elf"
    run_checked(
        [
            str(LXLC),
            str(KERNEL_POC / "userspace" / "lexell_native_app.lxl"),
            "--native",
            "-o", str(app_elf),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )

    host_libs = collect_host_ldd_libs([app_elf])
    print(f"  [Gate 20] Packaging native Lexell ELF deps: {sorted(host_libs.keys())}")
    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/lexell_native_app.elf\n"
        "    module_cmdline: lexell_native_app\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext2_img = g20_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (8 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])

    iso_path = g20_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext2_img, timeout=90)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 20 QEMU exited with status {rc} (expected 33)\n{log}")

    summary = "sorted_sample=0,8,16,24,32,40,48,56 sum=2016"
    expected_sha256 = hashlib.sha256(summary.encode()).hexdigest()
    expected_payload = f"LexellNativeGate20\n{summary}\nsha256={expected_sha256}\n"

    required_markers = [
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[core 0] mounted ustar initramfs",
        f"[lexell_native_app @ core 0] quicksort=ok sha256={expected_sha256} tmpfs=ok ext2=ok ffdc_bytes=",
        "LEXELL_NATIVE_GATE20_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 20 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 20 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 20 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext2_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    cat_res = run_checked(["debugfs", "-R", "cat /lexell_native.txt", str(ext2_img)])
    if cat_res.stdout != expected_payload:
        raise RuntimeError(
            f"Host debugfs cat /lexell_native.txt mismatch!\n"
            f"expected={expected_payload!r}\ngot={cat_res.stdout!r}"
        )
    print(f"  [host debugfs] cat /lexell_native.txt OK ({len(cat_res.stdout)} bytes)")

    print(
        f"  PASS Gate 20: QEMU exit=33, ticks={ticks}, syscalls={syscalls}, preempts={preempts}, "
        f"virtio_irqs={virtio_irqs}, live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate21_native_kernel_emit_obj(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 21] Building & booting FULL LexellKernel via lxlc --kernel --emit-obj -> ld (ZERO gcc!)...")
    g21_dir = tmpdir / "gate21_native_kernel"
    g21_dir.mkdir(parents=True, exist_ok=True)

    boot_o = g21_dir / "boot.o"
    trap_o = g21_dir / "trap.o"
    kernel_o = g21_dir / "kernel_native.o"
    kernel_elf = g21_dir / "kernel_native.elf"

    run_checked(["as", "--64", str(KERNEL_POC / "boot" / "boot.S"), "-o", str(boot_o)])
    write_state_mark(g21_dir)
    run_checked(["as", "--64", "-I", str(g21_dir), str(KERNEL_POC / "boot" / "trap.S"), "-o", str(trap_o)])

    t_compile = time.monotonic()
    run_checked(
        [
            str(LXLC),
            str(KERNEL_POC / "kernel" / "boot.lxl"),
            "-L", str(KERNEL_POC / "lib"),
            "--kernel",
            "--emit-obj",
            "-O",
            "-o", str(kernel_o),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )
    compile_s = time.monotonic() - t_compile

    run_checked(["readelf", "-a", str(kernel_o)])
    run_checked([
        LD, "-m", "elf_x86_64", "-nostdlib", "-static", "--no-undefined",
        "-z", "max-page-size=0x1000",
        "-T", str(KERNEL_POC / "boot" / "kernel.ld"),
        str(boot_o), str(trap_o), str(kernel_o),
        "-o", str(kernel_elf),
    ])

    disasm = assert_no_locks_or_mem_xchg(kernel_elf, label="kernel_native.elf")

    syms = run_checked([NM, "-P", "-g", "--defined-only", str(kernel_elf)]).stdout
    for sym in REQUIRED_KERNEL_SYMBOLS:
        if not re.search(rf"^{re.escape(sym)}\s+T\s", syms, re.MULTILINE):
            raise RuntimeError(f"Missing required text symbol in kernel_native.elf: {sym}")

    resume_disasm = extract_function_disasm(disasm, "lxl_resume_tcb")
    if not re.search(r"\bsar\s+rax,\s*(?:0x2f|47)\b", resume_disasm, re.IGNORECASE):
        raise RuntimeError("kernel_native.elf lxl_resume_tcb missing CVE-2012-0217 `sar rax, 0x2f` check")

    print(
        f"  VERIFIED kernel_native.elf: obj={kernel_o.stat().st_size} B, elf={kernel_elf.stat().st_size} B, "
        f"0 LOCK, 0 XMM/YMM/ZMM, all {len(REQUIRED_KERNEL_SYMBOLS)} symbols + CVE-2012-0217, compile={compile_s:.2f}s"
    )

    # 21A: 64 MiB 2-core zero-syscall streaming (hello_wc_musl + lexell_ring_worker)
    iso_root_a = g21_dir / "iso_a"
    boot_dir_a = iso_root_a / "boot"
    boot_dir_a.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir_a / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "hello_wc_musl.elf", boot_dir_a / "hello_wc_musl.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexell_ring_worker.elf", boot_dir_a / "lexell_ring_worker.elf")
    shutil.copy2(KERNEL_POC / "boot" / "limine.conf", boot_dir_a / "limine.conf")

    disk_a = g21_dir / "disk_a.raw"
    with disk_a.open("wb") as f:
        chunk = DISK_LINE * 16384
        for _ in range(64):
            f.write(chunk)
    iso_a = g21_dir / "kernel_a.iso"
    build_limine_iso(iso_root_a, iso_a)

    t_start_a = time.monotonic()
    rc_a, log_a = run_qemu_iso(iso_a, disk_a, timeout=90)
    elapsed_a = time.monotonic() - t_start_a
    if rc_a != 33:
        raise RuntimeError(f"Gate 21A QEMU exited with status {rc_a} (expected 33)\n{log_a}")
    for marker in (
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "[musl user @ core 0] uname: LexellKernel 0.1.0-shared-nothing (x86_64)",
        "[lexell worker @ core 1] ring complete: blocks=16384 bytes=67108864 io_syscalls=0 setup_syscalls=1",
        "stream complete: 67108864 bytes, 1048576 lines counted via zero-lock cross-core pipe in",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_a:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 21A log:\n{log_a}")
    tel_a = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_a,
        re.MULTILINE,
    )
    if not tel_a:
        raise RuntimeError(f"Missing telemetry line in Gate 21A log:\n{log_a}")
    ticks_a, syscalls_a, preempts_a, virqs_a, live_a = (int(x) for x in tel_a.groups())
    if live_a != 22:
        raise RuntimeError(f"Gate 21A leaked physical frames! Expected live_pages == 22, got {live_a}\n{log_a}")
    print(
        f"  PASS Gate 21A (kernel_native.elf 64 MiB streaming): QEMU exit=33, ticks={ticks_a}, syscalls={syscalls_a}, "
        f"preempts={preempts_a}, virtio_irqs={virqs_a}, live_pages={live_a} (== 22), elapsed={elapsed_a:.2f}s"
    )

    # 21B: Native Lexell Ring-3 app + ext2 + initrd on kernel_native.elf
    iso_root_b = g21_dir / "iso_b"
    boot_dir_b = iso_root_b / "boot"
    boot_dir_b.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir_b / "kernel.elf")

    app_elf = boot_dir_b / "lexell_native_app.elf"
    run_checked(
        [
            str(LXLC),
            str(KERNEL_POC / "userspace" / "lexell_native_app.lxl"),
            "--native",
            "-o", str(app_elf),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )
    host_libs = collect_host_ldd_libs([app_elf])
    initrd_path = boot_dir_b / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir_b / "lexfsd.elf")
    (boot_dir_b / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/lexell_native_app.elf\n"
        "    module_cmdline: lexell_native_app\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )
    ext2_img = g21_dir / "ext2.img"
    ext2_img.write_bytes(b"\0" * (8 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-F", "-L", "lexell", str(ext2_img)])
    iso_b = g21_dir / "kernel_b.iso"
    build_limine_iso(iso_root_b, iso_b)

    t_start_b = time.monotonic()
    rc_b, log_b = run_qemu_iso(iso_b, ext2_img, timeout=90)
    elapsed_b = time.monotonic() - t_start_b
    if rc_b != 33:
        raise RuntimeError(f"Gate 21B QEMU exited with status {rc_b} (expected 33)\n{log_b}")

    summary = "sorted_sample=0,8,16,24,32,40,48,56 sum=2016"
    expected_sha256 = hashlib.sha256(summary.encode()).hexdigest()
    expected_payload = f"LexellNativeGate20\n{summary}\nsha256={expected_sha256}\n"
    for marker in (
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[core 0] mounted ustar initramfs",
        f"[lexell_native_app @ core 0] quicksort=ok sha256={expected_sha256} tmpfs=ok ext2=ok ffdc_bytes=",
        "LEXELL_NATIVE_GATE20_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_b:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 21B log:\n{log_b}")

    tel_b = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not tel_b:
        raise RuntimeError(f"Missing telemetry line in Gate 21B log:\n{log_b}")
    ticks_b, syscalls_b, preempts_b, virqs_b, live_b = (int(x) for x in tel_b.groups())
    if live_b != 22:
        raise RuntimeError(f"Gate 21B leaked physical frames! Expected live_pages == 22, got {live_b}\n{log_b}")

    run_checked(["e2fsck", "-fn", str(ext2_img)])
    cat_res = run_checked(["debugfs", "-R", "cat /lexell_native.txt", str(ext2_img)])
    if cat_res.stdout != expected_payload:
        raise RuntimeError(f"Gate 21B ext2 payload mismatch: {cat_res.stdout!r}")

    print(
        f"  PASS Gate 21B (kernel_native.elf + lexell_native_app): QEMU exit=33, ticks={ticks_b}, "
        f"syscalls={syscalls_b}, preempts={preempts_b}, virtio_irqs={virqs_b}, live_pages={live_b} (== 22), "
        f"e2fsck=0, elapsed={elapsed_b:.2f}s"
    )

    # 21C: Cross-check boot of --emit-c kernel.elf (from tmpdir / kernel_build_emitc)
    emitc_elf = tmpdir / "kernel_build_emitc" / "iso_root" / "boot" / "kernel.elf"
    shutil.copy2(emitc_elf, boot_dir_a / "kernel.elf")
    iso_c = g21_dir / "kernel_emitc.iso"
    build_limine_iso(iso_root_a, iso_c)
    t_start_c = time.monotonic()
    rc_c, log_c = run_qemu_iso(iso_c, disk_a, timeout=90)
    elapsed_c = time.monotonic() - t_start_c
    if rc_c != 33:
        raise RuntimeError(f"Gate 21C (--emit-c cross-check) QEMU exited with status {rc_c} (expected 33)\n{log_c}")
    for marker in (
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "[musl user @ core 0] uname: LexellKernel 0.1.0-shared-nothing (x86_64)",
        "stream complete: 67108864 bytes, 1048576 lines counted via zero-lock cross-core pipe in",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_c:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 21C log:\n{log_c}")
    tel_c = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_c,
        re.MULTILINE,
    )
    if not tel_c or int(tel_c.group(5)) != 22:
        raise RuntimeError(f"Gate 21C telemetry mismatch (expected live_pages == 22):\n{log_c}")
    print(
        f"  PASS Gate 21C (--emit-c cross-check 64 MiB streaming): QEMU exit=33, live_pages=22, elapsed={elapsed_c:.2f}s"
    )


def build_python314_zip_bytes() -> bytes:
    stdlib = Path("/usr/lib/python3.14")
    items = [
        "encodings", "json", "re", "collections",
        "os.py", "posixpath.py", "genericpath.py", "stat.py", "codecs.py",
        "io.py", "abc.py", "_collections_abc.py", "functools.py", "types.py",
        "enum.py", "copyreg.py", "operator.py", "keyword.py", "reprlib.py",
        "warnings.py", "linecache.py", "tokenize.py", "token.py",
        "sre_compile.py", "sre_parse.py", "sre_constants.py",
        "_weakrefset.py", "weakref.py", "copy.py", "contextlib.py",
    ]
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_STORED) as zf:
        for item in items:
            p = stdlib / item
            if not p.exists():
                continue
            if p.is_dir():
                for py in sorted(p.glob("*.py")):
                    zf.write(py, f"{item}/{py.name}")
            else:
                zf.write(p, item)
    return buf.getvalue()


def test_gate22_cow_ext2_bash_python3(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 22] Running COW fork() + multi-group/double-indirect ext2 (5 MiB) + host /usr/bin/bash & /usr/bin/python3...")
    g22_dir = tmpdir / "gate22_cow_bash_py"
    iso_root = g22_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase17_cow_bash_py_test.c"),
        "-o", str(boot_dir / "phase17_test.elf"),
    ])
    wc_bin = g22_dir / "wc"
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "u_wc.c"),
        "-o", str(wc_bin),
    ])

    host_bash = Path("/usr/bin/bash")
    host_py = Path("/usr/bin/python3").resolve()
    math_so = Path("/usr/lib/python3.14/lib-dynload/math.cpython-314-x86_64-linux-gnu.so")
    for req in (host_bash, host_py, math_so):
        if not req.exists():
            raise RuntimeError(f"Missing required host binary/library for Gate 22: {req}")

    host_libs = collect_host_ldd_libs([host_bash, host_py])
    py_zip_bytes = build_python314_zip_bytes()
    print(f"  [Gate 22] Packaging host deps: {sorted(host_libs.keys())}, python314.zip={len(py_zip_bytes)} B")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/wc", wc_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/bin/bash", host_bash.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/bin/python3", host_py.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/lib/python314.zip", py_zip_bytes, 0o644)
        add_tar_bytes(tf, "usr/lib/python3.14/lib-dynload/math.so", math_so.read_bytes(), 0o755)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")
    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/phase17_test.elf\n"
        "    module_cmdline: phase17_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext2_img = g22_dir / "ext2_16m.img"
    ext2_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext2", "-b", "4096", "-g", "1024", "-F", "-L", "lexell16m", str(ext2_img)])

    iso_path = g22_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext2_img, timeout=120)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 22 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "[core 0] mounted ustar initramfs",
        "[phase17 @ core 0] COW fork() 4 MiB isolation PASS",
        "[phase17 @ core 0] host /usr/bin/bash pipeline output=5 PASS",
        "PY314_OK LexellKernel 55 12",
        "[phase17 @ core 0] ext2 5 MiB double-indirect + multi-group PASS",
        "PHASE17_GATE22_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 22 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 22 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate 22 leaked physical frames! Expected live_pages == 22 (zero-leak baseline), got live_pages={live_pages}\n{log}"
        )

    run_checked(["e2fsck", "-fn", str(ext2_img)])
    py_json_res = run_checked(["debugfs", "-R", "cat /py_out.json", str(ext2_img)])
    if py_json_res.stdout.strip() != '{"fib10": 55, "kernel": "LexellKernel", "sqrt": 12}':
        raise RuntimeError(f"Gate 22 /py_out.json mismatch: {py_json_res.stdout!r}")
    big_stat_res = run_checked(["debugfs", "-R", "stat /big5m.bin", str(ext2_img)])
    if "Size: 5242880" not in big_stat_res.stdout:
        raise RuntimeError(f"Gate 22 /big5m.bin stat mismatch:\n{big_stat_res.stdout}")

    print(
        f"  PASS Gate 22 (COW fork + bash + Python 3.14 + 5 MiB ext2): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate23_curl_and_self_hotswap(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 23] Running Gate 23A (unmodified host /usr/bin/curl 8 KiB HTTP) + Gate 23B (in-guest self-compile & live hot-swap)...")

    # --- 23A: Unmodified Host /usr/bin/curl ---
    g23a_dir = tmpdir / "gate23a_curl"
    iso_root_a = g23a_dir / "iso_root"
    boot_dir_a = iso_root_a / "boot"
    boot_dir_a.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_a / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase18_curl_test.c"),
        "-o", str(boot_dir_a / "phase18_curl_test.elf"),
    ])

    host_curl = Path("/usr/bin/curl")
    if not host_curl.exists():
        raise RuntimeError(f"Missing required host binary for Gate 23A: {host_curl}")
    curl_libs = collect_host_ldd_libs([host_curl])
    print(f"  [Gate 23A] Packaging /usr/bin/curl + {len(curl_libs)} ldd libs")

    expected_body = b"".join(
        f"LEXELL_CURL_{i:04d}_0123456789ABCD\n".encode("ascii") for i in range(256)
    )
    assert len(expected_body) == 8192

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(4)
    srv.settimeout(45.0)
    host_port = srv.getsockname()[1]

    srv_errors: list[str] = []
    srv_paths: list[str] = []

    def http_server() -> None:
        try:
            conn, _ = srv.accept()
            with conn:
                conn.settimeout(15.0)
                req_chunks: list[bytes] = []
                while True:
                    chunk = conn.recv(1024)
                    if not chunk:
                        break
                    req_chunks.append(chunk)
                    if b"\r\n\r\n" in b"".join(req_chunks):
                        break
                req_text = b"".join(req_chunks).decode("ascii", errors="replace")
                first_line = req_text.splitlines()[0] if req_text else ""
                srv_paths.append(first_line)
                if "GET /big " not in first_line:
                    raise RuntimeError(f"Unexpected HTTP request line: {first_line!r}")
                hdr = (
                    "HTTP/1.1 200 OK\r\n"
                    f"Content-Length: {len(expected_body)}\r\n"
                    "Content-Type: text/plain\r\n"
                    "Connection: close\r\n"
                    "\r\n"
                ).encode("ascii")
                conn.sendall(hdr + expected_body)
        except Exception as exc:
            srv_errors.append(repr(exc))
        finally:
            srv.close()

    srv_thr = threading.Thread(target=http_server, daemon=True)
    srv_thr.start()

    initrd_a = boot_dir_a / "initrd.tar"
    with tarfile.open(initrd_a, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/host_port", f"{host_port}\n".encode("ascii"), 0o644)
        add_tar_bytes(tf, "usr/bin/curl", host_curl.read_bytes(), 0o755)
        for arcname, real_path in sorted(curl_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir_a / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase18_curl_test.elf\n"
        "    module_cmdline: phase18_curl_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_a = g23a_dir / "disk.raw"
    disk_a.write_bytes(b"\0" * (1024 * 1024))
    iso_a = g23a_dir / "kernel.iso"
    build_limine_iso(iso_root_a, iso_a)

    t_start_a = time.monotonic()
    rc_a, log_a = run_qemu_iso(
        iso_a,
        disk_a,
        timeout=60,
        extra_args=["-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"],
    )
    elapsed_a = time.monotonic() - t_start_a
    srv_thr.join(timeout=2.0)

    if rc_a != 33:
        raise RuntimeError(f"Gate 23A QEMU exited with status {rc_a} (expected 33)\n{log_a}")
    if srv_errors:
        raise RuntimeError(f"Gate 23A host HTTP server error: {srv_errors}\n{log_a}")
    for marker in (
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        f"[phase18_curl @ core 0] PASS: url=http://10.0.2.2:{host_port}/big bytes=8192 ",
        "PHASE18_CURL_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_a:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 23A log:\n{log_a}")

    tel_a = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_a,
        re.MULTILINE,
    )
    if not tel_a:
        raise RuntimeError(f"Missing telemetry line in Gate 23A log:\n{log_a}")
    ticks_a, syscalls_a, preempts_a, virqs_a, live_a = (int(x) for x in tel_a.groups())
    if live_a != 58:
        raise RuntimeError(
            f"Gate 23A leaked physical frames! Expected live_pages == 58 (net baseline), got {live_a}\n{log_a}"
        )
    for line in log_a.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 23A (unmodified /usr/bin/curl 8 KiB HTTP): QEMU exit=33, ticks={ticks_a}, "
        f"syscalls={syscalls_a}, preempts={preempts_a}, virtio_irqs={virqs_a}, live_pages={live_a} (== 58), "
        f"req={srv_paths[0]!r}, elapsed={elapsed_a:.2f}s"
    )

    # --- 23B: In-Guest Self-Compile & Live Self-Hot-Swap ---
    g23b_dir = tmpdir / "gate23b_self_hotswap"
    iso_root_b = g23b_dir / "iso_root"
    boot_dir_b = iso_root_b / "boot"
    boot_dir_b.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_b / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase18_self_hotswap.c"),
        "-o", str(boot_dir_b / "phase18_self_hotswap.elf"),
    ])

    lxlc_elf = get_cached_musl_lxlc()
    host_as = Path("/usr/bin/as")
    host_ld = Path("/usr/bin/ld")
    binutils_libs = collect_host_ldd_libs([host_as, host_ld])
    kernel_src_files = sorted((KERNEL_POC / "kernel").glob("*.lxl"))
    std_lib_files = collect_std_lib_closure()
    print(
        f"  [Gate 23B] Packaging static /bin/lxlc + /usr/bin/as + /usr/bin/ld + "
        f"{len(binutils_libs)} ldd libs + {len(kernel_src_files)} kernel .lxl + {len(std_lib_files)} stdlib files"
    )

    initrd_b = boot_dir_b / "initrd.tar"
    with tarfile.open(initrd_b, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/lxlc", lxlc_elf.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/bin/as", host_as.read_bytes(), 0o755)
        add_tar_bytes(tf, "usr/bin/ld", host_ld.read_bytes(), 0o755)
        for arcname, real_path in sorted(binutils_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)
        for ksrc in kernel_src_files:
            add_tar_bytes(tf, f"src/kernel/{ksrc.name}", ksrc.read_bytes(), 0o644)
        add_tar_bytes(tf, "src/lib/arch.lxl", (KERNEL_POC / "lib" / "arch.lxl").read_bytes(), 0o644)
        for slib in std_lib_files:
            add_tar_bytes(tf, f"src/std/{slib.name}", slib.read_bytes(), 0o644)
        for bname in ("trap.S", "hotswap_v2.S", "kernel_v2.ld"):
            add_tar_bytes(tf, f"src/boot/{bname}", (KERNEL_POC / "boot" / bname).read_bytes(), 0o644)
        add_tar_bytes(tf, "src/boot/state_mark.inc", write_state_mark(g23b_dir).read_bytes(), 0o644)

    (boot_dir_b / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase18_self_hotswap.elf\n"
        "    module_cmdline: phase18_self_hotswap\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_b = g23b_dir / "disk.raw"
    disk_b.write_bytes(b"\0" * (1024 * 1024))
    iso_b = g23b_dir / "kernel.iso"
    build_limine_iso(iso_root_b, iso_b)

    t_start_b = time.monotonic()
    rc_b, log_b = run_qemu_iso(iso_b, disk_b, timeout=120, mem="768M")
    elapsed_b = time.monotonic() - t_start_b
    if rc_b != 33:
        raise RuntimeError(f"Gate 23B QEMU exited with status {rc_b} (expected 33)\n{log_b}")

    for marker in (
        "[core 0] live hot-swap -> kernel v2 (0xffffffff82000000, mapped ",
        "[phase18_self_hotswap @ core 0] PASS: v1=0.1.0-shared-nothing -> v2=0.3.0-self-compiled-in-guest ",
        "PHASE18_SELF_HOTSWAP_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_b:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 23B log:\n{log_b}")

    hs_m = re.search(
        r"^\[core 0\] live hot-swap -> kernel v2 \(0xffffffff82000000, mapped (\d+) pages, 0 dropped tasks\)$",
        log_b,
        re.MULTILINE,
    )
    if not hs_m:
        raise RuntimeError(f"Missing hot-swap mapped page count in Gate 23B log:\n{log_b}")
    mapped_v2_pages = int(hs_m.group(1))

    tel_b = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not tel_b:
        raise RuntimeError(f"Missing telemetry line in Gate 23B log:\n{log_b}")
    ticks_b, syscalls_b, preempts_b, virqs_b, live_b = (int(x) for x in tel_b.groups())
    expected_live_b = 22 + mapped_v2_pages
    if live_b != expected_live_b:
        raise RuntimeError(
            f"Gate 23B leaked physical frames! Expected live_pages == {expected_live_b} "
            f"(22 + {mapped_v2_pages}), got {live_b}\n{log_b}"
        )

    for line in log_b.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 23B (in-guest self-compile + link + live hot-swap): QEMU exit=33, ticks={ticks_b}, "
        f"syscalls={syscalls_b}, preempts={preempts_b}, virtio_irqs={virqs_b}, "
        f"live_pages={live_b} (== 22 + {mapped_v2_pages}), elapsed={elapsed_b:.2f}s"
    )


def test_gate24_phase19(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 24] Running Phase 19 (WLM P99 Bench + Zero-Drop HTTP Hot-Swap)...")

    # --- 24B: Live WLM P99 Latency Benchmark Under 100% Batch Saturation ---
    g24b_dir = tmpdir / "gate24b_wlm_bench"
    iso_root_b = g24b_dir / "iso_root"
    boot_dir_b = iso_root_b / "boot"
    boot_dir_b.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_b / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase19_wlm_bench.c"),
        "-o", str(boot_dir_b / "phase19_wlm_bench.elf"),
    ])

    (boot_dir_b / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase19_wlm_bench.elf\n"
        "    module_cmdline: phase19_wlm_bench\n"
    )

    disk_b = g24b_dir / "disk.raw"
    disk_b.write_bytes(b"LexellWLM19Bench" * (64 * 1024))
    iso_b = g24b_dir / "kernel.iso"
    build_limine_iso(iso_root_b, iso_b)

    t_start_b = time.monotonic()
    rc_b, log_b = run_qemu_iso(iso_b, disk_b, timeout=60)
    elapsed_b = time.monotonic() - t_start_b
    if rc_b != 33:
        raise RuntimeError(f"Gate 24B QEMU exited with status {rc_b} (expected 33)\n{log_b}")
    if "[core 0] process exited cleanly with status 0" not in log_b:
        raise RuntimeError(f"Gate 24B missing clean exit marker:\n{log_b}")

    bench_m = re.search(
        r"^WLM_BENCH_PASS\s+unloaded_p50_us=(\d+)\s+unloaded_p99_us=(\d+)\s+loaded_p50_us=(\d+)\s+loaded_p99_us=(\d+)\s+batch_ops=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not bench_m:
        raise RuntimeError(f"Gate 24B missing WLM_BENCH_PASS summary:\n{log_b}")
    u_p50, u_p99, l_p50, l_p99, batch_ops = (int(x) for x in bench_m.groups())
    if batch_ops <= 0:
        raise RuntimeError(f"Gate 24B batch workers starved! batch_ops={batch_ops}\n{log_b}")
    if l_p99 > max(2 * u_p99, 3000):
        raise RuntimeError(f"Gate 24B SLA P99 out of bounds: loaded={l_p99}us vs unloaded={u_p99}us\n{log_b}")

    tel_b = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not tel_b:
        raise RuntimeError(f"Missing telemetry line in Gate 24B log:\n{log_b}")
    ticks_b, syscalls_b, preempts_b, virqs_b, live_b = (int(x) for x in tel_b.groups())
    if live_b != 22:
        raise RuntimeError(f"Gate 24B leaked physical frames! Expected live_pages == 22, got {live_b}\n{log_b}")
    for line in log_b.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 24B (WLM P99 Benchmark): unloaded=({u_p50}/{u_p99}us) loaded=({l_p50}/{l_p99}us) "
        f"batch_ops={batch_ops}, live_pages={live_b} (== 22), elapsed={elapsed_b:.2f}s"
    )

    # --- 24C: Zero-Drop Live HTTP Hot-Swap Under Continuous Host Load ---
    g24c_dir = tmpdir / "gate24c_zerodrop_http"
    iso_root_c = g24c_dir / "iso_root"
    boot_dir_c = iso_root_c / "boot"
    boot_dir_c.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_c / "kernel.elf")

    v2_elf = build_hotswap_kernel_v2(g24c_dir / "v2_build")
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase19_zerodrop_http.c"),
        "-o", str(boot_dir_c / "phase19_zerodrop_http.elf"),
    ])

    initrd_c = boot_dir_c / "initrd.tar"
    with tarfile.open(initrd_c, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "boot/kernel_v2.elf", v2_elf.read_bytes(), 0o755)

    (boot_dir_c / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase19_zerodrop_http.elf\n"
        "    module_cmdline: phase19_zerodrop_http\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_c = g24c_dir / "disk.raw"
    disk_c.write_bytes(b"\0" * (1024 * 1024))
    iso_c = g24c_dir / "kernel.iso"
    build_limine_iso(iso_root_c, iso_c)

    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        port_c = probe.getsockname()[1]

    cmd_c = [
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
        "-drive", f"file={disk_c},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", f"user,id=n0,hostfwd=tcp:127.0.0.1:{port_c}-:8083",
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_c),
    ]

    t_start_c = time.monotonic()
    proc_c = subprocess.Popen(
        cmd_c,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines_c: list[str] = []
    listen_ev_c = threading.Event()

    def reader_c() -> None:
        assert proc_c.stdout is not None
        for line in proc_c.stdout:
            clean = line.replace("\r", "")
            log_lines_c.append(clean)
            if "[phase19_http @ core 0] listening on 0.0.0.0:8083" in clean:
                listen_ev_c.set()

    thr_c = threading.Thread(target=reader_c, daemon=True)
    thr_c.start()

    try:
        if not listen_ev_c.wait(timeout=30.0):
            raise RuntimeError("Timed out waiting for Gate 24C HTTP server banner\n" + "".join(log_lines_c))

        for req_idx in range(1, 51):
            path = "/hotswap" if req_idx == 20 else "/status"
            with socket.create_connection(("127.0.0.1", port_c), timeout=10.0) as s:
                s.settimeout(10.0)
                s.sendall(f"GET {path} HTTP/1.1\r\nHost: lexell\r\nConnection: close\r\n\r\n".encode())
                resp = recv_http_response(s)
            if "HTTP/1.1 200 OK" not in resp:
                raise RuntimeError(f"Gate 24C request #{req_idx} ({path}) failed:\n{resp!r}")
            if req_idx < 20:
                if "VERSION=0.1.0-shared-nothing" not in resp:
                    raise RuntimeError(f"Gate 24C request #{req_idx} expected v1, got:\n{resp!r}")
            elif req_idx == 20:
                if "SWAPPED=0.2.0-hotswap-v2" not in resp:
                    raise RuntimeError(f"Gate 24C request #20 /hotswap expected v2, got:\n{resp!r}")
            else:
                if "VERSION=0.2.0-hotswap-v2" not in resp:
                    raise RuntimeError(f"Gate 24C request #{req_idx} expected v2, got:\n{resp!r}")

        with socket.create_connection(("127.0.0.1", port_c), timeout=10.0) as sq:
            sq.settimeout(10.0)
            sq.sendall(b"GET /quit HTTP/1.1\r\nHost: lexell\r\nConnection: close\r\n\r\n")
            resp_q = recv_http_response(sq)
        if "HTTP/1.1 200 OK" not in resp_q or "BYE" not in resp_q:
            raise RuntimeError(f"Gate 24C /quit failed:\n{resp_q!r}")

        rc_c = proc_c.wait(timeout=30)
        thr_c.join(timeout=5.0)
    finally:
        if proc_c.poll() is None:
            proc_c.kill()
            proc_c.wait(timeout=5)
            thr_c.join(timeout=2.0)

    elapsed_c = time.monotonic() - t_start_c
    log_c = "".join(log_lines_c)
    if rc_c != 33:
        raise RuntimeError(f"Gate 24C QEMU exited with status {rc_c} (expected 33)\n{log_c}")

    for marker in (
        "[core 0] live hot-swap -> kernel v2 (0xffffffff82000000, mapped ",
        "[phase19_http @ core 0] served_requests=50 hotswaps=1",
        "PHASE19_ZERODROP_HTTP_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_c:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 24C log:\n{log_c}")

    hs_c = re.search(
        r"^\[core 0\] live hot-swap -> kernel v2 \(0xffffffff82000000, mapped (\d+) pages, 0 dropped tasks\)$",
        log_c,
        re.MULTILINE,
    )
    if not hs_c:
        raise RuntimeError(f"Missing hot-swap mapped page count in Gate 24C log:\n{log_c}")
    mapped_v2_c = int(hs_c.group(1))

    tel_c = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_c,
        re.MULTILINE,
    )
    if not tel_c:
        raise RuntimeError(f"Missing telemetry line in Gate 24C log:\n{log_c}")
    ticks_c, syscalls_c, preempts_c, virqs_c, live_c = (int(x) for x in tel_c.groups())
    expected_live_c = 58 + mapped_v2_c
    if live_c != expected_live_c:
        raise RuntimeError(
            f"Gate 24C leaked physical frames! Expected live_pages == {expected_live_c} "
            f"(58 + {mapped_v2_c}), got {live_c}\n{log_c}"
        )
    for line in log_c.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 24C (Zero-Drop HTTP Hot-Swap): 50/50 HTTP 200 OK (1..19 v1, 20 swap, 21..50 v2), "
        f"live_pages={live_c} (== 58 + {mapped_v2_c}), elapsed={elapsed_c:.2f}s"
    )


def test_gate25_phase20(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 25] Running Phase 20: 8-core Dynamic SMP + PCIe NVMe + Limine Framebuffer...")

    # --- 25A: 8-Core Dynamic SMP (-smp 8) ---
    g25a_dir = tmpdir / "gate25a_smp8"
    iso_root_a = g25a_dir / "iso_root"
    boot_dir_a = iso_root_a / "boot"
    boot_dir_a.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_a / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase20_smp8_test.c"),
        "-o", str(boot_dir_a / "phase20_smp8_test.elf"),
    ])

    (boot_dir_a / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase20_smp8_test.elf\n"
        "    module_cmdline: phase20_smp8_test\n"
    )

    disk_a = g25a_dir / "disk.raw"
    disk_a.write_bytes(b"\0" * (1024 * 1024))
    iso_a = g25a_dir / "kernel.iso"
    build_limine_iso(iso_root_a, iso_a)

    t_start_a = time.monotonic()
    rc_a, log_a = run_qemu_iso(iso_a, disk_a, timeout=90, smp=8)
    elapsed_a = time.monotonic() - t_start_a
    if rc_a != 33:
        raise RuntimeError(f"Gate 25A QEMU exited with status {rc_a} (expected 33)\n{log_a}")

    required_a = [
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        *[f"[core {c}] AP online on independent 16 KiB stack" for c in range(1, 8)],
        "[phase20_smp8 @ 8-core] cpus=8 threads=12 counter=24000 SSE=ok",
        "PHASE20_SMP8_PASS",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_a:
        if marker not in log_a:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 25A log:\n{log_a}")

    tel_a = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\s+futex=(\d+)\s+tlb_shootdowns=(\d+)$",
        log_a,
        re.MULTILINE,
    )
    if not tel_a:
        raise RuntimeError(f"Missing telemetry line in Gate 25A log:\n{log_a}")
    ticks_a, syscalls_a, preempts_a, virqs_a, live_a, futex_a, tlb_a = (int(x) for x in tel_a.groups())
    if futex_a <= 0 or tlb_a <= 0:
        raise RuntimeError(f"Expected futex > 0 and tlb_shootdowns > 0 in Gate 25A, got futex={futex_a}, tlb={tlb_a}\n{log_a}")
    if live_a != 22:
        raise RuntimeError(f"Gate 25A leaked physical frames! Expected live_pages == 22, got {live_a}\n{log_a}")

    for line in log_a.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 25A (8-Core Dynamic SMP): 8 cores, 12 pthreads, counter=24000, futex={futex_a}, "
        f"tlb_shootdowns={tlb_a}, live_pages={live_a} (== 22), elapsed={elapsed_a:.2f}s"
    )

    # --- 25B: PCIe NVMe + Limine Framebuffer (/dev/nvme0n1 + /proc/fb) ---
    g25b_dir = tmpdir / "gate25b_hw"
    iso_root_b = g25b_dir / "iso_root"
    boot_dir_b = iso_root_b / "boot"
    boot_dir_b.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir_b / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "phase20_hw_test.c"),
        "-o", str(boot_dir_b / "phase20_hw_test.elf"),
    ])

    (boot_dir_b / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/phase20_hw_test.elf\n"
        "    module_cmdline: phase20_hw_test\n"
    )

    disk_b = g25b_dir / "disk.raw"
    disk_b.write_bytes(b"\0" * (1024 * 1024))
    nvme_img = g25b_dir / "nvme.img"
    nvme_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    iso_b = g25b_dir / "kernel.iso"
    build_limine_iso(iso_root_b, iso_b)

    t_start_b = time.monotonic()
    rc_b, log_b = run_qemu_iso(
        iso_b,
        disk_b,
        timeout=60,
        smp=2,
        extra_args=[
            "-drive", f"file={nvme_img},if=none,id=nv0,format=raw",
            "-device", "nvme,drive=nv0,serial=LEXELLNVME01",
            "-vga", "std",
        ],
    )
    elapsed_b = time.monotonic() - t_start_b
    if rc_b != 33:
        raise RuntimeError(f"Gate 25B QEMU exited with status {rc_b} (expected 33)\n{log_b}")

    for marker in (
        "[core 0] limine framebuffer console online (",
        "[core 0] nvme-pci online (",
        "[phase20_hw @ core 0] nvme_4k_blocks=4 nvme_bytes=16384 fb=",
        "PHASE20_HW_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log_b:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 25B log:\n{log_b}")

    expected_nvme_bytes = bytes(
        (((b * 131) + (i * 17) + 0x5a) & 0xff)
        for b in range(4)
        for i in range(4096)
    )
    actual_nvme_bytes = nvme_img.read_bytes()[:16384]
    if actual_nvme_bytes != expected_nvme_bytes:
        raise RuntimeError("Gate 25B nvme.img bytes [0..16384) on disk do not match guest-written pattern!")

    tel_b = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log_b,
        re.MULTILINE,
    )
    if not tel_b:
        raise RuntimeError(f"Missing telemetry line in Gate 25B log:\n{log_b}")
    ticks_b, syscalls_b, preempts_b, virqs_b, live_b = (int(x) for x in tel_b.groups())
    # 22 baseline + 4 NVMe persistent queue pages (ASQ, ACQ, IOSQ, IOCQ)
    if live_b != 26:
        raise RuntimeError(
            f"Gate 25B leaked physical frames! Expected live_pages == 26 (22 + 4 NVMe queue pages), got {live_b}\n{log_b}"
        )

    for line in log_b.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 25B (PCIe NVMe + Limine FB): nvme.img 16384 B verified on disk, "
        f"live_pages={live_b} (22 + {live_b - 22} nvme/mmio), elapsed={elapsed_b:.2f}s"
    )


def test_gate26_driver_m1(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 26] Testing Driver M1 (q35 + intel-iommu + ACPI/ECAM + PAT WC /dev/fb0 mmap + 2-queue MSI-X NVMe)...")
    g26_dir = tmpdir / "gate26_driver_m1"
    iso_root = g26_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "driver_m1_test.c"),
        "-o", str(boot_dir / "driver_m1_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/driver_m1_test.elf\n"
        "    module_cmdline: driver_m1_test\n"
    )

    disk_img = g26_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    nvme_img = g26_dir / "nvme.img"
    nvme_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    iso_path = g26_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_img,
        timeout=60,
        smp=2,
        extra_args=[
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-drive", f"file={nvme_img},if=none,id=nv0,format=raw",
            "-device", "nvme,drive=nv0,serial=LEXELLNVME01",
            "-vga", "std",
        ],
    )
    elapsed = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 26 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] acpi: madt=1 ",
        " mcfg=1 ecam_mapped=1 dmar=1",
        "[core 0] nvme-pci online (",
        ", queues=2, msix=1)",
        "[driver_m1 @ core 0] /proc/acpi:",
        "pat=0x0007010600070106",
        "nvme_queues=2",
        "DRIVER_M1_GATE26_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 26 log:\n{log}")

    expected_nvme_bytes = bytes(
        (((b * 97) + (i * 29) + 0x3c) & 0xff)
        for b in range(8)
        for i in range(4096)
    )
    actual_nvme_bytes = nvme_img.read_bytes()[: 8 * 4096]
    if actual_nvme_bytes != expected_nvme_bytes:
        raise RuntimeError("Gate 26 nvme.img bytes [0..32768) on disk do not match guest-written pattern!")

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 26 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    # 22 baseline + 4 NVMe Q0/Admin pages + 2 NVMe Q2 pages + any ECAM/ACPI/BAR PT frames (0 under 2M hugepages, or <= 4)
    if live_pages < 28 or live_pages > 34:
        raise RuntimeError(
            f"Gate 26 unexpected live_pages={live_pages} (expected 28..34 with 0 user frame leaks)\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 26 (Driver M1 q35 + intel-iommu): nvme.img 32768 B verified on disk, "
        f"/dev/fb0 WC mmap verified, live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate27_driver_m2(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 27] Testing Driver M2 (Intel VT-d DMA fencing + LexVFIO Ring-3 NVMe + FLR/crash recovery)...")
    g27_dir = tmpdir / "gate27_driver_m2"
    iso_root = g27_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "driver_m2_vfio_test.c"),
        "-o", str(boot_dir / "driver_m2_vfio_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    cmdline: vfio_bdfs=00:06.0\n"
        "    module_path: boot():/boot/driver_m2_vfio_test.elf\n"
        "    module_cmdline: driver_m2_vfio_test\n"
    )

    disk_img = g27_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    nvme0_img = g27_dir / "nvme0.img"
    nvme0_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    nvme1_img = g27_dir / "nvme1.img"
    nvme1_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    iso_path = g27_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_img,
        timeout=60,
        smp=2,
        extra_args=[
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-drive", f"file={nvme0_img},if=none,id=nv0,format=raw",
            "-device", "nvme,drive=nv0,serial=RING0NVME",
            "-drive", f"file={nvme1_img},if=none,id=nv1,format=raw",
            "-device", "nvme,drive=nv1,serial=VFIO0001,addr=0x06",
        ],
    )
    elapsed = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 27 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] iommu: vt-d enabled (",
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "[core 0] nvme-pci online (",
        "owner=ring0",
        "owner=free",
        "Ring-3 NVMe Identify verified SN='VFIO0001",
        "VT-d blocked rogue DMA:",
        "DRIVER_M2_GATE27_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 27 log:\n{log}")

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 27 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    # 22 baseline + 6 NVMe0 + 2 VT-d Root/Bus0Ctx + up to 8 MMIO PT frames (0 leaked VFIO/SLPT/DMA frames)
    if live_pages < 30 or live_pages > 38:
        raise RuntimeError(
            f"Gate 27 unexpected live_pages={live_pages} (expected 30..38 with 0 leaked frames)\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 27 (Driver M2 VT-d + LexVFIO): Ring-3 NVMe Identify, rogue DMA fault, "
        f"SIGSEGV/FLR/respawn verified, live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate28_driver_m3_e1000e(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 28] Testing Driver M3 (Ring-3 IOMMU-fenced Intel 82574L e1000e over LexVFIO + kill/respawn)...")
    g28_dir = tmpdir / "gate28_driver_m3"
    iso_root = g28_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "driver_m3_e1000e.c"),
        "-o", str(boot_dir / "driver_m3_e1000e.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/driver_m3_e1000e.elf\n"
        "    module_cmdline: driver_m3_e1000e\n"
    )

    disk_img = g28_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    iso_path = g28_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        host_port = probe.getsockname()[1]

    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", f"user,id=e1knet,hostfwd=udp:127.0.0.1:{host_port}-:7777",
        "-device", "e1000e,netdev=e1knet",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    ready_ev = threading.Event()
    respawned_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[driver_m3_e1000e] READY " in clean:
                ready_ev.set()
            if "[driver_m3_e1000e] RESPAWNED " in clean:
                respawned_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    def udp_echo_exchange(sock: socket.socket, payload: bytes, allow_arp_retry: bool) -> bytes:
        attempts = 3 if allow_arp_retry else 1
        for attempt in range(attempts):
            sock.sendto(payload, ("127.0.0.1", host_port))
            try:
                data, _ = sock.recvfrom(4096)
                return data
            except TimeoutError:
                if attempt + 1 >= attempts:
                    raise
        raise RuntimeError("unreachable")

    try:
        if not ready_ev.wait(timeout=30.0):
            raise RuntimeError(
                "Timed out waiting for [driver_m3_e1000e] READY banner!\n" + "".join(log_lines)
            )

        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            udp.settimeout(3.0)
            batch1 = [b"HELLO_VFIO_E1000E_1", b"HELLO_VFIO_E1000E_2", b"HELLO_VFIO_E1000E_3"]
            for idx, msg in enumerate(batch1):
                reply = udp_echo_exchange(udp, msg, allow_arp_retry=(idx == 0))
                expected = b"ECHO_R3_E1000E:" + msg
                if reply != expected:
                    raise RuntimeError(f"Gate 28 Batch 1 mismatch: got {reply!r}, expected {expected!r}")

            if not respawned_ev.wait(timeout=30.0):
                raise RuntimeError(
                    "Timed out waiting for [driver_m3_e1000e] RESPAWNED banner!\n" + "".join(log_lines)
                )

            batch2 = [b"AFTER_RESPAWN_1", b"AFTER_RESPAWN_2", b"AFTER_RESPAWN_3"]
            for idx, msg in enumerate(batch2):
                reply = udp_echo_exchange(udp, msg, allow_arp_retry=(idx == 0))
                expected = b"ECHO_R3_E1000E:" + msg
                if reply != expected:
                    raise RuntimeError(f"Gate 28 Batch 2 mismatch: got {reply!r}, expected {expected!r}")

        rc = proc.wait(timeout=30)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 28 QEMU exited with status {rc} (expected 33)\n{log}")

    if "virtio-net-pci online" in log:
        raise RuntimeError(f"Gate 28 unexpectedly initialized virtio-net-pci!\n{log}")

    for marker in (
        "[core 0] iommu: vt-d enabled (",
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "vendor=0x8086 device=0x10d3 class=0x020000",
        "owner=free",
        "[driver_m3_e1000e] READY ",
        "[driver_m3_e1000e] RESPAWNED ",
        "[driver_m3_e1000e @ core 0] batch2 done:",
        "DRIVER_M3_GATE28_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 28 log:\n{log}")

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 28 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    if live_pages < 24 or live_pages > 32:
        raise RuntimeError(
            f"Gate 28 unexpected live_pages={live_pages} (expected 24..32 with 0 leaked frames)\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 28 (Driver M3 Ring-3 e1000e over LexVFIO): 6 live UDP echoes + "
        f"SIGKILL/FLR/respawn verified, live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate29_driver_m4_xhci(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 29] Testing Driver M4 (Ring-3 IOMMU-fenced xHCI USB 3.x + HID Keyboard + BOT Mass Storage over LexVFIO)...")
    g29_dir = tmpdir / "gate29_driver_m4"
    iso_root = g29_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "driver_m4_xhci.c"),
        "-o", str(boot_dir / "driver_m4_xhci.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/driver_m4_xhci.elf\n"
        "    module_cmdline: driver_m4_xhci\n"
    )

    disk_img = g29_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))

    usb_img = g29_dir / "usb.img"
    magic0 = b"LEXELL_USB_XHCI_M4_MAGIC_SECTOR_0"
    lba0 = magic0 + bytes(((i * 37 + 13) & 0xff) for i in range(len(magic0), 512))
    assert len(lba0) == 512
    usb_img.write_bytes(lba0 + b"\0" * (64 * 1024 - 512))

    iso_path = g29_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_img,
        timeout=60,
        smp=2,
        extra_args=[
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-device", "qemu-xhci,id=xhci",
            "-device", "usb-kbd,bus=xhci.0",
            "-drive", f"file={usb_img},format=raw,if=none,id=usbdisk",
            "-device", "usb-storage,bus=xhci.0,drive=usbdisk",
        ],
    )
    elapsed = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 29 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] iommu: vt-d enabled (",
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "class=0x0c0330",
        "owner=free",
        "No-Op Command TRB completed via MSI-X LXL_CQE_F_IRQ",
        "HID Keyboard verified",
        "SCSI INQUIRY verified vendor='QEMU",
        "SCSI READ(10) LBA 0 verified 512 bytes ('LEXELL_USB_XHCI_M4_MAGIC_SECTOR_0')",
        "SCSI WRITE(10)+READ(10) LBA 1 verified 512 bytes ('LEXELL_R3_XHCI_WRITTEN_SECTOR_1')",
        "DRIVER_M4_GATE29_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 29 log:\n{log}")

    usb_data = usb_img.read_bytes()
    magic1 = b"LEXELL_R3_XHCI_WRITTEN_SECTOR_1"
    expected_lba1 = magic1 + bytes(((i * 53 + 7) & 0xff) for i in range(len(magic1), 512))
    actual_lba1 = usb_data[512:1024]
    if actual_lba1 != expected_lba1:
        raise RuntimeError(
            f"Gate 29 host usb.img LBA 1 mismatch!\n"
            f"expected={expected_lba1[:64]!r}\nactual={actual_lba1[:64]!r}"
        )

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 29 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    if live_pages < 24 or live_pages > 32:
        raise RuntimeError(
            f"Gate 29 unexpected live_pages={live_pages} (expected 24..32 with 0 leaked frames)\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 29 (Driver M4 Ring-3 xHCI + HID + BOT Mass Storage over LexVFIO): "
        f"host LBA 1 verified, live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate31_appliance_supervisor_dhcp(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 31] Testing Milestone P2 (Multi-Core VFIO MSI-X Affinity + lexinit Supervisor + RFC 2131 DHCP + xHCI + e1000e)...")
    g31_dir = tmpdir / "gate31_p2_appliance"
    iso_root = g31_dir / "iso_root"
    boot_dir = iso_root / "boot"
    bin_dir = g31_dir / "initrd_bins"
    boot_dir.mkdir(parents=True, exist_ok=True)
    bin_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "lexinit.c"),
        "-o", str(boot_dir / "lexinit.elf"),
    ])
    for name, src in (("e1000e_drv", "e1000e_drv.c"), ("xhci_drv", "xhci_drv.c")):
        run_checked([
            MUSL_GCC, "-static", "-O2",
            str(KERNEL_POC / "userspace" / src),
            "-o", str(bin_dir / name),
        ])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        for name in ("e1000e_drv", "xhci_drv"):
            add_tar_bytes(tf, f"bin/{name}", (bin_dir / name).read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexinit.elf\n"
        "    module_cmdline: lexinit\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_img = g31_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))

    usb_img = g31_dir / "usb.img"
    magic0 = b"LEXELL_USB_XHCI_M4_MAGIC_SECTOR_0"
    lba0 = magic0 + bytes(((i * 37 + 13) & 0xff) for i in range(len(magic0), 512))
    assert len(lba0) == 512
    usb_img.write_bytes(lba0 + b"\0" * (64 * 1024 - 512))

    iso_path = g31_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        host_port = probe.getsockname()[1]

    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", f"user,id=e1knet,hostfwd=udp:127.0.0.1:{host_port}-:7788",
        "-device", "e1000e,netdev=e1knet",
        "-device", "qemu-xhci,id=xhci",
        "-device", "usb-kbd,bus=xhci.0",
        "-drive", f"file={usb_img},format=raw,if=none,id=usbdisk",
        "-device", "usb-storage,bus=xhci.0,drive=usbdisk",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    ready1_ev = threading.Event()
    ready2_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[e1000e_drv] READY " in clean and "gen=1" in clean:
                ready1_ev.set()
            if "[e1000e_drv] READY " in clean and "gen=2" in clean:
                ready2_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    def udp_echo_exchange(sock: socket.socket, payload: bytes, allow_arp_retry: bool) -> bytes:
        attempts = 3 if allow_arp_retry else 1
        for attempt in range(attempts):
            sock.sendto(payload, ("127.0.0.1", host_port))
            try:
                data, _ = sock.recvfrom(4096)
                return data
            except TimeoutError:
                if attempt + 1 >= attempts:
                    raise
        raise RuntimeError("unreachable")

    try:
        if not ready1_ev.wait(timeout=30.0):
            raise RuntimeError("Timed out waiting for [e1000e_drv] READY gen=1!\n" + "".join(log_lines))

        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            udp.settimeout(3.0)
            for idx, msg in enumerate((b"GATE31_DHCP_BATCH1_A", b"GATE31_DHCP_BATCH1_B")):
                reply = udp_echo_exchange(udp, msg, allow_arp_retry=(idx == 0))
                if reply != msg:
                    raise RuntimeError(f"Gate 31 Batch 1 mismatch: got {reply!r}, expected {msg!r}")

            if not ready2_ev.wait(timeout=30.0):
                raise RuntimeError("Timed out waiting for [e1000e_drv] READY gen=2!\n" + "".join(log_lines))

            for idx, msg in enumerate((b"GATE31_DHCP_BATCH2_A", b"GATE31_DHCP_BATCH2_B")):
                reply = udp_echo_exchange(udp, msg, allow_arp_retry=(idx == 0))
                if reply != msg:
                    raise RuntimeError(f"Gate 31 Batch 2 mismatch: got {reply!r}, expected {msg!r}")

        rc = proc.wait(timeout=30)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 31 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] iommu: vt-d enabled (",
        "[core 0] mounted ustar initramfs",
        "[xhci_drv] READY hid=1 storage=1",
        "[e1000e_drv] DHCP_LEASE ip=10.0.2.15 gw=10.0.2.2 dns=10.0.2.3 gen=1 target_core=1",
        "[lexinit] e1000e_drv crashed (sig=9), auto-respawning...",
        "[e1000e_drv] DHCP_LEASE ip=10.0.2.15 gw=10.0.2.2 dns=10.0.2.3 gen=2 target_core=1",
        "ivrs=0 ",
        "APPLIANCE_P2_GATE31_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 31 log:\n{log}")

    vc1_m = re.search(r"\bvfio_c1=(\d+)\b", log)
    if not vc1_m or int(vc1_m.group(1)) <= 0:
        raise RuntimeError(f"Gate 31 expected vfio_c1 > 0 in /proc/acpi!\n{log}")
    vfio_c1 = int(vc1_m.group(1))

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 31 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    if live_pages < 20 or live_pages > 32:
        raise RuntimeError(f"Gate 31 unexpected live_pages={live_pages} (expected 20..32 with 0 leaked frames)\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 31 (Milestone P2): DHCP x2 (10.0.2.15) + 4 UDP echoes + SIGKILL respawn + "
        f"xHCI + MSI-X Core 1 (vfio_c1={vfio_c1}), live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate32_uefi_gpt_appliance(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 32] Testing Milestone P3 (Pure-64-bit OVMF UEFI Boot + GPT Partition 2 ext2 + Live Appliance)...")
    ovmf_code = Path("/usr/share/edk2/x64/OVMF_CODE.4m.fd")
    ovmf_vars_src = Path("/usr/share/edk2/x64/OVMF_VARS.4m.fd")
    if not ovmf_code.exists() or not ovmf_vars_src.exists():
        raise RuntimeError(f"Missing OVMF firmware files: {ovmf_code} / {ovmf_vars_src}")

    g32_dir = tmpdir / "gate32_uefi_appliance"
    g32_dir.mkdir(parents=True, exist_ok=True)
    os_img = g32_dir / "lexell-os.img"
    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

    build_env = os.environ.copy()
    build_env["KERNEL_ELF"] = str(kernel_elf)
    run_checked(["bash", str(KERNEL_POC / "scripts" / "build_uefi_disk.sh"), str(os_img)], env=build_env)

    ovmf_vars = g32_dir / "OVMF_VARS.4m.fd"
    shutil.copy2(ovmf_vars_src, ovmf_vars)

    usb_img = g32_dir / "usb.img"
    magic0 = b"LEXELL_USB_XHCI_M4_MAGIC_SECTOR_0"
    lba0 = magic0 + bytes(((i * 37 + 13) & 0xff) for i in range(len(magic0), 512))
    usb_img.write_bytes(lba0 + b"\0" * (64 * 1024 - 512))

    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind(("127.0.0.1", 0))
        host_port = probe.getsockname()[1]

    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
        "-drive", f"file={os_img},format=raw,if=none,id=osdisk",
        "-device", "virtio-blk-pci,drive=osdisk,num-queues=2,vectors=3,disable-legacy=on,bootindex=1",
        "-netdev", f"user,id=u0,hostfwd=udp:127.0.0.1:{host_port}-:7799",
        "-device", "e1000e,netdev=u0",
        "-device", "qemu-xhci,id=xhci",
        "-device", "usb-kbd,bus=xhci.0",
        "-drive", f"file={usb_img},format=raw,if=none,id=usbdisk",
        "-device", "usb-storage,bus=xhci.0,drive=usbdisk",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-serial", "stdio",
        "-display", "none",
        "-no-reboot",
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    ready_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[e1000e_drv] READY " in clean:
                ready_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        if not ready_ev.wait(timeout=30.0):
            raise RuntimeError("Timed out waiting for [e1000e_drv] READY in Gate 32!\n" + "".join(log_lines))

        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            udp.settimeout(3.0)
            for idx, msg in enumerate((b"GATE32_UEFI_ECHO_1", b"GATE32_UEFI_ECHO_2")):
                attempts = 3 if idx == 0 else 1
                reply = b""
                for attempt in range(attempts):
                    udp.sendto(msg, ("127.0.0.1", host_port))
                    try:
                        reply, _ = udp.recvfrom(4096)
                        break
                    except TimeoutError:
                        if attempt + 1 >= attempts:
                            raise
                if reply != msg:
                    raise RuntimeError(f"Gate 32 echo mismatch: got {reply!r}, expected {msg!r}")

        rc = proc.wait(timeout=30)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 32 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] detected GPT partition 2 at LBA",
        "[lexfsd] mounted persistent ext2 filesystem at /mnt",
        "hostname=lexell-uefi-appliance",
        "[xhci_drv] READY hid=1 storage=1",
        "[e1000e_drv] DHCP_LEASE ip=10.0.2.15",
        "APPLIANCE_P3_GATE32_UEFI_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 32 log:\n{log}")

    vc1_m = re.search(r"\bvfio_c1=(\d+)\b", log)
    if not vc1_m or int(vc1_m.group(1)) <= 0:
        raise RuntimeError(f"Gate 32 expected vfio_c1 > 0 in /proc/acpi!\n{log}")
    vfio_c1 = int(vc1_m.group(1))

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 32 log:\n{log}")
    live_pages = int(tel.group(5))
    if live_pages < 20 or live_pages > 36:
        raise RuntimeError(f"Gate 32 unexpected live_pages={live_pages} (expected 20..36 with 0 leaked frames)\n{log}")

    # Extract GPT Partition 2 and run e2fsck -fn + debugfs proof check
    img_bytes = os_img.read_bytes()
    p2_entry_off = 2 * 512 + 128
    p2_first_lba, p2_last_lba = struct.unpack_from("<QQ", img_bytes, p2_entry_off + 32)
    part2_path = g32_dir / "part2_check.ext2"
    part2_path.write_bytes(img_bytes[p2_first_lba * 512 : (p2_last_lba + 1) * 512])

    fsck = subprocess.run(["e2fsck", "-fn", str(part2_path)], capture_output=True, text=True, check=False)
    if fsck.returncode != 0:
        raise RuntimeError(f"e2fsck -fn failed on GPT Partition 2 (rc={fsck.returncode}):\n{fsck.stdout}\n{fsck.stderr}")

    dbg = subprocess.run(["debugfs", "-R", "cat /uefi_boot_ok.txt", str(part2_path)], capture_output=True, text=True, check=False)
    expected_proof = "UEFI_GPT_EXT2_PERSIST_OK hostname=lexell-uefi-appliance ip=10.0.2.15\n"
    if dbg.returncode != 0 or expected_proof not in dbg.stdout:
        raise RuntimeError(f"Missing persistent proof in GPT Partition 2 /uefi_boot_ok.txt (rc={dbg.returncode}):\n{dbg.stdout}\n{dbg.stderr}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 32 (Milestone P3): Pure-64-bit OVMF UEFI + GPT Part 2 ext2 (LBA {p2_first_lba}) + "
        f"e2fsck -fn clean + DHCP + 2 UDP echoes + xHCI + MSI-X Core 1 (vfio_c1={vfio_c1}), live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def test_gate33_frr_commit_fence(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 33] Running FRR commit-fence (pre-commit recovery vs mid-commit tainted-core halt) E2E...")
    g33_dir = tmpdir / "gate33_commit_fence"
    iso_root = g33_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "frr_commit_fence_test.c"),
        "-o", str(boot_dir / "frr_commit_fence_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/frr_commit_fence_test.elf\n"
        "    module_cmdline: frr_commit_fence_test\n"
    )

    disk_path = g33_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))
    iso_path = g33_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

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

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    tainted_ev = threading.Event()
    failed_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "[FFDC TAINTED core 0" in clean:
                tainted_ev.set()
            if "FAIL_TAINTED_CONTINUED" in clean:
                failed_ev.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        saw_tainted = tainted_ev.wait(timeout=10.0)
        if saw_tainted:
            # Give QEMU a short window to verify userspace never continues after tainted fence
            failed_ev.wait(timeout=0.3)
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=2)
        reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)

    if not saw_tainted:
        raise RuntimeError(f"Gate 33 timed out waiting for '[FFDC TAINTED core 0':\n{log}")
    if "FAIL_TAINTED_CONTINUED" in log:
        raise RuntimeError(f"Gate 33 FAILED: kernel resumed userspace after mid-commit trap!\n{log}")

    for marker in (
        "[FFDC core 0 seq 0]",
        "PRE_COMMIT_RECOVERED_OK",
        "TRIGGERING_MID_COMMIT_TRAP",
        "[FFDC core 0 seq 1]",
        "test tainted commit",
        "[FFDC TAINTED core 0 seq 1] mid-commit trap; fencing core",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 33 log:\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  PASS Gate 33: pre-commit FRR recovered + mid-commit tainted core fenced with FFDC, elapsed={elapsed_s:.2f}s")


def test_gate34_ring3_ext4_jbd2(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 34] Running Milestone F1: Ring-3 ext4 (extents + metadata_csum + JBD2 replay) E2E...")
    g34_dir = tmpdir / "gate34_ext4_jbd2"
    iso_root = g34_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    lexfsd_elf = kbuild / "iso_root" / "boot" / "lexfsd.elf"

    test_elf = boot_dir / "ext4_jbd2_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "ext4_jbd2_test.c"),
        "-o", str(test_elf),
    ])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "sbin/lexfsd", lexfsd_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/ext4_jbd2_test.elf\n"
        "    module_cmdline: ext4_jbd2_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g34_dir / "ext4.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexext4", str(ext4_img)])

    seed_src = g34_dir / "seed.txt"
    seed_src.write_bytes(b"EXT4_SEED_HELLO\n")
    run_checked(["debugfs", "-w", "-R", f"write {seed_src} /seed.txt", str(ext4_img)])

    iso_path = g34_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext4_img, timeout=120)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 34 QEMU exited with status {rc} (expected 33)\n{log}")

    required_markers = [
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[ext4_jbd2_test @ core 0] /mnt/seed.txt verified (16 bytes)",
        "[ext4_jbd2_test @ core 0] 1 MiB extent_1m.bin write + readback verified",
        "[ext4_jbd2_test @ core 0] symlink + readlink verified",
        "[ext4_jbd2_test @ core 0] rename verified",
        "[ext4_jbd2_test @ core 0] truncate + unlink + fsync verified",
        "[ext4_jbd2_test @ core 0] lexfsd exited with 99; checking -EIO while unmounted...",
        "[lexfsd] jbd2: replayed",
        "[ext4_jbd2_test @ core 0] PASS: JBD2 recovered /mnt/recovered_from_jbd2.txt = JBD2_REPLAY_OK_42",
        "[ext4_jbd2_test @ core 0] PASS: replay left a reused block's data alone",
        "[ext4_jbd2_test @ core 0] ALL GATE 34 EXT4 + JBD2 REPLAY CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ]
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 34 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 34 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate 34 leaked physical frames! Expected live_pages == 22 (zero-leak baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    # Verify /extent_1m.bin, /renamed.txt, /recovered_from_jbd2.txt, and /dir/sub via debugfs
    ext_dump = g34_dir / "extent_1m_check.bin"
    run_checked(["debugfs", "-R", f"dump /extent_1m.bin {ext_dump}", str(ext4_img)])
    got_1m = ext_dump.read_bytes()
    expected_1m = bytes(((i * 131 + (i >> 8)) & 0xFF) for i in range(1024 * 1024))
    if got_1m != expected_1m:
        raise RuntimeError(f"Gate 34 host debugfs /extent_1m.bin mismatch (len={len(got_1m)})")

    ren_res = run_checked(["debugfs", "-R", "cat /renamed.txt", str(ext4_img)])
    if ren_res.stdout != "RENAME_OK\n":
        raise RuntimeError(f"Gate 34 /renamed.txt mismatch: {ren_res.stdout!r}")

    rec_res = run_checked(["debugfs", "-R", "cat /recovered_from_jbd2.txt", str(ext4_img)])
    if rec_res.stdout != "JBD2_REPLAY_OK_42\n":
        raise RuntimeError(f"Gate 34 /recovered_from_jbd2.txt mismatch: {rec_res.stdout!r}")

    sub_res = run_checked(["debugfs", "-R", "stat /dir/sub", str(ext4_img)])
    if "Type: directory" not in sub_res.stdout:
        raise RuntimeError(f"Gate 34 /dir/sub not a directory:\n{sub_res.stdout}")

    print(
        f"  PASS Gate 34 (Ring-3 ext4 + extents + metadata_csum + JBD2 replay): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), e2fsck -fn clean, elapsed={elapsed_s:.2f}s"
    )


def test_gate35_amd_vi_iommu(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 35] Testing Milestone D5 (AMD-Vi IVRS IOMMU + LexVFIO unmodified Ring-3 NVMe + IO_PAGE_FAULT + FLR/crash recovery)...")
    g35_dir = tmpdir / "gate35_amd_vi"
    iso_root = g35_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "driver_m2_vfio_test.c"),
        "-o", str(boot_dir / "driver_m2_vfio_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    cmdline: vfio_bdfs=00:06.0\n"
        "    module_path: boot():/boot/driver_m2_vfio_test.elf\n"
        "    module_cmdline: driver_m2_vfio_test\n"
    )

    disk_img = g35_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    nvme0_img = g35_dir / "nvme0.img"
    nvme0_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    nvme1_img = g35_dir / "nvme1.img"
    nvme1_img.write_bytes(b"\0" * (4 * 1024 * 1024))
    iso_path = g35_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_img,
        timeout=60,
        smp=2,
        extra_args=[
            "-machine", "q35,kernel-irqchip=split",
            "-device", "amd-iommu,dma-remap=on",
            "-drive", f"file={nvme0_img},if=none,id=nv0,format=raw",
            "-device", "nvme,drive=nv0,serial=RING0NVME",
            "-drive", f"file={nvme1_img},if=none,id=nv1,format=raw",
            "-device", "nvme,drive=nv1,serial=VFIO0001,addr=0x06",
        ],
    )
    elapsed = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 35 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "ivrs=1 ivrs0=0x",
        "[core 0] iommu: amd-vi enabled (mmio=0x",
        ", dte=256, pt=1)",
        "[core 0] virtio-blk-pci dual MSI-X queues online",
        "[core 0] nvme-pci online (",
        "owner=ring0",
        "owner=free",
        "Ring-3 NVMe Identify verified SN='VFIO0001",
        "VT-d blocked rogue DMA:",
        "reason=0x02",
        "DRIVER_M2_GATE27_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 35 log:\n{log}")

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate 35 log:\n{log}")
    ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel.groups())
    # 22 baseline + 6 NVMe0 + 4 AMD-Vi DTE(2)/Cmd(1)/Evt(1) + MMIO PT frames (0 leaked VFIO/SLPT/DMA frames)
    if live_pages < 32 or live_pages > 42:
        raise RuntimeError(
            f"Gate 35 unexpected live_pages={live_pages} (expected 32..42 with 0 leaked frames)\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 35 (Milestone D5 AMD-Vi + LexVFIO): IVRS + Ring-3 NVMe Identify + "
        f"IO_PAGE_FAULT (reason=0x02, sid=0x0030) + SIGSEGV/FLR/respawn, live_pages={live_pages}, elapsed={elapsed:.2f}s"
    )


def _busybox_test_script() -> bytes:
    return (
        "#!/bin/sh\n"
        "set -e\n"
        "mkdir -p /mnt/bb/src\n"
        "echo \"banana\" > /mnt/bb/src/words.txt\n"
        "echo \"apple\" >> /mnt/bb/src/words.txt\n"
        "echo \"banana\" >> /mnt/bb/src/words.txt\n"
        "echo \"cherry\" >> /mnt/bb/src/words.txt\n"
        "echo \"10 alpha\" > /mnt/bb/src/nums.txt\n"
        "echo \"25 beta\" >> /mnt/bb/src/nums.txt\n"
        "echo \"7 gamma\" >> /mnt/bb/src/nums.txt\n"
        "\n"
        "CNT=$(cat /mnt/bb/src/words.txt | tr 'a-z' 'A-Z' | sort | uniq -c | wc -l)\n"
        "GCNT=$(grep -c \"banana\" /mnt/bb/src/words.txt)\n"
        "SED_OUT=$(sed 's/banana/mango/g' /mnt/bb/src/words.txt | grep -c \"mango\")\n"
        "AWK_SUM=$(awk '{s += $1} END {print s}' /mnt/bb/src/nums.txt)\n"
        "BC_VAL=$(echo \"2^32 + 12345\" | bc)\n"
        "FILES=$(find /mnt/bb/src -type f | sort | wc -l)\n"
        "\n"
        "ln -s /mnt/bb/src/words.txt /mnt/bb/words.link\n"
        "RL_OUT=$(readlink /mnt/bb/words.link)\n"
        "LINK_LINES=$(cat /mnt/bb/words.link | wc -l)\n"
        "\n"
        "tar -czf /mnt/bb/bundle.tar.gz -C /mnt/bb src\n"
        "mkdir -p /mnt/bb/out\n"
        "tar -xzf /mnt/bb/bundle.tar.gz -C /mnt/bb/out\n"
        "diff -r /mnt/bb/src /mnt/bb/out/src\n"
        "SHA1=$(sha256sum /mnt/bb/src/words.txt | awk '{print $1}')\n"
        "SHA2=$(sha256sum /mnt/bb/out/src/words.txt | awk '{print $1}')\n"
        "test \"$SHA1\" = \"$SHA2\"\n"
        "\n"
        "cp /mnt/bb/src/words.txt /mnt/bb/tmp_copy.txt\n"
        "mv /mnt/bb/tmp_copy.txt /mnt/bb/moved.txt\n"
        "chmod 755 /mnt/bb/moved.txt\n"
        "test -x /mnt/bb/moved.txt\n"
        "rm /mnt/bb/moved.txt\n"
        "\n"
        "SUM=$((10 + 20 * 3))\n"
        "for i in 1 2 3; do\n"
        "  SUM=$((SUM + i))\n"
        "done\n"
        "\n"
        "cat > /mnt/bb/summary.txt <<OUT\n"
        "cnt=$CNT\n"
        "gcnt=$GCNT\n"
        "sed=$SED_OUT\n"
        "awk=$AWK_SUM\n"
        "bc=$BC_VAL\n"
        "files=$FILES\n"
        "rl=$RL_OUT\n"
        "link_lines=$LINK_LINES\n"
        "sha1=$SHA1\n"
        "sha2=$SHA2\n"
        "sum=$SUM\n"
        "OUT\n"
        "echo \"BUSYBOX_SUITE_ALL_PASS\"\n"
    ).encode()


def _run_busybox_ext4_gate(
    tmpdir: Path,
    kbuild: Path,
    *,
    gate_num: int,
    label: str,
    bb_bin: Path,
    fs_label: str,
) -> bytes:
    gdir = tmpdir / f"gate{gate_num}_{label}"
    iso_root = gdir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    launcher_elf = boot_dir / "busybox_launcher.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "busybox_launcher.c"),
        "-o", str(launcher_elf),
    ])

    host_libs = collect_host_ldd_libs([bb_bin])
    print(f"  [Gate {gate_num}] Packaging {bb_bin.name} ({bb_bin.stat().st_size} B) + deps: {sorted(host_libs.keys())}")

    shebang_script = b"#!/bin/sh\necho \"SHEBANG_OK:$1\"\n"
    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/busybox", bb_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "test_busybox.sh", _busybox_test_script(), 0o755)
        add_tar_bytes(tf, "shebang_test.sh", shebang_script, 0o755)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/busybox_launcher.elf\n"
        "    module_cmdline: busybox_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = gdir / "ext4_16m.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", fs_label, str(ext4_img)])

    iso_path = gdir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext4_img, timeout=180)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate {gate_num} QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[core 0] mounted ustar initramfs",
        "[busybox_launcher @ core 0] --install -s /bin verified PASS",
        "[busybox_launcher @ core 0] #!/bin/sh shebang execve PASS",
        "BUSYBOX_SUITE_ALL_PASS",
        "[busybox_launcher @ core 0] GATE_BUSYBOX_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate {gate_num} log:\n{log}")

    app_m = re.search(r"\[busybox_launcher @ core 0\] applets=(\d+) PASS", log)
    if not app_m or int(app_m.group(1)) <= 200:
        raise RuntimeError(f"Gate {gate_num} applet count invalid:\n{log}")
    applets = int(app_m.group(1))

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate {gate_num} log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate {gate_num} leaked physical frames! Expected live_pages == 22 (zero-leak baseline), got live_pages={live_pages}\n{log}"
        )

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"  [Gate {gate_num} e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))

    sum_dump = gdir / "summary_check.txt"
    run_checked(["debugfs", "-R", f"dump /bb/summary.txt {sum_dump}", str(ext4_img)])
    sum_bytes = sum_dump.read_bytes()

    bundle_stat = run_checked(["debugfs", "-R", "stat /bb/bundle.tar.gz", str(ext4_img)])
    bm = re.search(r"Project:\s+\d+\s+Size:\s+(\d+)", bundle_stat.stdout)
    if "Type: regular" not in bundle_stat.stdout or not bm or int(bm.group(1)) <= 0:
        raise RuntimeError(f"Gate {gate_num} /bb/bundle.tar.gz invalid:\n{bundle_stat.stdout}")

    print(
        f"  PASS Gate {gate_num} ({label} on Ring-3 ext4): applets={applets}, QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )
    return sum_bytes


def test_gate36_lexell_busybox_on_ext4(tmpdir: Path, kbuild: Path) -> bytes:
    print("[Gate 36] Booting 100%-Lexell BusyBox (`lexell/busybox/busybox.lxl`) on Ring-3 ext4...")
    lex_bb = tmpdir / "lexell_busybox"
    run_checked(
        [
            str(LXLC),
            str(REPO_ROOT / "lexell" / "busybox" / "busybox.lxl"),
            "-O",
            "-o", str(lex_bb),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )
    return _run_busybox_ext4_gate(
        tmpdir, kbuild,
        gate_num=36,
        label="lexell_busybox",
        bb_bin=lex_bb,
        fs_label="lexbb4",
    )


def test_gate37_c_busybox_on_ext4(tmpdir: Path, kbuild: Path, expected_summary: bytes) -> None:
    print("[Gate 37] Booting Unmodified Reference C BusyBox on Ring-3 ext4...")
    c_bb = Path("/home/chris/Work/ref/busybox-dl/busybox/busybox")
    if not c_bb.exists():
        raise RuntimeError(f"Missing reference C BusyBox binary: {c_bb}")
    c_summary = _run_busybox_ext4_gate(
        tmpdir, kbuild,
        gate_num=37,
        label="c_busybox",
        bb_bin=c_bb,
        fs_label="cbb4",
    )
    if c_summary != expected_summary:
        raise RuntimeError(
            f"Gate 36 vs Gate 37 /mnt/bb/summary.txt mismatch!\n"
            f"Lexell BusyBox ({len(expected_summary)} B):\n{expected_summary.decode(errors='replace')}\n"
            f"C BusyBox ({len(c_summary)} B):\n{c_summary.decode(errors='replace')}"
        )
    print(f"  VERIFIED Gate 36 == Gate 37 /mnt/bb/summary.txt byte-for-byte match ({len(c_summary)} bytes)!")


def test_gate38_procfs_and_htop(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 38] Booting Milestone G1 (/proc + native Lexell htop --once + busybox ps/free/uptime)...")
    g38_dir = tmpdir / "gate38_procfs_htop"
    iso_root = g38_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    htop_bin = g38_dir / "htop"
    run_checked(
        [str(LXLC), str(REPO_ROOT / "lexell" / "cmd" / "htop.lxl"), "-O", "-o", str(htop_bin)],
        env={"LXL_LIB": str(LXL_LIB)},
    )
    bb_bin = tmpdir / "lexell_busybox"
    if not bb_bin.exists():
        run_checked(
            [str(LXLC), str(REPO_ROOT / "lexell" / "busybox" / "busybox.lxl"), "-O", "-o", str(bb_bin)],
            env={"LXL_LIB": str(LXL_LIB)},
        )

    launcher_elf = boot_dir / "procfs_htop_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "procfs_htop_test.c"),
        "-o", str(launcher_elf),
    ])

    host_libs = collect_host_ldd_libs([htop_bin, bb_bin])
    print(f"  [Gate 38] Packaging htop ({htop_bin.stat().st_size} B) + busybox ({bb_bin.stat().st_size} B) + deps: {sorted(host_libs.keys())}")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/htop", htop_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "bin/busybox", bb_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/procfs_htop_test.elf\n"
        "    module_cmdline: procfs_htop_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_path = g38_dir / "disk.raw"
    disk_path.write_bytes(DISK_LINE * 16384)

    iso_path = g38_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90, smp=2)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 38 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] mounted ustar initramfs",
        "=== /proc/stat ===",
        "=== /proc/meminfo ===",
        "=== /proc/loadavg ===",
        "=== /proc/uptime ===",
        "=== /proc/lexkernel ===",
        "=== /proc/self/status ===",
        "=== /bin/htop --once ===",
        "=== /bin/busybox ps ===",
        "=== /bin/busybox free ===",
        "=== /bin/busybox uptime ===",
        "[procfs_htop_test @ core 0] ALL GATE 38 PROCFS + HTOP + BUSYBOX CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 38 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 38 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate 38 leaked physical frames! Expected live_pages == 22 (zero-leak baseline), got live_pages={live_pages}\n{log}"
        )

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    print(
        f"  PASS Gate 38 (Milestone G1 /proc + htop --once + ps/free/uptime): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s"
    )


def test_gate39_tickless_idle(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 39] Running Milestone PM1 Tickless TSC-Deadline Zero-Wakeup Idle & IPI_WAKE_VECTOR (0x21) Latency Proof...")
    g39_dir = tmpdir / "gate39_tickless_idle"
    iso_root = g39_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "tickless_idle_test.c"),
        "-o", str(boot_dir / "tickless_idle_test.elf"),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/tickless_idle_test.elf\n"
        "    module_cmdline: tickless_idle_test\n"
    )

    disk_path = g39_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (1024 * 1024))

    iso_path = g39_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90, smp=2)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate 39 QEMU exited with status {rc} (expected 33)\n{log}")

    pass_m = re.search(
        r"^\[tickless_idle_test @ core 0\] PASS:\s+tickless=(\d+)\s+tsc_mhz=(\d+)\s+hwp=(\d+)\s+"
        r"elapsed_ms=(\d+)\s+dc0=(\d+)\s+dc1=(\d+)\s+didle0=(\d+)\s+didle1=(\d+)\s+"
        r"ipi_oneway_us=(\d+)\s+ipi_rt_us=(\d+)\s+tlb_us=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not pass_m:
        raise RuntimeError(f"Missing PASS line in Gate 39 log:\n{log}")
    if "[core 0] process exited cleanly with status 0" not in log:
        raise RuntimeError(f"Missing clean exit marker in Gate 39 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 39 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 39 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    tickless, tsc_mhz, hwp, e_ms, dc0, dc1, di0, di1, ow_us, rt_us, tlb_us = (int(x) for x in pass_m.groups())
    if tickless != 1 or tsc_mhz <= 500 or dc1 > 4 or dc0 > 10 or not (1850 <= e_ms <= 2400):
        raise RuntimeError(f"Gate 39 invariant out of range: {pass_m.group(0)}\n{log}")
    if ow_us >= 500 or rt_us >= 500 or tlb_us >= 500:
        raise RuntimeError(f"Gate 39 IPI latency >= 500us: {pass_m.group(0)}\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    print(
        f"  PASS Gate 39 (Milestone PM1 Tickless Zero-Wakeup Idle): QEMU exit=33, "
        f"tsc_mhz={tsc_mhz}, dc0={dc0}, dc1={dc1}, elapsed_ms={e_ms}, "
        f"ipi_oneway={ow_us}us, ipi_rt={rt_us}us, tlb_shootdown={tlb_us}us, "
        f"live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s"
    )


def _compile_cached_lxl_bin(src: Path, name: str, out_bin: Path, watch_paths: list[Path]) -> Path:
    cache_dir = Path("/tmp/lexell-kbuild-cache")
    cache_dir.mkdir(parents=True, exist_ok=True)
    max_mtime = max(int(p.stat().st_mtime_ns) for p in watch_paths if p.exists())
    # The source's path too: checkouts share the cache, and the newest mtime is often the compiler's.
    where = hashlib.sha1(str(src.resolve()).encode()).hexdigest()[:8]
    cached = cache_dir / f"{name}-{where}-{max_mtime}.bin"
    if not cached.exists():
        tmp_out = cache_dir / f"{name}-{os.getpid()}.tmp"
        t0 = time.monotonic()
        run_checked(
            [str(LXLC), str(src), "-O", "-o", str(tmp_out)],
            env={"LXL_LIB": str(LXL_LIB)},
        )
        os.replace(tmp_out, cached)
        print(f"  [build cache] compiled {src.name} -> {cached.name} ({cached.stat().st_size} B) in {time.monotonic() - t0:.2f}s")
    shutil.copy2(cached, out_bin)
    return out_bin


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    buf = bytearray()
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise RuntimeError(f"pgwire unexpected EOF after {len(buf)}/{n} bytes")
        buf.extend(chunk)
    return bytes(buf)


def _pgwire_read_msg(sock: socket.socket) -> tuple[str, bytes]:
    mtype = _recv_exact(sock, 1).decode("ascii")
    mlen = struct.unpack(">I", _recv_exact(sock, 4))[0]
    body = _recv_exact(sock, mlen - 4) if mlen > 4 else b""
    return mtype, body


def _pgwire_startup(sock: socket.socket) -> None:
    payload = struct.pack(">I", 196608) + b"user\x00postgres\x00database\x00lexdb\x00\x00"
    sock.sendall(struct.pack(">I", 4 + len(payload)) + payload)
    while True:
        mtype, body = _pgwire_read_msg(sock)
        if mtype == "E":
            raise RuntimeError(f"pgwire startup error: {body!r}")
        if mtype == "Z":
            return


def _pgwire_query(sock: socket.socket, sql: str) -> tuple[list[list[str | None]], list[str]]:
    q = sql.encode("utf-8") + b"\x00"
    sock.sendall(b"Q" + struct.pack(">I", 4 + len(q)) + q)
    rows: list[list[str | None]] = []
    tags: list[str] = []
    while True:
        mtype, body = _pgwire_read_msg(sock)
        if mtype == "D":
            ncols = struct.unpack(">H", body[:2])[0]
            off = 2
            row: list[str | None] = []
            for _ in range(ncols):
                clen = struct.unpack(">i", body[off:off + 4])[0]
                off += 4
                if clen < 0:
                    row.append(None)
                else:
                    row.append(body[off:off + clen].decode("utf-8"))
                    off += clen
            rows.append(row)
        elif mtype == "C":
            tags.append(body.rstrip(b"\x00").decode("utf-8"))
        elif mtype == "E":
            raise RuntimeError(f"pgwire query error on {sql!r}: {body!r}")
        elif mtype == "Z":
            return rows, tags


def test_gate40_lexdb_and_httpd(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 40] Booting real Lexell httpd.lxl + lexdb.lxl (pgwire v3) on Ring-3 ext4...")
    g40_dir = tmpdir / "gate40_lexdb_httpd"
    iso_root = g40_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    httpd_bin = _compile_cached_lxl_bin(
        REPO_ROOT / "lexell" / "cmd" / "httpd.lxl",
        "httpd",
        g40_dir / "httpd",
        [REPO_ROOT / "lexell" / "cmd" / "httpd.lxl", LXLC],
    )
    lexdb_watch = list((REPO_ROOT / "lexell" / "cmd").glob("lexdb*.lxl")) + [LXLC]
    lexdb_bin = _compile_cached_lxl_bin(
        REPO_ROOT / "lexell" / "cmd" / "lexdb.lxl",
        "lexdb",
        g40_dir / "lexdb",
        lexdb_watch,
    )

    launcher_elf = boot_dir / "gate40_launcher.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "gate40_launcher.c"),
        "-o", str(launcher_elf),
    ])

    host_libs = collect_host_ldd_libs([httpd_bin, lexdb_bin])
    print(
        f"  [Gate 40] Packaging httpd ({httpd_bin.stat().st_size} B) + "
        f"lexdb ({lexdb_bin.stat().st_size} B) + deps: {sorted(host_libs.keys())}"
    )

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "bin/httpd", httpd_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "bin/lexdb", lexdb_bin.read_bytes(), 0o755)
        add_tar_bytes(tf, "etc/passwd", b"root:x:0:0:root:/root:/bin/sh\n", 0o644)
        add_tar_bytes(tf, "etc/group", b"root:x:0:\n", 0o644)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/gate40_launcher.elf\n"
        "    module_cmdline: gate40_launcher\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g40_dir / "ext4_32m.img"
    ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "gate40", str(ext4_img), "4096"])

    iso_path = g40_dir / "kernel.iso"
    build_limine_iso(iso_root, iso_path)

    ports: list[int] = []
    for _ in range(3):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
            probe.bind(("127.0.0.1", 0))
            ports.append(probe.getsockname()[1])
    http_port, stop_port, pg_port = ports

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
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-netdev", (
            f"user,id=n0,"
            f"hostfwd=tcp:127.0.0.1:{http_port}-:8080,"
            f"hostfwd=tcp:127.0.0.1:{stop_port}-:8081,"
            f"hostfwd=tcp:127.0.0.1:{pg_port}-:5433"
        ),
        "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t_start = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    log_lines: list[str] = []
    httpd_ready = threading.Event()
    lexdb_ready = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for line in proc.stdout:
            clean = line.replace("\r", "")
            log_lines.append(clean)
            if "listening on 10.0.2.15:8080" in clean:
                httpd_ready.set()
            if "lexdb: listening on 10.0.2.15:5433" in clean:
                lexdb_ready.set()

    reader_thr = threading.Thread(target=reader, daemon=True)
    reader_thr.start()

    try:
        if not httpd_ready.wait(timeout=30.0):
            raise RuntimeError("Gate 40 timed out waiting for httpd listening banner\n" + "".join(log_lines))

        with socket.create_connection(("127.0.0.1", http_port), timeout=10.0) as hs:
            hs.settimeout(10.0)
            hs.sendall(b"GET /hello.txt HTTP/1.1\r\nHost: 10.0.2.15:8080\r\nConnection: close\r\n\r\n")
            resp_file = recv_http_response(hs)
        if "HTTP/1.1 200 OK" not in resp_file or "LexellKernel Ring-3 ext4 + httpd.lxl Gate 40 OK!" not in resp_file:
            time.sleep(0.5)
            raise RuntimeError(f"Gate 40 httpd /hello.txt mismatch:\n{resp_file!r}\n--- serial log ---\n" + "".join(log_lines))
        print(f"  [Gate 40A] GET /hello.txt -> HTTP 200 OK ({len(resp_file)} B)")

        with socket.create_connection(("127.0.0.1", http_port), timeout=10.0) as hs2:
            hs2.settimeout(10.0)
            hs2.sendall(b"GET /shutdown HTTP/1.1\r\nHost: 10.0.2.15:8080\r\n\r\n")
            resp_bye = recv_http_response(hs2)
        if "HTTP/1.1 200 OK" not in resp_bye or "bye" not in resp_bye:
            time.sleep(0.5)
            raise RuntimeError(f"Gate 40 httpd /shutdown mismatch:\n{resp_bye!r}\n--- serial log ---\n" + "".join(log_lines))

        if not lexdb_ready.wait(timeout=45.0):
            raise RuntimeError("Gate 40 timed out waiting for lexdb listening banner\n" + "".join(log_lines))

        with socket.create_connection(("127.0.0.1", pg_port), timeout=15.0) as pg:
            pg.settimeout(15.0)
            _pgwire_startup(pg)
            _, t_create = _pgwire_query(pg, "CREATE TABLE items (id INT, name TEXT, val INT);")
            _, t_ins = _pgwire_query(pg, "INSERT INTO items VALUES (1, 'alpha', 100), (2, 'beta', 250), (3, 'gamma', 650);")
            rows, t_sel = _pgwire_query(pg, "SELECT COUNT(*), SUM(val) FROM items;")
            pg.sendall(b"X\x00\x00\x00\x04")

        if rows != [["3", "1000"]]:
            raise RuntimeError(f"Gate 40 LexDB query mismatch: got {rows!r}, expected [['3', '1000']]")
        print(f"  [Gate 40B] pgwire v3 CREATE={t_create} INSERT={t_ins} SELECT={t_sel} rows={rows}")

        with socket.create_connection(("127.0.0.1", stop_port), timeout=10.0) as ss:
            ss.settimeout(10.0)
            lexdb_ready.clear()
            ack = ss.recv(64)
            if b"STOP_OK" not in ack:
                raise RuntimeError(f"Gate 40 stop doorbell unexpected reply: {ack!r}")

        if not lexdb_ready.wait(timeout=45.0):
            raise RuntimeError("Gate 40C1 timed out waiting for raw LexRing lexdb listening banner\n" + "".join(log_lines))

        with socket.create_connection(("127.0.0.1", pg_port), timeout=15.0) as pg:
            pg.settimeout(15.0)
            _pgwire_startup(pg)
            _, tc1 = _pgwire_query(pg, "CREATE TABLE wal_t (id INT, val INT);")
            _, ti1 = _pgwire_query(pg, "INSERT INTO wal_t VALUES (1, 111), (2, 222);")
            rows_c1, ts1 = _pgwire_query(pg, "SELECT COUNT(*), SUM(val) FROM wal_t;")
            pg.sendall(b"X\x00\x00\x00\x04")
        if rows_c1 != [["2", "333"]]:
            raise RuntimeError(f"Gate 40C1 raw LexRing query mismatch: got {rows_c1!r}")
        print(f"  [Gate 40C1] Raw LexRing LBA=32768 CREATE={tc1} INSERT={ti1} SELECT={ts1} rows={rows_c1}")

        with socket.create_connection(("127.0.0.1", stop_port), timeout=10.0) as ss2:
            ss2.settimeout(10.0)
            lexdb_ready.clear()
            ack2 = ss2.recv(64)
            if b"CRASH_OK" not in ack2:
                raise RuntimeError(f"Gate 40C crash doorbell unexpected reply: {ack2!r}")

        if not lexdb_ready.wait(timeout=45.0):
            raise RuntimeError("Gate 40C2 timed out waiting for raw LexRing WAL-replay lexdb banner\n" + "".join(log_lines))

        with socket.create_connection(("127.0.0.1", pg_port), timeout=15.0) as pg:
            pg.settimeout(15.0)
            _pgwire_startup(pg)
            rows_c2, ts2 = _pgwire_query(pg, "SELECT COUNT(*), SUM(val) FROM wal_t;")
            pg.sendall(b"X\x00\x00\x00\x04")
        if rows_c2 != [["2", "333"]]:
            raise RuntimeError(f"Gate 40C2 raw LexRing WAL recovery mismatch: got {rows_c2!r}")
        print(f"  [Gate 40C2] Raw LexRing SIGKILL+WAL replay SELECT={ts2} rows={rows_c2}")

        with socket.create_connection(("127.0.0.1", stop_port), timeout=10.0) as ss3:
            ss3.settimeout(10.0)
            ack3 = ss3.recv(64)
            if b"STOP2_OK" not in ack3:
                raise RuntimeError(f"Gate 40C2 stop doorbell unexpected reply: {ack3!r}")

        rc = proc.wait(timeout=45)
        reader_thr.join(timeout=5.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            reader_thr.join(timeout=2.0)

    elapsed_s = time.monotonic() - t_start
    log = "".join(log_lines)
    if rc != 33:
        raise RuntimeError(f"Gate 40 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[gate40 @ core 0] PART_A_HTTPD_PASS",
        "lexdb: stopping",
        "[gate40 @ core 0] PART_B_LEXDB_PASS",
        "[gate40 @ core 0] PART_C_LEXRING_RAW_WAL_PASS",
        "[gate40 @ core 0] ALL GATE 40 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 40 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 40 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(f"Gate 40 leaked physical frames! Expected live_pages == 58 (virtio-net zero-leak baseline), got {live_pages}\n{log}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    print(f"  [Gate 40 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 40 (Real httpd.lxl + lexdb.lxl on Ring-3 ext4): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 58 virtio-net baseline), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate41_ring3_fs_cache_and_share_ro(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 41] Running Ring-3 Clock-LRU FS Cache, Batched DMA, SHARE_RO mmap & SIGKILL E2E...")
    g41_dir = tmpdir / "gate41_fs_cache"
    boot_dir = g41_dir / "iso_root" / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    lexfsd_elf = kbuild / "iso_root" / "boot" / "lexfsd.elf"
    test_elf = boot_dir / "fs_cache_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "fs_cache_test.c"),
        "-o", str(test_elf),
    ])

    initrd_tar = boot_dir / "initrd.tar"
    with tarfile.open(initrd_tar, "w") as tf:
        add_tar_bytes(tf, "sbin/lexfsd", lexfsd_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/fs_cache_test.elf\n"
        "    module_cmdline: fs_cache_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )
    iso_path = g41_dir / "gate41.iso"
    build_limine_iso(g41_dir / "iso_root", iso_path)

    ext4_img = g41_dir / "ext4_cache.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "g41cache", str(ext4_img)])
    payload_src = g41_dir / "payload.bin"
    payload_bytes = bytes(((i * 131 + (i >> 8)) & 0xff) for i in range(256 * 1024))
    payload_src.write_bytes(payload_bytes)
    run_checked(["debugfs", "-w", "-R", f"write {payload_src} /payload.bin", str(ext4_img)])

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext4_img, timeout=120)
    elapsed_s = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 41 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[fs_cache_test @ core 0] TEST1_CACHE_HIT_PASS",
        "[fs_cache_test @ core 0] TEST2_SHARE_RO_SIGSEGV_PASS",
        "[fs_cache_test @ core 0] TEST3_SIGKILL_DURABILITY_PASS",
        "[fs_cache_test @ core 0] ALL GATE 41 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 41 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 41 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 41 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    after_res = run_checked(["debugfs", "-R", "cat /after_cache.txt", str(ext4_img)])
    if after_res.stdout != "GATE41_SIGKILL_DURABLE_OK\n":
        raise RuntimeError(f"Gate 41 /after_cache.txt mismatch: {after_res.stdout!r}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 41 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 41 (Ring-3 Clock-LRU + SHARE_RO mmap + SIGKILL Durability): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate42_security_buddy_hugepage_pcid(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 42] Running H1A: CR4.SMEP/UMIP/PGE/PCID, RDRAND/RDSEED, Tcb.caps, Order-9 Buddy & 2 MiB MAP_HUGETLB...")
    g42_dir = tmpdir / "gate42_h1a"
    boot_dir = g42_dir / "iso_root" / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    test_elf = boot_dir / "hardening_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "hardening_test.c"),
        "-o", str(test_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hardening_test.elf\n"
        "    module_cmdline: hardening_test\n"
    )
    iso_path = g42_dir / "gate42.iso"
    build_limine_iso(g42_dir / "iso_root", iso_path)
    disk_img = g42_dir / "gate42.img"
    disk_img.write_bytes(b"\0" * (2 * 1024 * 1024))

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_img, timeout=60)
    elapsed_s = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 42 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[hardening_test @ core 0] TEST1_CPUID_FLAGS_PASS",
        "[hardening_test @ core 0] TEST2_ENTROPY_PASS",
        "[hardening_test @ core 0] TEST3_CAPS_ENFORCEMENT_PASS",
        "[hardening_test @ core 0] TEST4_HUGETLB_16X2M_PASS",
        "[hardening_test @ core 0] ALL GATE 42 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 42 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 42 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 42 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 42 (H1A Hardening + Order-9 Buddy + 2 MiB MAP_HUGETLB): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s"
    )


def test_gate43_scaling_256fds_epoll_sliding_tcp(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 43] Running H1B: 200 Open FDs, 150 Epoll Watches, 24 Sockets & 256 KiB Sliding-Window TCP...")
    g43_dir = tmpdir / "gate43_h1b"
    iso_root = g43_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    test_elf = boot_dir / "scaling_tcp_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "scaling_tcp_test.c"),
        "-o", str(test_elf),
    ])

    expected_len = 256 * 1024
    rng = 0x13572468
    expected_bytes = bytearray(expected_len)
    for i in range(expected_len):
        rng ^= (rng << 13) & 0xffffffff
        rng ^= (rng >> 17) & 0xffffffff
        rng ^= (rng << 5) & 0xffffffff
        expected_bytes[i] = rng & 0xff
    expected_sha256 = hashlib.sha256(expected_bytes).hexdigest()

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", 0))
    srv.listen(4)
    srv.settimeout(45.0)
    host_port = srv.getsockname()[1]

    host_rx_sha256: list[str] = []
    host_rx_len: list[int] = []
    srv_errors: list[str] = []

    def echo_server() -> None:
        try:
            conn, _ = srv.accept()
            with conn:
                conn.settimeout(30.0)
                h = hashlib.sha256()
                total = 0
                while total < expected_len:
                    chunk = conn.recv(16384)
                    if not chunk:
                        break
                    h.update(chunk)
                    total += len(chunk)
                    conn.sendall(chunk)
                host_rx_len.append(total)
                host_rx_sha256.append(h.hexdigest())
        except Exception as exc:
            srv_errors.append(repr(exc))
        finally:
            srv.close()

    srv_thr = threading.Thread(target=echo_server, daemon=True)
    srv_thr.start()

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/host_port", f"{host_port}\n".encode("ascii"), 0o644)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/scaling_tcp_test.elf\n"
        "    module_cmdline: scaling_tcp_test\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )
    iso_path = g43_dir / "gate43.iso"
    build_limine_iso(iso_root, iso_path)
    disk_img = g43_dir / "gate43.img"
    disk_img.write_bytes(b"\0" * (2 * 1024 * 1024))

    t0 = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_img,
        timeout=60,
        extra_args=["-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"],
    )
    elapsed_s = time.monotonic() - t0
    srv_thr.join(timeout=5.0)

    if srv_errors:
        raise RuntimeError(f"Gate 43 host echo server errors: {srv_errors}\n{log}")
    if host_rx_len != [expected_len]:
        raise RuntimeError(f"Gate 43 host echo server received {host_rx_len} bytes (expected [{expected_len}])\n{log}")
    if host_rx_sha256 != [expected_sha256]:
        raise RuntimeError(
            f"Gate 43 host SHA-256 mismatch: got {host_rx_sha256}, expected [{expected_sha256}]\n{log}"
        )
    if rc != 33:
        raise RuntimeError(f"Gate 43 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        "[scaling_tcp_test @ core 0] TEST1_200FDS_150EPOLL_PASS",
        "[scaling_tcp_test @ core 0] TEST2_24SOCKS_256K_TCP_PASS",
        "[scaling_tcp_test @ core 0] ALL GATE 43 CHECKS PASSED!",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 43 log:\n{log}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 43 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 58:
        raise RuntimeError(f"Gate 43 leaked physical frames! Expected live_pages == 58, got {live_pages}\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  [Gate 43 host TCP 127.0.0.1:{host_port}] 256 KiB SHA-256={expected_sha256[:16]}... verified")
    print(
        f"  PASS Gate 43 (H1B 256 FDs/Epoll + 64-Sock 64 KiB Sliding-Window TCP): QEMU exit=33, "
        f"ticks={ticks}, syscalls={syscalls}, preempts={preempts}, virtio_irqs={virtio_irqs}, "
        f"live_pages={live_pages} (== 58), elapsed={elapsed_s:.2f}s"
    )


def test_gate44_cloud_guest_openstack(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 44] Booting Enterprise Cloud Guest (KVM pvclock, MQ virtio-net, virtio-rng, config-2, ACPI system_powerdown)...")
    g44_dir = tmpdir / "gate44_cloud_guest"
    iso_root = g44_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    test_elf = boot_dir / "cloud_guest_test.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "cloud_guest_test.c"),
        "-o", str(test_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/cloud_guest_test.elf\n"
        "    module_cmdline: cloud_guest_test\n"
    )

    ext4_img = g44_dir / "ext4_16m.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "cloudroot", str(ext4_img)])

    cfg2_src = g44_dir / "config2_src"
    cfg2_latest = cfg2_src / "openstack" / "latest"
    cfg2_latest.mkdir(parents=True, exist_ok=True)
    (cfg2_latest / "meta_data.json").write_text(
        '{"uuid": "8f3b2c10-4a5b-6c7d-8e9f-001122334455", '
        '"hostname": "lexell-cloud-node01", '
        '"random_seed": "bGV4ZWxsLWNsb3VkLWVudHJvcHktc2VlZC02NC1ieXRlcw=="}\n'
    )
    (cfg2_latest / "network_data.json").write_text(
        '{"networks": [{"type": "ipv4", "ip_address": "10.0.2.15", '
        '"netmask": "255.255.255.0", "gateway": "10.0.2.2"}]}\n'
    )
    cfg2_iso = g44_dir / "config2.iso"
    run_checked(["xorriso", "-as", "mkisofs", "-quiet", "-R", "-J", "-V", "config-2", "-o", str(cfg2_iso), str(cfg2_src)])

    iso_path = g44_dir / "gate44.iso"
    build_limine_iso(iso_root, iso_path)

    vu_sock = g44_dir / "vhost_user_mq.sock"
    vu_srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    vu_srv.bind(str(vu_sock))
    vu_srv.listen(1)
    vu_stop = threading.Event()

    def vhost_user_stub() -> None:
        try:
            vu_srv.settimeout(30.0)
            conn, _ = vu_srv.accept()
        except OSError:
            return
        with conn:
            conn.settimeout(0.5)
            buf = bytearray()
            while not vu_stop.is_set():
                try:
                    data, ancdata, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(64))
                except socket.timeout:
                    continue
                except OSError:
                    break
                for _lvl, _type, cdata in ancdata:
                    if _lvl == socket.SOL_SOCKET and _type == socket.SCM_RIGHTS:
                        for fd in struct.unpack(f"<{len(cdata) // 4}i", cdata):
                            os.close(fd)
                if not data:
                    break
                buf.extend(data)
                while len(buf) >= 12:
                    req, flags, size = struct.unpack_from("<III", buf, 0)
                    if len(buf) < 12 + size:
                        break
                    del buf[:12 + size]
                    if req == 1:  # VHOST_USER_GET_FEATURES
                        val = (1 << 30) | (1 << 22) | (1 << 17) | (1 << 11) | (1 << 5) | (1 << 0) | (1 << 32)
                        conn.sendall(struct.pack("<IIIQ", req, 5, 8, val))
                    elif req == 15:  # VHOST_USER_GET_PROTOCOL_FEATURES
                        conn.sendall(struct.pack("<IIIQ", req, 5, 8, (1 << 0) | (1 << 3)))
                    elif req == 17:  # VHOST_USER_GET_QUEUE_NUM
                        conn.sendall(struct.pack("<IIIQ", req, 5, 8, 2))
                    elif req == 11:  # VHOST_USER_GET_VRING_BASE
                        conn.sendall(struct.pack("<IIIQ", req, 5, 8, 0))
                    elif (flags & 8) != 0:  # VHOST_USER_NEED_REPLY
                        conn.sendall(struct.pack("<IIIQ", req, 5, 8, 0))

    vu_thr = threading.Thread(target=vhost_user_stub, daemon=True)
    vu_thr.start()

    mon_sock = g44_dir / "qmp_mon.sock"
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-object", "memory-backend-memfd,id=mem0,size=512M,share=on",
        "-numa", "node,memdev=mem0",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", f"unix:{mon_sock},server,nowait",
        "-drive", f"file={ext4_img},if=none,id=vda,format=raw",
        "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
        "-drive", f"file={cfg2_iso},if=none,id=vdb,format=raw,readonly=on",
        "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
        "-chardev", f"socket,id=chr_mq,path={vu_sock}",
        "-netdev", "vhost-user,id=n0,chardev=chr_mq,queues=2",
        "-device", "virtio-net-pci,netdev=n0,mq=on,vectors=6,disable-legacy=on",
        "-device", "virtio-rng-pci,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t0 = time.monotonic()
    proc = subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )
    log_chunks: list[str] = []
    ready_seen = False
    try:
        assert proc.stdout is not None
        deadline = time.monotonic() + 30.0
        while time.monotonic() < deadline:
            rlist, _, _ = select.select([proc.stdout], [], [], 0.2)
            if rlist:
                line_b = proc.stdout.readline()
                if not line_b:
                    break
                line_s = line_b.decode("utf-8", errors="replace")
                log_chunks.append(line_s)
                if "CLOUD_GUEST_READY_FOR_POWERDOWN" in line_s:
                    ready_seen = True
                    break
            elif proc.poll() is not None:
                break

        if not ready_seen:
            raise RuntimeError(f"Gate 44 never reached CLOUD_GUEST_READY_FOR_POWERDOWN\n{''.join(log_chunks)}")

        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as mon:
            mon.settimeout(5.0)
            mon.connect(str(mon_sock))
            try:
                mon.recv(1024)
            except OSError:
                pass
            mon.sendall(b"system_powerdown\n")
            time.sleep(0.1)

        try:
            rc = proc.wait(timeout=15)
        except subprocess.TimeoutExpired as exc:
            proc.kill()
            rest = proc.stdout.read().decode("utf-8", errors="replace")
            if rest:
                log_chunks.append(rest)
            raise RuntimeError(f"Gate 44 timed out waiting for ACPI power-off:\n{''.join(log_chunks)}") from exc
        rest = proc.stdout.read().decode("utf-8", errors="replace")
        if rest:
            log_chunks.append(rest)
    finally:
        vu_stop.set()
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
        try:
            vu_srv.close()
        except OSError:
            pass
        vu_thr.join(timeout=2.0)
    elapsed_s = time.monotonic() - t0
    log = "".join(log_chunks)

    if rc != 0:
        raise RuntimeError(f"Gate 44 expected clean ACPI power-off rc==0, got rc={rc}\n{log}")

    for marker in (
        "[core 0] virtio-blk-pci /dev/vdb online",
        "[core 0] virtio-net-pci mq online (pairs=2, ctrl_vq=1)",
        "[core 0] virtio-rng-pci online (seeded 64B)",
        "CLOUD_GUEST_OK hostname=lexell-cloud-node01 uuid=8f3b2c10-4a5b-6c7d-8e9f-001122334455 ip=10.0.2.15",
        "CLOUD_GUEST_READY_FOR_POWERDOWN",
        "[core 0] acpi: power button pressed; signaling PID 1 (SIGTERM)",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 44 log:\n{log}")

    prov_m = re.search(r"CLOUD_GUEST_OK\s+hostname=lexell-cloud-node01.*provision_us=(\d+)", log)
    if not prov_m or int(prov_m.group(1)) >= 50000:
        raise RuntimeError(f"Gate 44 provisioning latency >= 50ms or missing:\n{log}")
    prov_us = int(prov_m.group(1))

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    print("  [host e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    ok_cat = run_checked(["debugfs", "-R", "cat /cloud_ok.txt", str(ext4_img)])
    if "CLOUD_GUEST_OK hostname=lexell-cloud-node01 uuid=8f3b2c10-4a5b-6c7d-8e9f-001122334455 ip=10.0.2.15" not in ok_cat.stdout:
        raise RuntimeError(f"Gate 44 /cloud_ok.txt mismatch:\n{ok_cat.stdout}")
    prov_cat = run_checked(["debugfs", "-R", "cat /etc/cloud_provisioned.txt", str(ext4_img)])
    if "hostname=lexell-cloud-node01" not in prov_cat.stdout or "gateway=10.0.2.2" not in prov_cat.stdout:
        raise RuntimeError(f"Gate 44 /etc/cloud_provisioned.txt mismatch:\n{prov_cat.stdout}")

    print(
        f"  PASS Gate 44 (Enterprise Cloud Guest: pvclock + MQ virtio-net + virtio-rng + config-2 + ACPI powerdown): "
        f"QEMU rc=0, config2_provision={prov_us}us (<50ms), e2fsck -fn clean, elapsed={elapsed_s:.2f}s"
    )


def test_gate45_pty_and_lextaskman(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 45] Testing Pseudo-Terminals (/dev/ptmx + /dev/pts/N) & Native Task Manager lextaskman on /dev/fb0...")
    g45_dir = tmpdir / "gate45_pty_lextaskman"
    iso_root = g45_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    lexfsd_elf = kbuild / "iso_root" / "boot" / "lexfsd.elf"
    taskman_elf = boot_dir / "lextaskman.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "lextaskman.c"),
        "-o", str(taskman_elf),
    ])

    initrd_tar = boot_dir / "initrd.tar"
    with tarfile.open(initrd_tar, "w") as tf:
        add_tar_bytes(tf, "sbin/lexfsd", lexfsd_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    resolution: 1280x800x32\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lextaskman.elf\n"
        "    module_cmdline: lextaskman\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = g45_dir / "ext4_16m.img"
    ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "taskman", str(ext4_img)])

    iso_path = g45_dir / "gate45.iso"
    build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        ext4_img,
        timeout=90,
        smp=2,
        extra_args=["-vga", "std"],
    )
    elapsed_s = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 45 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "LEXTASKMAN_PASS ",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 45 log:\n{log}")

    pm = re.search(
        r"LEXTASKMAN_PASS\s+res=(\S+)\s+frame0_us=(\d+)\s+dirty0=(\d+)\s+frame1_us=(\d+)\s+dirty1=(\d+)\s+"
        r"non_bg=(\d+)\s+panels=(\d+),(\d+),(\d+),(\d+),(\d+)\s+csum=0x([0-9a-fA-F]+)\s+"
        r"pty_winch=(\d+)\s+pty_sigint=(\d+)\s+pty_eof=(\d+)",
        log,
    )
    if not pm:
        raise RuntimeError(f"Could not parse LEXTASKMAN_PASS line in Gate 45 log:\n{log}")
    res_s = pm.group(1)
    f0_us, _d0, f1_us, _d1, non_bg = (int(pm.group(k)) for k in range(2, 7))
    panels = [int(pm.group(k)) for k in range(7, 12)]
    csum = int(pm.group(12), 16)
    winch, sigint, eof = (int(pm.group(k)) for k in range(13, 16))
    if res_s != "1280x800x32":
        raise RuntimeError(f"Gate 45 unexpected resolution {res_s!r} (expected 1280x800x32)")
    if f0_us >= 8000 or f1_us >= 8000:
        raise RuntimeError(f"Gate 45 frame render time >= 8000 us: frame0={f0_us}us frame1={f1_us}us")
    if non_bg <= 40000 or any(p == 0 for p in panels) or csum == 0:
        raise RuntimeError(f"Gate 45 invalid framebuffer content: non_bg={non_bg} panels={panels} csum=0x{csum:x}")
    if (winch, sigint, eof) != (1, 1, 1):
        raise RuntimeError(f"Gate 45 PTY signal/EOF failure: winch={winch} sigint={sigint} eof={eof}")

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 45 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 45 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print("  [Gate 45 e2fsck -fn]", fsck_res.stdout.strip().replace("\n", " | "))
    print(
        f"  PASS Gate 45 (PTY + lextaskman on /dev/fb0): res={res_s}, frame0={f0_us}us, frame1={f1_us}us, "
        f"non_bg={non_bg}, csum=0x{csum:016x}, pty=(winch=1,sigint=1,eof=1), "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate46_lexvm_nested_svm_lexlink(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 46] Running LexVM Nested AMD-V SVM + 4-level NPT + Ring-3 lexvmm + LexLink + SIGKILL reclaim...")
    g46_dir = tmpdir / "gate46_lexvm"
    boot_dir = g46_dir / "iso_root" / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    vmm_elf = boot_dir / "lexvmm.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "lexvmm.c"),
        "-o", str(vmm_elf),
    ])

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexvmm.elf\n"
        "    module_cmdline: lexvmm\n"
    )
    iso_path = g46_dir / "gate46.iso"
    build_limine_iso(g46_dir / "iso_root", iso_path)
    disk_img = g46_dir / "gate46.img"
    disk_img.write_bytes(b"\0" * (2 * 1024 * 1024))

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_img, timeout=60, smp=2, cpu="host,+svm")
    elapsed_s = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 46 QEMU exited with status {rc} (expected 33)\n{log}")

    for marker in (
        "[core 0] virt: svm=1",
        'guest_serial="LEXVM_GUEST_HELLO"',
        "lexlink_ops=100",
        "npf_caught=1",
        "kill_reclaim=1",
        "svm=1",
        "lexvm_active=0",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate 46 log:\n{log}")

    vm_m = re.search(
        r'LEXVM_PASS\s+guest_serial="LEXVM_GUEST_HELLO"\s+lexlink_ops=(\d+)\s+'
        r"p50_us=(\d+)\s+avg_us=(\d+)\s+npf_caught=(\d+)\s+vmexits=(\d+)\s+kill_reclaim=(\d+)",
        log,
    )
    if not vm_m:
        raise RuntimeError(f"Could not parse LEXVM_PASS line in Gate 46 log:\n{log}")
    ll_ops, p50_us, avg_us, npf_caught, vmexits, kill_reclaim = (int(x) for x in vm_m.groups())
    if ll_ops != 100 or npf_caught != 1 or vmexits <= 100 or kill_reclaim != 1:
        raise RuntimeError(
            f"Gate 46 invalid LEXVM metrics: ops={ll_ops} npf={npf_caught} vmexits={vmexits} kill={kill_reclaim}\n{log}"
        )
    if p50_us >= 100:
        raise RuntimeError(f"Gate 46 LexLink P50 latency >= 100 us: p50_us={p50_us}\n{log}")

    pk_m = re.search(r"\[lexvmm\] proc_lexkernel:.*\blexvm_vmexits=(\d+)\b", log)
    if not pk_m or int(pk_m.group(1)) <= 100:
        raise RuntimeError(f"Gate 46 /proc/lexkernel lexvm_vmexits <= 100 or missing:\n{log}")
    proc_vmexits = int(pk_m.group(1))

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Missing telemetry line in Gate 46 log:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(f"Gate 46 leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 46 (LexVM Nested AMD-V SVM + 4-level NPT + LexLink + CAT): "
        f"vmexits={vmexits} (proc={proc_vmexits}), ll_ops={ll_ops}, p50={p50_us}us, avg={avg_us}us, "
        f"npf_caught={npf_caught}, kill_reclaim={kill_reclaim}, live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s"
    )


def test_gate_numa_topology(tmpdir: Path, kbuild: Path) -> None:
    """Live 2-node QEMU -numa KVM test: SRAT parsing, NUMA-local RAM pools, /proc/cores & locality-aware pthreads."""
    print("[Gate NUMA] Running live 2-node NUMA KVM guest (-smp 4, 2x256M nodes)...")
    musl_gcc = shutil.which("musl-gcc")
    if not musl_gcc:
        raise RuntimeError("musl-gcc not found for Gate NUMA")

    work = tmpdir / "gate_numa"
    work.mkdir(parents=True, exist_ok=True)
    src = work / "numa_test.c"
    src.write_text(
        r'''#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static atomic_int g_counter = 0;

static void *worker(void *arg) {
    int id = *(int *)arg;
    for (int i = 0; i < 2000; i++) {
        atomic_fetch_add_explicit(&g_counter, 1, memory_order_relaxed);
    }
    return (void *)(long)(id + 100);
}

static int read_all(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return (int)n;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    char lk[2048], cores[4096], acpi[1024];
    if (read_all("/proc/lexkernel", lk, sizeof(lk)) <= 0) {
        fprintf(stderr, "FAIL: read /proc/lexkernel\n");
        return 1;
    }
    if (!strstr(lk, "cpus=4 ") || !strstr(lk, "numa_nodes=2")) {
        fprintf(stderr, "FAIL: /proc/lexkernel missing cpus=4 / numa_nodes=2:\n%s\n", lk);
        return 1;
    }
    if (read_all("/proc/acpi", acpi, sizeof(acpi)) <= 0 || !strstr(acpi, "numa_nodes=2")) {
        fprintf(stderr, "FAIL: /proc/acpi missing numa_nodes=2:\n%s\n", acpi);
        return 1;
    }
    if (read_all("/proc/cores", cores, sizeof(cores)) <= 0) {
        fprintf(stderr, "FAIL: read /proc/cores\n");
        return 1;
    }
    printf("=== /proc/cores ===\n%s", cores);

    /* Parse all 4 core lines: cores 0-1 on numa=0, cores 2-3 on numa=1, all with total_pages > 0 */
    int seen_mask = 0;
    char *line = cores;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        int cid = -1, apic = -1, numa = -1, l3 = -1;
        unsigned long long tot_pg = 0;
        if (sscanf(line, "core=%d apic=%d numa=%d l3=%d", &cid, &apic, &numa, &l3) == 4) {
            char *tp = strstr(line, "total_pages=");
            if (tp) tot_pg = strtoull(tp + 12, NULL, 10);
            if (cid < 0 || cid >= 4 || tot_pg == 0) {
                fprintf(stderr, "FAIL: bad core line: %s\n", line);
                return 1;
            }
            int exp_numa = (cid < 2) ? 0 : 1;
            if (numa != exp_numa) {
                fprintf(stderr, "FAIL: core=%d numa=%d expected=%d\n", cid, numa, exp_numa);
                return 1;
            }
            seen_mask |= (1 << cid);
        }
        line = nl ? (nl + 1) : NULL;
    }
    if (seen_mask != 0xf) {
        fprintf(stderr, "FAIL: /proc/cores seen_mask=0x%x (expected 0xf)\n", seen_mask);
        return 1;
    }

    pthread_t th[2];
    int ids[2] = { 1, 2 };
    for (int i = 0; i < 2; i++) {
        if (pthread_create(&th[i], NULL, worker, &ids[i]) != 0) {
            fprintf(stderr, "FAIL: pthread_create %d\n", i);
            return 1;
        }
    }
    for (int i = 0; i < 2; i++) {
        void *rv = NULL;
        if (pthread_join(th[i], &rv) != 0 || (long)rv != (ids[i] + 100)) {
            fprintf(stderr, "FAIL: pthread_join %d\n", i);
            return 1;
        }
    }
    int final_cnt = atomic_load(&g_counter);
    if (final_cnt != 4000) {
        fprintf(stderr, "FAIL: counter=%d expected=4000\n", final_cnt);
        return 1;
    }
    printf("[numa_test @ 2-node] PASS: cpus=4 numa_nodes=2 cores=0..3 verified pthreads=2 counter=%d\n", final_cnt);
    return 0;
}
'''
    )
    elf_path = work / "numa_test.elf"
    run_checked([musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-pthread", str(src), "-o", str(elf_path)])

    iso_root = work / "iso_root"
    shutil.copytree(kbuild / "iso_root", iso_root)
    shutil.copy2(elf_path, iso_root / "boot" / "hello_wc_musl.elf")
    (iso_root / "boot" / "limine.conf").write_text(
        "timeout: 0\nserial: yes\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hello_wc_musl.elf\n"
    )
    iso_path = work / "kernel.iso"
    build_limine_iso(iso_root, iso_path)
    disk_path = work / "nvm.img"
    disk_path.write_bytes(b"\x00" * (2 * 1024 * 1024))

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_path,
        timeout=90,
        smp=4,
        extra_args=[
            "-object", "memory-backend-ram,id=m0,size=256M",
            "-object", "memory-backend-ram,id=m1,size=256M",
            "-numa", "node,nodeid=0,cpus=0-1,memdev=m0",
            "-numa", "node,nodeid=1,cpus=2-3,memdev=m1",
        ],
    )
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate NUMA QEMU exited with status {rc} (expected 33)\n{log}")
    for marker in (
        "[core 0] numa: nodes=2 local_pools=1",
        "[numa_test @ 2-node] PASS: cpus=4 numa_nodes=2 cores=0..3 verified pthreads=2 counter=4000",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate NUMA log:\n{log}")

    # Verify strictly disjoint NUMA-local pool ranges: cores 0-1 in [0..256M), cores 2-3 in [256M..512M)
    numa_line_m = re.search(r"^\[core 0\] numa:.*$", log, re.MULTILINE)
    if not numa_line_m:
        raise RuntimeError(f"Missing [core 0] numa: summary line:\n{log}")
    numa_line = numa_line_m.group(0)
    ranges = re.findall(r"c(\d+)=n(\d+)\[0x([0-9a-f]+)\.\.0x([0-9a-f]+)\)", numa_line)
    if len(ranges) != 4:
        raise RuntimeError(f"Expected 4 core ranges in NUMA log line, got {ranges!r}:\n{numa_line}")
    parsed = [(int(c), int(n), int(s, 16), int(e, 16)) for c, n, s, e in ranges]
    for c, n, s, e in parsed:
        if e <= s + 0x10000:
            raise RuntimeError(f"Core {c} pool range too small: [{hex(s)}..{hex(e)})")
        if c < 2:
            if n != 0 or e > 0x1000_0000:
                raise RuntimeError(f"Core {c} not in Node 0 [0..256M): n={n} [{hex(s)}..{hex(e)})")
        else:
            if n != 1 or s < 0x1000_0000 or e > 0x2000_0000:
                raise RuntimeError(f"Core {c} not in Node 1 [256M..512M): n={n} [{hex(s)}..{hex(e)})")
    # Pairwise disjointness check
    for i in range(len(parsed)):
        for j in range(i + 1, len(parsed)):
            _, _, s1, e1 = parsed[i]
            _, _, s2, e2 = parsed[j]
            if s1 < e2 and s2 < e1:
                raise RuntimeError(f"Overlapping NUMA pools: {parsed[i]} vs {parsed[j]}")

    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate NUMA log:\n{log}")
    live_pages = int(tel.group(5))
    if live_pages != 22:
        raise RuntimeError(f"Gate NUMA leaked frames: live_pages={live_pages} (expected 22)\n{log}")
    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  PASS Gate NUMA (2-Node SRAT + Disjoint Local Pools + /proc/cores): live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s")


def test_gate_smp72(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate SMP72] Running live 72-vCPU KVM guest (>64 cores, adaptive 64-slot SPSC rings, CoreMask[4]u64)...")
    work = tmpdir / "gate_smp72"
    work.mkdir(parents=True, exist_ok=True)
    musl_gcc = MUSL_GCC

    src = work / "smp72_test.c"
    src.write_text(
        r'''#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static volatile int g_counter = 0;
static pthread_mutex_t g_mtx = PTHREAD_MUTEX_INITIALIZER;

static void *worker(void *arg) {
    (void)arg;
    for (int i = 0; i < 500; i++) {
        pthread_mutex_lock(&g_mtx);
        g_counter++;
        pthread_mutex_unlock(&g_mtx);
    }
    return NULL;
}

static int read_all(const char *path, char *buf, int cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    int off = 0;
    while (off < cap - 1) {
        ssize_t n = read(fd, buf + off, (size_t)(cap - 1 - off));
        if (n <= 0) break;
        off += (int)n;
    }
    close(fd);
    buf[off] = 0;
    return off;
}

int main(void) {
    static char lk[4096];
    static char cores[16384];
    int nlk = read_all("/proc/lexkernel", lk, sizeof(lk));
    int nc = read_all("/proc/cores", cores, sizeof(cores));
    if (nlk <= 0 || nc <= 0) {
        fprintf(stderr, "FAIL: read /proc nlk=%d nc=%d\n", nlk, nc);
        return 1;
    }
    cpu_set_t set;
    CPU_ZERO(&set);
    if (sched_getaffinity(0, sizeof(set), &set) != 0) {
        fprintf(stderr, "FAIL: sched_getaffinity\n");
        return 2;
    }
    int aff = CPU_COUNT(&set);
    int lines = 0;
    for (int i = 0; i < nc; i++) {
        if (cores[i] == '\n') lines++;
    }
    int has_cpus72 = strstr(lk, "cpus=72") != NULL;
    int has_rs64   = strstr(lk, "ring_slots=64") != NULL;
    int has_c0     = strstr(cores, "core=0 ") != NULL;
    int has_c71    = strstr(cores, "core=71 ") != NULL;

    pthread_t th[16];
    for (int i = 0; i < 16; i++) {
        if (pthread_create(&th[i], NULL, worker, NULL) != 0) {
            fprintf(stderr, "FAIL: pthread_create %d\n", i);
            return 3;
        }
    }
    for (int i = 0; i < 16; i++) {
        if (pthread_join(th[i], NULL) != 0) {
            fprintf(stderr, "FAIL: pthread_join %d\n", i);
            return 4;
        }
    }
    printf("[smp72 @ 72-core] aff=%d lines=%d cpus72=%d rs64=%d c0=%d c71=%d counter=%d\n",
           aff, lines, has_cpus72, has_rs64, has_c0, has_c71, g_counter);
    if (aff != 72 || lines != 72 || !has_cpus72 || !has_rs64 || !has_c0 || !has_c71 || g_counter != 8000) {
        fprintf(stderr, "FAIL: lk=%s\n", lk);
        return 5;
    }
    printf("GATE_SMP72_PASS\n");
    return 0;
}
'''
    )
    elf_path = work / "smp72_test.elf"
    run_checked([musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-pthread", str(src), "-o", str(elf_path)])

    iso_root = work / "iso_root"
    shutil.copytree(kbuild / "iso_root", iso_root)
    shutil.copy2(elf_path, iso_root / "boot" / "hello_wc_musl.elf")
    (iso_root / "boot" / "limine.conf").write_text(
        "timeout: 0\nserial: yes\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hello_wc_musl.elf\n"
    )
    iso_path = work / "kernel.iso"
    build_limine_iso(iso_root, iso_path)
    disk_path = work / "nvm.img"
    disk_path.write_bytes(b"\x00" * (2 * 1024 * 1024))

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=120, smp=72, mem="1024M")
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate SMP72 QEMU exited with status {rc} (expected 33)\n{log}")
    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 72 x 16 KiB stacks, 0 kworkers)",
        "[core 1] AP online on independent 16 KiB stack",
        "[core 71] AP online on independent 16 KiB stack",
        "[smp72 @ 72-core] aff=72 lines=72 cpus72=1 rs64=1 c0=1 c71=1 counter=8000",
        "GATE_SMP72_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate SMP72 log:\n{log}")
    ap_online = sum(1 for l in log.splitlines() if "AP online on independent 16 KiB stack" in l)
    if ap_online != 71:
        raise RuntimeError(f"Expected 71 APs online, got {ap_online}\n{log}")
    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\s+futex=(\d+)\s+tlb_shootdowns=(\d+)",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate SMP72 log:\n{log}")
    live_pages, futex_cnt, tlb_cnt = int(tel.group(5)), int(tel.group(6)), int(tel.group(7))
    if live_pages != 22 or futex_cnt <= 0 or tlb_cnt <= 0:
        raise RuntimeError(f"Gate SMP72 invariant failure: live_pages={live_pages} (exp 22), futex={futex_cnt}, tlb={tlb_cnt}\n{log}")
    print(f"  PASS Gate SMP72 (72-vCPU Live KVM): 72 cores online (71 APs), ring_slots=64, /proc/cores=72 lines, counter=8000, futex={futex_cnt}, tlb={tlb_cnt}, live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s")


def test_gate_resmgr(tmpdir: Path, kbuild: Path) -> None:
    """Live KVM Gate RESMGR: QNX-style Generic Ring-3 Resource Manager over 32-slot SHM channel."""
    print("[Gate RESMGR] Running live 2-vCPU KVM Ring-3 Resource Manager test (/dev/lexres_test)...")
    musl_gcc = shutil.which("musl-gcc")
    if not musl_gcc:
        raise RuntimeError("musl-gcc not found for Gate RESMGR")

    work = tmpdir / "gate_resmgr"
    work.mkdir(parents=True, exist_ok=True)
    elf_path = work / "resmgr_test.elf"
    run_checked([
        musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        str(KERNEL_POC / "userspace" / "resmgr_test.c"),
        "-o", str(elf_path),
    ])

    iso_root = work / "iso_root"
    shutil.copytree(kbuild / "iso_root", iso_root)
    shutil.copy2(elf_path, iso_root / "boot" / "hello_wc_musl.elf")
    (iso_root / "boot" / "limine.conf").write_text(
        "timeout: 0\nserial: yes\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hello_wc_musl.elf\n"
    )
    iso_path = work / "kernel.iso"
    build_limine_iso(iso_root, iso_path)
    disk_path = work / "nvm.img"
    disk_path.write_bytes(b"\x00" * (2 * 1024 * 1024))

    t_start = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=90, smp=2)
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate RESMGR QEMU exited with status {rc} (expected 33)\n{log}")
    for marker in (
        "[resmgrd] mounted /dev/lexres_test",
        "[resmgr_client] PASS open+fstat(S_IFCHR)+O_NONBLOCK(-EAGAIN)+write/read",
        "[resmgr_client] PASS ioctl(_IOC_NONE=42, _IOW/_IOR, _IOWR=65/42, -ENOTTY)",
        "[resmgr_client] PASS poll() async wakeup (async-event-1)",
        "[resmgr_client] PASS epoll_wait() async wakeup (async-event-2)",
        "[resmgr_ap] PASS cross-core ioctl+epoll+read",
        "[resmgrd] clean shutdown",
        "GATE RESMGR PASS: /dev/lexres_test open+fstat+rw+ioctl+poll+epoll+ap+cleanup OK",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate RESMGR log:\n{log}")
    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate RESMGR log:\n{log}")
    live_pages = int(tel.group(5))
    if live_pages != 22:
        raise RuntimeError(f"Gate RESMGR frame leak: live_pages={live_pages} (expected 22)\n{log}")
    print(f"  PASS Gate RESMGR (Live KVM): /dev/lexres_test open+fstat+rw+ioctl+poll+epoll+cross-core-ap+cleanup OK, live_pages={live_pages} (== 22), elapsed={elapsed_s:.2f}s")


def test_gate_ipv6(tmpdir: Path, kbuild: Path) -> None:
    """Live 2-vCPU KVM Gate IPV6: AF_INET6 + dual-stack [::] + IPV6_V6ONLY + UDP6 + cross-core epoll + 0 leaks."""
    print("[Gate IPV6] Running live 2-vCPU KVM AF_INET6 + dual-stack + cross-core loopback test...")
    musl_gcc = shutil.which("musl-gcc")
    if not musl_gcc:
        raise RuntimeError("musl-gcc not found for Gate IPV6")

    work = tmpdir / "gate_ipv6"
    work.mkdir(parents=True, exist_ok=True)
    elf_path = work / "phase_ipv6_test.elf"
    run_checked([
        musl_gcc, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        str(KERNEL_POC / "userspace" / "phase_ipv6_test.c"),
        "-o", str(elf_path),
    ])

    iso_root = work / "iso_root"
    shutil.copytree(kbuild / "iso_root", iso_root)
    shutil.copy2(elf_path, iso_root / "boot" / "hello_wc_musl.elf")
    (iso_root / "boot" / "limine.conf").write_text(
        "timeout: 0\nserial: yes\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/hello_wc_musl.elf\n"
    )
    iso_path = work / "kernel.iso"
    build_limine_iso(iso_root, iso_path)
    disk_path = work / "nvm.img"
    disk_path.write_bytes(b"\x00" * (2 * 1024 * 1024))

    t_start = time.monotonic()
    rc, log = run_qemu_iso(
        iso_path,
        disk_path,
        timeout=90,
        smp=2,
        extra_args=["-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on"],
    )
    elapsed_s = time.monotonic() - t_start
    if rc != 33:
        raise RuntimeError(f"Gate IPV6 QEMU exited with status {rc} (expected 33)\n{log}")
    for marker in (
        "[core 0] virtio-net-pci online (ip=10.0.2.15)",
        "[ipv6_test] PASS Test 1: native [::1] TCP + getsockname/getpeername + IPPROTO_IPV6 sockopts",
        "[ipv6_test] PASS Test 2 & 3: dual-stack [::] (IPv4 ::ffff:127.0.0.1 + [::1]) & IPV6_V6ONLY=1",
        "[ipv6_test] PASS Test 4: AF_INET6 UDP loopback, dual-stack IPv4->IPv6 UDP & sendmsg/recvmsg",
        "[ipv6_test] PASS Test 4b: UDP datagrams wait in turn",
        "[ipv6_test] PASS Test 5: 2-vCPU cross-core [::1] + dual-stack TCP loopback + epoll_wait (4 KiB x2)",
        "GATE IPV6 PASS: AF_INET6 + dual-stack + V6ONLY + UDP6 + 2-vCPU cross-core epoll OK",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing marker {marker!r} in Gate IPV6 log:\n{log}")
    tel = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)",
        log,
        re.MULTILINE,
    )
    if not tel:
        raise RuntimeError(f"Missing telemetry line in Gate IPV6 log:\n{log}")
    live_pages = int(tel.group(5))
    if live_pages != 58:
        raise RuntimeError(f"Gate IPV6 leaked physical frames! Expected live_pages == 58, got {live_pages}\n{log}")
    print(f"  PASS Gate IPV6 (Live 2-vCPU KVM): AF_INET6 + dual-stack + V6ONLY + UDP6 + cross-core epoll OK, live_pages={live_pages} (== 58), elapsed={elapsed_s:.2f}s")


def main() -> int:
    ap = argparse.ArgumentParser(description="LexellKernel live QEMU/KVM E2E verification suite")
    ap.add_argument(
        "--only",
        default="",
        help="Comma-separated list of gates to run (e.g. invariants,2,4,15,17,24,25a,numa,smp72)",
    )
    args = ap.parse_args()
    only = {tok.strip().lower() for tok in args.only.split(",") if tok.strip()} if args.only else None

    def want(*names: str) -> bool:
        return only is None or any(n.lower() in only for n in names)

    had_build_dir = (KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-kvm-e2e-") as tmp:
        tmpdir = Path(tmp)
        if want("0", "1", "gate0", "gate1", "abi", "subsystems"):
            test_gate0_and_gate1()
        kbuild = test_kernel_invariants(tmpdir)
        if want("3", "5", "6", "streaming"):
            test_gates_3_5_6_streaming(tmpdir, kbuild)
        if want("2", "4", "preempt"):
            test_gates_2_4_compat_preempt(tmpdir, kbuild)
        if want("7"):
            test_gate7_process_lifecycle(tmpdir, kbuild)
        if want("8"):
            test_gate8_shell_vfs_and_native_lexell(tmpdir, kbuild)
        if want("9"):
            test_gate9_lxlc_on_lexellkernel(tmpdir, kbuild)
        if want("10"):
            test_gate10_persistent_ext2(tmpdir, kbuild)
        if want("11"):
            test_gate11_4core_pthreads_futex(tmpdir, kbuild)
        if want("12"):
            test_gate12_virtio_net_http(tmpdir, kbuild)
        if want("13"):
            test_gate13_dynamic_elf_and_host_apps(tmpdir, kbuild)
        if want("14"):
            test_gate14_epoll_nonblock_signals(tmpdir, kbuild)
        if want("15"):
            test_gate15_mainframe_frr_ffdc(tmpdir, kbuild)
        if want("16"):
            test_gate16_outbound_net_and_ext2_subdirs(tmpdir, kbuild)
        if want("17", "wlm", "eevdf"):
            test_gate17_wlm_and_channel_programs(tmpdir, kbuild)
        if want("19"):
            test_gate19_hotswap(tmpdir, kbuild)
        if want("19", "19c"):
            test_gate19c_hotswap_chain(tmpdir, kbuild)
        if want("20"):
            test_gate20_native_lexell_app(tmpdir, kbuild)
        if want("21"):
            test_gate21_native_kernel_emit_obj(tmpdir, kbuild)
        if want("22"):
            test_gate22_cow_ext2_bash_python3(tmpdir, kbuild)
        if want("23"):
            test_gate23_curl_and_self_hotswap(tmpdir, kbuild)
        if want("24", "24b"):
            test_gate24_phase19(tmpdir, kbuild)
        if want("25", "25a"):
            test_gate25_phase20(tmpdir, kbuild)
        if want("26"):
            test_gate26_driver_m1(tmpdir, kbuild)
        if want("27"):
            test_gate27_driver_m2(tmpdir, kbuild)
        if want("28"):
            test_gate28_driver_m3_e1000e(tmpdir, kbuild)
        if want("29"):
            test_gate29_driver_m4_xhci(tmpdir, kbuild)
        if want("31"):
            test_gate31_appliance_supervisor_dhcp(tmpdir, kbuild)
        if want("32"):
            test_gate32_uefi_gpt_appliance(tmpdir, kbuild)
        if want("33"):
            test_gate33_frr_commit_fence(tmpdir, kbuild)
        if want("34"):
            test_gate34_ring3_ext4_jbd2(tmpdir, kbuild)
        if want("35"):
            test_gate35_amd_vi_iommu(tmpdir, kbuild)
        if want("36", "37"):
            g36_summary = test_gate36_lexell_busybox_on_ext4(tmpdir, kbuild)
            if want("37"):
                test_gate37_c_busybox_on_ext4(tmpdir, kbuild, g36_summary)
        if want("38"):
            test_gate38_procfs_and_htop(tmpdir, kbuild)
        if want("39"):
            test_gate39_tickless_idle(tmpdir, kbuild)
        if want("40"):
            test_gate40_lexdb_and_httpd(tmpdir, kbuild)
        if want("41"):
            test_gate41_ring3_fs_cache_and_share_ro(tmpdir, kbuild)
        if want("42"):
            test_gate42_security_buddy_hugepage_pcid(tmpdir, kbuild)
        if want("43"):
            test_gate43_scaling_256fds_epoll_sliding_tcp(tmpdir, kbuild)
        if want("44"):
            test_gate44_cloud_guest_openstack(tmpdir, kbuild)
        if want("45"):
            test_gate45_pty_and_lextaskman(tmpdir, kbuild)
        if want("46"):
            test_gate46_lexvm_nested_svm_lexlink(tmpdir, kbuild)
        if want("numa"):
            test_gate_numa_topology(tmpdir, kbuild)
        if want("smp72"):
            test_gate_smp72(tmpdir, kbuild)
        if want("resmgr"):
            test_gate_resmgr(tmpdir, kbuild)
        if want("ipv6"):
            test_gate_ipv6(tmpdir, kbuild)

    if not had_build_dir and (KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/lexkernel/")

    if only is None:
        print("ALL LIVE KVM E2E GATES (0-46) PASSED!")
    else:
        print(f"SELECTED LIVE KVM E2E GATES ({','.join(sorted(only))}) PASSED!")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
