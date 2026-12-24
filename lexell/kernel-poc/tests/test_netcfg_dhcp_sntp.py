#!/usr/bin/env python3
"""Milestone 6 Gate: Live QEMU/KVM SLIRP DHCPv4 + /etc/resolv.conf + SNTP + static IPv4."""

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

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

NTP_UNIX_EPOCH_DELTA = 2208988800
TARGET_UNIX_SEC = 1798027200  # 2026-12-23 12:00:00 UTC


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def build_limine_iso(iso_root: Path, iso_out: Path) -> None:
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
    shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
    run_checked([
        XORRISO, "-as", "mkisofs",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        str(iso_root), "-o", str(iso_out),
    ])
    subprocess.run(
        [LIMINE, "bios-install", str(iso_out)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
    )


class MiniSntpServer:
    def __init__(self, target_unix: int) -> None:
        self.target_unix = target_unix
        self.hits = 0
        self._stop = threading.Event()
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.settimeout(0.2)
        self.port = int(self.sock.getsockname()[1])
        self._thread = threading.Thread(target=self._serve, daemon=True)

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self._thread.join(timeout=2.0)
        self.sock.close()

    def _serve(self) -> None:
        ntp_sec = (self.target_unix + NTP_UNIX_EPOCH_DELTA) & 0xFFFFFFFF
        while not self._stop.is_set():
            try:
                data, addr = self.sock.recvfrom(256)
            except socket.timeout:
                continue
            except OSError:
                break
            if len(data) < 48:
                continue
            self.hits += 1
            resp = bytearray(48)
            resp[0] = 0x24  # LI=0, VN=4, Mode=4 (server)
            resp[1] = 1     # stratum 1
            resp[2] = 4     # poll
            resp[3] = 0xEC  # precision (-20)
            resp[12:16] = b"LEXK"
            # Originate timestamp = client transmit timestamp
            resp[24:32] = data[40:48]
            # Reference / Receive / Transmit timestamps
            struct.pack_into("!II", resp, 16, ntp_sec, 0)
            struct.pack_into("!II", resp, 32, ntp_sec, 0)
            struct.pack_into("!II", resp, 40, ntp_sec, 0)
            self.sock.sendto(resp, addr)


HARNESS_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SIOCGIFADDR   0x8915
#define SIOCSIFADDR   0x8916
#define SIOCGIFHWADDR 0x8927

static int set_ip(int fd, uint32_t ip_be) {
    unsigned char ifr[40];
    memset(ifr, 0, sizeof(ifr));
    strcpy((char *)ifr, "eth0");
    ifr[16] = 2; /* AF_INET */
    memcpy(ifr + 20, &ip_be, 4);
    return ioctl(fd, SIOCSIFADDR, ifr);
}

static int get_ip(int fd, uint32_t *ip_host_out) {
    unsigned char ifr[40];
    memset(ifr, 0, sizeof(ifr));
    strcpy((char *)ifr, "eth0");
    if (ioctl(fd, SIOCGIFADDR, ifr) < 0) return -1;
    uint32_t ip = ((uint32_t)ifr[20] << 24) |
                  ((uint32_t)ifr[21] << 16) |
                  ((uint32_t)ifr[22] << 8)  |
                  ((uint32_t)ifr[23]);
    *ip_host_out = ip;
    return 0;
}

static int get_mac(int fd, unsigned char mac[6]) {
    unsigned char ifr[40];
    memset(ifr, 0, sizeof(ifr));
    strcpy((char *)ifr, "eth0");
    if (ioctl(fd, SIOCGIFHWADDR, ifr) < 0) return -1;
    memcpy(mac, ifr + 18, 6);
    return 0;
}

static int run_cmd(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        execv(argv[0], argv);
        perror("execv");
        _exit(127);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) return -1;
    }
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static int file_contains(const char *path, const char *needle) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;
    char buf[512];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return 0;
    buf[n] = '\0';
    return strstr(buf, needle) != NULL;
}

