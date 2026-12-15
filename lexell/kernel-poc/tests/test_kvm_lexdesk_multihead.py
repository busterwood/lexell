#!/usr/bin/env python3
"""Live QEMU/KVM multi-head + DP MST LexLink handoff gate for LexDesk.

Phase A (dual GOP heads via test-only fbsim module):
  * /proc/fb lists both heads (LexGOP0 1280x800, LexGOP1 640x400)
  * LexDesk renders Workspace 1 on fb0 and Workspace 2 on fb1 (LexBar pill
    pixels read with QEMU HMP pmemsave)
  * mouse crossing and Super+Comma/Period + Super+Shift variants move
    monitor focus / workspace across fb0 <-> fb1
  * open terminal, Taskman launch, clean ACPI poweroff, e2fsck

Phase B (LexLink display handoff hot-attach):
  * boot single-head desktop, run /usr/bin/modeset_helper --simulate --once
  * kernel /dev/lexlink0 allocates/publishes two linear scanout descriptors
  * LexDesk hot-attaches outputs 1/2 live and maps their WC linear buffers
  * terminal PTY remains alive after hot-attach; Taskman still launches
"""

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
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_lexdesk as base  # noqa: E402

base.KEYMAP["_"] = "shift-minus"
check = base.check
QEMU = base.QEMU


def start_qemu(img: Path, tmpdir: Path, tag: str):
    ovmf_code, ovmf_vars_src = base.find_ovmf()
    ovmf_vars = tmpdir / f"{tag}_OVMF_VARS.4m.fd"
    shutil.copy2(ovmf_vars_src, ovmf_vars)
    mon_path = tmpdir / f"{tag}_mon.sock"
    if mon_path.exists():
        mon_path.unlink()
    serial_path = tmpdir / f"{tag}_serial.log"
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
    mon = base.HmpMonitor(mon_path, timeout=10.0)
    return proc, mon, serial_path, serial_f


def parse_fb_heads(log: str) -> dict[int, tuple[int, int, int, int]]:
    out: dict[int, tuple[int, int, int, int]] = {}
    for m in re.finditer(r"\[core 0\] fb(\d+) phys=0x([0-9a-fA-F]+) (\d+)x(\d+) pitch=(\d+)", log):
        out[int(m.group(1))] = (
            int(m.group(2), 16), int(m.group(3)), int(m.group(4)), int(m.group(5))
        )
    return out


def pmemsave_raw(mon: base.HmpMonitor, phys: int, length: int, path: Path) -> bytes:
    if path.exists():
        path.unlink()
    resp = mon.cmd(f'pmemsave 0x{phys:x} 0x{length:x} "{path}"')
    deadline = time.monotonic() + 3.0
    while time.monotonic() < deadline:
        if path.exists() and path.stat().st_size >= length:
            return path.read_bytes()[:length]
        time.sleep(0.02)
    check(path.exists(), f"pmemsave did not produce {path}; monitor response: {resp!r}")
    return path.read_bytes()


def ppm_pixel(px: bytes, w: int, x: int, y: int) -> tuple[int, int, int]:
    off = (y * w + x) * 3
    return px[off], px[off + 1], px[off + 2]


ACCENT_RGB = (128, 168, 233)


def is_accent_rgb(px: tuple[int, int, int]) -> bool:
    return abs(px[0] - ACCENT_RGB[0]) <= 8 and abs(px[1] - ACCENT_RGB[1]) <= 8 and abs(px[2] - ACCENT_RGB[2]) <= 8


def pixel_bgrx(raw: bytes, pitch: int, x: int, y: int) -> tuple[int, int, int]:
    off = y * pitch + x * 4
    # fb_raster writes byte0=B, byte1=G, byte2=R, byte3=X.
    return raw[off], raw[off + 1], raw[off + 2]


ACCENT = (233, 168, 128)  # 0x89b4fa@235 over bar bg, BGRX bytes


