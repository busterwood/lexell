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
The VIP table is one for all cores: published from any core, it answers connects and
sends from every core, on a socket of any core; a revoked route is refused everywhere
once the set call returns; publishers on two cores, also killed ones, leave no core
with another table and no frames behind. The run prints what one publication costs.
A service also listens on the extra ports the table gives its slot (extra_ports): at its
own localhost, and for all addresses or its virtual one, where the routes for those ports
admit the same callers as its main port. Not on the node's own address.
A table of external addresses, once in place, limits what a service with rules sends out of
the cluster from any core; a malformed one is refused, and replacing it opens no gap.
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
#include <net/if.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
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
static int bind_port(int fd, int fam, int port);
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
    report("proxied-udp-sendto-9445", EACCES, sendto_fd(s_udp4, AF_INET, "10.0.2.2", 9445));
    report("proxied-udp-sendmsg-9445", EACCES, sendmsg_fd(s_udp4, AF_INET, "10.0.2.2", 9445));
    report("proxied-udp-v6-sendto-9445", EACCES, sendto_fd(s_udp6, AF_INET6, "::ffff:10.0.2.2", 9445));
    report("proxied-udp-vip-to-9445", EACCES, sendto_fd(s_udp4, AF_INET, "100.64.0.12", 8080));
    report("proxied-udp-connect-9445", EACCES, conn4_fd(s_udpconn, "10.0.2.2", 9445));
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
    report("system-v4-ingress-9443-closed", ECONNREFUSED, conn4("127.0.0.1", 9443));
    {
        int t = tcp_socket(AF_INET);
        report("system-bind-9444", 0, bind_port(t, AF_INET, 9444));
        close(t);
        int u = udp_socket(AF_INET);
        report("system-udp-bind-9445", 0, bind_port(u, AF_INET, 9445));
        report("system-udp-sendto-9445", 0, sendto_fd(u, AF_INET, "127.0.0.1", 9446));
        close(u);
    }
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
static int become_service_ports(uint32_t svc, uint16_t team, uint32_t vip,
                                uint16_t lport, uint16_t aport, uint16_t wport);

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

/* A service whose manifest names LexWire's port, on the wire behind its address or as
 * its own, still does not get it. */
static int bind_wire_9445(void) {
    if (become_service_ports(411, 2, LW_VIP, OWN_PORT, 0, 9445)) return SETUP_FAILED;
    int fd = tcp_socket(AF_INET), u = udp_socket(AF_INET);
    report("lw-wire-9445-tcp", EACCES, bind_port(fd, AF_INET, OWN_PORT));
    report("lw-wire-9445-udp", EACCES, bind_port(u, AF_INET, OWN_PORT));
    close(fd); close(u);
    return bad > 100 ? 100 : bad;
}
static int bind_own_9445(void) {
    if (become_service_ports(412, 2, 0, 9445, 0, 0)) return SETUP_FAILED;
    int u = udp_socket(AF_INET), u6 = udp_socket(AF_INET6), t = tcp_socket(AF_INET);
    report("own-port-9445-udp", EACCES, bind_port(u, AF_INET, 9445));
    report("own-port-9445-udp6", EACCES, bind_port(u6, AF_INET6, 9445));
    report("own-port-9445-tcp", EACCES, bind_port(t, AF_INET, 9445));
    close(u); close(u6); close(t);
    return bad > 100 ? 100 : bad;
}

/* a team with no service id is a tenant too, also in a thread spawned on another core */
static void team_only_remote(void) {
    report("team-only-remote-v4-mgmt-9442", EACCES, conn4("127.0.0.1", 9442));
}
static int team_only(void) {
    if (become_team2(0) || on_other_core(team_only_remote)) return SETUP_FAILED;
    /* this tenant may bind what it likes, but for the ports that cross unsealed */
    static const int shut[6] = { 9440, 9441, 9442, 9443, 9444, 9445 };   /* 9445: LexWire's */
    int denied = 0;
    for (int i = 0; i < 6; i++) {
        int t4 = tcp_socket(AF_INET), t6 = tcp_socket(AF_INET6), d4 = udp_socket(AF_INET);
        denied += bind_port(t4, AF_INET, shut[i]) == EACCES;
        denied += bind_port(t6, AF_INET6, shut[i]) == EACCES;
        denied += bind_port(d4, AF_INET, shut[i]) == EACCES;
        close(t4); close(t6); close(d4);
    }
    report("team-only-bind-unsealed-ports-denied", 18, denied);
    int next = tcp_socket(AF_INET);
    report("team-only-bind-9446", 0, bind_port(next, AF_INET, 9446));
    close(next);
    return bad > 100 ? 100 : bad;
}

/* A socket that was only sent from is in its maker's namespace too, also when a thread of
 * another core than the leader's made it: the answer of the tenant's own server arrives. */
static int port_of(int fd);
static void own_udp_answer(const char *name, int fam) {
    int srv = udp_socket(fam), c = udp_socket(fam);
    if (bind_port(srv, fam, 0)) printf("SETUP answer bind errno=%d\n", errno);
    struct sockaddr_storage from; socklen_t fl = sizeof from;
    char b[8];
    int e = sendto_fd(c, fam, fam == AF_INET ? "127.0.0.1" : "::1", port_of(srv));
    struct pollfd p = { .fd = srv, .events = POLLIN };
    if (!e && poll(&p, 1, 1000) != 1) e = ETIMEDOUT;
    if (!e && recvfrom(srv, b, sizeof b, 0, (void *)&from, &fl) != 4) e = errno;
    if (!e && sendto(srv, "PONG", 4, 0, (void *)&from, fl) != 4) e = errno;
    p.fd = c;
    if (!e && poll(&p, 1, 1000) != 1) e = ETIMEDOUT;
    report(name, 0, e);
    close(srv); close(c);
}
static void udp_answers_far(void) {
    own_udp_answer("udp-answer-off-core-v4", AF_INET);
    own_udp_answer("udp-answer-off-core-v6", AF_INET6);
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
    /* 9443 and 9444 cross between nodes unsealed, as 9440..9442 do: no tenant may use them */
    report("main-v4-ingress-9443",    EACCES, conn4("127.0.0.1", 9443));
    report("main-v6-meshkeys-9444",   EACCES, conn6("::1", 9444));
    {
        int u = udp_socket(AF_INET);
        report("main-udp-sendto-9444", EACCES, sendto_fd(u, AF_INET, "127.0.0.1", 9444));
        close(u);
    }

    /* 9445 is the kernel's: a datagram from 9445 to 9445 is taken for LexWire's */
    report("main-v4-lexwire-9445",    EACCES, conn4("127.0.0.1", 9445));
    report("main-v4-vip-to-9445",     EACCES, conn4("100.64.0.12", 8080));
    {
        int u = udp_socket(AF_INET), u6 = udp_socket(AF_INET6), c = udp_socket(AF_INET);
        report("main-udp-sendto-9445",       EACCES, sendto_fd(u, AF_INET, "127.0.0.1", 9445));
        report("main-udp-sendto-node-9445",  EACCES, sendto_fd(u, AF_INET, "10.0.2.15", 9445));
        report("main-udp-sendto-out-9445",   EACCES, sendto_fd(u, AF_INET, "10.0.2.2", 9445));
        report("main-udp-sendmsg-9445",      EACCES, sendmsg_fd(u, AF_INET, "10.0.2.2", 9445));
        report("main-udp-connect-9445",      EACCES, conn4_fd(c, "10.0.2.2", 9445));
        report("main-udp-v6-sendto-9445",    EACCES, sendto_fd(u6, AF_INET6, "::1", 9445));
        report("main-udp-v6mapped-9445",     EACCES, sendto_fd(u6, AF_INET6, "::ffff:10.0.2.2", 9445));
        report("main-udp-v6mapped-msg-9445", EACCES, sendmsg_fd(u6, AF_INET6, "::ffff:10.0.2.2", 9445));
        report("main-udp-vip-to-9445",       EACCES, sendto_fd(u, AF_INET, "100.64.0.12", 8080));
        close(u); close(u6); close(c);
    }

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
    own_udp_answer("udp-answer-here-v4", AF_INET);
    own_udp_answer("udp-answer-here-v6", AF_INET6);
    if (on_other_core(udp_answers_far)) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}

/* ---- one VIP table for all cores ---------------------------------------- */
#define NCPU 4
#define EVERY_THREADS 16
#define VIP10 "100.64.0.10"
#define VIP11 "100.64.0.11"

/* The target is 127.0.0.1: the node's own address is known to core 0 only, so a process
 * of another core cannot reach it, through a VIP or not. */
static struct vip route(uint32_t ip, uint64_t teams) {
    struct vip v = { ip, 8080, 0, 0x7f000001, 30007, 1, 0, 11, 1, 1000, 1, 0, teams };
    return v;
}
/* The set call, repeated while another publication is still under way. */
static int publish(const struct vip *v, long n) {
    for (int i = 0; i < 1000000; i++) {
        if (!syscall(NR_SET_VIP, v, n, 0L, 0L)) return 0;
        if (errno != EAGAIN) return errno;
        sched_yield();
    }
    return EAGAIN;
}
/* .10 and .11 with these team masks */
static int publish_masks(uint64_t m10, uint64_t m11) {
    struct vip v[2] = { route(0x6440000a, m10), route(0x6440000b, m11) };
    return publish(v, 2);
}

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

static int get_self_ip(char *buf, size_t n) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return -1;
    struct ifreq ifr;
    memset(&ifr, 0, sizeof ifr);
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    int rc = ioctl(fd, SIOCGIFADDR, &ifr);
    close(fd);
    if (rc < 0) return -1;
    struct sockaddr_in *sa = (struct sockaddr_in *)&ifr.ifr_addr;
    if (!inet_ntop(AF_INET, &sa->sin_addr, buf, n)) return -1;
    return 0;
}
static int read_all(int fd, void *buf, size_t n) {
    unsigned char *p = buf;
    while (n > 0) {
        ssize_t k = read(fd, p, n);
        if (k <= 0) return -1;
        p += k; n -= (size_t)k;
    }
    return 0;
}
static int write_all(int fd, const void *buf, size_t n) {
    const unsigned char *p = buf;
    while (n > 0) {
        ssize_t k = write(fd, p, n);
        if (k <= 0) return -1;
        p += k; n -= (size_t)k;
    }
    return 0;
}
static void report_at(const char *what, int c, int want, int got) {
    char name[64];
    snprintf(name, sizeof name, "cpu%d-%s", c, what);
    report(name, want, got);
}

/* Spawn a team-2 child process with one worker thread verified on each of CPUs 0..3.
 * Since local VIPs stay on the calling core (dst4NeedsRelocToNic), each thread exercises
 * its own core's CoreNet.vipTablePhys directly. */
