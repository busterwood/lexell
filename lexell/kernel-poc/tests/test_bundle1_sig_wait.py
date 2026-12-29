#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 1: pause, rt_sigsuspend, rt_sigtimedwait, waitid."""

from __future__ import annotations

import os
from pathlib import Path
import subprocess
import sys
import tempfile

KERNEL_POC = Path(__file__).resolve().parent.parent
REPO_ROOT = KERNEL_POC.parent.parent
LXLC = Path(os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"
DEFAULT_CACHE_DIR = os.environ.get("LEXKERNEL_CACHE_DIR") or "/tmp/lexkernel-cache-kselftest"

C_SOURCE = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE1_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static void sleep_ms(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

static volatile sig_atomic_t g_usr1_hits = 0;
static volatile sig_atomic_t g_usr2_hits = 0;
static volatile sig_atomic_t g_alrm_hits = 0;
static volatile sig_atomic_t g_suspend_usr1_blocked = -1;
static volatile sig_atomic_t g_suspend_usr2_blocked = -1;
static volatile sig_atomic_t g_suspend_rtmin_blocked = -1;

static void on_usr1(int sig) {
    (void)sig;
    g_usr1_hits++;
}

static void on_usr2(int sig) {
    (void)sig;
    g_usr2_hits++;
}

static void on_alrm(int sig) {
    (void)sig;
    g_alrm_hits++;
}

static void on_usr1_inspect_mask(int sig) {
    (void)sig;
    g_usr1_hits++;
    sigset_t cur;
    sigemptyset(&cur);
    if (syscall(SYS_rt_sigprocmask, SIG_BLOCK, NULL, &cur, 8) == 0) {
        g_suspend_usr1_blocked = sigismember(&cur, SIGUSR1) ? 1 : 0;
        g_suspend_usr2_blocked = sigismember(&cur, SIGUSR2) ? 1 : 0;
        g_suspend_rtmin_blocked = sigismember(&cur, SIGRTMIN) ? 1 : 0;
    }
}

static long sys_pause(void) {
    return syscall(SYS_pause);
}

static long sys_rt_sigsuspend(const void *mask, size_t sz) {
    return syscall(SYS_rt_sigsuspend, mask, sz);
}

static long sys_rt_sigtimedwait(const void *set, siginfo_t *info, const struct timespec *ts, size_t sz) {
    return syscall(SYS_rt_sigtimedwait, set, info, ts, sz);
}

static long sys_waitid(int idtype, id_t id, siginfo_t *infop, int options, struct rusage *ru) {
    return syscall(SYS_waitid, idtype, id, infop, options, ru);
}

static int test_pause(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_alrm;
    CHECK(sigaction(SIGALRM, &sa, NULL) == 0, "sigaction SIGALRM");

    g_alrm_hits = 0;
    struct itimerval itv;
    memset(&itv, 0, sizeof(itv));
    itv.it_value.tv_usec = 20000;
    CHECK(setitimer(ITIMER_REAL, &itv, NULL) == 0, "setitimer for pause");

    errno = 0;
    long r = sys_pause();
    CHECK(r == -1 && errno == EINTR, "pause woken by SIGALRM returns -1/EINTR");
    CHECK(g_alrm_hits == 1, "SIGALRM handler ran once");

    /* Blocked SIGUSR1 and SIG_IGN SIGUSR2 must NOT wake pause; unblocked SIGALRM wakes it */
    sa.sa_handler = on_usr1;
    CHECK(sigaction(SIGUSR1, &sa, NULL) == 0, "sigaction SIGUSR1");
    sa.sa_handler = SIG_IGN;
    CHECK(sigaction(SIGUSR2, &sa, NULL) == 0, "sigaction SIGUSR2 SIG_IGN");

    sigset_t blk, old;
    sigemptyset(&blk);
    sigaddset(&blk, SIGUSR1);
    CHECK(sigprocmask(SIG_BLOCK, &blk, &old) == 0, "block SIGUSR1");

    g_usr1_hits = 0;
    g_alrm_hits = 0;
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for pause ignore/blocked");
    if (pid == 0) {
        pid_t pp = getppid();
        sleep_ms(10);
        kill(pp, SIGUSR1); /* blocked */
        kill(pp, SIGUSR2); /* ignored */
        sleep_ms(15);
        kill(pp, SIGALRM); /* caught */
        _exit(0);
    }

    errno = 0;
    r = sys_pause();
    CHECK(r == -1 && errno == EINTR, "pause woken only by unblocked caught SIGALRM");
    CHECK(g_alrm_hits == 1, "pause ignored blocked/SIG_IGN and woke on SIGALRM");
    CHECK(g_usr1_hits == 0, "blocked SIGUSR1 not delivered yet");

    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "reap pause helper");

    /* Unblocking SIGUSR1 delivers the pending SIGUSR1 */
    CHECK(sigprocmask(SIG_SETMASK, &old, NULL) == 0, "restore mask after pause");
    CHECK(g_usr1_hits == 1, "pending SIGUSR1 delivered on unblock");

    /* Fatal default signal terminates process inside pause */
    pid_t fpid = fork();
    CHECK(fpid >= 0, "fork for fatal pause");
    if (fpid == 0) {
        sa.sa_handler = SIG_DFL;
        sigaction(SIGTERM, &sa, NULL);
        sys_pause();
        _exit(99);
    }
    sleep_ms(15);
    CHECK(kill(fpid, SIGTERM) == 0, "kill fatal pause child");
    CHECK(waitpid(fpid, &st, 0) == fpid, "waitpid fatal pause child");
    CHECK(WIFSIGNALED(st) && WTERMSIG(st) == SIGTERM, "pause child terminated by SIGTERM");

    printf("PASS: pause\n");
    return 0;
}

static int test_rt_sigsuspend(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_usr1_inspect_mask;
    CHECK(sigaction(SIGUSR1, &sa, NULL) == 0, "sigaction SIGUSR1 inspect");
    sa.sa_handler = on_usr2;
    CHECK(sigaction(SIGUSR2, &sa, NULL) == 0, "sigaction SIGUSR2");

    /* Validation errors */
    sigset_t m;
    sigemptyset(&m);
    errno = 0;
    CHECK(sys_rt_sigsuspend(&m, 4) == -1 && errno == EINVAL, "rt_sigsuspend bad sigsetsize -> EINVAL");
    errno = 0;
    CHECK(sys_rt_sigsuspend(NULL, 8) == -1 && errno == EFAULT, "rt_sigsuspend NULL -> EFAULT");
    errno = 0;
    CHECK(sys_rt_sigsuspend((void *)1, 8) == -1 && errno == EFAULT, "rt_sigsuspend bad ptr -> EFAULT");

    /* Already-pending blocked signal delivered immediately; mask restored across rt_sigreturn */
    sigset_t orig, susp, after;
    sigemptyset(&orig);
    sigaddset(&orig, SIGUSR1);
    sigaddset(&orig, SIGUSR2);
    sigaddset(&orig, SIGRTMIN);
    CHECK(sigprocmask(SIG_SETMASK, &orig, NULL) == 0, "set orig mask");

    g_usr1_hits = 0;
    g_usr2_hits = 0;
    g_suspend_usr1_blocked = -1;
    g_suspend_usr2_blocked = -1;
    g_suspend_rtmin_blocked = -1;

    CHECK(kill(getpid(), SIGUSR1) == 0, "queue pending SIGUSR1");
    CHECK(g_usr1_hits == 0, "SIGUSR1 blocked before sigsuspend");

    sigemptyset(&susp);
    sigaddset(&susp, SIGUSR2); /* unblock SIGUSR1 and SIGRTMIN during suspend */

    errno = 0;
    long r = sys_rt_sigsuspend(&susp, 8);
    CHECK(r == -1 && errno == EINTR, "rt_sigsuspend immediate pending -> -1/EINTR");
    CHECK(g_usr1_hits == 1, "rt_sigsuspend delivered SIGUSR1");
    CHECK(g_suspend_usr1_blocked == 1, "SIGUSR1 blocked inside handler");
    CHECK(g_suspend_usr2_blocked == 1, "SIGUSR2 remained blocked from suspend mask");
    CHECK(g_suspend_rtmin_blocked == 0, "SIGRTMIN unblocked inside handler by suspend mask");

    sigemptyset(&after);
    CHECK(sigprocmask(SIG_BLOCK, NULL, &after) == 0, "query mask after rt_sigsuspend");
    CHECK(sigismember(&after, SIGUSR1) == 1, "SIGUSR1 restored in mask");
    CHECK(sigismember(&after, SIGUSR2) == 1, "SIGUSR2 restored in mask");
    CHECK(sigismember(&after, SIGRTMIN) == 1, "SIGRTMIN restored in mask");

    /* Blocking rt_sigsuspend woken by child signal + mask restoration */
    sa.sa_handler = SIG_DFL;
    sigaction(SIGCHLD, &sa, NULL);
    /* Queue a blocked default-ignore SIGCHLD before suspend: must NOT spuriously wake suspend */
    sigaddset(&orig, SIGCHLD);
    CHECK(sigprocmask(SIG_SETMASK, &orig, NULL) == 0, "block SIGCHLD too");
    pid_t zpid = fork();
    CHECK(zpid >= 0, "fork for SIGCHLD");
    if (zpid == 0) _exit(0);
    int st = 0;
    CHECK(waitpid(zpid, &st, 0) == zpid, "reap zpid");

    pid_t wpid = fork();
    CHECK(wpid >= 0, "fork for blocking sigsuspend");
    if (wpid == 0) {
        sleep_ms(20);
        kill(getppid(), SIGUSR1);
        _exit(0);
    }

    g_usr1_hits = 0;
    g_suspend_rtmin_blocked = -1;
    sigemptyset(&susp);
    sigaddset(&susp, SIGUSR2); /* SIGUSR1 and SIGCHLD unblocked */
    errno = 0;
    r = sys_rt_sigsuspend(&susp, 8);
    CHECK(r == -1 && errno == EINTR, "blocking rt_sigsuspend -> -1/EINTR");
    CHECK(g_usr1_hits == 1, "blocking rt_sigsuspend woke on SIGUSR1");
    CHECK(g_suspend_rtmin_blocked == 0, "SIGRTMIN unblocked in blocking suspend handler");

    sigemptyset(&after);
    CHECK(sigprocmask(SIG_BLOCK, NULL, &after) == 0, "query mask after blocking rt_sigsuspend");
    CHECK(sigismember(&after, SIGUSR1) == 1 && sigismember(&after, SIGUSR2) == 1 &&
          sigismember(&after, SIGRTMIN) == 1, "orig mask restored after blocking rt_sigsuspend");

    CHECK(waitpid(wpid, &st, 0) == wpid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "reap wpid");

    sigemptyset(&orig);
    CHECK(sigprocmask(SIG_SETMASK, &orig, NULL) == 0, "clear mask");
    printf("PASS: rt_sigsuspend\n");
    return 0;
}

static int test_rt_sigtimedwait(void) {
    sigset_t set, orig;
    sigemptyset(&set);
    sigaddset(&set, SIGUSR1);
    sigaddset(&set, SIGUSR2);
    CHECK(sigprocmask(SIG_BLOCK, &set, &orig) == 0, "block USR1/USR2");

    /* Validation */
    struct timespec zts = {0, 0};
    siginfo_t si;
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &zts, 4) == -1 && errno == EINVAL, "sigtimedwait bad size -> EINVAL");
    errno = 0;
    CHECK(sys_rt_sigtimedwait(NULL, &si, &zts, 8) == -1 && errno == EFAULT, "sigtimedwait NULL set -> EFAULT");

    void *ro = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(ro != MAP_FAILED, "mmap RO page");

    /* Zero timeout with nothing pending -> EAGAIN (even with RO uinfo) */
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, (siginfo_t *)ro, &zts, 8) == -1 && errno == EAGAIN,
          "sigtimedwait zero timeout -> EAGAIN");

    /* Bad timespec -> EINVAL even if signal is pending */
    CHECK(kill(getpid(), SIGUSR1) == 0, "queue SIGUSR1");
    struct timespec bad_ts1 = {-1, 0};
    struct timespec bad_ts2 = {0, 1000000000L};
    struct timespec bad_ts3 = {0, -5};
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &bad_ts1, 8) == -1 && errno == EINVAL, "neg tv_sec -> EINVAL");
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &bad_ts2, 8) == -1 && errno == EINVAL, "tv_nsec>=1e9 -> EINVAL");
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &bad_ts3, 8) == -1 && errno == EINVAL, "neg tv_nsec -> EINVAL");
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, (void *)1, 8) == -1 && errno == EFAULT, "bad uts ptr -> EFAULT");

    /* Immediate consume of pending SIGUSR1 with RO uinfo -> EFAULT, then valid uinfo -> SIGUSR1 */
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, (siginfo_t *)ro, &zts, 8) == -1 && errno == EFAULT,
          "sigtimedwait RO uinfo on pending signal -> EFAULT");
    CHECK(kill(getpid(), SIGUSR1) == 0, "re-queue SIGUSR1");
    memset(&si, 0xaa, sizeof(si));
    long r = sys_rt_sigtimedwait(&set, &si, &zts, 8);
    CHECK(r == SIGUSR1, "sigtimedwait returns SIGUSR1");
    CHECK(si.si_signo == SIGUSR1 && si.si_errno == 0, "siginfo populated");

    /* Verify signal was consumed from pending set */
    sigset_t pend;
    sigemptyset(&pend);
    CHECK(sigpending(&pend) == 0 && !sigismember(&pend, SIGUSR1), "SIGUSR1 consumed from sigpending");

    /* NULL uinfo works */
    CHECK(kill(getpid(), SIGUSR2) == 0, "queue SIGUSR2");
    CHECK(sys_rt_sigtimedwait(&set, NULL, &zts, 8) == SIGUSR2, "sigtimedwait NULL uinfo -> SIGUSR2");

    /* Finite timeout expiration (ms and sub-ms) -> EAGAIN */
    struct timespec short_ts = {0, 15000000L}; /* 15ms */
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &short_ts, 8) == -1 && errno == EAGAIN,
          "sigtimedwait 15ms timeout -> EAGAIN");
    struct timespec us_ts = {0, 500000L}; /* 500us */
    errno = 0;
    CHECK(sys_rt_sigtimedwait(&set, &si, &us_ts, 8) == -1 && errno == EAGAIN,
          "sigtimedwait 500us timeout -> EAGAIN");

    /* Blocking wait woken by child signal (uts != NULL and uts == NULL) */
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for sigtimedwait wakeup");
    if (pid == 0) {
        sleep_ms(20);
        kill(getppid(), SIGUSR1);
        _exit(0);
    }
    struct timespec long_ts = {2, 0};
    memset(&si, 0, sizeof(si));
    g_usr1_hits = 0;
    r = sys_rt_sigtimedwait(&set, &si, &long_ts, 8);
    CHECK(r == SIGUSR1 && si.si_signo == SIGUSR1, "blocking sigtimedwait woke with SIGUSR1");
    CHECK(g_usr1_hits == 0, "sigtimedwait did not invoke SIGUSR1 handler");
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid, "reap sigtimedwait child");

    /* Infinite wait (uts == NULL) woken by unblocked signal in set without invoking handler */
    sigset_t unblock_usr2;
    sigemptyset(&unblock_usr2);
    sigaddset(&unblock_usr2, SIGUSR2);
    CHECK(sigprocmask(SIG_UNBLOCK, &unblock_usr2, NULL) == 0, "unblock SIGUSR2");
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_usr2;
    CHECK(sigaction(SIGUSR2, &sa, NULL) == 0, "sigaction SIGUSR2");
    g_usr2_hits = 0;

    pid = fork();
    CHECK(pid >= 0, "fork for uts==NULL sigtimedwait");
    if (pid == 0) {
        sleep_ms(20);
        kill(getppid(), SIGUSR2);
        _exit(0);
    }
    r = sys_rt_sigtimedwait(&set, &si, NULL, 8);
    CHECK(r == SIGUSR2 && si.si_signo == SIGUSR2, "uts==NULL sigtimedwait woke with SIGUSR2");
    CHECK(g_usr2_hits == 0, "unblocked signal in waitSet consumed without running handler");
    CHECK(waitpid(pid, &st, 0) == pid, "reap sigtimedwait child 2");

    /* Interruption by unblocked signal NOT in waitSet -> -1/EINTR */
    sa.sa_handler = on_alrm;
    CHECK(sigaction(SIGALRM, &sa, NULL) == 0, "sigaction SIGALRM");
    g_alrm_hits = 0;
    struct itimerval itv;
    memset(&itv, 0, sizeof(itv));
    itv.it_value.tv_usec = 15000;
    CHECK(setitimer(ITIMER_REAL, &itv, NULL) == 0, "setitimer for EINTR");
    errno = 0;
    r = sys_rt_sigtimedwait(&set, &si, &long_ts, 8);
    CHECK(r == -1 && errno == EINTR, "unblocked non-waitSet SIGALRM interrupts with EINTR");
    CHECK(g_alrm_hits == 1, "SIGALRM handler ran during sigtimedwait EINTR");

    /* SIGKILL cannot be caught/waited by sigtimedwait */
    pid_t kpid = fork();
    CHECK(kpid >= 0, "fork for SIGKILL sigtimedwait");
    if (kpid == 0) {
        sigset_t kset;
        sigemptyset(&kset);
        sigaddset(&kset, SIGKILL);
        sys_rt_sigtimedwait(&kset, NULL, NULL, 8);
        _exit(88);
    }
    sleep_ms(15);
    CHECK(kill(kpid, SIGKILL) == 0, "SIGKILL child in sigtimedwait");
    CHECK(waitpid(kpid, &st, 0) == kpid && WIFSIGNALED(st) && WTERMSIG(st) == SIGKILL,
          "SIGKILL still kills process waiting on {SIGKILL}");

    /* SIGCHLD blocked + rt_sigtimedwait consumes SIGCHLD on child exit */
    sigset_t chset;
    sigemptyset(&chset);
    sigaddset(&chset, SIGCHLD);
    CHECK(sigprocmask(SIG_BLOCK, &chset, NULL) == 0, "block SIGCHLD");
    pid_t chp = fork();
    CHECK(chp >= 0, "fork for SIGCHLD sigtimedwait");
    if (chp == 0) {
        sleep_ms(15);
        _exit(7);
    }
    memset(&si, 0, sizeof(si));
    r = sys_rt_sigtimedwait(&chset, &si, &long_ts, 8);
    CHECK(r == SIGCHLD && si.si_signo == SIGCHLD, "sigtimedwait consumed blocked SIGCHLD");
    CHECK(waitpid(chp, &st, 0) == chp && WIFEXITED(st) && WEXITSTATUS(st) == 7, "reap SIGCHLD child");

    munmap(ro, 4096);
    CHECK(sigprocmask(SIG_SETMASK, &orig, NULL) == 0, "restore mask");
    printf("PASS: rt_sigtimedwait\n");
    return 0;
}