def is_accent(px: tuple[int, int, int]) -> bool:
    return abs(px[0] - ACCENT[0]) <= 8 and abs(px[1] - ACCENT[1]) <= 8 and abs(px[2] - ACCENT[2]) <= 8


def shutdown_and_fsck(proc, mon, serial_path: Path, img: Path, tmpdir: Path) -> str:
    mon.cmd("system_powerdown")
    try:
        rc = proc.wait(timeout=15.0)
    except subprocess.TimeoutExpired:
        tail = "\n".join(base.read_serial(serial_path).splitlines()[-40:])
        raise AssertionError(f"QEMU did not exit after ACPI system_powerdown\n{tail}")
    check(rc == 0, f"QEMU exit code was {rc}")
    log = base.read_serial(serial_path)
    check("rt_kernel_panic" not in log and "kernel panic" not in log.lower(),
          "kernel panic reported in serial log")
    for marker in (
        "[lexinit] received signal 15; shutting down",
        "[lexinit] shutdown complete; invoking ACPI S5 poweroff",
    ):
        check(marker in log, f"missing shutdown marker {marker!r}")
    base.extract_and_fsck(img, tmpdir)
    return log


def wait_screen_has(mon, tmpdir, tag, needle, timeout=8.0):
    return base.wait_screen_ocr(
        mon, tmpdir, tag,
        lambda text, _px, _w, _h: (not base.OCR_AVAILABLE) or (needle in base.normalize_ocr(text)),
        timeout=timeout,
    )


