#!/usr/bin/env python3
"""Live 4-core KVM kernel fuzzing, race-torture, and chaos verification suite for LexKernel.

Supports:
  --only fuzz[,race,chaos]   Select specific gates (default: all implemented gates)
  --seed <N>                 Deterministic PRNG seed for syscall fuzzer (default: 42)
  --kernel-build <DIR>       Optional pre-built kernel build dir (skips --link-only rebuild)
"""

from __future__ import annotations

import argparse
import io
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

FATAL_LOG_PATTERNS = (
    r"KERNEL PANIC",
    r"rt_kernel_panic",
    r"\[FFDC TAINTED\]",
    r"triple fault",
    r"unhandled exception",
    r"DOUBLE FAULT",
    r"GENERAL PROTECTION FAULT",
    r"PAGE FAULT IN KERNEL",
    r"FUZZ_FAIL",
    r"RACE_FAIL",
    r"CHAOS_FAIL",
)


def run_checked(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 120,
) -> subprocess.CompletedProcess[str]:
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


def run_qemu_iso(
    iso_path: Path,
    disk_path: Path,
    *,
    timeout: int = 60,
    smp: int = 4,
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
    try:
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
    except subprocess.TimeoutExpired as exc:
        out = (exc.stdout.decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or ""))
        err = (exc.stderr.decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or ""))
        clean_log = out.replace("\r", "")
        if err.strip():
            clean_log += "\n[qemu stderr]\n" + err.replace("\r", "")
        return -1, f"[QEMU TIMEOUT after {timeout}s]\n{clean_log}"


def add_tar_bytes(tf: tarfile.TarFile, arcname: str, data: bytes, mode: int = 0o644) -> None:
    ti = tarfile.TarInfo(name=arcname)
    ti.size = len(data)
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "root"
    ti.mtime = 0
    tf.addfile(ti, io.BytesIO(data))


def build_kernel_link_only(tmpdir: Path) -> Path:
    print("[Build] Building kernel.elf via build_and_run_qemu.sh --link-only...")
    kbuild = tmpdir / "kernel_build"
    res = run_checked(
        [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
        env={"BUILD_DIR": str(kbuild)},
    )
    for line in res.stdout.splitlines():
        if line.startswith("VERIFIED:") or line.startswith("PASS:"):
            print(f"  {line}")
    return kbuild


def assert_no_kernel_faults(log: str, gate_name: str) -> None:
    for pat in FATAL_LOG_PATTERNS:
        m = re.search(pat, log, re.IGNORECASE)
        if m:
            raise RuntimeError(
                f"{gate_name}: fatal kernel/fuzzer marker {m.group(0)!r} found in serial log!\n{log}"
            )


def test_gate_fuzz(tmpdir: Path, kbuild: Path, seed: int) -> None:
    print(f"[Gate FUZZ] Running live 4-core KVM Syscall Fuzzer (seed={seed})...")
    fuzz_dir = tmpdir / f"gate_fuzz_seed_{seed}"
    iso_root = fuzz_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

    fuzzer_elf = boot_dir / "syscall_fuzzer.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        f"-DFUZZ_SEED={seed}ULL",
        str(KERNEL_POC / "userspace" / "syscall_fuzzer.c"),
        "-o", str(fuzzer_elf),
    ])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/fuzz_seed", f"{seed}\n".encode("ascii"), 0o644)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/syscall_fuzzer.elf\n"
        "    module_cmdline: syscall_fuzzer\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_path = fuzz_dir / "disk.raw"
    disk_path.write_bytes(b"\0" * (2 * 1024 * 1024))

    iso_path = fuzz_dir / "fuzz.iso"
    build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, disk_path, timeout=20, smp=4)
    elapsed_s = time.monotonic() - t0

    if rc != 33:
        raise RuntimeError(
            f"Gate FUZZ (seed={seed}) QEMU exited with status {rc} (expected 33) in {elapsed_s:.2f}s\n{log}"
        )

    assert_no_kernel_faults(log, f"Gate FUZZ (seed={seed})")

    required_markers = (
        "[core 0] mounted ustar initramfs",
        "[core 1] AP online on independent 16 KiB stack",
        "[core 2] AP online on independent 16 KiB stack",
        "[core 3] AP online on independent 16 KiB stack",
        "[core 0] process exited cleanly with status 0",
    )
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Gate FUZZ (seed={seed}) missing marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"^\[syscall_fuzzer\] FUZZ_PASS total_ops=(\d+) bad_ptr_rejected=(\d+) workers=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not pass_m:
        raise RuntimeError(f"Gate FUZZ (seed={seed}) missing FUZZ_PASS marker:\n{log}")
    total_ops, bad_ptr_rejected, workers = (int(x) for x in pass_m.groups())
    if total_ops < 8000 or bad_ptr_rejected < 400 or workers != 4:
        raise RuntimeError(
            f"Gate FUZZ (seed={seed}) stats below floor: total_ops={total_ops}, "
            f"bad_ptr_rejected={bad_ptr_rejected}, workers={workers}\n{log}"
        )

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Gate FUZZ (seed={seed}) missing telemetry line:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate FUZZ (seed={seed}) leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}"
        )

    for line in log.splitlines():
        if any(tag in line for tag in ("[syscall_fuzzer]", "[core 0] telemetry:", "AP online")):
            print(f"  {line}")
    print(
        f"  PASS Gate FUZZ (seed={seed}): QEMU exit=33, total_ops={total_ops}, "
        f"bad_ptr_rejected={bad_ptr_rejected}, workers={workers}, "
        f"syscalls={syscalls}, preempts={preempts}, live_pages={live_pages} (== 22), "
        f"elapsed={elapsed_s:.2f}s"
    )