static int test_waitid(void) {
    siginfo_t si;
    void *ro = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(ro != MAP_FAILED, "mmap RO page for waitid");

    /* Validation checks */
    errno = 0;
    CHECK(sys_waitid(99, 0, &si, WEXITED, NULL) == -1 && errno == EINVAL, "bad idtype -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, &si, 0, NULL) == -1 && errno == EINVAL, "options=0 -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, &si, WNOHANG, NULL) == -1 && errno == EINVAL, "WNOHANG only -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, &si, WEXITED | 0x100, NULL) == -1 && errno == EINVAL, "unknown option -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_PID, 0, &si, WEXITED, NULL) == -1 && errno == EINVAL, "P_PID id=0 -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_PID, (id_t)-1, &si, WEXITED, NULL) == -1 && errno == EINVAL, "P_PID id=-1 -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_PGID, (id_t)-1, &si, WEXITED, NULL) == -1 && errno == EINVAL, "P_PGID id=-1 -> EINVAL");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, (siginfo_t *)ro, WEXITED, NULL) == -1 && errno == EFAULT, "RO infop -> EFAULT");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, (siginfo_t *)1, WEXITED, NULL) == -1 && errno == EFAULT, "bad infop -> EFAULT");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, &si, WEXITED, (struct rusage *)ro) == -1 && errno == EFAULT, "RO rusage -> EFAULT");

    /* No children -> ECHILD and infop zeroed */
    memset(&si, 0xaa, sizeof(si));
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, &si, WEXITED, NULL) == -1 && errno == ECHILD, "no children -> ECHILD");
    CHECK(si.si_signo == 0 && si.si_pid == 0, "infop zeroed on ECHILD");

    /* WNOHANG on running child -> returns 0 with zeroed infop */
    pid_t c1 = fork();
    CHECK(c1 >= 0, "fork c1");
    if (c1 == 0) {
        sleep_ms(40);
        _exit(11);
    }
    memset(&si, 0x55, sizeof(si));
    CHECK(sys_waitid(P_PID, (id_t)c1, &si, WEXITED | WNOHANG, NULL) == 0, "WNOHANG running child -> 0");
    CHECK(si.si_signo == 0 && si.si_pid == 0, "WNOHANG running child zeroes infop");

    /* Bad infop must fail with EFAULT WITHOUT reaping zombie */
    pid_t c2 = fork();
    CHECK(c2 >= 0, "fork c2");
    if (c2 == 0) _exit(22);
    sleep_ms(10);
    errno = 0;
    CHECK(sys_waitid(P_PID, (id_t)c2, (siginfo_t *)ro, WEXITED, NULL) == -1 && errno == EFAULT,
          "RO infop on zombie -> EFAULT");

    /* WNOWAIT leaves zombie intact, subsequent waitid reaps it, rusage zeroed */
    struct rusage ru;
    memset(&ru, 0x77, sizeof(ru));
    memset(&si, 0, sizeof(si));
    CHECK(sys_waitid(P_PID, (id_t)c2, &si, WEXITED | WNOWAIT, &ru) == 0, "WNOWAIT c2");
    CHECK(si.si_signo == SIGCHLD && si.si_code == CLD_EXITED && si.si_pid == c2 && si.si_status == 22,
          "WNOWAIT siginfo matches c2");
    CHECK(ru.ru_maxrss == 0 && ru.ru_utime.tv_sec == 0, "rusage zeroed");

    /* WSTOPPED|WNOHANG on zombie -> ECHILD */
    errno = 0;
    CHECK(sys_waitid(P_PID, (id_t)c2, &si, WSTOPPED | WNOHANG, NULL) == -1 && errno == ECHILD,
          "WSTOPPED on zombie -> ECHILD");

    /* Now reap c2 without WNOWAIT */
    memset(&si, 0, sizeof(si));
    CHECK(sys_waitid(P_PID, (id_t)c2, &si, WEXITED, NULL) == 0, "reap c2 after WNOWAIT");
    CHECK(si.si_signo == SIGCHLD && si.si_code == CLD_EXITED && si.si_pid == c2 && si.si_status == 22,
          "reap after WNOWAIT siginfo matches");
    errno = 0;
    CHECK(sys_waitid(P_PID, (id_t)c2, &si, WEXITED, NULL) == -1 && errno == ECHILD,
          "c2 already reaped -> ECHILD");

    /* Blocking waitid P_PID on c1 */
    memset(&si, 0, sizeof(si));
    CHECK(sys_waitid(P_PID, (id_t)c1, &si, WEXITED, NULL) == 0, "blocking waitid c1");
    CHECK(si.si_signo == SIGCHLD && si.si_code == CLD_EXITED && si.si_pid == c1 && si.si_status == 11,
          "blocking waitid c1 siginfo");

    /* P_ALL with NULL infop */
    pid_t c3 = fork();
    CHECK(c3 >= 0, "fork c3");
    if (c3 == 0) _exit(33);
    CHECK(sys_waitid(P_ALL, 0, NULL, WEXITED, NULL) == 0, "P_ALL with NULL infop");
    errno = 0;
    CHECK(sys_waitid(P_ALL, 0, NULL, WEXITED, NULL) == -1 && errno == ECHILD, "c3 reaped");

    /* P_PGID + CLD_KILLED */
    pid_t c4 = fork();
    CHECK(c4 >= 0, "fork c4");
    if (c4 == 0) {
        setpgid(0, 0);
        sys_pause();
        _exit(0);
    }
    sleep_ms(15);
    /* Wrong pgid -> ECHILD */
    errno = 0;
    CHECK(sys_waitid(P_PGID, (id_t)(c4 + 100), &si, WEXITED | WNOHANG, NULL) == -1 && errno == ECHILD,
          "P_PGID non-matching pgid -> ECHILD");
    /* P_PGID id=0 (caller's pgid) must NOT match c4 since c4 moved to its own pgid */
    errno = 0;
    CHECK(sys_waitid(P_PGID, 0, &si, WEXITED | WNOHANG, NULL) == -1 && errno == ECHILD,
          "P_PGID id=0 excludes child in new pgid");

    CHECK(kill(c4, SIGKILL) == 0, "SIGKILL c4");
    memset(&si, 0, sizeof(si));
    CHECK(sys_waitid(P_PGID, (id_t)c4, &si, WEXITED, NULL) == 0, "P_PGID c4");
    CHECK(si.si_signo == SIGCHLD && si.si_code == CLD_KILLED && si.si_pid == c4 && si.si_status == SIGKILL,
          "P_PGID CLD_KILLED siginfo");

    /* COW siginfo_t page after fork + WNOHANG */
    siginfo_t *cow_si = (siginfo_t *)mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(cow_si != MAP_FAILED, "mmap cow_si");
    memset(cow_si, 0x33, sizeof(*cow_si));
    pid_t c5 = fork();
    CHECK(c5 >= 0, "fork c5 for COW infop");
    if (c5 == 0) {
        sleep_ms(10);
        _exit(66);
    }
    CHECK(sys_waitid(P_PID, (id_t)c5, cow_si, WEXITED, NULL) == 0, "waitid COW infop");
    CHECK(cow_si->si_signo == SIGCHLD && cow_si->si_code == CLD_EXITED &&
          cow_si->si_pid == c5 && cow_si->si_status == 66, "waitid COW siginfo matches");
    munmap(cow_si, 4096);

    munmap(ro, 4096);
    printf("PASS: waitid\n");
    return 0;
}