def phase_a_dual_gop(tmpdir: Path) -> None:
    work = tmpdir / "dual"
    work.mkdir(parents=True)
    print("[MultiHead A] Building 512 MiB image with simulated 2nd GOP head...")
    img = base.build_image(work, fbsim=True)
    print("[MultiHead A] Booting dual-head LexDesk...")
    proc, mon, serial_path, serial_f = start_qemu(img, work, "dual")
    try:
        base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        time.sleep(0.8)
        log = base.read_serial(serial_path)
        for marker in (
            "[core 0] fbsim: simulated /dev/fb1",
            "[lexdesk] outputs=2",
            "[lexdesk] output=0 workspace=1",
            "[lexdesk] output=1 workspace=2",
            "[lexdesk] mapped output=0 1280x800",
            "[lexdesk] mapped output=1 640x400",
        ):
            check(marker in log, f"missing serial marker {marker!r}\n{log[-3000:]}")

        # /proc/fb must list one line per active head.
        base.type_text(mon, "cat /proc/fb\n")
        time.sleep(0.6)
        if base.OCR_AVAILABLE:
            def procfb_pred(text: str) -> bool:
                norm = base.normalize_ocr(text)
                return norm.count("lexgop") >= 2 and "1280x800" in norm and "640x400" in norm

            shot, w, h, px, ocr = base.wait_screen_ocr(
                mon, work, "procfb", lambda text, _px, _w, _h: procfb_pred(text), timeout=8.0
            )
            print("  /proc/fb OCR verified both LexGOP0 and LexGOP1")
        else:
            time.sleep(0.5)

        # Pixel-level workspace routing: fb0 pill 1 active, fb1 pill 2 active.
        heads = parse_fb_heads(log)
        check(0 in heads and 1 in heads, f"boot log did not report 2 fb heads: {heads}")
        p0, w0, h0, pitch0 = heads[0]
        p1, w1, h1, pitch1 = heads[1]
        check((w0, h0) == (1280, 800) and (w1, h1) == (640, 400),
              f"unexpected head geometry fb0={w0}x{h0} fb1={w1}x{h1}")
        shot0 = work / "fb0_screen.ppm"
        sw, sh, spx = base.capture_screen(mon, shot0)
        check((sw, sh) == (w0, h0), f"QEMU screen is {sw}x{sh}, expected fb0 {w0}x{h0}")
        check(is_accent_rgb(ppm_pixel(spx, sw, 10, 12)),
              f"fb0 active pill 1 not accent: {ppm_pixel(spx, sw, 10, 12)}")
        check(not is_accent_rgb(ppm_pixel(spx, sw, 35, 12)),
              "fb0 pill 2 unexpectedly active")
        raw1 = pmemsave_raw(mon, p1, pitch1 * h1, work / "fb1.raw")
        check(not is_accent(pixel_bgrx(raw1, pitch1, 10, 12)),
              "fb1 pill 1 unexpectedly active")
        check(is_accent(pixel_bgrx(raw1, pitch1, 35, 12)),
              f"fb1 active pill 2 not accent: {pixel_bgrx(raw1, pitch1, 35, 12)}")
        print("  fb0 renders Workspace 1 (pill 1 accent), fb1 renders Workspace 2 (pill 2 accent)")

        # Mouse crosses from fb0 (global x=640) to fb1 (x>=1280).
        moved = False
        for _ in range(16):
            mon.cmd("mouse_move 120 0")
            time.sleep(0.08)
            if "[lexdesk] cursor monitor=1 workspace=2" in base.read_serial(serial_path):
                moved = True
                break
        check(moved, "mouse cursor never crossed from fb0 to fb1")
        print("  mouse crossed fb0 -> fb1, focus/workspace switched to monitor 1 / workspace 2")

        # Super+Comma/Period focus keys and Super+Shift move keys.
        mon.cmd("sendkey meta_l-comma 60")
        base.wait_serial(serial_path, "[lexdesk] focus monitor=0 workspace=1", 5.0, proc)
        mon.cmd("sendkey meta_l-dot 60")
        base.wait_serial(serial_path, "[lexdesk] focus monitor=1 workspace=2", 5.0, proc)
        mon.cmd("sendkey meta_l-comma 60")
        base.wait_serial(serial_path, "[lexdesk] focus monitor=0 workspace=1", 5.0, proc)
        mon.cmd("sendkey shift-meta_l-dot 60")
        base.wait_serial(serial_path, "[lexdesk] moved workspace=1 to monitor=1", 5.0, proc)
        time.sleep(0.5)
        # Workspaces swapped: fb0 shows ws2, fb1 shows ws1.
        raw1b = pmemsave_raw(mon, p1, pitch1 * h1, work / "fb1_after_move.raw")
        check(is_accent(pixel_bgrx(raw1b, pitch1, 10, 12)),
              f"fb1 did not switch to active pill 1 after move: {pixel_bgrx(raw1b, pitch1, 10, 12)}")
        check(not is_accent(pixel_bgrx(raw1b, pitch1, 35, 12)),
              "fb1 pill 2 still active after move")
        print("  Super+Comma/Period focus and Super+Shift+Period workspace move verified")

        # Terminal PTY and Taskman remain functional after monitor transitions.
        base.type_text(mon, "echo DUALALIVE\n")
        time.sleep(0.5)
        shot, w, h, px, ocr = wait_screen_has(mon, work, "dual_alive", "dual", timeout=8.0)
        if base.OCR_AVAILABLE:
            check("dual" in base.normalize_ocr(ocr), f"terminal not alive after transitions:\n{ocr}")
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        time.sleep(0.8)
        check(proc.poll() is None, "LexDesk crashed after dual-head Taskman launch")

        shutdown_and_fsck(proc, mon, serial_path, img, work)
        print("  PASS Phase A dual-head GOP")
    finally:
        mon.close()
        if proc.poll() is None:
            proc.kill()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        serial_f.close()


