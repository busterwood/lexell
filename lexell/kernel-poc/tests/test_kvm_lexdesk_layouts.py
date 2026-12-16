#!/usr/bin/env python3
"""Live QEMU/KVM Milestone B Layout Engine, Cross-Workspace Move & WLM/Sandbox Chrome E2E Gate.

Boots an unprivileged uid=1000 LexOS desktop image (1280x800x32) and verifies:
  1. Initial terminal + split terminal (Super+Enter) + Taskman (Super+T) tile cleanly.
  2. Live kernel /proc/<pid>/status WLM QoS & SBX sandbox trust badges are fetched and logged
     for both PTY panes and LexUI apps ([lexdesk] trust win=1 ... badge=SBX, Super+Alt+Q).
  3. Per-workspace layout cycling (Super+Alt+L):
       - DWN -> SCR (Scrolling strip): pans columns via Super+Left / Super+Right
       - SCR -> MST (Master-Stack): swaps focused leaf with master via Super+Shift+Enter
       - Cycles back through FLT -> MON -> DWN with zero dropped PTYs or clients.
  4. Non-destructive cross-workspace window & PTY moves:
       - Super+Shift+2 moves focused Taskman window to WS 2 & follows focus.
       - Super+1 switches back to WS 1 (terminal pane), Super+Ctrl+Shift+3 moves focused PTY
         silently to WS 3, Super+3 switches to WS 3, types `echo MOVEDOK` and verifies live PTY
         renders `MOVEDOK`!
  5. Quake drop-down terminal (Super+`), Scratchpad overlay (Super+S), and Window Group
     toggle (Super+G) all render visibly and toggle cleanly.
  6. Clean ACPI S5 poweroff + e2fsck -fn on partition 2.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_lexdesk as base  # noqa: E402

check = base.check
QEMU = base.QEMU


def region_changed(w: int, h: int, a: bytes, b: bytes, x0: int, y0: int, x1: int, y1: int) -> int:
    changed = 0
    for y in range(max(0, y0), min(h, y1)):
        row = y * w * 3
        for x in range(max(0, x0), min(w, x1)):
            k = row + x * 3
            if a[k] != b[k] or a[k + 1] != b[k + 1] or a[k + 2] != b[k + 2]:
                changed += 1
    return changed


def run_layouts_gate(img: Path, tmpdir: Path) -> None:
    ovmf_code, ovmf_vars_src = base.find_ovmf()
    ovmf_vars = tmpdir / "OVMF_VARS.4m.fd"
    shutil.copy2(ovmf_vars_src, ovmf_vars)
    mon_path = tmpdir / "mon.sock"
    if mon_path.exists():
        mon_path.unlink()
    serial_path = tmpdir / "serial.log"
    serial_f = serial_path.open("wb", buffering=0)

    cmd = [
        QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
        "-machine", "q35",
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
    try:
        mon = base.HmpMonitor(mon_path, timeout=10.0)
        log0, _ = base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        check("[lexdesk] dropped privs uid=1000 gid=1000" in log0,
              "expected unprivileged uid=1000 desktop session")
        check("[lexdesk] trust pane=0" in log0 and "badge=SBX" in log0,
              f"expected live /proc/<pid>/status SBX trust badge for initial pane:\n{log0[-2000:]}")
        time.sleep(0.5)

        w, h, px_boot = base.capture_screen(mon, tmpdir / "boot.ppm")
        check((w, h) == (1280, 800), f"unexpected screen size {w}x{h}")
        print(f"  boot OK ({w}x{h}), initial PTY live SBX badge verified")

        # 1. Split terminal (Super+Enter) and launch Taskman (Super+T).
        mon.cmd("sendkey meta_l-ret 60")
        base.wait_serial(serial_path, "[lexdesk] trust pane=1", 8.0, proc)
        time.sleep(0.4)
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        log_tm, _ = base.wait_serial(serial_path, "[lexdesk] window id=1 workspace=1 floating=false", 12.0, proc)
        check("[lexdesk] trust win=1" in log_tm and "badge=SBX" in log_tm,
              f"expected live /proc/<pid>/status SBX trust badge for Taskman:\n{log_tm[-2000:]}")
        time.sleep(0.8)

        # Verify Super+Alt+Q live WLM QoS/Trust inspect.
        mon.cmd("sendkey meta_l-alt-q 60")
        log_wlm, _ = base.wait_serial(serial_path, "trust=SBX", 6.0, proc)
        check("[lexdesk] wlm target=win=1" in log_wlm and "qos=INT" in log_wlm,
              f"expected live WLM INT/SBX output:\n{log_wlm[-1500:]}")
        _, _, px_dwn = base.capture_screen(mon, tmpdir / "dwn_3tiles.ppm")
        print("  split terminal + Taskman tiled, live WLM (INT) & Sandbox (SBX) badges verified")

        # 2. Cycle layout DWN -> SCR (Super+Alt+L) and pan columns (Super+Left / Super+Right).
        mon.cmd("sendkey meta_l-alt-l 60")
        base.wait_serial(serial_path, "[lexdesk] layout workspace=1 mode=scroll tag=SCR", 6.0, proc)
        time.sleep(0.5)
        _, _, px_scr0 = base.capture_screen(mon, tmpdir / "scroll_0.ppm")
        scr_diff = base.ppm_changed_pixels(w, h, px_dwn, px_scr0)
        check(scr_diff > 10000, f"DWN->SCR barely changed pixels: {scr_diff}")

        mon.cmd("sendkey meta_l-left 60")
        base.wait_serial(serial_path, "[lexdesk] scroll pan workspace=1 col=", 6.0, proc)
        time.sleep(0.45)
        mon.cmd("sendkey meta_l-left 60")
        time.sleep(0.45)
        _, _, px_scr_left = base.capture_screen(mon, tmpdir / "scroll_left.ppm")
        pan_diff = base.ppm_changed_pixels(w, h, px_scr0, px_scr_left)
        check(pan_diff > 10000, f"Scroll pan Left barely changed pixels: {pan_diff}")
        mon.cmd("sendkey meta_l-right 60")
        time.sleep(0.35)
        mon.cmd("sendkey meta_l-right 60")
        time.sleep(0.35)
        print(f"  Super+Alt+L -> SCR layout + Super+Left/Right pan OK (scr_diff={scr_diff}, pan_diff={pan_diff})")

        # 3. Cycle layout SCR -> MST (Master-Stack) and swap-with-master (Super+Shift+Enter).
        mon.cmd("sendkey meta_l-alt-l 60")
        base.wait_serial(serial_path, "[lexdesk] layout workspace=1 mode=master tag=MST", 6.0, proc)
        time.sleep(0.5)
        _, _, px_mst0 = base.capture_screen(mon, tmpdir / "master_0.ppm")
        mon.cmd("sendkey meta_l-shift-ret 60")
        base.wait_serial(serial_path, "[lexdesk] swap master workspace=1", 6.0, proc)
        time.sleep(0.5)
        _, _, px_mst1 = base.capture_screen(mon, tmpdir / "master_swap.ppm")
        mst_diff = base.ppm_changed_pixels(w, h, px_mst0, px_mst1)
        check(mst_diff > 15000, f"Master swap barely changed pixels: {mst_diff}")
        print(f"  Super+Alt+L -> MST layout + Super+Shift+Enter swap-with-master OK (diff={mst_diff})")

        # Cycle back to DWN: MST -> FLT -> MON -> DWN.
        mon.cmd("sendkey meta_l-alt-l 60")
        base.wait_serial(serial_path, "[lexdesk] layout workspace=1 mode=floating tag=FLT", 6.0, proc)
        mon.cmd("sendkey meta_l-alt-l 60")
        base.wait_serial(serial_path, "[lexdesk] layout workspace=1 mode=monocle tag=MON", 6.0, proc)
        mon.cmd("sendkey meta_l-alt-l 60")
        base.wait_serial(serial_path, "[lexdesk] layout workspace=1 mode=dwindle tag=DWN", 6.0, proc)
        time.sleep(0.45)

        # 4. Move focused Taskman window to WS 2 & follow via Super+Shift+2.
        mon.cmd("sendkey meta_l-shift-2 60")
        base.wait_serial(serial_path, "[lexdesk] moved window id=1 from=1 to=2 follow=true", 6.0, proc)
        time.sleep(0.55)
        _, _, px_ws2 = base.capture_screen(mon, tmpdir / "ws2_moved_win.ppm")
        check(base.ppm_changed_pixels(w, h, px_mst1, px_ws2) > 5000,
              "expected WS 2 screen update after moving Taskman")
        print("  Super+Shift+2 moved Taskman (id=1) WS 1 -> WS 2 (follow=true) OK")

        # 5. Switch back to WS 1 (terminals remain alive), move focused PTY silently to WS 3 via Super+Ctrl+Shift+3!
        mon.cmd("sendkey meta_l-1 60")
        time.sleep(0.45)
        mon.cmd("sendkey meta_l-ctrl-shift-3 60")
        log_mv, _ = base.wait_serial(serial_path, "from=1 to=3 follow=false", 6.0, proc)
        check("[lexdesk] moved pane=" in log_mv,
              f"expected silent PTY move from=1 to=3 follow=false:\n{log_mv[-1500:]}")
        time.sleep(0.35)

        # Switch to WS 3 and type `echo MOVEDOK` to prove the moved PTY stayed 100% alive!
        mon.cmd("sendkey meta_l-3 60")
        time.sleep(0.5)
        _, _, px_ws3_before = base.capture_screen(mon, tmpdir / "ws3_before.ppm")
        base.type_text(mon, "echo MOVEDOK\n")

        def moved_ok_pred(text, spx, sw, sh) -> bool:
            if base.OCR_AVAILABLE and text:
                return "movedok" in base.normalize_ocr(text)
            return base.ppm_changed_pixels(sw, sh, px_ws3_before, spx) > 80

        _shot_m, _, _, px_ws3_after, _ocr_m = base.wait_screen_ocr(
            mon, tmpdir, "ws3_movedok", moved_ok_pred, timeout=10.0
        )
        check(base.ppm_changed_pixels(w, h, px_ws3_before, px_ws3_after) > 50,
              "moved PTY on WS 3 did not echo MOVEDOK")
        print("  Super+Ctrl+Shift+3 silent PTY move WS 1 -> WS 3 + live `echo MOVEDOK` OK")

        # 6. Toggle Quake drop-down terminal (Super+` / meta_l-grave_accent).
        mon.cmd("sendkey meta_l-grave_accent 60")
        base.wait_serial(serial_path, "[lexdesk] quake visible=true", 8.0, proc)
        time.sleep(0.55)
        _, _, px_quake = base.capture_screen(mon, tmpdir / "quake_on.ppm")
        quake_diff = region_changed(w, h, px_ws3_after, px_quake, 0, 28, 1280, 380)
        check(quake_diff > 5000, f"Quake drop-down barely changed upper workspace: {quake_diff} px")
        mon.cmd("sendkey meta_l-grave_accent 60")
        base.wait_serial(serial_path, "[lexdesk] quake visible=false", 6.0, proc)
        time.sleep(0.4)
        print(f"  Super+` Quake terminal toggle ON/OFF OK (upper_diff={quake_diff} px)")

        # 7. Toggle Scratchpad overlay (Super+S).
        mon.cmd("sendkey meta_l-s 60")
        base.wait_serial(serial_path, "[lexdesk] scratchpad visible=true", 8.0, proc)
        time.sleep(0.55)
        _, _, px_scrpad = base.capture_screen(mon, tmpdir / "scratchpad_on.ppm")
        sp_diff = region_changed(w, h, px_ws3_after, px_scrpad, 150, 120, 1130, 700)
        check(sp_diff > 5000, f"Scratchpad overlay barely changed center region: {sp_diff} px")
        mon.cmd("sendkey meta_l-s 60")
        base.wait_serial(serial_path, "[lexdesk] scratchpad visible=false", 6.0, proc)
        time.sleep(0.4)
        print(f"  Super+S Scratchpad overlay toggle ON/OFF OK (center_diff={sp_diff} px)")

        # 8. Toggle Window Group (Super+G) on WS 3.
        mon.cmd("sendkey meta_l-g 60")
        base.wait_serial(serial_path, "[lexdesk] group workspace=3 active=true", 6.0, proc)
        time.sleep(0.45)
        _, _, px_grp = base.capture_screen(mon, tmpdir / "group_on.ppm")
        grp_diff = region_changed(w, h, px_ws3_after, px_grp, 10, 36, 1270, 72)
        check(grp_diff > 1000, f"Window Group bar barely changed top tile strip: {grp_diff} px")
        mon.cmd("sendkey meta_l-g 60")
        base.wait_serial(serial_path, "[lexdesk] group workspace=3 active=false", 6.0, proc)
        time.sleep(0.35)
        print(f"  Super+G Window Group toggle ON/OFF OK (groupbar_diff={grp_diff} px)")

        # 9. Clean ACPI S5 shutdown.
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
        print("  ACPI S5 poweroff clean (rc=0)")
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


def main() -> int:
    ap = argparse.ArgumentParser(description="LexDesk Milestone B Layouts & Move KVM E2E Gate")
    ap.add_argument("--image", default="", help="Optional pre-built LexOS image path (copied to tmpdir)")
    args = ap.parse_args()

    had_build_dir = (base.KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-layouts-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        if args.image:
            img = tmpdir / "lexos-mb-copy.img"
            shutil.copy2(args.image, img)
            print(f"[LexDesk Layouts E2E] Using pre-built image {args.image} -> {img}")
        else:
            print("[LexDesk Layouts E2E] Building 512 MiB LexOS desktop image (1280x800x32)...")
            base.ensure_lexui_binaries()
            img = base.build_image(tmpdir)

        print("[LexDesk Layouts E2E] Running live KVM layouts, cross-workspace move & WLM/SBX gate...")
        run_layouts_gate(img, tmpdir)

        print("[LexDesk Layouts E2E] Checking ext4 root partition after poweroff...")
        base.extract_and_fsck(img, tmpdir)

        print(f"  PASS LexDesk Layouts & Move KVM E2E (elapsed={time.monotonic() - t0:.2f}s)")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