struct thr_wait_arg {
    pid_t child;
    int ok;
    siginfo_t si;
};

static void *thread_waitid_fn(void *arg) {
    struct thr_wait_arg *wa = (struct thr_wait_arg *)arg;
    memset(&wa->si, 0, sizeof(wa->si));
    long r = sys_waitid(P_PID, (id_t)wa->child, &wa->si, WEXITED, NULL);
    wa->ok = (r == 0 && wa->si.si_signo == SIGCHLD && wa->si.si_code == CLD_EXITED &&
              wa->si.si_pid == wa->child && wa->si.si_status == 55) ? 1 : 0;
    return NULL;
}

static void *thread_sigwait_fn(void *arg) {
    int *out = (int *)arg;
    sigset_t s;
    sigemptyset(&s);
    sigaddset(&s, SIGUSR1);
    sigprocmask(SIG_BLOCK, &s, NULL);
    siginfo_t si;
    memset(&si, 0, sizeof(si));
    struct timespec ts = {2, 0};
    long r = sys_rt_sigtimedwait(&s, &si, &ts, 8);
    *out = (r == SIGUSR1 && si.si_signo == SIGUSR1) ? 1 : 0;
    return NULL;
}

static void *thread_sigsuspend_fn(void *arg) {
    int *out = (int *)arg;
    sigset_t orig, susp, after;
    sigemptyset(&orig);
    sigaddset(&orig, SIGUSR1);
    sigaddset(&orig, SIGUSR2);
    sigprocmask(SIG_SETMASK, &orig, NULL);
    sigemptyset(&susp);
    sigaddset(&susp, SIGUSR2); /* unblock SIGUSR1 */
    g_usr1_hits = 0;
    errno = 0;
    long r = sys_rt_sigsuspend(&susp, 8);
    sigemptyset(&after);
    sigprocmask(SIG_BLOCK, NULL, &after);
    *out = (r == -1 && errno == EINTR && g_usr1_hits == 1 &&
            sigismember(&after, SIGUSR1) == 1 && sigismember(&after, SIGUSR2) == 1) ? 1 : 0;
    return NULL;
}

