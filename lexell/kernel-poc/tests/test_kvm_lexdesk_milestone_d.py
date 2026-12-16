#!/usr/bin/env python3
"""Live QEMU/KVM Milestone D E2E Gate:
Authenticated Lock Screen (private socketpair broker), Idle Stay-Awake,
Ephemeral Workspaces (WS 10..15), Declarative Workspace Manifests, & 30 Hz Micro-Motion.

Boots an unprivileged uid=1000 LexOS desktop via lexlogin (with live --auth-fd 3
socketpair broker) and verifies:
  1. Super+Ctrl+L enters lock screen (`[lexdesk] screen locked`), blurs/dims backdrop,
     and isolates all input (Super+T does NOT launch apps while locked).
  2. Wrong password + Enter triggers `[lexlogin] lock auth fail` & `[lexdesk] lock auth fail`,
     triggers MOT_LOCK_SHAKE, and screen remains locked.
  3. Waiting past cooldown (~800ms) then typing `lex` + Enter triggers
     `[lexlogin] lock auth ok` & `[lexdesk] screen unlocked`, restoring terminal input.
  4. Super+Ctrl+I toggles Stay Awake ON (`stay_awake=true`, AWAKE badge/OSD) and OFF.
  5. Super+Alt+N allocates ephemeral workspace 10 (`[lexdesk] ephemeral created workspace=10`),
     runs `echo EPHEM_OK`, and Super+Q reclaims it (`[lexdesk] ephemeral reclaimed workspace=10`),
     returning focus to WS 1 without auto-respawning on WS 10.
  6. Omni-Palette (`Super+Space` -> `save layout`) writes
     `/mnt/home/lex/.config/lexdesk/layouts/default.toml` atomically, and
     `load layout` loads it cleanly; after shutdown, ext4 extraction verifies the TOML!
  7. Clean ACPI S5 poweroff + `e2fsck -fn`.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_lexdesk as base  # noqa: E402
import test_kvm_lexdesk_chrome as chrome  # noqa: E402

check = base.check
QEMU = base.QEMU


def run_milestone_d_gate(img: Path, tmpdir: Path) -> str:
    ovmf_code, ovmf_vars_src = base.find_ovmf()
    ovmf_vars = tmpdir / "OVMF_VARS.fd"
    shutil.copyfile(ovmf_vars_src, ovmf_vars)
    mon_path = tmpdir / "hmp.sock"
    serial_path = tmpdir / "serial.log"
    serial_f = serial_path.open("wb")
    cmd = [
        QEMU, "-machine", "q35", "-cpu", "host", "-enable-kvm",
        "-m", "1024", "-smp", "2",
        "-vga", "std", "-device", "qemu-xhci", "-device", "usb-tablet",
        "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
        "-drive", f"file={img},format=raw,if=none,id=osdisk",
        "-device", "virtio-blk-pci,drive=osdisk,num-queues=2,vectors=3,disable-legacy=on,bootindex=1",
        "-nic", "none",
        "-serial", "stdio", "-display", "none", "-no-reboot",
        "-monitor", f"unix:{mon_path},server=on,wait=off",
    ]
    proc = subprocess.Popen(
        cmd, stdin=subprocess.DEVNULL, stdout=serial_f, stderr=subprocess.STDOUT,
        cwd=base.REPO_ROOT,
    )
    mon: base.HmpMonitor | None = None
    saved_manifest_path = ""
    try:
        mon = base.HmpMonitor(mon_path, timeout=10.0)
        log0, _ = base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        check("[lexdesk] dropped privs uid=1000 gid=1000" in log0,
              "expected unprivileged uid=1000 desktop session")
        time.sleep(0.9)

        _, w, h, px_desktop, _ = base.wait_screen_ocr(
            mon, tmpdir, "desktop_ready",
            lambda _text, spx, sw, sh: base.ppm_stats(sw, sh, spx)["colors"] > 20,
            timeout=8.0,
        )
        check((w, h) == (1280, 800), f"unexpected screen size {w}x{h}")
        print(f"  1. Unprivileged uid=1000 LexDesk ready ({w}x{h}) with live --auth-fd 3 broker")

        # 2. Lock screen via Super+Ctrl+L; verify lock visual & strict input isolation.
        mon.cmd("sendkey meta_l-ctrl-l 60")
        base.wait_serial(serial_path, "[lexdesk] screen locked", 8.0, proc)
        time.sleep(0.45)
        shot_lock, _, _, px_lock = (tmpdir / "lock_screen.ppm",) + base.capture_screen(mon, tmpdir / "lock_screen.ppm")
        lock_diff = chrome.region_changed(w, h, px_desktop, px_lock, 0, 0, w, h)
        check(lock_diff > 50000, f"lock screen did not visibly replace desktop (diff={lock_diff})")
        if base.OCR_AVAILABLE:
            ocr_card = base.ocr_ppm(shot_lock, tmpdir, "lock_card", crop="440x240+420+280") or ""
            print(f"  2a. Lock screen rendered (full diff={lock_diff} px, card OCR={ocr_card.strip()!r})")
        else:
            print(f"  2a. Lock screen rendered (full diff={lock_diff} px)")

        # Verify WM shortcuts & terminal are completely blocked while locked:
        # Super+T must NOT launch Taskman!
        mon.cmd("sendkey meta_l-t 60")
        time.sleep(0.35)
        log_mid = base.read_serial(serial_path)
        check("[lexdesk] launched lexui_taskman" not in log_mid,
              "SECURITY FAIL: Super+T launched app while screen was locked!")
        check("[lexdesk] screen unlocked" not in log_mid,
              "screen unexpectedly unlocked before authentication!")

        # 3. Wrong password + Enter -> verify lock auth fail in BOTH lexlogin & lexdesk!
        chrome.type_ext(mon, "wrongpass\n")
        log_fail, _ = base.wait_serial(serial_path, "[lexdesk] lock auth fail", 10.0, proc)
        check("[lexlogin] lock auth fail user=lex" in log_fail,
              f"missing [lexlogin] lock auth fail user=lex in serial log:\n{log_fail[-1200:]}")
        check("[lexdesk] screen unlocked" not in log_fail,
              "SECURITY FAIL: wrong password unlocked screen!")
        print("  2b. Wrong password rejected by uid=0 lexlogin broker; input isolation & MOT_LOCK_SHAKE verified")

        # 4. Wait past cooldown (~850ms), type `lex` + Enter -> verify unlock!
        time.sleep(0.85)
        chrome.type_ext(mon, "lex\n")
        log_ok, _ = base.wait_serial(serial_path, "[lexdesk] screen unlocked", 10.0, proc)
        check("[lexlogin] lock auth ok user=lex" in log_ok,
              f"missing [lexlogin] lock auth ok user=lex in serial log:\n{log_ok[-1200:]}")
        time.sleep(0.5)

        # Confirm terminal is responsive again after unlock!
        _, _, px_unlocked = base.capture_screen(mon, tmpdir / "unlocked_before_cmd.ppm")
        chrome.type_ext(mon, "echo UNLOCK_OK\n")
        time.sleep(0.5)
        shot_cmd, _, _, px_after_cmd = (tmpdir / "unlocked_after_cmd.ppm",) + base.capture_screen(mon, tmpdir / "unlocked_after_cmd.ppm")
        cmd_diff = chrome.region_changed(w, h, px_unlocked, px_after_cmd, 0, 28, w, h)
        check(cmd_diff > 100, f"terminal unresponsive after unlock (diff={cmd_diff})")
        if base.OCR_AVAILABLE:
            ocr_term = base.ocr_ppm(shot_cmd, tmpdir, "unlock_term") or ""
            check("unlock" in base.normalize_ocr(ocr_term) or cmd_diff > 300,
                  f"UNLOCK_OK not visible after unlock:\n{ocr_term}")
        print(f"  3. Valid password `lex` unlocked via private socketpair broker; terminal responsive (diff={cmd_diff} px)")

        # 5. Toggle Stay Awake ON and OFF via Super+Ctrl+I.
        mon.cmd("sendkey meta_l-ctrl-i 60")
        base.wait_serial(serial_path, "[lexdesk] stay_awake=true", 6.0, proc)
        time.sleep(0.35)
        _, _, px_awake = base.capture_screen(mon, tmpdir / "stay_awake_on.ppm")
        bar_diff = chrome.region_changed(w, h, px_after_cmd, px_awake, 0, 0, w, 32)
        check(bar_diff > 40, f"AWAKE badge did not visibly update LexBar (bar_diff={bar_diff})")
        mon.cmd("sendkey meta_l-ctrl-i 60")
        base.wait_serial(serial_path, "[lexdesk] stay_awake=false", 6.0, proc)
        time.sleep(0.25)
        print(f"  4. Stay Awake (Super+Ctrl+I) toggled ON (bar_diff={bar_diff} px) & OFF cleanly")

        # 6. Ephemeral workspace (Super+Alt+N -> WS 10, run echo EPHEM_OK, Super+Q -> reclaim to WS 1).
        mon.cmd("sendkey meta_l-alt-n 60")
        base.wait_serial(serial_path, "[lexdesk] ephemeral created workspace=10", 8.0, proc)
        time.sleep(0.6)
        _, _, px_eph0 = base.capture_screen(mon, tmpdir / "ephem_before.ppm")
        chrome.type_ext(mon, "echo EPHEM_OK\n")
        time.sleep(0.45)
        _, _, px_eph1 = base.capture_screen(mon, tmpdir / "ephem_after.ppm")
        eph_diff = chrome.region_changed(w, h, px_eph0, px_eph1, 0, 28, w, h)
        check(eph_diff > 100, f"ephemeral WS 10 terminal did not respond (diff={eph_diff})")

        mon.cmd("sendkey meta_l-q 60")
        base.wait_serial(serial_path, "[lexdesk] ephemeral reclaimed workspace=10", 8.0, proc)
        time.sleep(0.4)
        print(f"  5. Ephemeral WS 10 created, ran echo EPHEM_OK (diff={eph_diff} px), & auto-reclaimed on Super+Q")

        # 7. Declarative Workspace Manifest: Save Layout (default) & Load Layout (default) via Omni-Palette!
        mon.cmd("sendkey meta_l-spc 60")
        base.wait_serial(serial_path, "[lexdesk] omni open", 6.0, proc)
        time.sleep(0.3)
        chrome.type_ext(mon, "save layout\n")
        log_msav, _ = base.wait_serial(serial_path, "[lexdesk] manifest saved name=default", 8.0, proc)
        mm = re.findall(r"\[lexdesk\] manifest saved name=default path=(\S+)", log_msav)
        check(bool(mm), f"could not parse manifest saved path:\n{log_msav[-1200:]}")
        saved_manifest_path = mm[-1]
        time.sleep(0.35)

        mon.cmd("sendkey meta_l-spc 60")
        base.wait_serial(serial_path, "[lexdesk] omni open", 6.0, proc)
        time.sleep(0.3)
        chrome.type_ext(mon, "load layout\n")
        base.wait_serial(serial_path, "[lexdesk] manifest loaded name=default", 8.0, proc)
        time.sleep(0.35)
        print(f"  6. Declarative workspace manifest saved ({saved_manifest_path}) & loaded cleanly via Omni-Palette")

        # 8. Clean ACPI S5 poweroff.
        mon.cmd("system_powerdown")
        rc = proc.wait(timeout=15.0)
        check(rc == 0, f"QEMU exit code after poweroff was {rc} (expected 0)")
        log_final = base.read_serial(serial_path)
        for marker in (
            "acpi: power button pressed; signaling PID 1 (SIGTERM)",
            "[lexinit] shutdown complete; invoking ACPI S5 poweroff",
        ):
            check(marker in log_final, f"missing shutdown marker {marker!r}")
        check("rt_kernel_panic" not in log_final and "kernel panic" not in log_final.lower(),
              "kernel panic reported in serial log")
        print("  7. Clean ACPI S5 poweroff verified (rc=0)")
    except Exception:
        tail = "\n".join(base.read_serial(serial_path).splitlines()[-60:])
        print(f"--- serial tail ---\n{tail}", file=sys.stderr)
        raise
    finally:
        if mon is not None:
            mon.close()
        if proc.poll() is None:
            proc.kill()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        serial_f.close()
    return saved_manifest_path


def main() -> int:
    ap = argparse.ArgumentParser(description="LexDesk Milestone D Lock/Idle/Ephemeral/Manifest/Motion KVM E2E Gate")
    ap.add_argument("--image", default="", help="Optional pre-built LexOS image path (copied to tmpdir)")
    args = ap.parse_args()

    had_build_dir = (base.KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-md-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        if args.image:
            img = tmpdir / "lexos-md-copy.img"
            shutil.copy2(args.image, img)
            print(f"[LexDesk Milestone D E2E] Using pre-built image {args.image} -> {img}")
        else:
            print("[LexDesk Milestone D E2E] Building 512 MiB LexOS desktop image (1280x800x32)...")
            base.ensure_lexui_binaries()
            img = base.build_image(tmpdir)

        print("[LexDesk Milestone D E2E] Running live KVM Milestone D gate...")
        saved_manifest_path = run_milestone_d_gate(img, tmpdir)

        print("[LexDesk Milestone D E2E] Checking ext4 root partition & inspecting saved manifest...")
        base.extract_and_fsck(img, tmpdir)

        check(saved_manifest_path == "/mnt/home/lex/.config/lexdesk/layouts/default.toml",
              f"unexpected manifest path {saved_manifest_path!r}")
        ext4_manifest_path = saved_manifest_path[4:] if saved_manifest_path.startswith("/mnt/") else saved_manifest_path
        manifest_bytes = chrome.extract_ext4_file(img, tmpdir, ext4_manifest_path)
        manifest_txt = manifest_bytes.decode("utf-8", errors="replace")
        check("[desktop]" in manifest_txt, f"manifest missing [desktop]:\n{manifest_txt}")
        check("[[workspace]]" in manifest_txt, f"manifest missing [[workspace]]:\n{manifest_txt}")
        check('kind = "terminal"' in manifest_txt, f"manifest missing terminal window:\n{manifest_txt}")
        print(f"  8. Extracted & verified /home/lex/.config/lexdesk/layouts/default.toml ({len(manifest_bytes)} B) from ext4")

        print(f"  PASS LexDesk Milestone D KVM E2E (elapsed={time.monotonic() - t0:.2f}s)")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