static volatile int core_thr_started, core_thr_claimed[NCPU], core_thr_mask;
static void (*core_thr_body)(int);
static void *core_thr_fn(void *arg) {
    (void)arg;
    __atomic_add_fetch(&core_thr_started, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&core_thr_started, __ATOMIC_ACQUIRE) < EVERY_THREADS) sched_yield();
    int c = cpu();
    if (c >= 0 && c < NCPU && !__atomic_exchange_n(&core_thr_claimed[c], 1, __ATOMIC_ACQ_REL)) {
        __atomic_or_fetch(&core_thr_mask, 1 << c, __ATOMIC_ACQ_REL);
        core_thr_body(c);
    }
    return NULL;
}
static pid_t spawn_core_threads_child(const char *what, void (*body)(int)) {
    pid_t p = fork();
    if (p < 0) { printf("SETUP fork %s\n", what); exit(3); }
    if (p == 0) {
        if (become_team2(7)) _exit(SETUP_FAILED);
        core_thr_body = body;
        core_thr_started = 0;
        core_thr_mask = 0;
        memset((void *)core_thr_claimed, 0, sizeof core_thr_claimed);
        pthread_t t[EVERY_THREADS];
        for (int i = 0; i < EVERY_THREADS; i++) {
            if (pthread_create(&t[i], NULL, core_thr_fn, NULL)) { printf("SETUP pthread %s\n", what); _exit(SETUP_FAILED); }
        }
        for (int i = 0; i < EVERY_THREADS; i++) pthread_join(t[i], NULL);
        if (core_thr_mask != ((1 << NCPU) - 1)) {
            printf("SETUP %s mask=0x%x want=0x%x\n", what, core_thr_mask, (1 << NCPU) - 1);
            _exit(SETUP_FAILED);
        }
        _exit(bad > 100 ? 100 : bad);
    }
    return p;
}
static void wait_core_threads_child(pid_t p, const char *what) {
    int st = 0;
    if (waitpid(p, &st, 0) != p || !WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) {
        printf("SETUP %s status=%d\n", what, st); exit(3);
    }
    bad += WEXITSTATUS(st);
}

/* What the current table lets this process reach, and what it refuses it. */
static const char *vip_ok, *vip_no;
static int near_ok[NCPU], near_no[NCPU], near_udp[NCPU];   /* sockets of the parent's core */
static int far_ok[NCPU], far_no[NCPU], far_udp[NCPU];      /* sockets made by threads of every core */

static void vip_own_calls_at(int c, const char *ok, const char *no) {
    report_at("own-allowed", c, 0, conn4(ok, 8080));
    report_at("own-denied", c, EACCES, conn4(no, 8080));
    int u = udp_socket(AF_INET);
    report_at("own-udp-sendto", c, 0, sendto_fd(u, AF_INET, ok, 8080));
    report_at("own-udp-sendmsg", c, 0, sendmsg_fd(u, AF_INET, ok, 8080));
    report_at("own-udp-denied", c, EACCES, sendto_fd(u, AF_INET, no, 8080));
    close(u);
}
static void vip_shared_calls_from(int c) {
    report_at("shared-allowed", c, 0, conn4_fd(near_ok[c], vip_ok, 8080));
    report_at("shared-denied", c, EACCES, conn4_fd(near_no[c], vip_no, 8080));
    report_at("shared-udp-sendto", c, 0, sendto_fd(near_udp[c], AF_INET, vip_ok, 8080));
    report_at("shared-udp-sendmsg", c, 0, sendmsg_fd(near_udp[c], AF_INET, vip_ok, 8080));
    report_at("shared-udp-denied", c, EACCES, sendto_fd(near_udp[c], AF_INET, vip_no, 8080));
}
static void make_sockets_here(int c) {
    far_ok[c] = tcp_socket(AF_INET); far_no[c] = tcp_socket(AF_INET); far_udp[c] = udp_socket(AF_INET);
}
/* a tenant of team 2: every core, with its own sockets and with sockets of other cores */
static void vip_own_calls_here(int c) {
    vip_own_calls_at(c, vip_ok, vip_no);
}
static int vip_tenant(void) {
    if (become_team2(7)) return SETUP_FAILED;
    on_every_core(vip_own_calls_here);
    for (int c = 0; c < NCPU; c++) {
        near_ok[c] = tcp_socket(AF_INET); near_no[c] = tcp_socket(AF_INET); near_udp[c] = udp_socket(AF_INET);
    }
    on_every_core(vip_shared_calls_from);
    on_every_core(make_sockets_here);
    for (int c = 0; c < NCPU; c++) {
        report_at("socket-used-elsewhere-allowed", c, 0, conn4_fd(far_ok[c], vip_ok, 8080));
        report_at("socket-used-elsewhere-denied", c, EACCES, conn4_fd(far_no[c], vip_no, 8080));
        report_at("socket-used-elsewhere-udp", c, 0, sendto_fd(far_udp[c], AF_INET, vip_ok, 8080));
    }
    return bad > 100 ? 100 : bad;
}
static void run_child(const char *what, int (*body)(void)) {
    int before = bad;
    pid_t p = fork();
    if (p == 0) { bad = 0; _exit(body()); }
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP %s status=%d\n", what, st); exit(3); }
    bad = before + WEXITSTATUS(st);
}

static uint64_t set_mask10, set_mask11;
static int set_rc;
static void publish_there(void) {
    set_rc = publish_masks(set_mask10, set_mask11);
    printf("INFO published from cpu=%d rc=%d\n", cpu(), set_rc);
}

/* Takes the connections and datagrams that the VIPs led to, so no queue fills. */
static void drain_vip_listeners(void) {
    int fd;
    char b[8];
    fcntl(lfd[2], F_SETFL, O_NONBLOCK);
    while ((fd = accept(lfd[2], NULL, NULL)) >= 0) close(fd);
    while (recv(vip_rx, b, sizeof b, MSG_DONTWAIT) > 0) {}
}

/* Revocation: every core calls as soon as the set call has returned. */
#define REV_ROUNDS 30
static int go_pipe[NCPU][2], answer_pipe[NCPU][2];
static int order_pipe[2], done_pipe[2];
static const int rev_want[3] = { 0, ECONNREFUSED, EACCES };  /* allowed, route gone, team struck */
static void rev_caller_thr(int c) {
    int u = udp_socket(AF_INET);
    unsigned char r, wrong;
    while (read_all(go_pipe[c][0], &r, 1) == 0 && r) {
        int want = rev_want[r % 3];
        int sent = sendto_fd(u, AF_INET, VIP11, 8080);
        int conn = conn4(VIP11, 8080);
        wrong = sent != want || conn != want;
        if (wrong) printf("INFO revocation round=%d cpu=%d want=%d sendto=%d connect=%d\n", r, c, want, sent, conn);
        if (write_all(answer_pipe[c][1], &wrong, 1) != 0) break;
    }
    close(u);
}
/* A publisher thread on a non-0 core that publishes what it is told to. */
struct order { unsigned char teams11, count, stop; };
static int publish_revocation(struct order o) {
    struct vip v[2] = { route(0x6440000a, 0x3), route(0x6440000b, o.teams11) };
    return publish(v, o.count);
}
static volatile int pub_started, pub_claimed, pub_cpu = -1;
static void *publisher_thr(void *arg) {
    (void)arg;
    __atomic_add_fetch(&pub_started, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&pub_started, __ATOMIC_ACQUIRE) < EVERY_THREADS) sched_yield();
    int c = cpu();
    if (c == 0 || __atomic_exchange_n(&pub_claimed, 1, __ATOMIC_ACQ_REL)) return NULL;
    __atomic_store_n(&pub_cpu, c, __ATOMIC_RELEASE);
    printf("INFO revocation published from cpu=%d\n", c);
    struct order o;
    while (read_all(order_pipe[0], &o, sizeof o) == 0 && !o.stop) {
        int rc = publish_revocation(o);
        if (write_all(done_pipe[1], &rc, sizeof rc) != 0) break;
    }
    return NULL;
}
/* from core 0, or through a publisher thread verified on cpu() != 0 */
static void revocation(int remote_pub) {
    for (int c = 0; c < NCPU; c++)
        if (pipe(go_pipe[c]) || pipe(answer_pipe[c])) { printf("SETUP pipe\n"); exit(3); }
    pid_t callers = spawn_core_threads_child("rev-callers", rev_caller_thr);
    pthread_t pub_t[EVERY_THREADS];
    if (remote_pub) {
        if (pipe(order_pipe) || pipe(done_pipe)) { printf("SETUP pipe\n"); exit(3); }
        pub_started = 0; pub_claimed = 0; pub_cpu = -1;
        for (int i = 0; i < EVERY_THREADS; i++)
            if (pthread_create(&pub_t[i], NULL, publisher_thr, NULL)) { printf("SETUP pub pthread\n"); exit(3); }
        while (__atomic_load_n(&pub_cpu, __ATOMIC_ACQUIRE) <= 0) sched_yield();
        report("revocation-publisher-ap-core", 1, pub_cpu > 0 ? 1 : 0);
    }
    int wrong = 0;
    for (unsigned char r = 1; r <= REV_ROUNDS; r++) {
        struct order o = { r % 3 == 2 ? 0x2 : 0x7, r % 3 == 1 ? 1 : 2, 0 };
        int rc = -1;
        if (!remote_pub) rc = publish_revocation(o);
        else if (write_all(order_pipe[1], &o, sizeof o) != 0 || read_all(done_pipe[0], &rc, sizeof rc) != 0) exit(3);
        if (rc) { printf("INFO revocation publish rc=%d\n", rc); wrong++; }
        for (int c = 0; c < NCPU; c++) if (write_all(go_pipe[c][1], &r, 1) != 0) exit(3);
        for (int c = 0; c < NCPU; c++) {
            unsigned char w = 1;
            if (read_all(answer_pipe[c][0], &w, 1) != 0) w = 1;
            wrong += w;
        }
        drain_vip_listeners();
    }
    unsigned char stop = 0;
    for (int c = 0; c < NCPU; c++) if (write_all(go_pipe[c][1], &stop, 1) != 0) exit(3);
    wait_core_threads_child(callers, "rev-callers");
    if (remote_pub) {
        struct order o = { 0, 0, 1 };
        if (write_all(order_pipe[1], &o, sizeof o) != 0) exit(3);
        for (int i = 0; i < EVERY_THREADS; i++) pthread_join(pub_t[i], NULL);
        close(order_pipe[0]); close(order_pipe[1]); close(done_pipe[0]); close(done_pipe[1]);
    }
    for (int c = 0; c < NCPU; c++)
        for (int i = 0; i < 2; i++) { close(go_pipe[c][i]); close(answer_pipe[c][i]); }
    report(remote_pub ? "revocation-remote-wrong-answers" : "revocation-wrong-answers", 0, wrong);
}

