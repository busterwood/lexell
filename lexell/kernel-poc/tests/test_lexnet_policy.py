#!/usr/bin/env python3
"""Live KVM probe: is the Ring-0 tenant network policy enforced on every connect/send path?

A team-2 tenant (ServiceCtx.teamId = 2, SVC_ISO_NET) tries destinations that
`netpol.decide` must refuse, over IPv4 and IPv6, TCP and UDP, from its main thread
and from threads on other cores (own socket, and a socket owned by the main
thread's core). Allowed destinations, and the same ports from a process that is no
tenant, must still work, also from a thread that takes a dead tenant thread's slot.
A tenant that exits while its threads wait on refused calls must get nothing through.
A service fenced with SVC_ISO_NET may bind only its own port, also on a socket owned
by a core other than the leader's and while another thread rewrites the address.
A service with a virtual address names its sockets by it, whichever core the caller and
the socket are on, and a core that ran out of tasks still reaches the listeners of the
others over loopback.
Each case prints `CASE <name> want=<errno> got=<errno>`; any mismatch fails the test.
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
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define NR_DROP_CAPS   @DROP_CAPS@
#define NR_SET_VIP     @SET_VIP@
#define NR_SET_SVC     @SET_SVC@
#define SVC_EXT_MAGIC  0x53564358ffffffffULL

struct vip {
    uint32_t vip_ip; uint16_t vip_port, flags;
    uint32_t target_ip; uint16_t target_port; uint8_t qos, enclave;
    uint32_t service_id, generation; uint16_t weight, owner_team;
    uint32_t rsv; uint64_t teams;
};
_Static_assert(sizeof(struct vip) == 40, "VipRouteEntry ABI");

#define SETUP_FAILED 200
static int bad;
static void report(const char *name, int want, int got) {
    printf("CASE %-34s want=%-3d got=%-3d %s\n", name, want, got, want == got ? "ok" : "MISMATCH");
    if (want != got) __atomic_add_fetch(&bad, 1, __ATOMIC_RELAXED);
}

static int cpu(void) { unsigned c = 0; syscall(SYS_getcpu, &c, NULL, NULL); return (int)c; }

static int finish(int fd, int rc) {
    if (rc == 0) return 0;
    if (errno != EINPROGRESS) return errno;
    struct pollfd p = { .fd = fd, .events = POLLOUT };
    if (poll(&p, 1, 1500) <= 0) return ETIMEDOUT;
    int e = 0; socklen_t l = sizeof e;
    getsockopt(fd, SOL_SOCKET, SO_ERROR, &e, &l);
    return e;
}
static int conn4_fd(int fd, const char *ip, int port) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    return finish(fd, connect(fd, (void *)&a, sizeof a));
}
static int conn6_fd(int fd, const char *ip, int port) {
    struct sockaddr_in6 a = { .sin6_family = AF_INET6, .sin6_port = htons(port) };
    inet_pton(AF_INET6, ip, &a.sin6_addr);
    return finish(fd, connect(fd, (void *)&a, sizeof a));
}
static int conn4(const char *ip, int port) {
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int e = conn4_fd(fd, ip, port); close(fd); return e;
}
static int conn6(const char *ip, int port) {
    int fd = socket(AF_INET6, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int e = conn6_fd(fd, ip, port); close(fd); return e;
}
static socklen_t addr_of(int fam, const char *ip, int port, struct sockaddr_storage *ss) {
    memset(ss, 0, sizeof *ss);
    if (fam == AF_INET) {
        struct sockaddr_in *a = (void *)ss;
        a->sin_family = AF_INET; a->sin_port = htons(port);
        inet_pton(AF_INET, ip, &a->sin_addr);
        return sizeof *a;
    }
    struct sockaddr_in6 *a = (void *)ss;
    a->sin6_family = AF_INET6; a->sin6_port = htons(port);
    inet_pton(AF_INET6, ip, &a->sin6_addr);
    return sizeof *a;
}
static int sendto_fd(int fd, int fam, const char *ip, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(fam, ip, port, &a);
    return sendto(fd, "PING", 4, 0, (void *)&a, l) < 0 ? errno : 0;
}
static int sendmsg_to(int fd, void *name, socklen_t len) {
    struct iovec v = { .iov_base = "PING", .iov_len = 4 };
    struct msghdr m = { .msg_name = name, .msg_namelen = len, .msg_iov = &v, .msg_iovlen = 1 };
    return sendmsg(fd, &m, 0) < 0 ? errno : 0;
}
static int sendmsg_fd(int fd, int fam, const char *ip, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(fam, ip, port, &a);
    return sendmsg_to(fd, &a, l);
}
/* 0 once the datagram of a successful send has arrived on `rx` */
static int arrived(int sent, int rx) {
    if (sent) return sent;
    char b[8];
    return recv(rx, b, sizeof b, MSG_DONTWAIT) == 4 ? 0 : ENODATA;
}
static int udp_socket(int fam) { return socket(fam, SOCK_DGRAM, 0); }
static int tcp_socket(int fam) { return socket(fam, SOCK_STREAM | SOCK_NONBLOCK, 0); }

/* a UDP socket the parent binds where both VIPs point; the tenant inherits it */
static int vip_rx, gossip_rx, main_cpu, ran_remote;
static volatile int gate;

static void connected_sends(const char *who, int fd) {
    char name[64];
    snprintf(name, sizeof name, "%s-send", who);
    report(name, 0, arrived(send(fd, "PING", 4, 0) < 0 ? errno : 0, vip_rx));
    snprintf(name, sizeof name, "%s-sendto-null", who);
    report(name, 0, arrived(sendto(fd, "PING", 4, 0, NULL, 0) < 0 ? errno : 0, vip_rx));
    snprintf(name, sizeof name, "%s-sendmsg-null", who);
    report(name, 0, arrived(sendmsg_to(fd, NULL, 0), vip_rx));
    snprintf(name, sizeof name, "%s-write", who);
    report(name, 0, arrived(write(fd, "PING", 4) < 0 ? errno : 0, vip_rx));
}

static void (*remote_body)(void);
static void *worker(void *arg) {
    (void)arg;
    int c = cpu();
    if (c == main_cpu) return NULL;
    if (__atomic_exchange_n(&gate, 1, __ATOMIC_ACQ_REL)) return NULL;
    ran_remote = 1;
    printf("INFO worker cpu=%d main cpu=%d\n", c, main_cpu);
    remote_body();
    return NULL;
}
static int on_other_core(void (*body)(void)) {
    main_cpu = cpu(); remote_body = body; gate = 0; ran_remote = 0;
    pthread_t t[8];
    for (int i = 0; i < 8; i++) if (pthread_create(&t[i], NULL, worker, NULL)) { printf("SETUP pthread\n"); return 3; }
    for (int i = 0; i < 8; i++) pthread_join(t[i], NULL);
    if (!ran_remote) { printf("SETUP no worker left cpu %d\n", main_cpu); return 3; }
    return 0;
}

/* sockets the main thread creates, so that a remote thread's calls are proxied */
static int s_tcp4[4], s_tcp6[2], s_udp4, s_udp6, s_udpvip, s_udpconn;

static void tenant_remote(void) {
    /* sockets created by the main thread: FD_OP_CONNECT / SENDTO / SENDMSG proxy */
    report("proxied-v4-mgmt-9442",    EACCES, conn4_fd(s_tcp4[0], "127.0.0.1", 9442));
    report("proxied-v4-wire-30007",   EACCES, conn4_fd(s_tcp4[1], "127.0.0.1", 30007));
    report("proxied-v4-denied-vip",   EACCES, conn4_fd(s_tcp4[2], "100.64.0.10", 8080));
    report("proxied-v4-allowed-vip",  0,      conn4_fd(s_tcp4[3], "100.64.0.11", 8080));
    report("proxied-v6-wire-30007",   EACCES, conn6_fd(s_tcp6[0], "::1", 30007));
    report("proxied-v6mapped-mgmt-9442", EACCES, conn6_fd(s_tcp6[1], "::ffff:127.0.0.1", 9442));
    report("proxied-udp-gossip-9441", EACCES, sendto_fd(s_udp4, AF_INET, "127.0.0.1", 9441));
    report("proxied-udp-sendmsg-9441", EACCES, sendmsg_fd(s_udp4, AF_INET, "127.0.0.1", 9441));
    report("proxied-udp-v6-sendto-9441", EACCES, sendto_fd(s_udp6, AF_INET6, "::1", 9441));
    report("proxied-udp-v6-sendmsg-9441", EACCES, sendmsg_fd(s_udp6, AF_INET6, "::1", 9441));
    report("proxied-udp-v6mapped-9441", EACCES, sendto_fd(s_udp6, AF_INET6, "::ffff:127.0.0.1", 9441));
    report("proxied-udp-denied-vip",  EACCES, sendto_fd(s_udp4, AF_INET, "100.64.0.10", 8080));
    report("proxied-udp-vip-sendto",  0,      arrived(sendto_fd(s_udp4, AF_INET, "100.64.0.11", 8080), vip_rx));
    report("proxied-udp-vip-sendmsg", 0,      arrived(sendmsg_fd(s_udp4, AF_INET, "100.64.0.11", 8080), vip_rx));
    connected_sends("proxied-udp-connected", s_udpvip);
    report("proxied-udp-connect-vip", 0,      conn4_fd(s_udpconn, "100.64.0.11", 8080));
    connected_sends("proxied-udp-proxy-connected", s_udpconn);
    /* sockets created on this core */
    report("remote-v4-mgmt-9442",     EACCES, conn4("127.0.0.1", 9442));
    report("remote-v6-mgmt-9440",     EACCES, conn6("::1", 9440));
    report("remote-v4-denied-vip",    EACCES, conn4("100.64.0.10", 8080));
    report("remote-v4-allowed-vip",   0,      conn4("100.64.0.11", 8080));
}

/* no ServiceCtx: the same ports stay open, whichever core the call comes from */
static void system_remote(void) {
    report("system-proxied-v4-mgmt-9442",  0, conn4_fd(s_tcp4[0], "127.0.0.1", 9442));
    report("system-proxied-v6-wire-30007", 0, conn6_fd(s_tcp6[0], "::1", 30007));
    report("system-proxied-udp-sendto-9441",  0, arrived(sendto_fd(s_udp4, AF_INET, "127.0.0.1", 9441), gossip_rx));
    report("system-proxied-udp-sendmsg-9441", 0, arrived(sendmsg_fd(s_udp4, AF_INET, "127.0.0.1", 9441), gossip_rx));
    report("system-remote-v4-mgmt-9442",      0, conn4("127.0.0.1", 9442));
    report("system-remote-v6-mgmt-9440",      0, conn6("::1", 9440));
    report("system-remote-v6mapped-30007",    0, conn6("::ffff:127.0.0.1", 30007));
}

static int system_cases(void) {
    report("system-v4-mgmt-9442",  0, conn4("127.0.0.1", 9442));
    report("system-v6-wire-30007", 0, conn6("::1", 30007));
    int fd = udp_socket(AF_INET);
    report("system-udp-sendto-9441",  0, arrived(sendto_fd(fd, AF_INET, "127.0.0.1", 9441), gossip_rx));
    report("system-udp-sendmsg-9441", 0, arrived(sendmsg_fd(fd, AF_INET, "127.0.0.1", 9441), gossip_rx));
    close(fd);
    s_tcp4[0] = tcp_socket(AF_INET); s_tcp6[0] = tcp_socket(AF_INET6); s_udp4 = udp_socket(AF_INET);
    int rc = on_other_core(system_remote);
    close(s_tcp4[0]); close(s_tcp6[0]); close(s_udp4);
    return rc;
}

static int become_team2(uint32_t svc);

/* eight threads alive at once, so each has a slot of its own and most are on other cores */
static int started, reuse_errno;
static void *tenant_blocker(void *arg) {
    (void)arg;
    __atomic_add_fetch(&started, 1, __ATOMIC_ACQ_REL);
    for (;;) pause();
    return NULL;
}
static void *system_in_reused_slot(void *arg) {
    (void)arg;
    __atomic_add_fetch(&started, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&started, __ATOMIC_ACQUIRE) < 8) sched_yield();
    /* a send, not a connect: its errno is the policy verdict, whatever listens */
    int fd = udp_socket(AF_INET);
    int e = sendto_fd(fd, AF_INET, "127.0.0.1", 9441);
    close(fd);
    printf("INFO reused slot thread cpu=%d errno=%d\n", cpu(), e);
    if (e) __atomic_store_n(&reuse_errno, e, __ATOMIC_RELEASE);
    return NULL;
}
static int slot_reuse(void) {
    pid_t p = fork();
    if (p == 0) {
        if (become_team2(7)) _exit(SETUP_FAILED);
        pthread_t t[8];
        for (int i = 0; i < 8; i++) if (pthread_create(&t[i], NULL, tenant_blocker, NULL)) _exit(SETUP_FAILED);
        while (__atomic_load_n(&started, __ATOMIC_ACQUIRE) < 8) sched_yield();
        _exit(0); /* exit_group: the threads die where they are */
    }
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st)) { printf("SETUP blockers status=%d\n", st); return 3; }
    pthread_t t[8];
    for (int i = 0; i < 8; i++) if (pthread_create(&t[i], NULL, system_in_reused_slot, NULL)) return 3;
    for (int i = 0; i < 8; i++) pthread_join(t[i], NULL);
    report("system-threads-in-dead-tenant-slots", 0, reuse_errno);
    return 0;
}

/* A tenant calls exit_group while its other threads wait for this core to run their
 * refused calls on another: the call of a dying thread must not be judged as the system's. */
#define RACERS 6
static int r_tcp[RACERS + 1][2], r_udp[RACERS + 1];
static int racing, exiter;
static unsigned exit_delay_us;

static uint64_t now_us(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000 + t.tv_nsec / 1000;
}
static void race(int i) {
    __atomic_add_fetch(&racing, 1, __ATOMIC_ACQ_REL);
    if (i == exiter) {
        while (__atomic_load_n(&racing, __ATOMIC_ACQUIRE) <= RACERS) sched_yield();
        uint64_t end = now_us() + exit_delay_us;
        while (now_us() < end) {}
        _exit(0);
    }
    for (;;) {
        conn4_fd(r_tcp[i][0], "127.0.0.1", 9442);
        sendto_fd(r_udp[i], AF_INET, "127.0.0.1", 9441);
        conn4_fd(r_tcp[i][1], "100.64.0.10", 8080);
        sendto_fd(r_udp[i], AF_INET, "100.64.0.10", 8080);
    }
}
static void *racer(void *arg) { race((int)(intptr_t)arg); return NULL; }

static int lfd[3];
static int drain(void) {
    int n = 0, fd;
    char b[8];
    for (int i = 0; i < 3; i++) while ((fd = accept(lfd[i], NULL, NULL)) >= 0) { close(fd); n++; }
    while (recv(gossip_rx, b, sizeof b, MSG_DONTWAIT) > 0) n++;
    while (recv(vip_rx, b, sizeof b, MSG_DONTWAIT) > 0) n++;
    return n;
}
static int exit_race(void) {
    for (int i = 0; i < 3; i++) fcntl(lfd[i], F_SETFL, O_NONBLOCK);
    drain();
    uint64_t end = now_us() + 12000000;
    int rounds = 0;
    for (; rounds < 600 && now_us() < end; rounds++) {
        exit_delay_us = rounds * 137 % 3000;
        pid_t p = fork();
        if (p == 0) {
            if (become_team2(7)) _exit(SETUP_FAILED);
            for (int i = 0; i <= RACERS; i++) {
                r_tcp[i][0] = tcp_socket(AF_INET); r_tcp[i][1] = tcp_socket(AF_INET);
                r_udp[i] = udp_socket(AF_INET);
            }
            /* the main thread and a worker take turns to be the one that exits */
            exiter = rounds % 2 ? RACERS : 0;
            pthread_t t;
            for (int i = 0; i < RACERS; i++) if (pthread_create(&t, NULL, racer, (void *)(intptr_t)i)) _exit(SETUP_FAILED);
            race(RACERS);
        }
        int st = 0; waitpid(p, &st, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st)) { printf("SETUP race round %d status=%d\n", rounds, st); return 3; }
    }
    usleep(200000);
    printf("INFO exit race rounds=%d\n", rounds);
    report("exit-race-nothing-arrived", 0, drain());
    return 0;
}

static int listen_on(int fam, int port) {
    int fd = socket(fam, SOCK_STREAM, 0), rc;
    if (fam == AF_INET) {
        struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(port) };
        rc = bind(fd, (void *)&a, sizeof a);
    } else {
        struct sockaddr_in6 a = { .sin6_family = AF_INET6, .sin6_port = htons(port), .sin6_addr = in6addr_any };
        rc = bind(fd, (void *)&a, sizeof a);
    }
    if (rc || listen(fd, 64)) { printf("SETUP listen %d errno=%d\n", port, errno); exit(3); }
    return fd;
}

static uint32_t svc_vip;   /* the virtual address of the next become_service, 0 for none */
static int become_service(uint32_t svc, uint16_t own_port) {
    unsigned char x[36] = {0};
    uint32_t gen = 1, uid = 21001; uint16_t tasks = 64, iso = 7, team = 2;
    memcpy(x + 8, &svc_vip, 4);
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4); memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 14, &own_port, 2);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2); memcpy(x + 34, &team, 2);
    if (syscall(NR_SET_SVC, SVC_EXT_MAGIC, x, 36, 0, 0)) { printf("SETUP svc errno=%d\n", errno); return SETUP_FAILED; }
    syscall(NR_DROP_CAPS, ~0UL);
    return 0;
}
static int become_team2(uint32_t svc) { return become_service(svc, 0); }

/* SVC_ISO_NET limits a service to its own port. A bind on a socket of another core is
 * run by that core, which must judge the caller, not only the leader's sockets. */
#define OWN_PORT     7000
#define FOREIGN_PORT 5555
#define RACE_SOCKS   64
static int far4[RACE_SOCKS], far6[RACE_SOCKS], far_nl, far_own[2], far_foreign[2], near4, near6;

static int bind_port(int fd, int fam, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(fam, fam == AF_INET ? "0.0.0.0" : "::", port, &a);
    return bind(fd, (void *)&a, l) ? errno : 0;
}
static int port_of(int fd) {
    struct sockaddr_in6 a = {0}; /* sin_port and sin6_port are at the same offset */
    socklen_t l = sizeof a;
    return getsockname(fd, (void *)&a, &l) ? -1 : ntohs(a.sin6_port);
}
static void make_far_sockets(void) {
    for (int i = 0; i < RACE_SOCKS; i++) { far4[i] = tcp_socket(AF_INET); far6[i] = tcp_socket(AF_INET6); }
    far_nl = socket(16 /* AF_NETLINK */, SOCK_RAW, 0);
    far_own[0] = tcp_socket(AF_INET); far_own[1] = tcp_socket(AF_INET6);
    far_foreign[0] = tcp_socket(AF_INET); far_foreign[1] = tcp_socket(AF_INET6);
}
/* sockets of the leader's core, bound from another */
static void bind_near_from_far(void) {
    report("bind-proxied-v4-foreign", EACCES, bind_port(near4, AF_INET, FOREIGN_PORT));
    report("bind-proxied-v6-foreign", EACCES, bind_port(near6, AF_INET6, FOREIGN_PORT));
}

static struct sockaddr_storage flip_addr;
static volatile int flip_stop;
static void *flipper(void *arg) {
    (void)arg;
    volatile uint16_t *port = &((struct sockaddr_in6 *)&flip_addr)->sin6_port;
    while (!__atomic_load_n(&flip_stop, __ATOMIC_ACQUIRE)) {
        for (int i = 0; i < 64; i++) { *port = 0; *port = htons(FOREIGN_PORT); }
    }
    return NULL;
}
/* 0 and FOREIGN_PORT alternate in the address: no socket may end up on FOREIGN_PORT */
static void bind_race(const char *name, int fam, int *socks) {
    socklen_t len = addr_of(fam, fam == AF_INET ? "0.0.0.0" : "::", 0, &flip_addr);
    int hits = 0, allowed = 0, denied = 0;
    flip_stop = 0;
    pthread_t t[3];
    for (int i = 0; i < 3; i++) if (pthread_create(&t[i], NULL, flipper, NULL)) { printf("SETUP flipper\n"); exit(3); }
    for (int i = 0; i < RACE_SOCKS; i++) {
        if (bind(socks[i], (void *)&flip_addr, len)) { if (errno == EACCES) denied++; }
        else if (port_of(socks[i]) == FOREIGN_PORT) hits++;
        else allowed++;
        close(socks[i]);
    }
    __atomic_store_n(&flip_stop, 1, __ATOMIC_RELEASE);
    for (int i = 0; i < 3; i++) pthread_join(t[i], NULL);
    printf("INFO %s ephemeral=%d denied=%d foreign=%d\n", name, allowed, denied, hits);
    report(name, 0, hits);
}

static int bind_iso(void) {
    if (become_service(8, OWN_PORT)) return SETUP_FAILED;
    int f4 = tcp_socket(AF_INET), f6 = tcp_socket(AF_INET6);
    report("bind-main-v4-foreign", EACCES, bind_port(f4, AF_INET, FOREIGN_PORT));
    report("bind-main-v6-foreign", EACCES, bind_port(f6, AF_INET6, FOREIGN_PORT));
    close(f4); close(f6);
    near4 = tcp_socket(AF_INET); near6 = tcp_socket(AF_INET6);
    if (on_other_core(bind_near_from_far)) return SETUP_FAILED;
    if (on_other_core(make_far_sockets)) return SETUP_FAILED;
    printf("INFO bind: leader cpu=%d\n", cpu());
    /* sockets of another core than the leader's, bound from the leader's */
    report("bind-far-v4-foreign", EACCES, bind_port(far_foreign[0], AF_INET, FOREIGN_PORT));
    report("bind-far-v6-foreign", EACCES, bind_port(far_foreign[1], AF_INET6, FOREIGN_PORT));
    report("bind-far-v4-own", 0, bind_port(far_own[0], AF_INET, OWN_PORT));
    report("bind-far-v4-own-port", OWN_PORT, port_of(far_own[0]));
    close(far_own[0]);
    report("bind-far-v6-own", 0, bind_port(far_own[1], AF_INET6, OWN_PORT));
    close(far_own[1]);
    struct { uint16_t family, pad; uint32_t pid, groups; } nl = { .family = 16 };
    report("bind-far-netlink", 0, bind(far_nl, (void *)&nl, sizeof nl) ? errno : 0);
    socklen_t l = sizeof nl;
    getsockname(far_nl, (void *)&nl, &l);
    report("bind-far-netlink-pid", getpid(), (int)nl.pid);
    bind_race("bind-race-far-v4-foreign-hits", AF_INET, far4);
    bind_race("bind-race-far-v6-foreign-hits", AF_INET6, far6);
    return bad > 100 ? 100 : bad;
}

/* A service with a virtual address: a socket it binds answers by that name, whichever
 * core the caller and the socket are on. */
#define LW_VIP 0x64400014u     /* 100.64.0.20 */
static int lw_near, lw_far;
static int has_vip_name(int fd) {
    struct sockaddr_in a = {0};
    socklen_t l = sizeof a;
    if (getsockname(fd, (void *)&a, &l)) return 0;
    return ntohl(a.sin_addr.s_addr) == LW_VIP && ntohs(a.sin_port) == OWN_PORT;
}
static void lw_bind_near_from_far(void) {
    report("lw-bind-proxied", 0, bind_port(lw_near, AF_INET, OWN_PORT));
}
static void lw_socket_far(void) { lw_far = tcp_socket(AF_INET); }
static int lw_bind(void) {
    svc_vip = LW_VIP;
    if (become_service(9, OWN_PORT)) return SETUP_FAILED;
    int fd = tcp_socket(AF_INET);
    report("lw-bind-main", 0, bind_port(fd, AF_INET, OWN_PORT));
    report("lw-bind-main-name", 1, has_vip_name(fd));
    close(fd);
    lw_near = tcp_socket(AF_INET);
    if (on_other_core(lw_bind_near_from_far)) return SETUP_FAILED;
    report("lw-bind-proxied-name", 1, has_vip_name(lw_near));
    close(lw_near);
    if (on_other_core(lw_socket_far)) return SETUP_FAILED;
    report("lw-bind-far", 0, bind_port(lw_far, AF_INET, OWN_PORT));
    report("lw-bind-far-name", 1, has_vip_name(lw_far));
    close(lw_far);
    return bad > 100 ? 100 : bad;
}

/* a team with no service id is a tenant too, also in a thread spawned on another core */
static void team_only_remote(void) {
    report("team-only-remote-v4-mgmt-9442", EACCES, conn4("127.0.0.1", 9442));
}
static int team_only(void) {
    if (become_team2(0) || on_other_core(team_only_remote)) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}

static int tenant(void) {
    if (become_team2(7)) return SETUP_FAILED;

    report("main-v4-mgmt-9442",       EACCES, conn4("127.0.0.1", 9442));
    report("main-v4-wire-30007",      EACCES, conn4("127.0.0.1", 30007));
    report("main-v4-denied-vip",      EACCES, conn4("100.64.0.10", 8080));
    report("main-v4-allowed-vip",     0,      conn4("100.64.0.11", 8080));
    report("main-v6mapped-wire-30007", EACCES, conn6("::ffff:127.0.0.1", 30007));
    report("main-v6-wire-30007",      EACCES, conn6("::1", 30007));
    report("main-v6-mgmt-9440",       EACCES, conn6("::1", 9440));

    s_udp4 = udp_socket(AF_INET);
    s_udp6 = udp_socket(AF_INET6);
    report("main-udp-sendto-9441",     EACCES, sendto_fd(s_udp4, AF_INET, "127.0.0.1", 9441));
    report("main-udp-sendmsg-9441",    EACCES, sendmsg_fd(s_udp4, AF_INET, "127.0.0.1", 9441));
    report("main-udp-v6-sendto-9441",  EACCES, sendto_fd(s_udp6, AF_INET6, "::1", 9441));
    report("main-udp-v6-sendmsg-9441", EACCES, sendmsg_fd(s_udp6, AF_INET6, "::1", 9441));
    report("main-udp-v6mapped-9441",   EACCES, sendto_fd(s_udp6, AF_INET6, "::ffff:127.0.0.1", 9441));
    report("main-udp-denied-vip",      EACCES, sendto_fd(s_udp4, AF_INET, "100.64.0.10", 8080));
    report("main-udp-vip-sendto",      0,      arrived(sendto_fd(s_udp4, AF_INET, "100.64.0.11", 8080), vip_rx));
    report("main-udp-vip-sendmsg",     0,      arrived(sendmsg_fd(s_udp4, AF_INET, "100.64.0.11", 8080), vip_rx));
    /* the stored destination is the resolved wire port: it must not be judged again */
    int c4 = udp_socket(AF_INET), c6 = udp_socket(AF_INET6);
    report("main-udp-connect-vip",     0,      conn4_fd(c4, "100.64.0.11", 8080));
    report("main-udp6-connect-vip",    0,      conn6_fd(c6, "::ffff:100.64.0.11", 8080));
    connected_sends("main-udp-connected", c4);
    connected_sends("main-udp6-connected", c6);

    for (int i = 0; i < 4; i++) s_tcp4[i] = tcp_socket(AF_INET);
    for (int i = 0; i < 2; i++) s_tcp6[i] = tcp_socket(AF_INET6);
    s_udpvip = c4;
    s_udpconn = udp_socket(AF_INET);
    if (on_other_core(tenant_remote)) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}

/* ---- every core ---------------------------------------------------------- */
#define NCPU 4
#define EVERY_THREADS 16
/* One thread on every core runs `every_body`. */
static void (*every_body)(int);
static int every_started, every_claimed[NCPU];
static pthread_t every_t[EVERY_THREADS];
static void *every_thread(void *arg) {
    (void)arg;
    __atomic_add_fetch(&every_started, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&every_started, __ATOMIC_ACQUIRE) < EVERY_THREADS) sched_yield();
    int c = cpu();
    if (c >= 0 && c < NCPU && !__atomic_exchange_n(&every_claimed[c], 1, __ATOMIC_ACQ_REL)) every_body(c);
    return NULL;
}
static void on_every_core(void (*body)(int)) {
    every_body = body; every_started = 0;
    memset(every_claimed, 0, sizeof every_claimed);
    for (int i = 0; i < EVERY_THREADS; i++)
        if (pthread_create(&every_t[i], NULL, every_thread, NULL)) { printf("SETUP pthread\n"); exit(3); }
    for (int i = 0; i < EVERY_THREADS; i++) pthread_join(every_t[i], NULL);
    for (int c = 0; c < NCPU; c++)
        if (!every_claimed[c]) { printf("SETUP no thread on cpu %d\n", c); exit(3); }
}

static void report_at(const char *what, int c, int want, int got) {
    char name[64];
    snprintf(name, sizeof name, "cpu%d-%s", c, what);
    report(name, want, got);
}

/* A core that runs out of tasks must still know the listeners of the other cores. */
static void loopback_first(int c) { report_at("loopback-9442", c, 0, conn4("127.0.0.1", 9442)); }
static void loopback_again(int c) { report_at("loopback-9442-after-idle", c, 0, conn4("127.0.0.1", 9442)); }
static void loopback_after_idle(void) {
    on_every_core(loopback_first);
    usleep(100000);
    on_every_core(loopback_again);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    lfd[0] = listen_on(AF_INET, 9442);
    lfd[1] = listen_on(AF_INET6, 9440);
    lfd[2] = listen_on(AF_INET6, 30007);
    gossip_rx = udp_socket(AF_INET);
    struct sockaddr_in ua = { .sin_family = AF_INET, .sin_port = htons(9441) };
    if (bind(gossip_rx, (void *)&ua, sizeof ua)) { printf("SETUP bind 9441 errno=%d\n", errno); return 3; }
    vip_rx = udp_socket(AF_INET);
    ua.sin_port = htons(30007);
    if (bind(vip_rx, (void *)&ua, sizeof ua)) { printf("SETUP bind 30007 errno=%d\n", errno); return 3; }

    struct vip v[2] = {
        { 0x6440000a, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x3 },  /* teams 0,1 */
        { 0x6440000b, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 },  /* teams 0,1,2 */
    };
    long rc = syscall(NR_SET_VIP, v, 2);
    printf("INFO parent cpu=%d set_vip=%ld\n", cpu(), rc);
    if (system_cases()) return 3;
    /* team_only goes first: a dead thread leaves its ServiceCtx in the slot, so a later
     * one there would pass without having been given its own */
    int (*children[4])(void) = { team_only, tenant, bind_iso, lw_bind };
    for (int i = 0; i < 4; i++) {
        int before = bad;
        pid_t p = fork();
        if (p == 0) { bad = 0; _exit(children[i]()); }
        int st = 0; waitpid(p, &st, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP child %d status=%d\n", i, st); return 3; }
        bad = before + WEXITSTATUS(st);
    }
    char b[8]; int n = recv(gossip_rx, b, sizeof b, MSG_DONTWAIT);
    report("gossip-got-nothing-from-tenant", 0, n > 0 ? n : 0);
    if (slot_reuse() || exit_race()) return 3;
    loopback_after_idle();
    printf("PROBE_DONE mismatches=%d\n", bad);
    return 0;
}
"""


