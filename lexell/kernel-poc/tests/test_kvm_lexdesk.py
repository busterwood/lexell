#!/usr/bin/env python3
"""Live QEMU/KVM end-to-end gate for LexOS + LexDesk (Tracks 2/3/4).

Builds a 512 MiB LexOS desktop image with scripts/build_lexos_image.sh,
boots it under OVMF/q35/KVM with virtio-blk and no NIC, drives the desktop
through the QEMU monitor (PS/2 keyboard + mouse + screendump OCR), verifies
LexBar, terminal input, interactive lxlc compilation, split panes, Taskman
launch, and ACPI S5 shutdown, then checks the ext4 root partition with
e2fsck -fn.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))

PART2_START_LBA = 133120
PART2_SIZE_SECTORS = 880640
OCR_AVAILABLE = shutil.which("tesseract") is not None


def _default_lxlc() -> Path:
    env = os.environ.get("LEXELLC") or os.environ.get("LXLC")
    if env:
        return Path(env)
    local = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
    if local.exists():
        return local
    # In a linked worktree the built compiler lives in the main worktree.
    sibling = REPO_ROOT.parent / "lexell" / "lexell" / "compiler" / "out" / "lxlc"
    if sibling.exists():
        return sibling
    return local


LXLC = _default_lxlc()


def check(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 300) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd, cwd=cwd or REPO_ROOT, env=merged, stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=timeout, check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def find_ovmf() -> tuple[Path, Path]:
    for root in (Path("/usr/share/OVMF/x64"), Path("/usr/share/edk2/x64")):
        code = root / "OVMF_CODE.4m.fd"
        varsf = root / "OVMF_VARS.4m.fd"
        if code.is_file() and varsf.is_file():
            return code, varsf
    raise RuntimeError("Missing OVMF firmware (/usr/share/OVMF/x64/OVMF_CODE.4m.fd or /usr/share/edk2/x64/)")


def newest_mtime(paths: list[Path]) -> float:
    newest = 0.0
    for root in paths:
        if root.is_dir():
            for p in root.rglob("*.lxl"):
                m = p.stat().st_mtime
                if m > newest:
                    newest = m
    return newest


def ensure_lexui_binaries() -> None:
    """Ensure the LexKernel LexUI apps exist and are up to date in lexui/out."""
    check(LXLC.is_file() and os.access(LXLC, os.X_OK), f"lxlc not found: {LXLC}")
    out_dir = REPO_ROOT / "lexui" / "out"
    out_dir.mkdir(parents=True, exist_ok=True)
    src_mtime = newest_mtime([REPO_ROOT / "lexui" / "host", REPO_ROOT / "lexui" / "apps", LXL_LIB])
    env = os.environ.copy()
    env["LXL_LIB"] = str(LXL_LIB)
    specs = [
        ("lexui-host-lexkernel", REPO_ROOT / "lexui" / "host" / "main.lxl"),
        ("taskman-lexkernel", REPO_ROOT / "lexui" / "apps" / "lexui_taskman.lxl"),
    ]
    for name, src in specs:
        dst = out_dir / name
        if not (dst.is_file() and os.access(dst, os.X_OK)) or dst.stat().st_mtime < src_mtime:
            res = subprocess.run(
                [str(LXLC), "-L", "lexui/host/plat_lexkernel", str(src), "-O", "-o", str(dst)],
                cwd=REPO_ROOT, env=env, stdin=subprocess.DEVNULL,
                capture_output=True, text=True, timeout=180, check=False,
            )
            if res.returncode != 0:
                raise RuntimeError(f"failed to build {name}: rc={res.returncode}\n{res.stdout}\n{res.stderr}")
            print(f"  built lexui/out/{name}")


class HmpMonitor:
    def __init__(self, sock_path: Path, timeout: float = 5.0) -> None:
        self.sock_path = sock_path
        self.sock: socket.socket | None = None
        deadline = time.monotonic() + timeout
        last_err: Exception | None = None
        while time.monotonic() < deadline:
            if sock_path.exists():
                try:
                    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                    s.settimeout(5.0)
                    s.connect(str(sock_path))
                    self.sock = s
                    break
                except OSError as exc:
                    last_err = exc
            time.sleep(0.03)
        if self.sock is None:
            raise RuntimeError(f"cannot connect to QEMU monitor {sock_path}: {last_err}")
        self._wait_prompt(timeout)

    def _wait_prompt(self, timeout: float) -> bytes:
        assert self.sock is not None
        buf = b""
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            self.sock.settimeout(max(0.05, deadline - time.monotonic()))
            try:
                chunk = self.sock.recv(4096)
            except socket.timeout:
                break
            if not chunk:
                break
            buf += chunk
            if b"(qemu) " in buf:
                return buf
        raise RuntimeError(f"QEMU monitor prompt timeout; received {buf!r}")

    def cmd(self, line: str, timeout: float = 5.0) -> str:
        assert self.sock is not None
        self.sock.sendall((line + "\n").encode())
        raw = self._wait_prompt(timeout)
        return raw.replace(b"\r", b"").decode("utf-8", "replace")

    def close(self) -> None:
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass
            self.sock = None


def read_serial(log_path: Path) -> str:
    try:
        return log_path.read_bytes().decode("utf-8", "replace")
    except OSError:
        return ""


def wait_serial(log_path: Path, needle: str, timeout: float, proc: subprocess.Popen[bytes]) -> tuple[str, float]:
    t0 = time.monotonic()
    deadline = t0 + timeout
    while time.monotonic() < deadline:
        text = read_serial(log_path)
        if needle in text:
            return text, time.monotonic() - t0
        if proc.poll() is not None:
            tail = "\n".join(text.splitlines()[-80:])
            raise RuntimeError(
                f"QEMU exited (rc={proc.returncode}) before serial marker {needle!r}\n--- serial tail ---\n{tail}"
            )
        time.sleep(0.03)
    raise RuntimeError(f"Timed out after {timeout:.1f}s waiting for serial marker {needle!r}")


def load_ppm(path: Path) -> tuple[int, int, bytes]:
    data = path.read_bytes()
    i = 0
    tokens: list[bytes] = []
    while len(tokens) < 4:
        while i < len(data) and data[i:i + 1].isspace():
            i += 1
        if data[i:i + 1] == b"#":
            while i < len(data) and data[i:i + 1] != b"\n":
                i += 1
            continue
        j = i
        while j < len(data) and not data[j:j + 1].isspace():
            j += 1
        tokens.append(data[i:j])
        i = j
    i += 1  # single whitespace byte after maxval
    check(tokens[0] == b"P6", f"{path}: not a binary PPM (header {tokens[:4]!r})")
    w, h = int(tokens[1]), int(tokens[2])
    px = data[i:i + w * h * 3]
    check(len(px) == w * h * 3, f"{path}: short PPM pixel payload ({len(px)} != {w * h * 3})")
    return w, h, px


def capture_screen(mon: HmpMonitor, path: Path) -> tuple[int, int, bytes]:
    if path.exists():
        path.unlink()
    mon.cmd(f"screendump {path}")
    deadline = time.monotonic() + 3.0
    while time.monotonic() < deadline:
        if path.exists() and path.stat().st_size > 128:
            break
        time.sleep(0.02)
    check(path.exists() and path.stat().st_size > 128, f"screendump did not produce {path}")
    return load_ppm(path)


def ppm_stats(w: int, h: int, px: bytes) -> dict[str, int]:
    non_blank = 0
    colors = set()
    for i in range(0, len(px), 3):
        r, g, b = px[i], px[i + 1], px[i + 2]
        if r + g + b > 24:
            non_blank += 1
        colors.add((r << 16) | (g << 8) | b)
    return {"non_blank": non_blank, "pixels": w * h, "colors": len(colors)}


def ppm_changed_pixels(w: int, h: int, a: bytes, b: bytes) -> int:
    check(len(a) == len(b), "screenshot size mismatch")
    changed = 0
    for i in range(0, len(a), 3):
        if a[i] != b[i] or a[i + 1] != b[i + 1] or a[i + 2] != b[i + 2]:
            changed += 1
    return changed


def normalize_ocr(text: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", text.lower())


def ocr_ppm(ppm_path: Path, tmpdir: Path, tag: str, *, crop: str | None = None,
            psm: int = 6, scale: str = "200%") -> str | None:
    if not OCR_AVAILABLE:
        return None
    img_tool = shutil.which("magick") or shutil.which("convert")
    src = ppm_path
    if img_tool:
        out_png = tmpdir / f"ocr_{tag}.png"
        args = [img_tool, str(ppm_path)]
        if crop:
            args += ["-crop", crop, "+repage"]
        args += ["-colorspace", "Gray", "-negate", "-resize", scale,
                 "-threshold", "55%", str(out_png)]
        res = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                             text=True, timeout=30, check=False)
        if res.returncode == 0 and out_png.exists():
            src = out_png
    res = subprocess.run(
        ["tesseract", str(src), "stdout", "--psm", str(psm)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False,
    )
    if res.returncode != 0:
        return None
    return res.stdout


def find_vertical_divider(w: int, h: int, px: bytes, bar_h: int = 44) -> int:
    """Find a full-height split divider column between panes (outside the bar)."""
    bg = (0x1e << 16) | (0x1e << 8) | 0x2e
    min_hits = max(40, (h - bar_h) // 8)
    y_start = max(bar_h, 48)
    for x in range(w // 4, (3 * w) // 4):
        counts: dict[int, int] = {}
        for y in range(y_start, h - 4, 2):
            k = (y * w + x) * 3
            c = (px[k] << 16) | (px[k + 1] << 8) | px[k + 2]
            counts[c] = counts.get(c, 0) + 1
        for c, n in counts.items():
            if c in (bg, 0x000000) or n < min_hits:
                continue
            r, g, b = (c >> 16) & 0xff, (c >> 8) & 0xff, c & 0xff
            # Divider colors are muted gray/blue, not bright text or vivid pill fills.
            if max(r, g, b) - min(r, g, b) <= 64 and 0x20 <= r <= 0xa0:
                return x
    return -1


KEYMAP = {
    " ": "spc",
    "\n": "ret",
    "\t": "tab",
    ".": "dot",
    "/": "slash",
    "-": "minus",
    "=": "equal",
}


def send_key(mon: HmpMonitor, ch: str, delay: float = 0.055) -> None:
    if ch in KEYMAP:
        name = KEYMAP[ch]
    elif ch.isalpha():
        name = ("shift-" + ch.lower()) if ch.isupper() else ch.lower()
    elif ch.isdigit():
        name = ch
    else:
        raise ValueError(f"unsupported key char: {ch!r}")
    mon.cmd(f"sendkey {name} 25")
    time.sleep(delay)


def type_text(mon: HmpMonitor, text: str, delay: float = 0.055) -> None:
    for ch in text:
        send_key(mon, ch, delay)
    time.sleep(0.15)


def wait_screen_ocr(mon: HmpMonitor, tmpdir: Path, tag: str, predicate,
                    timeout: float, *, crop: str | None = None,
                    psm: int = 6, scale: str = "200%") -> tuple[Path, int, int, bytes, str | None]:
    deadline = time.monotonic() + timeout
    attempt = 0
    last_text: str | None = None
    last_shot: Path | None = None
    while time.monotonic() < deadline:
        shot = tmpdir / f"{tag}_{attempt}.ppm"
        attempt += 1
        w, h, px = capture_screen(mon, shot)
        text = ocr_ppm(shot, tmpdir, f"{tag}_{attempt}", crop=crop, psm=psm, scale=scale)
        last_text, last_shot = text, shot
        ok = False
        try:
            ok = bool(predicate(text, px, w, h))
        except Exception:
            ok = False
        if ok:
            return shot, w, h, px, text
        time.sleep(0.45)
    raise AssertionError(
        f"Timed out waiting for screen predicate '{tag}' after {timeout:.1f}s; "
        f"last screenshot={last_shot}; last OCR:\n{last_text}"
    )


def build_image(tmpdir: Path, fbsim: bool = False, extra_args: list[str] | None = None) -> Path:
    img = tmpdir / "lexos.img"
    kbuild = tmpdir / "kbuild"
    env = os.environ.copy()
    env["LEXELLC"] = str(LXLC)
    env["LXL_LIB"] = str(LXL_LIB)
    env["BUILD_DIR"] = str(kbuild)
    log = tmpdir / "image_build.log"
    args = [
        "bash", str(KERNEL_POC / "scripts" / "build_lexos_image.sh"),
        "--size", "512M", "--mode", "desktop", "--resolution", "1280x800x32",
        "--out", str(img),
    ]
    if fbsim:
        args.append("--fbsim")
    if extra_args:
        args.extend(extra_args)
    res = subprocess.run(
        args,
        cwd=REPO_ROOT, env=env, stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=300, check=False,
    )
    log.write_text(res.stdout + "\n--- stderr ---\n" + res.stderr)
    if res.returncode != 0:
        raise RuntimeError(
            f"build_lexos_image.sh failed (rc={res.returncode})\n"
            f"--- stdout (tail) ---\n{res.stdout[-4000:]}\n--- stderr (tail) ---\n{res.stderr[-4000:]}"
        )
    check(img.is_file(), f"image builder did not produce {img}")
    for line in res.stdout.splitlines():
        if line.startswith("[lexos] Built") or line.startswith("  partitions:") or "SKIPPED" in line:
            print(f"  {line}")
    if res.stderr.strip():
        print(f"  image builder stderr (tail): {res.stderr.strip()[-1000:]}")
    return img


def extract_and_fsck(img: Path, tmpdir: Path) -> None:
    part2 = tmpdir / "part2.img"
    # Validate the GPT partition 2 geometry matches the 512 MiB layout contract.
    with img.open("rb") as f:
        f.seek(2 * 512 + 128)
        entry = f.read(128)
    import struct
    p_start, p_end = struct.unpack("<QQ", entry[32:48])
    check(p_start == PART2_START_LBA,
          f"GPT partition 2 start LBA {p_start} != expected {PART2_START_LBA}")
    check(p_end - p_start + 1 == PART2_SIZE_SECTORS,
          f"GPT partition 2 size {p_end - p_start + 1} != expected {PART2_SIZE_SECTORS}")
    with img.open("rb") as src, part2.open("wb") as dst:
        src.seek(p_start * 512)
        remaining = PART2_SIZE_SECTORS * 512
        while remaining > 0:
            chunk = src.read(min(remaining, 4 * 1024 * 1024))
            check(bool(chunk), "unexpected EOF extracting partition 2")
            dst.write(chunk)
            remaining -= len(chunk)
    fsck = subprocess.run(["e2fsck", "-fn", str(part2)], stdin=subprocess.DEVNULL,
                          capture_output=True, text=True, timeout=180, check=False)
    check(fsck.returncode == 0,
          f"e2fsck -fn on partition 2 failed (rc={fsck.returncode})\n"
          f"{fsck.stdout}\n{fsck.stderr}")
    summary = [ln for ln in fsck.stdout.splitlines() if "LexOSRoot" in ln or "clean" in ln]
    print(f"  e2fsck -fn partition 2 (LBA {p_start}+{PART2_SIZE_SECTORS}): exit 0"
          + (f" | {summary[-1].strip()}" if summary else ""))


def run_qemu(img: Path, tmpdir: Path) -> tuple[int, str, float, dict[str, float | int]]:
    ovmf_code, ovmf_vars_src = find_ovmf()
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
        cwd=REPO_ROOT,
    )
    mon: HmpMonitor | None = None
    metrics: dict[str, float | int] = {}
    t_boot = time.monotonic()
    try:
        mon = HmpMonitor(mon_path, timeout=10.0)
        _text, wait_s = wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 30.0, proc)
        boot_s = time.monotonic() - t_boot
        metrics["ready_marker_s"] = wait_s
        metrics["boot_s"] = boot_s
        print(f"  boot to [lexdesk] LEXDESK_READY: {boot_s:.2f}s")
        check(boot_s < 10.0, f"desktop boot took {boot_s:.2f}s (expected <10s incl. firmware)")

        # Wait for the initial LexBar paint, then verify non-blank pixels + OCR.
        shot0, w, h, px0, ocr0 = wait_screen_ocr(
            mon, tmpdir, "lexbar",
            lambda text, spx, sw, sh: (
                ppm_stats(sw, sh, spx)["colors"] > 20
                and (not OCR_AVAILABLE or "lexdesk" in normalize_ocr(text))
            ),
            timeout=8.0,
        )
        metrics["width"] = w
        metrics["height"] = h
        stats0 = ppm_stats(w, h, px0)
        print(f"  initial framebuffer: {w}x{h}, non_blank={stats0['non_blank']}/{stats0['pixels']}, "
              f"colors={stats0['colors']}, tesseract={'yes' if ocr0 is not None else 'no'}")
        check(stats0["non_blank"] > 1000, f"screen appears blank: non_blank={stats0['non_blank']}")
        check(stats0["colors"] > 10, f"screen has too few colors: {stats0['colors']}")
        if ocr0 is not None:
            norm = normalize_ocr(ocr0)
            check("lexdesk" in norm, f"LexBar OCR missing LEXDESK:\n{ocr0}")
            check(any(q in norm for q in ("sys", "sla", "int", "bg")),
                  f"LexBar OCR missing live WLM QoS badge:\n{ocr0}")

            bar_text = ocr_ppm(shot0, tmpdir, "bar0_crop",
                               crop=f"{w}x40+0+0", psm=7, scale="300%")
            if bar_text is not None:
                digits = {d for d in "123456789" if d in bar_text}
                print(f"  LexBar OCR: {bar_text.strip()!r} (workspace digits={''.join(sorted(digits))})")
                check(len(digits) >= 6,
                      f"LexBar workspace bar OCR weak (digits={''.join(sorted(digits))}):\n{bar_text}")
            else:
                print(f"  LexBar OCR: {ocr0.strip()[:160]!r}")

        # PS/2 keyboard: type `echo HELLO` twice and verify echo result + visual change.
        type_text(mon, "echo HELLO\n")
        time.sleep(0.35)
        type_text(mon, "echo HELLO\n")
        time.sleep(0.5)
        shot1, w1, h1, px1, ocr1 = wait_screen_ocr(
            mon, tmpdir, "echo",
            lambda text, spx, sw, sh: (
                ("hello" in normalize_ocr(text) and "echo" in normalize_ocr(text))
                if OCR_AVAILABLE
                else ppm_changed_pixels(sw, sh, px0, spx) > 1500
            ),
            timeout=8.0,
        )
        check(w1 == w and h1 == h, "resolution changed after typing")
        changed1 = ppm_changed_pixels(w, h, px0, px1)
        print(f"  after `echo HELLO`: changed_pixels={changed1} "
              f"({100.0 * changed1 / (w * h):.2f}% of screen)")
        check(changed1 > 1500, f"screenshot barely changed after typing: {changed1} pixels")
        if ocr1 is not None:
            norm1 = normalize_ocr(ocr1)
            check(norm1.count("hello") >= 2, f"expected echoed command + HELLO output in OCR:\n{ocr1}")

        # Interactive compilation + execution inside the terminal tile.
        type_text(mon, "lxlc hello.lxl -o hello\n")
        time.sleep(0.25)
        type_text(mon, "./hello\n")
        shot2, w2, h2, px2, ocr2 = wait_screen_ocr(
            mon, tmpdir, "hello",
            lambda text, spx, sw, sh: (
                ("hellolexel" in normalize_ocr(text) or "fib206765" in normalize_ocr(text))
                if OCR_AVAILABLE
                else ppm_changed_pixels(sw, sh, px1, spx) > 1000
            ),
            timeout=25.0,
        )
        check(proc.poll() is None, "lexdesk exited during in-terminal compilation")
        changed2 = ppm_changed_pixels(w, h, px1, px2)
        print(f"  after `lxlc hello.lxl -o hello` + `./hello`: changed_pixels={changed2}")
        if ocr2 is not None:
            norm2 = normalize_ocr(ocr2)
            has_fib = "fib206765" in norm2
            has_name = "hellolexell" in norm2 or "hellolexel" in norm2
            print(f"  hello OCR check: hello_lexell={has_name}, fib(20)=6765={has_fib}")
            check(has_fib or has_name, f"OCR missing hello_lexell / fib(20)=6765 output:\n{ocr2}")
        else:
            check(changed2 > 1000, "no OCR available and screenshot did not change after ./hello")

        # Super+Enter splits the terminal; verify divider + process liveness.
        mon.cmd("sendkey meta_l-ret 60")
        time.sleep(0.7)
        shot3, w3, h3, px3, ocr3 = wait_screen_ocr(
            mon, tmpdir, "split",
            lambda _text, spx, sw, sh: find_vertical_divider(sw, sh, spx) >= 0,
            timeout=8.0,
        )
        check(proc.poll() is None, "lexdesk crashed after Super+Enter split")
        div_x = find_vertical_divider(w, h, px3)
        split_diff = ppm_changed_pixels(w, h, px2, px3)
        print(f"  Super+Enter split: divider_x={div_x}, changed_pixels={split_diff}")
        check(div_x >= 0, "no split divider detected after Super+Enter")

        # Mouse move + click must not crash the desktop or lose the split.
        for _ in range(3):
            mon.cmd("mouse_move 120 80")
            time.sleep(0.08)
        mon.cmd("mouse_button 1")
        time.sleep(0.08)
        mon.cmd("mouse_button 0")
        time.sleep(0.08)
        mon.cmd("mouse_move -40 30")
        time.sleep(0.1)
        mon.cmd("mouse_button 1")
        time.sleep(0.05)
        mon.cmd("mouse_button 0")
        time.sleep(0.35)
        check(proc.poll() is None, "lexdesk crashed after mouse_move/mouse_button")
        w4, h4, px4 = capture_screen(mon, tmpdir / "mouse.ppm")
        check(w4 == w and h4 == h, "resolution changed after mouse input")
        div_after_mouse = find_vertical_divider(w, h, px4)
        check(div_after_mouse >= 0, "split divider disappeared after mouse input")
        print(f"  mouse_move/mouse_button: alive, divider_x={div_after_mouse}")

        # Super+T launches the graphical Taskman as a client over LexBar.
        mon.cmd("sendkey meta_l-t 60")
        _txt, launch_s = wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        print(f"  [lexdesk] launched lexui_taskman after {launch_s:.2f}s")
        shot5, w5, h5, px5, ocr5 = wait_screen_ocr(
            mon, tmpdir, "taskman",
            lambda text, spx, sw, sh: (
                ppm_stats(sw, sh, spx)["colors"] > 1500
                or (OCR_AVAILABLE and any(k in normalize_ocr(text) for k in ("processes", "overview", "taskman")))
            ),
            timeout=12.0,
        )
        check(proc.poll() is None, "lexdesk/taskman host crashed after Super+T")
        stats5 = ppm_stats(w5, h5, px5)
        task_diff = ppm_changed_pixels(w, h, px4, px5)
        print(f"  Taskman screen: colors={stats5['colors']}, changed_pixels={task_diff} "
              f"({100.0 * task_diff / (w * h):.1f}%)")
        check(stats5["colors"] > 1000, f"Taskman UI has weak color signature: colors={stats5['colors']}")
        matched: list[str] = []
        if ocr5 is not None:
            norm5 = normalize_ocr(ocr5)
            matched = [k for k in ("processes", "overview", "taskman") if k in norm5]
            print(f"  Taskman OCR keywords: {matched}")
        check(bool(matched) or stats5["colors"] > 1500,
              f"Taskman UI not detected (OCR keywords={matched}, colors={stats5['colors']}):\n{ocr5}")
        check(task_diff > 10000, f"Taskman screen did not cover the desktop: changed_pixels={task_diff}")

        # ACPI power button via HMP system_powerdown -> PID1 SIGTERM -> SYS_REBOOT poweroff.
        t_shutdown = time.monotonic()
        mon.cmd("system_powerdown")
        try:
            rc = proc.wait(timeout=15.0)
        except subprocess.TimeoutExpired:
            raise AssertionError("QEMU did not exit after ACPI system_powerdown within 15s")
        shutdown_s = time.monotonic() - t_shutdown
        metrics["shutdown_s"] = shutdown_s
        print(f"  system_powerdown: QEMU exited rc={rc} in {shutdown_s:.2f}s")
        check(rc == 0, f"QEMU exit code after poweroff was {rc} (expected 0)")
        log = read_serial(serial_path)
        for marker in (
            "acpi: power button pressed; signaling PID 1 (SIGTERM)",
            "[lexinit] received signal 15; shutting down",
            "[lexinit] shutdown complete; invoking ACPI S5 poweroff",
        ):
            check(marker in log, f"missing shutdown marker {marker!r} in serial log")
        check("rt_kernel_panic" not in log and "kernel panic" not in log.lower(),
              "kernel panic reported in serial log during desktop run")

        # Report kernel telemetry / leak info if the kernel emitted it.
        tele = re.search(r"^\[core 0\] telemetry:.*$", log, re.MULTILINE)
        enosys = [ln for ln in log.splitlines() if "-ENOSYS" in ln]
        if tele:
            m = re.search(r"live_pages=(\d+)", tele.group(0))
            live_pages = int(m.group(1)) if m else -1
            metrics["telemetry_live_pages"] = live_pages
            print(f"  kernel telemetry (present): {tele.group(0).strip()}")
        else:
            print("  kernel telemetry: absent on normal shutdown (no leak reported)")
        if enosys:
            print(f"  kernel -ENOSYS lines: {len(enosys)} (first: {enosys[0].strip()})")
        return rc, log, time.monotonic() - t_boot, metrics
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
    had_build_dir = (KERNEL_POC / "build").exists()
    with tempfile.TemporaryDirectory(prefix="lexell-lexdesk-e2e-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        print("[LexDesk E2E] Building 512 MiB LexOS desktop image (1280x800x32)...")
        ensure_lexui_binaries()
        img = build_image(tmpdir)

        print("[LexDesk E2E] Booting OVMF/q35/KVM with LexDesk desktop...")
        rc, log, elapsed, metrics = run_qemu(img, tmpdir)
        check(rc == 0, f"QEMU rc={rc}")

        print("[LexDesk E2E] Checking ext4 root partition after poweroff...")
        extract_and_fsck(img, tmpdir)

        elapsed_total = time.monotonic() - t0
        print(
            "  PASS LexDesk KVM E2E: "
            f"boot={metrics.get('boot_s', 0):.2f}s (marker={metrics.get('ready_marker_s', 0):.2f}s), "
            f"framebuffer={metrics.get('width')}x{metrics.get('height')}, "
            f"shutdown={metrics.get('shutdown_s', 0):.2f}s, e2fsck=0, "
            f"elapsed={elapsed_total:.2f}s"
        )
        if metrics.get("telemetry_live_pages") is not None:
            print(f"  kernel telemetry live_pages={metrics['telemetry_live_pages']}")
    if not had_build_dir and (KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
