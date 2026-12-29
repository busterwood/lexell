#!/usr/bin/env python3
"""Clear LexWire on a node whose cluster node list could not be published (lwClearFrom).

One guest that seals nothing does what lexplex does: publishes a VIP and a service, says
that there are other nodes, and later names them. This test sends LexWire connection
requests from an address that is no node's and looks which of them are answered:

    before anything is said      answered (a single node, or lexplex not yet started)
    other nodes, but no list     not answered
    the sender named as a node   answered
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
import time

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
from test_lexnet_mesh import IP1, MAC1, STRANGER, STRANGER_MAC, ipsum  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <net/if.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <unistd.h>

#define SET_VIP 1473
#define N1 0x0a2a000bu          /* this node */
#define STRANGER 0x0a2a0063u
#define VIP 0x64400001u
struct vip { uint32_t vip_ip; uint16_t vip_port, flags; uint32_t target_ip; uint16_t target_port; uint8_t qos, enclave;
             uint32_t service_id, generation; uint16_t weight, owner_team; uint32_t rsv; uint64_t teams; };
static void die(const char *w) { printf("DIE %s errno=%d\n", w, errno); exit(1); }
static void setip(uint32_t ip) {
    struct ifreq r;
    memset(&r, 0, sizeof r);
    strcpy(r.ifr_name, "eth0");
    struct sockaddr_in *a = (void *)&r.ifr_addr;
    a->sin_family = AF_INET;
    a->sin_addr.s_addr = htonl(ip);
    int s = socket(AF_INET, SOCK_DGRAM, 0);
    if (ioctl(s, 0x8916, &r)) die("address");
    a->sin_addr.s_addr = htonl(0xffffff00);
    ioctl(s, 0x891c, &r);
    close(s);
}
/* a table of external addresses with no ranges: the nodes, as lexplex names them */
static void name_nodes(void) {
    static unsigned char h[397312];
    uint32_t n = 2, a = N1, b = STRANGER;
    memcpy(h, &n, 4);
    memcpy(h + 64, &a, 4);
    memcpy(h + 68, &b, 4);
    if (syscall(SET_VIP, h, 0L, 0L, 1L << 8)) die("nodes");
    while (syscall(SET_VIP, 0L, 0L, 0L, 4L << 8)) {
        if (errno != EAGAIN) die("nodes");
        usleep(1000);
    }
}
/* the test sends while this waits */
static void phase(const char *what) { printf("PHASE %s\n", what); usleep(1200000); }

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    setip(N1);
    struct vip v = { VIP, 8080, 0, N1, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 };
    if (syscall(SET_VIP, &v, 1L, 0L, 0L)) die("vip");
    pid_t p = fork();
    if (!p) {
        unsigned char x[38] = { 0 };
        uint32_t svc = 11, gen = 1, vip = VIP;
        uint16_t tasks = 64, wire = 30007;
        memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4); memcpy(x + 8, &vip, 4);
        memcpy(x + 12, &wire, 2); memcpy(x + 28, &tasks, 2);
        if (syscall(1474, 0x53564358ffffffffULL, x, 38, 0, 0)) die("service");
        int l = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(8080) };
        if (bind(l, (void *)&a, sizeof a) || listen(l, 64)) die("listen");
        for (;;) accept(l, NULL, NULL);
    }
    usleep(300000);
    phase("unsaid");
    /* what lexplex says first when it has peers */
    if (syscall(SET_VIP, 0L, 1L, 0L, 6L << 8)) printf("SETUP say: errno %d\n", errno);
    phase("unnamed");
    name_nodes();
    phase("named");
    printf("PROBE_DONE\n");
    return 0;
}
"""

PHASES = {"unsaid": True, "unnamed": False, "named": True}      # is the request answered?


