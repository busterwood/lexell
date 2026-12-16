#!/usr/bin/env python3
"""Live UEFI USB boot test: multi-controller + nested hubs + HID->TTY + BOT rootfs.

Boots a pure-UEFI LexellKernel USB image from an emulated USB mass-storage
device under OVMF with three xHCI controllers:
  * controller 0: two-level nested hubs + boot keyboard, plus an unrelated
    (non-boot) USB disk that must be rejected by the boot identity check;
  * controller 1: a duplicate keyboard-only controller that must not clobber
    the selected keyboard and must be released;
  * controller 2: the boot stick behind a hub, selected as /dev/sda by its
    GPT partition unique GUID from /etc/usb_root_id.
The stick's GPT Partition 2 ext4 rootfs is mounted at /mnt through the Ring-3
xhci_drv BOT block server, the keyboard types "hello\n" through HID -> TTY
injection, raw block edge cases are exercised, and host e2fsck/debugfs verify
persistence.
"""
from __future__ import annotations

import os
from pathlib import Path
import re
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

OVMF_CODE_CANDIDATES = [
    "/usr/share/edk2/x64/OVMF_CODE.4m.fd",
    "/usr/share/edk2/x64/OVMF_CODE.fd",
    "/usr/share/OVMF/OVMF_CODE_4M.fd",
    "/usr/share/OVMF/OVMF_CODE.fd",
    "/usr/share/edk2/ovmf/OVMF_CODE.fd",
]
OVMF_VARS_CANDIDATES = [
    "/usr/share/edk2/x64/OVMF_VARS.4m.fd",
    "/usr/share/edk2/x64/OVMF_VARS.fd",
    "/usr/share/OVMF/OVMF_VARS_4M.fd",
    "/usr/share/OVMF/OVMF_VARS.fd",
    "/usr/share/edk2/ovmf/OVMF_VARS.fd",
]


def find_ovmf() -> tuple[Path, Path]:
    code_env = os.environ.get("OVMF_CODE")
    vars_env = os.environ.get("OVMF_VARS")
    if code_env and vars_env:
        code, vars_ = Path(code_env), Path(vars_env)
        if not code.exists() or not vars_.exists():
            raise RuntimeError(f"OVMF_CODE/OVMF_VARS not found: {code}, {vars_}")
        return code, vars_
    pairs = [
        ("/usr/share/edk2/x64/OVMF_CODE.4m.fd", "/usr/share/edk2/x64/OVMF_VARS.4m.fd"),
        ("/usr/share/edk2/x64/OVMF_CODE.fd", "/usr/share/edk2/x64/OVMF_VARS.fd"),
        ("/usr/share/OVMF/OVMF_CODE_4M.fd", "/usr/share/OVMF/OVMF_VARS_4M.fd"),
        ("/usr/share/OVMF/OVMF_CODE.fd", "/usr/share/OVMF/OVMF_VARS.fd"),
        ("/usr/share/edk2/ovmf/OVMF_CODE.fd", "/usr/share/edk2/ovmf/OVMF_VARS.fd"),
    ]
    for code_s, vars_s in pairs:
        if Path(code_s).exists() and Path(vars_s).exists():
            return Path(code_s), Path(vars_s)
    for code_s in OVMF_CODE_CANDIDATES:
        for vars_s in OVMF_VARS_CANDIDATES:
            if Path(code_s).exists() and Path(vars_s).exists():
                return Path(code_s), Path(vars_s)
    raise RuntimeError(
        "Missing OVMF firmware; set OVMF_CODE and OVMF_VARS (searched: "
        + ", ".join(OVMF_CODE_CANDIDATES) + ")"
    )


def qemu_accel_args() -> list[str]:
    accel = os.environ.get("QEMU_ACCEL")
    if not accel:
        kvm_ok = False
        try:
            fd = os.open("/dev/kvm", os.O_RDWR)
            os.close(fd)
            kvm_ok = True
        except OSError:
            kvm_ok = False
        accel = "kvm" if kvm_ok else "tcg"
    if accel == "kvm":
        return ["-accel", "kvm", "-cpu", "host"]
    if accel == "tcg":
        return ["-accel", "tcg", "-cpu", "max"]
    return ["-accel", accel]


