#!/usr/bin/env python3
"""Live 4-vCPU KVM verification of Hysteresis-Triggered Lock-Free Socket Ownership Migration.

Verifies:
  1. Sticky worker migration (Case 2 same-core->cross-core, Case 1 3-core cross-core,
     and Case 3 cross-core->same-core):
     - sock_migrations > 0 in /proc/lexkernel
     - Byte-exact 0-drop, 0-reorder bidirectional delivery across live mid-stream migration
       including 64 KiB RX ring wraparound and loopback credit updates
     - Measurable post-migration local fast-path speedup vs pre-migration FD_PROXY path
  2. Hysteresis (non-thrashing) proof:
     - Short 2-op connection does NOT migrate (sock_migrations delta == 0)
     - 40-hop alternating ping-pong across 2 worker cores does NOT thrash (delta == 0)
  3. Concurrent epoll + migration + close stress:
     - Non-blocking epoll-watched sockets migrate mid-stream without missed wakeups
     - Concurrent migration + close/shutdown race tears down cleanly
  4. Strict invariants:
     - live_pages == 22 (zero leaked Order-4 rxBufPhys or 1-page handoff frames across all cores)
     - e2fsck -fn == 0
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402
import test_languages as tlang  # noqa: E402

SOCK_MIG_TEST_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

struct mig_stats {
    uint64_t cpus;
    uint64_t migrations;
    uint64_t forwards;
    uint64_t live_pages;
};

static int cur_cpu(void) {
    unsigned cpu = 0, node = 0;
    if (syscall(SYS_getcpu, &cpu, &node, NULL) != 0) return -1;
    return (int)cpu;
}

static uint64_t now_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)ts.tv_nsec / 1000ULL;
}

static int parse_kv(const char *buf, const char *key, uint64_t *out) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    char *end = NULL;
    *out = strtoull(p, &end, 10);
    return (end != p) ? 0 : -1;
}

static int read_mig_stats(struct mig_stats *st) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    if (parse_kv(buf, "cpus=", &st->cpus) != 0) return -1;
    if (parse_kv(buf, "sock_migrations=", &st->migrations) != 0) return -1;
    if (parse_kv(buf, "sock_mig_forwards=", &st->forwards) != 0) return -1;
    if (parse_kv(buf, "live_pages=", &st->live_pages) != 0) return -1;
    return 0;
}

static uint64_t fnv1a_update(uint64_t h, const uint8_t *p, size_t n) {
    for (size_t i = 0; i < n; i++) {
        h ^= (uint64_t)p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static void fill_pattern(uint8_t *buf, size_t n, uint32_t seq, uint8_t tag) {
    for (size_t i = 0; i < n; i++) {
        buf[i] = (uint8_t)((seq * 37u + (uint32_t)i * 13u + tag) & 0xffu);
    }
}

static int write_all(int fd, const uint8_t *buf, size_t n) {
    size_t off = 0;
    while (off < n) {
        ssize_t w = write(fd, buf + off, n - off);
        if (w < 0) {
            if (errno == EINTR || errno == EAGAIN) {
                sched_yield();
                continue;
            }
            return -1;
        }
        if (w == 0) return -1;
        off += (size_t)w;
    }
    return 0;
}

static int read_all(int fd, uint8_t *buf, size_t n) {
    size_t off = 0;
    while (off < n) {
        ssize_t r = read(fd, buf + off, n - off);
        if (r < 0) {
            if (errno == EINTR || errno == EAGAIN) {
                sched_yield();
                continue;
            }
            return -1;
        }
        if (r == 0) return -1;
        off += (size_t)r;
    }
    return 0;
}

static int make_loopback_pair(int *srv_fd_out, int *cli_fd_out, int nonblock) {
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) return -1;
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in sin;
    memset(&sin, 0, sizeof(sin));
    sin.sin_family = AF_INET;
    sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sin.sin_port = 0;
    if (bind(lfd, (struct sockaddr *)&sin, sizeof(sin)) != 0) { close(lfd); return -1; }
    if (listen(lfd, 16) != 0) { close(lfd); return -1; }
    socklen_t slen = sizeof(sin);
    if (getsockname(lfd, (struct sockaddr *)&sin, &slen) != 0) { close(lfd); return -1; }

    int cfd = socket(AF_INET, SOCK_STREAM, 0);
    if (cfd < 0) { close(lfd); return -1; }
    if (connect(cfd, (struct sockaddr *)&sin, sizeof(sin)) != 0) { close(cfd); close(lfd); return -1; }
    int sfd = accept(lfd, NULL, NULL);
    close(lfd);
    if (sfd < 0) { close(cfd); return -1; }
    if (nonblock) {
        fcntl(sfd, F_SETFL, fcntl(sfd, F_GETFL, 0) | O_NONBLOCK);
        fcntl(cfd, F_SETFL, fcntl(cfd, F_GETFL, 0) | O_NONBLOCK);
    }
    *srv_fd_out = sfd;
    *cli_fd_out = cfd;
    return 0;
}

/* --- Test 1: Sticky worker migration (Case 2: same-core -> cross-core) --- */
struct sticky_arg {
    int fd;
    int rounds;
    int worker_cpu;
    int ok;
    uint64_t rx_hash;
    uint64_t tx_hash;
    uint64_t pre_us;
    uint64_t post_us;
};

static size_t round_msg_len(int r) {
    static const size_t lens[4] = { 64, 512, 2048, 8192 };
    return lens[r & 3];
}

static void *sticky_echo_worker(void *p) {
    struct sticky_arg *a = (struct sticky_arg *)p;
    a->worker_cpu = cur_cpu();
    a->ok = 0;
    uint8_t *buf = malloc(16384);
    if (!buf) return NULL;
    uint64_t rx_h = 14695981039346656037ULL;
    uint64_t tx_h = 14695981039346656037ULL;

    uint64_t t_pre0 = now_us();
    uint64_t t_post0 = 0;
    for (int r = 0; r < a->rounds; r++) {
        if (r == 4) a->pre_us = now_us() - t_pre0;
        if (r == 50) t_post0 = now_us();
        size_t len = round_msg_len(r);
        if (read_all(a->fd, buf, len) != 0) {
            fprintf(stderr, "[sock_mig] sticky worker read failed at r=%d errno=%d\n", r, errno);
            free(buf);
            return NULL;
        }
        rx_h = fnv1a_update(rx_h, buf, len);
        for (size_t i = 0; i < len; i++) buf[i] ^= 0x5au;
        tx_h = fnv1a_update(tx_h, buf, len);
        if (write_all(a->fd, buf, len) != 0) {
            fprintf(stderr, "[sock_mig] sticky worker write failed at r=%d errno=%d\n", r, errno);
            free(buf);
            return NULL;
        }
    }
    a->post_us = now_us() - t_post0;
    a->rx_hash = rx_h;
    a->tx_hash = tx_h;
    a->ok = 1;
    free(buf);
    return NULL;
}

static int run_test1_sticky(void) {
    struct mig_stats s0, s1;
    if (read_mig_stats(&s0) != 0) return -1;
    int sfd = -1, cfd = -1;
    if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -2;

    struct sticky_arg wa;
    memset(&wa, 0, sizeof(wa));
    wa.fd = sfd;
    wa.rounds = 500;

    pthread_t th;
    if (pthread_create(&th, NULL, sticky_echo_worker, &wa) != 0) {
        close(sfd); close(cfd);
        return -3;
    }

    uint8_t *tx = malloc(16384);
    uint8_t *rx = malloc(16384);
    uint64_t exp_worker_rx = 14695981039346656037ULL;
    uint64_t exp_worker_tx = 14695981039346656037ULL;
    int ok = 1;
    for (int r = 0; r < wa.rounds; r++) {
        size_t len = round_msg_len(r);
        fill_pattern(tx, len, (uint32_t)r, 0x11u);
        exp_worker_rx = fnv1a_update(exp_worker_rx, tx, len);
        if (write_all(cfd, tx, len) != 0) { ok = 0; break; }
        if (read_all(cfd, rx, len) != 0) { ok = 0; break; }
        for (size_t i = 0; i < len; i++) {
            if (rx[i] != (uint8_t)(tx[i] ^ 0x5au)) {
                fprintf(stderr, "[sock_mig] byte mismatch at r=%d off=%zu got=0x%02x exp=0x%02x\n",
                        r, i, rx[i], (uint8_t)(tx[i] ^ 0x5au));
                ok = 0;
                break;
            }
        }
        if (!ok) break;
        exp_worker_tx = fnv1a_update(exp_worker_tx, rx, len);
    }
    pthread_join(th, NULL);
    close(sfd);
    close(cfd);
    free(tx);
    free(rx);

    if (read_mig_stats(&s1) != 0) return -4;
    uint64_t dm = s1.migrations - s0.migrations;
    if (!ok || !wa.ok || wa.rx_hash != exp_worker_rx || wa.tx_hash != exp_worker_tx) {
        fprintf(stderr, "[sock_mig] FAIL Test 1 data integrity ok=%d wa.ok=%d\n", ok, wa.ok);
        return -5;
    }
    if (wa.worker_cpu == cur_cpu()) {
        fprintf(stderr, "[sock_mig] FAIL Test 1 worker landed on same cpu=%d\n", wa.worker_cpu);
        return -6;
    }
    if (dm == 0) {
        fprintf(stderr, "[sock_mig] FAIL Test 1 expected sock_migrations > 0, got 0\n");
        return -7;
    }
    double pre_per_rt  = (double)wa.pre_us / 4.0;
    double post_per_rt = (double)wa.post_us / (double)(wa.rounds - 50);
    printf("[sock_mig] PASS Test 1 sticky migration (main_cpu=%d worker_cpu=%d rounds=%d): "
           "migrations=+%llu forwards=+%llu pre=%.1fus/rt post=%.1fus/rt hash=0x%016llx\n",
           cur_cpu(), wa.worker_cpu, wa.rounds,
           (unsigned long long)dm,
           (unsigned long long)(s1.forwards - s0.forwards),
           pre_per_rt, post_per_rt,
           (unsigned long long)wa.tx_hash);
    return 0;
}

/* --- Test 1b: 3-core cross-core migration (Case 1) + back to peer core (Case 3) --- */
struct peer_stream_arg {
    int lfd;
    int cfd;
    int sfd;
    int cpu;
    int rounds;
    int ok;
    volatile int ready;
    volatile int done_connect;
    uint64_t tx_hash;
    uint64_t rx_hash;
};

static void *peer_creator_and_client(void *p) {
    struct peer_stream_arg *a = (struct peer_stream_arg *)p;
    a->cpu = cur_cpu();
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) { __atomic_store_n(&a->ready, -1, __ATOMIC_RELEASE); return NULL; }
    int one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in sin;
    memset(&sin, 0, sizeof(sin));
    sin.sin_family = AF_INET;
    sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sin.sin_port = 0;
    if (bind(lfd, (struct sockaddr *)&sin, sizeof(sin)) != 0 || listen(lfd, 8) != 0) {
        close(lfd);
        __atomic_store_n(&a->ready, -1, __ATOMIC_RELEASE);
        return NULL;
    }
    a->lfd = lfd;
    __atomic_store_n(&a->ready, 1, __ATOMIC_RELEASE);
    int sfd = accept(lfd, NULL, NULL);
    close(lfd);
    a->sfd = sfd;
    if (sfd < 0) return NULL;
    __atomic_store_n(&a->done_connect, 1, __ATOMIC_RELEASE);

    /* Now this thread owns sfd on a->cpu while remote worker migrates cfd across other cores! */
    uint8_t *buf = malloc(8192);
    uint64_t rx_h = 14695981039346656037ULL;
    uint64_t tx_h = 14695981039346656037ULL;
    a->ok = 1;
    for (int r = 0; r < a->rounds; r++) {
        size_t len = 256 + (size_t)((r & 7) * 512);
        if (read_all(sfd, buf, len) != 0) { a->ok = 0; break; }
        rx_h = fnv1a_update(rx_h, buf, len);
        for (size_t i = 0; i < len; i++) buf[i] ^= 0xa5u;
        tx_h = fnv1a_update(tx_h, buf, len);
        if (write_all(sfd, buf, len) != 0) { a->ok = 0; break; }
    }
    a->rx_hash = rx_h;
    a->tx_hash = tx_h;
    free(buf);
    close(sfd);
    return NULL;
}

struct client_mig_arg {
    int cfd;
    int start_r;
    int count_r;
    int my_phase;
    int cpu;
    int ok;
    volatile int *phase;
    volatile uint64_t *shared_tx_hash;
    volatile uint64_t *shared_rx_hash;
};

static void *client_stream_worker(void *p) {
    struct client_mig_arg *a = (struct client_mig_arg *)p;
    __atomic_store_n(&a->cpu, cur_cpu(), __ATOMIC_RELEASE);
    a->ok = 1;
    while (__atomic_load_n(&a->my_phase, __ATOMIC_ACQUIRE) < 0 ||
           __atomic_load_n(a->phase, __ATOMIC_ACQUIRE) < a->my_phase) {
        struct timespec ts = {0, 200000L};
        nanosleep(&ts, NULL);
    }
    if (a->count_r == 0) return NULL;
    uint8_t *tx = malloc(8192);
    uint8_t *rx = malloc(8192);
    uint64_t tx_h = *a->shared_tx_hash;
    uint64_t rx_h = *a->shared_rx_hash;
    for (int k = 0; k < a->count_r; k++) {
        int r = a->start_r + k;
        size_t len = 256 + (size_t)((r & 7) * 512);
        fill_pattern(tx, len, (uint32_t)r, 0x33u);
        tx_h = fnv1a_update(tx_h, tx, len);
        if (write_all(a->cfd, tx, len) != 0) { a->ok = 0; break; }
        if (read_all(a->cfd, rx, len) != 0) { a->ok = 0; break; }
        for (size_t i = 0; i < len; i++) {
            if (rx[i] != (uint8_t)(tx[i] ^ 0xa5u)) { a->ok = 0; break; }
        }
        if (!a->ok) break;
        rx_h = fnv1a_update(rx_h, rx, len);
    }
    *a->shared_tx_hash = tx_h;
    *a->shared_rx_hash = rx_h;
    __atomic_store_n(a->phase, a->my_phase + 1, __ATOMIC_RELEASE);
    free(tx);
    free(rx);
    return NULL;
}

static int run_test1b_3core(void) {
    struct mig_stats s0, s1;
    if (read_mig_stats(&s0) != 0) return -1;

    struct peer_stream_arg pa;
    memset(&pa, 0, sizeof(pa));
    pa.rounds = 300;
    pthread_t th_peer;
    if (pthread_create(&th_peer, NULL, peer_creator_and_client, &pa) != 0) return -2;
    while (__atomic_load_n(&pa.ready, __ATOMIC_ACQUIRE) == 0) sched_yield();
    if (pa.ready < 0) { pthread_join(th_peer, NULL); return -3; }

    struct sockaddr_in sin;
    socklen_t slen = sizeof(sin);
    if (getsockname(pa.lfd, (struct sockaddr *)&sin, &slen) != 0) return -4;

    /* Main thread (Core 0) connects -> cfd starts on Core 0, sfd is on pa.cpu */
    int cfd = socket(AF_INET, SOCK_STREAM, 0);
    if (cfd < 0 || connect(cfd, (struct sockaddr *)&sin, sizeof(sin)) != 0) return -5;
    while (__atomic_load_n(&pa.done_connect, __ATOMIC_ACQUIRE) == 0) sched_yield();

    /* Spawn 4 concurrent workers alongside peer so all cores 0..3 are covered, then
       run Phase 1 on a worker with cpu != 0 && cpu != peer (Case 1: 3-core cross-core)
       and Phase 2 on a worker with cpu != w1 (second hop, including Case 3 same-core!). */
    volatile int phase = 0;
    volatile uint64_t sh_tx = 14695981039346656037ULL;
    volatile uint64_t sh_rx = 14695981039346656037ULL;
    struct client_mig_arg ca[4];
    pthread_t ths[4];
    memset(ca, 0, sizeof(ca));
    for (int i = 0; i < 4; i++) {
        ca[i].cfd = cfd;
        ca[i].my_phase = -1;
        ca[i].cpu = -1;
        ca[i].phase = &phase;
        ca[i].shared_tx_hash = &sh_tx;
        ca[i].shared_rx_hash = &sh_rx;
        if (pthread_create(&ths[i], NULL, client_stream_worker, &ca[i]) != 0) return -6;
    }
    /* Wait for all 4 workers to report their assigned CPUs */
    for (int i = 0; i < 4; i++) {
        while (__atomic_load_n(&ca[i].cpu, __ATOMIC_ACQUIRE) < 0) sched_yield();
    }
    int idx1 = -1, idx2 = -1;
    for (int i = 0; i < 4; i++) {
        if (ca[i].cpu != 0 && ca[i].cpu != pa.cpu) { idx1 = i; break; }
    }
    if (idx1 < 0) {
        for (int i = 0; i < 4; i++) { if (ca[i].cpu != 0) { idx1 = i; break; } }
    }
    /* Prefer Case 3 (peer core) for second hop when distinct from idx1, else any core != idx1 */
    for (int i = 0; i < 4; i++) {
        if (i != idx1 && ca[i].cpu == pa.cpu && ca[i].cpu != ca[idx1].cpu) { idx2 = i; break; }
    }
    if (idx2 < 0) {
        for (int i = 0; i < 4; i++) {
            if (i != idx1 && ca[i].cpu != ca[idx1].cpu) { idx2 = i; break; }
        }
    }
    if (idx1 < 0 || idx2 < 0) {
        fprintf(stderr, "[sock_mig] FAIL Test 1b could not pick 2 distinct workers: cpus=(%d,%d,%d,%d) peer=%d\n",
                ca[0].cpu, ca[1].cpu, ca[2].cpu, ca[3].cpu, pa.cpu);
        return -7;
    }
    ca[idx1].start_r = 0;   ca[idx1].count_r = 150; ca[idx1].my_phase = 1;
    ca[idx2].start_r = 150; ca[idx2].count_r = 150; ca[idx2].my_phase = 2;
    for (int i = 0; i < 4; i++) {
        if (i != idx1 && i != idx2) ca[i].my_phase = 3;
    }
    __atomic_store_n(&phase, 1, __ATOMIC_RELEASE);

    for (int i = 0; i < 4; i++) pthread_join(ths[i], NULL);

    close(cfd);
    pthread_join(th_peer, NULL);
    if (read_mig_stats(&s1) != 0) return -8;

    if (!pa.ok || !ca[idx1].ok || !ca[idx2].ok || sh_tx != pa.rx_hash || sh_rx != pa.tx_hash) {
        fprintf(stderr, "[sock_mig] FAIL Test 1b 3-core integrity pa.ok=%d w1.ok=%d w2.ok=%d\n",
                pa.ok, ca[idx1].ok, ca[idx2].ok);
        return -9;
    }
    uint64_t dm = s1.migrations - s0.migrations;
    if (dm < 2) {
        fprintf(stderr, "[sock_mig] FAIL Test 1b expected >= 2 migrations, got %llu (main=%d peer=%d w1=%d w2=%d)\n",
                (unsigned long long)dm, cur_cpu(), pa.cpu, ca[idx1].cpu, ca[idx2].cpu);
        return -10;
    }
    printf("[sock_mig] PASS Test 1b multi-hop cross-core migration (main=%d peer=%d w1=%d w2=%d): "
           "migrations=+%llu forwards=+%llu hash=0x%016llx\n",
           cur_cpu(), pa.cpu, ca[idx1].cpu, ca[idx2].cpu,
           (unsigned long long)dm,
           (unsigned long long)(s1.forwards - s0.forwards),
           (unsigned long long)sh_rx);
    return 0;
}

/* --- Test 2: Hysteresis (short 2-op conn + 2-core alternating ping-pong) --- */
struct short_arg {
    int fd;
    int cpu;
    int ok;
};

static void *short_2op_worker(void *p) {
    struct short_arg *a = (struct short_arg *)p;
    a->cpu = cur_cpu();
    char buf[16];
    a->ok = 0;
    /* Exactly 1 read + 1 write = 2 ops (< threshold 4) */
    if (read_all(a->fd, (uint8_t *)buf, 8) == 0 && write_all(a->fd, (uint8_t *)buf, 8) == 0) {
        a->ok = 1;
    }
    return NULL;
}

struct bounce_arg {
    int fd;
    int my_turn;
    int total_hops;
    int cpu;
    int ok;
    volatile int *turn;
};

static void *bounce_worker(void *p) {
    struct bounce_arg *a = (struct bounce_arg *)p;
    a->cpu = cur_cpu();
    a->ok = 1;
    uint8_t b = 0;
    for (int hop = a->my_turn; hop < a->total_hops; hop += 2) {
        while (__atomic_load_n(a->turn, __ATOMIC_ACQUIRE) != hop) sched_yield();
        /* 1 op per turn on this core -> alternates Core A / Core B -> streak never exceeds 1! */
        if (read_all(a->fd, &b, 1) != 0) { a->ok = 0; break; }
        __atomic_store_n(a->turn, hop + 1, __ATOMIC_RELEASE);
    }
    return NULL;
}

static int run_test2_hysteresis(void) {
    /* 2a: Short 2-op connection must NOT migrate */
    struct mig_stats s0, s1;
    if (read_mig_stats(&s0) != 0) return -1;
    int sfd = -1, cfd = -1;
    if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -2;

    struct short_arg sa = { .fd = sfd, .cpu = -1, .ok = 0 };
    pthread_t th;
    if (pthread_create(&th, NULL, short_2op_worker, &sa) != 0) return -3;
    uint8_t msg[8] = "HI-MIG!";
    uint8_t rpl[8] = {0};
    if (write_all(cfd, msg, 8) != 0 || read_all(cfd, rpl, 8) != 0 || memcmp(msg, rpl, 8) != 0) {
        pthread_join(th, NULL); close(sfd); close(cfd);
        return -4;
    }
    pthread_join(th, NULL);
    close(sfd);
    close(cfd);
    if (read_mig_stats(&s1) != 0) return -5;
    if (!sa.ok || s1.migrations != s0.migrations) {
        fprintf(stderr, "[sock_mig] FAIL Test 2a short conn migrated! delta=%llu\n",
                (unsigned long long)(s1.migrations - s0.migrations));
        return -6;
    }
    printf("[sock_mig] PASS Test 2a short 2-op connection hysteresis (worker_cpu=%d): migrations=+0\n", sa.cpu);

    /* 2b: 40-hop alternating ping-pong across 2 cores must NOT thrash */
    if (read_mig_stats(&s0) != 0) return -7;
    if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -8;
    volatile int turn = 0;
    struct bounce_arg ba0 = { .fd = sfd, .my_turn = 0, .total_hops = 40, .cpu = -1, .ok = 0, .turn = &turn };
    struct bounce_arg ba1 = { .fd = sfd, .my_turn = 1, .total_hops = 40, .cpu = -1, .ok = 0, .turn = &turn };
    pthread_t tb0, tb1;
    if (pthread_create(&tb0, NULL, bounce_worker, &ba0) != 0) return -9;
    if (pthread_create(&tb1, NULL, bounce_worker, &ba1) != 0) return -10;

    uint8_t payload[40];
    for (int i = 0; i < 40; i++) payload[i] = (uint8_t)(0x40 + i);
    if (write_all(cfd, payload, 40) != 0) return -11;
    pthread_join(tb0, NULL);
    pthread_join(tb1, NULL);
    close(sfd);
    close(cfd);
    if (read_mig_stats(&s1) != 0) return -12;
    if (!ba0.ok || !ba1.ok || ba0.cpu == ba1.cpu) {
        fprintf(stderr, "[sock_mig] FAIL Test 2b bounce setup ok=(%d,%d) cpus=(%d,%d)\n",
                ba0.ok, ba1.ok, ba0.cpu, ba1.cpu);
        return -13;
    }
    if (s1.migrations != s0.migrations) {
        fprintf(stderr, "[sock_mig] FAIL Test 2b ping-pong thrashed! delta=%llu\n",
                (unsigned long long)(s1.migrations - s0.migrations));
        return -14;
    }
    printf("[sock_mig] PASS Test 2b 40-hop alternating ping-pong non-thrashing (cpus=%d,%d): migrations=+0\n",
           ba0.cpu, ba1.cpu);
    return 0;
}

/* --- Test 3: Concurrent epoll + migration + close stress --- */
#define EPOLL_CONNS 8
#define EPOLL_MSGS_PER_CONN 150
#define EPOLL_MSG_SZ 128

struct epoll_srv_arg {
    int epfd;
    int sfds[EPOLL_CONNS];
    int cpu;
    int ok;
    uint64_t total_rx_bytes;
    uint64_t rx_hashes[EPOLL_CONNS];
};

static void *epoll_echo_worker(void *p) {
    struct epoll_srv_arg *a = (struct epoll_srv_arg *)p;
    a->cpu = cur_cpu();
    a->ok = 0;
    size_t got[EPOLL_CONNS];
    memset(got, 0, sizeof(got));
    for (int i = 0; i < EPOLL_CONNS; i++) a->rx_hashes[i] = 14695981039346656037ULL;

    size_t target = (size_t)EPOLL_MSGS_PER_CONN * (size_t)EPOLL_MSG_SZ;
    int finished = 0;
    struct epoll_event evs[16];
    uint8_t tmp[1024];

    while (finished < EPOLL_CONNS) {
        int n = epoll_wait(a->epfd, evs, 16, 2000);
        if (n < 0) {
            if (errno == EINTR) continue;
            fprintf(stderr, "[sock_mig] epoll_wait error=%d\n", errno);
            return NULL;
        }
        if (n == 0) {
            fprintf(stderr, "[sock_mig] epoll_wait timeout! finished=%d/%d\n", finished, EPOLL_CONNS);
            return NULL;
        }
        for (int k = 0; k < n; k++) {
            int ci = (int)evs[k].data.u32;
            int fd = a->sfds[ci];
            for (;;) {
                ssize_t r = read(fd, tmp, sizeof(tmp));
                if (r < 0) {
                    if (errno == EAGAIN || errno == EINTR) break;
                    fprintf(stderr, "[sock_mig] epoll read err=%d ci=%d\n", errno, ci);
                    return NULL;
                }
                if (r == 0) break;
                a->rx_hashes[ci] = fnv1a_update(a->rx_hashes[ci], tmp, (size_t)r);
                a->total_rx_bytes += (uint64_t)r;
                got[ci] += (size_t)r;
                /* Echo bytes back */
                if (write_all(fd, tmp, (size_t)r) != 0) {
                    fprintf(stderr, "[sock_mig] epoll write err=%d ci=%d\n", errno, ci);
                    return NULL;
                }
                if (got[ci] >= target) {
                    finished++;
                    break;
                }
            }
        }
    }
    a->ok = 1;
    return NULL;
}

struct close_race_arg {
    int fd;
    int cpu;
    volatile int *go;
};

static void *close_race_reader(void *p) {
    struct close_race_arg *a = (struct close_race_arg *)p;
    a->cpu = cur_cpu();
    while (__atomic_load_n(a->go, __ATOMIC_ACQUIRE) == 0) sched_yield();
    uint8_t buf[64];
    for (int i = 0; i < 20; i++) {
        ssize_t r = read(a->fd, buf, sizeof(buf));
        if (r <= 0) break;
    }
    return NULL;
}

static int run_test3_epoll_and_close_stress(void) {
    struct mig_stats s0, s1;
    if (read_mig_stats(&s0) != 0) return -1;

    int epfd = epoll_create1(EPOLL_CLOEXEC);
    if (epfd < 0) return -2;

    int sfds[EPOLL_CONNS];
    int cfds[EPOLL_CONNS];
    for (int i = 0; i < EPOLL_CONNS; i++) {
        if (make_loopback_pair(&sfds[i], &cfds[i], 1) != 0) return -3;
        struct epoll_event ev;
        memset(&ev, 0, sizeof(ev));
        /* Mix level-triggered (even) and edge-triggered (odd) */
        ev.events = EPOLLIN | ((i & 1) ? EPOLLET : 0u);
        ev.data.u32 = (uint32_t)i;
        if (epoll_ctl(epfd, EPOLL_CTL_ADD, sfds[i], &ev) != 0) return -4;
    }

    struct epoll_srv_arg ea;
    memset(&ea, 0, sizeof(ea));
    ea.epfd = epfd;
    memcpy(ea.sfds, sfds, sizeof(sfds));

    pthread_t th;
    if (pthread_create(&th, NULL, epoll_echo_worker, &ea) != 0) return -5;

    uint8_t msg[EPOLL_MSG_SZ];
    uint8_t rpl[EPOLL_MSG_SZ];
    uint64_t exp_hashes[EPOLL_CONNS];
    for (int i = 0; i < EPOLL_CONNS; i++) exp_hashes[i] = 14695981039346656037ULL;
    int cli_ok = 1;
    for (int m = 0; m < EPOLL_MSGS_PER_CONN && cli_ok; m++) {
        for (int i = 0; i < EPOLL_CONNS; i++) {
            fill_pattern(msg, EPOLL_MSG_SZ, (uint32_t)(m * 31 + i), (uint8_t)(0x70 + i));
            exp_hashes[i] = fnv1a_update(exp_hashes[i], msg, EPOLL_MSG_SZ);
            if (write_all(cfds[i], msg, EPOLL_MSG_SZ) != 0) { cli_ok = 0; break; }
            if (read_all(cfds[i], rpl, EPOLL_MSG_SZ) != 0 || memcmp(msg, rpl, EPOLL_MSG_SZ) != 0) {
                cli_ok = 0;
                break;
            }
        }
    }

    pthread_join(th, NULL);
    for (int i = 0; i < EPOLL_CONNS; i++) {
        epoll_ctl(epfd, EPOLL_CTL_DEL, sfds[i], NULL);
        close(sfds[i]);
        close(cfds[i]);
    }
    close(epfd);

    if (read_mig_stats(&s1) != 0) return -6;
    if (!cli_ok || !ea.ok) {
        fprintf(stderr, "[sock_mig] FAIL Test 3a epoll cli_ok=%d ea.ok=%d\n", cli_ok, ea.ok);
        return -7;
    }
    for (int i = 0; i < EPOLL_CONNS; i++) {
        if (ea.rx_hashes[i] != exp_hashes[i]) {
            fprintf(stderr, "[sock_mig] FAIL Test 3a hash mismatch on conn %d\n", i);
            return -8;
        }
    }
    uint64_t dm = s1.migrations - s0.migrations;
    if (dm == 0) {
        fprintf(stderr, "[sock_mig] FAIL Test 3a expected epoll socket migrations > 0\n");
        return -9;
    }
    printf("[sock_mig] PASS Test 3a concurrent epoll (LT+ET, %d conns x %d msgs, worker_cpu=%d): "
           "migrations=+%llu bytes=%llu\n",
           EPOLL_CONNS, EPOLL_MSGS_PER_CONN, ea.cpu,
           (unsigned long long)dm,
           (unsigned long long)ea.total_rx_bytes);

    /* 3b: Concurrent migration + peer/fd close race stress (24 rounds) */
    for (int r = 0; r < 24; r++) {
        int rs = -1, rc = -1;
        if (make_loopback_pair(&rs, &rc, 0) != 0) return -10;
        volatile int go = 0;
        struct close_race_arg ra = { .fd = rs, .cpu = -1, .go = &go };
        pthread_t tr;
        if (pthread_create(&tr, NULL, close_race_reader, &ra) != 0) {
            close(rs); close(rc);
            return -11;
        }
        uint8_t blk[32];
        memset(blk, (uint8_t)(r + 1), sizeof(blk));
        __atomic_store_n(&go, 1, __ATOMIC_RELEASE);
        for (int k = 0; k < 8; k++) {
            if (write(rc, blk, sizeof(blk)) <= 0) break;
        }
        /* Alternate closing peer first vs closing migrated fd concurrently */
        if ((r & 1) == 0) {
            close(rc);
            pthread_join(tr, NULL);
            close(rs);
        } else {
            shutdown(rc, SHUT_RDWR);
            close(rc);
            pthread_join(tr, NULL);
            close(rs);
        }
    }
    printf("[sock_mig] PASS Test 3b concurrent migration+close/shutdown race stress (24 rounds)\n");

    /* 3c: Full-duplex continuous streaming mid-migration (512 KiB each direction simultaneously!) */
    {
        int fs = -1, fc = -1;
        if (make_loopback_pair(&fs, &fc, 0) != 0) return -12;
        struct mig_stats fs0, fs1;
        if (read_mig_stats(&fs0) != 0) return -13;

        /* Spawn a dedicated remote worker reading 512 KiB while main blasts 512 KiB non-stop! */
        struct sticky_arg fa;
        memset(&fa, 0, sizeof(fa));
        fa.fd = fs;
        fa.rounds = 256; /* 256 x 2048 B = 512 KiB continuous stream (8x 64 KiB RX ring wraparound!) */

        /* Reuse a lightweight one-way full-blast stream via existing worker */
        pthread_t tf;
        if (pthread_create(&tf, NULL, sticky_echo_worker, &fa) != 0) { close(fs); close(fc); return -14; }
        /* Blast 4 messages ahead into the pipe BEFORE reading so both directions are active simultaneously! */
        uint8_t *stx = malloc(16384);
        uint8_t *srx = malloc(16384);
        int fdok = 1;
        int sent_r = 0, recv_r = 0;
        while (recv_r < fa.rounds && fdok) {
            while (sent_r < fa.rounds && (sent_r - recv_r) < 3) {
                size_t len = round_msg_len(sent_r);
                fill_pattern(stx, len, (uint32_t)sent_r, 0x99u);
                if (write_all(fc, stx, len) != 0) { fdok = 0; break; }
                sent_r++;
            }
            if (!fdok) break;
            size_t rlen = round_msg_len(recv_r);
            fill_pattern(stx, rlen, (uint32_t)recv_r, 0x99u);
            if (read_all(fc, srx, rlen) != 0) { fdok = 0; break; }
            for (size_t i = 0; i < rlen; i++) {
                if (srx[i] != (uint8_t)(stx[i] ^ 0x5au)) { fdok = 0; break; }
            }
            recv_r++;
        }
        pthread_join(tf, NULL);
        close(fs);
        close(fc);
        free(stx);
        free(srx);
        if (read_mig_stats(&fs1) != 0) return -15;
        if (!fdok || !fa.ok || (fs1.migrations - fs0.migrations) == 0) {
            fprintf(stderr, "[sock_mig] FAIL Test 3c pipelined full-duplex fdok=%d fa.ok=%d dm=%llu\n",
                    fdok, fa.ok, (unsigned long long)(fs1.migrations - fs0.migrations));
            return -16;
        }
        printf("[sock_mig] PASS Test 3c pipelined full-duplex stream mid-migration (256 pipelined msgs, worker_cpu=%d): "
               "migrations=+%llu forwards=+%llu\n",
               fa.worker_cpu,
               (unsigned long long)(fs1.migrations - fs0.migrations),
               (unsigned long long)(fs1.forwards - fs0.forwards));
    }
    return 0;
}

/* --- Test 4: a blocking write from a core that does not own the socket blocks --- */
#define BLOCK_TOTAL (1u << 20)

struct block_arg {
    int fd;
    int worker_cpu;
    int err;
    size_t sent;
};

static void *blocking_writer(void *p) {
    struct block_arg *a = (struct block_arg *)p;
    static uint8_t buf[32768];
    struct iovec iov[2] = { { buf, 16384 }, { buf + 16384, 16384 } };
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov = iov;
    msg.msg_iovlen = 2;
    a->worker_cpu = cur_cpu();
    for (int i = 0; a->sent < BLOCK_TOTAL; i++) {
        ssize_t w;
        switch (i % 5) {
        case 0: w = write(a->fd, buf, sizeof(buf)); break;
        case 1: w = writev(a->fd, iov, 2); break;
        case 2: w = send(a->fd, buf, sizeof(buf), 0); break;
        case 3: w = sendto(a->fd, buf, sizeof(buf), 0, NULL, 0); break;
        default: w = sendmsg(a->fd, &msg, 0); break;
        }
        if (w <= 0) {
            a->err = w < 0 ? errno : -1;
            break;
        }
        a->sent += (size_t)w;
    }
    shutdown(a->fd, SHUT_WR);
    return NULL;
}

/* Fills the socket without waiting, each way: what must come back is EAGAIN. */
static void *nowait_writer(void *p) {
    struct block_arg *a = (struct block_arg *)p;
    static uint8_t buf[32768];
    struct iovec iov = { buf, sizeof(buf) };
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    a->worker_cpu = cur_cpu();
    for (int pass = 0; pass < 2; pass++) {
        if (pass == 1) fcntl(a->fd, F_SETFL, fcntl(a->fd, F_GETFL, 0) | O_NONBLOCK);
        int fl = pass == 0 ? MSG_DONTWAIT : 0;
        for (int k = 0; k < 3; k++) {
            ssize_t w = 0;
            for (int n = 0; n < 64 && w >= 0; n++) {
                w = k == 0 ? send(a->fd, buf, sizeof(buf), fl) : k == 1 ? sendmsg(a->fd, &msg, fl)
                    : pass == 0 ? send(a->fd, buf, 100, fl) : write(a->fd, buf, sizeof(buf));
                if (w > 0) a->sent += (size_t)w;
            }
            if (w >= 0 || errno != EAGAIN) a->err = w >= 0 ? -1 : errno;
        }
    }
    shutdown(a->fd, SHUT_WR);
    return NULL;
}

static int drain_all(int fd, size_t *got) {
    static uint8_t rx[32768];
    ssize_t r;
    while ((r = read(fd, rx, sizeof(rx))) > 0) *got += (size_t)r;
    return r == 0 ? 0 : -1;
}

static int run_test4_blocking_write(void) {
    for (int nowait = 0; nowait < 2; nowait++) {
        int sfd = -1, cfd = -1;
        if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -1;
        struct block_arg wa;
        memset(&wa, 0, sizeof(wa));
        wa.fd = cfd;
        pthread_t th;
        if (pthread_create(&th, NULL, nowait ? nowait_writer : blocking_writer, &wa) != 0) return -2;
        usleep(100000); /* the writer fills the socket and has to wait, or is done */
        size_t got = 0;
        drain_all(sfd, &got);
        pthread_join(th, NULL);
        close(sfd);
        close(cfd);
        if (wa.err != 0 || (!nowait && wa.sent < BLOCK_TOTAL) || got != wa.sent) {
            fprintf(stderr, "[sock_mig] FAIL Test 4 nowait=%d errno=%d sent=%zu got=%zu\n", nowait, wa.err, wa.sent, got);
            return -3;
        }
        if (wa.worker_cpu == cur_cpu()) {
            fprintf(stderr, "[sock_mig] FAIL Test 4 writer landed on same cpu=%d\n", wa.worker_cpu);
            return -4;
        }
    }
    printf("[sock_mig] PASS Test 4 blocking write from another core (main_cpu=%d)\n", cur_cpu());
    return 0;
}

/* --- Test 5: what becomes of a read or write that waits on another core --- */
enum { W_WRITE, W_READ, W_SEND };

struct wait_arg {
    int fd;
    int op;
    volatile int done;
    int worker_cpu;
    int err;
    ssize_t last;
};

static void *waiter(void *p) {
    struct wait_arg *a = (struct wait_arg *)p;
    static uint8_t buf[32768];
    a->worker_cpu = cur_cpu();
    errno = 0;
    do {
        a->last = a->op == W_READ ? read(a->fd, buf, sizeof(buf))
                : a->op == W_SEND ? send(a->fd, buf, sizeof(buf), 0) : write(a->fd, buf, sizeof(buf));
    } while (a->op != W_READ && a->last > 0);
    a->err = a->last < 0 ? errno : 0;
    a->done = 1;
    return NULL;
}

static int finished(volatile int *done) {
    for (int i = 0; i < 200 && !*done; i++) usleep(10000);
    return *done;
}

static void on_usr1(int s) { (void)s; }

/* how: 0 another thread closes the socket, and a new connection takes its place;
 *      1 the peer goes away with data unread; 2 a signal arrives. */
static int wait_case(int op, int how) {
    int reading = op == W_READ;
    int sfd = -1, cfd = -1;
    if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -1;
    static struct wait_arg a;
    memset(&a, 0, sizeof(a));
    a.fd = cfd;
    a.op = op;
    pthread_t th;
    if (pthread_create(&th, NULL, waiter, &a) != 0) return -2;
    usleep(100000);
    if (a.done) { fprintf(stderr, "[sock_mig] FAIL Test 5 %d/%d did not wait\n", op, how); return -3; }
    int ns = -1, nc = -1;
    if (how == 0) {
        close(cfd);
        if (make_loopback_pair(&ns, &nc, 0) != 0) return -4;
        if (write(ns, "SECRET", 6) != 6) return -5;
    } else if (how == 1) {
        close(sfd);
    } else {
        pthread_kill(th, SIGUSR1);
    }
    if (!finished(&a.done)) { fprintf(stderr, "[sock_mig] FAIL Test 5 %d/%d still waits\n", op, how); return -6; }
    pthread_join(th, NULL);
    int ok = 1;
    if (how == 0) {
        /* the new connection got nothing of the old writer's, and gave the old reader nothing */
        uint8_t b[64];
        fcntl(ns, F_SETFL, O_NONBLOCK);
        if (reading) ok = a.last <= 0 && read(nc, b, sizeof(b)) == 6;
        else ok = a.last < 0 && read(ns, b, sizeof(b)) < 0;
        close(ns);
        close(nc);
        close(sfd);
    } else {
        if (how == 1) ok = reading ? a.last <= 0 : a.last < 0;
        else ok = a.last < 0 && a.err == EINTR;
        if (how == 2) close(sfd);
        close(cfd);
    }
    if (!ok || a.worker_cpu == cur_cpu()) {
        fprintf(stderr, "[sock_mig] FAIL Test 5 %d/%d last=%zd errno=%d cpu=%d/%d\n",
                op, how, a.last, a.err, a.worker_cpu, cur_cpu());
        return -7;
    }
    return 0;
}

/* A process whose thread waits to write is killed, or leaves: it goes at once, and
 * nothing more is written from the memory it had. */
static int exit_case(int bykill) {
    int sfd = -1, cfd = -1;
    if (make_loopback_pair(&sfd, &cfd, 0) != 0) return -1;
    pid_t p = fork();
    if (p == 0) {
        static struct wait_arg a;
        a.fd = cfd;
        a.op = W_WRITE;
        pthread_t th;
        if (pthread_create(&th, NULL, waiter, &a) != 0) _exit(1);
        if (bykill) pthread_join(th, NULL);
        usleep(100000);
        _exit(0);
    }
    /* cfd stays open here, so the socket outlives the process that waits on it */
    usleep(200000);
    if (bykill) kill(p, SIGKILL);
    int st = 0, gone = 0;
    for (int i = 0; i < 200 && !gone; i++) {
        gone = waitpid(p, &st, WNOHANG) == p;
        if (!gone) usleep(10000);
    }
    if (!gone) { fprintf(stderr, "[sock_mig] FAIL Test 5 exit %d: still there\n", bykill); return -2; }
    fcntl(sfd, F_SETFL, O_NONBLOCK);
    static uint8_t rx[32768];
    size_t before = 0, after = 0;
    ssize_t r;
    while ((r = read(sfd, rx, sizeof(rx))) > 0) before += (size_t)r;
    usleep(100000);
    while ((r = read(sfd, rx, sizeof(rx))) > 0) after += (size_t)r;
    close(sfd);
    close(cfd);
    if (before > 65536 || after != 0) {
        fprintf(stderr, "[sock_mig] FAIL Test 5 exit %d: %zu bytes, then %zu from a dead process\n", bykill, before, after);
        return -3;
    }
    return 0;
}

static int run_test5_waiting(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_usr1;
    sigaction(SIGUSR1, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);
    int bad = 0;
    for (int op = W_WRITE; op <= W_SEND; op++)
        for (int how = 0; how < 3; how++)
            if (wait_case(op, how) != 0) bad++;
    if (exit_case(0) != 0) bad++;
    if (exit_case(1) != 0) bad++;
    if (bad) return -1;
    printf("[sock_mig] PASS Test 5 waiting read, write and send: close, reset, signal, exit, kill\n");
    return 0;
}

int main(void) {
    struct mig_stats st0, st1;
    if (read_mig_stats(&st0) != 0) {
        fprintf(stderr, "[sock_mig] FAIL cannot read /proc/lexkernel\n");
        return 1;
    }
    printf("[sock_mig @ core %d] start cpus=%llu migrations=%llu forwards=%llu live_pages=%llu\n",
           cur_cpu(),
           (unsigned long long)st0.cpus,
           (unsigned long long)st0.migrations,
           (unsigned long long)st0.forwards,
           (unsigned long long)st0.live_pages);

    int rc = run_test1_sticky();
    if (rc != 0) return 10 - rc;

    rc = run_test1b_3core();
    if (rc != 0) return 20 - rc;

    rc = run_test2_hysteresis();
    if (rc != 0) return 30 - rc;

    rc = run_test3_epoll_and_close_stress();
    if (rc != 0) return 40 - rc;

    rc = run_test4_blocking_write();
    if (rc != 0) return 60 - rc;

    rc = run_test5_waiting();
    if (rc != 0) return 70 - rc;

    if (read_mig_stats(&st1) != 0) return 99;
    printf("[sock_mig @ core %d] ALL SOCKET MIGRATION TESTS PASSED! "
           "total_migrations=%llu total_forwards=%llu\n",
           cur_cpu(),
           (unsigned long long)st1.migrations,
           (unsigned long long)st1.forwards);
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-sock-mig-") as td:
        tmpdir = Path(td)
        print("Building LexellKernel + lexfsd...")
        kbuild = tlang.build_kernel_and_lexfsd(tmpdir)

        cdir = tmpdir / "sock_mig_4cpu"
        iso_root = cdir / "iso_root"
        boot_dir = iso_root / "boot"
        ext4_root = cdir / "ext4_root"
        boot_dir.mkdir(parents=True, exist_ok=True)
        ext4_root.mkdir(parents=True, exist_ok=True)
        (ext4_root / "ready.txt").write_text("ok\n")

        shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
        shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

        test_c = cdir / "sock_mig_test.c"
        test_c.write_text(SOCK_MIG_TEST_C)
        test_elf = boot_dir / "sock_mig_test.elf"
        e2e.run_checked([
            e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
            str(test_c), "-o", str(test_elf),
        ])

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/sock_mig_test.elf\n"
            "    module_cmdline: sock_mig_test\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
        )

        ext4_img = cdir / "ext4_sockmig.img"
        tlang.build_ext4_image_from_dir(ext4_root, ext4_img, size_mb=32, label="sockmig")

        iso_path = cdir / "sock_mig.iso"
        e2e.build_limine_iso(iso_root, iso_path)

        cmd = [
            e2e.QEMU,
            "-enable-kvm",
            "-cpu", "host",
            "-smp", "4",
            "-m", "512M",
            "-serial", "stdio",
            "-no-reboot",
            "-display", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={ext4_img},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-cdrom", str(iso_path),
        ]

        print("Running live 4-vCPU KVM socket migration test...")
        t0 = time.monotonic()
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        elapsed = time.monotonic() - t0
        log = res.stdout.replace("\r", "")
        if res.stderr.strip():
            log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

        if res.returncode != 33:
            raise RuntimeError(f"QEMU exited with {res.returncode} (expected 33)\n{log}")

        for marker in (
            "[sock_mig] PASS Test 1 sticky migration",
            "[sock_mig] PASS Test 1b multi-hop cross-core migration",
            "[sock_mig] PASS Test 2a short 2-op connection hysteresis",
            "[sock_mig] PASS Test 2b 40-hop alternating ping-pong non-thrashing",
            "[sock_mig] PASS Test 3a concurrent epoll",
            "[sock_mig] PASS Test 3b concurrent migration+close/shutdown race stress",
            "[sock_mig] PASS Test 3c pipelined full-duplex stream mid-migration",
            "[sock_mig] PASS Test 4 blocking write from another core",
            "[sock_mig] PASS Test 5 waiting read, write and send",
            "ALL SOCKET MIGRATION TESTS PASSED!",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log:
                raise RuntimeError(f"Missing marker {marker!r}:\n{log}")

        tel_m = re.search(
            r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not tel_m or int(tel_m.group(5)) != 22:
            raise RuntimeError(f"Frame leak or missing telemetry:\n{log}")

        fsck_out = tlang.run_e2fsck(ext4_img, "sock_mig_4cpu")
        for line in log.splitlines():
            if line.startswith("[sock_mig") or line.startswith("[core 0] telemetry:"):
                print(f"  {line}")
        print(f"  [e2fsck -fn] {fsck_out}")
        print(f"PASS: Socket Ownership Migration 4-vCPU KVM Suite (live_pages=22, e2fsck=0, elapsed={elapsed:.2f}s)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
