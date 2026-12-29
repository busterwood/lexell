#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 4:
POSIX interval timers (222-226: timer_create, timer_settime, timer_gettime,
timer_getoverrun, timer_delete) and pidfd syscalls (434 pidfd_open,
424 pidfd_send_signal, 438 pidfd_getfd) + waitid(P_PIDFD) + poll/epoll.
"""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"
DEFAULT_CACHE_DIR = os.environ.get("LEXKERNEL_CACHE_DIR") or "/tmp/lexkernel-cache-kselftest"

C_SOURCE = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_timer_create
#define SYS_timer_create     222
#endif
#ifndef SYS_timer_settime
#define SYS_timer_settime    223
#endif
#ifndef SYS_timer_gettime
#define SYS_timer_gettime    224
#endif
#ifndef SYS_timer_getoverrun
#define SYS_timer_getoverrun 225
#endif
#ifndef SYS_timer_delete
#define SYS_timer_delete     226
#endif
#ifndef SYS_pidfd_send_signal
#define SYS_pidfd_send_signal 424
#endif
#ifndef SYS_pidfd_open
#define SYS_pidfd_open        434
#endif
#ifndef SYS_pidfd_getfd
#define SYS_pidfd_getfd       438
#endif
#ifndef SYS_memfd_create
#define SYS_memfd_create      319
#endif
#ifndef SYS_gettid
#define SYS_gettid            186
#endif

#ifndef P_PIDFD
#define P_PIDFD 3
#endif
#ifndef PIDFD_NONBLOCK
#define PIDFD_NONBLOCK O_NONBLOCK
#endif
#ifndef SIGEV_THREAD_ID
#define SIGEV_THREAD_ID 4
#endif
#ifndef SI_TIMER
#define SI_TIMER -2
#endif
#ifndef SI_QUEUE
#define SI_QUEUE -1
#endif

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE4_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static long k_timer_create(clockid_t clk, struct sigevent *sev, int *tid) {
    return syscall(SYS_timer_create, clk, sev, tid);
}
static long k_timer_settime(int tid, int flags, const struct itimerspec *nv, struct itimerspec *ov) {
    return syscall(SYS_timer_settime, tid, flags, nv, ov);
}
static long k_timer_gettime(int tid, struct itimerspec *cv) {
    return syscall(SYS_timer_gettime, tid, cv);
}
static long k_timer_getoverrun(int tid) {
    return syscall(SYS_timer_getoverrun, tid);
}
static long k_timer_delete(int tid) {
    return syscall(SYS_timer_delete, tid);
}
static int k_pidfd_open(pid_t pid, unsigned int flags) {
    return (int)syscall(SYS_pidfd_open, pid, flags);
}
static int k_pidfd_send_signal(int pidfd, int sig, siginfo_t *info, unsigned int flags) {
    return (int)syscall(SYS_pidfd_send_signal, pidfd, sig, info, flags);
}
static int k_pidfd_getfd(int pidfd, int targetfd, unsigned int flags) {
    return (int)syscall(SYS_pidfd_getfd, pidfd, targetfd, flags);
}
static int k_waitid(int idtype, int id, siginfo_t *infop, int options, void *rusage) {
    return (int)syscall(SYS_waitid, idtype, id, infop, options, rusage);
}

static void sleep_ms(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

struct sig_stats {
    volatile int count;
    volatile int last_sig;
    volatile int last_code;
    volatile int last_tid;
    volatile int last_overrun;
    volatile void *last_ptr;
    volatile int last_int;
    volatile long last_handler_tid;
};

static struct sig_stats g_stats;

static void stats_handler(int sig, siginfo_t *si, void *uc) {
    (void)uc;
    g_stats.count++;
    g_stats.last_sig = sig;
    g_stats.last_handler_tid = syscall(SYS_gettid);
    if (si) {
        g_stats.last_code = si->si_code;
        g_stats.last_tid = si->si_timerid;
        g_stats.last_overrun = si->si_overrun;
        g_stats.last_ptr = si->si_ptr;
        g_stats.last_int = si->si_int;
    }
}

static void install_siginfo_handler(int sig) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = stats_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESTART;
    sigemptyset(&sa.sa_mask);
    sigaction(sig, &sa, NULL);
}

static int test_posix_timers_basic(void) {
    install_siginfo_handler(SIGALRM);
    install_siginfo_handler(SIGUSR1);

    /* 1. Default NULL sigevent (CLOCK_MONOTONIC -> SIGALRM, one-shot + old_value). */
    memset((void *)&g_stats, 0, sizeof(g_stats));
    int tid = -1;
    CHECK(k_timer_create(CLOCK_MONOTONIC, NULL, &tid) == 0 && tid >= 0, "timer_create NULL sev");

    struct itimerspec its = {
        .it_interval = { 0, 200000000L },
        .it_value    = { 0, 500000000L },
    };
    struct itimerspec old = { 0 };
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm 500ms");

    its.it_interval.tv_nsec = 0;
    its.it_value.tv_nsec = 40000000L; /* 40ms one-shot */
    CHECK(k_timer_settime(tid, 0, &its, &old) == 0, "rearm 40ms with old_value");
    CHECK(old.it_interval.tv_sec == 0 && old.it_interval.tv_nsec == 200000000L, "old interval 200ms");
    CHECK(old.it_value.tv_sec == 0 && old.it_value.tv_nsec > 0 && old.it_value.tv_nsec <= 500000000L, "old value in range");

    for (int i = 0; i < 60 && g_stats.count == 0; i++) sleep_ms(10);
    CHECK(g_stats.count == 1, "one-shot timer fired once");
    CHECK(g_stats.last_sig == SIGALRM, "default signal is SIGALRM");
    CHECK(g_stats.last_code == SI_TIMER, "si_code is SI_TIMER");
    CHECK(g_stats.last_tid == tid, "si_timerid matches");
    CHECK(g_stats.last_overrun == 0, "no overrun on one-shot");
    CHECK(k_timer_getoverrun(tid) == 0, "timer_getoverrun == 0");

    struct itimerspec cur = { 0 };
    CHECK(k_timer_gettime(tid, &cur) == 0, "timer_gettime after one-shot");
    CHECK(cur.it_value.tv_sec == 0 && cur.it_value.tv_nsec == 0, "disarmed after one-shot");
    CHECK(k_timer_delete(tid) == 0, "timer_delete");

    /* 2. Periodic repeating timer with SIGEV_SIGNAL & sival_ptr. */
    memset((void *)&g_stats, 0, sizeof(g_stats));
    int marker = 0x55aa;
    struct sigevent sev;
    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = SIGEV_SIGNAL;
    sev.sigev_signo = SIGUSR1;
    sev.sigev_value.sival_ptr = &marker;
    CHECK(k_timer_create(CLOCK_REALTIME, &sev, &tid) == 0, "timer_create CLOCK_REALTIME SIGUSR1");

    its.it_value.tv_sec = 0;
    its.it_value.tv_nsec = 25000000L;
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 25000000L;
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm periodic 25ms");
    for (int i = 0; i < 60 && g_stats.count < 3; i++) sleep_ms(10);
    CHECK(g_stats.count >= 3, "periodic timer fired >=3 times");
    CHECK(g_stats.last_sig == SIGUSR1, "signal is SIGUSR1");
    CHECK(g_stats.last_ptr == &marker, "si_ptr preserved");
    CHECK(k_timer_delete(tid) == 0, "delete periodic");

    /* 3. TIMER_ABSTIME (future + past) on CLOCK_MONOTONIC and CLOCK_REALTIME. */
    memset((void *)&g_stats, 0, sizeof(g_stats));
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "timer_create abstime mono");
    struct timespec now;
    CHECK(clock_gettime(CLOCK_MONOTONIC, &now) == 0, "clock_gettime mono");
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 0;
    its.it_value.tv_sec = now.tv_sec + (now.tv_nsec + 40000000L) / 1000000000L;
    its.it_value.tv_nsec = (now.tv_nsec + 40000000L) % 1000000000L;
    CHECK(k_timer_settime(tid, TIMER_ABSTIME, &its, NULL) == 0, "arm abstime +40ms");
    for (int i = 0; i < 60 && g_stats.count == 0; i++) sleep_ms(10);
    CHECK(g_stats.count == 1, "abstime future fired");

    /* Past ABSTIME on CLOCK_REALTIME -> fires immediately. */
    CHECK(k_timer_delete(tid) == 0, "del mono abstime");
    memset((void *)&g_stats, 0, sizeof(g_stats));
    CHECK(k_timer_create(CLOCK_REALTIME, &sev, &tid) == 0, "timer_create abstime real");
    CHECK(clock_gettime(CLOCK_REALTIME, &now) == 0, "clock_gettime real");
    its.it_value.tv_sec = (now.tv_sec > 1) ? (now.tv_sec - 1) : 0;
    its.it_value.tv_nsec = 0;
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 0;
    CHECK(k_timer_settime(tid, TIMER_ABSTIME, &its, NULL) == 0, "arm abstime past");
    CHECK(g_stats.count == 1, "past abstime fired immediately");
    CHECK(k_timer_delete(tid) == 0, "del real abstime");

    /* 4. SIGEV_NONE. */
    memset((void *)&g_stats, 0, sizeof(g_stats));
    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = SIGEV_NONE;
    sev.sigev_signo = 0; /* ignored for SIGEV_NONE */
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "timer_create SIGEV_NONE");
    its.it_value.tv_sec = 0;
    its.it_value.tv_nsec = 50000000L;
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 50000000L;
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm SIGEV_NONE");
    sleep_ms(120);
    CHECK(g_stats.count == 0, "SIGEV_NONE delivers no signals");
    CHECK(k_timer_gettime(tid, &cur) == 0, "SIGEV_NONE gettime");
    CHECK(cur.it_interval.tv_nsec == 50000000L && (cur.it_value.tv_sec > 0 || cur.it_value.tv_nsec > 0), "SIGEV_NONE periodic remains armed");
    memset(&its, 0, sizeof(its));
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "disarm SIGEV_NONE");
    CHECK(k_timer_gettime(tid, &cur) == 0 && cur.it_value.tv_sec == 0 && cur.it_value.tv_nsec == 0, "SIGEV_NONE disarmed");
    CHECK(k_timer_delete(tid) == 0, "del SIGEV_NONE");

    printf("PASS: posix timers basic + ABSTIME + SIGEV_NONE\n");
    return 0;
}

static int test_posix_timers_overrun_and_cancel(void) {
    install_siginfo_handler(SIGUSR1);

    sigset_t set;
    sigemptyset(&set);
    sigaddset(&set, SIGUSR1);
    CHECK(sigprocmask(SIG_BLOCK, &set, NULL) == 0, "block SIGUSR1");

    /* 1. Overrun accumulation while blocked. */
    memset((void *)&g_stats, 0, sizeof(g_stats));
    int marker = 0x1234;
    struct sigevent sev;
    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = SIGEV_SIGNAL;
    sev.sigev_signo = SIGUSR1;
    sev.sigev_value.sival_ptr = &marker;
    int tid = -1;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "create overrun timer");

    struct itimerspec its = {
        .it_interval = { 0, 20000000L },
        .it_value    = { 0, 20000000L },
    };
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm 20ms periodic");
    sleep_ms(140);
    CHECK(g_stats.count == 0, "blocked SIGUSR1 not delivered yet");

    CHECK(sigprocmask(SIG_UNBLOCK, &set, NULL) == 0, "unblock SIGUSR1");
    CHECK(g_stats.count == 1, "coalesced into 1 signal on unblock");
    CHECK(g_stats.last_overrun >= 3, "si_overrun >= 3");
    long ov = k_timer_getoverrun(tid);
    CHECK(ov == g_stats.last_overrun, "timer_getoverrun matches si_overrun");
    CHECK(k_timer_delete(tid) == 0, "delete overrun timer");

    /* 2. Rearm cancels queued timer signal. */
    CHECK(sigprocmask(SIG_BLOCK, &set, NULL) == 0, "reblock SIGUSR1");
    memset((void *)&g_stats, 0, sizeof(g_stats));
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "create rearm timer");
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm rearm timer");
    sleep_ms(80);
    its.it_value.tv_sec = 10;
    its.it_value.tv_nsec = 0;
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 0;
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "rearm to 10s");
    CHECK(sigprocmask(SIG_UNBLOCK, &set, NULL) == 0, "unblock after rearm");
    CHECK(g_stats.count == 0, "rearm cancelled pending timer signal");
    CHECK(k_timer_delete(tid) == 0, "delete rearm timer");

    /* 3. Delete cancels queued timer signal. */
    CHECK(sigprocmask(SIG_BLOCK, &set, NULL) == 0, "block for delete test");
    memset((void *)&g_stats, 0, sizeof(g_stats));
    its.it_value.tv_sec = 0;
    its.it_value.tv_nsec = 20000000L;
    its.it_interval.tv_sec = 0;
    its.it_interval.tv_nsec = 20000000L;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "create delete timer");
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm delete timer");
    sleep_ms(80);
    CHECK(k_timer_delete(tid) == 0, "delete while pending");
    CHECK(sigprocmask(SIG_UNBLOCK, &set, NULL) == 0, "unblock after delete");
    CHECK(g_stats.count == 0, "delete cancelled pending timer signal");

    printf("PASS: posix timers overrun + rearm/delete cancellation\n");
    return 0;
}

struct thread_timer_ctx {
    volatile long worker_tid;
    volatile int ready;
    volatile int stop;
    int timer_from_thread_ok;
};

static void *timer_thread_fn(void *arg) {
    struct thread_timer_ctx *ctx = (struct thread_timer_ctx *)arg;
    ctx->worker_tid = syscall(SYS_gettid);
    ctx->ready = 1;

    /* Exercise CLONE_THREAD proxying for timer_* syscalls from worker thread too. */
    int wtid = -1;
    struct sigevent sev;
    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = SIGEV_NONE;
    if (k_timer_create(CLOCK_MONOTONIC, &sev, &wtid) == 0) {
        struct itimerspec its = { .it_interval = { 0, 0 }, .it_value = { 5, 0 } };
        struct itimerspec old = { 0 };
        struct itimerspec cur = { 0 };
        if (k_timer_settime(wtid, 0, &its, &old) == 0 &&
            k_timer_gettime(wtid, &cur) == 0 &&
            cur.it_value.tv_sec >= 4 &&
            k_timer_getoverrun(wtid) == 0 &&
            k_timer_delete(wtid) == 0) {
            ctx->timer_from_thread_ok = 1;
        }
    }

    while (!ctx->stop) sleep_ms(5);
    return NULL;
}

static int test_posix_timers_thread_id_and_errors(void) {
    install_siginfo_handler(SIGUSR2);

    struct thread_timer_ctx ctx = { 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, timer_thread_fn, &ctx) == 0, "pthread_create for SIGEV_THREAD_ID");
    while (!ctx.ready) sleep_ms(2);

    memset((void *)&g_stats, 0, sizeof(g_stats));
    struct sigevent sev;
    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = SIGEV_THREAD_ID;
    sev.sigev_signo = SIGUSR2;
    sev.sigev_notify_thread_id = (int)ctx.worker_tid;

    int tid = -1;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &tid) == 0, "timer_create SIGEV_THREAD_ID");
    struct itimerspec its = { .it_interval = { 0, 0 }, .it_value = { 0, 30000000L } };
    CHECK(k_timer_settime(tid, 0, &its, NULL) == 0, "arm SIGEV_THREAD_ID");

    for (int i = 0; i < 100 && g_stats.count == 0; i++) sleep_ms(10);
    ctx.stop = 1;
    pthread_join(th, NULL);

    CHECK(ctx.timer_from_thread_ok == 1, "worker thread timer_* proxying");
    CHECK(g_stats.count == 1, "SIGEV_THREAD_ID delivered once");
    CHECK(g_stats.last_handler_tid == ctx.worker_tid, "signal delivered to target worker thread");
    CHECK(k_timer_delete(tid) == 0, "delete SIGEV_THREAD_ID timer");

    /* Error cases. */
    int bad_tid = -1;
    errno = 0;
    CHECK(k_timer_create((clockid_t)-1, NULL, &bad_tid) == -1 && errno == EINVAL, "bad clock -1 -> EINVAL");
    errno = 0;
    CHECK(k_timer_create(99, NULL, &bad_tid) == -1 && errno == EINVAL, "bad clock 99 -> EINVAL");
    errno = 0;
    CHECK(k_timer_create(CLOCK_MONOTONIC, NULL, NULL) == -1 && errno == EFAULT, "NULL timerid -> EFAULT");

    memset(&sev, 0, sizeof(sev));
    sev.sigev_notify = 2; /* SIGEV_THREAD unsupported in kernel */
    sev.sigev_signo = SIGUSR1;
    errno = 0;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &bad_tid) == -1 && errno == EINVAL, "bad notify -> EINVAL");

    sev.sigev_notify = SIGEV_SIGNAL;
    sev.sigev_signo = 99;
    errno = 0;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &bad_tid) == -1 && errno == EINVAL, "bad signo -> EINVAL");

    sev.sigev_notify = SIGEV_THREAD_ID;
    sev.sigev_signo = SIGUSR1;
    sev.sigev_notify_thread_id = 30000;
    errno = 0;
    CHECK(k_timer_create(CLOCK_MONOTONIC, &sev, &bad_tid) == -1 && errno == EINVAL, "bad sigev tid -> EINVAL");

    CHECK(k_timer_create(CLOCK_MONOTONIC, NULL, &tid) == 0, "create for error checks");
    struct itimerspec bad_its = { .it_interval = { 0, 0 }, .it_value = { 0, 1000000000L } };
    errno = 0;
    CHECK(k_timer_settime(tid, 0, &bad_its, NULL) == -1 && errno == EINVAL, "tv_nsec >= 1e9 -> EINVAL");
    bad_its.it_value.tv_nsec = -1;
    errno = 0;
    CHECK(k_timer_settime(tid, 0, &bad_its, NULL) == -1 && errno == EINVAL, "tv_nsec < 0 -> EINVAL");
    bad_its.it_value.tv_nsec = 1000000L;
    bad_its.it_value.tv_sec = -1;
    errno = 0;
    CHECK(k_timer_settime(tid, 0, &bad_its, NULL) == -1 && errno == EINVAL, "tv_sec < 0 -> EINVAL");
    bad_its.it_value.tv_sec = 1;
    errno = 0;
    CHECK(k_timer_settime(tid, 2, &bad_its, NULL) == -1 && errno == EINVAL, "bad flags -> EINVAL");
    errno = 0;
    CHECK(k_timer_settime(tid, 0, NULL, NULL) == -1 && errno == EFAULT, "NULL new_value -> EFAULT");
    errno = 0;
    CHECK(k_timer_settime(tid, 0, &bad_its, (struct itimerspec *)0x1000) == -1 && errno == EFAULT, "bad old_value -> EFAULT");
    errno = 0;
    CHECK(k_timer_gettime(tid, NULL) == -1 && errno == EFAULT, "NULL curr_value -> EFAULT");

    /* Forked child must NOT inherit parent's timers. */
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for timer inheritance check");
    if (pid == 0) {
        struct itimerspec dummy;
        if (k_timer_gettime(tid, &dummy) == 0) _exit(10);
        if (errno != EINVAL) _exit(11);
        /* Also arm a timer in child and exit without deleting to test cleanup. */
        int ctid = -1;
        if (k_timer_create(CLOCK_MONOTONIC, NULL, &ctid) != 0) _exit(12);
        struct itimerspec cits = { .it_interval = { 0, 10000000L }, .it_value = { 0, 10000000L } };
        if (k_timer_settime(ctid, 0, &cits, NULL) != 0) _exit(13);
        _exit(0);
    }
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "child timer non-inheritance + cleanup");

    CHECK(k_timer_delete(tid) == 0, "delete timer");
    errno = 0;
    CHECK(k_timer_gettime(tid, &bad_its) == -1 && errno == EINVAL, "deleted timer gettime -> EINVAL");
    errno = 0;
    CHECK(k_timer_delete(tid) == -1 && errno == EINVAL, "double timer_delete -> EINVAL");

    printf("PASS: posix timers SIGEV_THREAD_ID + error cases + fork cleanup\n");
    return 0;
}

static volatile int g_child_sig = 0;
static volatile int g_child_si_code = 0;
static volatile int g_child_si_int = 0;

static void child_sig_handler(int sig, siginfo_t *si, void *uc) {
    (void)uc;
    g_child_sig = sig;
    if (si) {
        g_child_si_code = si->si_code;
        g_child_si_int = si->si_int;
    }
}

static int test_pidfd_lifecycle_and_signals(const char *self_path) {
    /* Validation errors on pidfd_open. */
    errno = 0;
    CHECK(k_pidfd_open(0, 0) == -1 && errno == EINVAL, "pidfd_open(0) -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_open(-1, 0) == -1 && errno == EINVAL, "pidfd_open(-1) -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_open(getpid(), 1) == -1 && errno == EINVAL, "pidfd_open bad flags -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_open(30000, 0) == -1 && errno == ESRCH, "pidfd_open missing pid -> ESRCH");

    /* pidfd_open on own process: CLOEXEC must be set, read -> EINVAL. */
    int self_pfd = k_pidfd_open(getpid(), 0);
    CHECK(self_pfd >= 0, "pidfd_open(self)");
    int fdflags = fcntl(self_pfd, F_GETFD);
    CHECK((fdflags & FD_CLOEXEC) != 0, "pidfd always has FD_CLOEXEC");
    char rbuf[8];
    errno = 0;
    CHECK(read(self_pfd, rbuf, sizeof(rbuf)) == -1 && errno == EINVAL, "read(pidfd) -> EINVAL");

    /* Non-blocking pidfd. */
    int self_pfd_nb = k_pidfd_open(getpid(), PIDFD_NONBLOCK);
    CHECK(self_pfd_nb >= 0, "pidfd_open(PIDFD_NONBLOCK)");
    CHECK((fcntl(self_pfd_nb, F_GETFL) & O_NONBLOCK) != 0, "PIDFD_NONBLOCK sets O_NONBLOCK");
    close(self_pfd_nb);
    close(self_pfd);

    /* Fork child for poll + epoll + waitid(P_PIDFD). */
    int p2c[2];
    CHECK(pipe(p2c) == 0, "pipe");
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for poll/waitid");
    if (pid == 0) {
        close(p2c[1]);
        char ch;
        (void)read(p2c[0], &ch, 1);
        sleep_ms(40);
        _exit(42);
    }
    close(p2c[0]);

    int pfd = k_pidfd_open(pid, 0);
    int pfd_nb = k_pidfd_open(pid, PIDFD_NONBLOCK);
    CHECK(pfd >= 0 && pfd_nb >= 0, "open child pidfds");

    /* Before exit: poll(0) == 0, waitid WNOHANG == 0 (si_pid=0), waitid(nb) == EAGAIN. */
    struct pollfd pf = { .fd = pfd, .events = POLLIN, .revents = 0 };
    CHECK(poll(&pf, 1, 0) == 0, "poll(0) before child exit");
    siginfo_t wi = { 0 };
    CHECK(k_waitid(P_PIDFD, pfd, &wi, WEXITED | WNOHANG, NULL) == 0 && wi.si_pid == 0, "waitid(P_PIDFD, WNOHANG) alive");
    errno = 0;
    CHECK(k_waitid(P_PIDFD, pfd_nb, &wi, WEXITED, NULL) == -1 && errno == EAGAIN, "waitid(P_PIDFD) on PIDFD_NONBLOCK -> EAGAIN");

    /* Register on epoll with EPOLLET. */
    int ep = epoll_create1(EPOLL_CLOEXEC);
    CHECK(ep >= 0, "epoll_create1");
    struct epoll_event ev = { .events = EPOLLIN | EPOLLET, .data.u64 = 0xdeadbeefULL };
    CHECK(epoll_ctl(ep, EPOLL_CTL_ADD, pfd, &ev) == 0, "epoll_ctl ADD pidfd");
    struct epoll_event out_ev;
    CHECK(epoll_wait(ep, &out_ev, 1, 0) == 0, "epoll_wait(0) before exit");

    /* Unblock child and block in poll(). */
    CHECK(write(p2c[1], "x", 1) == 1, "unblock child");
    close(p2c[1]);
    CHECK(poll(&pf, 1, 3000) == 1 && (pf.revents & POLLIN) != 0, "poll wakes with POLLIN on exit");
    CHECK(epoll_wait(ep, &out_ev, 1, 1000) == 1 && out_ev.data.u64 == 0xdeadbeefULL && (out_ev.events & EPOLLIN) != 0, "epoll_wait sees POLLIN");
    CHECK(epoll_wait(ep, &out_ev, 1, 0) == 0, "EPOLLET edge cleared after delivery");
    close(ep);

    /* waitid WNOWAIT then waitid reap. */
    memset(&wi, 0, sizeof(wi));
    CHECK(k_waitid(P_PIDFD, pfd, &wi, WEXITED | WNOWAIT, NULL) == 0, "waitid WNOWAIT");
    CHECK(wi.si_signo == SIGCHLD && wi.si_pid == pid && wi.si_code == CLD_EXITED && wi.si_status == 42, "waitid WNOWAIT siginfo");
    memset(&wi, 0, sizeof(wi));
    CHECK(k_waitid(P_PIDFD, pfd, &wi, WEXITED, NULL) == 0 && wi.si_pid == pid && wi.si_status == 42, "waitid(P_PIDFD) reap");

    /* After reap: ECHILD / ESRCH. */
    errno = 0;
    CHECK(k_waitid(P_PIDFD, pfd, &wi, WEXITED, NULL) == -1 && errno == ECHILD, "waitid after reap -> ECHILD");
    errno = 0;
    CHECK(k_pidfd_send_signal(pfd, 0, NULL, 0) == -1 && errno == ESRCH, "pidfd_send_signal after reap -> ESRCH");
    errno = 0;
    CHECK(k_pidfd_open(pid, 0) == -1 && errno == ESRCH, "pidfd_open after reap -> ESRCH");
    close(pfd);
    close(pfd_nb);

    /* pidfd_open on already-zombie child. */
    pid_t zpid = fork();
    CHECK(zpid >= 0, "fork zombie");
    if (zpid == 0) _exit(7);
    sleep_ms(30);
    int zpfd = k_pidfd_open(zpid, 0);
    CHECK(zpfd >= 0, "pidfd_open on zombie");
    pf.fd = zpfd; pf.events = POLLIN; pf.revents = 0;
    CHECK(poll(&pf, 1, 0) == 1 && (pf.revents & POLLIN) != 0, "zombie pidfd immediately POLLIN");
    memset(&wi, 0, sizeof(wi));
    CHECK(k_waitid(P_PIDFD, zpfd, &wi, WEXITED, NULL) == 0 && wi.si_pid == zpid && wi.si_status == 7, "reap zombie via pidfd");
    close(zpfd);

    /* pidfd_send_signal with custom siginfo_t + error cases + SIGKILL. */
    int sp[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sp) == 0, "socketpair for signal sync");
    pid_t spid = fork();
    CHECK(spid >= 0, "fork for pidfd_send_signal");
    if (spid == 0) {
        close(sp[0]);
        struct sigaction sa;
        memset(&sa, 0, sizeof(sa));
        sa.sa_sigaction = child_sig_handler;
        sa.sa_flags = SA_SIGINFO | SA_RESTART;
        sigemptyset(&sa.sa_mask);
        sigaction(SIGUSR1, &sa, NULL);
        sigaction(SIGUSR2, &sa, NULL);
        (void)write(sp[1], "R", 1);
        while (!g_child_sig) sleep_ms(5);
        int code = g_child_si_code;
        int val = g_child_si_int;
        char ack[8];
        memcpy(ack, &code, 4);
        memcpy(ack + 4, &val, 4);
        (void)write(sp[1], ack, 8);
        for (;;) sleep_ms(20);
    }
    close(sp[1]);
    char rdy = 0;
    CHECK(read(sp[0], &rdy, 1) == 1 && rdy == 'R', "child handler ready");

    int spfd = k_pidfd_open(spid, 0);
    CHECK(spfd >= 0, "pidfd_open signal target");
    CHECK(k_pidfd_send_signal(spfd, 0, NULL, 0) == 0, "pidfd_send_signal(sig=0)");

    /* Validation errors. */
    errno = 0;
    CHECK(k_pidfd_send_signal(spfd, SIGUSR1, NULL, 1) == -1 && errno == EINVAL, "send_signal bad flags -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_send_signal(spfd, 99, NULL, 0) == -1 && errno == EINVAL, "send_signal bad sig -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_send_signal(sp[0], SIGUSR1, NULL, 0) == -1 && errno == EBADF, "send_signal non-pidfd -> EBADF");
    errno = 0;
    CHECK(k_pidfd_send_signal(spfd, SIGUSR1, (siginfo_t *)0x1000, 0) == -1 && errno == EFAULT, "send_signal bad info -> EFAULT");

    /* Spoofing si_code > 0 for non-self -> EPERM. */
    siginfo_t bad_si;
    memset(&bad_si, 0, sizeof(bad_si));
    bad_si.si_signo = SIGUSR1;
    bad_si.si_code = 0x80; /* SI_KERNEL */
    errno = 0;
    CHECK(k_pidfd_send_signal(spfd, SIGUSR1, &bad_si, 0) == -1 && errno == EPERM, "spoof SI_KERNEL -> EPERM");

    /* Valid custom siginfo_t (si_code == SI_QUEUE == -1). */
    siginfo_t good_si;
    memset(&good_si, 0, sizeof(good_si));
    good_si.si_signo = SIGUSR2;
    good_si.si_code = SI_QUEUE;
    good_si.si_pid = getpid();
    good_si.si_uid = getuid();
    good_si.si_int = 0x12345678;
    CHECK(k_pidfd_send_signal(spfd, SIGUSR2, &good_si, 0) == 0, "pidfd_send_signal SI_QUEUE");

    char ack[8];
    CHECK(read(sp[0], ack, 8) == 8, "read child siginfo ack");
    close(sp[0]);
    int got_code = 0, got_val = 0;
    memcpy(&got_code, ack, 4);
    memcpy(&got_val, ack + 4, 4);
    CHECK(got_code == SI_QUEUE && got_val == 0x12345678, "child observed custom si_code and si_int");

    /* Kill child with SIGKILL and wait via waitid(P_PIDFD). */
    CHECK(k_pidfd_send_signal(spfd, SIGKILL, NULL, 0) == 0, "pidfd_send_signal SIGKILL");
    memset(&wi, 0, sizeof(wi));
    CHECK(k_waitid(P_PIDFD, spfd, &wi, WEXITED, NULL) == 0, "waitid after SIGKILL");
    CHECK(wi.si_pid == spid && wi.si_code == CLD_KILLED && wi.si_status == SIGKILL, "waitid saw CLD_KILLED/SIGKILL");
    close(spfd);

    /* Cross-core execve child + pidfd_open + waitid(P_PIDFD) + CLOEXEC check. */
    if (self_path && self_path[0] == '/') {
        pid_t epid = fork();
        CHECK(epid >= 0, "fork for execve child");
        if (epid == 0) {
            /* Ensure O_CLOEXEC on pidfd closes across execve. */
            int dummy_pfd = k_pidfd_open(getppid(), 0);
            char fd_arg[16];
            snprintf(fd_arg, sizeof(fd_arg), "%d", dummy_pfd);
            char *argv[] = { (char *)self_path, "--child-sleep-exit", fd_arg, NULL };
            execv(self_path, argv);
            _exit(99);
        }
        sleep_ms(10);
        int epfd = k_pidfd_open(epid, 0);
        CHECK(epfd >= 0, "pidfd_open on exec'd child");
        pf.fd = epfd; pf.events = POLLIN; pf.revents = 0;
        CHECK(poll(&pf, 1, 3000) == 1 && (pf.revents & POLLIN) != 0, "poll exec'd child exit");
        memset(&wi, 0, sizeof(wi));
        CHECK(k_waitid(P_PIDFD, epfd, &wi, WEXITED, NULL) == 0 && wi.si_pid == epid && wi.si_status == 19, "waitid exec'd child status 19");
        close(epfd);
    }

    printf("PASS: pidfd_open + pidfd_send_signal + poll/epoll/waitid(P_PIDFD)\n");
    return 0;
}

static int test_pidfd_getfd_refcounting(void) {
    /* Create pipe, VFS file, memfd, unix socketpair, eventfd inside child,
     * retrieve all FDs in parent via pidfd_getfd, let child close & exit,
     * and verify every duplicated FD continues working cleanly without leaks. */
    int sync_pipe[2];
    int done_pipe[2];
    CHECK(pipe(sync_pipe) == 0 && pipe(done_pipe) == 0, "sync pipes");

    int vfd_w = open("/tmp/b4_getfd_vfs.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(vfd_w >= 0, "create /tmp/b4_getfd_vfs.txt");
    CHECK(write(vfd_w, "VFS_OK", 6) == 6, "seed vfs file");
    close(vfd_w);

    pid_t pid = fork();
    CHECK(pid >= 0, "fork for pidfd_getfd");
    if (pid == 0) {
        close(sync_pipe[0]);
        close(done_pipe[1]);

        int p_rw[2];
        if (pipe(p_rw) != 0) _exit(1);

        int vfd = open("/tmp/b4_getfd_vfs.txt", O_RDWR);
        if (vfd < 0) _exit(2);

        int mfd = (int)syscall(SYS_memfd_create, "b4_mfd", 0);
        if (mfd < 0) _exit(3);
        if (write(mfd, "MEMFD_OK", 8) != 8) _exit(4);
        lseek(mfd, 0, SEEK_SET);

        int sv[2];
        if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) != 0) _exit(5);
        if (write(sv[1], "SOCK_OK", 7) != 7) _exit(6);

        int efd = eventfd(10, EFD_NONBLOCK);
        if (efd < 0) _exit(7);

        int tfd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK);
        if (tfd < 0) _exit(8);

        int fds[6] = { p_rw[0], p_rw[1], vfd, mfd, sv[0], efd };
        if (write(sync_pipe[1], fds, sizeof(fds)) != (ssize_t)sizeof(fds)) _exit(9);
        if (write(sync_pipe[1], &tfd, sizeof(tfd)) != (ssize_t)sizeof(tfd)) _exit(10);
        close(sync_pipe[1]);

        char go = 0;
        (void)read(done_pipe[0], &go, 1);
        close(done_pipe[0]);
        /* Close all child FDs and exit. */
        close(p_rw[0]); close(p_rw[1]); close(vfd); close(mfd);
        close(sv[0]); close(sv[1]); close(efd); close(tfd);
        _exit(0);
    }

    close(sync_pipe[1]);
    close(done_pipe[0]);

    int child_fds[6] = { -1 };
    int child_tfd = -1;
    CHECK(read(sync_pipe[0], child_fds, sizeof(child_fds)) == (ssize_t)sizeof(child_fds), "read child fds");
    CHECK(read(sync_pipe[0], &child_tfd, sizeof(child_tfd)) == (ssize_t)sizeof(child_tfd), "read child tfd");
    close(sync_pipe[0]);

    int pfd = k_pidfd_open(pid, 0);
    CHECK(pfd >= 0, "pidfd_open for getfd");

    /* Error cases on pidfd_getfd. */
    errno = 0;
    CHECK(k_pidfd_getfd(pfd, child_fds[0], 1) == -1 && errno == EINVAL, "getfd bad flags -> EINVAL");
    errno = 0;
    CHECK(k_pidfd_getfd(done_pipe[1], child_fds[0], 0) == -1 && errno == EBADF, "getfd non-pidfd -> EBADF");
    errno = 0;
    CHECK(k_pidfd_getfd(pfd, 999, 0) == -1 && errno == EBADF, "getfd closed targetfd -> EBADF");

    int dup_pr  = k_pidfd_getfd(pfd, child_fds[0], 0);
    int dup_pw  = k_pidfd_getfd(pfd, child_fds[1], 0);
    int dup_vfs = k_pidfd_getfd(pfd, child_fds[2], 0);
    int dup_mfd = k_pidfd_getfd(pfd, child_fds[3], 0);
    int dup_sck = k_pidfd_getfd(pfd, child_fds[4], 0);
    int dup_efd = k_pidfd_getfd(pfd, child_fds[5], 0);
    int dup_tfd = k_pidfd_getfd(pfd, child_tfd, 0);
    CHECK(dup_pr >= 0 && dup_pw >= 0 && dup_vfs >= 0 && dup_mfd >= 0 && dup_sck >= 0 && dup_efd >= 0 && dup_tfd >= 0,
          "pidfd_getfd succeeded for all 7 FD types");
    CHECK((fcntl(dup_pr, F_GETFD) & FD_CLOEXEC) != 0, "pidfd_getfd sets FD_CLOEXEC");

    /* Now tell child to close its FDs and exit. */
    CHECK(write(done_pipe[1], "G", 1) == 1, "signal child to exit");
    close(done_pipe[1]);
    siginfo_t wi = { 0 };
    CHECK(k_waitid(P_PIDFD, pfd, &wi, WEXITED, NULL) == 0 && wi.si_status == 0, "reap getfd child");

    /* pidfd_getfd on exited/reaped child -> ESRCH. */
    errno = 0;
    CHECK(k_pidfd_getfd(pfd, child_fds[0], 0) == -1 && errno == ESRCH, "getfd after child exit -> ESRCH");
    close(pfd);

    /* All duplicated FDs must still work independently after child closed & exited! */
    char buf[32] = { 0 };
    CHECK(write(dup_pw, "PIPE_OK", 7) == 7, "write duplicated pipe");
    CHECK(read(dup_pr, buf, 7) == 7 && memcmp(buf, "PIPE_OK", 7) == 0, "read duplicated pipe");
    close(dup_pw);
    CHECK(read(dup_pr, buf, 1) == 0, "pipe EOF after last writer closed");
    close(dup_pr);

    memset(buf, 0, sizeof(buf));
    CHECK(pread(dup_vfs, buf, 6, 0) == 6 && memcmp(buf, "VFS_OK", 6) == 0, "read duplicated VFS fd");
    close(dup_vfs);

    memset(buf, 0, sizeof(buf));
    CHECK(pread(dup_mfd, buf, 8, 0) == 8 && memcmp(buf, "MEMFD_OK", 8) == 0, "read duplicated memfd");
    struct stat mst;
    CHECK(fstat(dup_mfd, &mst) == 0 && mst.st_size == 8, "fstat duplicated memfd");
    close(dup_mfd);

    memset(buf, 0, sizeof(buf));
    CHECK(recv(dup_sck, buf, 7, 0) == 7 && memcmp(buf, "SOCK_OK", 7) == 0, "recv duplicated unix socket");
    close(dup_sck);

    uint64_t ev_val = 0;
    CHECK(read(dup_efd, &ev_val, 8) == 8 && ev_val == 10, "read duplicated eventfd");
    uint64_t add_val = 5;
    CHECK(write(dup_efd, &add_val, 8) == 8, "write duplicated eventfd");
    CHECK(read(dup_efd, &ev_val, 8) == 8 && ev_val == 5, "reread duplicated eventfd");
    close(dup_efd);

    struct itimerspec tval = { .it_interval = { 0, 0 }, .it_value = { 0, 20000000L } };
    CHECK(timerfd_settime(dup_tfd, 0, &tval, NULL) == 0, "timerfd_settime on duplicated timerfd");
    sleep_ms(30);
    uint64_t exp = 0;
    CHECK(read(dup_tfd, &exp, 8) == 8 && exp >= 1, "read duplicated timerfd");
    close(dup_tfd);

    unlink("/tmp/b4_getfd_vfs.txt");
    printf("PASS: pidfd_getfd refcounting across pipe/VFS/memfd/socket/eventfd/timerfd\n");
    return 0;
}

static long read_core0_live_pages(void) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) return -1;
    return strtol(p + 11, NULL, 10);
}

struct pidfd_thread_ctx {
    pid_t child_pid;
    int child_pipe_fd;
    volatile long worker_tid;
    volatile int tid_ready;
    volatile int stop;
    volatile int ok;
};

static void *pidfd_worker_fn(void *arg) {
    struct pidfd_thread_ctx *ctx = (struct pidfd_thread_ctx *)arg;
    ctx->worker_tid = syscall(SYS_gettid);
    ctx->tid_ready = 1;

    /* Test pidfd_open from worker thread (CLONE_THREAD proxying). */
    int pfd = k_pidfd_open(ctx->child_pid, 0);
    if (pfd < 0) goto out_wait;

    /* Test pidfd_getfd from worker thread. */
    int gfd = k_pidfd_getfd(pfd, ctx->child_pipe_fd, 0);
    if (gfd < 0) { close(pfd); goto out_wait; }
    if (write(gfd, "THR_OK", 6) != 6) { close(gfd); close(pfd); goto out_wait; }
    close(gfd);

    /* Test pidfd_send_signal from worker thread. */
    if (k_pidfd_send_signal(pfd, SIGKILL, NULL, 0) != 0) { close(pfd); goto out_wait; }

    /* Test waitid(P_PIDFD) from worker thread. */
    siginfo_t wi = { 0 };
    if (k_waitid(P_PIDFD, pfd, &wi, WEXITED, NULL) != 0) { close(pfd); goto out_wait; }
    if (wi.si_pid != ctx->child_pid || wi.si_code != CLD_KILLED || wi.si_status != SIGKILL) {
        close(pfd);
        goto out_wait;
    }
    close(pfd);
    ctx->ok = 1;
out_wait:
    while (!ctx->stop) sleep_ms(2);
    return NULL;
}

static int test_pthread_pidfd_select_and_zero_leak(const char *self_path) {
    /* 1. select() / ppoll() on pidfd + pidfd_open on non-leader TID -> EINVAL. */
    int sp[2];
    CHECK(pipe(sp) == 0, "pipe for select/ppoll");
    pid_t cpid = fork();
    CHECK(cpid >= 0, "fork for pthread pidfd");
    if (cpid == 0) {
        for (;;) sleep_ms(20);
    }

    struct pidfd_thread_ctx tctx = { .child_pid = cpid, .child_pipe_fd = sp[1] };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, pidfd_worker_fn, &tctx) == 0, "pthread_create pidfd worker");
    while (!tctx.tid_ready) sleep_ms(2);

    /* pidfd_open on non-leader thread TID must fail with EINVAL. */
    errno = 0;
    CHECK(k_pidfd_open((pid_t)tctx.worker_tid, 0) == -1 && errno == EINVAL, "pidfd_open(thread tid) -> EINVAL");
    tctx.stop = 1;

    pthread_join(th, NULL);
    CHECK(tctx.ok == 1, "pthread pidfd_open/getfd/send_signal/waitid(P_PIDFD)");

    char pbuf[16] = { 0 };
    CHECK(read(sp[0], pbuf, 6) == 6 && memcmp(pbuf, "THR_OK", 6) == 0, "read pipe written by pthread pidfd_getfd");
    close(sp[0]);
    close(sp[1]);

    /* 2. select() and ppoll() readiness on pidfd. */
    pid_t spid = fork();
    CHECK(spid >= 0, "fork for select/ppoll");
    if (spid == 0) {
        sleep_ms(35);
        _exit(3);
    }
    int spfd = k_pidfd_open(spid, 0);
    CHECK(spfd >= 0, "pidfd_open for select/ppoll");
    fd_set rfds;
    FD_ZERO(&rfds);
    FD_SET(spfd, &rfds);
    struct timeval tv = { .tv_sec = 2, .tv_usec = 0 };
    CHECK(select(spfd + 1, &rfds, NULL, NULL, &tv) == 1 && FD_ISSET(spfd, &rfds), "select wakes on pidfd");

    struct pollfd pp = { .fd = spfd, .events = POLLIN, .revents = 0 };
    struct timespec ptmo = { .tv_sec = 0, .tv_nsec = 10000000L };
    CHECK(ppoll(&pp, 1, &ptmo, NULL) == 1 && (pp.revents & POLLIN) != 0, "ppoll sees POLLIN on exited pidfd");
    siginfo_t wi = { 0 };
    CHECK(k_waitid(P_PIDFD, spfd, &wi, WEXITED, NULL) == 0 && wi.si_status == 3, "reap select/ppoll child");
    close(spfd);

    /* 3. execve cleanup of armed POSIX timer. */
    if (self_path && self_path[0] == '/') {
        pid_t xpid = fork();
        CHECK(xpid >= 0, "fork for execve timer cleanup");
        if (xpid == 0) {
            int xtid = -1;
            if (k_timer_create(CLOCK_MONOTONIC, NULL, &xtid) != 0) _exit(91);
            struct itimerspec xits = { .it_interval = { 0, 10000000L }, .it_value = { 0, 10000000L } };
            if (k_timer_settime(xtid, 0, &xits, NULL) != 0) _exit(92);
            char *argv[] = { (char *)self_path, "--post-exec-timer-check", NULL };
            execv(self_path, argv);
            _exit(93);
        }
        int xst = 0;
        CHECK(waitpid(xpid, &xst, 0) == xpid && WIFEXITED(xst) && WEXITSTATUS(xst) == 0, "execve timer cleanup");
    }

    /* 4. Zero frame leak across repeated timer + pidfd create/delete/close cycles. */
    long before = read_core0_live_pages();
    for (int iter = 0; iter < 16; iter++) {
        int t = -1;
        CHECK(k_timer_create(CLOCK_MONOTONIC, NULL, &t) == 0, "loop timer_create");
        struct itimerspec lits = { .it_interval = { 0, 5000000L }, .it_value = { 0, 5000000L } };
        CHECK(k_timer_settime(t, 0, &lits, NULL) == 0, "loop timer_settime");
        CHECK(k_timer_delete(t) == 0, "loop timer_delete");

        int p = k_pidfd_open(getpid(), 0);
        CHECK(p >= 0, "loop pidfd_open");
        close(p);
    }
    long after = read_core0_live_pages();
    CHECK(before > 0 && after <= before, "zero PMM frame leak across timer & pidfd cycles");

    printf("PASS: pthread pidfd + select/ppoll + execve timer cleanup + zero live_pages leak (before=%ld after=%ld)\n",
           before, after);
    return 0;
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--post-exec-timer-check") == 0) {
        sleep_ms(35);
        return 0;
    }
    if (argc >= 3 && strcmp(argv[1], "--child-sleep-exit") == 0) {
        int inherited_pfd = atoi(argv[2]);
        /* FD_CLOEXEC must have closed inherited_pfd across execv. */
        if (inherited_pfd >= 0 && fcntl(inherited_pfd, F_GETFD) != -1) {
            fprintf(stderr, "pidfd leaked across execve!\n");
            return 88;
        }
        sleep_ms(40);
        return 19;
    }

    if (test_posix_timers_basic() != 0) return 1;
    if (test_posix_timers_overrun_and_cancel() != 0) return 1;
    if (test_posix_timers_thread_id_and_errors() != 0) return 1;
    if (test_pidfd_lifecycle_and_signals(argc > 0 ? argv[0] : "/init") != 0) return 1;
    if (test_pidfd_getfd_refcounting() != 0) return 1;
    if (test_pthread_pidfd_select_and_zero_leak(argc > 0 ? argv[0] : "/init") != 0) return 1;

    printf("BUNDLE4_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel-bundle4-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kbuild"
        res = subprocess.run(
            ["bash", str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            cwd=KERNEL_POC,
            env={**os.environ, "BUILD_DIR": str(kbuild)},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=120,
        )
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr, file=sys.stderr)
            return 1

        c_path = tmpdir / "bundle4_test.c"
        bin_path = tmpdir / "bundle4_test"
        c_path.write_text(C_SOURCE)
        comp = subprocess.run(
            [MUSL_GCC, "-static", "-pthread", "-O2", "-Wall", "-Wextra", str(c_path), "-o", str(bin_path)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )
        if comp.returncode != 0:
            print(comp.stdout)
            print(comp.stderr, file=sys.stderr)
            return 1

        print("[Bundle 4] Running 4-core KVM tests via lexkernel-run...")
        run_res = subprocess.run(
            [
                str(LEXKERNEL_RUN),
                "--cpus", "4",
                "--mem", "512M",
                "--timeout", "60",
                "--kernel-elf", str(kbuild / "iso_root" / "boot" / "kernel.elf"),
                "--",
                str(bin_path),
            ],
            cwd=KERNEL_POC,
            env={**os.environ, "LEXKERNEL_CACHE_DIR": DEFAULT_CACHE_DIR},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=120,
        )
        print(run_res.stdout)
        if run_res.returncode != 0:
            print(run_res.stderr, file=sys.stderr)
            return 1

        for bad in ("-ENOSYS sysno=222", "-ENOSYS sysno=223", "-ENOSYS sysno=224",
                    "-ENOSYS sysno=225", "-ENOSYS sysno=226", "-ENOSYS sysno=424",
                    "-ENOSYS sysno=434", "-ENOSYS sysno=438"):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: posix timers basic + ABSTIME + SIGEV_NONE",
            "PASS: posix timers overrun + rearm/delete cancellation",
            "PASS: posix timers SIGEV_THREAD_ID + error cases + fork cleanup",
            "PASS: pidfd_open + pidfd_send_signal + poll/epoll/waitid(P_PIDFD)",
            "PASS: pidfd_getfd refcounting across pipe/VFS/memfd/socket/eventfd/timerfd",
            "PASS: pthread pidfd + select/ppoll + execve timer cleanup + zero live_pages leak",
            "BUNDLE4_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 4] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
