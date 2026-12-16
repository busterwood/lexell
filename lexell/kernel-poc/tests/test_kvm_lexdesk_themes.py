#!/usr/bin/env python3
"""Live QEMU/KVM Milestone A Theme & Wallpaper E2E Gate for LexDesk.

Boots an unprivileged uid=1000 LexOS desktop image (1280x800x32) and verifies:
  1. Default Tokyo Night theme & bundled QOI wallpaper load on boot
     ([lexdesk] theme=tokyo-night, [lexdesk] wallpaper=.../tokyo-night/1-default.qoi),
     dark LexBar + Tokyo Night accent on workspace pill 1, wallpaper visible in gaps.
  2. Launching Taskman (Super+T) opens in dark Tokyo Night theme.
  3. Opening the live Theme Picker (Super+Ctrl+T), navigating to flexoki-light
     (Up wraps index 0 -> 8 = flexoki-light), and confirming with Enter:
       - Flips LexBar & desktop wallpaper from dark to light palette
       - Broadcasts upSurfaceTheme live so running Taskman flips from dark to light!
  4. Cycling wallpaper (Super+Ctrl+Space) switches to 2-alt.qoi and visibly updates
     wallpaper pixels in the outer gap margin.
  5. Clean ACPI S5 poweroff + e2fsck -fn on partition 2.
"""

from __future__ import annotations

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


def mean_luma(w: int, h: int, px: bytes, x0: int, y0: int, x1: int, y1: int) -> float:
    x0 = max(0, min(w, x0))
    x1 = max(x0, min(w, x1))
    y0 = max(0, min(h, y0))
    y1 = max(y0, min(h, y1))
    total = 0.0
    n = 0
    for y in range(y0, y1):
        row = y * w * 3
        for x in range(x0, x1):
            k = row + x * 3
            total += 0.299 * px[k] + 0.587 * px[k + 1] + 0.114 * px[k + 2]
            n += 1
    return total / max(1, n)


def region_changed(w: int, h: int, a: bytes, b: bytes, x0: int, y0: int, x1: int, y1: int) -> int:
    changed = 0
    for y in range(max(0, y0), min(h, y1)):
        row = y * w * 3
        for x in range(max(0, x0), min(w, x1)):
            k = row + x * 3
            if a[k] != b[k] or a[k + 1] != b[k + 1] or a[k + 2] != b[k + 2]:
                changed += 1
    return changed


