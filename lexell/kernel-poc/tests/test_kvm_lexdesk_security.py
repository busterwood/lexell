#!/usr/bin/env python3
"""Phase 5B Live QEMU/KVM Desktop Security Gate.

Suite A (Interactive Greeter --require-login):
  1. Boots an image built with --require-login; asserts [lexlogin] greeter
     renders and LEXDESK_READY does NOT appear before authentication.
  2. Sends wrong credentials (lex / wrongpass) via HMP sendkey; asserts
     [lexlogin] auth fail user=lex and NO desktop launch.
  3. Sends valid credentials (lex / lex); asserts [lexlogin] auth ok,
     [lexdesk] dropped privs uid=1000 gid=1000, and [lexdesk] LEXDESK_READY.

Suite B (Unprivileged Desktop Session, Sandbox, FD Isolation & Display Auth):
  4. Runs a static C probe inside the logged-in desktop terminal verifying:
       - uid == euid == gid == egid == 1000
       - PR_GET_NO_NEW_PRIVS == 1, SYS_LEXELL_GET_SANDBOX == 0x0f
       - setuid(0) -> EPERM, kill(1, SIGTERM) -> EPERM
       - open(/mnt/etc/shadow) -> EACCES
       - open(/dev/ps2raw, /dev/fb0, /dev/lexlink0, /dev/vda) -> EACCES/EPERM
       - /run/user/1000/lexui.sock & lexui.token stat mode 0600, uid=1000, gid=1000
       - Zero leaked privileged FDs in child terminal (fd 3..63 closed, no FB ioctl)
       - Connecting to /run/user/1000/lexui.sock with wrong or missing LEXUI_TOKEN
         triggers [lexdesk] auth reject token and immediate socket close (EOF)
  5. Presses Super+T; verifies lexui_taskman authenticates with SO_PEERCRED +
     LEXUI_TOKEN ([lexdesk] auth ok cid=...) and renders cleanly.
  6. Clean ACPI S5 poweroff + e2fsck -fn + exact verification of probe log.
"""

from __future__ import annotations

import os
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
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"

PROBE_C_SRC = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>

#define SYS_LEXELL_GET_SANDBOX 1481
#define SANDBOX_APP_PROFILE    0x0fL
#define FBIOGET_VSCREENINFO    0x4600UL

static char g_log[16384];
static size_t g_log_len = 0;
static int g_fails = 0;

static void plog(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    if (g_log_len + 1 < sizeof(g_log)) {
        int n = vsnprintf(g_log + g_log_len, sizeof(g_log) - g_log_len, fmt, ap);
        if (n > 0) {
            size_t avail = sizeof(g_log) - 1 - g_log_len;
            g_log_len += (size_t)n < avail ? (size_t)n : avail;
        }
    }
    va_end(ap);
}

static void failf(const char *fmt, ...) {
    g_fails++;
    plog("FAIL: ");
    va_list ap;
    va_start(ap, fmt);
    if (g_log_len + 1 < sizeof(g_log)) {
        int n = vsnprintf(g_log + g_log_len, sizeof(g_log) - g_log_len, fmt, ap);
        if (n > 0) {
            size_t avail = sizeof(g_log) - 1 - g_log_len;
            g_log_len += (size_t)n < avail ? (size_t)n : avail;
        }
    }
    va_end(ap);
    plog("\n");
}

static int connect_unix(const char *path) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    snprintf(sa.sun_path, sizeof(sa.sun_path), "%s", path);
    if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static int wait_eof(int fd, int timeout_ms) {
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLIN | POLLHUP | POLLERR;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, timeout_ms);
    if (pr <= 0) return -1;
    uint8_t buf[64];
    ssize_t n = read(fd, buf, sizeof(buf));
    if (n == 0) return 0; /* EOF = rejected and closed */
    if (n < 0 && (errno == ECONNRESET || errno == EPIPE)) return 0;
    return -2; /* unexpected data */
}

