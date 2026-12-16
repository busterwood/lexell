#!/usr/bin/env python3
"""Live QEMU/KVM Phase 3 multi-window compositor gate for LexDesk.

Verifies per-workspace tiled + floating + monocle LexUI windows alongside a
live PTY terminal below the 28px LexBar:
  1. Boot desktop image (1280x800x32), verify terminal input works.
  2. Launch Taskman (Super+T) AND Htop (Super+Space, H) on workspace 1.
  3. Verify all 3 (terminal + Taskman + Htop) are tiled simultaneously below
     the 28px LexBar via region OCR + pixel checks + serial logs.
  4. Super+V floats the focused window (Htop); verify floating log + chrome/
     border/shadow pixels.
  5. Mouse drag on titlebar moves the floating window (verify updated geometry
     log + pixel change).
  6. Mouse drag on border/corner resizes the floating window (verify updated
     geometry log + pixel change).
  7. Super+F toggles monocle on and off (verify logs + screen change).
  8. Super+W closes Htop, then Taskman, leaving the terminal alive and
     responsive; clean ACPI S5 poweroff + e2fsck -fn.
"""

from __future__ import annotations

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

check = base.check
QEMU = base.QEMU


def region_stats(w: int, h: int, px: bytes, x0: int, y0: int, x1: int, y1: int) -> dict[str, int]:
    x0 = max(0, min(w, x0))
    x1 = max(x0, min(w, x1))
    y0 = max(0, min(h, y0))
    y1 = max(y0, min(h, y1))
    non_blank = 0
    colors: set[int] = set()
    for y in range(y0, y1):
        row = y * w * 3
        for x in range(x0, x1):
            k = row + x * 3
            r, g, b = px[k], px[k + 1], px[k + 2]
            if r + g + b > 24:
                non_blank += 1
            colors.add((r << 16) | (g << 8) | b)
    return {"non_blank": non_blank, "colors": len(colors)}


def ppm_pixel(px: bytes, w: int, x: int, y: int) -> tuple[int, int, int]:
    k = (y * w + x) * 3
    return px[k], px[k + 1], px[k + 2]


def is_accent_rgb(c: tuple[int, int, int]) -> bool:
    # 0x89b4fa = (137, 180, 250) (possibly alpha-blended on dark bar/frame)
    return c[2] >= 200 and c[1] >= 140 and c[0] >= 100 and (c[2] - c[0]) >= 60


def mouse_reset_origin(mon: base.HmpMonitor) -> tuple[int, int]:
    for _ in range(24):
        mon.cmd("mouse_move -60 -60")
        time.sleep(0.015)
    return 0, 0


def mouse_move_to(mon: base.HmpMonitor, cur_x: int, cur_y: int,
                  target_x: int, target_y: int, step: int = 40) -> tuple[int, int]:
    x, y = cur_x, cur_y
    while x != target_x or y != target_y:
        dx = max(-step, min(step, target_x - x))
        dy = max(-step, min(step, target_y - y))
        mon.cmd(f"mouse_move {dx} {dy}")
        x += dx
        y += dy
        time.sleep(0.02)
    return x, y


def parse_last_geom(log: str, pattern: str) -> tuple[int, int, int, int]:
    matches = re.findall(pattern, log)
    check(bool(matches), f"missing geometry log matching {pattern!r}\n--- tail ---\n{log[-3000:]}")
    x, y, w, h = matches[-1]
    return int(x), int(y), int(w), int(h)


