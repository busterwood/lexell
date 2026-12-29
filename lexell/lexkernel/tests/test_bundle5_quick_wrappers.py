#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 5:
325 mlock2, 129 rt_sigqueueinfo, 297 rt_tgsigqueueinfo, 472 fchroot,
187 readahead, 164 settimeofday, 148 sched_rr_get_interval.
"""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"
DEFAULT_CACHE_DIR = os.environ.get("LEXKERNEL_CACHE_DIR") or "/tmp/lexkernel-cache-kselftest"

C_SOURCE = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_rt_sigqueueinfo
#define SYS_rt_sigqueueinfo 129
#endif
#ifndef SYS_sched_setscheduler
#define SYS_sched_setscheduler 144
#endif
#ifndef SYS_sched_rr_get_interval
#define SYS_sched_rr_get_interval 148
#endif
#ifndef SYS_settimeofday
#define SYS_settimeofday 164
#endif
#ifndef SYS_gettid
#define SYS_gettid 186
#endif
#ifndef SYS_readahead
#define SYS_readahead 187
#endif
#ifndef SYS_rt_tgsigqueueinfo
#define SYS_rt_tgsigqueueinfo 297
#endif
#ifndef SYS_memfd_create
#define SYS_memfd_create 319
#endif
#ifndef SYS_mlock2
#define SYS_mlock2 325
#endif
#ifndef SYS_fchroot
#define SYS_fchroot 472
#endif
#ifndef SYS_LEXELL_DROP_CAPS
#define SYS_LEXELL_DROP_CAPS 1468
#endif

#ifndef MLOCK_ONFAULT
#define MLOCK_ONFAULT 0x01
#endif
#ifndef SI_QUEUE
#define SI_QUEUE -1
#endif
#ifndef SI_TKILL
#define SI_TKILL -6
#endif
#ifndef SI_USER
#define SI_USER 0
#endif

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE5_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static void sleep_ms(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

static long k_mlock2(const void *addr, size_t len, unsigned int flags) {
    return syscall(SYS_mlock2, addr, len, flags);
}
static long k_rt_sigqueueinfo(pid_t tgid, int sig, siginfo_t *uinfo) {
    return syscall(SYS_rt_sigqueueinfo, tgid, sig, uinfo);
}
static long k_rt_tgsigqueueinfo(pid_t tgid, pid_t tid, int sig, siginfo_t *uinfo) {
    return syscall(SYS_rt_tgsigqueueinfo, tgid, tid, sig, uinfo);
}
static long k_fchroot(int fd) {
    return syscall(SYS_fchroot, fd);
}
static long k_readahead(int fd, off_t offset, size_t count) {
    return syscall(SYS_readahead, fd, offset, count);
}
static long k_settimeofday(const struct timeval *tv, const struct timezone *tz) {
    return syscall(SYS_settimeofday, tv, tz);
}
static long k_sched_rr_get_interval(pid_t pid, struct timespec *tp) {
    return syscall(SYS_sched_rr_get_interval, pid, tp);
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

struct mlock_thread_arg {
    void *page;
    volatile int ok;
};

static void *mlock_worker(void *arg) {
    struct mlock_thread_arg *a = (struct mlock_thread_arg *)arg;
    if (k_mlock2(a->page, 4096, 0) != 0) return NULL;
    if (k_mlock2(a->page, 4096, MLOCK_ONFAULT) != 0) return NULL;
    errno = 0;
    if (k_mlock2(a->page, 4096, 2) != -1 || errno != EINVAL) return NULL;
    if (munlock(a->page, 4096) != 0) return NULL;
    a->ok = 1;
    return NULL;
}

static int test_mlock2(void) {
    void *p = mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(p != MAP_FAILED, "mmap for mlock2");
    memset(p, 0x42, 4096);

    CHECK(k_mlock2(p, 0, 0) == 0, "mlock2 len=0 flags=0");
    CHECK(k_mlock2(p, 0, MLOCK_ONFAULT) == 0, "mlock2 len=0 MLOCK_ONFAULT");
    CHECK(k_mlock2(p, 8192, 0) == 0, "mlock2 flags=0");
    CHECK(k_mlock2(p, 8192, MLOCK_ONFAULT) == 0, "mlock2 MLOCK_ONFAULT");
    CHECK(munlock(p, 8192) == 0, "munlock after mlock2");

    errno = 0;
    CHECK(k_mlock2(p, 4096, 2) == -1 && errno == EINVAL, "mlock2 invalid flags=2 -> EINVAL");
    errno = 0;
    CHECK(k_mlock2(p, 4096, (unsigned int)-1) == -1 && errno == EINVAL, "mlock2 flags=-1 -> EINVAL");
    void *hole = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(hole != MAP_FAILED, "mmap for unmap hole");
    CHECK(munmap(hole, 4096) == 0, "munmap hole");
    errno = 0;
    CHECK(k_mlock2(hole, 4096, 0) == -1 && errno == ENOMEM, "mlock2 unmapped hole -> ENOMEM");
    errno = 0;
    CHECK(k_mlock2((void *)0x1000ULL, 4096, 0) == -1 && errno == ENOMEM, "mlock2 low unmapped -> ENOMEM");
    errno = 0;
    CHECK(k_mlock2((void *)0xffff800000001000ULL, 4096, MLOCK_ONFAULT) == -1 && errno == ENOMEM, "mlock2 kernel va -> ENOMEM");

    struct mlock_thread_arg arg = { .page = p, .ok = 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, mlock_worker, &arg) == 0, "pthread_create mlock2");
    pthread_join(th, NULL);
    CHECK(arg.ok == 1, "pthread mlock2 worker succeeded");

    munmap(p, 8192);
    printf("PASS: mlock2 (flags=0, MLOCK_ONFAULT, errors, pthread)\n");
    return 0;
}

static volatile int g_sig_hits = 0;
static volatile int g_last_sig = 0;
static volatile int g_last_code = 0;
static volatile pid_t g_last_pid = 0;
static volatile uid_t g_last_uid = 0;
static volatile int g_last_int = 0;
static volatile long g_last_handler_tid = 0;

static void rt_handler(int sig, siginfo_t *si, void *uc) {
    (void)uc;
    g_sig_hits++;
    g_last_sig = sig;
    g_last_handler_tid = syscall(SYS_gettid);
    if (si) {
        g_last_code = si->si_code;
        g_last_pid = si->si_pid;
        g_last_uid = si->si_uid;
        g_last_int = si->si_int;
    }
}

struct tg_thread_ctx {
    volatile long worker_tid;
    volatile int ready;
    volatile int stop;
    volatile int got_sig;
    volatile int got_code;
    volatile int got_val;
    volatile long got_handler_tid;
    volatile int sent_to_main_ok;
};

static struct tg_thread_ctx *g_tg_ctx = NULL;

static void tg_worker_handler(int sig, siginfo_t *si, void *uc) {
    (void)sig;
    (void)uc;
    if (g_tg_ctx) {
        g_tg_ctx->got_handler_tid = syscall(SYS_gettid);
        if (si) {
            g_tg_ctx->got_code = si->si_code;
            g_tg_ctx->got_val = si->si_int;
        }
        g_tg_ctx->got_sig++;
    }
}

static void *tg_worker_fn(void *arg) {
    struct tg_thread_ctx *ctx = (struct tg_thread_ctx *)arg;
    ctx->worker_tid = syscall(SYS_gettid);
    ctx->ready = 1;

    while (!ctx->stop) {
        sleep_ms(5);
    }

    siginfo_t si;
    memset(&si, 0, sizeof(si));
    si.si_signo = SIGRTMIN + 2;
    si.si_code = SI_QUEUE;
    si.si_pid = getpid();
    si.si_uid = getuid();
    si.si_int = 0x7788;
    if (k_rt_tgsigqueueinfo(getpid(), getpid(), SIGRTMIN + 2, &si) == 0) {
        ctx->sent_to_main_ok = 1;
    }
    return NULL;
}

static int test_rt_sigqueue_and_tgsigqueue(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = rt_handler;
    sa.sa_flags = SA_SIGINFO | SA_RESTART;
    sigemptyset(&sa.sa_mask);
    CHECK(sigaction(SIGRTMIN + 1, &sa, NULL) == 0, "sigaction SIGRTMIN+1");
    CHECK(sigaction(SIGRTMIN + 2, &sa, NULL) == 0, "sigaction SIGRTMIN+2");

    siginfo_t si;
    memset(&si, 0, sizeof(si));
    si.si_signo = SIGRTMIN + 1;
    si.si_code = SI_QUEUE;
    si.si_pid = getpid();
    si.si_uid = getuid();
    si.si_int = 12345;

    /* 1. rt_sigqueueinfo validation */
    errno = 0;
    CHECK(k_rt_sigqueueinfo(0, SIGRTMIN + 1, &si) == -1 && errno == ESRCH, "rt_sigqueueinfo tgid=0 -> ESRCH");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(-1, SIGRTMIN + 1, &si) == -1 && errno == ESRCH, "rt_sigqueueinfo tgid=-1 -> ESRCH");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(99999, SIGRTMIN + 1, &si) == -1 && errno == ESRCH, "rt_sigqueueinfo tgid=99999 -> ESRCH");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(getpid(), 99, &si) == -1 && errno == EINVAL, "rt_sigqueueinfo sig=99 -> EINVAL");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(getpid(), -1, &si) == -1 && errno == EINVAL, "rt_sigqueueinfo sig=-1 -> EINVAL");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(getpid(), SIGRTMIN + 1, NULL) == -1 && errno == EFAULT, "rt_sigqueueinfo NULL -> EFAULT");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(getpid(), SIGRTMIN + 1, (siginfo_t *)0x1000) == -1 && errno == EFAULT, "rt_sigqueueinfo bad ptr -> EFAULT");

    /* 2. Self rt_sigqueueinfo delivery + sig=0 probe */
    g_sig_hits = 0;
    CHECK(k_rt_sigqueueinfo(getpid(), 0, &si) == 0, "rt_sigqueueinfo sig=0 self");
    CHECK(g_sig_hits == 0, "sig=0 delivers nothing");
    CHECK(k_rt_sigqueueinfo(getpid(), SIGRTMIN + 1, &si) == 0, "rt_sigqueueinfo self");
    CHECK(g_sig_hits == 1 && g_last_sig == SIGRTMIN + 1 && g_last_code == SI_QUEUE && g_last_int == 12345,
          "rt_sigqueueinfo self metadata");

    /* 3. Cross-process rt_sigqueueinfo + spoof rejection + EPERM UID rejection */
    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for sigqueue child");
    pid_t cpid = fork();
    CHECK(cpid >= 0, "fork for rt_sigqueueinfo");
    if (cpid == 0) {
        close(pfd[0]);
        sigset_t m;
        sigemptyset(&m);
        sigaddset(&m, SIGRTMIN + 1);
        sigprocmask(SIG_BLOCK, &m, NULL);
        write(pfd[1], "R", 1);
        siginfo_t rcv = { 0 };
        struct timespec tmo = { 2, 0 };
        int got1 = (int)syscall(SYS_rt_sigtimedwait, &m, &rcv, &tmo, 8);
        if (got1 != SIGRTMIN + 1 || rcv.si_code != SI_QUEUE || rcv.si_int != 0x5151 || rcv.si_pid != getppid()) {
            _exit(21);
        }
        int got2 = (int)syscall(SYS_rt_sigtimedwait, &m, &rcv, &tmo, 8);
        if (got2 != SIGRTMIN + 1 || rcv.si_code != SI_QUEUE || rcv.si_int != 0x5252) {
            _exit(22);
        }
        close(pfd[1]);
        _exit(0);
    }
    close(pfd[1]);
    char rch = 0;
    CHECK(read(pfd[0], &rch, 1) == 1, "wait child ready");
    close(pfd[0]);

    siginfo_t spoof;
    memset(&spoof, 0, sizeof(spoof));
    spoof.si_signo = SIGRTMIN + 1;
    spoof.si_code = SI_USER;
    errno = 0;
    CHECK(k_rt_sigqueueinfo(cpid, SIGRTMIN + 1, &spoof) == -1 && errno == EPERM, "spoof SI_USER -> EPERM");
    spoof.si_code = 1; /* positive si_code */
    errno = 0;
    CHECK(k_rt_sigqueueinfo(cpid, SIGRTMIN + 1, &spoof) == -1 && errno == EPERM, "spoof positive si_code -> EPERM");
    spoof.si_code = SI_TKILL;
    errno = 0;
    CHECK(k_rt_sigqueueinfo(cpid, SIGRTMIN + 1, &spoof) == -1 && errno == EPERM, "spoof SI_TKILL -> EPERM");

    si.si_int = 0x5151;
    CHECK(k_rt_sigqueueinfo(cpid, SIGRTMIN + 1, &si) == 0, "queue #1 to child");
    si.si_int = 0x5252;
    CHECK(k_rt_sigqueueinfo(cpid, SIGRTMIN + 1, &si) == 0, "queue #2 to child");
    int st = 0;
    CHECK(waitpid(cpid, &st, 0) == cpid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "child received both queued RT signals");
    errno = 0;
    CHECK(k_rt_sigqueueinfo(cpid, 0, &si) == -1 && errno == ESRCH, "rt_sigqueueinfo reaped child -> ESRCH");

    /* Unprivileged child cannot signal parent (UID mismatch -> EPERM) */
    pid_t upid = fork();
    CHECK(upid >= 0, "fork unpriv uid test");
    if (upid == 0) {
        if (setuid(1000) != 0) _exit(31);
        siginfo_t usi = { 0 };
        usi.si_signo = SIGRTMIN + 1;
        usi.si_code = SI_QUEUE;
        errno = 0;
        if (k_rt_sigqueueinfo(getppid(), SIGRTMIN + 1, &usi) != -1 || errno != EPERM) _exit(32);
        errno = 0;
        if (k_rt_tgsigqueueinfo(getppid(), getppid(), SIGRTMIN + 1, &usi) != -1 || errno != EPERM) _exit(33);
        _exit(0);
    }
    CHECK(waitpid(upid, &st, 0) == upid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "UID mismatch EPERM");

    /* 4. rt_tgsigqueueinfo validation + multithreaded CLONE_THREAD delivery */
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(0, getpid(), SIGRTMIN + 1, &si) == -1 && errno == EINVAL, "tgsigqueue tgid=0 -> EINVAL");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(-1, getpid(), SIGRTMIN + 1, &si) == -1 && errno == EINVAL, "tgsigqueue tgid=-1 -> EINVAL");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(getpid(), 0, SIGRTMIN + 1, &si) == -1 && errno == EINVAL, "tgsigqueue tid=0 -> EINVAL");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(getpid(), -5, SIGRTMIN + 1, &si) == -1 && errno == EINVAL, "tgsigqueue tid=-5 -> EINVAL");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(getpid(), getpid(), 99, &si) == -1 && errno == EINVAL, "tgsigqueue sig=99 -> EINVAL");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(getpid(), getpid(), SIGRTMIN + 1, NULL) == -1 && errno == EFAULT, "tgsigqueue NULL -> EFAULT");
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo(getpid(), 99999, SIGRTMIN + 1, &si) == -1 && errno == ESRCH, "tgsigqueue bad tid -> ESRCH");

    struct sigaction sa_tg;
    memset(&sa_tg, 0, sizeof(sa_tg));
    sa_tg.sa_sigaction = tg_worker_handler;
    sa_tg.sa_flags = SA_SIGINFO | SA_RESTART;
    sigemptyset(&sa_tg.sa_mask);
    CHECK(sigaction(SIGRTMIN + 3, &sa_tg, NULL) == 0, "sigaction SIGRTMIN+3");

    struct tg_thread_ctx tctx;
    memset(&tctx, 0, sizeof(tctx));
    g_tg_ctx = &tctx;
    pthread_t th;
    CHECK(pthread_create(&th, NULL, tg_worker_fn, &tctx) == 0, "pthread_create tg_worker");
    for (int i = 0; i < 100 && !tctx.ready; i++) sleep_ms(5);
    CHECK(tctx.ready && tctx.worker_tid > 0 && tctx.worker_tid != getpid(), "worker_tid ready");

    /* Wrong tgid (passing worker_tid as tgid) -> ESRCH */
    errno = 0;
    CHECK(k_rt_tgsigqueueinfo((pid_t)tctx.worker_tid, (pid_t)tctx.worker_tid, SIGRTMIN + 3, &si) == -1 && errno == ESRCH,
          "tgsigqueue wrong tgid -> ESRCH");
    CHECK(k_rt_tgsigqueueinfo(getpid(), (pid_t)tctx.worker_tid, 0, &si) == 0, "tgsigqueue sig=0 to worker");

    /* Send SIGRTMIN+3 specifically to worker_tid */
    si.si_signo = SIGRTMIN + 3;
    si.si_code = SI_QUEUE;
    si.si_int = 0x3344;
    CHECK(k_rt_tgsigqueueinfo(getpid(), (pid_t)tctx.worker_tid, SIGRTMIN + 3, &si) == 0, "tgsigqueue to worker");
    for (int i = 0; i < 100 && tctx.got_sig == 0; i++) sleep_ms(5);
    CHECK(tctx.got_sig == 1 && tctx.got_handler_tid == tctx.worker_tid &&
          tctx.got_code == SI_QUEUE && tctx.got_val == 0x3344,
          "worker tid received SIGRTMIN+3 with metadata");

    g_sig_hits = 0;
    tctx.stop = 1;
    pthread_join(th, NULL);
    CHECK(tctx.sent_to_main_ok == 1, "worker sent tgsigqueue to main");
    for (int i = 0; i < 100 && g_sig_hits == 0; i++) sleep_ms(5);
    CHECK(g_sig_hits == 1 && g_last_handler_tid == getpid() && g_last_int == 0x7788,
          "main tid received SIGRTMIN+2 from worker");

    printf("PASS: rt_sigqueueinfo + rt_tgsigqueueinfo (local, cross-proc, CLONE_THREAD, spoof/perm)\n");
    return 0;
}

struct fchroot_thread_arg {
    int dfd;
    const char *probe_path;
    volatile int ok;
};

static void *fchroot_worker(void *arg) {
    struct fchroot_thread_arg *a = (struct fchroot_thread_arg *)arg;
    if (k_fchroot(a->dfd) != 0) return NULL;
    char cwd[128] = { 0 };
    if (!getcwd(cwd, sizeof(cwd)) || strcmp(cwd, "/") != 0) return NULL;
    int fd = open(a->probe_path, O_RDONLY);
    if (fd < 0) return NULL;
    char buf[16] = { 0 };
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return NULL;
    a->ok = 1;
    return NULL;
}

static int verify_fchroot_tree(const char *base_dir, const char *outside_file, const char *label) {
    char sub[128], in_file[128], sub_file[128];
    snprintf(sub, sizeof(sub), "%s/sub", base_dir);
    snprintf(in_file, sizeof(in_file), "%s/inside.txt", base_dir);
    snprintf(sub_file, sizeof(sub_file), "%s/sub/deep.txt", base_dir);

    mkdir(base_dir, 0755);
    mkdir(sub, 0755);
    int fd = open(in_file, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    CHECK(fd >= 0, "create inside.txt");
    CHECK(write(fd, "INSIDE", 6) == 6, "write inside.txt");
    close(fd);
    fd = open(sub_file, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    CHECK(fd >= 0, "create deep.txt");
    CHECK(write(fd, "DEEP", 4) == 4, "write deep.txt");
    close(fd);
    fd = open(outside_file, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    CHECK(fd >= 0, "create outside.txt");
    CHECK(write(fd, "OUT", 3) == 3, "write outside.txt");
    close(fd);

    /* Single-threaded forked child fchroot */
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for fchroot");
    if (pid == 0) {
        int dfd = open(base_dir, O_RDONLY | O_DIRECTORY);
        if (dfd < 0) _exit(41);
        if (k_fchroot(dfd) != 0) _exit(42);
        close(dfd);

        char cwd[128] = { 0 };
        if (!getcwd(cwd, sizeof(cwd)) || strcmp(cwd, "/") != 0) _exit(43);

        int rfd = open("/inside.txt", O_RDONLY);
        if (rfd < 0) _exit(44);
        char buf[16] = { 0 };
        if (read(rfd, buf, 6) != 6 || memcmp(buf, "INSIDE", 6) != 0) _exit(45);
        close(rfd);

        /* Outside file must not be reachable via absolute path */
        if (open(outside_file, O_RDONLY) != -1 || errno != ENOENT) _exit(46);

        /* chdir("..") stays at "/" */
        if (chdir("..") != 0) _exit(47);
        if (!getcwd(cwd, sizeof(cwd)) || strcmp(cwd, "/") != 0) _exit(48);

        /* Nested fchroot into /sub */
        int sfd = open("/sub", O_RDONLY | O_DIRECTORY);
        if (sfd < 0) _exit(49);
        if (k_fchroot(sfd) != 0) _exit(50);
        close(sfd);
        if (!getcwd(cwd, sizeof(cwd)) || strcmp(cwd, "/") != 0) _exit(51);
        int df2 = open("/deep.txt", O_RDONLY);
        if (df2 < 0) _exit(52);
        memset(buf, 0, sizeof(buf));
        if (read(df2, buf, 4) != 4 || memcmp(buf, "DEEP", 4) != 0) _exit(53);
        close(df2);
        _exit(0);
    }
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, label);

    /* Multithreaded CLONE_THREAD child calling fchroot on AP core */
    pid_t mpid = fork();
    CHECK(mpid >= 0, "fork for pthread fchroot");
    if (mpid == 0) {
        int dfd = open(base_dir, O_RDONLY | O_DIRECTORY);
        if (dfd < 0) _exit(61);
        struct fchroot_thread_arg ta = { .dfd = dfd, .probe_path = "/inside.txt", .ok = 0 };
        pthread_t th;
        if (pthread_create(&th, NULL, fchroot_worker, &ta) != 0) _exit(62);
        pthread_join(th, NULL);
        close(dfd);
        if (ta.ok != 1) _exit(63);
        /* Main thread (leader) must also see the new chroot when opening /inside.txt */
        int mfd = open("/inside.txt", O_RDONLY);
        if (mfd < 0) _exit(64);
        close(mfd);
        if (open(outside_file, O_RDONLY) != -1 || errno != ENOENT) _exit(65);
        _exit(0);
    }
    CHECK(waitpid(mpid, &st, 0) == mpid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "pthread fchroot");
    return 0;
}

static int test_fchroot(void) {
    errno = 0;
    CHECK(k_fchroot(-1) == -1 && errno == EBADF, "fchroot(-1) -> EBADF");
    errno = 0;
    CHECK(k_fchroot(999) == -1 && errno == EBADF, "fchroot(999) -> EBADF");

    int rfd = open("/tmp/b5_notdir.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(rfd >= 0, "open regular file");
    errno = 0;
    CHECK(k_fchroot(rfd) == -1 && errno == ENOTDIR, "fchroot(regular file) -> ENOTDIR");
    close(rfd);
    unlink("/tmp/b5_notdir.txt");

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for fchroot");
    errno = 0;
    CHECK(k_fchroot(pfd[0]) == -1 && errno == ENOTDIR, "fchroot(pipe) -> ENOTDIR");
    close(pfd[0]);
    close(pfd[1]);

    /* Capability / euid check -> EPERM */
    pid_t upid = fork();
    CHECK(upid >= 0, "fork unpriv fchroot");
    if (upid == 0) {
        int dfd = open("/tmp", O_RDONLY | O_DIRECTORY);
        if (dfd < 0) _exit(71);
        if (setuid(1000) != 0) _exit(72);
        errno = 0;
        if (k_fchroot(dfd) != -1 || errno != EPERM) _exit(73);
        close(dfd);
        _exit(0);
    }
    int st = 0;
    CHECK(waitpid(upid, &st, 0) == upid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "fchroot setuid -> EPERM");

    pid_t cpid = fork();
    CHECK(cpid >= 0, "fork drop_caps fchroot");
    if (cpid == 0) {
        int dfd = open("/tmp", O_RDONLY | O_DIRECTORY);
        if (dfd < 0) _exit(74);
        syscall(SYS_LEXELL_DROP_CAPS, 0xffffffffffffffffULL);
        errno = 0;
        if (k_fchroot(dfd) != -1 || errno != EPERM) _exit(75);
        close(dfd);
        _exit(0);
    }
    CHECK(waitpid(cpid, &st, 0) == cpid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "fchroot drop_caps -> EPERM");

    CHECK(verify_fchroot_tree("/tmp/b5_vfs_root", "/tmp/b5_vfs_out.txt", "fchroot VFS") == 0, "VFS fchroot");
    CHECK(verify_fchroot_tree("/mnt/b5_ext4_root", "/mnt/b5_ext4_out.txt", "fchroot ext4") == 0, "ext4 fchroot");

    printf("PASS: fchroot (VFS + ext4 + nested + EBADF/ENOTDIR/EPERM + pthread)\n");
    return 0;
}

struct readahead_thread_arg {
    int fd;
    volatile int ok;
};

static void *readahead_worker(void *arg) {
    struct readahead_thread_arg *a = (struct readahead_thread_arg *)arg;
    if (k_readahead(a->fd, 4, 12) == 0) a->ok = 1;
    return NULL;
}

static int test_readahead(void) {
    const char *paths[] = { "/tmp/b5_ra_vfs.bin", "/mnt/b5_ra_ext4.bin" };
    for (int i = 0; i < 2; i++) {
        int wfd = open(paths[i], O_CREAT | O_WRONLY | O_TRUNC, 0644);
        CHECK(wfd >= 0, "open O_WRONLY for readahead");
        CHECK(write(wfd, "0123456789abcdef0123456789abcdef", 32) == 32, "write readahead test");
        errno = 0;
        CHECK(k_readahead(wfd, 0, 16) == -1 && errno == EBADF, "readahead O_WRONLY -> EBADF");
        close(wfd);

        int rfd = open(paths[i], O_RDONLY);
        CHECK(rfd >= 0, "open O_RDONLY for readahead");
        CHECK(lseek(rfd, 5, SEEK_SET) == 5, "lseek 5");
        CHECK(k_readahead(rfd, 0, 32) == 0, "readahead O_RDONLY");
        CHECK(k_readahead(rfd, 16, 0) == 0, "readahead count=0");
        CHECK(lseek(rfd, 0, SEEK_CUR) == 5, "readahead preserves fd offset");

        errno = 0;
        CHECK(k_readahead(rfd, -1, 16) == -1 && errno == EINVAL, "readahead offset=-1 -> EINVAL");

        struct readahead_thread_arg ta = { .fd = rfd, .ok = 0 };
        pthread_t th;
        CHECK(pthread_create(&th, NULL, readahead_worker, &ta) == 0, "pthread readahead");
        pthread_join(th, NULL);
        CHECK(ta.ok == 1, "pthread readahead ok");

        close(rfd);
        unlink(paths[i]);
    }

    int mfd = (int)syscall(SYS_memfd_create, "b5_ra", 0);
    CHECK(mfd >= 0, "memfd_create for readahead");
    CHECK(write(mfd, "hello", 5) == 5, "write memfd");
    CHECK(k_readahead(mfd, 0, 5) == 0, "readahead memfd");
    close(mfd);

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for readahead");
    errno = 0;
    CHECK(k_readahead(pfd[0], 0, 16) == -1 && errno == EINVAL, "readahead pipe_read -> EINVAL");
    errno = 0;
    CHECK(k_readahead(pfd[1], 0, 16) == -1 && errno == EBADF, "readahead pipe_write (O_WRONLY) -> EBADF");
    close(pfd[0]);
    close(pfd[1]);

    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "socketpair for readahead");
    errno = 0;
    CHECK(k_readahead(sv[0], 0, 16) == -1 && errno == EINVAL, "readahead socket -> EINVAL");
    close(sv[0]);
    close(sv[1]);

    int dfd = open("/tmp", O_RDONLY | O_DIRECTORY);
    CHECK(dfd >= 0, "open dir for readahead");
    errno = 0;
    CHECK(k_readahead(dfd, 0, 16) == -1 && errno == EINVAL, "readahead dir -> EINVAL");
    close(dfd);

    errno = 0;
    CHECK(k_readahead(-1, 0, 16) == -1 && errno == EBADF, "readahead(-1) -> EBADF");

    printf("PASS: readahead (VFS + ext4 + memfd + EBADF/EINVAL + pthread)\n");
    return 0;
}

static void *settimeofday_worker(void *arg) {
    struct timeval *tv = (struct timeval *)arg;
    if (k_settimeofday(tv, NULL) == 0) tv->tv_usec = 777;
    return NULL;
}

static int test_settimeofday(void) {
    struct timeval orig = { 0 };
    CHECK(gettimeofday(&orig, NULL) == 0, "gettimeofday baseline");

    /* Unprivileged -> EPERM */
    pid_t upid = fork();
    CHECK(upid >= 0, "fork unpriv settimeofday");
    if (upid == 0) {
        if (setuid(1000) != 0) _exit(81);
        struct timeval tv = { .tv_sec = 1700000000, .tv_usec = 0 };
        errno = 0;
        if (k_settimeofday(&tv, NULL) != -1 || errno != EPERM) _exit(82);
        errno = 0;
        if (k_settimeofday(NULL, NULL) != -1 || errno != EPERM) _exit(83);
        _exit(0);
    }
    int st = 0;
    CHECK(waitpid(upid, &st, 0) == upid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "settimeofday unpriv -> EPERM");

    /* Validation */
    struct timeval bad1 = { .tv_sec = -1, .tv_usec = 0 };
    struct timeval bad2 = { .tv_sec = 1700000000, .tv_usec = -1 };
    struct timeval bad3 = { .tv_sec = 1700000000, .tv_usec = 1000000 };
    errno = 0;
    CHECK(k_settimeofday(&bad1, NULL) == -1 && errno == EINVAL, "settimeofday tv_sec=-1 -> EINVAL");
    errno = 0;
    CHECK(k_settimeofday(&bad2, NULL) == -1 && errno == EINVAL, "settimeofday tv_usec=-1 -> EINVAL");
    errno = 0;
    CHECK(k_settimeofday(&bad3, NULL) == -1 && errno == EINVAL, "settimeofday tv_usec=1e6 -> EINVAL");
    errno = 0;
    CHECK(k_settimeofday((struct timeval *)0x1000, NULL) == -1 && errno == EFAULT, "settimeofday bad tv -> EFAULT");

    struct timeval tv_good = { .tv_sec = 1800000100LL, .tv_usec = 250000L };
    struct timezone tz_ok = { .tz_minuteswest = 0, .tz_dsttime = 0 };
    errno = 0;
    CHECK(k_settimeofday(&tv_good, (struct timezone *)0x1000) == -1 && errno == EFAULT, "settimeofday bad tz -> EFAULT");

    /* Ensure clock was NOT mutated when tz faulted */
    struct timeval after_fault = { 0 };
    CHECK(gettimeofday(&after_fault, NULL) == 0, "gettimeofday after fault");
    CHECK(after_fault.tv_sec < 1800000000LL, "clock unchanged after bad tz EFAULT");

    CHECK(k_settimeofday(NULL, NULL) == 0, "settimeofday(NULL, NULL)");
    CHECK(k_settimeofday(NULL, &tz_ok) == 0, "settimeofday(NULL, tz)");
    CHECK(k_settimeofday(&tv_good, &tz_ok) == 0, "settimeofday(tv, tz)");

    struct timeval now = { 0 };
    CHECK(gettimeofday(&now, NULL) == 0, "gettimeofday after settimeofday");
    CHECK(now.tv_sec >= 1800000100LL && now.tv_sec <= 1800000105LL, "gettimeofday reflects settimeofday");

    struct timespec rt = { 0 };
    CHECK(clock_gettime(CLOCK_REALTIME, &rt) == 0, "clock_gettime after settimeofday");
    CHECK(rt.tv_sec >= 1800000100LL && rt.tv_sec <= 1800000105LL, "clock_gettime reflects settimeofday");

    /* Cross-core CLONE_THREAD settimeofday visibility */
    struct timeval thr_tv = { .tv_sec = 1850000200LL, .tv_usec = 100000L };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, settimeofday_worker, &thr_tv) == 0, "pthread settimeofday");
    pthread_join(th, NULL);
    CHECK(thr_tv.tv_usec == 777, "worker settimeofday succeeded");
    CHECK(gettimeofday(&now, NULL) == 0, "gettimeofday after worker settimeofday");
    CHECK(now.tv_sec >= 1850000200LL && now.tv_sec <= 1850000205LL, "main sees worker settimeofday");

    /* Restore original clock */
    CHECK(k_settimeofday(&orig, NULL) == 0, "restore original clock");

    printf("PASS: settimeofday (EPERM, EINVAL, EFAULT, clock update, pthread)\n");
    return 0;
}

static void *sched_rr_worker(void *arg) {
    struct timespec *out = (struct timespec *)arg;
    if (k_sched_rr_get_interval(0, out) != 0) return (void *)1;
    return NULL;
}

static int test_sched_rr_get_interval(void) {
    struct timespec ts = { .tv_sec = 99, .tv_nsec = 99 };
    CHECK(k_sched_rr_get_interval(0, &ts) == 0, "sched_rr_get_interval(0)");
    CHECK(ts.tv_sec == 0 && ts.tv_nsec == 100000000L, "SCHED_OTHER interval == 100ms");

    ts.tv_sec = 99;
    ts.tv_nsec = 99;
    CHECK(k_sched_rr_get_interval(getpid(), &ts) == 0, "sched_rr_get_interval(self)");
    CHECK(ts.tv_sec == 0 && ts.tv_nsec == 100000000L, "self interval == 100ms");

    errno = 0;
    CHECK(k_sched_rr_get_interval(-1, &ts) == -1 && errno == EINVAL, "sched_rr_get_interval(-1) -> EINVAL");
    errno = 0;
    CHECK(k_sched_rr_get_interval(99999, &ts) == -1 && errno == ESRCH, "sched_rr_get_interval(99999) -> ESRCH");
    errno = 0;
    CHECK(k_sched_rr_get_interval(0, NULL) == -1 && errno == EFAULT, "sched_rr_get_interval(NULL) -> EFAULT");
    errno = 0;
    CHECK(k_sched_rr_get_interval(0, (struct timespec *)0x1000) == -1 && errno == EFAULT, "sched_rr_get_interval bad ptr -> EFAULT");

    void *ro = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(ro != MAP_FAILED, "mmap ro for sched_rr_get_interval");
    errno = 0;
    CHECK(k_sched_rr_get_interval(0, (struct timespec *)ro) == -1 && errno == EFAULT, "sched_rr_get_interval PROT_READ -> EFAULT");
    munmap(ro, 4096);

    /* Cross-process SCHED_FIFO vs SCHED_RR */
    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for sched_rr child");
    pid_t cpid = fork();
    CHECK(cpid >= 0, "fork for sched_rr");
    if (cpid == 0) {
        close(pfd[0]);
        struct sched_param sp = { .sched_priority = 10 };
        if (syscall(SYS_sched_setscheduler, 0, SCHED_FIFO, &sp) != 0) _exit(91);
        struct timespec cts = { 99, 99 };
        if (k_sched_rr_get_interval(0, &cts) != 0 || cts.tv_sec != 0 || cts.tv_nsec != 0) _exit(92);
        write(pfd[1], "F", 1);
        sleep_ms(40);
        if (syscall(SYS_sched_setscheduler, 0, SCHED_RR, &sp) != 0) _exit(93);
        if (k_sched_rr_get_interval(0, &cts) != 0 || cts.tv_sec != 0 || cts.tv_nsec != 100000000L) _exit(94);
        write(pfd[1], "R", 1);
        sleep_ms(40);
        close(pfd[1]);
        _exit(0);
    }
    close(pfd[1]);
    char ch = 0;
    CHECK(read(pfd[0], &ch, 1) == 1 && ch == 'F', "child switched to SCHED_FIFO");
    CHECK(k_sched_rr_get_interval(cpid, &ts) == 0 && ts.tv_sec == 0 && ts.tv_nsec == 0, "parent sees child SCHED_FIFO interval=0");
    CHECK(read(pfd[0], &ch, 1) == 1 && ch == 'R', "child switched to SCHED_RR");
    CHECK(k_sched_rr_get_interval(cpid, &ts) == 0 && ts.tv_sec == 0 && ts.tv_nsec == 100000000L, "parent sees child SCHED_RR interval=100ms");
    close(pfd[0]);
    int st = 0;
    CHECK(waitpid(cpid, &st, 0) == cpid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "sched_rr child ok");

    struct timespec thr_ts = { 99, 99 };
    pthread_t th;
    void *retp = NULL;
    CHECK(pthread_create(&th, NULL, sched_rr_worker, &thr_ts) == 0, "pthread sched_rr_get_interval");
    pthread_join(th, &retp);
    CHECK(retp == NULL && thr_ts.tv_sec == 0 && thr_ts.tv_nsec == 100000000L, "pthread sched_rr_get_interval ok");

    printf("PASS: sched_rr_get_interval (SCHED_OTHER/FIFO/RR, cross-proc, pthread, errors)\n");
    return 0;
}

static int test_zero_frame_leak(void) {
    long before = read_core0_live_pages();
    void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(p != MAP_FAILED, "mmap for leak loop");
    for (int i = 0; i < 16; i++) {
        CHECK(k_mlock2(p, 4096, MLOCK_ONFAULT) == 0, "loop mlock2");
        CHECK(munlock(p, 4096) == 0, "loop munlock");

        struct timespec ts = { 0 };
        CHECK(k_sched_rr_get_interval(0, &ts) == 0, "loop sched_rr_get_interval");

        int fd = open("/tmp/b5_leak.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
        CHECK(fd >= 0, "loop open");
        CHECK(k_readahead(fd, 0, 128) == 0, "loop readahead");
        close(fd);
    }
    unlink("/tmp/b5_leak.txt");
    munmap(p, 4096);
    long after = read_core0_live_pages();
    CHECK(before > 0 && after <= before, "zero PMM frame leak across bundle5 loops");
    printf("PASS: zero live_pages leak (before=%ld after=%ld)\n", before, after);
    return 0;
}

int main(void) {
    if (test_mlock2() != 0) return 1;
    if (test_rt_sigqueue_and_tgsigqueue() != 0) return 1;
    if (test_fchroot() != 0) return 1;
    if (test_readahead() != 0) return 1;
    if (test_settimeofday() != 0) return 1;
    if (test_sched_rr_get_interval() != 0) return 1;
    if (test_zero_frame_leak() != 0) return 1;

    printf("BUNDLE5_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel-bundle5-") as tmp:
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

        c_path = tmpdir / "bundle5_test.c"
        bin_path = tmpdir / "bundle5_test"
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

        print("[Bundle 5] Running 4-core KVM tests via lexkernel-run...")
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

        for bad in ("-ENOSYS sysno=129", "-ENOSYS sysno=148", "-ENOSYS sysno=164",
                    "-ENOSYS sysno=187", "-ENOSYS sysno=297", "-ENOSYS sysno=325",
                    "-ENOSYS sysno=472"):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: mlock2 (flags=0, MLOCK_ONFAULT, errors, pthread)",
            "PASS: rt_sigqueueinfo + rt_tgsigqueueinfo (local, cross-proc, CLONE_THREAD, spoof/perm)",
            "PASS: fchroot (VFS + ext4 + nested + EBADF/ENOTDIR/EPERM + pthread)",
            "PASS: readahead (VFS + ext4 + memfd + EBADF/EINVAL + pthread)",
            "PASS: settimeofday (EPERM, EINVAL, EFAULT, clock update, pthread)",
            "PASS: sched_rr_get_interval (SCHED_OTHER/FIFO/RR, cross-proc, pthread, errors)",
            "PASS: zero live_pages leak",
            "BUNDLE5_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 5] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