/* Two publishers swap tables that agree about .10 and .11 while every core calls. */
#define SWAPS 200
static int swappers_left, swap_failed, swap_wrong;
static void *swapper(void *arg) {
    int which = (int)(intptr_t)arg;
    struct vip v[3] = { route(0x6440000a, 0x2), route(0x6440000b, 0x7), route(0x6440000d, 0x1) };
    printf("INFO swapper %d cpu=%d\n", which, cpu());
    for (int i = 0; i < SWAPS; i++) {
        int rc = publish(v, (i + which) % 2 ? 3 : 2);
        if (rc) { printf("INFO swap publish rc=%d\n", rc); __atomic_add_fetch(&swap_failed, 1, __ATOMIC_RELAXED); }
    }
    __atomic_sub_fetch(&swappers_left, 1, __ATOMIC_ACQ_REL);
    return NULL;
}
/* calls in bursts, when told to */
static void swap_caller_thr(int c) {
    int u = udp_socket(AF_INET);
    unsigned char go, wrong;
    while (read_all(go_pipe[c][0], &go, 1) == 0 && go) {
        wrong = 0;
        for (int i = 0; i < 16; i++) {
            int ok = sendto_fd(u, AF_INET, VIP11, 8080), no = sendto_fd(u, AF_INET, VIP10, 8080);
            int conn = i ? 0 : conn4(VIP11, 8080);
            if (ok || no != EACCES || conn) {
                printf("INFO swap cpu=%d allowed=%d denied=%d connect=%d\n", c, ok, no, conn);
                wrong = 1;
            }
        }
        if (write_all(answer_pipe[c][1], &wrong, 1) != 0) break;
    }
    close(u);
}
static void burst(void) {
    unsigned char go = 1;
    for (int c = 0; c < NCPU; c++) if (write_all(go_pipe[c][1], &go, 1) != 0) exit(3);
    for (int c = 0; c < NCPU; c++) {
        unsigned char w = 1;
        if (read_all(answer_pipe[c][0], &w, 1) != 0) w = 1;
        swap_wrong += w;
    }
    drain_vip_listeners();
}
/* A process publishing from two threads dies at a random moment, by exit_group or by
 * SIGKILL. The next publication must get its turn. Their tables answer the callers as
 * those of the swappers do. */
#define KILL_ROUNDS 100
static void *publish_forever(void *arg) {
    (void)arg;
    struct vip v[2] = { route(0x6440000a, 0x2), route(0x6440000b, 0x7) };
    for (;;) syscall(NR_SET_VIP, v, 2, 0L, 0L);
    return NULL;
}
static void spin_us(unsigned us) { uint64_t end = now_us() + us; while (now_us() < end) {} }
static int killed_publishers(void) {
    int failed = 0;
    for (int i = 0; i < KILL_ROUNDS; i++) {
        pid_t p = fork();
        if (p == 0) {
            pthread_t t[2];
            for (int k = 0; k < 2; k++) if (pthread_create(&t[k], NULL, publish_forever, NULL)) _exit(SETUP_FAILED);
            if (i % 2) { spin_us(i * 37 % 1500); _exit(0); }
            for (;;) sleep(3600);
        }
        if (!(i % 2)) { spin_us(i * 53 % 1500); kill(p, SIGKILL); }
        int st = 0; waitpid(p, &st, 0);
        if (WIFEXITED(st) && WEXITSTATUS(st)) { printf("SETUP publisher status=%d\n", st); exit(3); }
        if (publish_masks(0x2, 0x7)) failed++;
    }
    return failed;
}

/* the swaps, with publishers dying among them, then a clear; the callers wait after it */
static void swap_round(void) {
    swappers_left = 2;
    publish_masks(0x2, 0x7);
    pid_t killer = fork();
    if (killer == 0) { int f = killed_publishers(); _exit(f > 100 ? 100 : f); }
    pthread_t t[2];
    for (int i = 0; i < 2; i++) if (pthread_create(&t[i], NULL, swapper, (void *)(intptr_t)i)) exit(3);
    while (__atomic_load_n(&swappers_left, __ATOMIC_ACQUIRE)) burst();
    for (int i = 0; i < 2; i++) pthread_join(t[i], NULL);
    int st = 0;
    while (waitpid(killer, &st, WNOHANG) == 0) burst();
    if (!WIFEXITED(st)) { printf("SETUP killer status=%d\n", st); exit(3); }
    swap_failed += WEXITSTATUS(st);
    swap_failed += publish(NULL, 0) != 0;
    drain_vip_listeners();
}

/* core 0's frames in use: the table's frames are its */
static long core0_pages(void) {
    char buf[4096];
    int fd = open("/proc/cores", O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, sizeof buf - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = 0;
    char *line = strstr(buf, "core=0 ");
    char *p = line ? strstr(line, "live_pages=") : NULL;
    return p ? atol(p + 11) : -1;
}

static void publish_cost(void) {
    uint64_t t0 = now_us();
    int rc = 0;
    for (int i = 0; i < 1000; i++) rc |= publish_masks(0x3, 0x7);
    printf("INFO publication from cpu=%d: %.1f us each rc=%d\n", cpu(), (now_us() - t0) / 1000.0, rc);
}

static void one_table(void) {
    /* targets that every core can reach */
    report("publish-loopback-targets", 0, publish_masks(0x3, 0x7));
    /* published by the parent, then by a thread on another core: other masks each time */
    vip_ok = VIP11; vip_no = VIP10;
    run_child("vip tenant", vip_tenant);
    set_mask10 = 0x7; set_mask11 = 0x3;
    if (on_other_core(publish_there)) exit(3);
    report("publish-from-another-core", 0, set_rc);
    vip_ok = VIP10; vip_no = VIP11;
    run_child("vip tenant after remote publish", vip_tenant);
    report("publish-back", 0, publish_masks(0x3, 0x7));
    drain_vip_listeners();

    revocation(0);
    revocation(2);

    publish_cost();
    if (on_other_core(publish_cost)) exit(3);
    drain_vip_listeners();

    /* The frames of every table must come back. The callers stay all along: what a
     * process on each core costs is in both counts. The first round grows what stays
     * in use, socket and task slabs and buffers; those go on creeping by a few frames
     * a round for some rounds, a table that is left is 32. */
    for (int c = 0; c < NCPU; c++)
        if (pipe(go_pipe[c]) || pipe(answer_pipe[c])) { printf("SETUP pipe\n"); exit(3); }
    publish_masks(0x3, 0x7);
    pid_t swap_callers = spawn_core_threads_child("swap-callers", swap_caller_thr);
    swap_wrong = 0; swap_failed = 0;
    swap_round();
    long before = core0_pages();
    swap_round();
    long after = core0_pages();
    printf("INFO core 0 live_pages before=%ld after=%ld\n", before, after);
    unsigned char stop = 0;
    for (int c = 0; c < NCPU; c++) if (write_all(go_pipe[c][1], &stop, 1) != 0) exit(3);
    wait_core_threads_child(swap_callers, "swap-callers");
    for (int c = 0; c < NCPU; c++)
        for (int i = 0; i < 2; i++) { close(go_pipe[c][i]); close(answer_pipe[c][i]); }
    report("swap-wrong-answers", 0, swap_wrong);
    report("swap-publications-failed", 0, swap_failed);
    long grown = before > 0 && after >= 0 ? after - before : -1;
    report("table-frames-left", 0, grown >= 0 && grown < 32 ? 0 : (int)grown);
    report("publish-restore", 0, publish_masks(0x3, 0x7));
    drain_vip_listeners();
}

/* A core that runs out of tasks must still know the listeners of the other cores. */
static void loopback_first(int c) { report_at("loopback-9442", c, 0, conn4("127.0.0.1", 9442)); }
static void loopback_again(int c) { report_at("loopback-9442-after-idle", c, 0, conn4("127.0.0.1", 9442)); }
static void loopback_after_idle(void) {
    on_every_core(loopback_first);
    usleep(100000);
    on_every_core(loopback_again);
}

/* Test from a non-0 core reaching the node's own IP directly, via VIPs, and an external IP. */
static char test_self_ip[64];
static void ap_own_ip_system(void) {
    int c = cpu();
    printf("INFO ap-own-ip-system cpu=%d self_ip=%s\n", c, test_self_ip);
    report("ap-own-ip-nonzero-core", 1, c != 0 ? 1 : 0);
    char got_ip[64] = {0};
    int grc = get_self_ip(got_ip, sizeof got_ip);
    report("ap-own-ip-siocgifaddr", 0, (grc == 0 && strcmp(got_ip, test_self_ip) == 0) ? 0 : -1);
    report("ap-own-ip-system-direct", 0, conn4(test_self_ip, 30007));
    int ext_e = conn4("10.0.2.2", 1);
    printf("INFO ap-ext-ip-connect errno=%d\n", ext_e);
    report("ap-ext-ip-not-enetunreach", 1, ext_e != ENETUNREACH ? 1 : 0);
}
static void ap_own_ip_tenant(void) {
    report("ap-own-ip-tenant-direct-30007", EACCES, conn4(test_self_ip, 30007));
    report("ap-own-ip-tenant-direct-9442", EACCES, conn4(test_self_ip, 9442));
    report("ap-own-ip-tenant-vip-allowed", 0, conn4(VIP11, 8080));
    report("ap-own-ip-tenant-vip-denied", EACCES, conn4(VIP10, 8080));
    int u = udp_socket(AF_INET);
    report("ap-own-ip-udp-vip-allowed", 0, sendto_fd(u, AF_INET, VIP11, 8080));
    report("ap-own-ip-udp-vip-denied", EACCES, sendto_fd(u, AF_INET, VIP10, 8080));
    close(u);
}
static int exec_own_ip_tenant_child(void) {
    if (become_team2(7)) return SETUP_FAILED;
    if (on_other_core(ap_own_ip_tenant)) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}
static void exec_own_ip_test(void) {
    if (get_self_ip(test_self_ip, sizeof test_self_ip) != 0) {
        printf("SETUP parent SIOCGIFADDR failed errno=%d\n", errno);
        exit(3);
    }
    struct in_addr ina;
    if (inet_pton(AF_INET, test_self_ip, &ina) != 1) exit(3);
    uint32_t self_h = ntohl(ina.s_addr);
    struct vip v[2] = {
        { 0x6440000a, 8080, 0, self_h, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x3 },
        { 0x6440000b, 8080, 0, self_h, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 },
    };
    report("exec-own-ip-publish", 0, publish(v, 2));
    if (on_other_core(ap_own_ip_system)) exit(3);
    run_child("ap-own-ip-tenant", exec_own_ip_tenant_child);
    drain_vip_listeners();
}

/* Multithreaded fork() stress test: concurrent across all cores and mutex-serialized,
 * while main joins all threads (no detach) and reaps every forked child with waitpid. */
static volatile int mtf_started, mtf_claimed[NCPU], mtf_forked;
static pthread_mutex_t mtf_lock = PTHREAD_MUTEX_INITIALIZER;
static int mtf_serial;
static void *mtf_thr(void *arg) {
    (void)arg;
    __atomic_add_fetch(&mtf_started, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&mtf_started, __ATOMIC_ACQUIRE) < EVERY_THREADS) sched_yield();
    int c = cpu();
    if (c >= 0 && c < NCPU && !__atomic_exchange_n(&mtf_claimed[c], 1, __ATOMIC_ACQ_REL)) {
        if (mtf_serial) pthread_mutex_lock(&mtf_lock);
        pid_t p = fork();
        if (p == 0) _exit(0);
        if (mtf_serial) pthread_mutex_unlock(&mtf_lock);
        if (p > 0) __atomic_add_fetch(&mtf_forked, 1, __ATOMIC_RELAXED);
        else __atomic_add_fetch(&bad, 1, __ATOMIC_RELAXED);
    }
    return NULL;
}
/* Regression: AP-core threads writing oldset/cpu via rt_sigprocmask & getcpu onto their
 * stack right after fork() while exiting must never corrupt the child's COW stack page
 * (which previously upgraded the shared frame in-place on the non-owner core). */