def stranger_syn(port: int) -> bytes:
    """A connection to the VIP's service from a sender that says it is the system (slot 0)."""
    h = struct.pack("!HHIIBBHHH", port, 30007, 1, 0, 0x50, 0x02, 65535, 0, 0)
    c = ipsum(STRANGER + IP1 + struct.pack("!BBH", 0, 6, 20) + h)
    data = struct.pack("!HBBHHII", 0x4C58, 1, 0, 0, 0, 11, 1) + h[:16] + struct.pack("!H", c) + h[18:]
    l4 = struct.pack("!HHHH", 9445, 9445, 8 + len(data), 0) + data
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(l4), 7, 0x4000, 64, 17, 0, STRANGER, IP1)
    return MAC1 + STRANGER_MAC + b"\x08\x00" + ip[:10] + struct.pack("!H", ipsum(ip)) + ip[12:] + l4


def answered_port(f: bytes) -> int | None:
    """The port of ours that a frame from the guest is LexWire for, if it is."""
    if len(f) < 42 + 16 + 20 or f[12:14] != b"\x08\x00" or f[23] != 17 or f[30:34] != STRANGER:
        return None
    l4 = f[14 + (f[14] & 15) * 4:]
    if struct.unpack("!HH", l4[:4]) != (9445, 9445) or l4[8:10] != b"\x4c\x58":
        return None
    return struct.unpack("!H", l4[8 + 16 + 2:8 + 16 + 4])[0]


def main() -> int:
    if not os.path.exists("/dev/kvm"):
        print("SKIP test_lexnet_named_only: no /dev/kvm")
        return 0
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-named-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXNET_KBUILD"]) if "LEXNET_KBUILD" in os.environ else None
        if kbuild is None:
            import test_languages as tlang
            kbuild = tlang.build_kernel_and_lexfsd(tmp)
        boot = tmp / "iso_root" / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        (tmp / "probe.c").write_text(PROBE_C)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", str(tmp / "probe.c"),
                         "-o", str(boot / "probe.elf")])
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(tmp / "iso_root", iso)

        net = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        net.bind(str(tmp / "host"))
        net.settimeout(0.05)
        serial = tmp / "serial.log"
        out = serial.open("wb")
        qemu = subprocess.Popen(
            [e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M", "-serial", "stdio", "-no-reboot",
             "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-netdev",
             f"dgram,id=n,local.type=unix,local.path={tmp}/guest,remote.type=unix,remote.path={tmp}/host",
             "-device", "virtio-net-pci,netdev=n,disable-legacy=on,mac=52:54:00:42:00:11", "-cdrom", str(iso)],
            stdin=subprocess.DEVNULL, stdout=out, stderr=out)
        ports: dict[str, list[int]] = {}
        answered: set[int] = set()
        try:
            end = time.monotonic() + 60
            last_sent = 0.0
            while time.monotonic() < end and qemu.poll() is None:
                said = [l.split()[1] for l in serial.read_text(errors="replace").splitlines() if l.startswith("PHASE ")]
                if said and said[-1] not in ports:
                    name = said[-1]
                    ports[name] = [40000 + 100 * len(ports) + i for i in range(5)]
                    time.sleep(0.1)
                    for port in ports[name]:
                        net.sendto(stranger_syn(port), str(tmp / "guest"))
                        time.sleep(0.02)
                try:
                    got = answered_port(net.recv(4096))
                    if got is not None:
                        answered.add(got)
                except TimeoutError:
                    pass
        finally:
            qemu.kill()
            qemu.wait()
            out.close()
        log = serial.read_text(errors="replace").replace("\r", "")
        bad = [l for l in log.splitlines() if l.startswith(("SETUP ", "DIE "))]
        for name, want in PHASES.items():
            n = sum(1 for p in ports.get(name, []) if p in answered)
            ok = name in ports and (n > 0 if want else n == 0)
            print(f"  CASE {name:8} answered {n} of 5, want {'some' if want else 'none':4} {'ok' if ok else 'MISMATCH'}")
            if not ok:
                bad.append(name)
        if "PROBE_DONE" not in log or bad:
            raise RuntimeError(f"{bad}\n{log[-3000:]}")
    print("PASS test_lexnet_named_only")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