def ensure_lexfsd_elf(tmpdir: Path, kbuild: Path) -> Path:
    prebuilt = kbuild / "iso_root" / "boot" / "lexfsd.elf"
    if prebuilt.exists():
        return prebuilt
    out = tmpdir / "lexfsd.elf"
    if not out.exists():
        run_checked([
            MUSL_GCC, "-static", "-O2",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(out),
        ])
    return out


def test_gate_race(tmpdir: Path, kbuild: Path, seed: int) -> None:
    print(f"[Gate RACE] Running live 4-core KVM Concurrency & Mid-Syscall SIGKILL Torture (seed={seed})...")
    race_dir = tmpdir / f"gate_race_seed_{seed}"
    iso_root = race_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(ensure_lexfsd_elf(tmpdir, kbuild), boot_dir / "lexfsd.elf")

    race_elf = boot_dir / "race_torture.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        f"-DRACE_SEED={seed}ULL",
        str(KERNEL_POC / "userspace" / "race_torture.c"),
        "-o", str(race_elf),
        "-lm",
    ])

    exec_target_elf = race_dir / "exec_target.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2",
        str(KERNEL_POC / "userspace" / "exec_target.c"),
        "-o", str(exec_target_elf),
    ])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/race_seed", f"{seed}\n".encode("ascii"), 0o644)
        add_tar_bytes(tf, "bin/exec_target", exec_target_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/race_torture.elf\n"
        "    module_cmdline: race_torture\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = race_dir / "race_ext4.img"
    ext4_img.write_bytes(b"\0" * (8 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "race_ext4", str(ext4_img)])

    iso_path = race_dir / "race.iso"
    build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext4_img, timeout=30, smp=4)
    elapsed_s = time.monotonic() - t0

    if rc != 33:
        raise RuntimeError(
            f"Gate RACE (seed={seed}) QEMU exited with status {rc} (expected 33) in {elapsed_s:.2f}s\n{log}"
        )

    assert_no_kernel_faults(log, f"Gate RACE (seed={seed})")

    required_markers = (
        "[core 0] mounted ustar initramfs",
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[core 1] AP online on independent 16 KiB stack",
        "[core 2] AP online on independent 16 KiB stack",
        "[core 3] AP online on independent 16 KiB stack",
        "[core 0] process exited cleanly with status 0",
    )
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Gate RACE (seed={seed}) missing marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"^\[race_torture\] RACE_TORTURE_PASS seed=(\d+) waves=(\d+) killed=(\d+) "
        r"vm_ops=(\d+) fd_ops=(\d+) sigusr1=(\d+) cpus=(\d+) cow_waves=(\d+) "
        r"exec_ok=(\d+) lexfs_kills=(\d+) locks=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not pass_m:
        raise RuntimeError(f"Gate RACE (seed={seed}) missing RACE_TORTURE_PASS marker:\n{log}")
    (
        got_seed, waves, killed, vm_ops, fd_ops, sigusr1, cpus,
        cow_waves, exec_ok, lexfs_kills, locks,
    ) = (int(x) for x in pass_m.groups())
    if got_seed != seed or waves < 40 or killed < 160 or vm_ops < 200 or fd_ops < 200 or cpus < 2:
        raise RuntimeError(
            f"Gate RACE (seed={seed}) stats below floor: seed={got_seed} waves={waves} "
            f"killed={killed} vm_ops={vm_ops} fd_ops={fd_ops} cpus={cpus}\n{log}"
        )

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+"
        r"virtio_irqs=(\d+)\s+live_pages=(\d+)\s+futex=(\d+)\s+tlb_shootdowns=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Gate RACE (seed={seed}) missing full telemetry line:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages, futex_ops, tlb_shootdowns = (
        int(x) for x in tel_m.groups()
    )
    if tlb_shootdowns <= 0:
        raise RuntimeError(
            f"Gate RACE (seed={seed}) expected tlb_shootdowns > 0, got {tlb_shootdowns}\n{log}"
        )
    if futex_ops <= 0:
        raise RuntimeError(
            f"Gate RACE (seed={seed}) expected futex > 0, got {futex_ops}\n{log}"
        )
    if live_pages != 22:
        raise RuntimeError(
            f"Gate RACE (seed={seed}) leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}"
        )

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    fsck_summary = fsck_res.stdout.strip().replace("\n", " | ")

    for line in log.splitlines():
        if any(tag in line for tag in ("[race_torture]", "[core 0] telemetry:", "[lexfsd] mounted", "AP online")):
            print(f"  {line}")
    print(f"  [host e2fsck -fn] {fsck_summary}")
    print(
        f"  PASS Gate RACE (seed={seed}): QEMU exit=33, waves={waves}, killed={killed}, "
        f"vm_ops={vm_ops}, fd_ops={fd_ops}, sigusr1={sigusr1}, cpus={cpus}, "
        f"cow_waves={cow_waves}, exec_ok={exec_ok}, lexfs_kills={lexfs_kills}, locks={locks}, "
        f"futex={futex_ops}, tlb_shootdowns={tlb_shootdowns}, live_pages={live_pages} (== 22), "
        f"e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def test_gate_chaos(tmpdir: Path, kbuild: Path, seed: int) -> None:
    print(f"[Gate CHAOS] Running live 4-core KVM Self-Healing Chaos Agent (seed={seed})...")
    chaos_dir = tmpdir / f"gate_chaos_seed_{seed}"
    iso_root = chaos_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(ensure_lexfsd_elf(tmpdir, kbuild), boot_dir / "lexfsd.elf")

    # Build pure-Lexell lexinit supervisor to static ELF64 via lxlc --native -O
    lexinit_elf = chaos_dir / "lexinit.elf"
    run_checked(
        [
            str(LXLC),
            str(KERNEL_POC / "userspace" / "lexinit.lxl"),
            "--native", "-O",
            "-L", str(LXL_LIB),
            "-o", str(lexinit_elf),
        ],
        env={"LXL_LIB": str(LXL_LIB)},
    )

    chaos_svc_elf = chaos_dir / "chaos_svc.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(KERNEL_POC / "userspace" / "chaos_svc.c"),
        "-o", str(chaos_svc_elf),
    ])

    chaos_monkey_elf = boot_dir / "chaos_monkey.elf"
    run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
        f"-DCHAOS_SEED={seed}ULL",
        str(KERNEL_POC / "userspace" / "chaos_monkey.c"),
        "-o", str(chaos_monkey_elf),
    ])

    chaos_yaml = (
        "hostname: lexchaos\n"
        "mode: server\n"
        "guardian: true\n"
        "guardian_timeout_ms: 4000\n"
        "services:\n"
        "  - name: resmgr_svc\n"
        "    cmd: [\"/bin/chaos_svc\", \"resmgr\"]\n"
        "    respawn: true\n"
        "    qos: latency-sla\n"
        "  - name: watched_worker\n"
        "    cmd: [\"/bin/chaos_svc\", \"watched\"]\n"
        "    respawn: true\n"
        "    qos: interactive\n"
        "    watchdog_ms: 400\n"
        "    watchdog_grace_ms: 600\n"
        "  - name: http_svc\n"
        "    cmd: [\"/bin/chaos_svc\", \"http\"]\n"
        "    respawn: true\n"
        "    qos: critical\n"
    ).encode("ascii")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        add_tar_bytes(tf, "etc/chaos_seed", f"{seed}\n".encode("ascii"), 0o644)
        add_tar_bytes(tf, "etc/chaos_lexos.yaml", chaos_yaml, 0o644)
        add_tar_bytes(tf, "bin/lexinit", lexinit_elf.read_bytes(), 0o755)
        add_tar_bytes(tf, "bin/chaos_svc", chaos_svc_elf.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd\n"
        "    module_path: boot():/boot/chaos_monkey.elf\n"
        "    module_cmdline: chaos_monkey\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    ext4_img = chaos_dir / "chaos_ext4.img"
    ext4_img.write_bytes(b"\0" * (8 * 1024 * 1024))
    run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "chaos_ext4", str(ext4_img)])

    iso_path = chaos_dir / "chaos.iso"
    build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    rc, log = run_qemu_iso(iso_path, ext4_img, timeout=25, smp=4)
    elapsed_s = time.monotonic() - t0

    if rc != 33:
        raise RuntimeError(
            f"Gate CHAOS (seed={seed}) QEMU exited with status {rc} (expected 33) in {elapsed_s:.2f}s\n{log}"
        )

    assert_no_kernel_faults(log, f"Gate CHAOS (seed={seed})")

    required_markers = (
        "[core 0] mounted ustar initramfs",
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[core 1] AP online on independent 16 KiB stack",
        "[core 2] AP online on independent 16 KiB stack",
        "[core 3] AP online on independent 16 KiB stack",
        "[lexinit] watchdog timeout for watched_worker",
        "[lexinit] watchdog escalating SIGKILL for watched_worker",
        "[lexinit] guardian exited pid=",
        "[lexinit] received signal 15; shutting down",
        "[core 0] process exited cleanly with status 0",
    )
    for marker in required_markers:
        if marker not in log:
            raise RuntimeError(f"Gate CHAOS (seed={seed}) missing marker {marker!r}:\n{log}")

    pass_m = re.search(
        r"^\[chaos_monkey\] CHAOS_PASS seed=(\d+) http_ok=(\d+) resmgr_recoveries=(\d+) "
        r"wd_kills=(\d+) guardian_respawns=(\d+) segv_isolated=(\d+) ext4_files=(\d+)$",
        log,
        re.MULTILINE,
    )
    if not pass_m:
        raise RuntimeError(f"Gate CHAOS (seed={seed}) missing CHAOS_PASS marker:\n{log}")
    (
        got_seed, http_ok, resmgr_recoveries, wd_kills,
        guardian_respawns, segv_isolated, ext4_files,
    ) = (int(x) for x in pass_m.groups())
    if (
        got_seed != seed
        or http_ok < 50
        or resmgr_recoveries != 2
        or wd_kills < 1
        or guardian_respawns != 1
        or segv_isolated != 1
        or ext4_files < 10
    ):
        raise RuntimeError(
            f"Gate CHAOS (seed={seed}) stats below floor: seed={got_seed} http_ok={http_ok} "
            f"resmgr_recoveries={resmgr_recoveries} wd_kills={wd_kills} "
            f"guardian_respawns={guardian_respawns} segv_isolated={segv_isolated} "
            f"ext4_files={ext4_files}\n{log}"
        )

    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+"
        r"virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"Gate CHAOS (seed={seed}) missing telemetry line:\n{log}")
    ticks, syscalls, preempts, virtio_irqs, live_pages = (int(x) for x in tel_m.groups())
    if live_pages != 22:
        raise RuntimeError(
            f"Gate CHAOS (seed={seed}) leaked physical frames! Expected live_pages == 22, got {live_pages}\n{log}"
        )

    fsck_res = run_checked(["e2fsck", "-fn", str(ext4_img)])
    fsck_summary = fsck_res.stdout.strip().replace("\n", " | ")

    for line in log.splitlines():
        if any(tag in line for tag in ("[chaos_monkey]", "[core 0] telemetry:", "[lexfsd] mounted", "AP online")):
            print(f"  {line}")
    print(f"  [host e2fsck -fn] {fsck_summary}")
    print(
        f"  PASS Gate CHAOS (seed={seed}): QEMU exit=33, http_ok={http_ok}, "
        f"resmgr_recoveries={resmgr_recoveries}, wd_kills={wd_kills}, "
        f"guardian_respawns={guardian_respawns}, segv_isolated={segv_isolated}, "
        f"ext4_files={ext4_files}, syscalls={syscalls}, preempts={preempts}, "
        f"live_pages={live_pages} (== 22), e2fsck=0, elapsed={elapsed_s:.2f}s"
    )