static volatile int mtf_cow_ready, mtf_cow_go;
static volatile uint64_t *mtf_cow_ptrs[EVERY_THREADS];
static void *mtf_cow_thr(void *arg) {
    int id = (int)(intptr_t)arg;
    volatile uint64_t stack_guard = 0x5a5a5a5a00000000ULL ^ (uint64_t)id;
    mtf_cow_ptrs[id] = &stack_guard;
    __atomic_add_fetch(&mtf_cow_ready, 1, __ATOMIC_ACQ_REL);
    while (!__atomic_load_n(&mtf_cow_go, __ATOMIC_ACQUIRE)) sched_yield();
    uint64_t oldset = 0;
    unsigned cur_cpu = 0, cur_node = 0;
    syscall(SYS_rt_sigprocmask, 0 /* SIG_BLOCK */, NULL, &oldset, 8);
    syscall(SYS_getcpu, &cur_cpu, &cur_node, NULL);
    if (stack_guard != (0x5a5a5a5a00000000ULL ^ (uint64_t)id))
        __atomic_add_fetch(&bad, 1, __ATOMIC_RELAXED);
    return NULL;
}
static void mt_fork_cow_sigmask(void) {
    int ok = 0, rounds = 10;
    for (int r = 0; r < rounds; r++) {
        pthread_t t[EVERY_THREADS];
        mtf_cow_ready = 0;
        mtf_cow_go = 0;
        for (int i = 0; i < EVERY_THREADS; i++) mtf_cow_ptrs[i] = NULL;
        for (int i = 0; i < EVERY_THREADS; i++) {
            if (pthread_create(&t[i], NULL, mtf_cow_thr, (void *)(intptr_t)i)) {
                printf("SETUP mtf_cow pthread\n"); exit(3);
            }
        }
        while (__atomic_load_n(&mtf_cow_ready, __ATOMIC_ACQUIRE) < EVERY_THREADS) sched_yield();
        pid_t p = fork();
        if (p == 0) {
            /* Verify none of the parent threads' exiting rt_sigprocmask/getcpu/pthread_exit
             * writes leaked into the child's COW view of their stacks. */
            int corrupt = 0;
            for (int i = 0; i < EVERY_THREADS; i++) {
                uint64_t exp = 0x5a5a5a5a00000000ULL ^ (uint64_t)i;
                if (!mtf_cow_ptrs[i] || *mtf_cow_ptrs[i] != exp) corrupt++;
            }
            _exit(corrupt ? 7 : 0);
        }
        __atomic_store_n(&mtf_cow_go, 1, __ATOMIC_RELEASE);
        for (int i = 0; i < EVERY_THREADS; i++) pthread_join(t[i], NULL);
        if (p > 0) {
            int st = 0;
            if (waitpid(p, &st, 0) == p && WIFEXITED(st) && WEXITSTATUS(st) == 0) ok++;
        }
    }
    report("mt-fork-cow-sigmask", rounds, ok);
}
static void mt_fork_stress(void) {
    int total_forked = 0, total_reaped = 0;
    for (int mode = 0; mode < 2; mode++) {
        mtf_serial = mode;
        for (int r = 0; r < 10; r++) {
            pthread_t t[EVERY_THREADS];
            mtf_started = 0; mtf_forked = 0;
            memset((void *)mtf_claimed, 0, sizeof mtf_claimed);
            for (int i = 0; i < EVERY_THREADS; i++) {
                if (pthread_create(&t[i], NULL, mtf_thr, NULL)) { printf("SETUP mtf pthread\n"); exit(3); }
            }
            for (int i = 0; i < EVERY_THREADS; i++) pthread_join(t[i], NULL);
            int reaped = 0;
            while (reaped < mtf_forked) {
                int st = 0;
                pid_t wp = waitpid(-1, &st, 0);
                if (wp <= 0) break;
                reaped++;
            }
            total_forked += mtf_forked;
            total_reaped += reaped;
        }
    }
    printf("INFO mt-fork forked=%d reaped=%d\n", total_forked, total_reaped);
    report("mt-fork-all-reaped", 1, (total_forked > 0 && total_reaped == total_forked) ? 1 : 0);
    mt_fork_cow_sigmask();
}

/* ---- D11: private localhost & D7: growable SockLw (>512 sockets) -------- */
static long read_live_pages(void) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof buf - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = 0;
    const char *p = strstr(buf, "live_pages=");
    return p ? strtol(p + 11, NULL, 10) : -1;
}

static int become_service_ports(uint32_t svc, uint16_t team, uint32_t vip,
                                uint16_t lport, uint16_t aport, uint16_t wport) {
    unsigned char x[36] = {0};
    uint32_t gen = 1, uid = 21000 + svc;
    uint16_t tasks = 64, iso = 7;
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4); memcpy(x + 8, &vip, 4);
    memcpy(x + 12, &wport, 2); memcpy(x + 14, &lport, 2);
    memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2);
    memcpy(x + 32, &aport, 2); memcpy(x + 34, &team, 2);
    if (syscall(NR_SET_SVC, SVC_EXT_MAGIC, x, 36, 0, 0)) {
        printf("SETUP svc_ports %u errno=%d\n", svc, errno);
        return SETUP_FAILED;
    }
    syscall(NR_DROP_CAPS, ~0UL);
    return 0;
}

static int bind_ip_port(int fd, int fam, const char *ip, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(fam, ip, port, &a);
    return bind(fd, (void *)&a, l) ? errno : 0;
}

static int read_tag(int fd, const char *ip, int fam, int port) {
    int rc = fam == AF_INET ? conn4_fd(fd, ip, port) : conn6_fd(fd, ip, port);
    if (rc) return -rc;
    char ch = 0;
    struct pollfd p = { .fd = fd, .events = POLLIN };
    if (poll(&p, 1, 1500) <= 0) return -ETIMEDOUT;
    ssize_t n = recv(fd, &ch, 1, 0);
    return n == 1 ? (int)(unsigned char)ch : -EIO;
}

static int d11_host_fd4, d11_host_fd6, d11_host_u4, d11_host_u6;

static void d11_tenant_blocked_remote(void) {
    report("d11-rem-block-host-v4-tcp", ECONNREFUSED, conn4("127.0.0.1", 18555));
    report("d11-rem-block-host-v6-tcp", ECONNREFUSED, conn6("::1", 18555));
    int u4 = udp_socket(AF_INET), u6 = udp_socket(AF_INET6);
    sendto_fd(u4, AF_INET, "127.0.0.1", 18555);
    sendto_fd(u6, AF_INET6, "::1", 18555);
    close(u4); close(u6);
}

static int d11_tenant_blocked_child(void) {
    if (become_service_ports(400, 2, 0, 0, 0, 0)) return SETUP_FAILED;
    report("d11-block-host-v4-tcp", ECONNREFUSED, conn4("127.0.0.1", 18555));
    report("d11-block-host-v6-tcp", ECONNREFUSED, conn6("::1", 18555));
    int u4 = udp_socket(AF_INET), u6 = udp_socket(AF_INET6);
    sendto_fd(u4, AF_INET, "127.0.0.1", 18555);
    sendto_fd(u6, AF_INET6, "::1", 18555);
    close(u4); close(u6);
    if (on_other_core(d11_tenant_blocked_remote)) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}

static const char *d11_tag;
static void d11_cli_remote(void) {
    int f4 = tcp_socket(AF_INET), f6 = tcp_socket(AF_INET6);
    report("d11-rem-self-v4-tcp", (int)(unsigned char)d11_tag[0], read_tag(f4, "127.0.0.1", AF_INET, 18556));
    report("d11-rem-self-v6-tcp", (int)(unsigned char)d11_tag[0], read_tag(f6, "::1", AF_INET6, 18557));
    close(f4); close(f6);
}

struct d11_srv_args { int l4, l6, stop_fd; char tag; };
static void *d11_accept_loop(void *arg) {
    struct d11_srv_args *a = (struct d11_srv_args *)arg;
    struct pollfd pf[3] = {
        { .fd = a->l4, .events = POLLIN },
        { .fd = a->l6, .events = POLLIN },
        { .fd = a->stop_fd, .events = POLLIN },
    };
    for (;;) {
        if (poll(pf, 3, 200) <= 0) continue;
        if (pf[2].revents & (POLLIN | POLLHUP)) break;
        if (pf[0].revents & POLLIN) {
            int c = accept(a->l4, NULL, NULL);
            if (c >= 0) { (void)send(c, &a->tag, 1, 0); close(c); }
        }
        if (pf[1].revents & POLLIN) {
            int c = accept(a->l6, NULL, NULL);
            if (c >= 0) { (void)send(c, &a->tag, 1, 0); close(c); }
        }
    }
    return NULL;
}

