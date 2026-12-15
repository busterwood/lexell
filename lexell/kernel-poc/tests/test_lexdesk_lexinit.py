#!/usr/bin/env python3
"""Host-runnable tests for the pure-Lexell PID 1 supervisor (Track 2.1).

Builds lexell/kernel-poc/userspace/lexinit.lxl with lxlc --native, checks that
the result is a static ELF (no PT_INTERP / PT_DYNAMIC), and runs bounded
self-tests plus a short live supervisor test using environment/path overrides.
"""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent
def _default_lxlc() -> Path:
    env = os.environ.get("LXLC")
    if env:
        return Path(env)
    local = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
    if local.exists():
        return local
    # In a linked worktree the built compiler may live in the main worktree.
    sibling = REPO_ROOT.parent / "lexell" / "lexell" / "compiler" / "out" / "lxlc"
    if sibling.exists():
        return sibling
    return local


LXLC = _default_lxlc()
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
SOURCE = KERNEL_POC / "userspace" / "lexinit.lxl"


def check(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def assert_static_elf(path: Path) -> None:
    data = path.read_bytes()
    check(data[:4] == b"\x7fELF" and data[4] == 2, f"{path}: not ELF64")
    e_phoff = struct.unpack_from("<Q", data, 32)[0]
    e_phentsize = struct.unpack_from("<H", data, 54)[0]
    e_phnum = struct.unpack_from("<H", data, 56)[0]
    types = [struct.unpack_from("<I", data, e_phoff + i * e_phentsize)[0] for i in range(e_phnum)]
    check(3 not in types, f"{path}: has PT_INTERP (dynamically linked, not static)")
    check(2 not in types, f"{path}: has PT_DYNAMIC (not a static runtime ELF)")


def base_env(**overrides: str) -> dict[str, str]:
    env = os.environ.copy()
    for key in list(env):
        if key.startswith("LEXINIT_"):
            del env[key]
    env["LXL_CHECK"] = "1"
    env.update(overrides)
    return env


def run_test(exe: Path, **overrides: str) -> str:
    r = subprocess.run(
        [str(exe), "--test"],
        env=base_env(**overrides),
        capture_output=True,
        text=True,
        timeout=15,
        check=False,
    )
    check(r.returncode == 0, f"--test rc={r.returncode}\nstdout:\n{r.stdout}\nstderr:\n{r.stderr}")
    return r.stdout


def write_exec(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    path.chmod(0o755)


def test_self_tests(exe: Path, td: Path) -> None:
    root = td / "root"
    (root / "etc").mkdir(parents=True)
    nofb = td / "nofb"
    nopci = td / "nopci"

    # 1. Missing config: safe defaults (mode auto -> server, hostname lexos).
    out = run_test(
        exe,
        LEXINIT_ROOT=str(td / "emptyroot"),
        LEXINIT_CONFIG=str(td / "missing.yaml"),
        LEXINIT_FB=str(nofb),
        LEXINIT_PROC_PCI=str(nopci),
        LEXINIT_CMDLINE="console=ttyS0",
    )
    check("loaded=false" in out, out)
    check("[lexinit] hostname=lexos mode=auto resolved_mode=server" in out, out)
    check("[lexinit] mode_action=server lexplex=absent" in out, out)
    check("[lexinit] serial/console fallback ready" in out, out)
    check("[lexinit] test OK" in out, out)

    # 2. Full config, /dev/fb0 present -> desktop, PCI matching.
    fb = td / "fb0"
    fb.write_bytes(b"")
    pci = td / "pci.txt"
    pci.write_text(
        "bdf=00:03.0 vendor=0x8086 device=0x10d3 class=0x020000 bar0=0xfe000000 msix=1 flr=0 owner=free\n"
        "bdf=00:04.0 vendor=0x1b36 device=0x000d class=0x0c0330 bar0=0xfe100000 msix=1 flr=0 owner=free\n"
    )
    cfg = td / "lexos.yaml"
    cfg.write_text(
        "hostname: lextest\n"
        "mode: auto\n"
        "keymap: us\n"
        "font: TestMono\n"
        "font_size_px: 16\n"
        "network:\n"
        "  dhcp: false\n"
        "  static: 10.0.0.2/24\n"
        "services:\n"
        "  - name: e1000e_drv\n"
        "    critical: true\n"
        "    pci_class: 0x020000\n"
        "    pci_vendor_device: 0x8086:0x10d3\n"
        "    qos: latency-sla\n"
        "    respawn: true\n"
        "  - name: xhci_drv\n"
        "    pci_class: \"0c0330\"\n"
        "    pci_vendor_device: \"1b36:000d\"\n"
        "    cmd: [\"/bin/xhci_drv\", \"arg1\"]\n"
        "    respawn: true\n"
        "  - name: mismatched\n"
        "    pci_class: \"0x030000\"\n"
        "    respawn: true\n"
        "  - name: serveronly\n"
        "    cmd: [\"/bin/true\"]\n"
        "    enabled_in: server\n"
        "  - name: lexdesk\n"
        "    cmd: [\"/usr/bin/lexui-host\", \"--desk\"]\n"
        "    enabled_in: desktop\n"
        "    respawn: true\n"
        "  - name: lexfsd\n"
        "    cmd: [\"/bin/lexfsd\"]\n"
        "    respawn: true\n"
    )
    out = run_test(
        exe,
        LEXINIT_ROOT=str(root),
        LEXINIT_CONFIG=str(cfg),
        LEXINIT_FB=str(fb),
        LEXINIT_PROC_PCI=str(pci),
        LEXINIT_CMDLINE="console=ttyS0",
    )
    check("[lexinit] hostname=lextest mode=auto resolved_mode=desktop" in out, out)
    check("[lexinit] keymap=us font=TestMono font_size_px=16" in out, out)
    check("[lexinit] network dhcp=false static=10.0.0.2/24" in out, out)
    check("service e1000e_drv enabled=true pci=yes pci_match=true" in out, out)
    check("service xhci_drv enabled=true pci=yes pci_match=true" in out, out)
    check("service mismatched enabled=true pci=yes pci_match=false" in out, out)
    check("service serveronly enabled=false pci=no pci_match=n/a" in out, out)
    check(f"plan e1000e_drv program={root}/bin/e1000e_drv args=0 respawn=true qos=latency-sla" in out, out)
    check(f"plan xhci_drv program={root}/bin/xhci_drv args=1 respawn=true" in out, out)
    check("plan mismatched" not in out, out)
    check("plan serveronly" not in out, out)
    check(f"plan lexdesk program={root}/usr/bin/lexui-host args=1 respawn=true" in out, out)
    check("[lexinit] skip lexfsd (kernel mod3 provides it)" in out, out)
    check("plan lexfsd" not in out, out)
    check("[lexinit] mode_action=desktop spawn lexui-host --desk" in out, out)
    check("LEXDESK_READY" not in out, "self-test must not spawn")
    check("[lexinit] test OK" in out, out)

    # 3. lexos.mode= from cmdline overrides fb0 detection in auto mode.
    write_exec(root / "usr" / "bin" / "lexplex", "#!/bin/sh\nexit 0\n")
    cfg2 = td / "server.yaml"
    cfg2.write_text(
        "hostname: srv\n"
        "mode: auto\n"
        "services:\n"
        "  - name: desktopsvc\n"
        "    cmd: [\"/bin/true\"]\n"
        "    enabled_in: desktop\n"
        "  - name: serversvc\n"
        "    cmd: [\"/bin/true\"]\n"
        "    enabled_in: server\n"
    )
    out = run_test(
        exe,
        LEXINIT_ROOT=str(root),
        LEXINIT_CONFIG=str(cfg2),
        LEXINIT_FB=str(fb),
        LEXINIT_PROC_PCI=str(nopci),
        LEXINIT_CMDLINE="console=ttyS0 lexos.mode=server",
    )
    check("[lexinit] hostname=srv mode=auto resolved_mode=server" in out, out)
    check("plan desktopsvc" not in out, out)
    check("plan serversvc" in out, out)
    check(f"plan lexplex program={root}/usr/bin/lexplex" in out, out)
    check("[lexinit] mode_action=server lexplex=present" in out, out)
    check("[lexinit] serial/console fallback ready" in out, out)

    # 4. Unparseable YAML falls back to safe defaults and still exits 0.
    bad = td / "bad.yaml"
    bad.write_text("hostname: [unclosed\n  bad: :\n")
    out = run_test(
        exe,
        LEXINIT_ROOT=str(root),
        LEXINIT_CONFIG=str(bad),
        LEXINIT_FB=str(nofb),
        LEXINIT_PROC_PCI=str(nopci),
        LEXINIT_CMDLINE="",
    )
    check("loaded=false" in out, out)
    check("config_error=" in out, out)
    check("[lexinit] hostname=lexos mode=auto resolved_mode=server" in out, out)
    check("[lexinit] test OK" in out, out)

    # 5. Optional headless LexLPAR DP MST appliance: batch QoS + only iGPU BDF.
    write_exec(root / "usr" / "bin" / "lexvmm", "#!/bin/sh\nexit 0\n")
    (root / "usr" / "lib" / "lexos" / "lpar").mkdir(parents=True, exist_ok=True)
    (root / "usr" / "lib" / "lexos" / "lpar" / "vmlinuz").write_bytes(b"lpar-kernel")
    (root / "usr" / "lib" / "lexos" / "lpar" / "initrd").write_bytes(b"lpar-initrd")
    pci_igpu = td / "pci_igpu.txt"
    pci_igpu.write_text(
        "bdf=00:04.0 vendor=0x1b36 device=0x000d class=0x0c0330 owner=free\n"
        "bdf=03:00.0 vendor=0x1002 device=0x15bf class=0x038000 owner=free\n"
    )
    cfg3 = td / "mst.yaml"
    cfg3.write_text(
        "hostname: msttest\n"
        "mode: desktop\n"
        "mst_kernel: /usr/lib/lexos/lpar/vmlinuz\n"
        "mst_initrd: /usr/lib/lexos/lpar/initrd\n"
        "services:\n"
        "  - name: lexdesk\n"
        "    cmd: [\"/usr/bin/lexui-host\", \"--desk\"]\n"
        "    enabled_in: desktop\n"
    )
    out = run_test(
        exe,
        LEXINIT_ROOT=str(root),
        LEXINIT_CONFIG=str(cfg3),
        LEXINIT_FB=str(fb),
        LEXINIT_PROC_PCI=str(pci_igpu),
        LEXINIT_CMDLINE="console=ttyS0",
    )
    check("plan lexlpar program=" + str(root / "usr" / "bin" / "lexvmm") +
          " args=9 respawn=true qos=batch" in out, out)
    check("[lexinit] mst kernel=/usr/lib/lexos/lpar/vmlinuz initrd=/usr/lib/lexos/lpar/initrd vfio_bdf=" in out, out)


def test_live_supervisor(exe: Path, td: Path) -> None:
    root = td / "live_root"
    (root / "etc").mkdir(parents=True)
    (root / "run").mkdir(parents=True)
    write_exec(root / "bin" / "exit7", "#!/bin/sh\nexit 7\n")
    write_exec(root / "bin" / "sleeper", "#!/bin/sh\nexec sleep 30\n")
    write_exec(root / "bin" / "oneshot", "#!/bin/sh\nexit 0\n")
    (root / "usr" / "bin").mkdir(parents=True)
    shutil.copy2("/bin/true", root / "usr" / "bin" / "lexui-host")
    (root / "usr" / "bin" / "lexui-host").chmod(0o755)
    cfg = td / "live.yaml"
    cfg.write_text(
        "hostname: livetest\n"
        "mode: desktop\n"
        "services:\n"
        "  - name: exit7\n"
        "    cmd: [\"/bin/exit7\"]\n"
        "    respawn: true\n"
        "  - name: sleeper\n"
        "    cmd: [\"/bin/sleeper\"]\n"
        "    respawn: true\n"
        "  - name: oneshot\n"
        "    cmd: [\"/bin/oneshot\"]\n"
        "    respawn: false\n"
        "  - name: lexfsd\n"
        "    cmd: [\"/bin/sleeper\"]\n"
        "    respawn: true\n"
    )
    env = base_env(
        LEXINIT_ROOT=str(root),
        LEXINIT_RUN_DIR=str(root / "run"),
        LEXINIT_CONFIG=str(cfg),
        LEXINIT_FB=str(td / "nofb"),
        LEXINIT_PROC_PCI=str(td / "nopci"),
        LEXINIT_CMDLINE="",
    )
    p = subprocess.Popen(
        [str(exe)],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    time.sleep(2.4)
    check(p.poll() is None, "lexinit supervisor exited early")
    p.send_signal(signal.SIGTERM)
    try:
        out, _ = p.communicate(timeout=6)
    except subprocess.TimeoutExpired:
        p.kill()
        out, _ = p.communicate()
        raise AssertionError("lexinit supervisor did not shut down after SIGTERM:\n" + out)
    check(p.returncode == 0, f"lexinit supervisor rc={p.returncode}\n{out}")

    check("[lexinit] spawned exit7 pid=" in out, out)
    check("[lexinit] exit7 exited pid=" in out and "exit=7" in out, out)
    check("[lexinit] respawn exit7 scheduled in 1000ms" in out, out)
    check("[lexinit] oneshot exited pid=" in out, out)
    check("[lexinit] spawned lexdesk pid=" in out, out)
    check("[lexinit] LEXDESK_READY" in out, out)
    check("[lexinit] kernel mod3 provides lexfsd; skipping configured lexfsd service" in out, out)
    check("spawned lexfsd" not in out, out)
    check("[lexinit] received signal 15; shutting down" in out, out)
    check("[lexinit] sleeper stopped pid=" in out and "signal=15" in out, out)
    check("[lexinit] shutdown complete; invoking ACPI S5 poweroff" in out, out)

    mode_file = root / "run" / "lexos.mode"
    check(mode_file.exists(), "missing /run/lexos.mode")
    mode_txt = mode_file.read_text()
    check("mode=desktop" in mode_txt and "hostname=livetest" in mode_txt, mode_txt)
    secrets = root / "run" / "secrets"
    check(secrets.is_dir(), "missing /run/secrets")
    check((secrets.stat().st_mode & 0o777) == 0o700, f"/run/secrets mode {oct(secrets.stat().st_mode & 0o777)}")
    log_file = root / "var" / "log" / "lexinit.log"
    check(log_file.exists(), "missing /var/log/lexinit.log")
    check("[lexinit] LEXDESK_READY" in log_file.read_text(), "log missing desktop ready")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexinit_test_") as tdn:
        td = Path(tdn)
        exe = td / "lexinit"
        env = os.environ.copy()
        env["LXL_LIB"] = str(LXL_LIB)
        r = subprocess.run(
            [str(LXLC), str(SOURCE), "--native", "-o", str(exe)],
            env=env,
            capture_output=True,
            text=True,
            timeout=120,
            check=False,
        )
        if r.returncode != 0:
            print(f"FAIL compile rc={r.returncode}\n{r.stdout}\n{r.stderr}", file=sys.stderr)
            return 1
        assert_static_elf(exe)
        test_self_tests(exe, td)
        test_live_supervisor(exe, td)
        print("PASS lexdesk lexinit: static ELF + --test self-tests + host supervisor")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except AssertionError as e:
        print(f"FAIL: {e}", file=sys.stderr)
        sys.exit(1)
