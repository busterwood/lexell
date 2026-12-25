#!/usr/bin/env python3
"""Live KVM probe: established TCP connections that a rule change forbids are closed, and a
service's datagram socket takes from outside only an answer.

One guest, four cores. Connections are made while they are allowed, then the VIP table, its
policy rows or the table of external addresses is replaced:

    loopback VIP, caller no longer in the policy row     ECONNRESET on both ends, also
                                                         with the ends on different cores,
                                                         and with more sockets than one step
    loopback VIP, another caller, and the system         untouched
    VIP route replaced (new generation) or gone          untouched
    outbound to an outside address now refused           ECONNRESET, the host sees the end
    outbound of a service without rules                  untouched
    inbound from outside to a port now closed to it      ECONNRESET
    inbound from outside to a socket of the system       untouched

    datagram from outside that nobody asked for          not given to a service,
                                                         given to the system
    answer from where the service has sent to            given to the service
Both without a table of external addresses and with one.
"""

from __future__ import annotations

import os
from pathlib import Path
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
from test_lexnet_policy import syscall_nr  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>

#define MANY 80             /* with their accepted ends, more than two steps */
#define ALIVE 0
#define ENDED 1000          /* end of file, not a reset */

struct vip { uint32_t vip_ip; uint16_t vip_port, flags; uint32_t target_ip; uint16_t target_port; uint8_t qos, enclave;
             uint32_t service_id, generation; uint16_t weight, owner_team; uint32_t rsv; uint64_t teams; };
static int bad;
static void die(const char *w) { printf("DIE %s errno=%d\n", w, errno); exit(1); }
static void report(const char *name, int want, int got) {
    printf("CASE %-34s want=%-4d got=%-4d %s\n", name, want, got, want == got ? "ok" : "MISMATCH");
    if (want != got) bad++;
}
static void pin(int cpu) {
    cpu_set_t s;
    CPU_ZERO(&s); CPU_SET(cpu, &s);
    if (sched_setaffinity(0, sizeof s, &s)) die("affinity");
    sched_yield();
}
/* port: the one a fenced service may listen on */
static void become(uint32_t svc, uint16_t team, uint16_t slot, uint16_t port) {
    unsigned char x[38] = {0};
    uint32_t gen = 1, uid = 22000 + svc;
    uint16_t tasks = 64, iso = 7;
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4);
    memcpy(x + 12, &port, 2);
    memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2);
    memcpy(x + 34, &team, 2); memcpy(x + 36, &slot, 2);
    if (syscall(@SET_SVC@, 0x53564358ffffffffULL, x, 38, 0, 0)) die("service");
    syscall(@DROP_CAPS@, ~0UL);
}
static int tcp(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct timeval t = { 3, 0 };
    if (fd < 0 || setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t)) die("socket");
    return fd;
}
static int dial(const char *ip, int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    int fd = tcp();
    inet_pton(AF_INET, ip, &a.sin_addr);
    if (connect(fd, (void *)&a, sizeof a)) die(ip);
    return fd;
}
static int listener(int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    int fd = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    if (bind(fd, (void *)&a, sizeof a) || listen(fd, 256)) die("listen");
    return fd;
}
static int take(int l) {
    int fd = accept(l, NULL, NULL);
    struct timeval t = { 3, 0 };
    if (fd < 0 || setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t)) die("accept");
    return fd;
}
/* what a read says: bytes, the end, or the error */
static int hear(int fd) {
    char b[16];
    int r = recv(fd, b, sizeof b, 0);
    return r > 0 ? ALIVE : r == 0 ? ENDED : errno;
}
static void say(int fd) { if (send(fd, "x", 1, MSG_NOSIGNAL) != 1) die("send"); }

/* ---- the tables --------------------------------------------------------- */