PROBE_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[usb_probe] FAIL: %s (errno=%d)\n", msg, errno);
    return 1;
}

static void msleep(long ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static int raw_read_child(void) {
    int fd = open("/dev/sda", O_RDONLY);
    if (fd < 0) _exit(10);
    char sec[512];
    for (int i = 0; i < 40; i++) {
        memset(sec, 0, sizeof(sec));
        ssize_t r = pread(fd, sec, sizeof(sec), 512);
        if (r != 512 || memcmp(sec, "EFI PART", 8) != 0) { close(fd); _exit(11); }
    }
    close(fd);
    _exit(0);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    char buf[256];
    char sec0[512], sec1[512], sec[512];
    printf("[usb_probe] start\n");

    int hfd = open("/mnt/etc/hostname", O_RDONLY);
    if (hfd < 0) return fail("open hostname");
    ssize_t hn = read(hfd, buf, sizeof(buf) - 1);
    close(hfd);
    if (hn <= 0) return fail("read hostname");
    buf[hn] = 0;
    if (strncmp(buf, "lexell-usb", 10) != 0) return fail("hostname mismatch");
    printf("[usb_probe] rootfs=ok hostname=lexell-usb\n");

    struct stat st;
    if (stat("/dev/sda", &st) != 0 || st.st_size < 1024 * 1024) return fail("stat /dev/sda");
    int bfd = open("/dev/sda", O_RDWR);
    if (bfd < 0) return fail("open /dev/sda O_RDWR");
    memset(sec, 0, sizeof(sec));
    ssize_t br = pread(bfd, sec, 512, 512);
    if (br != 512 || memcmp(sec, "EFI PART", 8) != 0) return fail("GPT header read");
    printf("[usb_probe] blockdev=ok size=%lld gpt=ok\n", (long long)st.st_size);

    /* Explicit block flush path (SYS_FSYNC -> Ring-3 Resource Manager OP_FSYNC). */
    if (fsync(bfd) != 0) return fail("raw fsync/flush");

    uint64_t total_sectors = (uint64_t)st.st_size / 512ULL;
    uint64_t rmw_lba = total_sectors - 1500ULL;
    uint64_t big_lba = total_sectors - 1200ULL;

    /* Unaligned write must preserve adjacent sector bytes (RMW correctness). */
    if (pread(bfd, sec0, 512, (off_t)(rmw_lba * 512ULL)) != 512) return fail("rmw pread0");
    if (pread(bfd, sec1, 512, (off_t)((rmw_lba + 1ULL) * 512ULL)) != 512) return fail("rmw pread1");
    uint8_t pat[700];
    for (int i = 0; i < (int)sizeof(pat); i++) pat[i] = (uint8_t)(i * 7 + 3);
    if (pwrite(bfd, pat, sizeof(pat), (off_t)(rmw_lba * 512ULL + 100ULL)) != (ssize_t)sizeof(pat))
        return fail("rmw unaligned pwrite");
    uint8_t chk[1024];
    if (pread(bfd, chk, 1024, (off_t)(rmw_lba * 512ULL)) != 1024) return fail("rmw pread back");
    if (memcmp(chk, sec0, 100) != 0) return fail("rmw clobbered prefix");
    if (memcmp(chk + 100, pat, sizeof(pat)) != 0) return fail("rmw data mismatch");
    if (memcmp(chk + 100 + sizeof(pat), sec1 + (100 + sizeof(pat) - 512), 512 - (100 + sizeof(pat) - 512)) != 0)
        return fail("rmw clobbered suffix sector");
    if (pwrite(bfd, sec0, 512, (off_t)(rmw_lba * 512ULL)) != 512) return fail("rmw restore0");
    if (pwrite(bfd, sec1, 512, (off_t)((rmw_lba + 1ULL) * 512ULL)) != 512) return fail("rmw restore1");
    printf("[usb_probe] raw_rmw=ok\n");

    /* A 100 KiB transfer spans the 64 KiB SHM data window and multiple BOT chunks. */
    size_t biglen = 100U * 1024U;
    uint8_t *big = (uint8_t *)malloc(biglen);
    uint8_t *bigr = (uint8_t *)malloc(biglen);
    if (!big || !bigr) return fail("malloc big");
    for (size_t i = 0; i < biglen; i++) big[i] = (uint8_t)((i * 37U + 11U) & 0xffU);
    ssize_t bw = pwrite(bfd, big, biglen, (off_t)(big_lba * 512ULL));
    if (bw != (ssize_t)biglen) return fail("big pwrite");
    if (fsync(bfd) != 0) return fail("big fsync");
    memset(bigr, 0, biglen);
    ssize_t bgr = pread(bfd, bigr, biglen, (off_t)(big_lba * 512ULL));
    if (bgr != (ssize_t)biglen) return fail("big pread");
    if (memcmp(big, bigr, biglen) != 0) return fail("big transfer mismatch");
    free(big); free(bigr);
    printf("[usb_probe] raw_span64k=ok\n");

    /* 4 GiB sequential offset must be rejected rather than wrap to zero. */
    errno = 0;
    off_t ov = lseek(bfd, (off_t)0x100000000ULL, SEEK_SET);
    if (ov != (off_t)-1 || errno != EOVERFLOW) return fail("lseek 4GiB not EOVERFLOW");
    if (lseek(bfd, 0, SEEK_SET) != 0) return fail("lseek reset");
    printf("[usb_probe] offset_4g=ok\n");

    /* Concurrent block clients: raw reads compete with lexfsd file writes. */
    pid_t c1 = fork();
    if (c1 == 0) raw_read_child();
    pid_t c2 = fork();
    if (c2 == 0) raw_read_child();
    if (c1 < 0 || c2 < 0) return fail("fork raw workers");
    int wfd = open("/mnt/usb_concurrent.tmp", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (wfd < 0) return fail("open concurrent file");
    for (int i = 0; i < 6; i++) {
        char wbuf[256];
        int wn = snprintf(wbuf, sizeof(wbuf), "CONCURRENT_%d\n", i);
        if (write(wfd, wbuf, (size_t)wn) != wn || fsync(wfd) != 0) return fail("concurrent file write");
    }
    close(wfd);
    int st1 = 0, st2 = 0;
    if (waitpid(c1, &st1, 0) != c1 || !WIFEXITED(st1) || WEXITSTATUS(st1) != 0) return fail("raw worker1");
    if (waitpid(c2, &st2, 0) != c2 || !WIFEXITED(st2) || WEXITSTATUS(st2) != 0) return fail("raw worker2");
    printf("[usb_probe] concurrent=ok\n");

    /* A killed client with an outstanding USB block request must not wedge others. */
    int kp[2];
    if (pipe(kp) != 0) return fail("killed waiter pipe");
    pid_t kc = fork();
    if (kc == 0) {
        close(kp[0]);
        int kfd = open("/dev/sda", O_RDONLY);
        if (kfd < 0) _exit(20);
        uint8_t *tmp = (uint8_t *)malloc(1024U * 1024U);
        if (!tmp) _exit(21);
        char go = 'S';
        if (write(kp[1], &go, 1) != 1) _exit(22);
        close(kp[1]);
        for (int i = 0; i < 100000; i++) {
            (void)pread(kfd, tmp, 65536, (off_t)(big_lba * 512ULL));
        }
        _exit(0);
    }
    close(kp[1]);
    if (kc < 0) return fail("fork killed waiter");
    char go = 0;
    if (read(kp[0], &go, 1) != 1 || go != 'S') return fail("killed waiter sync");
    close(kp[0]);
    msleep(30);
    int stk = 0;
    int wq = waitpid(kc, &stk, WNOHANG);
    if (wq != 0) return fail("killed waiter exited before kill");
    if (kill(kc, SIGKILL) != 0) return fail("kill waiter");
    if (waitpid(kc, &stk, 0) != kc || !WIFSIGNALED(stk) || WTERMSIG(stk) != SIGKILL)
        return fail("waiter not killed by SIGKILL");
    /* Force TCB reuse and confirm subsequent clients remain correct. */
    for (int i = 0; i < 3; i++) {
        pid_t rc = fork();
        if (rc == 0) _exit(0);
        if (rc > 0) { int st = 0; if (waitpid(rc, &st, 0) != rc) return fail("reuse child"); }
    }
    memset(sec, 0, sizeof(sec));
    if (pread(bfd, sec, 512, 512) != 512 || memcmp(sec, "EFI PART", 8) != 0)
        return fail("read after killed waiter");
    printf("[usb_probe] killed_waiter=ok\n");

    int pfd = open("/mnt/usb_probe_persist.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (pfd < 0) return fail("create persist");
    const char *msg = "PROBE_PERSIST_OK\n";
    if (write(pfd, msg, strlen(msg)) != (ssize_t)strlen(msg) || fsync(pfd) != 0) return fail("write persist");
    close(pfd);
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
    if (strcmp(line, "hello") != 0) return fail("keyboard line mismatch");
    close(bfd);
    printf("[usb_probe] KEYBOARD_PASS\n");
    return 0;
}
"""


def run_checked(cmd, env=None, timeout=240):
    res = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=timeout, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"Command failed ({res.returncode}): {' '.join(map(str, cmd))}\n{res.stdout}\n{res.stderr}")
    return res


def boot_fallback_shell(ovmf_code: Path, ovmf_vars: Path, tmp: Path, img: Path) -> str:
    ovmf_vars_copy = tmp / "OVMF_VARS_fallback.fd"
    shutil.copy2(ovmf_vars, ovmf_vars_copy)
    cmd = [
        QEMU, *qemu_accel_args(), "-smp", "2", "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-nodefaults",
        "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars_copy}",
        "-device", "qemu-xhci,id=xhci0",
        "-drive", f"file={img},format=raw,if=none,id=usbdisk0",
        "-device", "usb-storage,bus=xhci0.0,drive=usbdisk0,bootindex=1",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-serial", "stdio", "-display", "none", "-no-reboot",
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, bufsize=1)
    lines: list[str] = []
    prompt_ev = threading.Event()

    def reader() -> None:
        assert proc.stdout is not None
        for ln in proc.stdout:
            clean = ln.replace("\r", "")
            lines.append(clean)
            # mini_sh writes the prompt without a trailing newline, so Python's
            # line-buffered pipe reader does not release it until more output
            # arrives. The newline-terminated banner is the readiness signal.
            if "lexell# " in clean or "LexellKernel interactive shell" in clean:
                prompt_ev.set()

    th = threading.Thread(target=reader, daemon=True)
    th.start()
    try:
        if not prompt_ev.wait(timeout=45.0):
            raise RuntimeError("Fallback mini_sh prompt not reached:\n" + "".join(lines))
        assert proc.stdin is not None
        proc.stdin.write("echo FALLBACK_BOOT_OK\nexit\n")
        proc.stdin.flush()
        try:
            rc = proc.wait(timeout=20)
        except subprocess.TimeoutExpired:
            raise RuntimeError("Fallback shell did not exit:\n" + "".join(lines))
        th.join(timeout=3.0)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait(timeout=5)
            th.join(timeout=2.0)
    log = "".join(lines)
    if rc != 33 or "FALLBACK_BOOT_OK" not in log:
        raise RuntimeError(f"Fallback mini_sh boot failed (rc={rc}):\n{log}")
    return log


def run_builder_checks(tmp: Path, kernel_elf: Path, ovmf_code: Path, ovmf_vars: Path) -> None:
    """Validate the standalone builder, including the no-BusyBox fallback and
    the builder's own kernel compile/link branch (no KERNEL_ELF override)."""
    env = os.environ.copy()
    env.pop("BUSYBOX_BIN", None)
    env.pop("KERNEL_ELF", None)
    env["USB_FORCE_MINI_SH"] = "1"
    env["DISK_MB"] = "64"
    out_fb = tmp / "fallback.img"
    fb_env = env.copy()
    fb_env["KERNEL_ELF"] = str(kernel_elf)
    res = run_checked(["bash", str(KERNEL_POC / "scripts" / "build_usb_image.sh"), str(out_fb)], env=fb_env)
    combined = res.stdout + res.stderr
    if "falling back to /bin/mini_sh" not in combined:
        raise RuntimeError(f"Builder did not use mini_sh fallback:\n{combined}")
    if not out_fb.exists() or out_fb.stat().st_size < 60 * 1024 * 1024:
        raise RuntimeError("Fallback image was not built")
    out_builder = tmp / "builder.img"
    res2 = run_checked(["bash", str(KERNEL_POC / "scripts" / "build_usb_image.sh"), str(out_builder)], env=env)
    if "Built LexellKernel UEFI USB image" not in res2.stdout:
        raise RuntimeError(f"Builder standalone compile/link branch did not complete:\n{res2.stdout}\n{res2.stderr}")
    if not out_builder.exists():
        raise RuntimeError("Builder standalone image missing")
    cdb_c = tmp / "cdb_test.c"
    cdb_c.write_text(r"""
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include "scsi_cdb.h"
static uint64_t g64(const uint8_t *p) {
    uint64_t v = 0; for (int i = 0; i < 8; i++) v = (v << 8) | p[2 + i]; return v;
}
static uint32_t g32(const uint8_t *p) {
    uint32_t v = 0; for (int i = 0; i < 4; i++) v = (v << 8) | p[10 + i]; return v;
}
int main(void) {
    uint8_t c[16];
    if (scsi_build_rw_cdb(1, 0xfffffffeULL, 2, 512, c) != 10 || c[0] != 0x28) return 1;
    if (scsi_build_rw_cdb(0, 0xfffffffeULL, 2, 512, c) != 10 || c[0] != 0x2a) return 2;
    if (scsi_build_rw_cdb(1, 0xfffffffeULL, 3, 512, c) != 16 || c[0] != 0x88) return 3;
    if (g64(c) != 0xfffffffeULL || g32(c) != 3) return 4;
    if (scsi_build_rw_cdb(0, 0xffffffffULL, 2, 512, c) != 16 || c[0] != 0x8a) return 5;
    if (scsi_build_rw_cdb(1, 0x100000000ULL, 1, 512, c) != 16 || g64(c) != 0x100000000ULL) return 6;
    if (scsi_build_rw_cdb(1, 0, 0x10000, 512, c) != 16 || g32(c) != 0x10000) return 7;
    return 0;
}
""")
    cdb_bin = tmp / "cdb_test"
    run_checked(["cc", "-O2", "-Wall", "-Wextra", "-Werror", "-I", str(KERNEL_POC / "userspace"), str(cdb_c), "-o", str(cdb_bin)])
    run_checked([str(cdb_bin)])
    boot_fallback_shell(ovmf_code, ovmf_vars, tmp, out_fb)
    print("[usb_boot] builder checks (compile/link + no-BusyBox fallback boot + SCSI CDB boundary): ok")



def _crc32_ieee(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = (crc >> 1) ^ (0xEDB88320 if (crc & 1) else 0)
    return crc ^ 0xFFFFFFFF


def make_gpt_ext4_disk(path: Path, part_guid_raw: bytes, hostname: str) -> None:
    """Create a valid GPT disk with an ext4 root in partition 2 (different identity)."""
    assert len(part_guid_raw) == 16
    root = path.parent / (path.name + ".root")
    root.mkdir(parents=True, exist_ok=True)
    (root / "etc").mkdir(exist_ok=True)
    (root / "etc" / "hostname").write_text(hostname + "\n")
    part_img = path.parent / (path.name + ".part")
    part_mb = 8
    subprocess.run([
        "mke2fs", "-q", "-t", "ext4", "-b", "4096", "-d", str(root),
        str(part_img), f"{part_mb}M",
    ], check=True)
    part_bytes = part_img.read_bytes()
    part_sectors = len(part_bytes) // 512
    total_mb = 16
    total_sectors = total_mb * 2048
    first_lba = 2048
    last_lba = first_lba + part_sectors - 1
    img = bytearray(total_mb * 1024 * 1024)
    # Protective MBR
    img[510:512] = b"\x55\xaa"
    img[446 + 4] = 0xEE
    struct.pack_into("<II", img, 446 + 8, 1, min(total_sectors - 1, 0xFFFFFFFF))
    entries = bytearray(128 * 128)
    linux_type = bytes.fromhex("af3dc60f838472478e793d69d8477de4")
    ent = bytearray(128)
    ent[0:16] = linux_type
    ent[16:32] = part_guid_raw
    struct.pack_into("<QQ", ent, 32, first_lba, last_lba)
    ent[56:72] = "OtherRootPart\0\0\0".encode()
    entries[128:256] = ent
    entries_crc = _crc32_ieee(bytes(entries))
    hdr = bytearray(92)
    hdr[0:8] = b"EFI PART"
    struct.pack_into("<I", hdr, 8, 0x00010000)
    struct.pack_into("<I", hdr, 12, 92)
    struct.pack_into("<Q", hdr, 24, 1)
    struct.pack_into("<Q", hdr, 32, total_sectors - 1)
    struct.pack_into("<Q", hdr, 40, 34)
    struct.pack_into("<Q", hdr, 48, total_sectors - 34)
    hdr[56:72] = bytes.fromhex("00112233445566778899aabbccddeeff")
    struct.pack_into("<Q", hdr, 72, 2)
    struct.pack_into("<I", hdr, 80, 128)
    struct.pack_into("<I", hdr, 84, 128)
    struct.pack_into("<I", hdr, 88, entries_crc)
    struct.pack_into("<I", hdr, 16, _crc32_ieee(bytes(hdr)))
    img[512:512 + 92] = hdr
    img[1024:1024 + len(entries)] = entries
    img[first_lba * 512:first_lba * 512 + len(part_bytes)] = part_bytes
    # Valid backup GPT header/entry array (avoids firmware repairing the disk).
    backup_entries_lba = total_sectors - 33
    img[backup_entries_lba * 512:backup_entries_lba * 512 + len(entries)] = entries
    bhdr = bytearray(hdr)
    struct.pack_into("<Q", bhdr, 24, total_sectors - 1)
    struct.pack_into("<Q", bhdr, 32, 1)
    struct.pack_into("<Q", bhdr, 72, backup_entries_lba)
    struct.pack_into("<I", bhdr, 16, 0)
    struct.pack_into("<I", bhdr, 16, _crc32_ieee(bytes(bhdr)))
    img[(total_sectors - 1) * 512:(total_sectors - 1) * 512 + 92] = bhdr
    path.write_bytes(bytes(img))


def boot_qemu_failure(ovmf_code: Path, ovmf_vars: Path, tmp: Path, img: Path,
                      extra_drive: Path | None = None) -> tuple[int, str]:
    ovmf_vars_copy = tmp / f"OVMF_FAIL_{img.stem}.fd"
    shutil.copy2(ovmf_vars, ovmf_vars_copy)
    cmd = [
        QEMU, *qemu_accel_args(), "-smp", "2", "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-nodefaults",
        "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
        "-drive", f"if=pflash,format=raw,file={ovmf_vars_copy}",
        "-device", "qemu-xhci,id=xhci0",
        "-drive", f"file={img},format=raw,if=none,id=usbdisk0",
        "-device", "usb-storage,bus=xhci0.0,drive=usbdisk0,bootindex=1",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-serial", "stdio", "-display", "none", "-no-reboot",
    ]
    if extra_drive is not None:
        cmd += [
            "-device", "qemu-xhci,id=xhci1",
            "-drive", f"file={extra_drive},format=raw,if=none,id=usbdisk1",
            "-device", "usb-storage,bus=xhci1.0,drive=usbdisk1",
        ]
    try:
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                             timeout=30, check=False)
        return res.returncode, (res.stdout or "") + (res.stderr or "")
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout or ""
        if isinstance(out, bytes):
            out = out.decode(errors="replace")
        return -999, out


def main() -> int:
    ovmf_code, ovmf_vars = find_ovmf()
    with tempfile.TemporaryDirectory(prefix="lexell-usb-boot-") as td:
        tmp = Path(td)
        kbuild = tmp / "kbuild"
        build_env = os.environ.copy()
        build_env["BUILD_DIR"] = str(kbuild)
        run_checked([str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--emit-obj"], env=build_env)
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
        run_builder_checks(tmp, kernel_elf, ovmf_code, ovmf_vars)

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

        img_bytes = usb_img.read_bytes()
        pe_lba = struct.unpack_from("<Q", img_bytes, 512 + 72)[0]
        pe_off = pe_lba * 512 + 128
        p2_first_lba, p2_last_lba = struct.unpack_from("<QQ", img_bytes, pe_off + 32)

        other_img = tmp / "other-disk.img"
        make_gpt_ext4_disk(other_img, b"OTHERBOOTID00001", "other-root")
        other_before = other_img.read_bytes()

        ovmf_vars_copy = tmp / "OVMF_VARS.fd"
        shutil.copy2(ovmf_vars, ovmf_vars_copy)
        mon_sock = tmp / "monitor.sock"
        cmd = [
            QEMU, *qemu_accel_args(), "-smp", "2", "-m", "512M",
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-nodefaults",
            "-drive", f"if=pflash,format=raw,readonly=on,file={ovmf_code}",
            "-drive", f"if=pflash,format=raw,file={ovmf_vars_copy}",
            "-device", "qemu-xhci,id=xhci0",
            "-device", "qemu-xhci,id=xhci1",
            "-device", "qemu-xhci,id=xhci2",
            "-drive", f"file={usb_img},format=raw,if=none,id=usbdisk",
            "-drive", f"file={other_img},format=raw,if=none,id=otherdisk",
            # Controller 0: nested hubs + boot keyboard, plus a foreign disk.
            "-device", "usb-hub,bus=xhci0.0,port=1,id=h0a",
            "-device", "usb-hub,bus=xhci0.0,port=1.2,id=h0b",
            "-device", "usb-storage,bus=xhci0.0,port=2,drive=otherdisk",
            # Controller 1: duplicate keyboard-only controller (must be released).
            # Create its keyboard before the selected one so QEMU input targets
            # the selected keyboard on controller 0.
            "-device", "usb-hub,bus=xhci1.0,port=1,id=h1a",
            "-device", "usb-kbd,bus=xhci1.0,port=1.1",
            "-device", "usb-kbd,bus=xhci0.0,port=1.2.1",
            # Controller 2: boot stick behind a hub.
            "-device", "usb-hub,bus=xhci2.0,port=1,id=h2a",
            "-device", "usb-storage,bus=xhci2.0,port=1.1,drive=usbdisk,bootindex=1",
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
            if not ready_ev.wait(timeout=60.0):
                raise RuntimeError("Timed out waiting for READY_FOR_KEYS:\n" + "".join(lines))
            time.sleep(0.4)
            mon = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            mon.connect(str(mon_sock))
            time.sleep(0.2)
            for key in ("h", "e", "l", "l", "o", "ret"):
                mon.sendall(f"sendkey {key}\n".encode())
                time.sleep(0.18)
            mon.close()
            try:
                rc = proc.wait(timeout=30)
            except subprocess.TimeoutExpired:
                raise RuntimeError("Timed out waiting for QEMU exit after key injection:\n" + "".join(lines))
            rthr.join(timeout=5.0)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
                rthr.join(timeout=2.0)

        log = "".join(lines)
        if rc != 33:
            raise RuntimeError(f"USB boot QEMU exited with status {rc} (expected 33)\n{log}")
        for bad in ("[xhci_drv] FAIL:", "[usb_init] FAIL:", "[lexfsd] FAIL:", "[usb_probe] FAIL:"):
            if bad in log:
                raise RuntimeError(f"Unexpected failure marker {bad!r} in USB boot log:\n{log}")
        for marker in (
            "[core 0] mounted ustar initramfs",
            "[core 0] iommu: vt-d enabled (",
            "[xhci_drv] BOT mass storage",
            "[xhci_drv] HID keyboard",
            "[xhci_drv] READY hid=1 storage=1",
            "ignoring USB disk slot=",
            "[xhci_drv] release ok controllers=2",
            f"[lexfsd] detected GPT partition 2 at LBA {p2_first_lba}",
            "[lexfsd] mounted persistent ext4 filesystem at /mnt",
            "[usb_init] USB root filesystem mounted at /mnt",
            "[usb_probe] rootfs=ok hostname=lexell-usb",
            "[usb_probe] blockdev=ok size=",
            "[usb_probe] raw_rmw=ok",
            "[usb_probe] raw_span64k=ok",
            "[usb_probe] offset_4g=ok",
            "[usb_probe] concurrent=ok",
            "[usb_probe] killed_waiter=ok",
            "[usb_probe] persist=ok",
            "[usb_probe] KEYLINE:hello",
            "[usb_probe] KEYBOARD_PASS",
            "[usb_init] session complete",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log:
                raise RuntimeError(f"Missing marker {marker!r} in USB boot log:\n{log}")
        # Nested hub enumeration must show at least one device at route depth 2.
        if not re.search(r"\[xhci_drv\] hub slot=\d+ port=\d+ -> slot=\d+ .* route=0x[0-9a-f]{2}", log):
            raise RuntimeError(f"Missing nested hub enumeration marker:\n{log}")

        img_bytes_after = usb_img.read_bytes()
        part2 = tmp / "part2.ext4"
        part2.write_bytes(img_bytes_after[p2_first_lba * 512 : (p2_last_lba + 1) * 512])
        fsck = subprocess.run(["e2fsck", "-fn", str(part2)], capture_output=True, text=True, check=False)
        if fsck.returncode != 0:
            raise RuntimeError(f"e2fsck -fn failed:\n{fsck.stdout}\n{fsck.stderr}")
        dbg = subprocess.run(
            ["debugfs", "-R", "cat /usb_probe_persist.txt", str(part2)],
            capture_output=True, text=True, check=False,
        )
        if dbg.returncode != 0 or dbg.stdout != "PROBE_PERSIST_OK\n":
            raise RuntimeError(f"Persistent probe file missing/bad:\n{dbg.stdout}\n{dbg.stderr}")
        other_after = other_img.read_bytes()
        if other_after != other_before:
            for off in range(min(len(other_before), len(other_after))):
                if other_before[off] != other_after[off]:
                    raise RuntimeError(f"Unrelated USB disk contents modified at offset {off}: {other_before[off]:02x}->{other_after[off]:02x} around {other_after[max(0,off-8):off+24]!r}")

        # T3: boot identity fail-closed / bound-partition / duplicate-identity cases.
        def build_variant(name: str, extra_env: dict[str, str]) -> Path:
            out = tmp / f"{name}.img"
            venv = os.environ.copy()
            venv.update({"KERNEL_ELF": str(kernel_elf), "DISK_MB": "64"})
            venv.update(extra_env)
            run_checked(["bash", str(KERNEL_POC / "scripts" / "build_usb_image.sh"), str(out)], env=venv)
            return out

        missing_img = build_variant("no_id", {"USB_SKIP_ROOT_ID": "1"})
        rc_m, log_m = boot_qemu_failure(ovmf_code, ovmf_vars, tmp, missing_img)
        if rc_m == 33 or "[xhci_drv] FAIL: missing or malformed boot identity" not in log_m:
            raise RuntimeError(f"Missing boot identity was not fail-closed (rc={rc_m}):\n{log_m}")

        bad_img = build_variant("bad_id", {"USB_ROOT_ID_BAD": "1"})
        rc_b, log_b = boot_qemu_failure(ovmf_code, ovmf_vars, tmp, bad_img)
        if rc_b == 33 or "[xhci_drv] FAIL: missing or malformed boot identity" not in log_b:
            raise RuntimeError(f"Malformed boot identity was not fail-closed (rc={rc_b}):\n{log_b}")

        wrongpart_img = build_variant("wrong_part", {"USB_ROOT_ID_BIND_PART": "3"})
        rc_w, log_w = boot_qemu_failure(ovmf_code, ovmf_vars, tmp, wrongpart_img)
        if rc_w == 33 or "[xhci_drv] FAIL:" not in log_w or "invalid/ambiguous GPT identity" not in log_w:
            raise RuntimeError(f"Boot identity bound to wrong GPT entry was not rejected (rc={rc_w}):\n{log_w}")

        dup_img = tmp / "dup_usb.img"
        shutil.copy2(usb_img, dup_img)
        rc_d, log_d = boot_qemu_failure(ovmf_code, ovmf_vars, tmp, usb_img, extra_drive=dup_img)
        if rc_d == 33 or "[xhci_drv] FAIL: duplicate USB boot identity" not in log_d:
            raise RuntimeError(f"Duplicate boot identity was not rejected (rc={rc_d}):\n{log_d}")

        print("PASS: UEFI multi-controller USB boot (OVMF) + nested hubs + duplicate-controller reclaim + boot identity + HID->TTY + BOT /dev/sda edge cases + ext4 persistence")
        return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
