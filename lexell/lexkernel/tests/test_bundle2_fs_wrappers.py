#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 2:
epoll_pwait2, sync, syncfs, creat, utime, utimes, futimesat, fchmodat2 (+ utimensat timestamps).
"""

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
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <utime.h>

#ifndef SYS_creat
#define SYS_creat 85
#endif
#ifndef SYS_utime
#define SYS_utime 132
#endif
#ifndef SYS_sync
#define SYS_sync 162
#endif
#ifndef SYS_utimes
#define SYS_utimes 235
#endif
#ifndef SYS_futimesat
#define SYS_futimesat 261
#endif
#ifndef SYS_utimensat
#define SYS_utimensat 280
#endif
#ifndef SYS_syncfs
#define SYS_syncfs 306
#endif
#ifndef SYS_epoll_pwait2
#define SYS_epoll_pwait2 441
#endif
#ifndef SYS_fchmodat2
#define SYS_fchmodat2 452
#endif

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE2_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static void sleep_ms(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

static long sys_epoll_pwait2(int epfd, struct epoll_event *events, int maxevents,
                             const struct timespec *timeout, const void *sigmask, size_t sigsetsize) {
    return syscall(SYS_epoll_pwait2, epfd, events, maxevents, timeout, sigmask, sigsetsize);
}

static long sys_sync(void) {
    return syscall(SYS_sync);
}

static long sys_syncfs(int fd) {
    return syscall(SYS_syncfs, fd);
}

static long sys_creat(const char *path, mode_t mode) {
    return syscall(SYS_creat, path, mode);
}

static long sys_utime(const char *path, const struct utimbuf *times) {
    return syscall(SYS_utime, path, times);
}

static long sys_utimes(const char *path, const struct timeval times[2]) {
    return syscall(SYS_utimes, path, times);
}

static long sys_futimesat(int dirfd, const char *path, const struct timeval times[2]) {
    return syscall(SYS_futimesat, dirfd, path, times);
}

static long sys_utimensat(int dirfd, const char *path, const struct timespec times[2], int flags) {
    return syscall(SYS_utimensat, dirfd, path, times, flags);
}

static long sys_fchmodat2(int dirfd, const char *path, mode_t mode, int flags) {
    return syscall(SYS_fchmodat2, dirfd, path, mode, flags);
}

static volatile sig_atomic_t g_usr1 = 0;
static volatile sig_atomic_t g_usr2 = 0;

static void on_usr1(int sig) { (void)sig; g_usr1++; }
static void on_usr2(int sig) { (void)sig; g_usr2++; }

struct epoll_mt_arg {
    int epfd;
    int efd;
    int ok;
};

static void *epoll_mt_worker(void *arg) {
    struct epoll_mt_arg *a = (struct epoll_mt_arg *)arg;
    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));

    /* Remote pretouch check on fresh mmap page for events buffer */
    void *pg = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pg == MAP_FAILED) return NULL;
    struct epoll_event *evp = (struct epoll_event *)pg;

    struct timespec ts_zero = { 0, 0 };
    if (sys_epoll_pwait2(a->epfd, evp, 4, &ts_zero, NULL, 0) != 0) {
        munmap(pg, 4096);
        return NULL;
    }

    uint64_t val = 1;
    if (write(a->efd, &val, sizeof(val)) != (ssize_t)sizeof(val)) {
        munmap(pg, 4096);
        return NULL;
    }

    struct timespec ts_wait = { 0, 50000000L };
    long n = sys_epoll_pwait2(a->epfd, evp, 4, &ts_wait, NULL, 8);
    if (n != 1 || evp[0].data.u64 != 0x1234ULL) {
        munmap(pg, 4096);
        return NULL;
    }
    munmap(pg, 4096);
    a->ok = 1;
    return NULL;
}

static int test_epoll_pwait2(void) {
    int ep = epoll_create1(EPOLL_CLOEXEC);
    CHECK(ep >= 0, "epoll_create1");
    int efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    CHECK(efd >= 0, "eventfd");

    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.u64 = 0x1234ULL;
    CHECK(epoll_ctl(ep, EPOLL_CTL_ADD, efd, &ev) == 0, "epoll_ctl add");

    struct epoll_event out[4];
    memset(out, 0, sizeof(out));

    /* Invalid args */
    errno = 0;
    CHECK(sys_epoll_pwait2(-1, out, 4, NULL, NULL, 0) == -1 && errno == EBADF, "bad epfd -> EBADF");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 0, NULL, NULL, 0) == -1 && errno == EINVAL, "maxevents=0 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, -1, NULL, NULL, 0) == -1 && errno == EINVAL, "maxevents=-1 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, NULL, 2, NULL, NULL, 0) == -1 && errno == EFAULT, "events=NULL -> EFAULT");

    struct timespec bad_ts1 = { -1, 0 };
    struct timespec bad_ts2 = { 0, -1 };
    struct timespec bad_ts3 = { 0, 1000000000L };
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, &bad_ts1, NULL, 0) == -1 && errno == EINVAL, "tv_sec<0 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, &bad_ts2, NULL, 0) == -1 && errno == EINVAL, "tv_nsec<0 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, &bad_ts3, NULL, 0) == -1 && errno == EINVAL, "tv_nsec>=1e9 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, (const struct timespec *)0x1234, NULL, 0) == -1 && errno == EFAULT, "bad timeout ptr -> EFAULT");

    sigset_t empty_mask;
    sigemptyset(&empty_mask);
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, NULL, &empty_mask, 4) == -1 && errno == EINVAL, "sigsetsize!=8 -> EINVAL");
    errno = 0;
    CHECK(sys_epoll_pwait2(ep, out, 4, NULL, (const void *)0x1234, 8) == -1 && errno == EFAULT, "bad sigmask ptr -> EFAULT");

    /* Zero timeout when empty, NULL sigmask with sigsetsize=0 allowed */
    struct timespec ts_zero = { 0, 0 };
    CHECK(sys_epoll_pwait2(ep, out, 4, &ts_zero, NULL, 0) == 0, "zero timeout empty");

    /* Sub-ms timeout */
    struct timespec ts_subms = { 0, 200000L };
    CHECK(sys_epoll_pwait2(ep, out, 4, &ts_subms, NULL, 8) == 0, "sub-ms timeout empty");

    /* Ms timeout */
    struct timespec ts_20ms = { 0, 20000000L };
    CHECK(sys_epoll_pwait2(ep, out, 4, &ts_20ms, NULL, 8) == 0, "20ms timeout empty");

    /* Ready event with NULL timeout */
    uint64_t v = 7;
    CHECK(write(efd, &v, sizeof(v)) == (ssize_t)sizeof(v), "write eventfd");
    CHECK(sys_epoll_pwait2(ep, out, 4, NULL, NULL, 8) == 1 && out[0].data.u64 == 0x1234ULL, "ready with NULL timeout");
    CHECK(read(efd, &v, sizeof(v)) == (ssize_t)sizeof(v), "drain eventfd");

    /* Signal mask swap: SIGUSR1 blocked in thread, unblocked in epoll_pwait2 */
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_usr1;
    CHECK(sigaction(SIGUSR1, &sa, NULL) == 0, "sigaction SIGUSR1");
    sa.sa_handler = on_usr2;
    CHECK(sigaction(SIGUSR2, &sa, NULL) == 0, "sigaction SIGUSR2");

    sigset_t blk, old, unblk_usr1;
    sigemptyset(&blk);
    sigaddset(&blk, SIGUSR1);
    CHECK(sigprocmask(SIG_BLOCK, &blk, &old) == 0, "block SIGUSR1");

    /* Raise blocked SIGUSR1, then call epoll_pwait2 with empty sigmask -> EINTR + handler runs */
    g_usr1 = 0;
    CHECK(kill(getpid(), SIGUSR1) == 0, "raise blocked SIGUSR1");
    CHECK(g_usr1 == 0, "SIGUSR1 held while blocked");
    sigemptyset(&unblk_usr1);
    errno = 0;
    struct timespec ts_long = { 0, 100000000L };
    CHECK(sys_epoll_pwait2(ep, out, 4, &ts_long, &unblk_usr1, 8) == -1 && errno == EINTR, "epoll_pwait2 unblocked pending SIGUSR1 -> EINTR");
    CHECK(g_usr1 == 1, "SIGUSR1 delivered during epoll_pwait2");

    /* Original mask still has SIGUSR1 blocked */
    sigset_t cur;
    sigemptyset(&cur);
    CHECK(sigprocmask(SIG_BLOCK, NULL, &cur) == 0 && sigismember(&cur, SIGUSR1), "orig sigmask restored after EINTR");

    /* Raise SIGUSR2 while blocked by epoll_pwait2 sigmask: delivered only after timeout returns */
    g_usr2 = 0;
    sigset_t blk_both;
    sigemptyset(&blk_both);
    sigaddset(&blk_both, SIGUSR1);
    sigaddset(&blk_both, SIGUSR2);
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for sigusr2");
    if (pid == 0) {
        sleep_ms(10);
        kill(getppid(), SIGUSR2);
        _exit(0);
    }
    struct timespec ts_30ms = { 0, 30000000L };
    long er = sys_epoll_pwait2(ep, out, 4, &ts_30ms, &blk_both, 8);
    CHECK(er == 0, "epoll_pwait2 blocked SIGUSR2 until timeout");
    CHECK(g_usr2 == 1, "SIGUSR2 delivered upon return when orig mask restored");
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "reap child");

    /* Multithreaded remote epoll_pwait2 */
    struct epoll_mt_arg mta = { .epfd = ep, .efd = efd, .ok = 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, epoll_mt_worker, &mta) == 0, "pthread_create epoll_pwait2");
    CHECK(pthread_join(th, NULL) == 0, "pthread_join epoll_pwait2");
    CHECK(mta.ok == 1, "remote thread epoll_pwait2 ok");

    CHECK(sigprocmask(SIG_SETMASK, &old, NULL) == 0, "restore initial mask");
    close(efd);
    close(ep);
    printf("PASS: epoll_pwait2\n");
    return 0;
}

struct sync_mt_arg {
    int open_fd;
    int closed_fd;
    int ok;
};

static void *sync_mt_worker(void *arg) {
    struct sync_mt_arg *a = (struct sync_mt_arg *)arg;
    if (sys_sync() != 0) return NULL;
    if (sys_syncfs(a->open_fd) != 0) return NULL;
    errno = 0;
    if (sys_syncfs(a->closed_fd) != -1 || errno != EBADF) return NULL;
    a->ok = 1;
    return NULL;
}

static int test_sync_and_syncfs(void) {
    CHECK(sys_sync() == 0, "sync() returns 0");

    errno = 0;
    CHECK(sys_syncfs(-1) == -1 && errno == EBADF, "syncfs(-1) -> EBADF");
    errno = 0;
    CHECK(sys_syncfs(999) == -1 && errno == EBADF, "syncfs(999) -> EBADF");

    /* ext4 file + dir syncfs + global sync after dirty write without fsync */
    int mfd = open("/mnt/bundle2_sync.txt", O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(mfd >= 0, "open /mnt/bundle2_sync.txt");
    CHECK(write(mfd, "sync-data-1234\n", 15) == 15, "write /mnt/bundle2_sync.txt");
    CHECK(sys_syncfs(mfd) == 0, "syncfs(ext4 file)");
    CHECK(write(mfd, "sync-more-5678\n", 15) == 15, "write more /mnt/bundle2_sync.txt");
    CHECK(sys_sync() == 0, "sync() after dirty ext4 write");

    int mdir = open("/mnt", O_RDONLY | O_DIRECTORY);
    CHECK(mdir >= 0, "open /mnt dir");
    CHECK(sys_syncfs(mdir) == 0, "syncfs(ext4 dir)");
    close(mdir);

    /* Non-disk FDs: VFS file, pipe, memfd, eventfd */
    int vfd = open("/tmp/bundle2_vfs_sync.txt", O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(vfd >= 0, "open /tmp/bundle2_vfs_sync.txt");
    CHECK(write(vfd, "vfs", 3) == 3, "write vfs");
    CHECK(sys_syncfs(vfd) == 0, "syncfs(vfs file)");
    close(vfd);

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe");
    CHECK(sys_syncfs(pfd[0]) == 0 && sys_syncfs(pfd[1]) == 0, "syncfs(pipe)");
    close(pfd[0]);
    close(pfd[1]);

    int mem = (int)syscall(SYS_memfd_create, "b2mem", 0);
    CHECK(mem >= 0, "memfd_create");
    CHECK(sys_syncfs(mem) == 0, "syncfs(memfd)");
    close(mem);

    int efd = eventfd(0, 0);
    CHECK(efd >= 0, "eventfd");
    CHECK(sys_syncfs(efd) == 0, "syncfs(eventfd)");
    close(efd);

    /* Closed FD */
    int tmp_fd = open("/tmp/bundle2_closed.txt", O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(tmp_fd >= 0, "open tmp_fd");
    close(tmp_fd);
    errno = 0;
    CHECK(sys_syncfs(tmp_fd) == -1 && errno == EBADF, "syncfs(closed fd) -> EBADF");

    /* Remote CLONE_THREAD syncfs */
    struct sync_mt_arg sa = { .open_fd = mfd, .closed_fd = tmp_fd, .ok = 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, sync_mt_worker, &sa) == 0, "pthread_create syncfs");
    CHECK(pthread_join(th, NULL) == 0, "pthread_join syncfs");
    CHECK(sa.ok == 1, "remote thread syncfs ok");

    close(mfd);
    printf("PASS: sync & syncfs\n");
    return 0;
}

struct creat_mt_arg {
    const char *path;
    int fd;
    int ok;
};

static void *creat_mt_worker(void *arg) {
    struct creat_mt_arg *a = (struct creat_mt_arg *)arg;
    int fd = (int)sys_creat(a->path, 0640);
    if (fd < 0) return NULL;
    if (write(fd, "thr-creat", 9) != 9) { close(fd); return NULL; }
    a->fd = fd;
    a->ok = 1;
    return NULL;
}

static int test_creat_tree(const char *base_dir, const char *label) {
    char p[256];
    snprintf(p, sizeof(p), "%s/b2_creat_%s.txt", base_dir, label);
    unlink(p);

    mode_t old_um = umask(0027);
    int fd = (int)sys_creat(p, 0666);
    umask(old_um);
    CHECK(fd >= 0, "creat new file");

    struct stat st;
    CHECK(fstat(fd, &st) == 0, "fstat created");
    CHECK((st.st_mode & 0777) == 0640, "creat mode masked by umask (0666 & ~0027 == 0640)");
    CHECK(write(fd, "hello-creat-1234", 16) == 16, "write to creat fd");

    /* O_WRONLY check: read must fail with EBADF */
    char rbuf[8];
    errno = 0;
    CHECK(read(fd, rbuf, sizeof(rbuf)) == -1 && errno == EBADF, "creat fd is O_WRONLY (read -> EBADF)");
    close(fd);

    /* Recreate truncates existing file */
    int fd2 = (int)sys_creat(p, 0600);
    CHECK(fd2 >= 0, "creat existing truncates");
    CHECK(fstat(fd2, &st) == 0 && st.st_size == 0, "creat truncated size to 0");
    close(fd2);

    /* Directory -> EISDIR */
    char dpath[256];
    snprintf(dpath, sizeof(dpath), "%s/b2_creat_dir_%s", base_dir, label);
    mkdir(dpath, 0755);
    errno = 0;
    CHECK(sys_creat(dpath, 0644) == -1 && errno == EISDIR, "creat on dir -> EISDIR");

    /* Bad path / missing parent */
    errno = 0;
    CHECK(sys_creat(NULL, 0644) == -1 && errno == EFAULT, "creat(NULL) -> EFAULT");
    char missing[256];
    snprintf(missing, sizeof(missing), "%s/no_such_dir_b2/file", base_dir);
    errno = 0;
    CHECK(sys_creat(missing, 0644) == -1 && errno == ENOENT, "creat missing parent -> ENOENT");

    /* Multithreaded creat */
    char tp[256];
    snprintf(tp, sizeof(tp), "%s/b2_creat_mt_%s.txt", base_dir, label);
    unlink(tp);
    struct creat_mt_arg ca = { .path = tp, .fd = -1, .ok = 0 };
    pthread_t th;
    CHECK(pthread_create(&th, NULL, creat_mt_worker, &ca) == 0, "pthread_create creat");
    CHECK(pthread_join(th, NULL) == 0, "pthread_join creat");
    CHECK(ca.ok == 1 && ca.fd >= 0, "remote thread creat ok");
    CHECK(fstat(ca.fd, &st) == 0 && st.st_size == 9, "main sees remote-created fd");
    close(ca.fd);

    return 0;
}

static int test_creat(void) {
    if (test_creat_tree("/tmp", "vfs") != 0) return 1;
    if (test_creat_tree("/mnt", "ext4") != 0) return 1;
    printf("PASS: creat (VFS + ext4 + multithread)\n");
    return 0;
}

static int test_timestamps_tree(const char *base_dir, const char *label) {
    char dirp[256], fpath[256], lpath[256];
    snprintf(dirp, sizeof(dirp), "%s/b2_ts_%s", base_dir, label);
    snprintf(fpath, sizeof(fpath), "%s/file.txt", dirp);
    snprintf(lpath, sizeof(lpath), "%s/link.txt", dirp);
    mkdir(dirp, 0755);

    int fd = open(fpath, O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(fd >= 0, "create file for timestamps");
    CHECK(write(fd, "ts", 2) == 2, "write file");
    close(fd);

    /* 1. utime with explicit utimbuf */
    struct utimbuf ub = { .actime = 1700000111L, .modtime = 1700000222L };
    CHECK(sys_utime(fpath, &ub) == 0, "utime explicit");

    struct stat st;
    memset(&st, 0, sizeof(st));
    CHECK(stat(fpath, &st) == 0, "stat after utime");
    CHECK(st.st_atim.tv_sec == 1700000111L && st.st_atim.tv_nsec == 0, "utime atime matches");
    CHECK(st.st_mtim.tv_sec == 1700000222L && st.st_mtim.tv_nsec == 0, "utime mtime matches");
    CHECK(st.st_ctim.tv_sec > 0, "utime ctime populated");

    /* Repeated stat hits cache cleanly */
    struct stat st2;
    memset(&st2, 0, sizeof(st2));
    CHECK(stat(fpath, &st2) == 0, "second stat after utime");
    CHECK(st2.st_atim.tv_sec == 1700000111L && st2.st_mtim.tv_sec == 1700000222L, "cached stat preserves timestamps");

    /* statx also matches */
    struct statx sx;
    memset(&sx, 0, sizeof(sx));
    CHECK(statx(AT_FDCWD, fpath, 0, STATX_BASIC_STATS, &sx) == 0, "statx after utime");
    CHECK(sx.stx_atime.tv_sec == 1700000111L && sx.stx_mtime.tv_sec == 1700000222L, "statx timestamps match");

    /* 2. utime(NULL) -> current wall clock */
    CHECK(sys_utime(fpath, NULL) == 0, "utime(NULL)");
    CHECK(stat(fpath, &st) == 0, "stat after utime(NULL)");
    CHECK(st.st_atim.tv_sec != 1700000111L && st.st_mtim.tv_sec != 1700000222L, "utime(NULL) updated timestamps to now");

    /* utime errors */
    errno = 0;
    CHECK(sys_utime(NULL, &ub) == -1 && errno == EFAULT, "utime(NULL, &ub) -> EFAULT");
    errno = 0;
    CHECK(sys_utime(fpath, (const struct utimbuf *)0x1234) == -1 && errno == EFAULT, "utime bad buf -> EFAULT");

    /* 3. utimes with struct timeval[2] */
    struct timeval tvs[2] = {
        { .tv_sec = 1710000333L, .tv_usec = 123456L },
        { .tv_sec = 1710000444L, .tv_usec = 654321L },
    };
    CHECK(sys_utimes(fpath, tvs) == 0, "utimes explicit");
    CHECK(stat(fpath, &st) == 0, "stat after utimes");
    CHECK(st.st_atim.tv_sec == 1710000333L && st.st_atim.tv_nsec == 123456000L, "utimes atime matches");
    CHECK(st.st_mtim.tv_sec == 1710000444L && st.st_mtim.tv_nsec == 654321000L, "utimes mtime matches");

    /* utimes(NULL) */
    CHECK(sys_utimes(fpath, NULL) == 0, "utimes(NULL)");
    CHECK(stat(fpath, &st) == 0, "stat after utimes(NULL)");
    CHECK(st.st_mtim.tv_sec != 1710000444L, "utimes(NULL) updated mtime");

    /* utimes invalid tv_usec */
    struct timeval bad_tv1[2] = { { 100, -1 }, { 100, 0 } };
    struct timeval bad_tv2[2] = { { 100, 0 }, { 100, 1000000 } };
    errno = 0;
    CHECK(sys_utimes(fpath, bad_tv1) == -1 && errno == EINVAL, "utimes tv_usec<0 -> EINVAL");
    errno = 0;
    CHECK(sys_utimes(fpath, bad_tv2) == -1 && errno == EINVAL, "utimes tv_usec>=1e6 -> EINVAL");
    errno = 0;
    CHECK(sys_utimes(NULL, tvs) == -1 && errno == EFAULT, "utimes(NULL, tvs) -> EFAULT");

    /* 4. futimesat with dirfd */
    int dfd = open(dirp, O_RDONLY | O_DIRECTORY);
    CHECK(dfd >= 0, "open dirp for futimesat");
    struct timeval ftvs[2] = {
        { .tv_sec = 1720000555L, .tv_usec = 111000L },
        { .tv_sec = 1720000666L, .tv_usec = 222000L },
    };
    CHECK(sys_futimesat(dfd, "file.txt", ftvs) == 0, "futimesat dirfd relpath");
    CHECK(stat(fpath, &st) == 0, "stat after futimesat");
    CHECK(st.st_atim.tv_sec == 1720000555L && st.st_atim.tv_nsec == 111000000L, "futimesat atime");
    CHECK(st.st_mtim.tv_sec == 1720000666L && st.st_mtim.tv_nsec == 222000000L, "futimesat mtime");

    errno = 0;
    CHECK(sys_futimesat(dfd, NULL, ftvs) == -1 && errno == EFAULT, "futimesat(dfd, NULL) -> EFAULT");
    errno = 0;
    CHECK(sys_futimesat(dfd, "file.txt", bad_tv2) == -1 && errno == EINVAL, "futimesat bad tv_usec -> EINVAL");

    /* 5. utimensat UTIME_OMIT + futimens(fd) + AT_SYMLINK_NOFOLLOW */
    struct timespec t_omit[2] = {
        { .tv_sec = 0, .tv_nsec = UTIME_OMIT },
        { .tv_sec = 1730000777L, .tv_nsec = 987654321L },
    };
    CHECK(sys_utimensat(dfd, "file.txt", t_omit, 0) == 0, "utimensat UTIME_OMIT atime");
    CHECK(stat(fpath, &st) == 0, "stat after UTIME_OMIT");
    CHECK(st.st_atim.tv_sec == 1720000555L, "UTIME_OMIT preserved atime");
    CHECK(st.st_mtim.tv_sec == 1730000777L && st.st_mtim.tv_nsec == 987654321L, "utimensat mtime ns exact");

    int rfd = open(fpath, O_RDWR);
    CHECK(rfd >= 0, "open for futimens");
    struct timespec t_fd[2] = {
        { .tv_sec = 1740000888L, .tv_nsec = 42L },
        { .tv_sec = 0, .tv_nsec = UTIME_OMIT },
    };
    CHECK(sys_utimensat(rfd, NULL, t_fd, 0) == 0, "futimens(fd, t_fd)");
    CHECK(fstat(rfd, &st) == 0, "fstat after futimens");
    CHECK(st.st_atim.tv_sec == 1740000888L && st.st_atim.tv_nsec == 42L, "futimens updated atime");
    CHECK(st.st_mtim.tv_sec == 1730000777L, "futimens UTIME_OMIT preserved mtime");
    close(rfd);

    /* Symlink with AT_SYMLINK_NOFOLLOW */
    unlink(lpath);
    CHECK(symlink("file.txt", lpath) == 0, "symlink for utimensat");
    struct timespec t_lnk[2] = {
        { .tv_sec = 1600000001L, .tv_nsec = 100L },
        { .tv_sec = 1600000002L, .tv_nsec = 200L },
    };
    CHECK(sys_utimensat(AT_FDCWD, lpath, t_lnk, AT_SYMLINK_NOFOLLOW) == 0, "utimensat symlink nofollow");
    struct stat lst;
    CHECK(lstat(lpath, &lst) == 0, "lstat symlink");
    CHECK(lst.st_atim.tv_sec == 1600000001L && lst.st_mtim.tv_sec == 1600000002L, "symlink timestamps updated");
    CHECK(stat(fpath, &st) == 0 && st.st_mtim.tv_sec == 1730000777L, "target mtime untouched by nofollow");

    close(dfd);
    return 0;
}

static int test_timestamps(void) {
    if (test_timestamps_tree("/tmp", "vfs") != 0) return 1;
    if (test_timestamps_tree("/mnt", "ext4") != 0) return 1;
    printf("PASS: utime / utimes / futimesat / utimensat (VFS + ext4)\n");
    return 0;
}

static int test_fchmodat2_tree(const char *base_dir, const char *label) {
    char dirp[256], fpath[256], lpath[256];
    snprintf(dirp, sizeof(dirp), "%s/b2_chmod_%s", base_dir, label);
    snprintf(fpath, sizeof(fpath), "%s/target.txt", dirp);
    snprintf(lpath, sizeof(lpath), "%s/link.txt", dirp);
    mkdir(dirp, 0755);

    int fd = open(fpath, O_RDWR | O_CREAT | O_TRUNC, 0644);
    CHECK(fd >= 0, "create target for fchmodat2");
    close(fd);
    unlink(lpath);
    CHECK(symlink("target.txt", lpath) == 0, "symlink for fchmodat2");

    struct stat st;
    CHECK(sys_fchmodat2(AT_FDCWD, fpath, 0640, 0) == 0, "fchmodat2 flags=0");
    CHECK(stat(fpath, &st) == 0 && (st.st_mode & 0777) == 0640, "mode is 0640");

    int dfd = open(dirp, O_RDONLY | O_DIRECTORY);
    CHECK(dfd >= 0, "open dirp for fchmodat2");
    CHECK(sys_fchmodat2(dfd, "target.txt", 0750, AT_SYMLINK_NOFOLLOW) == 0, "fchmodat2 regular file AT_SYMLINK_NOFOLLOW");
    CHECK(stat(fpath, &st) == 0 && (st.st_mode & 0777) == 0750, "mode is 0750");

    /* Symlink with AT_SYMLINK_NOFOLLOW -> EOPNOTSUPP */
    errno = 0;
    CHECK(sys_fchmodat2(dfd, "link.txt", 0777, AT_SYMLINK_NOFOLLOW) == -1 && errno == EOPNOTSUPP,
          "fchmodat2 symlink AT_SYMLINK_NOFOLLOW -> EOPNOTSUPP");
    CHECK(stat(fpath, &st) == 0 && (st.st_mode & 0777) == 0750, "target mode unchanged after EOPNOTSUPP");

    /* Symlink without AT_SYMLINK_NOFOLLOW -> changes target */
    CHECK(sys_fchmodat2(dfd, "link.txt", 0600, 0) == 0, "fchmodat2 follow symlink");
    CHECK(stat(fpath, &st) == 0 && (st.st_mode & 0777) == 0600, "target mode updated via symlink");

    /* Invalid flags */
    errno = 0;
    CHECK(sys_fchmodat2(dfd, "target.txt", 0644, 0x1) == -1 && errno == EINVAL, "bad flag 0x1 -> EINVAL");
    errno = 0;
    CHECK(sys_fchmodat2(dfd, "target.txt", 0644, 0x1000) == -1 && errno == EINVAL, "bad flag 0x1000 -> EINVAL");
    errno = 0;
    CHECK(sys_fchmodat2(dfd, NULL, 0644, 0) == -1 && errno == EFAULT, "NULL path -> EFAULT");
    errno = 0;
    CHECK(sys_fchmodat2(dfd, "missing.txt", 0644, 0) == -1 && errno == ENOENT, "missing path -> ENOENT");

    close(dfd);
    return 0;
}

static int test_fchmodat2(void) {
    if (test_fchmodat2_tree("/tmp", "vfs") != 0) return 1;
    if (test_fchmodat2_tree("/mnt", "ext4") != 0) return 1;
    printf("PASS: fchmodat2 (VFS + ext4)\n");
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (test_epoll_pwait2() != 0) return 1;
    if (test_sync_and_syncfs() != 0) return 1;
    if (test_creat() != 0) return 1;
    if (test_timestamps() != 0) return 1;
    if (test_fchmodat2() != 0) return 1;
    printf("BUNDLE2_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-bundle2-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[Bundle 2] Building kernel.elf (--link-only)...")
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

        c_path = tmpdir / "bundle2_test.c"
        bin_path = tmpdir / "bundle2_test"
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

        print("[Bundle 2] Running 4-core KVM tests via lexkernel-run...")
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

        if "-ENOSYS sysno=162" in run_res.stdout or "-ENOSYS sysno=162" in run_res.stderr:
            print("FAIL: unexpected -ENOSYS sysno=162 in output", file=sys.stderr)
            return 1

        required = [
            "PASS: epoll_pwait2",
            "PASS: sync & syncfs",
            "PASS: creat (VFS + ext4 + multithread)",
            "PASS: utime / utimes / futimesat / utimensat (VFS + ext4)",
            "PASS: fchmodat2 (VFS + ext4)",
            "BUNDLE2_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 2] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
