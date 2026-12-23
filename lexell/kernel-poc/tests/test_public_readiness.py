#!/usr/bin/env python3
"""Milestone 1B Gate: Writable MAP_SHARED file mmap writeback & real SYS_MSYNC on ext4/LexFS."""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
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


def run_boot(iso_path: Path, ext4_img: Path, smp: int = 2, timeout: int = 60) -> tuple[int, str, float]:
    t0 = time.monotonic()
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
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
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log, elapsed


def check_live_pages(log: str, label: str) -> int:
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 22:
        raise RuntimeError(f"{label}: expected live_pages == 22, got {live_pages}\n{log}")
    return live_pages


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-m1b-mmap-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[M1B] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )

        iso_root = tmpdir / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

        print("[M1B] Compiling lexfsd.c and public_readiness_test.c...")
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(boot_dir / "lexfsd.elf"),
        ])
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "public_readiness_test.c"),
            "-o", str(boot_dir / "public_readiness_test.elf"),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/public_readiness_test.elf\n"
            "    module_cmdline: public_readiness_test\n"
        )

        ext4_img = tmpdir / "m1b_ext4.img"
        ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm1b", str(ext4_img)])

        iso_path = tmpdir / "m1b.iso"
        build_limine_iso(iso_root, iso_path)

        print("[M1B] Boot 1: MAP_SHARED writeback, msync, munmap, child _exit, EACCES...")
        rc1, log1, elapsed1 = run_boot(iso_path, ext4_img)
        req1 = [
            "[pub_ready] PASS: msync(MS_SYNC) multi-page + partial munmap split + pread coherence",
            "[pub_ready] PASS: munmap writeback without msync + EOF writeCap preserved (256B)",
            "[pub_ready] PASS: child _exit(0) MAP_SHARED writeback visible to parent",
            "[pub_ready] PASS: writable MAP_SHARED on O_RDONLY rejected with EACCES",
            "[pub_ready] BOOT1 PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing1 = [m for m in req1 if m not in log1]
        if rc1 != 33 or missing1:
            print(log1)
            raise RuntimeError(f"M1B Boot 1 failed (rc={rc1}, missing={missing1})")
        lp1 = check_live_pages(log1, "M1B Boot 1")

        print("[M1B] Running e2fsck -fn after Boot 1...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        print("[M1B] Boot 2: Reboot persistence verification on same ext4 image...")
        rc2, log2, elapsed2 = run_boot(iso_path, ext4_img)
        req2 = [
            "[pub_ready] BOOT2 PERSIST PASS",
            "[core 0] process exited cleanly with status 0",
        ]
        missing2 = [m for m in req2 if m not in log2]
        if rc2 != 33 or missing2:
            print(log2)
            raise RuntimeError(f"M1B Boot 2 failed (rc={rc2}, missing={missing2})")
        lp2 = check_live_pages(log2, "M1B Boot 2")

        print("[M1B] Running e2fsck -fn after Boot 2...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        for m in req1[:-1]:
            print(f"  {m}")
        print(f"  [pub_ready] BOOT2 PERSIST PASS")
        print(
            f"PASS: Milestone 1B writable MAP_SHARED & msync "
            f"(boot1={elapsed1:.2f}s live_pages={lp1}, boot2={elapsed2:.2f}s live_pages={lp2}, e2fsck=0)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