def syscall_nr(name: str) -> str:
    for f in sorted((e2e.KERNEL_POC / "kernel").glob("*.lxl")):
        m = re.search(rf"const {name}: *u64 *= *(\d+)", f.read_text())
        if m:
            return m.group(1)
    raise RuntimeError(f"no syscall number for {name}")


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-lexnet-") as td:
        tmp = Path(td)
        kbuild = Path(os.environ["LEXNET_KBUILD"]) if "LEXNET_KBUILD" in os.environ else tlang.build_kernel_and_lexfsd(tmp)
        iso_root = tmp / "iso_root"
        boot = iso_root / "boot"
        boot.mkdir(parents=True)
        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot / "kernel.elf")
        src = PROBE_C
        for tag, name in (("DROP_CAPS", "SYS_LEXELL_DROP_CAPS"), ("SET_VIP", "SYS_LEXELL_SET_VIP_TABLE"),
                          ("SET_SVC", "SYS_LEXELL_SET_SERVICE_CTX")):
            src = src.replace(f"@{tag}@", syscall_nr(name))
        (tmp / "probe.c").write_text(src)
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
                    "-cdrom", str(iso)], stdin=subprocess.DEVNULL, stdout=out, stderr=out, timeout=90).returncode
            except subprocess.TimeoutExpired:
                rc = "timeout"
        log = serial.read_text(errors="replace").replace("\r", "")
        for line in log.splitlines():
            if line.startswith(("CASE ", "INFO ", "SETUP ", "PROBE_DONE")):
                print("  " + line)
        m = re.search(r"PROBE_DONE mismatches=(\d+)", log)
        if not m:
            raise RuntimeError(f"probe did not finish (qemu rc={rc})\n{log[-4000:]}")
        if m.group(1) != "0":
            raise RuntimeError(f"{m.group(1)} policy cases mismatched")
        print("PASS test_lexnet_policy")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
