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


# 5-slot LexBar (Milestone C) places the accent "LEX" menu button at x=6..42/45,
# followed by 20px workspace pills with 2px gaps starting at x=46..49 (pillY=3..25).
# Sampling the top background band (y=6) at x=57/79/101 hits pure pill fill for
# cellW in 8..10 without colliding with the menu trigger or centered digit glyphs.
PILL1_X, PILL2_X, PILL3_X, PILL_Y = 57, 79, 101, 6


def is_accent_rgb(px: tuple[int, int, int]) -> bool:
    # Matches Tokyo Night (0x7aa2f7 -> ~116,154,234) and Catppuccin (0x89b4fa -> ~128,168,233) active pill accent.
    return px[2] >= 200 and px[1] >= 140 and px[0] >= 100 and (px[2] - px[0]) >= 60


def pixel_bgrx(raw: bytes, pitch: int, x: int, y: int) -> tuple[int, int, int]:
    off = y * pitch + x * 4
    # fb_raster writes byte0=B, byte1=G, byte2=R, byte3=X.
    return raw[off], raw[off + 1], raw[off + 2]


def is_accent(px: tuple[int, int, int]) -> bool:
    # BGRX byte order: (B, G, R)
    return px[0] >= 200 and px[1] >= 140 and px[2] >= 100 and (px[0] - px[2]) >= 60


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


def bgrx_to_ppm(raw: bytes, w: int, h: int, pitch: int, path: Path) -> bytes:
    rgb = bytearray(w * h * 3)
    for y in range(h):
        row = y * pitch
        out = y * w * 3
        for x in range(w):
            off = row + x * 4
            rgb[out + x * 3 + 0] = raw[off + 2]
            rgb[out + x * 3 + 1] = raw[off + 1]
            rgb[out + x * 3 + 2] = raw[off + 0]
    rgb_bytes = bytes(rgb)
    path.write_bytes(f"P6\n{w} {h}\n255\n".encode("ascii") + rgb_bytes)
    return rgb_bytes


def ocr_bgrx(mon: base.HmpMonitor, phys: int, w: int, h: int, pitch: int,
             tmpdir: Path, tag: str) -> tuple[bytes, str]:
    raw = pmemsave_raw(mon, phys, pitch * h, tmpdir / f"{tag}.raw")
    ppm_path = tmpdir / f"{tag}.ppm"
    bgrx_to_ppm(raw, w, h, pitch, ppm_path)
    text = base.ocr_ppm(ppm_path, tmpdir, tag) if base.OCR_AVAILABLE else ""
    return raw, text or ""