static int d11_tenant_pair_child(uint32_t svc, uint16_t team, char tag,
                                 int ready_wr, int go_rd, int done_wr, int stop_rd, int check_vip) {
    if (become_service_ports(svc, team, 0, 18556, 18557, 18558)) return SETUP_FAILED;
    int l4 = tcp_socket(AF_INET), l6 = tcp_socket(AF_INET6), u4 = udp_socket(AF_INET);
    int b4 = bind_ip_port(l4, AF_INET, "127.0.0.1", 18556);
    int b6 = bind_ip_port(l6, AF_INET6, "::1", 18557);
    int bu = bind_ip_port(u4, AF_INET, "127.0.0.1", 18558);
    report(tag == 'A' ? "d11-A-bind-v4-18556" : "d11-B-bind-v4-18556", 0, b4);
    report(tag == 'A' ? "d11-A-bind-v6-18557" : "d11-B-bind-v6-18557", 0, b6);
    report(tag == 'A' ? "d11-A-bind-udp-18558" : "d11-B-bind-udp-18558", 0, bu);
    if (b4 || b6 || bu || listen(l4, 16) || listen(l6, 16)) return bad > 100 ? 100 : bad;
    struct d11_srv_args sa = { .l4 = l4, .l6 = l6, .stop_fd = stop_rd, .tag = tag };
    pthread_t thr;
    if (pthread_create(&thr, NULL, d11_accept_loop, &sa)) return SETUP_FAILED;
    char sync = tag;
    if (write(ready_wr, &sync, 1) != 1 || read(go_rd, &sync, 1) != 1) return SETUP_FAILED;

    /* Core 0 TCP v4 & v6 must hit only our own listener */
    int f4 = tcp_socket(AF_INET), f6 = tcp_socket(AF_INET6);
    report(tag == 'A' ? "d11-A-self-v4-tcp" : "d11-B-self-v4-tcp", (int)(unsigned char)tag, read_tag(f4, "127.0.0.1", AF_INET, 18556));
    report(tag == 'A' ? "d11-A-self-v6-tcp" : "d11-B-self-v6-tcp", (int)(unsigned char)tag, read_tag(f6, "::1", AF_INET6, 18557));
    close(f4); close(f6);

    /* AP core TCP v4 & v6 must also hit only our own listener */
    d11_tag = &tag;
    if (on_other_core(d11_cli_remote)) return SETUP_FAILED;

    /* UDP loopback must hit only our own UDP socket */
    int uc = udp_socket(AF_INET);
    struct sockaddr_in dst = { .sin_family = AF_INET, .sin_port = htons(18558) };
    inet_pton(AF_INET, "127.0.0.1", &dst.sin_addr);
    char msg[2] = { 'P', tag }, rbuf[8] = {0};
    (void)sendto(uc, msg, 2, 0, (void *)&dst, sizeof dst);
    close(uc);
    struct pollfd pu = { .fd = u4, .events = POLLIN };
    int got_udp = 0;
    if (poll(&pu, 1, 500) > 0 && recv(u4, rbuf, sizeof rbuf, 0) == 2 && rbuf[0] == 'P') got_udp = (int)(unsigned char)rbuf[1];
    report(tag == 'A' ? "d11-A-self-udp" : "d11-B-self-udp", (int)(unsigned char)tag, got_udp);

    if (check_vip) {
        /* Allowed VIP targeting host 127.0.0.1:18555 must still reach host listener */
        report("d11-A-vip-to-host-127", 0, conn4("100.64.0.12", 8080));
    }

    if (write(done_wr, &sync, 1) != 1) return SETUP_FAILED;
    pthread_join(thr, NULL);
    close(l4); close(l6); close(u4);
    return bad > 100 ? 100 : bad;
}

static int private_localhost_tests(void) {
    d11_host_fd4 = tcp_socket(AF_INET);
    d11_host_fd6 = tcp_socket(AF_INET6);
    d11_host_u4  = udp_socket(AF_INET);
    d11_host_u6  = udp_socket(AF_INET6);
    if (bind_ip_port(d11_host_fd4, AF_INET, "127.0.0.1", 18555) || listen(d11_host_fd4, 16) ||
        bind_ip_port(d11_host_fd6, AF_INET6, "::1", 18555) || listen(d11_host_fd6, 16) ||
        bind_ip_port(d11_host_u4, AF_INET, "127.0.0.1", 18555) ||
        bind_ip_port(d11_host_u6, AF_INET6, "::1", 18555)) {
        printf("SETUP d11 host bind errno=%d\n", errno);
        return 3;
    }
    fcntl(d11_host_fd4, F_SETFL, O_NONBLOCK);
    fcntl(d11_host_fd6, F_SETFL, O_NONBLOCK);

    /* Non-tenant reaches host listeners normally */
    report("d11-host-v4-tcp", 0, conn4("127.0.0.1", 18555));
    report("d11-host-v6-tcp", 0, conn6("::1", 18555));
    int hu4 = udp_socket(AF_INET), hu6 = udp_socket(AF_INET6);
    report("d11-host-v4-udp", 0, arrived(sendto_fd(hu4, AF_INET, "127.0.0.1", 18555), d11_host_u4));
    report("d11-host-v6-udp", 0, arrived(sendto_fd(hu6, AF_INET6, "::1", 18555), d11_host_u6));
    close(hu4); close(hu6);

    /* Tenant cannot reach host listeners on 127.0.0.1 or ::1 (TCP or UDP, core 0 or AP) */
    pid_t pb = fork();
    if (pb == 0) { bad = 0; _exit(d11_tenant_blocked_child()); }
    int st = 0; waitpid(pb, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d11 blocked status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);
    usleep(50000);
    char b[8]; int got_leak = 0;
    while (recv(d11_host_u4, b, sizeof b, MSG_DONTWAIT) > 0) got_leak++;
    while (recv(d11_host_u6, b, sizeof b, MSG_DONTWAIT) > 0) got_leak++;
    report("d11-host-udp-no-tenant-leak", 0, got_leak);

    /* Publish a VIP targeting host 127.0.0.1:18555 (allowed for team 1) */
    struct vip v3[3] = {
        { 0x6440000a, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x3 },
        { 0x6440000b, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 },
        { 0x6440000c, 8080, 0, 0x7f000001, 18555, 1, 0, 11, 1, 1000, 1, 0, 0x3 },
    };
    if (publish(v3, 3)) { printf("SETUP d11 publish VIP failed\n"); return 3; }

    /* Two SVC_ISO_NET tenants simultaneously bind same ports without a VIP */
    int rdyA[2], rdyB[2], goA[2], goB[2], doneA[2], doneB[2], stopA[2], stopB[2];
    if (pipe(rdyA) || pipe(rdyB) || pipe(goA) || pipe(goB) ||
        pipe(doneA) || pipe(doneB) || pipe(stopA) || pipe(stopB)) {
        printf("SETUP d11 pipes\n"); return 3;
    }
    pid_t pA = fork();
    if (pA == 0) {
        bad = 0;
        _exit(d11_tenant_pair_child(401, 1, 'A', rdyA[1], goA[0], doneA[1], stopA[0], 1));
    }
    pid_t pB = fork();
    if (pB == 0) {
        bad = 0;
        _exit(d11_tenant_pair_child(402, 2, 'B', rdyB[1], goB[0], doneB[1], stopB[0], 0));
    }
    char c = 0;
    if (read(rdyA[0], &c, 1) != 1 || read(rdyB[0], &c, 1) != 1) { printf("SETUP d11 ready\n"); return 3; }
    if (write(goA[1], &c, 1) != 1 || write(goB[1], &c, 1) != 1) { printf("SETUP d11 go\n"); return 3; }
    if (read(doneA[0], &c, 1) != 1 || read(doneB[0], &c, 1) != 1) { printf("SETUP d11 done\n"); return 3; }
    if (write(stopA[1], &c, 1) != 1 || write(stopB[1], &c, 1) != 1) { printf("SETUP d11 stop\n"); return 3; }
    waitpid(pA, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d11 A status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);
    waitpid(pB, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d11 B status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);
    int rdyFds[8] = { rdyA[0], rdyA[1], rdyB[0], rdyB[1], goA[0], goA[1], goB[0], goB[1] };
    for (int i = 0; i < 8; i++) close(rdyFds[i]);
    close(doneA[0]); close(doneA[1]); close(doneB[0]); close(doneB[1]);
    close(stopA[0]); close(stopA[1]); close(stopB[0]); close(stopB[1]);
    close(d11_host_fd4); close(d11_host_fd6); close(d11_host_u4); close(d11_host_u6);
    return 0;
}

/* A VIP connection on the same node must reach the generation the route names, on the
 * listener's core and from another one. */
#define GEN_WIRE 31990
static int gen_want;
static void gen_connects(int c) { report_at("same-node-generation", c, gen_want, conn4("100.64.0.20", OWN_PORT)); }
static int same_node_generation(void) {
    int rdy[2], stop[2];
    if (pipe(rdy) || pipe(stop)) { printf("SETUP gen pipe\n"); return 3; }
    pid_t p = fork();
    if (p == 0) {
        char c = 1;
        if (become_service_ports(410, 2, LW_VIP, OWN_PORT, 0, GEN_WIRE)) _exit(SETUP_FAILED);
        int fd = tcp_socket(AF_INET);
        if (bind_port(fd, AF_INET, OWN_PORT) || listen(fd, 64)) _exit(SETUP_FAILED);
        if (write(rdy[1], &c, 1) != 1 || read(stop[0], &c, 1) < 0) _exit(SETUP_FAILED);
        _exit(0);
    }
    char c;
    close(rdy[1]);
    if (read(rdy[0], &c, 1) != 1) { printf("SETUP gen listener\n"); return 3; }
    for (uint32_t gen = 1; gen <= 3; gen++) {
        struct vip v = { LW_VIP, OWN_PORT, 0, 0x7f000001, GEN_WIRE, 1, 0, 410, gen == 3 ? 1 : gen, 1000, 2, 0, 0x5 };
        report("same-node-generation-publish", 0, publish(&v, 1));
        gen_want = gen == 2 ? ECONNREFUSED : 0;
        on_every_core(gen_connects);
    }
    if (write(stop[1], "x", 1) != 1) return 3;
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st)) { printf("SETUP gen listener status=%d\n", st); return 3; }
    close(rdy[0]); close(stop[0]); close(stop[1]);
    return 0;
}

static int sock_lw_growable_child(void) {
    if (become_service_ports(409, 2, LW_VIP, OWN_PORT, 0, 0)) return SETUP_FAILED;
    int fds[600];
    int opened = 0;
    for (int i = 0; i < 600; i++) {
        fds[i] = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
        if (fds[i] < 0) break;
        opened++;
    }
    report("d7-open-600-sockets", 600, opened);
    if (opened == 600) {
        int hi = fds[599];
        report("d7-sock599-bind-vip", 0, bind_port(hi, AF_INET, OWN_PORT));
        report("d7-sock599-vip-name", 1, has_vip_name(hi));
        int cli = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
        close(cli);
    }
    for (int i = 0; i < opened; i++) close(fds[i]);
    /* Verify netNs isolation works on a socket index >= 512 too */
    int host_l = socket(AF_INET, SOCK_STREAM, 0); (void)host_l;
    return bad > 100 ? 100 : bad;
}