static int test_multithread(void) {
    /* Non-leader CLONE_THREAD thread blocking on waitid for leader's child */
    pid_t c = fork();
    CHECK(c >= 0, "fork child for pthread waitid");
    if (c == 0) {
        sleep_ms(30);
        _exit(55);
    }
    struct thr_wait_arg wa;
    wa.child = c;
    wa.ok = 0;
    pthread_t th;
    CHECK(pthread_create(&th, NULL, thread_waitid_fn, &wa) == 0, "pthread_create waitid");
    CHECK(pthread_join(th, NULL) == 0, "pthread_join waitid");
    CHECK(wa.ok == 1, "pthread blocking waitid across cores reaped child");

    /* pthread blocked in rt_sigtimedwait woken by pthread_kill */
    sigset_t s, old;
    sigemptyset(&s);
    sigaddset(&s, SIGUSR1);
    CHECK(sigprocmask(SIG_BLOCK, &s, &old) == 0, "block SIGUSR1 in main");
    int sig_ok = 0;
    pthread_t th2;
    CHECK(pthread_create(&th2, NULL, thread_sigwait_fn, &sig_ok) == 0, "pthread_create sigwait");
    sleep_ms(20);
    CHECK(pthread_kill(th2, SIGUSR1) == 0, "pthread_kill SIGUSR1");
    CHECK(pthread_join(th2, NULL) == 0, "pthread_join sigwait");
    CHECK(sig_ok == 1, "pthread rt_sigtimedwait woken by pthread_kill");
    CHECK(sigprocmask(SIG_SETMASK, &old, NULL) == 0, "restore main mask");

    /* pthread blocked in rt_sigsuspend woken by pthread_kill + mask restored */
    struct sigaction sa_u1;
    memset(&sa_u1, 0, sizeof(sa_u1));
    sa_u1.sa_handler = on_usr1;
    CHECK(sigaction(SIGUSR1, &sa_u1, NULL) == 0, "sigaction SIGUSR1 for pthread sigsuspend");
    int susp_ok = 0;
    pthread_t th3;
    CHECK(pthread_create(&th3, NULL, thread_sigsuspend_fn, &susp_ok) == 0, "pthread_create sigsuspend");
    sleep_ms(20);
    CHECK(pthread_kill(th3, SIGUSR1) == 0, "pthread_kill SIGUSR1 sigsuspend");
    CHECK(pthread_join(th3, NULL) == 0, "pthread_join sigsuspend");
    CHECK(susp_ok == 1, "pthread rt_sigsuspend woken and mask restored");

    printf("PASS: multithread bundle1\n");
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (test_pause() != 0) return 1;
    if (test_rt_sigsuspend() != 0) return 1;
    if (test_rt_sigtimedwait() != 0) return 1;
    if (test_waitid() != 0) return 1;
    if (test_multithread() != 0) return 1;
    printf("BUNDLE1_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-bundle1-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[Bundle 1] Building kernel.elf (--link-only)...")
        res = subprocess.run(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            cwd=KERNEL_POC,
            env={**os.environ, "BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=120,
        )
        if res.returncode != 0:
            print(res.stdout)
            print(res.stderr, file=sys.stderr)
            return 1

        c_path = tmpdir / "bundle1_test.c"
        bin_path = tmpdir / "bundle1_test"
        c_path.write_text(C_SOURCE)
        comp = subprocess.run(
            [MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_path), "-o", str(bin_path)],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=60,
        )
        if comp.returncode != 0:
            print(comp.stdout)
            print(comp.stderr, file=sys.stderr)
            return 1

        print("[Bundle 1] Running 4-core KVM tests via lexkernel-run...")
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

        required = [
            "PASS: pause",
            "PASS: rt_sigsuspend",
            "PASS: rt_sigtimedwait",
            "PASS: waitid",
            "PASS: multithread bundle1",
            "BUNDLE1_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 1] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