static int publish(const void *p, long n, const void *rows, long flags) {
    for (int i = 0; i < 1000000; i++) {
        if (!syscall(@SET_VIP@, p, n, rows, flags)) return 0;
        if (errno != EAGAIN) die("publish");
        sched_yield();
    }
    die("publish");
    return 0;
}
/* 100.64.0.11:8080 is service 11 on 127.0.0.1:30007, with a policy row for these slots */
static void vips(int n, uint32_t generation, uint32_t slots) {
    struct vip v = { 0x6440000b, 8080, 1, 0x7f000001, 30007, 1, 0, 11, generation, 1000, 1, 0, 0x4 };
    unsigned char row[256] = {0};
    row[0] = 1;                                       /* the system */
    for (int s = 8; s < 24; s++) if (slots & (1u << s)) row[s >> 3] |= (unsigned char)(1u << (s & 7));
    publish(&v, n, row, 0);
}
/* The outside host 10.0.2.2 has class 1030. Slot 10 may reach it on @HOSTPORT@ if `ten`;
 * slot 12 has no rules. No port is open to the outside. */
static unsigned char head[397312];
static void rules(int ten) {
    struct { uint32_t start; uint16_t cls, pad; } r[2] = { { 0x0a000202, 1030, 0 }, { 0x0a000203, 1024, 0 } };
    uint32_t one = 1, me = 0x0a00020f;
    uint16_t v[3] = { @HOSTPORT@, @HOSTPORT@, 0 };
    memset(head, 0, sizeof head);
    memcpy(head, &one, 4); memcpy(head + 64, &me, 4);
    unsigned char *rule = head + 4096 + 10 * 128;
    rule[0] = ten ? 6 : 255;
    if (ten) memcpy(rule + 2, v, 6);
    head[266240] = 1 << 6;
    publish(head, 0, NULL, 1L << 8);
    publish(r, 2, NULL, 2L << 8);
    publish(NULL, 0, NULL, 4L << 8);
}

/* ---- clients ------------------------------------------------------------ */

struct client { pid_t pid; int go[2], ready[2]; };
static char tag = 'x';       /* what the next client's connections greet with */

/* A process that dials `ip:port` and reports what it hears after it is told to look.
 * slot 0: of the system. */
static struct client start(const char *name, int cpu, uint16_t slot, const char *ip, int port, int want, int count) {
    struct client c;
    if (pipe(c.go) || pipe(c.ready)) die("pipe");
    c.pid = fork();
    if (c.pid < 0) die("fork");
    if (!c.pid) {
        int fds[MANY];
        char b = 0;
        bad = 0;
        pin(cpu);
        if (slot) become(500 + slot, 2, slot, 0);
        for (int i = 0; i < count; i++) {
            fds[i] = dial(ip, port);
            if (send(fds[i], &tag, 1, MSG_NOSIGNAL) != 1) die("greet");
        }
        if (write(c.ready[1], &b, 1) != 1 || read(c.go[0], &b, 1) != 1) die("pipe");
        int got = want;
        for (int i = 0; i < count; i++) {
            int h = hear(fds[i]);
            if (h != want) got = h;
        }
        report(name, want, got);
        if (want == ECONNRESET) {
            char w[64];
            snprintf(w, sizeof w, "%s-send", name);
            report(w, ECONNRESET, send(fds[0], "x", 1, MSG_NOSIGNAL) < 0 ? errno : ALIVE);
        }
        _exit(bad);
    }
    close(c.go[0]);
    close(c.ready[1]);
    return c;
}
static void arrived(struct client *c) { char b; if (read(c->ready[0], &b, 1) != 1) die("client"); }
static void look(struct client *c) {
    char b = 0;
    int st = 0;
    if (write(c->go[1], &b, 1) != 1 || waitpid(c->pid, &st, 0) != c->pid) die("client");
    if (!WIFEXITED(st)) die("client died");
    close(c->go[1]);
    close(c->ready[0]);
    bad += WEXITSTATUS(st);
}

/* ---- the cases ---------------------------------------------------------- */

static int udp(int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0 || bind(fd, (void *)&a, sizeof a)) die("udp");
    return fd;
}
/* 0 if a datagram comes within `ms`, else the error */
static int datagram(int fd, int ms) {
    struct timeval t = { ms / 1000, ms % 1000 * 1000 };
    char b[16];
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t)) die("udp");
    return recv(fd, b, sizeof b, 0) > 0 ? 0 : errno;
}

