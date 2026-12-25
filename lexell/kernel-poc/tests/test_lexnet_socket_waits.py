#!/usr/bin/env python3
"""Blocking socket calls: SO_SNDTIMEO and SO_RCVTIMEO, and SIGPIPE with EPIPE.

One guest process runs every case on the core it starts on, then again from a thread on
another core, whose calls are sent to the sockets' core. A call the kernel does not end by
itself is interrupted after a while and reported as EINTR.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <time.h>
#include <unistd.h>

static int bad;
static const char *side = "here";
static void report(const char *what, int want, int got) {
    char name[80];
    snprintf(name, sizeof name, "%s-%s", side, what);
    printf("CASE %-40s want=%-4d got=%-4d %s\n", name, want, got, want == got ? "ok" : "MISMATCH");
    if (want != got) __atomic_add_fetch(&bad, 1, __ATOMIC_RELAXED);
}

static int cpu(void) { unsigned c = 0; syscall(SYS_getcpu, &c, NULL, NULL); return (int)c; }
static long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000;
}

static void on_usr1(int s) { (void)s; }

struct dog { pthread_t who, t; volatile int done; };
static void *dog_run(void *a) {
    struct dog *d = a;
    for (int i = 0; i < 150 && !d->done; i++) usleep(10000);
    while (!d->done) { pthread_kill(d->who, SIGUSR1); usleep(100000); }
    return NULL;
}
static void dog_start(struct dog *d) {
    d->who = pthread_self(); d->done = 0;
    if (pthread_create(&d->t, NULL, dog_run, d)) printf("SETUP watchdog\n");
}
static void dog_stop(struct dog *d) { d->done = 1; pthread_join(d->t, NULL); }

#define WAIT_US 300000
/* `expr` must fail with `want` once the socket's time is up, not before */
#define TIMED_IN(what, want, expr, lo, hi) do { \
    struct dog d_; dog_start(&d_); \
    long t0_ = now_ms(); errno = 0; \
    long r_ = (expr); \
    int e_ = r_ < 0 ? errno : 0; \
    long dt_ = now_ms() - t0_; \
    dog_stop(&d_); \
    printf("INFO %s-%s took %ld ms\n", side, what, dt_); \
    report(what, want, e_); \
    report(what "-in-time", 1, dt_ >= (lo) && dt_ < (hi)); \
} while (0)
#define TIMED(what, want, expr) TIMED_IN(what, want, expr, 290, 1200)

static void set_time(int fd, int opt, long usec) {
    struct timeval tv = { usec / 1000000, usec % 1000000 };
    if (setsockopt(fd, SOL_SOCKET, opt, &tv, sizeof tv)) report("setsockopt", 0, errno);
}
static long get_time(int fd, int opt) {
    struct timeval tv = { -1, -1 };
    socklen_t l = sizeof tv;
    if (getsockopt(fd, SOL_SOCKET, opt, &tv, &l)) return -errno;
    return l == sizeof tv ? tv.tv_sec * 1000000L + tv.tv_usec : -999;
}

static int next_port = 20000;
static struct sockaddr_in lo_addr(int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
    return a;
}
static int listener(int *port) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    *port = next_port++;
    struct sockaddr_in a = lo_addr(*port);
    if (bind(s, (void *)&a, sizeof a) || listen(s, 8)) printf("SETUP listen errno=%d\n", errno);
    return s;
}
static void tcp_pair(int p[2]) {
    int port, l = listener(&port);
    struct sockaddr_in a = lo_addr(port);
    p[0] = socket(AF_INET, SOCK_STREAM, 0);
    if (connect(p[0], (void *)&a, sizeof a)) printf("SETUP connect errno=%d\n", errno);
    p[1] = accept(l, NULL, NULL);
    if (p[1] < 0) printf("SETUP accept errno=%d\n", errno);
    close(l);
}
static char big[1 << 20];
/* until nothing more goes in, also after the peer has taken what it has room for */
static void fill(int fd) {
    for (int quiet = 0; quiet < 3; ) {
        ssize_t n, got = 0;
        while ((n = send(fd, big, sizeof big, MSG_DONTWAIT | MSG_NOSIGNAL)) > 0) got += n;
        quiet = got ? 0 : quiet + 1;
        usleep(50000);
    }
}

/* made by the first thread, so that another core's calls on them are sent over */
static int full[2], idle[2], udp_idle, lfd_idle, lfd_port, fresh[2], unconnected;

static void make_sockets(void) {
    tcp_pair(full); tcp_pair(idle); tcp_pair(fresh);
    udp_idle = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in a = lo_addr(next_port++);
    if (bind(udp_idle, (void *)&a, sizeof a)) printf("SETUP udp bind errno=%d\n", errno);
    lfd_idle = listener(&lfd_port);
    unconnected = socket(AF_INET, SOCK_STREAM, 0);
    fill(full[0]);
}

static void timeouts(void) {
    report("sndtimeo-default", 0, (int)get_time(full[0], SO_SNDTIMEO));
    set_time(full[0], SO_SNDTIMEO, WAIT_US);
    report("sndtimeo-read-back", WAIT_US, (int)get_time(full[0], SO_SNDTIMEO));
    set_time(idle[0], SO_RCVTIMEO, 2 * 1000000L + WAIT_US);
    report("rcvtimeo-read-back", 2 * 1000000 + WAIT_US, (int)get_time(idle[0], SO_RCVTIMEO));
    set_time(idle[0], SO_RCVTIMEO, WAIT_US);
    struct timeval wrong = { 0, 1000000 };
    report("timeo-usec-too-big", EDOM, setsockopt(idle[0], SOL_SOCKET, SO_RCVTIMEO, &wrong, sizeof wrong) ? errno : 0);
    report("timeo-optlen-short", EINVAL, setsockopt(idle[0], SOL_SOCKET, SO_RCVTIMEO, &wrong, 4) ? errno : 0);

    struct iovec v[2] = { { big, 100 }, { big, 100 } };
    struct msghdr m = { .msg_iov = v, .msg_iovlen = 2 };
    TIMED("write", EAGAIN, write(full[0], big, 1000));
    TIMED("writev", EAGAIN, writev(full[0], v, 2));
    TIMED("send", EAGAIN, send(full[0], big, 1000, 0));
    TIMED("sendto", EAGAIN, sendto(full[0], big, 1000, 0, NULL, 0));
    TIMED("sendmsg", EAGAIN, sendmsg(full[0], &m, 0));

    set_time(fresh[0], SO_SNDTIMEO, WAIT_US);
    static char huge[8 << 20];
    ssize_t n = send(fresh[0], huge, sizeof huge, 0);
    report("send-part-sent", 1, n > 0 && n < (ssize_t)sizeof huge);

    char b[16];
    struct iovec rv = { b, sizeof b };
    struct msghdr rm = { .msg_iov = &rv, .msg_iovlen = 1 };
    TIMED("read", EAGAIN, read(idle[0], b, sizeof b));
    TIMED("recv", EAGAIN, recv(idle[0], b, sizeof b, 0));
    TIMED("recvmsg", EAGAIN, recvmsg(idle[0], &rm, 0));
    set_time(udp_idle, SO_RCVTIMEO, WAIT_US);
    TIMED("udp-recvfrom", EAGAIN, recvfrom(udp_idle, b, sizeof b, 0, NULL, NULL));
    set_time(lfd_idle, SO_RCVTIMEO, WAIT_US);
    TIMED("accept", EAGAIN, accept(lfd_idle, NULL, NULL));

    /* the card of this guest is on a hub of its own: nothing answers */
    struct sockaddr_in far = { .sin_family = AF_INET, .sin_port = htons(80) };
    inet_pton(AF_INET, "10.0.2.99", &far.sin_addr);
    int c = socket(AF_INET, SOCK_STREAM, 0);
    /* the kernel gives up on an unanswered SYN after some 280 ms: the time set is under that */
    set_time(c, SO_SNDTIMEO, 100000);
    TIMED_IN("connect", EINPROGRESS, connect(c, (void *)&far, sizeof far), 95, 260);
    report("connect-keeps-sndtimeo", 100000, (int)get_time(c, SO_SNDTIMEO));
    close(c);
    set_time(unconnected, SO_SNDTIMEO, 100000);
    TIMED_IN("connect-first-threads-socket", EINPROGRESS, connect(unconnected, (void *)&far, sizeof far), 95, 260);
}

/* the accepted connection has the listener's times */
static void inherited(void) {
    int port, l = listener(&port), c = socket(AF_INET, SOCK_STREAM, 0);
    set_time(l, SO_RCVTIMEO, WAIT_US);
    set_time(l, SO_SNDTIMEO, 2 * WAIT_US);
    struct sockaddr_in a = lo_addr(port);
    if (connect(c, (void *)&a, sizeof a)) printf("SETUP connect errno=%d\n", errno);
    int s = accept(l, NULL, NULL);
    report("accepted-rcvtimeo", WAIT_US, (int)get_time(s, SO_RCVTIMEO));
    report("accepted-sndtimeo", 2 * WAIT_US, (int)get_time(s, SO_SNDTIMEO));
    close(s); close(c); close(l);
    c = socket(AF_INET, SOCK_STREAM, 0);
    a = lo_addr(lfd_port);
    if (connect(c, (void *)&a, sizeof a)) printf("SETUP connect errno=%d\n", errno);
    s = accept(lfd_idle, NULL, NULL);
    report("accepted-first-threads-listener", WAIT_US, (int)get_time(s, SO_RCVTIMEO));
    close(s); close(c);
}

static void drop_sockets(void) {
    close(full[0]); close(full[1]); close(idle[0]); close(idle[1]);
    close(fresh[0]); close(fresh[1]); close(udp_idle); close(lfd_idle); close(unconnected);
}

static volatile int pipes_raised;
static void on_pipe(int s) { (void)s; __atomic_add_fetch(&pipes_raised, 1, __ATOMIC_SEQ_CST); }

/* `expr` must fail with EPIPE, and raise SIGPIPE `raised` times */
#define BROKEN(what, raised, expr) do { \
    int before_ = pipes_raised; errno = 0; \
    long r_ = (expr); \
    report(what, EPIPE, r_ < 0 ? errno : 0); \
    report(what "-sigpipe", raised, pipes_raised - before_); \
} while (0)

/* made and broken by the first thread */
static int shut[2], gone[2], packets[2], filled[2], pipe_out[2];

static void make_broken(void) {
    tcp_pair(shut);
    shutdown(shut[0], SHUT_WR);
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, gone)) printf("SETUP socketpair errno=%d\n", errno);
    close(gone[1]);
    if (socketpair(AF_UNIX, SOCK_SEQPACKET, 0, packets)) printf("SETUP seqpacket errno=%d\n", errno);
    close(packets[1]);
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, filled)) printf("SETUP socketpair errno=%d\n", errno);
    fill(filled[0]);
    if (pipe(pipe_out)) printf("SETUP pipe errno=%d\n", errno);
    close(pipe_out[0]);
}

static void *close_later(void *a) {
    usleep(200000);
    close(*(int *)a);
    return NULL;
}

static void broken(void) {
    signal(SIGPIPE, on_pipe);
    struct iovec v[2] = { { big, 4 }, { big, 4 } };
    struct msghdr m = { .msg_iov = v, .msg_iovlen = 2 };
    BROKEN("shut-send", 1, send(shut[0], big, 4, 0));
    BROKEN("shut-send-nosignal", 0, send(shut[0], big, 4, MSG_NOSIGNAL));
    BROKEN("shut-write", 1, write(shut[0], big, 4));
    BROKEN("shut-writev", 1, writev(shut[0], v, 2));
    BROKEN("shut-sendto", 1, sendto(shut[0], big, 4, 0, NULL, 0));
    BROKEN("shut-sendmsg", 1, sendmsg(shut[0], &m, 0));
    BROKEN("shut-sendmsg-nosignal", 0, sendmsg(shut[0], &m, MSG_NOSIGNAL));
    BROKEN("unix-send", 1, send(gone[0], big, 4, 0));
    BROKEN("unix-send-nosignal", 0, send(gone[0], big, 4, MSG_NOSIGNAL));
    BROKEN("unix-write", 1, write(gone[0], big, 4));
    BROKEN("unix-sendmsg", 1, sendmsg(gone[0], &m, 0));
    BROKEN("seqpacket-send", 0, send(packets[0], big, 4, 0));
    BROKEN("pipe-write", 1, write(pipe_out[1], big, 4));

    pthread_t t;
    if (pthread_create(&t, NULL, close_later, &filled[1])) printf("SETUP pthread\n");
    struct dog d; dog_start(&d);
    BROKEN("waiting-send-peer-closes", 1, send(filled[0], big, 4, 0));
    dog_stop(&d);
    pthread_join(t, NULL);

    signal(SIGPIPE, SIG_IGN);
    BROKEN("ignored-send", 0, send(shut[0], big, 4, 0));
}

static void drop_broken(void) {
    close(shut[0]); close(shut[1]); close(gone[0]); close(packets[0]); close(filled[0]); close(pipe_out[1]);
}

static void all_cases(void) { timeouts(); inherited(); broken(); }

static void (*body)(void);
static int main_cpu, want_same;
static volatile int gate, ran;
static void *worker(void *arg) {
    (void)arg;
    if ((cpu() == main_cpu) != want_same) return NULL;
    if (__atomic_exchange_n(&gate, 1, __ATOMIC_ACQ_REL)) return NULL;
    printf("INFO worker cpu=%d main cpu=%d\n", cpu(), main_cpu);
    body();
    ran = 1;
    return NULL;
}
static void on_other_core(void (*f)(void)) {
    main_cpu = cpu(); body = f; gate = 0; ran = 0; want_same = 0;
    pthread_t t[8];
    for (int i = 0; i < 8; i++) if (pthread_create(&t[i], NULL, worker, NULL)) printf("SETUP pthread\n");
    for (int i = 0; i < 8; i++) pthread_join(t[i], NULL);
    if (!ran) { printf("SETUP no worker left cpu %d\n", main_cpu); bad++; }
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    struct sigaction sa = { .sa_handler = on_usr1 };
    sigaction(SIGUSR1, &sa, NULL);

    make_sockets(); make_broken();
    all_cases();
    drop_sockets(); drop_broken();

    side = "away";
    make_sockets(); make_broken();
    on_other_core(all_cases);
    drop_sockets(); drop_broken();

    printf("PROBE_DONE mismatches=%d\n", bad);
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-waits-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXNET_KBUILD"]) if "LEXNET_KBUILD" in os.environ else tlang.build_kernel_and_lexfsd(tmp)
        iso_root = tmp / "iso_root"
        boot = iso_root / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        (tmp / "probe.c").write_text(PROBE_C)
        e2e.run_checked([e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", "-pthread",
                         str(tmp / "probe.c"), "-o", str(boot / "probe.elf")])
        (boot / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n    protocol: limine\n    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/probe.elf\n    module_cmdline: probe\n")
        iso = tmp / "probe.iso"
        e2e.build_limine_iso(iso_root, iso)
        # to a file, so that a probe that hangs shows how far it got
        serial = Path(os.environ.get("LEXNET_SERIAL", tmp / "serial.log"))
        with serial.open("wb") as out:
            try:
                rc = subprocess.run([
                    e2e.QEMU, "-enable-kvm", "-cpu", "host", "-smp", "4", "-m", "512M", "-serial", "stdio",
                    "-no-reboot", "-display", "none", "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                    "-netdev", "hubport,id=n0,hubid=0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
                    "-cdrom", str(iso)], stdin=subprocess.DEVNULL, stdout=out, stderr=out, timeout=120).returncode
            except subprocess.TimeoutExpired:
                rc = "timeout"
        log = serial.read_text(errors="replace").replace("\r", "")
        for line in log.splitlines():
            if line.startswith(("CASE ", "INFO ", "SETUP ", "PROBE_DONE")):
                print("  " + line)
        m = re.search(r"PROBE_DONE mismatches=(\d+)", log)
        if not m:
            raise RuntimeError(f"probe did not finish (qemu rc={rc})\n{log[-4000:]}")
        if m.group(1) != "0" or "SETUP " in log:
            raise RuntimeError(f"{m.group(1)} cases mismatched")
        print("PASS test_lexnet_socket_waits")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