def run_themes_gate(img: Path, tmpdir: Path) -> None:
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
        check("[lexdesk] theme=tokyo-night" in log0,
              f"expected Tokyo Night default theme in serial log:\n{log0[-2000:]}")
        check("tokyo-night/1-default.qoi" in log0,
              f"expected Tokyo Night default wallpaper in serial log:\n{log0[-2000:]}")
        time.sleep(0.6)

        w, h, px_dark = base.capture_screen(mon, tmpdir / "dark_boot.ppm")
        check((w, h) == (1280, 800), f"unexpected screen size {w}x{h}")
        bar_luma_dark = mean_luma(w, h, px_dark, 450, 4, 850, 24)
        gap_luma_dark = mean_luma(w, h, px_dark, 0, 40, 8, 760)
        print(f"  Tokyo Night boot: bar_luma={bar_luma_dark:.1f}, gap_wp_luma={gap_luma_dark:.1f}")
        check(bar_luma_dark < 65.0, f"expected dark Tokyo Night LexBar, got luma={bar_luma_dark:.1f}")
        check(gap_luma_dark < 70.0, f"expected dark Tokyo Night wallpaper in gap, got luma={gap_luma_dark:.1f}")

        # Launch Taskman (Super+T) and wait for it to tile on the right half.
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] window id=1 workspace=1", 12.0, proc)
        time.sleep(1.0)
        _, _, px_tm_dark = base.capture_screen(mon, tmpdir / "taskman_dark.ppm")
        tm_luma_dark = mean_luma(w, h, px_tm_dark, 680, 90, 1240, 740)
        print(f"  Taskman in Tokyo Night: taskman_luma={tm_luma_dark:.1f}")
        check(tm_luma_dark < 90.0, f"expected dark Taskman UI, got luma={tm_luma_dark:.1f}")

        # Open Theme Picker (Super+Ctrl+T), step Up (wraps 0 -> 8 = flexoki-light), press Enter.
        mon.cmd("sendkey meta_l-ctrl-t 60")
        base.wait_serial(serial_path, "[lexdesk] theme picker open current=tokyo-night", 6.0, proc)
        time.sleep(0.35)
        mon.cmd("sendkey up 50")
        base.wait_serial(serial_path, "[lexdesk] theme=flexoki-light lexui_theme_id=22 dark=false", 6.0, proc)
        time.sleep(0.35)
        mon.cmd("sendkey ret 50")
        base.wait_serial(serial_path, "[lexdesk] theme applied=flexoki-light", 6.0, proc)
        time.sleep(1.0)

        _, _, px_light = base.capture_screen(mon, tmpdir / "flexoki_light.ppm")
        bar_luma_light = mean_luma(w, h, px_light, 450, 4, 850, 24)
        gap_luma_light = mean_luma(w, h, px_light, 0, 40, 8, 760)
        tm_luma_light = mean_luma(w, h, px_light, 680, 90, 1240, 740)
        print(f"  Flexoki Light applied: bar_luma={bar_luma_light:.1f}, gap_wp_luma={gap_luma_light:.1f}, "
              f"taskman_luma={tm_luma_light:.1f}")
        check(bar_luma_light > 180.0, f"expected light Flexoki LexBar, got luma={bar_luma_light:.1f}")
        check(gap_luma_light > 180.0, f"expected light Flexoki wallpaper in gap, got luma={gap_luma_light:.1f}")
        check(tm_luma_light > 175.0,
              f"expected Taskman to flip live to Flexoki Light via upSurfaceTheme, got luma={tm_luma_light:.1f}")

        # Cycle wallpaper (Super+Ctrl+Space) -> flexoki-light/2-alt.qoi.
        mon.cmd("sendkey meta_l-ctrl-spc 60")
        base.wait_serial(serial_path, "flexoki-light/2-alt.qoi", 6.0, proc)
        time.sleep(0.6)
        _, _, px_wp2 = base.capture_screen(mon, tmpdir / "flexoki_wp2.ppm")
        # Check outer wallpaper margins (left 0..9 + right 1271..1280 + bottom 791..800).
        wp_diff = (
            region_changed(w, h, px_light, px_wp2, 0, 32, 9, 796)
            + region_changed(w, h, px_light, px_wp2, 1271, 32, 1280, 796)
            + region_changed(w, h, px_light, px_wp2, 0, 791, 1280, 800)
        )
        print(f"  Super+Ctrl+Space wallpaper cycle -> 2-alt.qoi: margin_changed_px={wp_diff}")
        check(wp_diff > 500, f"expected visible wallpaper change in gap margins, got {wp_diff} px")

        # Verify Theme Picker Esc revert restores BOTH flexoki-light theme AND non-default 2-alt.qoi wallpaper!
        mon.cmd("sendkey meta_l-ctrl-t 60")
        base.wait_serial(serial_path, "[lexdesk] theme picker open current=flexoki-light", 6.0, proc)
        time.sleep(0.3)
        mon.cmd("sendkey down 50")  # previews tokyo-night (wraps 8 -> 0)
        time.sleep(0.45)
        mon.cmd("sendkey esc 50")
        log_esc, _ = base.wait_serial(serial_path, "[lexdesk] theme picker cancelled -> flexoki-light", 6.0, proc)
        # Verify the last wallpaper log line after cancel is flexoki-light/2-alt.qoi (NOT 1-default.qoi).
        wp_lines = [ln for ln in log_esc.splitlines() if "[lexdesk] wallpaper=" in ln]
        check(bool(wp_lines) and "flexoki-light/2-alt.qoi" in wp_lines[-1],
              f"Esc revert did not preserve 2-alt.qoi wallpaper; last wallpaper log: {wp_lines[-3:]}")
        time.sleep(0.7)
        _, _, px_rev = base.capture_screen(mon, tmpdir / "flexoki_reverted.ppm")
        rev_bar_luma = mean_luma(w, h, px_rev, 450, 4, 850, 24)
        rev_wp_diff = region_changed(w, h, px_wp2, px_rev, 0, 32, 9, 796)
        print(f"  Theme Picker Esc revert: bar_luma={rev_bar_luma:.1f}, wp2_margin_diff={rev_wp_diff}, last_wp={wp_lines[-1].strip()}")
        check(rev_bar_luma > 180.0, f"Esc revert did not restore light LexBar: luma={rev_bar_luma:.1f}")
        check(rev_wp_diff < 100, f"Esc revert did not restore 2-alt.qoi wallpaper pixels: diff={rev_wp_diff}")

        # Verify Super+Shift+Backspace toggles gaps live off and back on.
        mon.cmd("sendkey meta_l-shift-backspace 60")
        base.wait_serial(serial_path, "[lexdesk] gaps=false", 6.0, proc)
        time.sleep(0.45)
        _, _, px_nogap = base.capture_screen(mon, tmpdir / "nogaps.ppm")
        nogap_diff = region_changed(w, h, px_rev, px_nogap, 0, 32, 9, 796)
        mon.cmd("sendkey meta_l-shift-backspace 60")
        base.wait_serial(serial_path, "[lexdesk] gaps=true", 6.0, proc)
        time.sleep(0.45)
        print(f"  Super+Shift+Backspace gaps toggle: off/on OK (left_margin_diff={nogap_diff} px)")
        check(nogap_diff > 500, f"expected outer gap margin to fill when gaps=false, got diff={nogap_diff}")

        # Clean ACPI S5 shutdown.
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
    had_build_dir = (base.KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-themes-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        print("[LexDesk Themes E2E] Building 512 MiB LexOS desktop image (1280x800x32)...")
        base.ensure_lexui_binaries()
        img = base.build_image(tmpdir)

        print("[LexDesk Themes E2E] Running live KVM theme & wallpaper verification...")
        run_themes_gate(img, tmpdir)

        print("[LexDesk Themes E2E] Checking ext4 root partition after poweroff...")
        base.extract_and_fsck(img, tmpdir)

        print(f"  PASS LexDesk Themes & Wallpaper KVM E2E (elapsed={time.monotonic() - t0:.2f}s)")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