/* The host sends to the service's port and to the system's when the phase says so, and
 * answers what comes to @UDPPORT@. */
static void unsolicited(int round, const char *stranger, const char *system_name, const char *answer) {
    int sys = udp(8006), go[2], ready[2];
    if (pipe(go) || pipe(ready)) die("pipe");
    pid_t p = fork();
    if (!p) {
        char b = 0;
        bad = 0;
        pin(1);
        become(514, 2, 14, 8005);
        int fd = udp(8005);
        if (write(ready[1], &b, 1) != 1 || read(go[0], &b, 1) != 1) die("pipe");
        report(stranger, EAGAIN, datagram(fd, 500));
        struct sockaddr_in host = { .sin_family = AF_INET, .sin_port = htons(@UDPPORT@) };
        inet_pton(AF_INET, "10.0.2.2", &host.sin_addr);
        if (sendto(fd, "q", 1, 0, (void *)&host, sizeof host) != 1) die("sendto");
        report(answer, 0, datagram(fd, 3000));
        _exit(bad);
    }
    char b = 0;
    if (read(ready[0], &b, 1) != 1) die("tenant datagram socket");
    printf("PHASE udp-stranger-%d\n", round);
    report(system_name, 0, datagram(sys, 3000));
    if (write(go[1], &b, 1) != 1) die("pipe");
    int st = 0;
    if (waitpid(p, &st, 0) != p || !WIFEXITED(st)) die("tenant");
    bad += WEXITSTATUS(st);
    close(sys); close(go[0]); close(go[1]); close(ready[0]); close(ready[1]);
}

static void inbound(void) {
    int sys = listener(8002), go[2], ready[2];
    if (pipe(go) || pipe(ready)) die("pipe");
    pid_t p = fork();
    if (!p) {
        char b = 0;
        bad = 0;
        pin(2);
        become(513, 2, 13, 8001);
        int l = listener(8001);
        if (write(ready[1], &b, 1) != 1) die("pipe");
        int fd = take(l);
        say(fd);
        if (write(ready[1], &b, 1) != 1 || read(go[0], &b, 1) != 1) die("pipe");
        report("inbound-port-now-closed", ECONNRESET, hear(fd));
        _exit(bad);
    }
    char b = 0;
    if (read(ready[0], &b, 1) != 1) die("tenant listener");
    printf("PHASE inbound\n");
    int s = take(sys);
    say(s);
    if (read(ready[0], &b, 1) != 1) die("tenant accept");
    rules(1);                                        /* the first table of addresses */
    if (write(go[1], &b, 1) != 1) die("pipe");
    int st = 0;
    if (waitpid(p, &st, 0) != p || !WIFEXITED(st)) die("tenant");
    bad += WEXITSTATUS(st);
    printf("PHASE inbound-system\n");                 /* the host sends a byte */
    report("inbound-system-socket", ALIVE, hear(s));
}

static void outbound(void) {
    struct client ten = start("outbound-now-refused", 2, 10, "10.0.2.2", @HOSTPORT@, ECONNRESET, 1);
    struct client twelve = start("outbound-without-rules", 1, 12, "10.0.2.2", @HOSTPORT@, ALIVE, 1);
    arrived(&ten); arrived(&twelve);
    rules(0);
    printf("PHASE outbound\n");                       /* the host answers those still there */
    look(&ten);
    look(&twelve);
}

