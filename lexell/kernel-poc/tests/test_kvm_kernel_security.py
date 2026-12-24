#!/usr/bin/env python3
"""Phase 5A Gate: Live 2-core QEMU/KVM kernel & LexFS multi-user security E2E test."""

from __future__ import annotations

import os
from pathlib import Path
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


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-p5a-sec-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[Phase 5A] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )

        iso_root = tmpdir / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

        print("[Phase 5A] Compiling lexfsd.c and sec_probe.c (musl-gcc -static -O2 -Wall -Wextra)...")
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(boot_dir / "lexfsd.elf"),
        ])
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(KERNEL_POC / "userspace" / "sec_probe.c"),
            "-o", str(boot_dir / "sec_probe.elf"),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/sec_probe.elf\n"
            "    module_cmdline: sec_probe\n"
        )

        ext4_img = tmpdir / "sec_ext4.img"
        ext4_img.write_bytes(b"\0" * (16 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexsec", str(ext4_img)])
        marker = tmpdir / "host_marker"
        marker.write_text("ready\n")
        run_checked(["debugfs", "-w", "-R", f"write {marker} /host_marker", str(ext4_img)])

        iso_path = tmpdir / "sec.iso"
        build_limine_iso(iso_root, iso_path)

        print("[Phase 5A] Booting 2-core QEMU/KVM security suite...")
        t0 = time.monotonic()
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
            "-cdrom", str(iso_path),
        ]
        res = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=90,
            check=False,
        )
        elapsed = time.monotonic() - t0
        log = res.stdout.replace("\r", "")
        if res.stderr.strip():
            log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

        required = [
            "[sec_probe] PASS: creds, cap drop, signals, sethostname, cross-core threads",
            "[sec_probe] PASS: Linux syscalls 450..468 return -ENOSYS; native 1452/1468 succeed",
            "[sec_probe] PASS: PR_SET_NO_NEW_PRIVS & SYS_LEXELL_SET_SANDBOX",
            "[sec_probe] PASS: VFS DAC, chown, stat uid/gid, traversal, sticky bit",
            "[sec_probe] PASS: LexFS DAC, chown, stat uid/gid, traversal, sticky bit",
            "[sec_probe] PASS: /dev/* lockdown, FD_FLAG_HW_AUTH mmap retention, /dev/pts/N isolation",
            "[sec_probe] PASS: real Unix SO_PEERCRED & path/mode DAC",
            "[sec_probe] PASS: adversarial security review regressions",
            "[sec_probe] ALL PHASE 5A SECURITY CHECKS PASSED!",
            "[core 0] process exited cleanly with status 0",
        ]
        missing = [m for m in required if m not in log]
        if res.returncode != 33 or missing:
            print(log)
            raise RuntimeError(
                f"Phase 5A security test failed (rc={res.returncode}, missing={missing})"
            )

        # Verify ext4 filesystem consistency after chown/chmod/DAC writes
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        for m in required:
            print(f"  {m}")
        print(f"PASS: Phase 5A Kernel & LexFS Multi-User Security E2E ({elapsed:.2f}s, e2fsck clean)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
