#!/usr/bin/env python3
"""Milestone 2C Gate: Hard Power-Loss Durability (QEMU SIGKILL mid-write x 3 rounds).

Boots a LexKernel VM with an ext4 disk image and power_loss_test.c.
On each of 3 randomized rounds, waits until serial prints `COMMIT <target_k>`
(after fsync(file) + rename + fsync(dir)) and immediately SIGKILLs the QEMU
process, simulating an instant power-cord pull. Reboots the exact same disk
image on each subsequent round (letting lexfsd replay JBD2) and asserts every
previously committed record 1..k is intact and byte-exact. After the final
clean boot, verifies live_pages == 22 and e2fsck -fn == 0.
"""

from __future__ import annotations

import os
from pathlib import Path
import random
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


def qemu_cmd(iso_path: Path, ext4_img: Path) -> list[str]:
    return [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "256M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]


def run_until_commit_then_kill(iso_path: Path, ext4_img: Path, expect_min_k: int, target_k: int,
                               round_idx: int, timeout: int = 60) -> tuple[int, int, str]:
    t0 = time.monotonic()
    proc = subprocess.Popen(
        qemu_cmd(iso_path, ext4_img),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    verified_k: int | None = None
    killed_at_k: int | None = None
    try:
        while True:
            if time.monotonic() - t0 > timeout:
                proc.kill()
                raise RuntimeError(f"Round {round_idx}: timeout waiting for COMMIT {target_k}\n" + "".join(lines))
            line = proc.stdout.readline()
            if not line:
                break
            clean = line.replace("\r", "")
            lines.append(clean)
            if "[pwrloss] CORRUPT" in clean or "[pwrloss] GAP" in clean or "[pwrloss] FAIL" in clean:
                proc.kill()
                raise RuntimeError(f"Round {round_idx}: durability failure:\n" + "".join(lines))
            m_ver = re.search(r"\[pwrloss\] VERIFIED_CONTIG=(\d+)", clean)
            if m_ver:
                verified_k = int(m_ver.group(1))
                if verified_k < expect_min_k:
                    proc.kill()
                    raise RuntimeError(
                        f"Round {round_idx}: lost committed records! verified={verified_k} < expected={expect_min_k}\n"
                        + "".join(lines)
                    )
            m_com = re.search(r"\[pwrloss\] COMMIT (\d+)", clean)
            if m_com:
                k = int(m_com.group(1))
                if k >= target_k:
                    killed_at_k = k
                    proc.kill()
                    break
    finally:
        proc.wait(timeout=10)
    log = "".join(lines)
    if verified_k is None or killed_at_k is None:
        raise RuntimeError(
            f"Round {round_idx}: QEMU exited early (rc={proc.returncode}, verified={verified_k}, killed_at={killed_at_k})\n{log}"
        )
    return verified_k, killed_at_k, log


def run_final_clean_boot(iso_path: Path, ext4_img: Path, expect_min_k: int, timeout: int = 90) -> tuple[int, int, str, float]:
    t0 = time.monotonic()
    res = subprocess.run(
        qemu_cmd(iso_path, ext4_img),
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
    if "[pwrloss] CORRUPT" in log or "[pwrloss] GAP" in log or "[pwrloss] FAIL" in log:
        raise RuntimeError(f"Final boot: durability failure:\n{log}")
    m_ver = re.search(r"\[pwrloss\] VERIFIED_CONTIG=(\d+)", log)
    if not m_ver:
        raise RuntimeError(f"Final boot: missing VERIFIED_CONTIG (rc={res.returncode})\n{log}")
    verified_k = int(m_ver.group(1))
    if verified_k < expect_min_k:
        raise RuntimeError(f"Final boot: lost committed records! verified={verified_k} < expected={expect_min_k}\n{log}")
    if res.returncode != 33 or "[pwrloss] ALL_DONE 60" not in log or "[core 0] process exited cleanly with status 0" not in log:
        raise RuntimeError(f"Final boot: did not exit cleanly (rc={res.returncode})\n{log}")
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Final boot: missing telemetry line\n{log}")
    live_pages = int(tel_m.group(5))
    if live_pages != 22:
        raise RuntimeError(f"Final boot: expected live_pages == 22, got {live_pages}\n{log}")
    return verified_k, live_pages, log, elapsed


def main() -> int:
    rng = random.Random(20261223)
    k1 = rng.randint(5, 16)
    k2 = rng.randint(k1 + 5, k1 + 16)
    k3 = rng.randint(k2 + 5, k2 + 16)
    targets = [k1, k2, k3]

    with tempfile.TemporaryDirectory(prefix="lexell-m2c-pwrloss-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[M2C] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )

        iso_root = tmpdir / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

        print("[M2C] Compiling lexfsd.c and power_loss_test.c...")
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(boot_dir / "lexfsd.elf"),
        ])
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "power_loss_test.c"),
            "-o", str(boot_dir / "power_loss_test.elf"),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/power_loss_test.elf\n"
            "    module_cmdline: power_loss_test\n"
        )

        ext4_img = tmpdir / "pwrloss_ext4.img"
        ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexpwrloss", str(ext4_img)])

        iso_path = tmpdir / "pwrloss.iso"
        build_limine_iso(iso_root, iso_path)

        expect_min = 0
        for ridx, target_k in enumerate(targets, start=1):
            print(f"[M2C] Round {ridx}/3: expect>={expect_min}, kill QEMU on COMMIT {target_k}...")
            verified_k, killed_at_k, log = run_until_commit_then_kill(
                iso_path, ext4_img, expect_min, target_k, ridx
            )
            replayed = re.findall(r"\[lexfsd\] jbd2: replayed [^\n]+", log)
            replay_note = f" ({replayed[0]})" if replayed else ""
            print(f"  Round {ridx}: VERIFIED_CONTIG={verified_k}, SIGKILL at COMMIT {killed_at_k}{replay_note}")
            expect_min = killed_at_k

        print(f"[M2C] Final clean boot: expect>={expect_min}, finish to 60...")
        final_ver, live_pages, final_log, elapsed = run_final_clean_boot(iso_path, ext4_img, expect_min)
        replayed = re.findall(r"\[lexfsd\] jbd2: replayed [^\n]+", final_log)
        replay_note = f" ({replayed[0]})" if replayed else ""
        print(f"  Final: VERIFIED_CONTIG={final_ver}, ALL_DONE=60{replay_note}")

        print("[M2C] Running e2fsck -fn after final clean shutdown...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        print(
            f"PASS: Milestone 2C hard power-loss durability "
            f"(rounds={targets}, final_boot={elapsed:.2f}s, live_pages={live_pages}, e2fsck=0)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