static void loopback(void) {
    int l = listener(30007), conns[2 * MANY], n = 0;
    uint32_t both = (1u << 10) | (1u << 11);
    vips(1, 1, both);
    static const uint16_t slot[5] = { 10, 10, 10, 11, 0 };
    static const int cpu[5] = { 0, 2, 0, 1, 3 }, counts[5] = { 1, 1, MANY, 1, 1 };
    static const int want[5] = { ECONNRESET, ECONNRESET, ECONNRESET, ALIVE, ALIVE };
    static const char *names[5] = { "vip-refused-same-core", "vip-refused-other-core", "vip-refused-many",
                                    "vip-other-caller", "vip-system-caller" };
    static const char *peers[5] = { "peer-of-same-core", "peer-of-other-core", "peers-of-many",
                                    "peer-of-other-caller", "peer-of-system-caller" };
    struct client c[5];
    char group[2 * MANY];
    for (int k = 0; k < 5; k++) {
        tag = (char)('0' + k);
        c[k] = start(names[k], cpu[k], slot[k], "100.64.0.11", 8080, want[k], counts[k]);
    }
    for (int k = 0; k < 5; k++)
        for (int i = 0; i < counts[k]; i++) {      /* in whatever order they arrive */
            conns[n] = take(l);
            if (recv(conns[n], &group[n], 1, 0) != 1) die("greeting");
            n++;
        }
    for (int k = 0; k < 5; k++) arrived(&c[k]);
    tag = 'x';
    vips(1, 1, 1u << 11);                             /* slot 10 is no longer named */
    for (int k = 0; k < 3; k++) {
        int got = ECONNRESET, seen = 0;
        for (int i = 0; i < n; i++) {
            if (group[i] != '0' + k) continue;
            int h = hear(conns[i]);
            if (h != ECONNRESET) got = h;
            seen++;
        }
        report(peers[k], ECONNRESET, seen == counts[k] ? got : -1);
    }
    for (int i = 0; i < n; i++) if (group[i] >= '3') say(conns[i]);
    for (int k = 0; k < 5; k++) look(&c[k]);
    for (int i = 0; i < n; i++) close(conns[i]);

    /* What is merely gone or new is not forbidden. */
    struct client gen = start("vip-new-generation", 1, 11, "100.64.0.11", 8080, ALIVE, 1);
    int a = take(l);
    if (hear(a) != ALIVE) die("greeting");
    arrived(&gen);
    vips(1, 2, 1u << 11);
    usleep(300000);
    say(a);
    look(&gen);
    vips(1, 2, both);
    struct client gone = start("vip-route-gone", 1, 11, "100.64.0.11", 8080, ALIVE, 1);
    int b = take(l);
    if (hear(b) != ALIVE) die("greeting");
    arrived(&gone);
    vips(0, 2, both);
    usleep(300000);
    say(b);
    look(&gone);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    pin(0);
    unsolicited(1, "udp-stranger", "udp-stranger-system", "udp-answer");
    inbound();
    outbound();
    loopback();
    unsolicited(2, "udp-zoned-stranger", "udp-zoned-stranger-system", "udp-zoned-answer");
    printf("PROBE_DONE mismatches=%d\n", bad);
    return 0;
}
"""


def bound(kind: int = socket.SOCK_STREAM) -> socket.socket:
    """A socket on a port above 40000: the guest's tenants may not talk to a port in the
    range of the nodes' wire ports (30000..39999), as a peer's either."""
    while True:
        s = socket.socket(socket.AF_INET, kind)
        try:
            s.bind(("127.0.0.1", 40000 + int.from_bytes(os.urandom(2), "big") % 20000))
            return s
        except OSError:
            s.close()


def free_port(kind: int = socket.SOCK_STREAM) -> int:
    with bound(kind) as s:
        return s.getsockname()[1]


def connect(port: int) -> socket.socket:
    s = bound()
    s.settimeout(5)
    s.connect(("127.0.0.1", port))
    return s


def over(c: socket.socket) -> bool:
    """Has the other side ended the connection? Reads what it said before."""
    try:
        while select.select([c], [], [], 0)[0]:
            if not c.recv(64):
                return True
    except OSError:
        return True
    return False


def main() -> int:
    if not os.path.exists("/dev/kvm"):
        print("SKIP test_lexnet_recheck: no /dev/kvm")
        return 0
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-recheck-") as td:
        tmp = Path(td)
        if "LEXNET_KBUILD" in os.environ:
            kbuild = Path(os.environ["LEXNET_KBUILD"])
        else:
            import test_languages as tlang
            kbuild = tlang.build_kernel_and_lexfsd(tmp)
        boot = tmp / "iso_root" / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")

        server = bound()
        server.listen(8)
        host_port = server.getsockname()[1]
        in_tenant, in_system = free_port(), free_port()
        answerer = bound(socket.SOCK_DGRAM)
        stranger = bound(socket.SOCK_DGRAM)
        udp_tenant, udp_system = free_port(socket.SOCK_DGRAM), free_port(socket.SOCK_DGRAM)
        src = PROBE_C.replace("@HOSTPORT@", str(host_port)).replace("@UDPPORT@", str(answerer.getsockname()[1]))
        for tag, name in (("DROP_CAPS", "SYS_LEXELL_DROP_CAPS"), ("SET_VIP", "SYS_LEXELL_SET_VIP_TABLE"),
                          ("SET_SVC", "SYS_LEXELL_SET_SERVICE_CTX")):
            src = src.replace(f"@{tag}@", syscall_nr(name))
        (tmp / "probe.c").write_text(src)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", str(tmp / "probe.c"),
                         "-o", str(boot / "probe.elf")])
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(tmp / "iso_root", iso)

        serial = tmp / "serial.log"
        out = serial.open("wb")
        qemu = subprocess.Popen(
            [e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "4", "-m", "512M", "-serial", "stdio", "-no-reboot",
             "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04", "-netdev",
             f"user,id=n0,hostfwd=tcp:127.0.0.1:{in_tenant}-:8001,hostfwd=tcp:127.0.0.1:{in_system}-:8002,"
             f"hostfwd=udp:127.0.0.1:{udp_tenant}-:8005,hostfwd=udp:127.0.0.1:{udp_system}-:8006",
             "-device", "virtio-net-pci,netdev=n0,disable-legacy=on", "-cdrom", str(iso)],
            stdin=subprocess.DEVNULL, stdout=out, stderr=out)
        inbound: list[socket.socket] = []
        outbound: list[socket.socket] = []
        ended = -1
        seen: set[str] = set()
        try:
            end = time.monotonic() + 80
            while time.monotonic() < end and qemu.poll() is None:
                log = serial.read_text(errors="replace").replace("\r", "")
                if "PHASE inbound\n" in log and "inbound" not in seen:
                    seen.add("inbound")
                    inbound = [connect(p) for p in (in_tenant, in_system)]
                if "PHASE inbound-system\n" in log and "inbound-system" not in seen:
                    seen.add("inbound-system")
                    inbound[1].sendall(b"x")
                if "PHASE outbound\n" in log and "outbound" not in seen:
                    seen.add("outbound")
                    time.sleep(0.5)     # the refused one has been reset by now
                    open_ones = [c for c in outbound if not over(c)]
                    ended = len(outbound) - len(open_ones)
                    for c in open_ones:
                        c.sendall(b"x")
                for phase in ("udp-stranger-1", "udp-stranger-2"):
                    if f"PHASE {phase}\n" in log and phase not in seen:
                        seen.add(phase)
                        for port in (udp_tenant, udp_system):
                            stranger.sendto(b"x", ("127.0.0.1", port))
                ready = select.select([server, answerer], [], [], 0.05)[0]
                if server in ready:
                    outbound.append(server.accept()[0])
                if answerer in ready:
                    answerer.sendto(b"a", answerer.recvfrom(64)[1])
                if "PROBE_DONE" in log:
                    break
        finally:
            qemu.kill()
            qemu.wait()
            out.close()
            for c in [server, answerer, stranger, *inbound, *outbound]:
                c.close()
        log = serial.read_text(errors="replace").replace("\r", "")
        for line in log.splitlines():
            if line.startswith(("CASE ", "DIE ", "PROBE_DONE")):
                print("  " + line)
        if "PROBE_DONE mismatches=0" not in log:
            raise RuntimeError(f"connections\n{log[-3000:]}")
        print(f"  CASE host-sees-the-end                ended {ended} of {len(outbound)} outbound, want 1 of 2")
        if ended != 1 or len(outbound) != 2:
            raise RuntimeError("the host did not see exactly the refused connection end")
    print("PASS test_lexnet_recheck")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
