#!/usr/bin/env python3
"""Boot an existing raw LexOS desktop image and verify USB-only LexDesk input."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import time

import test_kvm_lexdesk as base


def qmp(stream, command: str, **arguments) -> None:
    request = {"execute": command, "arguments": arguments}
    stream.write(json.dumps(request).encode() + b"\n")
    stream.flush()
    while True:
        reply = json.loads(stream.readline())
        if "event" in reply:
            continue
        base.check("return" in reply, f"QMP {command}: {reply}")
        return


def pills(width: int, pixels: bytes) -> tuple[bool, bool]:
    # Same LexBar samples as test_kvm_lexdesk_multihead (PPM is RGB).
    def active(x: int) -> bool:
        off = (12 * width + x) * 3
        return all(abs(a - b) <= 8 for a, b in zip(pixels[off:off + 3], (128, 168, 233)))

    return active(10), active(35)


def cursor_moved(width: int, height: int, before: bytes, after: bytes,
                 dx: int, dy: int) -> int:
    # Count pixels that disappeared at the center AND reappeared with the
    # same color at the requested offset. Ignore the clock and terminal blink.
    matches = 0
    for y in range(height // 2 - 4, height // 2 + 28):
        for x in range(width // 2 - 4, width // 2 + 28):
            src = (y * width + x) * 3
            dst = src + (dy * width + dx) * 3
            color = before[src:src + 3]
            if (color != after[src:src + 3] and color != before[dst:dst + 3]
                    and color == after[dst:dst + 3]):
                matches += 1
    return matches


def exercise(stream, work: Path) -> None:
    base.check("QMP" in json.loads(stream.readline()), "missing QMP greeting")
    qmp(stream, "qmp_capabilities")

    def wait_frame(name, predicate):
        path = work / f"{name}.ppm"
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            qmp(stream, "screendump", filename=str(path))
            w, h, px = base.load_ppm(path)
            if predicate(w, h, px):
                return w, h, px
            time.sleep(0.1)
        raise AssertionError(f"timeout waiting for {name}; {w}x{h}, active pills={pills(w, px)}")

    w, h, _ = wait_frame("workspace-1", lambda w, h, px: pills(w, px) == (True, False))
    qmp(stream, "send-key", keys=[{"type": "qcode", "data": key} for key in ("meta_l", "2")],
        **{"hold-time": 120})

    def workspace_two(sw, sh, px):
        base.check((sw, sh) == (w, h), "desktop resolution changed")
        return pills(w, px) == (False, True)

    _, _, before = wait_frame("workspace-2", workspace_two)
    print("  USB Super+2: LexBar highlight switched from workspace 1 to 2")
    dx, dy = 96, 56
    qmp(stream, "input-send-event", events=[
        {"type": "rel", "data": {"axis": "x", "value": dx}},
        {"type": "rel", "data": {"axis": "y", "value": dy}},
    ])
    _, _, after = wait_frame("cursor-move", lambda sw, sh, px: workspace_two(sw, sh, px)
                             and cursor_moved(w, h, before, px, dx, dy) >= 20)
    print(f"  USB mouse: {cursor_moved(w, h, before, after, dx, dy)} cursor pixels moved by ({dx}, {dy})")


def run(image: Path, work: Path) -> None:
    code, variables = base.find_ovmf()
    nvram = work / "vars.fd"
    shutil.copyfile(variables, nvram)
    serial = work / "serial.log"
    monitor = work / "qmp.sock"
    # Fail closed on older QEMU rather than accidentally testing PS/2.
    cmd = [
        base.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
        "-machine", "q35,kernel-irqchip=split,i8042=off",
        "-device", "amd-iommu,dma-remap=on",
        "-drive", f"if=pflash,format=raw,readonly=on,file={code}",
        "-drive", f"if=pflash,format=raw,file={nvram}",
        "-device", "qemu-xhci,id=xhci",
        "-drive", f"if=none,id=disk,format=raw,snapshot=on,file={str(image).replace(',', ',,')}",
        "-device", "usb-storage,bus=xhci.0,drive=disk,bootindex=1",
        "-device", "usb-kbd,bus=xhci.0",
        "-device", "usb-mouse,bus=xhci.0",
        "-nic", "none", "-display", "none", "-no-reboot", "-serial", f"file:{serial}",
        "-qmp", f"unix:{monitor},server=on,wait=off",
    ]
    with subprocess.Popen(cmd, stdin=subprocess.DEVNULL) as proc:
        try:
            log, elapsed = base.wait_serial(serial, "[lexdesk] LEXDESK_READY", 90, proc)
            for marker in (
                "iommu: amd-vi enabled", "[xhci_drv] BOT mass storage",
                "[xhci_drv] HID keyboard", "[xhci_drv] HID mouse",
                "[lexinit] usb boot: root filesystem mounted at /mnt",
            ):
                base.check(marker in log, f"missing serial marker: {marker}")
            print(f"  AMD-Vi USB desktop ready in {elapsed:.2f}s")
            with socket.socket(socket.AF_UNIX) as sock:
                sock.settimeout(5)
                sock.connect(str(monitor))
                with sock.makefile("rwb") as stream:
                    exercise(stream, work)
            base.check(proc.poll() is None, "QEMU exited during input test")
            log = base.read_serial(serial)
            for bad in ("rt_kernel_panic", "kernel panic", "[xhci_drv] FAIL:"):
                base.check(bad not in log, f"serial failure: {bad}")
        except Exception:
            print(base.read_serial(serial)[-4000:], file=sys.stderr)
            raise
        finally:
            if proc.poll() is None:
                proc.kill()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path, metavar="desktop.img")
    args = parser.parse_args()
    if not args.image.is_file():
        parser.error(f"not an image file: {args.image}")
    with tempfile.TemporaryDirectory(prefix="lexdesk-usb-") as tmp:
        run(args.image.resolve(), Path(tmp))
    print("PASS LexDesk KVM USB input")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        sys.exit(f"FAIL: {exc}")