def run_windows_gate(img: Path, tmpdir: Path) -> None:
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
        base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        time.sleep(0.6)

        # 1. Verify terminal is alive on workspace 1 and prints a unique marker.
        base.type_text(mon, "echo TERMONE\n")
        shot_t0, w, h, px_t0, ocr_t0 = base.wait_screen_ocr(
            mon, tmpdir, "term0",
            lambda text, _px, _sw, _sh: (not base.OCR_AVAILABLE) or ("termone" in base.normalize_ocr(text)),
            timeout=10.0,
        )
        check((w, h) == (1280, 800), f"unexpected screen size {w}x{h}")
        print(f"  initial terminal ready ({w}x{h}), TERMONE verified")

        # 2. Launch Taskman via Super+T.
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] window id=1 workspace=1 floating=false", 12.0, proc)
        time.sleep(0.6)

        # 3. Launch Htop via Super+Space Omni-Palette -> type "htop" + Enter.
        mon.cmd("sendkey meta_l-spc 60")
        time.sleep(0.3)
        base.type_text(mon, "htop\n")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_htop", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] window id=2 workspace=1 floating=false", 12.0, proc)

        # Wait for all 3 tiled panes (left: terminal, top-right: Taskman, bottom-right: Htop) to paint.
        def three_tiled_pred(text, spx, sw, sh) -> bool:
            s_left = region_stats(sw, sh, spx, 8, 36, 620, 780)
            s_tr = region_stats(sw, sh, spx, 650, 36, 1270, 400)
            s_br = region_stats(sw, sh, spx, 650, 420, 1270, 780)
            if s_left["colors"] < 5 or s_tr["colors"] < 200 or s_br["colors"] < 200:
                return False
            if base.OCR_AVAILABLE and text:
                norm = base.normalize_ocr(text)
                has_tm = any(k in norm for k in ("taskman", "overview", "processes"))
                has_ht = "htop" in norm
                return has_tm and has_ht
            return True

        shot_3, _, _, px_3, ocr_3 = base.wait_screen_ocr(
            mon, tmpdir, "three_tiled", three_tiled_pred, timeout=14.0
        )
        check(proc.poll() is None, "lexdesk crashed with 3 tiled windows")
        # Verify LexBar workspace pill 1 is still rendered on top at (10, 12).
        check(is_accent_rgb(ppm_pixel(px_3, w, 10, 12)),
              f"LexBar pill 1 lost accent with 3 tiled windows: {ppm_pixel(px_3, w, 10, 12)}")
        # Check region OCR on left (terminal), top-right (Taskman), bottom-right (Htop).
        s_left = region_stats(w, h, px_3, 8, 36, 620, 780)
        s_tr = region_stats(w, h, px_3, 650, 36, 1270, 400)
        s_br = region_stats(w, h, px_3, 650, 420, 1270, 780)
        print(f"  3 tiled simultaneously below LexBar: left_colors={s_left['colors']}, "
              f"top_right_colors={s_tr['colors']}, bottom_right_colors={s_br['colors']}")
        if base.OCR_AVAILABLE:
            ocr_left = base.ocr_ppm(shot_3, tmpdir, "crop_left", crop="630x760+0+30") or ""
            ocr_tr = base.ocr_ppm(shot_3, tmpdir, "crop_tr", crop="630x380+642+30") or ""
            ocr_br = base.ocr_ppm(shot_3, tmpdir, "crop_br", crop="630x380+642+414") or ""
            check("lexell" in base.normalize_ocr(ocr_left) or "termone" in base.normalize_ocr(ocr_left),
                  f"terminal prompt missing from left tile:\n{ocr_left}")
            check(any(k in base.normalize_ocr(ocr_tr) for k in ("taskman", "overview", "processes")),
                  f"Taskman missing from top-right tile:\n{ocr_tr}")
            check(any(k in base.normalize_ocr(ocr_br) for k in ("htop", "cpu", "mem", "pid")),
                  f"Htop missing from bottom-right tile:\n{ocr_br}")
            print("  region OCR verified: left=terminal(lexell#), top-right=Taskman, bottom-right=Htop")

        # 4. Super+V floats focused window (Htop, id=2).
        mon.cmd("sendkey meta_l-v 60")
        log_fl, _ = base.wait_serial(serial_path, "[lexdesk] window id=2 floating=true", 6.0, proc)
        fx, fy, fw, fh = parse_last_geom(
            log_fl, r"\[lexdesk\] window id=2 floating=true x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)"
        )
        time.sleep(0.5)
        _, _, px_fl = base.capture_screen(mon, tmpdir / "floating.ppm")
        # Verify focused accent border on top edge of floating window.
        border_px = ppm_pixel(px_fl, w, fx + fw // 2, fy)
        check(is_accent_rgb(border_px),
              f"floating window focused top border not accent at ({fx + fw // 2}, {fy}): {border_px}")
        float_diff = base.ppm_changed_pixels(w, h, px_3, px_fl)
        check(float_diff > 10000, f"floating window barely changed screen: {float_diff} px")
        print(f"  Super+V floated id=2: geom=({fx},{fy} {fw}x{fh}), border={border_px}, diff={float_diff}")

        # 5. Mouse drag on floating titlebar moves the window.
        mx, my = mouse_reset_origin(mon)
        grab_x = fx + fw // 2
        grab_y = fy + 14
        mx, my = mouse_move_to(mon, mx, my, grab_x, grab_y)
        mon.cmd("mouse_button 1")
        time.sleep(0.06)
        mx, my = mouse_move_to(mon, mx, my, grab_x + 80, grab_y + 48, step=20)
        mon.cmd("mouse_button 0")
        time.sleep(0.35)
        log_mv, _ = base.wait_serial(serial_path, "[lexdesk] window moved id=2", 6.0, proc)
        mv_x, mv_y, mv_w, mv_h = parse_last_geom(
            log_mv, r"\[lexdesk\] window moved id=2 x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)"
        )
        check(mv_x > fx + 40 and mv_y > fy + 20,
              f"floating window did not move as expected: ({fx},{fy}) -> ({mv_x},{mv_y})")
        check(mv_w == fw and mv_h == fh,
              f"moving floating window unexpectedly changed size: {fw}x{fh} -> {mv_w}x{mv_h}")
        _, _, px_mv = base.capture_screen(mon, tmpdir / "moved.ppm")
        mv_diff = base.ppm_changed_pixels(w, h, px_fl, px_mv)
        check(mv_diff > 5000, f"moving window barely changed pixels: {mv_diff}")
        print(f"  drag-move id=2: ({fx},{fy}) -> ({mv_x},{mv_y}) {mv_w}x{mv_h}, diff={mv_diff}")

        # 6. Mouse drag on bottom-right corner resizes the floating window.
        edge_x = mv_x + mv_w - 2
        edge_y = mv_y + mv_h - 2
        mx, my = mouse_move_to(mon, mx, my, edge_x, edge_y)
        mon.cmd("mouse_button 1")
        time.sleep(0.06)
        mx, my = mouse_move_to(mon, mx, my, edge_x - 100, edge_y - 60, step=20)
        mon.cmd("mouse_button 0")
        time.sleep(0.45)
        log_rz, _ = base.wait_serial(serial_path, "[lexdesk] window resized id=2", 6.0, proc)
        rz_x, rz_y, rz_w, rz_h = parse_last_geom(
            log_rz, r"\[lexdesk\] window resized id=2 x=(-?\d+) y=(-?\d+) w=(\d+) h=(\d+)"
        )
        check(rz_w < mv_w - 40 and rz_h < mv_h - 30,
              f"edge resize did not shrink window as expected: {mv_w}x{mv_h} -> {rz_w}x{rz_h}")
        _, _, px_rz = base.capture_screen(mon, tmpdir / "resized.ppm")
        rz_diff = base.ppm_changed_pixels(w, h, px_mv, px_rz)
        check(rz_diff > 5000, f"resizing window barely changed pixels: {rz_diff}")
        print(f"  edge-resize id=2: {mv_w}x{mv_h} -> {rz_w}x{rz_h}, diff={rz_diff}")

        # 7. Super+F toggles monocle on and off.
        mon.cmd("sendkey meta_l-f 60")
        base.wait_serial(serial_path, "[lexdesk] monocle workspace=1 enabled=true", 6.0, proc)
        time.sleep(0.5)
        _, _, px_mono = base.capture_screen(mon, tmpdir / "monocle_on.ppm")
        mono_diff = base.ppm_changed_pixels(w, h, px_rz, px_mono)
        check(mono_diff > 20000, f"monocle on barely changed screen: {mono_diff}")
        # Focused window should now span top edge below LexBar at (10, 28).
        check(is_accent_rgb(ppm_pixel(px_mono, w, 10, 28)),
              f"monocle window top border missing at (10, 28): {ppm_pixel(px_mono, w, 10, 28)}")

        mon.cmd("sendkey meta_l-f 60")
        base.wait_serial(serial_path, "[lexdesk] monocle workspace=1 enabled=false", 6.0, proc)
        time.sleep(0.5)
        _, _, px_unmono = base.capture_screen(mon, tmpdir / "monocle_off.ppm")
        unmono_diff = base.ppm_changed_pixels(w, h, px_mono, px_unmono)
        check(unmono_diff > 20000, f"monocle off barely restored screen: {unmono_diff}")
        print(f"  Super+F monocle toggled on/off: diff_on={mono_diff}, diff_off={unmono_diff}")

        # 8. Super+W closes Htop (id=2), then Taskman (id=1), leaving terminal alive.
        mon.cmd("sendkey meta_l-w 60")
        base.wait_serial(serial_path, "[lexdesk] window closed id=2 workspace=1", 8.0, proc)
        time.sleep(0.5)
        mon.cmd("sendkey meta_l-w 60")
        base.wait_serial(serial_path, "[lexdesk] window closed id=1 workspace=1", 8.0, proc)
        time.sleep(0.5)

        base.type_text(mon, "echo AFTERCLOSE\n")
        _, _, _, _, ocr_after = base.wait_screen_ocr(
            mon, tmpdir, "after_close",
            lambda text, _px, _sw, _sh: (not base.OCR_AVAILABLE) or ("afterclose" in base.normalize_ocr(text)),
            timeout=10.0,
        )
        print("  Super+W closed Htop & Taskman cleanly; surviving terminal echoed AFTERCLOSE")

        # 9. Clean ACPI S5 poweroff.
        mon.cmd("system_powerdown")
        rc = proc.wait(timeout=15.0)
        check(rc == 0, f"QEMU exit code after poweroff was {rc} (expected 0)")
        log = base.read_serial(serial_path)
        for marker in (
            "[lexinit] received signal 15; shutting down",
            "[lexinit] shutdown complete; invoking ACPI S5 poweroff",
        ):
            check(marker in log, f"missing shutdown marker {marker!r}")
        check("rt_kernel_panic" not in log and "kernel panic" not in log.lower(),
              "kernel panic reported in serial log")
        print("  clean ACPI S5 poweroff verified")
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
    had_build_dir = (base.KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-windows-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        print("[LexDesk Windows] Building 512 MiB LexOS desktop image (1280x800x32)...")
        base.ensure_lexui_binaries()
        img = base.build_image(tmpdir)

        print("[LexDesk Windows] Booting OVMF/q35/KVM multi-window compositor test...")
        run_windows_gate(img, tmpdir)

        print("[LexDesk Windows] Checking ext4 root partition after poweroff...")
        base.extract_and_fsck(img, tmpdir)
        print(f"  PASS LexDesk Phase 3 multi-window KVM gate elapsed={time.monotonic() - t0:.1f}s")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
