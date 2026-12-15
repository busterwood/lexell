#!/usr/bin/env python3
"""Live UEFI USB boot test: nested USB hubs + HID-to-TTY + USB BOT block rootfs.

Boots a pure-UEFI LexellKernel USB image from an emulated USB mass-storage
device under OVMF. The stick's GPT Partition 2 ext4 rootfs is mounted at /mnt
through the Ring-3 xhci_drv BOT block server (/dev/sda), a USB keyboard behind
two nested USB hubs types "hello\n" through HID GET_REPORT -> TTY injection,
and the persistent probe file is verified on the host image afterwards.
"""
from __future__ import annotations

import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
OVMF_CODE = Path("/usr/share/edk2/x64/OVMF_CODE.4m.fd")
OVMF_VARS = Path("/usr/share/edk2/x64/OVMF_VARS.4m.fd")

PROBE_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    char buf[256];
    char sec[512];
    printf("[usb_probe] start\n");

    int hfd = open("/mnt/etc/hostname", O_RDONLY);
    if (hfd < 0) { printf("[usb_probe] FAIL open hostname errno=%d\n", errno); return 1; }
    ssize_t hn = read(hfd, buf, sizeof(buf) - 1);
    close(hfd);
    if (hn <= 0) { printf("[usb_probe] FAIL read hostname\n"); return 1; }
    buf[hn] = 0;
    if (strncmp(buf, "lexell-usb", 10) != 0) { printf("[usb_probe] FAIL hostname=%s\n", buf); return 1; }
    printf("[usb_probe] rootfs=ok hostname=lexell-usb\n");

    struct stat st;
    if (stat("/dev/sda", &st) != 0 || st.st_size < 1024 * 1024) {
        printf("[usb_probe] FAIL stat /dev/sda errno=%d size=%lld\n", errno, (long long)st.st_size);
        return 1;
    }
    int bfd = open("/dev/sda", O_RDONLY);
    if (bfd < 0) { printf("[usb_probe] FAIL open /dev/sda errno=%d\n", errno); return 1; }
    memset(sec, 0, sizeof(sec));
    ssize_t br = pread(bfd, sec, 512, 512);
    close(bfd);
    if (br != 512 || memcmp(sec, "EFI PART", 8) != 0) {
        printf("[usb_probe] FAIL GPT header read br=%ld\n", (long)br);
        return 1;
    }
    printf("[usb_probe] blockdev=ok size=%lld gpt=ok\n", (long long)st.st_size);

    int wfd = open("/mnt/usb_probe_persist.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (wfd < 0) { printf("[usb_probe] FAIL create persist errno=%d\n", errno); return 1; }
    const char *msg = "PROBE_PERSIST_OK\n";
    if (write(wfd, msg, strlen(msg)) != (ssize_t)strlen(msg) || fsync(wfd) != 0) {
        printf("[usb_probe] FAIL write persist errno=%d\n", errno);
        close(wfd);
        return 1;
    }
    close(wfd);
    printf("[usb_probe] persist=ok\n");

    printf("[usb_probe] READY_FOR_KEYS\n");
    char line[128];
    size_t n = 0;
    while (n + 1 < sizeof(line)) {
        char ch = 0;
        ssize_t r = read(0, &ch, 1);
        if (r <= 0) break;
        if (ch == '\n' || ch == '\r') break;
        line[n++] = ch;
    }
    line[n] = 0;
    printf("[usb_probe] KEYLINE:%s\n", line);
    if (strcmp(line, "hello") != 0) {
        printf("[usb_probe] FAIL keyboard line mismatch\n");
        return 1;
    }
    printf("[usb_probe] KEYBOARD_PASS\n");
    return 0;
}
"""


def run_checked(cmd, env=None, timeout=180):
    res = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=timeout, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"Command failed ({res.returncode}): {' '.join(map(str, cmd))}\n{res.stdout}\n{res.stderr}")
    return res


def main() -> int:
    for req in (OVMF_CODE, OVMF_VARS):
        if not req.exists():
            raise RuntimeError(f"Missing OVMF file: {req}")
    with tempfile.TemporaryDirectory(prefix="lexell-usb-boot-") as td:
        tmp = Path(td)
        kbuild = tmp / "kbuild"
        build_env = os.environ.copy()
        build_env["BUILD_DIR"] = str(kbuild)
        run_checked([str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--emit-obj"], env=build_env)
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        extra = tmp / "extra_rootfs"
        (extra / "bin").mkdir(parents=True)
        probe_c = tmp / "usb_probe.c"
        probe_c.write_text(PROBE_C)
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(probe_c),
            "-o", str(extra / "bin" / "usb_probe"),
        ])
        (extra / "bin" / "usb_probe").chmod(0o755)

        usb_img = tmp / "lexell-usb.img"
        img_env = os.environ.copy()
        img_env.update({
            "KERNEL_ELF": str(kernel_elf),
            "EXTRA_ROOTFS_DIR": str(extra),
            "USB_INIT_EXEC": "/mnt/bin/usb_probe",
        })
        res = run_checked([
            "bash", str(KERNEL_POC / "scripts" / "build_usb_image.sh"), str(usb_img)
        ], env=img_env)
        print(res.stdout.strip())

        ovmf_vars = tmp / "OVMF_VARS.fd"
        shutil.copy2(OVMF_VARS, ovmf_vars)
        mon_sock = tmp / "monitor.sock"
        cmd = [
            QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-nodefaults",
            "-drive", f"if=pflash,format=raw,readonly=on,file={OVMF_CODE}",
            "-drive", f"if=pflash,format=raw,file={ovmf_vars}",
            "-device", "qemu-xhci,id=xhci",
            "-drive", f"file={usb_img},format=raw,if=none,id=usbdisk",
            "-device", "usb-hub,bus=xhci.0,port=1,id=hub1",
            "-device", "usb-storage,bus=xhci.0,port=1.1,drive=usbdisk,bootindex=1",
            "-device", "usb-hub,bus=xhci.0,port=1.2,id=hub2",
            "-device", "usb-kbd,bus=xhci.0,port=1.2.1",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-serial", "stdio", "-display", "none", "-no-reboot",
            "-monitor", f"unix:{mon_sock},server=on,wait=off",
        ]
        proc = subprocess.Popen(
            cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT, text=True, bufsize=1,
        )
        lines: list[str] = []
        ready_ev = threading.Event()

        def reader() -> None:
            assert proc.stdout is not None
            for ln in proc.stdout:
                clean = ln.replace("\r", "")
                lines.append(clean)
                if "[usb_probe] READY_FOR_KEYS" in clean:
                    ready_ev.set()

        rthr = threading.Thread(target=reader, daemon=True)
        rthr.start()
        try:
            if not ready_ev.wait(timeout=40.0):
                raise RuntimeError("Timed out waiting for READY_FOR_KEYS:\n" + "".join(lines))
            time.sleep(0.4)
            mon = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            mon.connect(str(mon_sock))
            time.sleep(0.2)
            for key in ("h", "e", "l", "l", "o", "ret"):
                mon.sendall(f"sendkey {key}\n".encode())
                time.sleep(0.18)
            mon.close()
            rc = proc.wait(timeout=20)
            rthr.join(timeout=5.0)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
                rthr.join(timeout=2.0)

        log = "".join(lines)
        if rc != 33:
            raise RuntimeError(f"USB boot QEMU exited with status {rc} (expected 33)\n{log}")
        for marker in (
            "[core 0] mounted ustar initramfs",
            "[xhci_drv] BOT mass storage",
            "[xhci_drv] hub slot=1 port=1",
            "[xhci_drv] hub slot=1 port=2",
            "[xhci_drv] hub slot=3 port=1",
            "[xhci_drv] READY hid=1 storage=1",
            "[lexfsd] detected GPT partition 2 at LBA 71680",
            "[lexfsd] mounted persistent ext4 filesystem at /mnt",
            "[usb_init] USB root filesystem mounted at /mnt",
            "[usb_probe] rootfs=ok hostname=lexell-usb",
            "[usb_probe] blockdev=ok size=",
            "[usb_probe] persist=ok",
            "[usb_probe] KEYLINE:hello",
            "[usb_probe] KEYBOARD_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log:
                raise RuntimeError(f"Missing marker {marker!r} in USB boot log:\n{log}")

        img_bytes = usb_img.read_bytes()
        p2_entry_off = 2 * 512 + 128
        p2_first_lba, p2_last_lba = struct.unpack_from("<QQ", img_bytes, p2_entry_off + 32)
        part2 = tmp / "part2.ext4"
        part2.write_bytes(img_bytes[p2_first_lba * 512 : (p2_last_lba + 1) * 512])
        fsck = subprocess.run(["e2fsck", "-fn", str(part2)], capture_output=True, text=True, check=False)
        if fsck.returncode != 0:
            raise RuntimeError(f"e2fsck -fn failed:\n{fsck.stdout}\n{fsck.stderr}")
        dbg = subprocess.run(
            ["debugfs", "-R", "cat /usb_probe_persist.txt", str(part2)],
            capture_output=True, text=True, check=False,
        )
        if dbg.returncode != 0 or dbg.stdout != "PROBE_PERSIST_OK\n":
            raise RuntimeError(f"Persistent probe file missing/bad:\n{dbg.stdout}\n{dbg.stderr}")

        print("PASS: UEFI USB boot (OVMF) + nested hubs + HID->TTY keyboard + BOT /dev/sda + ext4 /mnt persistence")
        for line in lines:
            if line.strip():
                print(f"  {line.strip()}")
        return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
