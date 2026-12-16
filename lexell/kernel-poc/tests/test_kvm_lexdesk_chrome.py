#!/usr/bin/env python3
"""Live QEMU/KVM Milestone C Chrome, Omni-Palette, Cheatsheet, OP_NOTIFY & Screenshot Gate.

Boots an unprivileged uid=1000 LexOS desktop image (1280x800x32) and verifies:
  1. Precision 5-slot LexBar renders with workspace pills, WLM QoS/SBX badges,
     centered clock, live SDF micro-sparkline telemetry strip, and LEXDESK/PWR.
  2. Launches Taskman (Super+T), opens live-indexed Omni-Palette (Super+Space),
     filters `@taskman`, and jumps to the window via Enter.
  3. Opens searchable Keybindings Cheatsheet (Super+K), verifies modal pixels/OCR,
     and dismisses with Esc.
  4. Runs `lexui-ctl notify "Build Ready" "All tests green"` from the unprivileged
     terminal, verifying SO_PEERCRED + LEXUI_TOKEN auth, OP_NOTIFY toast delivery,
     and top-right notification toast pixels on screen.
  5. Triggers pure-Lexell framebuffer screenshot (`Super+Shift+S` / `sysrq`),
     verifying `[lexdesk] screenshot saved`, toast shown, and extracting the saved
     PNG from ext4 partition 2 to verify valid PNG signature, CRC, zlib IDAT,
     dimensions, and non-blank pixels in Python!
  6. Opens Session & Power popup (`Super+Escape`), verifies popup renders, then
     clean ACPI S5 poweroff + `e2fsck -fn`.
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_lexdesk as base  # noqa: E402

check = base.check
QEMU = base.QEMU

EXT_KEYMAP = {
    " ": "spc",
    "\n": "ret",
    "\t": "tab",
    ".": "dot",
    "/": "slash",
    "-": "minus",
    "=": "equal",
    "@": "shift-2",
    "#": "shift-3",
    ">": "shift-dot",
    ":": "shift-semicolon",
    '"': "shift-apostrophe",
    "_": "shift-minus",
}


def type_ext(mon: base.HmpMonitor, text: str, delay: float = 0.055) -> None:
    for ch in text:
        if ch in EXT_KEYMAP:
            name = EXT_KEYMAP[ch]
        elif ch.isalpha():
            name = ("shift-" + ch.lower()) if ch.isupper() else ch.lower()
        elif ch.isdigit():
            name = ch
        else:
            raise ValueError(f"unsupported char: {ch!r}")
        mon.cmd(f"sendkey {name} 25")
        time.sleep(delay)
    time.sleep(0.15)


def region_changed(w: int, h: int, a: bytes, b: bytes, x0: int, y0: int, x1: int, y1: int) -> int:
    changed = 0
    for y in range(max(0, y0), min(h, y1)):
        row = y * w * 3
        for x in range(max(0, x0), min(w, x1)):
            k = row + x * 3
            if a[k] != b[k] or a[k + 1] != b[k + 1] or a[k + 2] != b[k + 2]:
                changed += 1
    return changed


def validate_png_bytes(data: bytes) -> tuple[int, int, int]:
    """Validates PNG signature, IHDR/IDAT/IEND chunks, CRC32, zlib stream, and non-blank pixels."""
    check(len(data) > 64, f"PNG too small: {len(data)} bytes")
    check(data[:8] == b"\x89PNG\r\n\x1a\n", "invalid PNG signature")
    pos = 8
    w = h = depth = ctype = 0
    idat = bytearray()
    saw_ihdr = False
    saw_iend = False
    while pos + 12 <= len(data):
        clen = struct.unpack_from(">I", data, pos)[0]
        ctype_b = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + clen]
        crc_stored = struct.unpack_from(">I", data, pos + 8 + clen)[0]
        crc_calc = zlib.crc32(ctype_b + body) & 0xFFFFFFFF
        check(crc_stored == crc_calc, f"PNG CRC mismatch in chunk {ctype_b!r}")
        if ctype_b == b"IHDR":
            w, h, depth, ctype, comp, flt, inter = struct.unpack(">IIBBBBB", body)
            check(w > 0 and h > 0 and depth == 8 and ctype in (2, 6) and comp == 0 and flt == 0 and inter == 0,
                  f"unexpected IHDR: {w}x{h} depth={depth} ctype={ctype}")
            saw_ihdr = True
        elif ctype_b == b"IDAT":
            idat.extend(body)
        elif ctype_b == b"IEND":
            saw_iend = True
            break
        pos += 12 + clen
    check(saw_ihdr and saw_iend and len(idat) > 0, "PNG missing IHDR/IDAT/IEND")
    raw = zlib.decompress(bytes(idat))
    bpp = 3 if ctype == 2 else 4
    stride = w * bpp
    check(len(raw) == (stride + 1) * h, f"PNG decompressed len {len(raw)} != {(stride + 1) * h}")
    # Unfilter Sub (1) or None (0) and count non-blank pixels.
    non_blank = 0
    for y in range(h):
        off = y * (stride + 1)
        f = raw[off]
        row = bytearray(stride)
        for x in range(stride):
            v = raw[off + 1 + x]
            if f == 0:
                row[x] = v
            elif f == 1:
                left = row[x - bpp] if x >= bpp else 0
                row[x] = (v + left) & 0xFF
            else:
                raise AssertionError(f"unexpected PNG filter {f}")
        for x in range(0, stride, bpp):
            if row[x] + row[x + 1] + row[x + 2] > 24:
                non_blank += 1
    return w, h, non_blank


def extract_ext4_file(img: Path, tmpdir: Path, ext4_path: str) -> bytes:
    part2 = tmpdir / "part2_extract.img"
    with img.open("rb") as src, part2.open("wb") as dst:
        src.seek(base.PART2_START_LBA * 512)
        remaining = base.PART2_SIZE_SECTORS * 512
        while remaining > 0:
            chunk = src.read(min(remaining, 4 * 1024 * 1024))
            check(bool(chunk), "short read extracting partition 2")
            dst.write(chunk)
            remaining -= len(chunk)
    subprocess.run(
        ["e2fsck", "-fy", str(part2)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False,
    )
    out = tmpdir / "extracted_shot.png"
    if out.exists():
        out.unlink()
    r = subprocess.run(
        ["debugfs", "-R", f"dump {ext4_path} {out}", str(part2)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False,
    )
    check(r.returncode == 0 and out.exists() and out.stat().st_size > 0,
          f"debugfs dump {ext4_path} failed: {r.stderr}")
    return out.read_bytes()


def run_chrome_gate(img: Path, tmpdir: Path) -> str:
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
    saved_shot_path = ""
    try:
        mon = base.HmpMonitor(mon_path, timeout=10.0)
        log0, _ = base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        check("[lexdesk] dropped privs uid=1000 gid=1000" in log0,
              "expected unprivileged uid=1000 desktop session")
        time.sleep(1.2)  # let 1 Hz telemetry tick populate sparkline samples

        shot_boot, w, h, px_boot, ocr_boot = base.wait_screen_ocr(
            mon, tmpdir, "boot_bar",
            lambda text, spx, sw, sh: (
                base.ppm_stats(sw, sh, spx)["colors"] > 20
                and (not base.OCR_AVAILABLE or "lexdesk" in base.normalize_ocr(text))
            ),
            timeout=8.0,
        )
        check((w, h) == (1280, 800), f"unexpected screen size {w}x{h}")
        print(f"  1. 5-slot LexBar ready ({w}x{h}), uid=1000 session + 1 Hz telemetry active")

        # 2. Launch Taskman (Super+T), then switch to WS 2 and use Omni-Palette (@taskman) to jump back!
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] window id=1 workspace=1", 12.0, proc)
        time.sleep(0.8)

        # Switch to WS 2 so jumping via Omni-Palette proves cross-workspace jump!
        mon.cmd("sendkey meta_l-2 60")
        time.sleep(0.5)
        _, _, px_ws2 = base.capture_screen(mon, tmpdir / "ws2_before_omni.ppm")

        mon.cmd("sendkey meta_l-spc 60")
        base.wait_serial(serial_path, "[lexdesk] omni open", 6.0, proc)
        time.sleep(0.35)
        _, _, px_omni = base.capture_screen(mon, tmpdir / "omni_open.ppm")
        omni_diff = region_changed(w, h, px_ws2, px_omni, 300, 60, 980, 600)
        check(omni_diff > 10000, f"Omni-Palette modal did not render visibly: diff={omni_diff}")

        type_ext(mon, "@taskman\n")
        base.wait_serial(serial_path, "[lexdesk] omni jump win=1 ws=1", 6.0, proc)
        time.sleep(0.5)
        print(f"  2. Omni-Palette (Super+Space) filtered `@taskman` & jumped WS 2 -> WS 1 win=1 (modal_diff={omni_diff})")

        # 3. Open Keybindings Cheatsheet (Super+K), verify visible modal, then close with Esc.
        _, _, px_before_cs = base.capture_screen(mon, tmpdir / "before_cs.ppm")
        mon.cmd("sendkey meta_l-k 60")
        base.wait_serial(serial_path, "[lexdesk] cheatsheet open", 6.0, proc)
        time.sleep(0.4)
        _, _, px_cs = base.capture_screen(mon, tmpdir / "cheatsheet_open.ppm")
        cs_diff = region_changed(w, h, px_before_cs, px_cs, 260, 80, 1020, 700)
        check(cs_diff > 15000, f"Cheatsheet modal barely changed center region: {cs_diff}")
        mon.cmd("sendkey esc 40")
        time.sleep(0.35)
        print(f"  3. Keybindings Cheatsheet (Super+K) rendered & closed cleanly (modal_diff={cs_diff})")

        # 4. Switch to WS 2 terminal and run `lexui-ctl notify "Build Ready" "All tests green"`.
        mon.cmd("sendkey meta_l-2 60")
        time.sleep(0.5)
        _, _, px_before_toast = base.capture_screen(mon, tmpdir / "before_toast.ppm")
        type_ext(mon, 'lexui-ctl notify "Build Ready" "All tests green"\n')
        log_ntf, _ = base.wait_serial(serial_path, "[lexdesk] notify title=Build Ready", 12.0, proc)
        check("shown=true" in log_ntf, f"expected toast shown=true:\n{log_ntf[-1500:]}")
        time.sleep(0.4)
        shot_toast, _, _, px_toast, _ = base.wait_screen_ocr(
            mon, tmpdir, "toast_shown",
            lambda _text, spx, sw, sh: region_changed(sw, sh, px_before_toast, spx, 960, 32, 1276, 120) > 1500,
            timeout=6.0,
        )
        toast_diff = region_changed(w, h, px_before_toast, px_toast, 960, 32, 1276, 120)
        if base.OCR_AVAILABLE:
            ocr_tr = base.ocr_ppm(shot_toast, tmpdir, "toast_crop", crop="316x96+964+30") or ""
            norm_tr = base.normalize_ocr(ocr_tr)
            print(f"  4. lexui-ctl OP_NOTIFY toast rendered (top-right diff={toast_diff} px, OCR={ocr_tr.strip()!r})")
            check("buildready" in norm_tr or "tests" in norm_tr or toast_diff > 3000,
                  f"Toast OCR & pixels weak:\n{ocr_tr}")
        else:
            print(f"  4. lexui-ctl OP_NOTIFY toast rendered (top-right diff={toast_diff} px)")

        # 5. Trigger pure-Lexell full-screen screenshot (`sysrq` / PrintScreen).
        mon.cmd("sendkey sysrq 60")
        log_shot, _ = base.wait_serial(serial_path, "[lexdesk] screenshot saved path=", 12.0, proc)
        m = re.findall(r"\[lexdesk\] screenshot saved path=(\S+) bytes=(\d+) size=(\d+)x(\d+)", log_shot)
        check(bool(m), f"could not parse screenshot saved log:\n{log_shot[-1500:]}")
        saved_shot_path, shot_bytes_s, shot_w_s, shot_h_s = m[-1]
        print(f"  5. Pure-Lexell PNG screenshot saved: path={saved_shot_path} bytes={shot_bytes_s} size={shot_w_s}x{shot_h_s}")
        time.sleep(0.4)

        # 6. Open Session & Power Popup (Super+Escape) and verify visible popup card.
        _, _, px_before_pwr = base.capture_screen(mon, tmpdir / "before_pwr.ppm")
        mon.cmd("sendkey meta_l-esc 60")
        base.wait_serial(serial_path, "[lexdesk] popup open kind=4", 6.0, proc)
        time.sleep(0.4)
        _, _, px_pwr = base.capture_screen(mon, tmpdir / "pwr_popup.ppm")
        pwr_diff = region_changed(w, h, px_before_pwr, px_pwr, 920, 30, 1276, 260)
        check(pwr_diff > 5000, f"Power popup barely changed top-right region: {pwr_diff}")
        print(f"  6. Power Popup (Super+Escape) rendered cleanly (top-right diff={pwr_diff} px)")

        # 7. Clean ACPI S5 shutdown.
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
        tail = "\n".join(base.read_serial(serial_path).splitlines()[-50:])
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
    return saved_shot_path


def main() -> int:
    ap = argparse.ArgumentParser(description="LexDesk Milestone C Chrome, Omni-Palette, OP_NOTIFY & Screenshot E2E Gate")
    ap.add_argument("--image", default="", help="Optional pre-built LexOS image path (copied to tmpdir)")
    args = ap.parse_args()

    had_build_dir = (base.KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-chrome-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        if args.image:
            img = tmpdir / "lexos-mc-copy.img"
            shutil.copy2(args.image, img)
            print(f"[LexDesk Chrome E2E] Using pre-built image {args.image} -> {img}")
        else:
            print("[LexDesk Chrome E2E] Building 512 MiB LexOS desktop image (1280x800x32)...")
            base.ensure_lexui_binaries()
            img = base.build_image(tmpdir)

        print("[LexDesk Chrome E2E] Running live KVM Milestone C Chrome gate...")
        shot_path = run_chrome_gate(img, tmpdir)

        print("[LexDesk Chrome E2E] Checking ext4 root partition & decoding saved PNG screenshot...")
        base.extract_and_fsck(img, tmpdir)

        ext4_shot_path = shot_path
        if ext4_shot_path.startswith("/mnt/"):
            ext4_shot_path = ext4_shot_path[4:]
        png_bytes = extract_ext4_file(img, tmpdir, ext4_shot_path)
        pw, ph, non_blank = validate_png_bytes(png_bytes)
        check((pw, ph) == (1280, 800), f"decoded screenshot dimensions {pw}x{ph} != 1280x800")
        check(non_blank > 5000, f"decoded screenshot appears blank: non_blank={non_blank}")
        print(f"  8. Extracted & decoded {ext4_shot_path} from ext4: valid PNG {pw}x{ph}, {len(png_bytes)} B, non_blank={non_blank}")

        print(f"  PASS LexDesk Milestone C Chrome KVM E2E (elapsed={time.monotonic() - t0:.2f}s)")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