static int sock_lw_growable_test(void) {
    int hl = tcp_socket(AF_INET);
    if (bind_ip_port(hl, AF_INET, "127.0.0.1", 18559) || listen(hl, 8)) {
        printf("SETUP d7 host bind errno=%d\n", errno);
        return 3;
    }
    long before = read_live_pages();
    pid_t p = fork();
    if (p == 0) {
        bad = 0;
        int rc = sock_lw_growable_child();
        _exit(rc);
    }
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d7 status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    /* Dedicated check: socket #599 connecting to host 127.0.0.1:18559 gets ECONNREFUSED */
    p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_ports(410, 2, 0, 0, 0, 0)) _exit(SETUP_FAILED);
        int fds[600];
        int opened = 0;
        for (int i = 0; i < 600; i++) {
            fds[i] = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
            if (fds[i] < 0) break;
            opened++;
        }
        if (opened == 600) {
            report("d7-sock599-block-host-127", ECONNREFUSED, conn4_fd(fds[599], "127.0.0.1", 18559));
        } else {
            report("d7-sock599-block-host-127", 600, opened);
        }
        for (int i = 0; i < opened; i++) close(fds[i]);
        _exit(bad > 100 ? 100 : bad);
    }
    waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d7 ns status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    usleep(50000);
    long mid = read_live_pages();
    /* Repeat 600-socket cycle: table pages may remain cached while parent keeps sockets open,
     * but repeated cycles must leak ZERO additional physical frames. */
    p = fork();
    if (p == 0) {
        bad = 0;
        _exit(sock_lw_growable_child());
    }
    waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP d7 r2 status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    close(hl);
    usleep(50000);
    long after = read_live_pages();
    printf("INFO d7 live_pages before=%ld mid=%ld after=%ld\n", before, mid, after);
    report("d7-no-leaked-frames", 0, (mid >= 0 && after > mid) ? (int)(after - mid) : 0);
    return 0;
}

static int become_service_slot(uint32_t svc, uint16_t team, uint16_t slot) {
    unsigned char x[38] = {0};
    uint32_t gen = 1, uid = 22000 + svc;
    uint16_t tasks = 64, iso = 7;
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4);
    memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2);
    memcpy(x + 34, &team, 2); memcpy(x + 36, &slot, 2);
    if (syscall(NR_SET_SVC, SVC_EXT_MAGIC, x, 38, 0, 0)) {
        printf("SETUP svc_slot %u slot=%u errno=%d\n", svc, slot, errno);
        return SETUP_FAILED;
    }
    syscall(NR_DROP_CAPS, ~0UL);
    return 0;
}

static void *s5_ap_worker(void *arg) {
    int allowed = *(int *)arg;
    int want = allowed ? 0 : EACCES;
    int tc = conn4("100.64.0.77", 8080);
    report(allowed ? "s5-slot10-ap-tcp" : "s5-slot11-ap-tcp", want, tc);
    int u = udp_socket(AF_INET);
    int ur = arrived(sendto_fd(u, AF_INET, "100.64.0.77", 8080), vip_rx);
    close(u);
    report(allowed ? "s5-slot10-ap-udp" : "s5-slot11-ap-udp", want, ur);
    return NULL;
}

static int allow_from_policy_row_test(void) {
    struct vip v[1] = {
        { 0x6440004d, 8080, 0x0001, 0x0a00020f, 30007, 1, 0, 501, 1, 1000, 2, 0, 0x4 }, /* VIP_F_HAS_POLICY_ROW */
    };
    unsigned char row[256] = {0};
    row[10 >> 3] |= (unsigned char)(1U << (10 & 7)); /* allow ONLY slot 10 */
    row[0] |= 1; /* and the system, as lexplex writes it */
    long rc = syscall(NR_SET_VIP, v, 1L, row, 0L);
    report("s5-set-vip-policy-row", 0, (int)rc);
    if (rc != 0) return 0;

    /* Slot 10 (team 2): allowed on core 0 and AP core, TCP and UDP */
    pid_t p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_slot(510, 2, 10)) _exit(SETUP_FAILED);
        report("s5-slot10-main-tcp", 0, conn4("100.64.0.77", 8080));
        int u = udp_socket(AF_INET);
        report("s5-slot10-main-udp", 0, arrived(sendto_fd(u, AF_INET, "100.64.0.77", 8080), vip_rx));
        close(u);
        int flag = 1;
        pthread_t th;
        pthread_create(&th, NULL, s5_ap_worker, &flag);
        pthread_join(th, NULL);
        _exit(bad > 100 ? 100 : bad);
    }
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP s5 slot10 status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    /* Same team, but deployed without a slot: not the system, so denied */
    p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_slot(512, 2, 0)) _exit(SETUP_FAILED);
        report("s5-no-slot-main-tcp", EACCES, conn4("100.64.0.77", 8080));
        int flag = 0;
        pthread_t th;
        pthread_create(&th, NULL, s5_ap_worker, &flag);
        pthread_join(th, NULL);
        _exit(bad > 100 ? 100 : bad);
    }
    waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP s5 no slot status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    /* Slot 11 (SAME team 2): denied with EACCES on core 0 and AP core, TCP and UDP */
    p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_slot(511, 2, 11)) _exit(SETUP_FAILED);
        /* Verify tenant cannot escape its assigned slot */
        unsigned char bad_x[38] = {0};
        uint32_t svc = 511, gen = 1, uid = 22511;
        uint16_t tasks = 64, iso = 7, team = 2, esc = 10;
        memcpy(bad_x, &svc, 4); memcpy(bad_x + 4, &gen, 4);
        memcpy(bad_x + 20, &uid, 4); memcpy(bad_x + 24, &uid, 4);
        memcpy(bad_x + 28, &tasks, 2); memcpy(bad_x + 30, &iso, 2);
        memcpy(bad_x + 34, &team, 2); memcpy(bad_x + 36, &esc, 2);
        report("s5-slot11-no-escape", EPERM, syscall(NR_SET_SVC, SVC_EXT_MAGIC, bad_x, 38, 0, 0) ? errno : 0);

        report("s5-slot11-main-tcp", EACCES, conn4("100.64.0.77", 8080));
        int u = udp_socket(AF_INET);
        report("s5-slot11-main-udp", EACCES, arrived(sendto_fd(u, AF_INET, "100.64.0.77", 8080), vip_rx));
        close(u);
        int flag = 0;
        pthread_t th;
        pthread_create(&th, NULL, s5_ap_worker, &flag);
        pthread_join(th, NULL);
        _exit(bad > 100 ? 100 : bad);
    }
    waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP s5 slot11 status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);
    return 0;
}

/* ---- the table of external addresses (kernel/extzone.lxl), written by hand */

#define EXT_HEAD 397312
static unsigned char ext_head[EXT_HEAD];
struct range4 { uint32_t start; uint16_t cls, pad; };
static int ext_call(int op, const void *p, long n) {
    for (int i = 0; i < 1000000; i++) {
        if (!syscall(NR_SET_VIP, p, n, 0L, (long)op << 8)) return 0;
        if (errno != EAGAIN) return errno;
        sched_yield();
    }
    return EAGAIN;
}
static void ext_rule(int slot, int i, int proto, int lo, int hi, int set) {
    unsigned char *r = ext_head + 4096 + slot * 128 + i * 8;
    uint16_t v[3] = { (uint16_t)lo, (uint16_t)hi, (uint16_t)set };
    r[0] = (unsigned char)proto;
    memcpy(r + 2, v, 6);
}
/* 10.0.2.2, the machine outside, has class 1030; slot 10 may reach it on port 7000 by TCP
 * and UDP and by ping, slot 11 may reach nothing, slot 12 has no rules. */
static void ext_fill(void) {
    memset(ext_head, 0, sizeof ext_head);
    uint32_t one = 1, me = 0x0a00020f;
    memcpy(ext_head, &one, 4); memcpy(ext_head + 64, &me, 4);
    ext_rule(10, 0, 6, 7000, 7000, 0);
    ext_rule(10, 1, 17, 7000, 7000, 0);
    ext_rule(10, 2, 1, 0, 65535, 0);
    ext_rule(11, 0, 255, 0, 0, 0);
    ext_head[266240] = 1 << 6;
}
static const struct range4 ext_good[2] = { { 0x0a000202, 1030, 0 }, { 0x0a000203, 1024, 0 } };
static int ext_publish(void) {
    int e = ext_call(1, ext_head, 0);
    if (!e) e = ext_call(2, ext_good, 2);
    return e ? e : ext_call(4, 0, 0);
}
static int ext_tcp(const char *ip, int port) { /* does the policy let it begin? */
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int e = conn4_fd(fd, ip, port);
    close(fd);
    return e == EACCES ? e : 0; /* it may well not answer */
}
static int ext_udp(const char *ip, int port) {
    int fd = udp_socket(AF_INET);
    int e = sendto_fd(fd, AF_INET, ip, port);
    close(fd);
    return e == EACCES ? e : 0;
}
static int ext_mapped(const char *ip, int port) {
    int fd = udp_socket(AF_INET6);
    int e = sendto_fd(fd, AF_INET6, ip, port);
    close(fd);
    return e;
}
static int ext_ping(const char *ip) {   /* a ping socket made by this thread, wherever it is */
    int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP);
    unsigned char echo[8] = { 8, 0, 0xf7, 0xff };
    struct sockaddr_in a = { .sin_family = AF_INET };
    inet_pton(AF_INET, ip, &a.sin_addr);
    int e = sendto(fd, echo, sizeof echo, 0, (void *)&a, sizeof a) < 0 ? errno : 0;
    close(fd);
    return e == EACCES ? e : 0;
}
static int ext_slot;
static void ext_cases(int c) {
    int deny = ext_slot == 12 ? 0 : EACCES, only = ext_slot == 11 ? EACCES : 0;
    char w[40];
#define EXT(name, want, got) do { snprintf(w, sizeof w, "ext%d-%s", ext_slot, name); report_at(w, c, want, got); } while (0)
    EXT("tcp-listed", only, ext_tcp("10.0.2.2", 7000));
    EXT("tcp-port", deny, ext_tcp("10.0.2.2", 7001));
    EXT("tcp-class", deny, ext_tcp("10.0.2.9", 7000));
    EXT("udp-listed", only, ext_udp("10.0.2.2", 7000));
    EXT("udp-port", deny, ext_udp("10.0.2.2", 7001));
    EXT("udp-class", deny, ext_udp("10.0.2.9", 7000));
    EXT("udp-mapped-port", deny, ext_mapped("::ffff:10.0.2.2", 7001));
    EXT("udp-mapped-listed", only, ext_mapped("::ffff:10.0.2.2", 7000));
    EXT("ping-listed", only, ext_ping("10.0.2.2"));
    EXT("ping-class", deny, ext_ping("10.0.2.9"));
}
static void ext_pub_here(int c) { /* one at a time: the steps of two must not mix */
    static pthread_mutex_t one = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&one);
    report_at("ext-publish", c, 0, ext_publish());
    pthread_mutex_unlock(&one);
}