def main() -> int:
    ap = argparse.ArgumentParser(
        description="LexKernel live 4-core KVM syscall fuzzer, race-torture & chaos suite"
    )
    ap.add_argument(
        "--only",
        default="fuzz,race,chaos",
        help="Comma-separated list of gates to run (e.g. fuzz,race,chaos)",
    )
    ap.add_argument(
        "--seed",
        type=int,
        default=42,
        help="Deterministic PRNG seed for syscall fuzzer, race torture & chaos agent (default: 42)",
    )
    ap.add_argument(
        "--kernel-build",
        default="",
        help="Optional existing kernel build directory containing iso_root/boot/kernel.elf",
    )
    args = ap.parse_args()

    only = {tok.strip().lower() for tok in args.only.split(",") if tok.strip()}
    known = {"fuzz", "race", "chaos"}
    unknown = only - known
    if unknown:
        print(f"ERROR: unknown gate(s): {', '.join(sorted(unknown))} (available: {', '.join(sorted(known))})", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="lexell-fuzz-chaos-") as tmp:
        tmpdir = Path(tmp)
        kbuild = Path(args.kernel_build) if args.kernel_build else build_kernel_link_only(tmpdir)
        if "fuzz" in only:
            test_gate_fuzz(tmpdir, kbuild, args.seed)
        if "race" in only:
            test_gate_race(tmpdir, kbuild, args.seed)
        if "chaos" in only:
            test_gate_chaos(tmpdir, kbuild, args.seed)

    print("ALL REQUESTED KERNEL FUZZ/CHAOS GATES PASSED!")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