static int ip_to_be(uint8_t a, uint8_t b, uint8_t c, uint8_t d) {
    unsigned char raw[4] = {a, b, c, d};
    uint32_t v = 0;
    memcpy(&v, raw, 4);
    return (int)v;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[harness] waiting for /mnt/usr/bin/lexnetcfg...\n");
    int ready = 0;
    for (int i = 0; i < 200; i++) {
        if (access("/mnt/usr/bin/lexnetcfg", X_OK) == 0) { ready = 1; break; }
        struct timespec ts = {0, 25 * 1000 * 1000};
        nanosleep(&ts, NULL);
    }
    if (!ready) {
        printf("[harness] FAIL: /mnt/usr/bin/lexnetcfg not mounted\n");
        return 1;
    }

    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0) {
        printf("[harness] FAIL: socket errno=%d\n", errno);
        return 1;
    }

    unsigned char mac[6] = {0};
    if (get_mac(s, mac) < 0) {
        printf("[harness] FAIL: SIOCGIFHWADDR errno=%d\n", errno);
        return 1;
    }
    printf("[harness] mac=%02x:%02x:%02x:%02x:%02x:%02x\n",
           mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
    int mac_nonzero = 0;
    for (int i = 0; i < 6; i++) if (mac[i] != 0) mac_nonzero = 1;
    if (!mac_nonzero) {
        printf("[harness] FAIL: zero MAC\n");
        return 1;
    }

    /* Reset guestIp to 0.0.0.0 to prove DHCP acquires a brand-new lease */
    if (set_ip(s, 0) < 0) {
        printf("[harness] FAIL: SIOCSIFADDR 0.0.0.0 errno=%d\n", errno);
        return 1;
    }
    uint32_t ip = 0xffffffffu;
    if (get_ip(s, &ip) < 0 || ip != 0) {
        printf("[harness] FAIL: expected reset ip=0.0.0.0 got=0x%08x\n", ip);
        return 1;
    }
    printf("[harness] reset ip=0.0.0.0 verified\n");

    /* Run lexnetcfg dhcp + SNTP against host SNTP via SLIRP 10.0.2.2:<port> */
    char *dhcp_argv[] = {
        "/mnt/usr/bin/lexnetcfg",
        "dhcp",
        "--timeout-ms", "5000",
        "--resolv", "/mnt/etc/resolv.conf",
        "--sntp", "10.0.2.2:__SNTP_PORT__",
        NULL
    };
    int rc = run_cmd(dhcp_argv);
    if (rc != 0) {
        printf("[harness] FAIL: lexnetcfg dhcp exited %d\n", rc);
        return 1;
    }

    if (get_ip(s, &ip) < 0) {
        printf("[harness] FAIL: SIOCGIFADDR after dhcp errno=%d\n", errno);
        return 1;
    }
    printf("[harness] post-dhcp ip=%u.%u.%u.%u\n",
           (ip >> 24) & 0xff, (ip >> 16) & 0xff, (ip >> 8) & 0xff, ip & 0xff);
    if (ip != 0x0a000214u) { /* 10.0.2.20 */
        printf("[harness] FAIL: expected 10.0.2.20 from SLIRP dhcpstart\n");
        return 1;
    }

    if (!file_contains("/mnt/etc/resolv.conf", "nameserver 10.0.2.3")) {
        printf("[harness] FAIL: /mnt/etc/resolv.conf missing nameserver 10.0.2.3\n");
        return 1;
    }
    printf("[harness] resolv.conf verified (10.0.2.3)\n");

    struct timespec now;
    if (clock_gettime(CLOCK_REALTIME, &now) < 0) {
        printf("[harness] FAIL: clock_gettime errno=%d\n", errno);
        return 1;
    }
    long long target = __TARGET_UNIX__;
    long long diff = (long long)now.tv_sec - target;
    if (diff < 0) diff = -diff;
    printf("[harness] CLOCK_REALTIME=%lld target=%lld diff=%llds\n",
           (long long)now.tv_sec, target, diff);
    if (diff > 5) {
        printf("[harness] FAIL: SNTP clock drift too large\n");
        return 1;
    }

    /* Test static IPv4 configuration */
    char *static_argv[] = {
        "/mnt/usr/bin/lexnetcfg",
        "static",
        "--ip", "10.0.2.55/24",
        "--gw", "10.0.2.2",
        "--dns", "1.1.1.1",
        "--resolv", "/mnt/etc/resolv2.conf",
        NULL
    };
    rc = run_cmd(static_argv);
    if (rc != 0) {
        printf("[harness] FAIL: lexnetcfg static exited %d\n", rc);
        return 1;
    }
    if (get_ip(s, &ip) < 0 || ip != 0x0a000237u) { /* 10.0.2.55 */
        printf("[harness] FAIL: expected static ip 10.0.2.55 got 0x%08x\n", ip);
        return 1;
    }
    if (!file_contains("/mnt/etc/resolv2.conf", "nameserver 1.1.1.1")) {
        printf("[harness] FAIL: /mnt/etc/resolv2.conf missing nameserver 1.1.1.1\n");
        return 1;
    }
    printf("[harness] static ip=10.0.2.55 and resolv2.conf=1.1.1.1 verified\n");
    (void)ip_to_be;
    close(s);
    printf("NETCFG_DHCP_SNTP_PASS\n");
    return 0;
}
"""


def main() -> int:
    sntp = MiniSntpServer(TARGET_UNIX_SEC)
    sntp.start()
    print(f"[M6] Host SNTP server listening on 127.0.0.1:{sntp.port} (target unix={TARGET_UNIX_SEC})")
    try:
        with tempfile.TemporaryDirectory(prefix="lexm6-netcfg-") as td:
            tmpdir = Path(td)
            iso_root = tmpdir / "iso_root"
            boot_dir = iso_root / "boot"
            rootfs = tmpdir / "rootfs"
            (rootfs / "usr" / "bin").mkdir(parents=True, exist_ok=True)
            (rootfs / "etc").mkdir(parents=True, exist_ok=True)
            boot_dir.mkdir(parents=True, exist_ok=True)

            print("[M6] Building kernel.elf...")
            run_checked(
                ["bash", "scripts/build_and_run_qemu.sh", "--link-only", "--emit-obj"],
                env={"LEXELLC": str(LXLC), "LXL_LIB": str(LXL_LIB), "BUILD_DIR": str(tmpdir / "kbuild")},
                timeout=180,
            )
            shutil.copy2(tmpdir / "kbuild" / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")

            print("[M6] Compiling lexfsd.elf, lexnetcfg, and test harness...")
            run_checked([MUSL_GCC, "-static", "-O2", str(KERNEL_POC / "userspace" / "lexfsd.c"),
                         "-o", str(boot_dir / "lexfsd.elf")])
            run_checked([str(LXLC), str(REPO_ROOT / "lexell" / "cmd" / "lexnetcfg.lxl"),
                         "-L", str(LXL_LIB), "-O", "-o", str(rootfs / "usr" / "bin" / "lexnetcfg")],
                        env={"LXL_LIB": str(LXL_LIB)})
            os.chmod(rootfs / "usr" / "bin" / "lexnetcfg", 0o755)

            harness_src = (
                HARNESS_C
                .replace("__SNTP_PORT__", str(sntp.port))
                .replace("__TARGET_UNIX__", str(TARGET_UNIX_SEC))
            )
            harness_c = tmpdir / "harness.c"
            harness_c.write_text(harness_src)
            run_checked([MUSL_GCC, "-static", "-O2", str(harness_c), "-o", str(boot_dir / "init.elf")])

            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexKernel-M6\n"
                "    protocol: limine\n"
                "    path: boot():/boot/kernel.elf\n"
                "    module_path: boot():/boot/init.elf\n"
                "    module_path: boot():/boot/lexfsd.elf\n"
                "    module_cmdline: lexfsd\n"
            )

            iso_path = tmpdir / "m6.iso"
            build_limine_iso(iso_root, iso_path)

            ext4_img = tmpdir / "m6_ext4.img"
            with open(ext4_img, "wb") as f:
                f.truncate(32 * 1024 * 1024)
            run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexm6",
                         "-d", str(rootfs), str(ext4_img)])

            print("[M6] Booting QEMU/KVM with SLIRP (dhcpstart=10.0.2.20, dns=10.0.2.3)...")
            t0 = time.monotonic()
            cmd = [
                QEMU,
                "-enable-kvm",
                "-cpu", "host",
                "-smp", "2",
                "-m", "512M",
                "-serial", "stdio",
                "-no-reboot",
                "-display", "none",
                "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
                "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
                "-netdev", "user,id=n0,net=10.0.2.0/24,dhcpstart=10.0.2.20,dns=10.0.2.3",
                "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
                "-cdrom", str(iso_path),
            ]
            res = subprocess.run(
                cmd,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=60,
                check=False,
            )
            elapsed = time.monotonic() - t0
            log = res.stdout.replace("\r", "")
            if res.stderr.strip():
                log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

            print(f"[M6] QEMU exited rc={res.returncode} in {elapsed:.2f}s (sntp_hits={sntp.hits})")
            for ln in log.splitlines():
                if any(k in ln for k in ("[harness]", "[lexnetcfg]", "NETCFG_", "telemetry:", "virtio-net")):
                    print("  " + ln)

            if "NETCFG_DHCP_SNTP_PASS" not in log:
                raise RuntimeError(f"M6 gate failed (missing NETCFG_DHCP_SNTP_PASS):\n{log}")
            if sntp.hits < 1:
                raise RuntimeError(f"M6 gate failed: host SNTP server received 0 hits\n{log}")

            tel_m = re.search(
                r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
                log,
                re.MULTILINE,
            )
            if not tel_m:
                raise RuntimeError(f"M6 gate failed: missing telemetry line\n{log}")
            live_pages = int(tel_m.group(5))
            if live_pages != 58:
                raise RuntimeError(f"M6 gate failed: expected live_pages == 58 (virtio-net baseline), got {live_pages}\n{log}")

            fsck = run_checked(["e2fsck", "-fn", str(ext4_img)])
            print(f"[M6] e2fsck -fn: exit 0 ({fsck.stdout.strip().splitlines()[-1] if fsck.stdout.strip() else 'clean'})")
            print(f"[M6] PASS (live_pages={live_pages}, sntp_hits={sntp.hits}, {elapsed:.2f}s)")
            return 0
    finally:
        sntp.stop()


if __name__ == "__main__":
    raise SystemExit(main())
