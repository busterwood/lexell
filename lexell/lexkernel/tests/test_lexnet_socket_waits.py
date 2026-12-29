#!/usr/bin/env python3
"""Blocking socket calls: SO_SNDTIMEO and SO_RCVTIMEO, SIGPIPE with EPIPE, and a
descriptor closed or given to another socket while a call waits on it.

One guest process runs every case on the core it starts on, then again from a thread on
another core, whose calls are sent to the sockets' core. A call the kernel does not end by
itself is interrupted after a while and reported as EINTR.

Last, a process is torn down while a request of one of its threads is on the way to a core
that is busy: the request must not be served any more.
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
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/select.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <sys/wait.h>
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

    /* no such host: nothing answers */
    struct sockaddr_in far = { .sin_family = AF_INET, .sin_port = htons(80) };
    inet_pton(AF_INET, "10.0.2.99", &far.sin_addr);
    int c = socket(AF_INET, SOCK_STREAM, 0);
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

/* A connect nothing answers goes on for some 20 s and ends in ETIMEDOUT; one that is
 * reset ends in ECONNREFUSED at once. */
static struct sockaddr_in in_addr_of(const char *ip, int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    return a;
}
static void refused(void) {
    struct sockaddr_in none = lo_addr(9), host = in_addr_of("10.0.2.2", 1);
    int c = socket(AF_INET, SOCK_STREAM, 0);
    TIMED_IN("refused-loopback", ECONNREFUSED, connect(c, (void *)&none, sizeof none), 0, 200);
    close(c);
    c = socket(AF_INET, SOCK_STREAM, 0);
    TIMED_IN("refused-by-reset", ECONNREFUSED, connect(c, (void *)&host, sizeof host), 0, 1000);
    close(c);
}
static void *unanswered_run(void *arg) {
    int non_blocking = arg != NULL;
    struct sockaddr_in far = in_addr_of("10.0.2.99", 80);
    int c = socket(AF_INET, SOCK_STREAM | (non_blocking ? SOCK_NONBLOCK : 0), 0), e = 0;
    long t0 = now_ms();
    if (connect(c, (void *)&far, sizeof far)) e = errno;
    if (non_blocking) {
        report("unanswered-nonblock-starts", EINPROGRESS, e);
        struct pollfd w = { c, POLLOUT, 0 };
        socklen_t l = sizeof e;
        if (poll(&w, 1, 60000) != 1 || getsockopt(c, SOL_SOCKET, SO_ERROR, &e, &l)) e = -1;
    }
    long dt = now_ms() - t0;
    printf("INFO %s-unanswered%s took %ld ms\n", side, non_blocking ? "-nonblock" : "", dt);
    report(non_blocking ? "unanswered-nonblock" : "unanswered", ETIMEDOUT, e);
    report(non_blocking ? "unanswered-nonblock-in-time" : "unanswered-in-time", 1, dt >= 15000 && dt < 30000);
    close(c);
    return NULL;
}
static void unanswered(void) {
    pthread_t t;
    if (pthread_create(&t, NULL, unanswered_run, (void *)1)) printf("SETUP unanswered\n");
    unanswered_run(NULL);
    pthread_join(t, NULL);
}

/* A connect that goes to the card's core takes the socket's options with it. */
struct opt { const char *name; int level, name_, set; };
static void keeps(const char *fam, int domain, const void *far, socklen_t farlen,
                  const struct opt *o, int n) {
    int c = socket(domain, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int before[16];
    for (int i = 0; i < n; i++) {
        socklen_t l = sizeof before[i];
        if (setsockopt(c, o[i].level, o[i].name_, &o[i].set, sizeof o[i].set) ||
            getsockopt(c, o[i].level, o[i].name_, &before[i], &l)) printf("SETUP option %s errno=%d\n", o[i].name, errno);
    }
    set_time(c, SO_SNDTIMEO, 700000);
    set_time(c, SO_RCVTIMEO, 800000);
    if (connect(c, far, farlen) == 0 || errno != EINPROGRESS) printf("SETUP %s connect errno=%d\n", fam, errno);
    char name[64];
    for (int i = 0; i < n; i++) {
        int got = -1;
        socklen_t l = sizeof got;
        if (getsockopt(c, o[i].level, o[i].name_, &got, &l)) got = -errno;
        snprintf(name, sizeof name, "%s-connect-keeps-%s", fam, o[i].name);
        report(name, before[i], got);
    }
    snprintf(name, sizeof name, "%s-connect-keeps-times", fam);
    report(name, 1, get_time(c, SO_SNDTIMEO) == 700000 && get_time(c, SO_RCVTIMEO) == 800000);
    close(c);
}
static void relocated(void) {
    static const struct opt four[] = {
        { "nodelay", IPPROTO_TCP, TCP_NODELAY, 1 }, { "sndbuf", SOL_SOCKET, SO_SNDBUF, 262144 },
        { "rcvbuf", SOL_SOCKET, SO_RCVBUF, 262144 }, { "reuseport", SOL_SOCKET, SO_REUSEPORT, 1 },
    };
    static const struct opt six[] = {
        { "nodelay", IPPROTO_TCP, TCP_NODELAY, 1 }, { "v6only", IPPROTO_IPV6, IPV6_V6ONLY, 1 },
        { "hops", IPPROTO_IPV6, IPV6_UNICAST_HOPS, 7 }, { "tclass", IPPROTO_IPV6, IPV6_TCLASS, 32 },
        { "sndbuf", SOL_SOCKET, SO_SNDBUF, 131072 },
    };
    struct sockaddr_in far = in_addr_of("10.0.2.99", 80);
    struct sockaddr_in6 far6 = { .sin6_family = AF_INET6, .sin6_port = htons(80) };
    inet_pton(AF_INET6, "fec0::99", &far6.sin6_addr);
    keeps("ip4", AF_INET, &far, sizeof far, four, 4);
    keeps("ip6", AF_INET6, &far6, sizeof far6, six, 5);
}

/* After a fork the pages are copy-on-write. A call by a thread on a core other than the
 * process's must still be able to put its answer into them. */
#define COW_FDS 2048
static struct pollfd cow_poll[COW_FDS] __attribute__((aligned(4096)));
static union { fd_set set; char page[4096]; } cow_sets[3] __attribute__((aligned(4096)));
static struct epoll_event cow_ev[512] __attribute__((aligned(4096)));
static char cow_buf[24][4096] __attribute__((aligned(4096)));
static struct iovec cow_iov[24] __attribute__((aligned(4096)));
static union { struct msghdr m; char page[4096]; } cow_msg __attribute__((aligned(4096)));

static void fork_now(void) {
    pid_t p = fork();
    if (p == 0) _exit(0);
    /* (a thread of another core is told ECHILD: the child is left to be reaped at the end) */
    if (p < 0 || (waitpid(p, NULL, 0) != p && errno != ECHILD)) printf("SETUP cow fork errno=%d\n", errno);
}
struct feed { int fd, pipe_to; };
/* once the caller waits: its pages become copy-on-write, then what it waits for comes */
static void *fork_then_feed(void *arg) {
    int fd = (int)(long)arg;
    usleep(100000);
    fork_now();
    usleep(50000);
    if (write(fd, "0123456789abcdefghijklmn", 24) != 24) printf("SETUP cow write errno=%d\n", errno);
    return NULL;
}
static void cow_fill(int fd) { if (write(fd, "0123456789abcdefghijklmn", 24) != 24) printf("SETUP cow write errno=%d\n", errno); }
static void cow_arm(int rfd) {
    for (int i = 0; i < COW_FDS; i++) cow_poll[i] = (struct pollfd){ rfd, POLLIN, 0 };
    memset(cow_sets, 0, sizeof cow_sets);
    FD_SET(rfd, &cow_sets[0].set);
    memset(cow_ev, 0, sizeof cow_ev);
    memset(cow_buf, 0, sizeof cow_buf);
    for (int i = 0; i < 24; i++) cow_iov[i] = (struct iovec){ cow_buf[i], 1 };
    cow_msg.m = (struct msghdr){ .msg_iov = cow_iov, .msg_iovlen = 24 };
}

/* `expr` must answer `want`, after a fork: at once with data there, or while it waits */
#define COW(what, waits, wfd, rfd, want, expr) do { \
    cow_arm(rfd); \
    pthread_t t_; struct dog d_; \
    if (waits) { if (pthread_create(&t_, NULL, fork_then_feed, (void *)(long)(wfd))) printf("SETUP cow thread\n"); } \
    else { cow_fill(wfd); fork_now(); } \
    dog_start(&d_); errno = 0; \
    long r_ = (expr); \
    int got_ = r_ < 0 ? -errno : (int)r_; \
    dog_stop(&d_); \
    if (waits) pthread_join(t_, NULL); \
    char drain_[64]; while (recv(rfd, drain_, sizeof drain_, MSG_DONTWAIT) > 0) { } \
    report(what, want, got_); \
} while (0)

static long some(long n, int only_some) { return only_some && n > 0 ? 1 : n; }
/* a socket pair, so that what is left can be drained without waiting */
static void cow_cases(int r, int w, const char *whose) {
    char name[64];
    int ep = epoll_create1(0);
    struct epoll_event e = { EPOLLIN, { .fd = r } };
    if (epoll_ctl(ep, EPOLL_CTL_ADD, r, &e)) printf("SETUP cow epoll errno=%d\n", errno);
    for (int waits = 0; waits < 2; waits++) {
#define N(x) (snprintf(name, sizeof name, "cow-%s-%s%s", whose, x, waits ? "-waiting" : ""), name)
        /* (entries looked at before the data came may be left out of the count) */
        COW(N("poll"), waits, w, r, waits ? 1 : COW_FDS, some(poll(cow_poll, COW_FDS, -1), waits));
        COW(N("ppoll"), waits, w, r, waits ? 1 : COW_FDS, some(ppoll(cow_poll, COW_FDS, NULL, NULL), waits));
        COW(N("select"), waits, w, r, 1, select(r + 1, &cow_sets[0].set, NULL, NULL, NULL));
        COW(N("pselect"), waits, w, r, 1, pselect(r + 1, &cow_sets[0].set, NULL, NULL, NULL, NULL));
        COW(N("epoll"), waits, w, r, 1, epoll_wait(ep, cow_ev, 512, -1));
        COW(N("read"), waits, w, r, 24, read(r, cow_buf, 24));
        COW(N("recv"), waits, w, r, 24, recv(r, cow_buf, 24, 0));
        COW(N("readv"), waits, w, r, 24, readv(r, cow_iov, 24));
        COW(N("recvmsg"), waits, w, r, 24, recvmsg(r, &cow_msg.m, 0));
#undef N
    }
    close(ep);
}
/* a pipe, and a child's status, written by others than the caller */
static void cow_others(void) {
    char name[64];
    static union { int status; char page[4096]; } child __attribute__((aligned(4096)));
    for (int waits = 0; waits < 2; waits++) {
        int p[2];
        if (pipe(p)) printf("SETUP cow pipe errno=%d\n", errno);
        cow_arm(p[0]);
        pthread_t t;
        struct dog d;
        if (waits) { if (pthread_create(&t, NULL, fork_then_feed, (void *)(long)p[1])) printf("SETUP cow thread\n"); }
        else { cow_fill(p[1]); fork_now(); }
        dog_start(&d); errno = 0;
        long r = read(p[0], cow_buf, 24);
        int got = r < 0 ? -errno : (int)r;
        dog_stop(&d);
        if (waits) pthread_join(t, NULL);
        snprintf(name, sizeof name, "cow-pipe-read%s", waits ? "-waiting" : "");
        report(name, 24, got);
        close(p[0]); close(p[1]);
    }
    if (!strcmp(side, "away")) return;     /* such a thread cannot wait for a child: ECHILD */
    child.status = -1;
    pid_t p = fork();
    if (p == 0) { usleep(400000); _exit(7); }
    pthread_t t;
    struct dog d;
    int sink[2];
    if (pipe(sink)) printf("SETUP cow pipe errno=%d\n", errno);
    if (pthread_create(&t, NULL, fork_then_feed, (void *)(long)sink[1])) printf("SETUP cow thread\n");
    dog_start(&d); errno = 0;
    pid_t r = waitpid(p, &child.status, 0);
    int got = r != p ? -errno : WEXITSTATUS(child.status);
    dog_stop(&d);
    pthread_join(t, NULL);
    report("cow-waitpid-waiting", 7, got);
    close(sink[0]); close(sink[1]);
}
/* a signal's frame, on a stack that a fork has made copy-on-write */
static char cow_stack[65536] __attribute__((aligned(4096)));
static volatile int cow_signals;
static void on_usr2(int n) { (void)n; cow_signals++; }
static void *fork_then_signal(void *arg) {
    usleep(100000);
    fork_now();
    usleep(50000);
    pthread_kill(*(pthread_t *)arg, SIGUSR2);
    return NULL;
}
static void cow_signal(void) {
    struct sigaction sa = { .sa_handler = on_usr2, .sa_flags = SA_ONSTACK };
    sigaction(SIGUSR2, &sa, NULL);
    stack_t ss = { .ss_sp = cow_stack, .ss_size = sizeof cow_stack }, old;
    memset(cow_stack, 1, sizeof cow_stack);
    if (sigaltstack(&ss, &old)) printf("SETUP cow sigaltstack errno=%d\n", errno);
    int p[2];
    if (pipe(p)) printf("SETUP cow pipe errno=%d\n", errno);
    pthread_t me = pthread_self(), t;
    struct dog d;
    char c;
    cow_signals = 0;
    if (pthread_create(&t, NULL, fork_then_signal, &me)) printf("SETUP cow thread\n");
    dog_start(&d); errno = 0;
    long r = read(p[0], &c, 1);
    int got = r < 0 ? -errno : (int)r;
    dog_stop(&d);
    pthread_join(t, NULL);
    report("cow-signal-interrupts", -EINTR, got);
    report("cow-signal-handled", 1, cow_signals);
    close(p[0]); close(p[1]);
    sigaltstack(&old, NULL);
}
static int cow_first[2];    /* made by the first thread: another core's calls are sent over */
static void cow(void) {
    if (!strcmp(side, "away")) cow_cases(cow_first[0], cow_first[1], "theirs");
    int p[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, p)) printf("SETUP cow pair errno=%d\n", errno);
    cow_cases(p[0], p[1], "own");
    close(p[0]); close(p[1]);
    cow_others();
    cow_signal();
}

static void all_cases(void) { timeouts(); inherited(); broken(); refused(); relocated(); unanswered(); cow(); }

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
#define WORKERS 64
/* starts `f` on the core of the caller, or on another one */
static void start(void (*f)(void), int same, pthread_t t[WORKERS]) {
    main_cpu = cpu(); body = f; gate = 0; ran = 0; want_same = same;
    for (int i = 0; i < WORKERS; i++) if (pthread_create(&t[i], NULL, worker, NULL)) printf("SETUP pthread\n");
}
static void finish(pthread_t t[WORKERS]) {
    for (int i = 0; i < WORKERS; i++) pthread_join(t[i], NULL);
    if (!ran) { printf("SETUP no worker %s cpu %d\n", want_same ? "on" : "off", main_cpu); bad++; }
}
static void on_other_core(void (*f)(void)) {
    pthread_t t[WORKERS];
    start(f, 0, t);
    finish(t);
}

/* a thread that stays, one on the first thread's core and one off it, and does what it
 * is handed while the first thread waits in a call */
static void (*volatile job[2])(void);
static volatile int quit;
static void serve(int same) {
    while (!quit) {
        void (*f)(void) = job[same];
        if (!f) { usleep(1000); continue; }
        if ((cpu() == main_cpu) != same) printf("SETUP helper moved\n");
        f();
        job[same] = NULL;
    }
}
static void serve_here(void) { serve(1); }
static void serve_away(void) { serve(0); }

/* ---- what another thread does to the descriptor a call waits on ---------- */

static int victim, fresh_peer, drain_fd, client;

static void take_number(int fd) {
    if (fd != victim) {
        if (dup2(fd, victim) != victim) printf("SETUP dup2 errno=%d\n", errno);
        close(fd);
    }
}
static void close_it(void) { usleep(100000); close(victim); }
/* a connected socket with data for it takes the number */
static void give_to_pair(void) {
    usleep(100000);
    close(victim);
    int p[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, p)) printf("SETUP socketpair errno=%d\n", errno);
    if (p[1] == victim) { p[1] = p[0]; p[0] = victim; }
    take_number(p[0]);
    fresh_peer = p[1];
    if (write(fresh_peer, "NEW", 3) != 3) printf("SETUP write errno=%d\n", errno);
    /* a send that waits has room to be woken for */
    if (drain_fd >= 0) while (recv(drain_fd, big, sizeof big, MSG_DONTWAIT) > 0) { }
}
/* The number is closed and, before anything looks at the waiting call, more datagram sockets
 * are made than a core has free places for, so that one takes the closed one's. Nothing
 * arrives for any of them. */
#define MANY 600
static int many[MANY];
static void new_datagrams(void) {
    usleep(100000);
    close(victim);
    for (int i = 0; i < MANY; i++) many[i] = socket(AF_INET, SOCK_DGRAM, 0);
    if (many[MANY - 1] < 0) printf("SETUP sockets errno=%d\n", errno);
}
/* a listener with a connection waiting takes it */
static void give_to_listener(void) {
    usleep(100000);
    close(victim);
    int port, l = listener(&port);
    take_number(l);
    struct sockaddr_in a = lo_addr(port);
    client = socket(AF_INET, SOCK_STREAM, 0);
    if (connect(client, (void *)&a, sizeof a)) printf("SETUP connect errno=%d\n", errno);
}
/* the same socket again under the same number: the call goes on */
static void give_back(void) {
    usleep(100000);
    int keep = dup(victim);
    close(victim);
    take_number(keep);
    usleep(50000);
    if (write(fresh_peer, "OLD", 3) != 3) printf("SETUP write errno=%d\n", errno);
}

#define MEANWHILE(what, change, same, want, expr) do { \
    struct dog d_; dog_start(&d_); \
    job[same] = (change); \
    errno = 0; \
    long r_ = (expr); \
    int e_ = r_ < 0 ? errno : 0; \
    dog_stop(&d_); \
    for (int i_ = 0; job[same] && i_ < 3000; i_++) usleep(1000); \
    if (job[same]) printf("SETUP %s: the other thread did not run\n", what); \
    report(what, want, e_); \
} while (0)

static void reused(void) {
    int p[2], port;
    char b[16];
    drain_fd = -1;
    pthread_t here[WORKERS], away[WORKERS];
    start(serve_here, 1, here);
    usleep(50000);
    if (!gate) printf("SETUP no thread on cpu %d\n", main_cpu);
    start(serve_away, 0, away);
    usleep(50000);
    if (!gate) printf("SETUP no thread off cpu %d\n", main_cpu);

    victim = listener(&port);
    MEANWHILE("accept-only-socket-closed", close_it, 1, EBADF, accept(victim, NULL, NULL));

    tcp_pair(p); victim = p[0];
    MEANWHILE("read-fd-reused", give_to_pair, 1, EBADF, read(victim, b, sizeof b));
    report("read-fd-reused-data-kept", 3, (int)recv(victim, b, sizeof b, MSG_DONTWAIT));
    close(victim); close(p[1]); close(fresh_peer);

    tcp_pair(p); victim = p[0];
    MEANWHILE("recv-fd-reused-elsewhere", give_to_pair, 0, EBADF, recv(victim, b, sizeof b, 0));
    close(victim); close(p[1]); close(fresh_peer);

    victim = listener(&port);
    client = -1;
    MEANWHILE("accept-fd-reused", give_to_listener, 1, EBADF, accept(victim, NULL, NULL));
    close(victim); close(client);

    tcp_pair(p); victim = p[0]; fill(victim); drain_fd = p[1];
    MEANWHILE("send-fd-reused", give_to_pair, 1, EBADF, send(victim, "BIG", 3, 0));
    report("send-fd-reused-nothing-sent", EAGAIN, recv(fresh_peer, b, sizeof b, MSG_DONTWAIT) < 0 ? errno : 0);
    drain_fd = -1;
    close(victim); close(p[1]); close(fresh_peer);

    struct sockaddr_in far = { .sin_family = AF_INET, .sin_port = htons(80) };
    inet_pton(AF_INET, "10.0.2.99", &far.sin_addr);
    victim = socket(AF_INET, SOCK_STREAM, 0);
    MEANWHILE("connect-fd-reused", give_to_pair, 1, EBADF, connect(victim, (void *)&far, sizeof far));
    close(victim); close(fresh_peer);

    tcp_pair(p); victim = p[0];
    MEANWHILE("read-fd-closed", close_it, 1, EBADF, read(victim, b, sizeof b));
    close(p[1]);
    tcp_pair(p); victim = p[0]; fill(victim);
    MEANWHILE("send-fd-closed", close_it, 1, EBADF, send(victim, "BIG", 3, 0));
    close(p[1]);
    victim = listener(&port);
    MEANWHILE("accept-fd-closed", close_it, 1, EBADF, accept(victim, NULL, NULL));

    for (int same = 1; same >= 0; same--) {
        struct sockaddr_in any = { .sin_family = AF_INET };
        victim = socket(AF_INET, SOCK_DGRAM, 0);
        if (bind(victim, (void *)&any, sizeof any)) printf("SETUP udp bind errno=%d\n", errno);
        MEANWHILE(same ? "udp-socket-reused-at-once" : "udp-socket-reused-at-once-elsewhere", new_datagrams, same, EBADF,
                  recv(victim, b, sizeof b, 0));
        for (int i = 0; i < MANY; i++) close(many[i]);
    }

    tcp_pair(p); victim = p[0]; fresh_peer = p[1];
    MEANWHILE("read-fd-given-back", give_back, 1, 0, read(victim, b, sizeof b));
    close(victim); close(p[1]);

    quit = 1;
    for (int i = 0; i < WORKERS; i++) { pthread_join(here[i], NULL); pthread_join(away[i], NULL); }
}

/* A process is torn down while a request of one of its threads is on the way to the core
 * that has the socket, which is kept busy in one long poll: nothing may be taken from the
 * socket for the thread that is gone. */
struct torn { volatile int up, go, reader_cpu, answered, polled; volatile long poll_us; };
static struct torn *torn;
static int tp[2];
#define TORN_FDS 65536
#define TORN_ROUNDS 12
static struct pollfd *torn_many;    /* shared memory: a fork must not make it copy-on-write */
static long now_us(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000000L + t.tv_nsec / 1000;
}
static void *torn_owner(void *unused) {
    (void)unused;
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, tp) || send(tp[0], "DATA", 4, 0) != 4) printf("SETUP torn pair\n");
    for (int i = 0; i < TORN_FDS; i++) torn_many[i] = (struct pollfd){ tp[0], POLLIN, 0 };
    int mine = cpu();
    torn->up = mine + 1;
    while (!torn->go) ;
    long t0 = now_us();
    if (poll(torn_many, TORN_FDS, 0) < 0) printf("SETUP torn poll %d\n", errno);
    torn->poll_us = now_us() - t0;
    torn->polled = 1;
    return NULL;
}
static void *torn_reader(void *unused) {
    (void)unused;
    static char b[4];
    torn->reader_cpu = cpu() + 1;
    while (!torn->go) ;
    long t0 = now_us();
    while (now_us() - t0 < 100) ;
    recv(tp[1], b, 4, 0);
    torn->answered = 1;
    for (;;) pause();
    return NULL;
}
static void torn_down(void) {
    torn = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    torn_many = mmap(NULL, TORN_FDS * sizeof *torn_many, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (torn == MAP_FAILED || torn_many == MAP_FAILED) { printf("SETUP torn memory\n"); return; }
    memset(torn_many, 0, TORN_FDS * sizeof *torn_many);
    int tried = 0, worst = 4;
    for (int round = 0; round < TORN_ROUNDS; round++) {
        memset((void *)torn, 0, sizeof *torn);
        pthread_t o;
        if (pthread_create(&o, NULL, torn_owner, NULL)) { printf("SETUP torn thread\n"); return; }
        while (!torn->up) sched_yield();
        pid_t p = fork();
        if (p == 0) {
            pthread_t t;
            if (pthread_create(&t, NULL, torn_reader, NULL)) _exit(1);
            while (!torn->go) ;
            usleep(1000);
            _exit(0);           /* takes the reader with it */
        }
        if (p < 0) printf("SETUP torn fork\n");
        long t0 = now_ms();
        while (!torn->reader_cpu && now_ms() - t0 < 2000) sched_yield();
        usleep(20000);
        torn->go = 1;
        int st;
        waitpid(p, &st, 0);
        while (!torn->polled) usleep(1000);
        pthread_join(o, NULL);
        usleep(20000);
        char b[8];
        int got = (int)recv(tp[1], b, sizeof b, MSG_DONTWAIT);
        /* a reader that was answered before the exit took the data, and rightly */
        if (!torn->answered && torn->reader_cpu != torn->up) {
            tried++;
            if (got != 4) worst = got;
        }
        printf("INFO torn round=%d owner=%d reader=%d poll_us=%ld answered=%d left=%d\n",
               round, torn->up - 1, torn->reader_cpu - 1, torn->poll_us, torn->answered, got);
        close(tp[0]); close(tp[1]);
    }
    if (tried < 3) printf("SETUP torn: only %d rounds had the reader torn down unanswered\n", tried);
    report("torn-down-reader-takes-nothing", 4, worst);
}

/* The same for a request that already waits there, on a socket with nothing in it. */
static void *torn_waiting_reader(void *unused) {
    (void)unused;
    static char b[4];
    torn->reader_cpu = cpu() + 1;
    recv(tp[1], b, 4, 0);
    torn->answered = 1;
    for (;;) pause();
    return NULL;
}
static void torn_waiting(void) {
    int tried = 0, worst = 4;
    for (int round = 0; round < 6; round++) {
        memset((void *)torn, 0, sizeof *torn);
        if (socketpair(AF_UNIX, SOCK_STREAM, 0, tp)) { printf("SETUP torn waiting pair\n"); return; }
        int owner = cpu();
        pid_t p = fork();
        if (p == 0) {
            pthread_t t;
            if (pthread_create(&t, NULL, torn_waiting_reader, NULL)) _exit(1);
            usleep(50000);
            _exit(0);
        }
        if (p < 0) printf("SETUP torn waiting fork\n");
        int st;
        waitpid(p, &st, 0);
        if (send(tp[0], "DATA", 4, 0) != 4) printf("SETUP torn waiting send\n");
        usleep(20000);
        char b[8];
        int got = (int)recv(tp[1], b, sizeof b, MSG_DONTWAIT);
        if (torn->reader_cpu && torn->reader_cpu - 1 != owner) {
            tried++;
            if (got != 4 || torn->answered) worst = got;
        }
        printf("INFO torn waiting round=%d owner=%d reader=%d left=%d\n", round, owner, torn->reader_cpu - 1, got);
        close(tp[0]); close(tp[1]);
    }
    if (tried < 3) printf("SETUP torn waiting: only %d rounds had the reader on another core\n", tried);
    report("torn-down-waiting-reader-takes-nothing", 4, worst);
}

/* A tenant must not keep the core that answers its receive calls busy. Its threads wait on
 * an empty socket and an empty pipe of another core with lists of 1024 buffers that are one
 * and the same 512 KiB, and one asks with such a list again and again. A neighbour's round
 * trips on that core cost about what they cost before. */
#define HOLD_EACH 4
static int hold_sock[2], hold_pipe[2], near_sock[2];
static char hold_buf[512 * 1024] __attribute__((aligned(4096)));
static struct iovec hold_iov[1024];
/* What poll returns is the number of entries that are marked, whatever was in revents
 * before: entries with nothing are written too, also those of a part that had none. */
#define MARKS 600
static struct pollfd marks[MARKS];
static int marks_idle[2], marks_ready[2];
static void marks_make(void) {
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, marks_idle) || socketpair(AF_UNIX, SOCK_STREAM, 0, marks_ready))
        printf("SETUP marks pair errno=%d\n", errno);
}
static void *marks_feed(void *arg) {
    (void)arg;
    usleep(100000);
    if (write(marks_ready[1], "x", 1) != 1) printf("SETUP marks write errno=%d\n", errno);
    return NULL;
}
static void marks_poll(const char *what, int waits, long ns) {
    for (int i = 0; i < MARKS; i++) marks[i] = (struct pollfd){ i < MARKS - 8 ? marks_idle[0] : marks_ready[0], POLLIN, 0x7fff };
    pthread_t t;
    if (!waits) marks_feed(NULL);
    else if (ns < 0 && pthread_create(&t, NULL, marks_feed, NULL)) printf("SETUP marks thread\n");
    struct dog d; dog_start(&d);
    struct timespec limit = { 0, ns };
    long r = ppoll(marks, MARKS, ns < 0 ? NULL : &limit, NULL);
    dog_stop(&d);
    if (waits && ns < 0) pthread_join(t, NULL);
    int marked = 0;
    for (int i = 0; i < MARKS; i++) marked += marks[i].revents != 0;
    report(what, r < 0 ? -errno : (int)r, marked);
    char c;
    while (recv(marks_ready[0], &c, 1, MSG_DONTWAIT) == 1) { }
}
/* and when the time runs out while the parts are being looked through */
static void marks_time_out(const char *what) {
    int bad_ = 0;
    for (int k = 0; k < 400; k++) {
        for (int i = 0; i < MARKS; i++) marks[i] = (struct pollfd){ marks_idle[0], POLLIN, 0x7fff };
        struct timespec limit = { 0, (k % 40) * 50000 + 1 };
        long r = ppoll(marks, MARKS, &limit, NULL);
        int marked = 0;
        for (int i = 0; i < MARKS; i++) marked += marks[i].revents != 0;
        bad_ += r != marked;
    }
    report(what, 0, bad_);
}
static void marks_cases(void) {
    char name[64];
    const char *who = cpu() == main_cpu ? "own" : "far";
#define M(x, waits, ns) (snprintf(name, sizeof name, "poll-marks-%s-%s", who, x), marks_poll(name, waits, ns))
    M("there", 0, -1);
    M("waiting", 1, -1);
    M("timed-out", 1, 50000000);
    M("at-once", 0, 0);
#undef M
    snprintf(name, sizeof name, "poll-marks-%s-timing-out", who);
    marks_time_out(name);
}
static void poll_marks(void) {
    marks_make();
    main_cpu = cpu();
    marks_cases();                   /* sockets of this core */
    on_other_core(marks_cases);      /* and of another */
    for (int i = 0; i < 2; i++) { close(marks_idle[i]); close(marks_ready[i]); }
}

/* A read longer than the 512 KiB that are made writable ahead of a call on another core's
 * descriptor: all of it arrives in pages that a fork made copy-on-write. */
#define LARGE (2 * 1024 * 1024)
static char large_src[LARGE], large_dst[LARGE] __attribute__((aligned(4096)));
static int large_fd;
static const char *large_who;
static void large_make(void) {
    large_fd = syscall(SYS_memfd_create, "large", 0);
    if (large_fd < 0 || write(large_fd, large_src, LARGE) != LARGE) printf("SETUP large memfd errno=%d\n", errno);
}
static void large_read(void) {
    char name[64];
    memset(large_dst, 0, LARGE);
    pid_t p = fork();
    if (p == 0) _exit(0);
    if (p < 0 || (waitpid(p, NULL, 0) != p && errno != ECHILD)) printf("SETUP large fork errno=%d\n", errno);
    struct dog d; dog_start(&d); errno = 0;
    if (lseek(large_fd, 0, SEEK_SET) != 0) printf("INFO large lseek errno=%d\n", errno);
    long n = read(large_fd, large_dst, LARGE);
    int got = n < 0 ? -errno : (int)n;
    dog_stop(&d);
    snprintf(name, sizeof name, "cow-large-read-%s", large_who);
    report(name, LARGE, got);
    snprintf(name, sizeof name, "cow-large-content-%s", large_who);
    report(name, 0, memcmp(large_src, large_dst, LARGE) != 0);
}
static void large_reads(void) {
    for (int i = 0; i < LARGE; i++) large_src[i] = (char)(i * 7 + (i >> 12));
    large_make();
    large_who = "own-core-file";
    on_other_core(large_read);
    close(large_fd);
    on_other_core(large_make);
    large_who = "other-core-file-here";
    large_read();
    large_who = "other-core-file-there";
    on_other_core(large_read);
    close(large_fd);
}

static volatile int hold_core, hold_go, hold_parked, hold_stop, hold_slots, hold_ended, hold_asked;
static long hold_before, hold_during;
static long near_trips(int n) {             /* mean ns */
    char c = 'x';
    struct timespec a, b;
    clock_gettime(CLOCK_MONOTONIC, &a);
    for (int i = 0; i < n; i++)
        if (write(near_sock[0], &c, 1) != 1 || read(near_sock[1], &c, 1) != 1) { printf("SETUP hold trip\n"); break; }
    clock_gettime(CLOCK_MONOTONIC, &b);
    return ((b.tv_sec - a.tv_sec) * 1000000000L + (b.tv_nsec - a.tv_nsec)) / n;
}
static void *hold_thread(void *unused) {
    (void)unused;
    while (!hold_go) usleep(1000);
    if (cpu() == hold_core) return NULL;
    int slot = __atomic_fetch_add(&hold_slots, 1, __ATOMIC_ACQ_REL);
    if (slot > 2 * HOLD_EACH) return NULL;
    struct msghdr m = { .msg_iov = hold_iov, .msg_iovlen = 1024 };
    __atomic_fetch_add(&hold_parked, 1, __ATOMIC_ACQ_REL);
    if (slot == 2 * HOLD_EACH) {
        while (!hold_stop) { if (recvmsg(hold_sock[0], &m, MSG_DONTWAIT) > 0) break; hold_asked++; }
    } else {
        long r = readv(slot < HOLD_EACH ? hold_sock[0] : hold_pipe[0], hold_iov, 1024);
        if (r != 0) printf("INFO hold reader slot=%d got=%ld errno=%d\n", slot, r, r < 0 ? errno : 0);
    }
    __atomic_fetch_add(&hold_ended, 1, __ATOMIC_ACQ_REL);
    return NULL;
}
static void hold_neighbour(void) {          /* makes what the others wait on, on its core */
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, hold_sock) || pipe(hold_pipe) || socketpair(AF_UNIX, SOCK_STREAM, 0, near_sock))
        printf("SETUP hold pairs errno=%d\n", errno);
    near_trips(100);
    hold_before = near_trips(400);
    hold_core = cpu();
    hold_go = 1;
    for (int i = 0; i < 2000 && hold_parked < 2 * HOLD_EACH + 1; i++) usleep(1000);
    usleep(100000);
    hold_during = near_trips(400);
    hold_stop = 1;
}
static void held_core(void) {
    pid_t p = fork();      /* without a fork nothing is looked at */
    if (p == 0) _exit(0);
    if (p < 0 || waitpid(p, NULL, 0) != p) printf("SETUP hold fork errno=%d\n", errno);
    for (int i = 0; i < 1024; i++) hold_iov[i] = (struct iovec){ hold_buf, sizeof hold_buf };
    memset(hold_buf, 1, sizeof hold_buf);
    pthread_t h[32], n[WORKERS];
    for (int i = 0; i < 32; i++) if (pthread_create(&h[i], NULL, hold_thread, NULL)) printf("SETUP hold pthread\n");
    start(hold_neighbour, 0, n);
    for (int i = 0; i < 1000 && !hold_stop; i++) usleep(10000);
    int served = hold_stop;    /* the neighbour may get nowhere at all */
    if (hold_parked != 2 * HOLD_EACH + 1) printf("SETUP hold: %d threads off core %d\n", hold_parked, hold_core);
    hold_stop = 1;
    shutdown(hold_sock[1], SHUT_WR);
    close(hold_pipe[1]);
    finish(n);
    for (int i = 0; i < 32; i++) pthread_join(h[i], NULL);
    printf("INFO hold neighbour round trip before=%ld ns during=%ld ns asked=%d\n", hold_before, hold_during, hold_asked);
    report("hold-neighbour-not-slowed", 1, served && hold_during < 4 * hold_before + 20000);
    close(hold_sock[0]); close(hold_sock[1]); close(hold_pipe[0]); close(near_sock[0]); close(near_sock[1]);
}

static int cow_far[2];
static void use_far(void) {
    char c[8] = "far";
    for (int i = 0; i < 400; i++) {
        if (send(cow_far[1], c, 4, 0) != 4 || recv(cow_far[0], c, 4, 0) != 4) printf("SETUP cow far round errno=%d\n", errno);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    struct sigaction sa = { .sa_handler = on_usr1 };
    sigaction(SIGUSR1, &sa, NULL);

    reused();       /* first: one of its cases needs that there is no other socket */

    if (socketpair(AF_UNIX, SOCK_STREAM, 0, cow_first)) printf("SETUP cow pair errno=%d\n", errno);
    make_sockets(); make_broken();
    all_cases();
    drop_sockets(); drop_broken();

    if (socketpair(AF_UNIX, SOCK_STREAM, 0, cow_far)) printf("SETUP cow far errno=%d\n", errno);
    on_other_core(use_far);
    cow_cases(cow_far[0], cow_far[1], "far");
    close(cow_far[0]); close(cow_far[1]);

    side = "away";
    make_sockets(); make_broken();
    on_other_core(all_cases);
    drop_sockets(); drop_broken();

    side = "here";
    torn_down();
    torn_waiting();
    poll_marks();
    large_reads();
    held_core();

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
                    "-netdev", "user,id=n0", "-device", "virtio-net-pci,netdev=n0,disable-legacy=on",
                    "-cdrom", str(iso)], stdin=subprocess.DEVNULL, stdout=out, stderr=out, timeout=240).returncode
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