static void check_dev_denied(const char *path, int flags) {
    errno = 0;
    int fd = open(path, flags);
    if (fd >= 0) {
        close(fd);
        failf("open(%s) unexpectedly succeeded", path);
    } else if (errno != EACCES && errno != EPERM) {
        failf("open(%s) errno=%d (want EACCES=%d or EPERM=%d)", path, errno, EACCES, EPERM);
    } else {
        plog("OK: open(%s) denied errno=%d\n", path, errno);
    }
}

static void check_write_denied(const char *path) {
    errno = 0;
    int fd = open(path, O_WRONLY);
    if (fd >= 0) {
        close(fd);
        failf("open(%s, O_WRONLY) unexpectedly succeeded", path);
    } else if (errno != EACCES) {
        failf("open(%s, O_WRONLY) errno=%d (want EACCES=%d)", path, errno, EACCES);
    } else {
        plog("OK: open(%s, O_WRONLY) -> EACCES\n", path);
    }
}

int main(void) {
    /* 1. Check leaked FDs BEFORE opening any probe sockets/files. */
    int leaked = 0;
    for (int fd = 3; fd < 64; fd++) {
        errno = 0;
        if (fcntl(fd, F_GETFD) != -1 || errno != EBADF) {
            failf("leaked open fd=%d (errno=%d)", fd, errno);
            leaked++;
        }
    }
    uint8_t vinfo[160];
    for (int fd = 0; fd < 64; fd++) {
        if (ioctl(fd, FBIOGET_VSCREENINFO, vinfo) == 0) {
            failf("FBIOGET_VSCREENINFO succeeded on inherited fd=%d", fd);
            leaked++;
        }
    }
    if (leaked == 0) {
        plog("OK: no leaked privileged FDs (fd 3..63 all EBADF)\n");
    }

    /* 2. Credentials & sandbox */
    uid_t uid = getuid(), euid = geteuid();
    gid_t gid = getgid(), egid = getegid();
    if (uid != 1000 || euid != 1000 || gid != 1000 || egid != 1000) {
        failf("unexpected creds uid=%u euid=%u gid=%u egid=%u", uid, euid, gid, egid);
    } else {
        plog("OK: creds uid=1000 euid=1000 gid=1000 egid=1000\n");
    }

    int nnp = prctl(PR_GET_NO_NEW_PRIVS, 0, 0, 0, 0);
    if (nnp != 1) {
        failf("PR_GET_NO_NEW_PRIVS=%d (want 1)", nnp);
    } else {
        plog("OK: PR_GET_NO_NEW_PRIVS=1\n");
    }

    long sb = syscall(SYS_LEXELL_GET_SANDBOX);
    if (sb != SANDBOX_APP_PROFILE) {
        failf("SYS_LEXELL_GET_SANDBOX=0x%lx (want 0x%lx)", sb, SANDBOX_APP_PROFILE);
    } else {
        plog("OK: SYS_LEXELL_GET_SANDBOX=0x0f\n");
    }

    /* 3. Privilege escalation & PID 1 kill denials */
    errno = 0;
    if (setuid(0) == 0 || errno != EPERM) {
        failf("setuid(0) did not fail with EPERM (errno=%d)", errno);
    } else {
        plog("OK: setuid(0) -> EPERM\n");
    }
    errno = 0;
    if (kill(1, SIGTERM) == 0 || errno != EPERM) {
        failf("kill(1, 15) did not fail with EPERM (errno=%d)", errno);
    } else {
        plog("OK: kill(1, 15) -> EPERM\n");
    }

    /* 4. Sensitive files & raw /dev lockdown */
    errno = 0;
    int sfd = open("/mnt/etc/shadow", O_RDONLY);
    if (sfd >= 0) {
        close(sfd);
        failf("open(/mnt/etc/shadow) unexpectedly succeeded");
    } else if (errno != EACCES) {
        failf("open(/mnt/etc/shadow) errno=%d (want EACCES=%d)", errno, EACCES);
    } else {
        plog("OK: open(/mnt/etc/shadow) -> EACCES\n");
    }
    check_dev_denied("/dev/ps2raw", O_RDONLY);
    check_dev_denied("/dev/fb0", O_RDWR);
    check_dev_denied("/dev/lexlink0", O_RDONLY);
    check_dev_denied("/dev/vda", O_RDONLY);
    check_write_denied("/mnt/usr/bin/lexlogin");
    check_write_denied("/mnt/usr/bin/lexui-host");
    check_write_denied("/mnt/etc/passwd");
    check_write_denied("/mnt/etc/lexos.yaml");

    /* 5. Per-user runtime dir, socket & token permissions */
    struct stat st;
    if (stat("/run/user/1000", &st) != 0) {
        failf("stat(/run/user/1000) failed errno=%d", errno);
    } else if (!S_ISDIR(st.st_mode) || (st.st_mode & 0777) != 0700 || st.st_uid != 1000 || st.st_gid != 1000) {
        failf("/run/user/1000 mode=0%o uid=%u gid=%u (want dir 0700 1000:1000)",
              (unsigned)(st.st_mode & 0777), st.st_uid, st.st_gid);
    } else {
        plog("OK: /run/user/1000 dir mode=0700 uid=1000 gid=1000\n");
    }
    if (stat("/run/user/1000/lexui.sock", &st) != 0) {
        failf("stat(/run/user/1000/lexui.sock) failed errno=%d", errno);
    } else if ((st.st_mode & 0777) != 0600 || st.st_uid != 1000 || st.st_gid != 1000) {
        failf("lexui.sock mode=0%o uid=%u gid=%u (want 0600 1000:1000)",
              (unsigned)(st.st_mode & 0777), st.st_uid, st.st_gid);
    } else {
        plog("OK: /run/user/1000/lexui.sock mode=0600 uid=1000 gid=1000\n");
    }

    if (stat("/run/user/1000/lexui.token", &st) != 0) {
        failf("stat(/run/user/1000/lexui.token) failed errno=%d", errno);
    } else if ((st.st_mode & 0777) != 0600 || st.st_uid != 1000 || st.st_gid != 1000) {
        failf("lexui.token mode=0%o uid=%u gid=%u (want 0600 1000:1000)",
              (unsigned)(st.st_mode & 0777), st.st_uid, st.st_gid);
    } else {
        plog("OK: /run/user/1000/lexui.token mode=0600 uid=1000 gid=1000\n");
    }

    /* 6. Display IPC auth rejection: wrong LEXUI_TOKEN */
    int c1 = connect_unix("/run/user/1000/lexui.sock");
    if (c1 < 0) {
        failf("connect(lexui.sock) for wrong-token test failed errno=%d", errno);
    } else {
        /* FrameHeader(magic=0x4C58, ops=1, len=1+2+8=11) + OP_AUTH_HELLO(0x09) + u16(8) + "deadbeef" */
        uint8_t frame[8 + 11] = {
            0x58, 0x4C, 0x01, 0x00, 11, 0, 0, 0,
            0x09, 0x08, 0x00, 'd','e','a','d','b','e','e','f'
        };
        if (write(c1, frame, sizeof(frame)) != (ssize_t)sizeof(frame)) {
            failf("write wrong-token frame failed errno=%d", errno);
        } else if (wait_eof(c1, 2000) != 0) {
            failf("wrong-token client was not closed by compositor");
        } else {
            plog("OK: wrong LEXUI_TOKEN rejected and closed (EOF)\n");
        }
        close(c1);
    }

    /* 7. Display IPC auth rejection: missing OP_AUTH_HELLO (sending OP_CLOSE_WINDOW first) */
    int c2 = connect_unix("/run/user/1000/lexui.sock");
    if (c2 < 0) {
        failf("connect(lexui.sock) for missing-token test failed errno=%d", errno);
    } else {
        /* FrameHeader(magic=0x4C58, ops=1, len=3) + OP_CLOSE_WINDOW(0x08) + u16(1) */
        uint8_t frame[8 + 3] = {
            0x58, 0x4C, 0x01, 0x00, 3, 0, 0, 0,
            0x08, 0x01, 0x00
        };
        if (write(c2, frame, sizeof(frame)) != (ssize_t)sizeof(frame)) {
            failf("write missing-token frame failed errno=%d", errno);
        } else if (wait_eof(c2, 2000) != 0) {
            failf("missing-token client was not closed by compositor");
        } else {
            plog("OK: missing LEXUI_TOKEN rejected and closed (EOF)\n");
        }
        close(c2);
    }

    /* 8. Display IPC pre-auth oversized payload (>8192 bytes) -> rx overflow + EOF */
    int c3 = connect_unix("/run/user/1000/lexui.sock");
    if (c3 < 0) {
        failf("connect(lexui.sock) for pre-auth overflow test failed errno=%d", errno);
    } else {
        /* Valid header claiming 12288-byte payload followed by 12288 bytes (exceeds 8192 pre-auth cap). */
        uint8_t big[8 + 12288];
        memset(big, 'A', sizeof(big));
        big[0] = 0x58; big[1] = 0x4C; /* magic */
        big[2] = 0x01; big[3] = 0x00; /* opCount=1 */
        big[4] = 0x00; big[5] = 0x30; big[6] = 0x00; big[7] = 0x00; /* payloadBytes=12288 */
        signal(SIGPIPE, SIG_IGN);
        size_t sent = 0;
        int closed_early = 0;
        while (sent < sizeof(big)) {
            ssize_t w = write(c3, big + sent, sizeof(big) - sent);
            if (w <= 0) {
                if (w < 0 && (errno == EPIPE || errno == ECONNRESET)) {
                    closed_early = 1;
                    break;
                }
                break;
            }
            sent += (size_t)w;
        }
        if (!closed_early && wait_eof(c3, 2000) != 0) {
            failf("pre-auth oversized payload client was not closed by compositor");
        } else {
            plog("OK: pre-auth oversized payload (>8192B) rejected and closed\n");
        }
        close(c3);
    }

    int lfd = open("/mnt/home/lex/sec_probe.log", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (lfd < 0) {
        failf("open(/mnt/home/lex/sec_probe.log) failed errno=%d", errno);
    } else {
        if (g_fails == 0) {
            plog("OK: /mnt/home/lex writable by uid=1000\n");
            plog("ALL_CHECKS_PASSED\n");
        } else {
            plog("TOTAL_FAILS=%d\n", g_fails);
        }
        (void)write(lfd, g_log, g_log_len);
        (void)fsync(lfd);
        close(lfd);
    }
    if (g_fails == 0) {
        printf("SECPROBE_OK\n");
    } else {
        fwrite(g_log, 1, g_log_len, stdout);
        printf("SECPROBE_FAIL_%d\n", g_fails);
    }
    fflush(stdout);
    return g_fails == 0 ? 0 : 1;
}
"""


def compile_probe(overlay_dir: Path, tmpdir: Path) -> None:
    src = tmpdir / "secprobe.c"
    src.write_text(PROBE_C_SRC, encoding="utf-8")
    out_bin = overlay_dir / "usr" / "bin" / "secprobe"
    out_bin.parent.mkdir(parents=True, exist_ok=True)
    base.run_checked([
        MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
        str(src), "-o", str(out_bin),
    ])
    out_bin.chmod(0o755)


def read_ext4_file(img: Path, tmpdir: Path, ext4_path: str) -> str:
    part2 = tmpdir / "part2.img"
    if not part2.exists():
        with img.open("rb") as src, part2.open("wb") as dst:
            src.seek(base.PART2_START_LBA * 512)
            remaining = base.PART2_SIZE_SECTORS * 512
            while remaining > 0:
                chunk = src.read(min(remaining, 4 * 1024 * 1024))
                check(bool(chunk), "short read extracting partition 2")
                dst.write(chunk)
                remaining -= len(chunk)
    replay = tmpdir / "part2_replay.img"
    shutil.copy2(part2, replay)
    subprocess.run(
        ["e2fsck", "-fy", str(replay)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False,
    )
    out = tmpdir / "extracted_probe.log"
    if out.exists():
        out.unlink()
    r = subprocess.run(
        ["debugfs", "-R", f"dump {ext4_path} {out}", str(replay)],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False,
    )
    check(r.returncode == 0 and out.exists(), f"debugfs dump {ext4_path} failed: {r.stderr}")
    return out.read_text(encoding="utf-8", errors="replace")


def run_security_gate(img: Path, tmpdir: Path) -> None:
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

        # ---- Suite A: Interactive Greeter (--require-login) -----------------
        log_greeter, t_greeter = base.wait_serial(serial_path, "[lexlogin] greeter ready", 30.0, proc)
        check("LEXDESK_READY" not in log_greeter,
              f"LEXDESK_READY appeared BEFORE login!\n{log_greeter[-2000:]}")
        time.sleep(0.3)
        shot_g, gw, gh, gpx = None, 0, 0, b""
        gw, gh, gpx = base.capture_screen(mon, tmpdir / "greeter.ppm")
        gstats = base.ppm_stats(gw, gh, gpx)
        check(gstats["non_blank"] > 5000 and gstats["colors"] >= 4,
              f"greeter framebuffer appears blank: {gstats}")
        if base.OCR_AVAILABLE:
            ocr_g = base.ocr_ppm(tmpdir / "greeter.ppm", tmpdir, "greeter") or ""
            norm_g = base.normalize_ocr(ocr_g)
            check("login" in norm_g or "username" in norm_g or "password" in norm_g,
                  f"greeter OCR missing login prompt:\n{ocr_g}")
        print(f"  [Suite A] greeter rendered ({gw}x{gh}, colors={gstats['colors']}) in {t_greeter:.2f}s; LEXDESK_READY absent")

        # Send wrong password: username=lex, Tab, password=wrongpass, Enter
        base.type_text(mon, "lex\twrongpass\n")
        base.wait_serial(serial_path, "[lexlogin] auth fail user=lex", 10.0, proc)
        time.sleep(1.0)
        log_fail = base.read_serial(serial_path)
        check("LEXDESK_READY" not in log_fail,
              f"LEXDESK_READY appeared after wrong password!\n{log_fail[-2000:]}")
        print("  [Suite A] wrong password rejected ([lexlogin] auth fail user=lex), desktop NOT launched")

        # Send valid password: username is already 'lex' and focus is on password field
        base.type_text(mon, "lex\n")
        base.wait_serial(serial_path, "[lexlogin] auth ok user=lex uid=1000 gid=1000", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] dropped privs uid=1000 gid=1000", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] LEXDESK_READY", 15.0, proc)
        time.sleep(0.7)
        print("  [Suite A] valid login succeeded -> dropped privs uid=1000 gid=1000 -> LEXDESK_READY")

        # ---- Suite B: Unprivileged Desktop, Sandbox, FD Isolation & IPC Auth
        base.type_text(mon, "secprobe\n")
        deadline = time.monotonic() + 15.0
        while time.monotonic() < deadline:
            cur = base.read_serial(serial_path)
            if cur.count("[lexdesk] auth reject token") >= 2 and "[lexdesk] rx overflow" in cur:
                break
            check(proc.poll() is None, "QEMU exited while running secprobe")
            time.sleep(0.15)
        log_probe = base.read_serial(serial_path)
        check(log_probe.count("[lexdesk] auth reject token") >= 2,
              f"expected >=2 '[lexdesk] auth reject token' lines in serial log\n{log_probe[-3000:]}")
        check("[lexdesk] rx overflow" in log_probe,
              f"expected '[lexdesk] rx overflow' in serial log\n{log_probe[-3000:]}")
        if base.OCR_AVAILABLE:
            _, _, _, _, ocr_sp = base.wait_screen_ocr(
                mon, tmpdir, "secprobe",
                lambda text, _px, _w, _h: (
                    "secprobeok" in base.normalize_ocr(text or "")
                    or "secprobefail" in base.normalize_ocr(text or "")
                ),
                timeout=10.0,
                crop="640x240+0+36",
            )
            check("secprobeok" in base.normalize_ocr(ocr_sp or ""),
                  f"secprobe reported failure on terminal:\n{ocr_sp}")
        else:
            time.sleep(1.0)
        print("  [Suite B] secprobe completed; wrong & missing LEXUI_TOKEN rejected by compositor")

        # Press Super+T -> Taskman authenticates via SO_PEERCRED + LEXUI_TOKEN and renders cleanly
        mon.cmd("sendkey meta_l-t 60")
        base.wait_serial(serial_path, "[lexdesk] launched lexui_taskman", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] auth ok cid=", 10.0, proc)
        base.wait_serial(serial_path, "[lexdesk] window id=1 workspace=1", 12.0, proc)
        shot_tm, tw, th, tpx, tocr = base.wait_screen_ocr(
            mon, tmpdir, "taskman_auth",
            lambda text, spx, sw, sh: (
                base.ppm_stats(sw, sh, spx)["colors"] > 1000
                or (base.OCR_AVAILABLE and any(k in base.normalize_ocr(text or "") for k in ("taskman", "overview", "processes")))
            ),
            timeout=12.0,
        )
        tstats = base.ppm_stats(tw, th, tpx)
        check(tstats["colors"] > 1000, f"Taskman UI did not render cleanly: {tstats}")
        print(f"  [Suite B] Super+T Taskman authenticated (SO_PEERCRED + LEXUI_TOKEN) and rendered (colors={tstats['colors']})")

        # Clean ACPI S5 poweroff
        t_sd = time.monotonic()
        mon.cmd("system_powerdown")
        rc = proc.wait(timeout=15.0)
        check(rc == 0, f"QEMU exit code after poweroff was {rc} (expected 0)")
        log = base.read_serial(serial_path)
        for marker in (
            "[lexlogin] cleaned up session runtime uid=1000",
            "[lexinit] received signal 15; shutting down",
            "[lexinit] shutdown complete; invoking ACPI S5 poweroff",
        ):
            check(marker in log, f"missing shutdown marker {marker!r}")
        check("rt_kernel_panic" not in log and "kernel panic" not in log.lower(),
              "kernel panic reported in serial log")
        print(f"  [Suite B] clean ACPI S5 poweroff in {time.monotonic() - t_sd:.2f}s")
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
    with tempfile.TemporaryDirectory(prefix="lexell-p5b-sec-") as tmp:
        tmpdir = Path(tmp)
        t0 = time.monotonic()
        overlay = tmpdir / "overlay"
        compile_probe(overlay, tmpdir)

        print("[Phase 5B Security] Building 512 MiB LexOS image with --require-login...")
        base.ensure_lexui_binaries()
        img = base.build_image(
            tmpdir,
            extra_args=["--require-login", "--rootfs-dir", str(overlay)],
        )

        print("[Phase 5B Security] Booting OVMF/q35/KVM desktop security suites A & B...")
        run_security_gate(img, tmpdir)

        print("[Phase 5B Security] Checking ext4 root partition & sec_probe.log...")
        base.extract_and_fsck(img, tmpdir)
        probe_log = read_ext4_file(img, tmpdir, "/home/lex/sec_probe.log")
        for ln in probe_log.splitlines():
            print(f"    [probe] {ln}")
        check("FAIL:" not in probe_log, f"secprobe reported failures:\n{probe_log}")
        check("ALL_CHECKS_PASSED" in probe_log, f"secprobe missing ALL_CHECKS_PASSED:\n{probe_log}")

        print(f"PASS Phase 5B Desktop Security KVM Gate (Suites A & B, e2fsck=0, elapsed={time.monotonic() - t0:.1f}s)")
    if not had_build_dir and (base.KERNEL_POC / "build").exists():
        raise RuntimeError("Unexpected build/ directory created inside lexell/kernel-poc/")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