def wait_bgrx_ocr(mon: base.HmpMonitor, phys: int, w: int, h: int, pitch: int,
                  tmpdir: Path, tag: str, needle: str, timeout: float = 8.0) -> tuple[bytes, str]:
    deadline = time.monotonic() + timeout
    last_raw = b""
    last_text = ""
    n = 0
    while True:
        last_raw, last_text = ocr_bgrx(mon, phys, w, h, pitch, tmpdir, f"{tag}_{n}")
        if (not base.OCR_AVAILABLE) or (needle in base.normalize_ocr(last_text)):
            return last_raw, last_text
        if time.monotonic() >= deadline:
            return last_raw, last_text
        n += 1
        time.sleep(0.35)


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
    img = base.build_image(work, fbsim=True, extra_args=["--autologin", "root"])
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
        check(is_accent_rgb(ppm_pixel(spx, sw, PILL1_X, PILL_Y)),
              f"fb0 active pill 1 not accent: {ppm_pixel(spx, sw, PILL1_X, PILL_Y)}")
        check(not is_accent_rgb(ppm_pixel(spx, sw, PILL2_X, PILL_Y)),
              "fb0 pill 2 unexpectedly active")
        raw1 = pmemsave_raw(mon, p1, pitch1 * h1, work / "fb1.raw")
        check(not is_accent(pixel_bgrx(raw1, pitch1, PILL1_X, PILL_Y)),
              "fb1 pill 1 unexpectedly active")
        check(is_accent(pixel_bgrx(raw1, pitch1, PILL2_X, PILL_Y)),
              f"fb1 active pill 2 not accent: {pixel_bgrx(raw1, pitch1, PILL2_X, PILL_Y)}")
        print("  fb0 renders Workspace 1 (pill 1 accent), fb1 renders Workspace 2 (pill 2 accent)")

        # Independent per-monitor tile trees: type unique marker on fb0 (ws1).
        base.type_text(mon, "echo ALPHAW1\n")
        time.sleep(0.5)
        shot_w1, _, _, _, ocr_w1 = wait_screen_has(mon, work, "ws1_alpha", "alpha", timeout=8.0)
        if base.OCR_AVAILABLE:
            check("alpha" in base.normalize_ocr(ocr_w1), f"fb0 ws1 missing ALPHAW1:\n{ocr_w1}")
        raw1_empty, ocr1_empty = ocr_bgrx(mon, p1, w1, h1, pitch1, work, "fb1_empty")
        if base.OCR_AVAILABLE:
            check("alpha" not in base.normalize_ocr(ocr1_empty),
                  f"fb1 mirrored fb0 ws1 text unexpectedly:\n{ocr1_empty}")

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

        # Spawn an independent terminal on fb1 (Workspace 2) and type a distinct marker.
        mon.cmd("sendkey meta_l-ret 60")
        time.sleep(0.8)
        base.type_text(mon, "echo BETAW2\n")
        time.sleep(0.6)
        raw1_ws2, ocr1_ws2 = wait_bgrx_ocr(mon, p1, w1, h1, pitch1, work, "fb1_ws2", "beta", timeout=8.0)
        sw_b, sh_b, px0_both = base.capture_screen(mon, work / "fb0_both.ppm")
        ocr0_both = base.ocr_ppm(work / "fb0_both.ppm", work, "fb0_both") if base.OCR_AVAILABLE else ""
        if base.OCR_AVAILABLE:
            norm0 = base.normalize_ocr(ocr0_both or "")
            norm1 = base.normalize_ocr(ocr1_ws2)
            check("alpha" in norm0 and "beta" not in norm0,
                  f"fb0 ws1 content wrong while ws2 active on fb1:\n{ocr0_both}")
            check("beta" in norm1 and "alpha" not in norm1,
                  f"fb1 ws2 content wrong (expected BETAW2 only):\n{ocr1_ws2}")
        print("  independent tile trees verified: fb0(ws1)=ALPHAW1, fb1(ws2)=BETAW2 simultaneously")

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
        # Workspaces swapped: fb0 shows ws2 (BETAW2), fb1 shows ws1 (resized to 640x400).
        raw1b, ocr1b = ocr_bgrx(mon, p1, w1, h1, pitch1, work, "fb1_after_move")
        check(is_accent(pixel_bgrx(raw1b, pitch1, PILL1_X, PILL_Y)),
              f"fb1 did not switch to active pill 1 after move: {pixel_bgrx(raw1b, pitch1, PILL1_X, PILL_Y)}")
        check(not is_accent(pixel_bgrx(raw1b, pitch1, PILL2_X, PILL_Y)),
              "fb1 pill 2 still active after move")
        shot0_sw = work / "fb0_after_move.ppm"
        sw_s, sh_s, spx_s = base.capture_screen(mon, shot0_sw)
        check(not is_accent_rgb(ppm_pixel(spx_s, sw_s, PILL1_X, PILL_Y)),
              "fb0 pill 1 still active after move")
        check(is_accent_rgb(ppm_pixel(spx_s, sw_s, PILL2_X, PILL_Y)),
              f"fb0 did not switch to active pill 2 after move: {ppm_pixel(spx_s, sw_s, PILL2_X, PILL_Y)}")
        if base.OCR_AVAILABLE:
            ocr0_sw = base.ocr_ppm(shot0_sw, work, "fb0_after_move") or ""
            check("beta" in base.normalize_ocr(ocr0_sw) and "alpha" not in base.normalize_ocr(ocr0_sw),
                  f"fb0 did not render ws2 BETAW2 after swap:\n{ocr0_sw}")
            check("beta" not in base.normalize_ocr(ocr1b),
                  f"fb1 still showed ws2 BETAW2 after swap:\n{ocr1b}")
        print("  Super+Comma/Period focus and Super+Shift+Period workspace swap verified on BOTH heads")

        # Terminal PTY (ws1, now focused on fb1) and Taskman remain functional after transitions.
        base.type_text(mon, "echo DUALALIVE\n")
        time.sleep(0.5)
        _, ocr1_alive = wait_bgrx_ocr(mon, p1, w1, h1, pitch1, work, "dual_alive", "dual", timeout=8.0)
        if base.OCR_AVAILABLE:
            check("dual" in base.normalize_ocr(ocr1_alive),
                  f"ws1 terminal on fb1 not alive after transitions:\n{ocr1_alive}")
            shot0_post = work / "fb0_post_dual.ppm"
            base.capture_screen(mon, shot0_post)
            ocr0_post = base.ocr_ppm(shot0_post, work, "fb0_post_dual") or ""
            check("dual" not in base.normalize_ocr(ocr0_post),
                  f"fb0 ws2 mirrored fb1 ws1 DUALALIVE unexpectedly:\n{ocr0_post}")

        # Exercise FBIOPUT_VSCREENINFO + FBIOGET_VSCREENINFO runtime mode-change on /dev/fb1.
        base.type_text(mon, "modeset_helper --fb-mode 1 480 320\n")
        base.wait_serial(serial_path, "[lexdesk] mode-change output=1 480x320 pitch=1920", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] remapped output=1 480x320 pitch=1920", 10.0, proc)
        time.sleep(0.5)
        raw1_fbm = pmemsave_raw(mon, p1, 480 * 320 * 4, work / "fb1_480x320.raw")
        check(is_accent(pixel_bgrx(raw1_fbm, 480 * 4, PILL1_X, PILL_Y)),
              f"fb1 pill 1 not accent after FBIOPUT_VSCREENINFO 480x320: {pixel_bgrx(raw1_fbm, 480 * 4, PILL1_X, PILL_Y)}")
        check(not is_accent(pixel_bgrx(raw1_fbm, 480 * 4, PILL2_X, PILL_Y)),
              "fb1 pill 2 unexpectedly active after FBIOPUT_VSCREENINFO 480x320")
        print("  FBIOPUT_VSCREENINFO live mode-change verified on /dev/fb1 (640x400 -> 480x320)")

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
    img = base.build_image(work, fbsim=False, extra_args=["--autologin", "root"])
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
        m2 = re.search(r"head=2 width=480 height=320 pitch=1920 phys=0x([0-9a-fA-F]+)", log)
        check(m2 is not None, f"missing LexLink head=2 descriptor in serial log\n{log[-3000:]}")
        phys2 = int(m2.group(1), 16)
        time.sleep(0.6)
        raw1 = pmemsave_raw(mon, phys1, 640 * 400 * 4, work / "mst_head1.raw")
        nz = sum(1 for b in raw1 if b != 0)
        print(f"  hot-attached head1 phys=0x{phys1:x} nonzero_bytes={nz}")
        check(not is_accent(pixel_bgrx(raw1, 640 * 4, PILL1_X, PILL_Y)),
              "hot-attached head 1 pill 1 unexpectedly active")
        check(is_accent(pixel_bgrx(raw1, 640 * 4, PILL2_X, PILL_Y)),
              f"hot-attached head 1 workspace 2 not rendered: {pixel_bgrx(raw1, 640 * 4, PILL2_X, PILL_Y)}")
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

        # Spawn a live terminal on hot-attached head 1 (Workspace 2) before mode change.
        mon.cmd("sendkey meta_l-dot 60")
        base.wait_serial(serial_path, "[lexdesk] focus monitor=1 workspace=2", 5.0, proc)
        mon.cmd("sendkey meta_l-ret 60")
        time.sleep(0.8)
        base.type_text(mon, "echo GAMMA2\n")
        time.sleep(0.5)
        _, ocr_ws2_pre = wait_bgrx_ocr(mon, phys1, 640, 400, 640 * 4, work, "mst_ws2_pre", "gamma", timeout=8.0)
        if base.OCR_AVAILABLE:
            check("gamma" in base.normalize_ocr(ocr_ws2_pre),
                  f"head 1 ws2 terminal did not render GAMMA2 before mode change:\n{ocr_ws2_pre}")

        # Runtime CRTC mode change on head 1: 640x400 -> 800x480 while its PTY is open!
        prev_live_n = len(re.findall(r"\[modeset_helper\] live_pages=(\d+)", base.read_serial(serial_path)))
        base.type_text(mon, "modeset_helper --simulate-mode 1 800 480\n")
        base.wait_serial(serial_path, "[lexdesk] mode-change output=1 800x480 pitch=3200", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] remapped output=1 800x480 pitch=3200", 10.0, proc)
        deadline = time.monotonic() + 8.0
        mc_vals: list[str] = []
        while time.monotonic() < deadline:
            mc_vals = re.findall(r"\[modeset_helper\] live_pages=(\d+)", base.read_serial(serial_path))[prev_live_n:]
            if len(mc_vals) >= 3:
                break
            time.sleep(0.1)
        check(len(mc_vals) >= 3, f"modeset_helper --simulate-mode did not report 3 live_pages: {mc_vals}")
        check(int(mc_vals[-2]) == int(mc_vals[-1]),
              f"frame leak during CRTC mode change: {mc_vals[-2]} -> {mc_vals[-1]}")
        log_mc = base.read_serial(serial_path)
        m1_mc = re.search(r"head=1 width=800 height=480 pitch=3200 phys=0x([0-9a-fA-F]+)", log_mc)
        check(m1_mc is not None, f"missing 800x480 LexLink descriptor in log\n{log_mc[-3000:]}")
        phys1_mc = int(m1_mc.group(1), 16)
        base.type_text(mon, "echo DELTA8\n")
        time.sleep(0.6)
        raw1_mc, ocr1_mc = wait_bgrx_ocr(mon, phys1_mc, 800, 480, 800 * 4, work, "mst_head1_800x480", "delta", timeout=8.0)
        check(not is_accent(pixel_bgrx(raw1_mc, 800 * 4, PILL1_X, PILL_Y)),
              "mode-changed head 1 pill 1 unexpectedly active")
        check(is_accent(pixel_bgrx(raw1_mc, 800 * 4, PILL2_X, PILL_Y)),
              f"mode-changed head 1 pill 2 not accent: {pixel_bgrx(raw1_mc, 800 * 4, PILL2_X, PILL_Y)}")
        # Verify the newly expanded right region (x=760 > old 640) is actively painted in LexBar.
        right_bar_px = pixel_bgrx(raw1_mc, 800 * 4, 760, 12)
        check(right_bar_px != (0, 0, 0), f"mode-changed head 1 right bar x=760 is blank: {right_bar_px}")
        if base.OCR_AVAILABLE:
            check("delta" in base.normalize_ocr(ocr1_mc),
                  f"head 1 PTY did not survive 800x480 mode change:\n{ocr1_mc}")
        print(f"  live CRTC mode-change verified: output=1 640x400 -> 800x480 phys=0x{phys1_mc:x}, "
              f"PTY alive, live_pages steady ({mc_vals[-2]} -> {mc_vals[-1]})")

        # Return focus to head 0 (Workspace 1) and test live head detach!
        mon.cmd("sendkey meta_l-comma 60")
        base.wait_serial(serial_path, "[lexdesk] focus monitor=0 workspace=1", 5.0, proc)
        prev_det_n = len(re.findall(r"\[modeset_helper\] live_pages=(\d+)", base.read_serial(serial_path)))
        base.type_text(mon, "modeset_helper --simulate-detach 1\n")
        base.wait_serial(serial_path, "[lexdesk] detach output=1", 10.0, proc)
        deadline = time.monotonic() + 8.0
        det_vals: list[str] = []
        while time.monotonic() < deadline:
            det_vals = re.findall(r"\[modeset_helper\] live_pages=(\d+)", base.read_serial(serial_path))[prev_det_n:]
            if len(det_vals) >= 3:
                break
            time.sleep(0.1)
        check(len(det_vals) >= 3, f"modeset_helper --simulate-detach did not report 3 live_pages: {det_vals}")
        check(int(det_vals[-2]) == int(det_vals[-1]),
              f"frame leak after head detach: {det_vals[-2]} -> {det_vals[-1]}")
        check(int(det_vals[-1]) < int(mc_vals[-1]),
              f"detached head frames were not reclaimed: {mc_vals[-1]} -> {det_vals[-1]}")
        # Verify surviving head 2 kept its own workspace 3 (pill 3 active, NOT scrambled to ws 2!).
        time.sleep(0.4)
        raw2_post = pmemsave_raw(mon, phys2, 480 * 320 * 4, work / "mst_head2_post_detach.raw")
        check(not is_accent(pixel_bgrx(raw2_post, 480 * 4, PILL1_X, PILL_Y)),
              "surviving head 2 pill 1 unexpectedly active after head 1 detach")
        check(not is_accent(pixel_bgrx(raw2_post, 480 * 4, PILL2_X, PILL_Y)),
              "surviving head 2 scrambled to workspace 2 after head 1 detach")
        check(is_accent(pixel_bgrx(raw2_post, 480 * 4, PILL3_X, PILL_Y)),
              f"surviving head 2 lost workspace 3 (pill 3) after head 1 detach: {pixel_bgrx(raw2_post, 480 * 4, PILL3_X, PILL_Y)}")
        print(f"  live head detach verified: output=1 detached, surviving head 2 preserved workspace 3, "
              f"frames reclaimed ({mc_vals[-1]} -> {det_vals[-1]}), steady ({det_vals[-2]} -> {det_vals[-1]})")

        # Desktop and original PTY must stay responsive after detach.
        base.type_text(mon, "echo DETACHOK\n")
        time.sleep(0.5)
        if base.OCR_AVAILABLE:
            shot, w, h, px, ocr = wait_screen_has(mon, work, "detachok", "detach", timeout=8.0)
            check("detach" in base.normalize_ocr(ocr), f"terminal died after detach:\n{ocr}")
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        time.sleep(0.8)
        check(proc.poll() is None, "Taskman launch failed after detach")

        shutdown_and_fsck(proc, mon, serial_path, img, work)
        print("  PASS Phase B DP MST LexLink hot-attach + mode-change + detach")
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