static double ext_ns(const char *ip, int port) {
    int fd = udp_socket(AF_INET);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    double best = 1e9;
    for (int r = 0; r < 20; r++) {
        struct timespec s, e;
        clock_gettime(CLOCK_MONOTONIC, &s);
        for (int i = 0; i < 2000; i++) sendto(fd, "x", 1, MSG_DONTWAIT, (void *)&a, sizeof a);
        clock_gettime(CLOCK_MONOTONIC, &e);
        double ns = ((e.tv_sec - s.tv_sec) * 1e9 + (e.tv_nsec - s.tv_nsec)) / 2000;
        if (ns < best) best = ns;
    }
    close(fd);
    return best;
}
static int ext_child(int slot, int cost, const char *what) {
    pid_t p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_slot(600 + (uint32_t)slot, 2, (uint16_t)slot)) _exit(SETUP_FAILED);
        ext_slot = slot;
        if (cost) printf("INFO sendto of a service, %s: %.0f ns\n", what, ext_ns("127.0.0.1", 7000));
        else on_every_core(ext_cases);
        _exit(bad > 100 ? 100 : bad);
    }
    int st = 0; waitpid(p, &st, 0);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP ext slot %d status=%d\n", slot, st); return 3; }
    bad += WEXITSTATUS(st);
    return 0;
}

static int external_addresses(void) {
    if (ext_child(12, 1, "no table")) return 3;
    report("ext-add-before-begin", EINVAL, ext_call(2, ext_good, 2));
    report("ext-commit-before-begin", EINVAL, ext_call(4, 0, 0));
    report("ext-unknown-step", EINVAL, ext_call(10, 0, 0));

    /* Timed pacing: the link speed (8, a u32) and the services' caps (9, slot and Mbit/s). */
    static const uint32_t fast = 1000001, none = 0, some = 1000;
    report("pace-link-too-fast", EINVAL, ext_call(8, &fast, 1));
    report("pace-link-zero", EINVAL, ext_call(8, &none, 1));
    report("pace-link-two", EINVAL, ext_call(8, &some, 2));
    report("pace-link-bad-pointer", EFAULT, ext_call(8, (void *)0x10, 1));
    report("pace-link", 0, ext_call(8, &some, 1));
    report("pace-link-none", 0, ext_call(8, 0, 0));
    struct cap { uint16_t slot, pad; uint32_t mbit; };
    static const struct cap twice[2] = { { 5, 0, 10 }, { 5, 0, 20 } }, system_slot[1] = { { 0, 0, 10 } },
        high_slot[1] = { { 1024, 0, 10 } }, stopped[1] = { { 5, 0, 0 } }, two[2] = { { 5, 0, 10 }, { 6, 0, 1000000 } };
    report("pace-caps-twice", EINVAL, ext_call(9, twice, 2));
    report("pace-caps-of-the-system", EINVAL, ext_call(9, system_slot, 1));
    report("pace-caps-no-such-slot", EINVAL, ext_call(9, high_slot, 1));
    report("pace-caps-zero", EINVAL, ext_call(9, stopped, 1));
    report("pace-caps-too-many", EINVAL, ext_call(9, two, 129));
    report("pace-caps-bad-pointer", EFAULT, ext_call(9, (void *)0x10, 1));
    report("pace-caps", 0, ext_call(9, two, 2));
    report("pace-caps-none", 0, ext_call(9, 0, 0));
    ext_fill();
    on_every_core(ext_pub_here);
    if (ext_child(12, 1, "a table")) return 3;
    if (ext_child(10, 0, 0) || ext_child(11, 0, 0) || ext_child(12, 0, 0)) return 3;

    /* What is malformed is refused, and the table in place stays. */
    uint32_t many = 33;
    memcpy(ext_head, &many, 4);
    report("ext-too-many-nodes", EFAULT, ext_call(1, ext_head, 0));
    ext_fill();
    report("ext-bad-pointer", EFAULT, ext_call(1, (void *)0x10, 0));
    static const struct range4 down[2] = { { 9, 1030, 0 }, { 9, 1024, 0 } }, inside[1] = { { 9, 10, 0 } };
    report("ext-begin", 0, ext_call(1, ext_head, 0));
    report("ext-not-ascending", EINVAL, ext_call(2, down, 2));
    report("ext-begin", 0, ext_call(1, ext_head, 0));
    report("ext-class-of-a-service", EINVAL, ext_call(2, inside, 1));
    report("ext-begin", 0, ext_call(1, ext_head, 0));
    report("ext-no-ranges", EINVAL, ext_call(2, ext_good, 0));
    if (ext_child(11, 0, 0)) return 3;

    /* The table replaced over and over while services send: never open for a moment. */
    pid_t p = fork();
    if (p == 0) {
        bad = 0;
        if (become_service_slot(611, 2, 11)) _exit(SETUP_FAILED);
        int through = 0;
        for (int i = 0; i < 20000; i++) through += ext_udp("10.0.2.2", 7000) != EACCES;
        report("ext-never-open-while-replaced", 0, through);
        _exit(bad);
    }
    struct timespec s, e;
    int st = 0, n = 0, failed = 0;
    clock_gettime(CLOCK_MONOTONIC, &s);
    while (!waitpid(p, &st, WNOHANG)) { failed += ext_publish() != 0; n++; }
    clock_gettime(CLOCK_MONOTONIC, &e);
    printf("INFO %d tables published meanwhile, %.0f us each\n", n, ((e.tv_sec - s.tv_sec) * 1e6 + (e.tv_nsec - s.tv_nsec) / 1e3) / (n ? n : 1));
    report("ext-publish-under-load", 0, failed);
    if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP ext load status=%d\n", st); return 3; }
    bad += WEXITSTATUS(st);

    /* 400,000 ranges: how long each step holds up core 0, which has the network card. */
    static struct range4 many4[8192];
    double worst[5] = {0};
    int rc = 0;
    long before = core0_pages();
    for (int round = 0; round < 5; round++) {
        for (int step = 0; step < 51; step++) {
            int op = step == 0 ? 1 : step == 50 ? 4 : 2;
            if (op == 2)
                for (uint32_t i = 0; i < 8192; i++)
                    many4[i] = (struct range4){ ((uint32_t)(step - 1) * 8192 + i) * 10000 + 1, (uint16_t)(1024 + i % 1000), 0 };
            clock_gettime(CLOCK_MONOTONIC, &s);
            rc |= ext_call(op, op == 1 ? (void *)ext_head : (void *)many4, op == 2 ? 8192 : 0);
            clock_gettime(CLOCK_MONOTONIC, &e);
            double us = (e.tv_sec - s.tv_sec) * 1e6 + (e.tv_nsec - s.tv_nsec) / 1e3;
            if (us > worst[op]) worst[op] = us;
        }
    }
    printf("INFO 401,408 ranges: begin %.0f us, add %.0f us, commit %.0f us at worst\n", worst[1], worst[2], worst[4]);
    report("ext-large-table", 0, rc);
    report("ext-small-again", 0, ext_publish());
    long left = core0_pages() - before;
    report("ext-frames-left", 0, left < 64 ? 0 : (int)left);

    p = fork();
    if (p == 0) {
        if (become_service_slot(612, 2, 12)) _exit(SETUP_FAILED);
        _exit(ext_call(1, ext_head, 0));
    }
    waitpid(p, &st, 0);
    report("ext-publish-by-a-service", EPERM, WEXITSTATUS(st));

    p = fork();
    if (p == 0) {
        if (become_service_slot(613, 2, 12)) _exit(SETUP_FAILED);
        uint32_t speed = 1;
        _exit(ext_call(8, &speed, 1) != EPERM ? 1 : ext_call(9, 0, 0));
    }
    waitpid(p, &st, 0);
    report("pace-set-by-a-service", EPERM, WEXITSTATUS(st));
    return 0;
}

/* ---- extra_ports: the ports a deploy declared besides the main one, in the head of the
 * table of external addresses. Each has a node port, where a listener on it goes when it
 * is reached by the service's virtual address. Slot 20 (100.64.0.30, wire port 18100)
 * has 5432, 5433 and 5434, and, as a table may say anything, 9445 and 31000, which stay
 * closed. Slot 21 has 6000. Slot 22 is the second of two replicas with 5432. */