def phase_b_mst_hot_attach(tmpdir: Path) -> None:
    work = tmpdir / "mst"
    work.mkdir(parents=True)
    print("[MultiHead B] Building 512 MiB single-head image for MST hot-attach...")
    img = base.build_image(work, fbsim=False)
    print("[MultiHead B] Booting single-head LexDesk, then publishing LexLink descriptors...")
    proc, mon, serial_path, serial_f = start_qemu(img, work, "mst")
    try:
        base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        time.sleep(0.7)
        log = base.read_serial(serial_path)
        check("[lexdesk] outputs=1" in log, "expected single GOP head at boot")
        base.type_text(mon, "echo PREHOT\n")
        time.sleep(0.45)
        if base.OCR_AVAILABLE:
            shot, w, h, px, ocr = wait_screen_has(mon, work, "prehot", "prehot", timeout=8.0)
            check("prehot" in base.normalize_ocr(ocr), f"terminal pre-hot attach echo failed:\n{ocr}")

        base.type_text(mon, "modeset_helper --simulate --once\n")
        base.wait_serial(serial_path, "[lexdesk] hot-attach output=1 workspace=2", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] hot-attach output=2 workspace=3", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] mapped output=1 640x400 pitch=2560", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] mapped output=2 480x320 pitch=1920", 10.0, proc)
        log = base.read_serial(serial_path)
        # Parse helper's console echo of the LexLink descriptors (phys addresses).
        m1 = re.search(r"head=1 width=640 height=400 pitch=2560 phys=0x([0-9a-fA-F]+)", log)
        check(m1 is not None, f"missing LexLink head=1 descriptor in serial log\n{log[-3000:]}")
        phys1 = int(m1.group(1), 16)
        time.sleep(0.6)
        raw1 = pmemsave_raw(mon, phys1, 640 * 400 * 4, work / "mst_head1.raw")
        nz = sum(1 for b in raw1 if b != 0)
        print(f"  hot-attached head1 phys=0x{phys1:x} nonzero_bytes={nz}")
        check(not is_accent(pixel_bgrx(raw1, 640 * 4, 10, 12)),
              "hot-attached head 1 pill 1 unexpectedly active")
        check(is_accent(pixel_bgrx(raw1, 640 * 4, 35, 12)),
              f"hot-attached head 1 workspace 2 not rendered: {pixel_bgrx(raw1, 640 * 4, 35, 12)}")
        print("  LexDesk hot-attached MST outputs 1/2 live and composited Workspace 2 into linear scanout")

        # Leak gate: modeset_helper samples live_pages three times across
        # hot-attach render steady state; the last two samples must match.
        deadline = time.monotonic() + 8.0
        vals: list[str] = []
        while time.monotonic() < deadline:
            vals = re.findall(r"\[modeset_helper\] live_pages=(\d+)", base.read_serial(serial_path))
            if len(vals) >= 3:
                break
            time.sleep(0.1)
        check(len(vals) >= 3, f"modeset_helper did not report 3 live_pages samples: {vals}")
        live_a, live_b = int(vals[-2]), int(vals[-1])
        check(live_a == live_b,
              f"physical frame leak during hot-attach render: {live_a} -> {live_b}")
        print(f"  live_pages steady across hot-attach render ({vals[0]} -> {live_a} -> {live_b}, 0 leaked frames)")

        # Open terminal PTY must survive hot-attach.
        base.type_text(mon, "echo POSTHOT\n")
        time.sleep(0.5)
        if base.OCR_AVAILABLE:
            shot, w, h, px, ocr = wait_screen_has(mon, work, "posthot", "posthot", timeout=8.0)
            check("posthot" in base.normalize_ocr(ocr), f"terminal died after hot attach:\n{ocr}")
        check(proc.poll() is None, "LexDesk crashed after LexLink hot attach")
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        time.sleep(0.8)
        check(proc.poll() is None, "Taskman launch failed after hot attach")

        shutdown_and_fsck(proc, mon, serial_path, img, work)
        print("  PASS Phase B DP MST LexLink hot-attach")
    finally:
        mon.close()
        if proc.poll() is None:
            proc.kill()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
        serial_f.close()


def main() -> int:
    base.check(base.LXLC.is_file() and os.access(base.LXLC, os.X_OK), f"lxlc not found: {base.LXLC}")
    base.ensure_lexui_binaries()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-multihead-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        phase_a_dual_gop(tmpdir)
        phase_b_mst_hot_attach(tmpdir)
        print(f"  PASS LexDesk multi-head + MST hot-attach gate elapsed={time.monotonic() - t0:.1f}s")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
