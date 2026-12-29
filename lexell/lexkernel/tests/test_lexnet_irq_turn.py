#!/usr/bin/env python3
"""A thread on the card's core runs although frames arrive faster than the kernel handles them.

Without the 30 us turn (sched.lxl holdIrqs) the next card interrupt is pending at every
return to the thread, which then runs nothing for as long as the frames come. Here the host
sends datagrams without pause to a socket of core 0 that a thread on core 1 reads, while the
main thread, on core 0, counts. With the turn it keeps a good part of its speed; without it,
it gets about a thousandth: the limit, a hundredth, is far from both.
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
import time

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
from test_lexnet_mesh import IP1, IP2, MAC1, MAC2, ipsum  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <net/if.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include <x86intrin.h>

static void die(const char *w) { printf("DIE %s\n", w); exit(1); }
static unsigned cpu(void) { unsigned c = 0; syscall(SYS_getcpu, &c, NULL, NULL); return c; }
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
static uint64_t ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000 + (uint64_t)t.tv_nsec / 1000000;
}
static int sock;
static volatile long got;
static volatile unsigned reader_cpu = 99;
static void *reader(void *p) {
    char b[64];
    reader_cpu = cpu();
    for (;;) if (recv(sock, b, sizeof b, 0) > 0) got++;
    return p;
}
/* loop passes in n ticks of the TSC, with no system call in between */
static uint64_t count(uint64_t n) {
    uint64_t passes = 0, end = __rdtsc() + n;
    while (__rdtsc() < end) passes++;
    return passes;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    setip(0x0a2a000bu);
    sock = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(7000) };
    if (bind(sock, (void *)&a, sizeof a)) die("bind");
    pthread_t t;
    pthread_create(&t, NULL, reader, NULL);
    usleep(100000);
    if (cpu() != 0 || reader_cpu == 0) { printf("SETUP counter on core %u, reader on core %u\n", cpu(), reader_cpu); return 1; }
    uint64_t c0 = __rdtsc(), m0 = ms();
    while (ms() < m0 + 100) { }
    uint64_t per_ms = (__rdtsc() - c0) / (ms() - m0);
    uint64_t quiet = count(per_ms * 200);
    printf("PHASE flood\n");
    while (got < 1000) usleep(1000);            /* the frames are arriving */
    long before = got;
    uint64_t s0 = __rdtsc();
    uint64_t busy = count(per_ms * 200);
    uint64_t took = (__rdtsc() - s0) / per_ms;
    printf("RESULT quiet=%llu flood=%llu window_ms=%llu read=%ld\n", (unsigned long long)quiet,
           (unsigned long long)busy, (unsigned long long)took, got - before);
    printf("PROBE_DONE\n");
    return 0;
}
"""


def datagram(n: int) -> bytes:
    payload = b"x" * 18
    l4 = struct.pack("!HHHH", 40000 + n % 64, 7000, 8 + len(payload), 0) + payload
    ip = struct.pack("!BBHHHBBH4s4s", 0x45, 0, 20 + len(l4), n & 0xffff, 0x4000, 64, 17, 0, IP2, IP1)
    return MAC1 + MAC2 + b"\x08\x00" + ip[:10] + struct.pack("!H", ipsum(ip)) + ip[12:] + l4


def main() -> int:
    if not os.path.exists("/dev/kvm"):
        print("SKIP test_lexnet_irq_turn: no /dev/kvm")
        return 0
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-turn-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXNET_KBUILD"]) if "LEXNET_KBUILD" in os.environ else None
        if kbuild is None:
            import test_languages as tlang
            kbuild = tlang.build_kernel_and_lexfsd(tmp)
        boot = tmp / "iso_root" / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        (tmp / "probe.c").write_text(PROBE_C)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                         str(tmp / "probe.c"), "-o", str(boot / "probe.elf")])
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(tmp / "iso_root", iso)

        net = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        net.bind(str(tmp / "host"))
        net.setblocking(False)
        serial = tmp / "serial.log"
        out = serial.open("wb")
        qemu = subprocess.Popen(
            [e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M", "-serial", "stdio", "-no-reboot",
             "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-netdev",
             f"dgram,id=n,local.type=unix,local.path={tmp}/guest,remote.type=unix,remote.path={tmp}/host",
             "-device", "virtio-net-pci,netdev=n,disable-legacy=on,mac=52:54:00:42:00:11", "-cdrom", str(iso)],
            stdin=subprocess.DEVNULL, stdout=out, stderr=out)
        frames = [datagram(n) for n in range(256)]
        sent = 0
        try:
            end = time.monotonic() + 60
            flooding = False
            while time.monotonic() < end and qemu.poll() is None:
                if not flooding:
                    time.sleep(0.05)
                    log = serial.read_text(errors="replace")
                    flooding = "PHASE flood" in log
                    continue
                # until the guest has its answer; the queue to it stays full
                stop = time.monotonic() + 0.1
                while time.monotonic() < stop:
                    for f in frames:
                        try:
                            net.sendto(f, str(tmp / "guest"))
                            sent += 1
                        except (BlockingIOError, ConnectionRefusedError, FileNotFoundError):
                            pass
                if "PROBE_DONE" in serial.read_text(errors="replace"):
                    break
        finally:
            qemu.kill()
            qemu.wait()
            out.close()
        log = serial.read_text(errors="replace").replace("\r", "")
        m = re.search(r"RESULT quiet=(\d+) flood=(\d+) window_ms=(\d+) read=(\d+)", log)
        if not m or "PROBE_DONE" not in log:
            raise RuntimeError(f"no result after {sent} frames\n{log[-3000:]}")
        quiet, busy, window, read = (int(v) for v in m.groups())
        share = busy / max(quiet, 1)
        print(f"  CASE thread beside a flood: {share:.1%} of its speed, window {window} ms (200 asked), "
              f"{read} datagrams read, {sent} sent")
        if share < 0.01:
            raise RuntimeError(f"the thread on the card's core was starved\n{log[-2000:]}")
    print("PASS test_lexnet_irq_turn")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