#define XP_VIP 0x6440001eu     /* 100.64.0.30 */
static void xp_put(int i, uint16_t slot, uint16_t port, uint16_t node, uint16_t first) {
    uint16_t e[4] = { slot, port, node, first };
    memcpy(ext_head + 260 + 8 * i, e, 8);
}
static int xp_publish(uint32_t n) {
    memset(ext_head, 0, sizeof ext_head);
    uint32_t one = 1, me = 0x0a00020f;
    memcpy(ext_head, &one, 4); memcpy(ext_head + 64, &me, 4);
    memcpy(ext_head + 256, &n, 4);
    xp_put(0, 20, 5432, 39100, 0); xp_put(1, 20, 5433, 39101, 0); xp_put(2, 20, 5434, 39102, 0);
    xp_put(3, 20, 9445, 39103, 0); xp_put(4, 20, 31000, 39104, 0); xp_put(5, 21, 6000, 39105, 0);
    xp_put(6, 22, 5432, 39110, 18200);
    return ext_publish();
}
static int xp_become(uint32_t svc, uint16_t team, uint16_t slot, uint32_t vip, uint16_t wire) {
    unsigned char x[38] = {0};
    uint32_t gen = 1, uid = 22000 + svc;
    uint16_t tasks = 64, iso = 7, main_port = 7000;
    memcpy(x, &svc, 4); memcpy(x + 4, &gen, 4); memcpy(x + 8, &vip, 4);
    memcpy(x + 12, &wire, 2); memcpy(x + 14, &main_port, 2);
    memcpy(x + 20, &uid, 4); memcpy(x + 24, &uid, 4);
    memcpy(x + 28, &tasks, 2); memcpy(x + 30, &iso, 2);
    memcpy(x + 34, &team, 2); memcpy(x + 36, &slot, 2);
    if (syscall(NR_SET_SVC, SVC_EXT_MAGIC, x, 38, 0, 0)) {
        printf("SETUP xp svc %u errno=%d\n", svc, errno);
        return SETUP_FAILED;
    }
    syscall(NR_DROP_CAPS, ~0UL);
    return 0;
}
static int xp_listen_fd(int fd, int fam, const char *ip, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(fam, ip, port, &a);
    return bind(fd, (void *)&a, l) || listen(fd, 32) ? errno : 0;
}
static int xp_listen(int fam, const char *ip, int port) {
    int fd = socket(fam, SOCK_STREAM, 0), e = xp_listen_fd(fd, fam, ip, port);
    close(fd);
    return e;
}
static int xp_udp(const char *ip, int port) {
    struct sockaddr_storage a;
    socklen_t l = addr_of(AF_INET, ip, port, &a);
    int fd = udp_socket(AF_INET), e = bind(fd, (void *)&a, l) ? errno : 0;
    close(fd);
    return e;
}
static int xp_near[4];              /* sockets of the main thread's core, bound from another */
static void xp_from_far(void) {
    report("extra-far-any", 0, xp_listen_fd(xp_near[0], AF_INET, "0.0.0.0", 5433));
    report("extra-far-node-ip", EACCES, xp_listen_fd(xp_near[1], AF_INET, "10.0.2.15", 5433));
    report("extra-far-v6-loopback", 0, xp_listen_fd(xp_near[2], AF_INET6, "::1", 5433));
    report("extra-far-v6-any", EACCES, xp_listen_fd(xp_near[3], AF_INET6, "::", 5433));
}
static void xp_far_connect(void) {
    report("extra-own-localhost-far", 0, conn4("127.0.0.1", 5432));
}
/* The service that declared them: it listens, and holds its listeners open for the others. */
static int xp_owner(int ready, int stop) {
    if (xp_become(620, 2, 20, XP_VIP, 18100)) return SETUP_FAILED;
    for (int i = 0; i < 4; i++) xp_near[i] = socket(i < 2 ? AF_INET : AF_INET6, SOCK_STREAM, 0);
    if (on_other_core(xp_from_far)) return SETUP_FAILED;
    for (int i = 0; i < 4; i++) close(xp_near[i]);
    report("extra-node-ip", EACCES, xp_listen(AF_INET, "10.0.2.15", 5432));
    report("extra-127-0-0-2", EACCES, xp_listen(AF_INET, "127.0.0.2", 5432));
    report("extra-v6-any", EACCES, xp_listen(AF_INET6, "::", 5432));
    report("extra-mapped-any", EACCES, xp_listen(AF_INET6, "::ffff:0.0.0.0", 5432));
    report("extra-mapped-loopback", 0, xp_listen(AF_INET6, "::ffff:127.0.0.1", 5432));
    report("extra-undeclared", EACCES, xp_listen(AF_INET, "0.0.0.0", 5440));
    report("extra-undeclared-loopback", EACCES, xp_listen(AF_INET, "127.0.0.1", 5440));
    report("extra-another-services", EACCES, xp_listen(AF_INET, "0.0.0.0", 6000));
    report("extra-reserved-lexwire", EACCES, xp_listen(AF_INET, "0.0.0.0", 9445));
    report("extra-reserved-wire", EACCES, xp_listen(AF_INET, "0.0.0.0", 31000));
    report("extra-reserved-node-port", EACCES, xp_listen(AF_INET, "0.0.0.0", 39100));
    report("extra-udp", 0, xp_udp("0.0.0.0", 5432));
    report("extra-udp-node-ip", EACCES, xp_udp("10.0.2.15", 5432));
    /* one for all addresses, one at the virtual address, one on localhost only */
    int a = socket(AF_INET, SOCK_STREAM, 0), v = socket(AF_INET, SOCK_STREAM, 0),
        l = socket(AF_INET, SOCK_STREAM, 0), m = socket(AF_INET, SOCK_STREAM, 0);
    report("extra-listen-any", 0, xp_listen_fd(a, AF_INET, "0.0.0.0", 5432));
    report("extra-listen-vip", 0, xp_listen_fd(v, AF_INET, "100.64.0.30", 5433));
    report("extra-listen-loopback", 0, xp_listen_fd(l, AF_INET, "127.0.0.1", 5434));
    report("extra-listen-main", 0, xp_listen_fd(m, AF_INET, "0.0.0.0", 7000));
    report("extra-listen-name-port", 5432, port_of(a));
    report("extra-own-localhost", 0, conn4("127.0.0.1", 5432));
    if (on_other_core(xp_far_connect)) return SETUP_FAILED;
    report("extra-own-localhost-only", 0, conn4("127.0.0.1", 5434));
    report("extra-own-vip", 0, conn4("100.64.0.30", 5432));
    /* what the main port does today, for comparison */
    printf("INFO main port bound to 0.0.0.0, own 127.0.0.1: errno=%d\n", conn4("127.0.0.1", 7000));
    char c = 1;
    if (write(ready, &c, 1) != 1 || read(stop, &c, 1) != 1) return SETUP_FAILED;
    return bad > 100 ? 100 : bad;
}
/* A service of the same team, and of another one that no route admits. */
static int xp_caller(void) {
    if (xp_become(621, 2, 21, 0, 0)) return SETUP_FAILED;
    report("extra-permitted", 0, conn4("100.64.0.30", 5432));
    report("extra-permitted-2", 0, conn4("100.64.0.30", 5433));
    report("extra-permitted-localhost-only", ECONNREFUSED, conn4("100.64.0.30", 5434));
    report("extra-caller-localhost", ECONNREFUSED, conn4("127.0.0.1", 5432));
    report("extra-caller-node-ip", ECONNREFUSED, conn4("10.0.2.15", 5432));
    report("extra-caller-node-port", EACCES, conn4("10.0.2.15", 39100));
    report("extra-caller-own-declared", 0, xp_listen(AF_INET, "127.0.0.1", 6000));
    report("extra-caller-theirs", EACCES, xp_listen(AF_INET, "127.0.0.1", 5432));
    return bad > 100 ? 100 : bad;
}
static int xp_stranger(void) {
    if (xp_become(623, 3, 23, 0, 0)) return SETUP_FAILED;
    report("extra-not-permitted", EACCES, conn4("100.64.0.30", 5432));
    report("extra-not-permitted-2", EACCES, conn4("100.64.0.30", 5433));
    report("extra-not-permitted-node-ip", ECONNREFUSED, conn4("10.0.2.15", 5432));
    return bad > 100 ? 100 : bad;
}
static int xp_slotless(void) {
    if (xp_become(622, 2, 0, XP_VIP, 18100)) return SETUP_FAILED;
    report("extra-no-slot", EACCES, xp_listen(AF_INET, "0.0.0.0", 5432));
    return bad > 100 ? 100 : bad;
}
static int xp_no_address(void) {
    if (xp_become(620, 2, 20, 0, 18100)) return SETUP_FAILED;
    report("extra-no-vip-any", EACCES, xp_listen(AF_INET, "0.0.0.0", 5432));
    return bad > 100 ? 100 : bad;
}
static int xp_replica(void) {
    /* the second of two: its node port is one past the first's */
    if (xp_become(624, 2, 22, XP_VIP, 18201)) return SETUP_FAILED;
    int a = socket(AF_INET, SOCK_STREAM, 0);
    report("extra-replica-listen", 0, xp_listen_fd(a, AF_INET, "0.0.0.0", 5432));
    report("extra-replica-own-localhost", 0, conn4("127.0.0.1", 5432));
    return bad > 100 ? 100 : bad;
}
static int xp_gone(void) {
    if (xp_become(620, 2, 20, XP_VIP, 18100)) return SETUP_FAILED;
    report("extra-no-longer-declared", EACCES, xp_listen(AF_INET, "0.0.0.0", 5432));
    return bad > 100 ? 100 : bad;
}
static int extra_ports_test(void) {
    report("extra-publish-too-many", EFAULT, xp_publish(257));
    report("extra-publish", 0, xp_publish(7));
    /* the routes LexPlex makes: the address, the port, and the port's node port; team 2 may */
    struct vip r[3] = {
        { XP_VIP, 5432, 0, 0x0a00020f, 39100, 1, 0, 620, 1, 1000, 2, 0, 0x5 },
        { XP_VIP, 5433, 0, 0x0a00020f, 39101, 1, 0, 620, 1, 1000, 2, 0, 0x5 },
        { XP_VIP, 5434, 0, 0x0a00020f, 39102, 1, 0, 620, 1, 1000, 2, 0, 0x5 },
    };
    report("extra-routes", 0, publish(r, 3));
    int ready[2], stop[2], st = 0;
    if (pipe(ready) || pipe(stop)) return 3;
    pid_t p = fork();
    if (p == 0) { bad = 0; _exit(xp_owner(ready[1], stop[0])); }
    close(ready[1]);
    char c = 1;
    if (read(ready[0], &c, 1) != 1) { printf("SETUP extra owner\n"); return 3; }
    report("extra-node-process-vip", 0, conn4("100.64.0.30", 5432));
    report("extra-node-process-localhost", ECONNREFUSED, conn4("127.0.0.1", 5432));
    report("extra-node-process-node-ip", ECONNREFUSED, conn4("10.0.2.15", 5432));
    run_child("extra caller", xp_caller);
    run_child("extra stranger", xp_stranger);
    run_child("extra no slot", xp_slotless);
    run_child("extra no address", xp_no_address);
    if (write(stop[1], &c, 1) != 1 || waitpid(p, &st, 0) != p || !WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) {
        printf("SETUP extra owner status=%d\n", st); return 3;
    }
    bad += WEXITSTATUS(st);
    close(ready[0]); close(stop[0]); close(stop[1]);
    run_child("extra replica", xp_replica);
    report("extra-publish-none", 0, xp_publish(0));
    run_child("extra gone", xp_gone);
    return 0;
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

    struct vip v[3] = {
        { 0x6440000a, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x3 },  /* teams 0,1 */
        { 0x6440000b, 8080, 0, 0x0a00020f, 30007, 1, 0, 11, 1, 1000, 1, 0, 0x7 },  /* teams 0,1,2 */
        { 0x6440000c, 8080, 0, 0x0a00020f, 9445, 1, 0, 11, 1, 1000, 1, 0, 0x7 },   /* to LexWire's port */
    };
    long rc = syscall(NR_SET_VIP, v, 3, 0L, 0L);
    printf("INFO parent cpu=%d set_vip=%ld\n", cpu(), rc);
    if (system_cases()) return 3;
    /* team_only goes first: a dead thread leaves its ServiceCtx in the slot, so a later
     * one there would pass without having been given its own */
    int (*children[6])(void) = { team_only, tenant, bind_iso, lw_bind, bind_wire_9445, bind_own_9445 };
    for (int i = 0; i < 6; i++) {
        int before = bad;
        pid_t p = fork();
        if (p == 0) { bad = 0; _exit(children[i]()); }
        int st = 0; waitpid(p, &st, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st) == SETUP_FAILED) { printf("SETUP child %d status=%d\n", i, st); return 3; }
        bad = before + WEXITSTATUS(st);
    }
    char b[8]; int n = recv(gossip_rx, b, sizeof b, MSG_DONTWAIT);
    report("gossip-got-nothing-from-tenant", 0, n > 0 ? n : 0);
    exec_own_ip_test();
    mt_fork_stress();
    one_table();
    if (slot_reuse() || exit_race()) return 3;
    loopback_after_idle();
    if (private_localhost_tests()) return 3;
    if (sock_lw_growable_test()) return 3;
    if (same_node_generation()) return 3;
    if (allow_from_policy_row_test()) return 3;
    if (external_addresses()) return 3;
    if (extra_ports_test()) return 3;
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
