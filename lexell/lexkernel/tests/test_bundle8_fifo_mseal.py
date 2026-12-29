#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 8:
133 mknod, 259 mknodat (S_IFIFO named FIFOs, S_IFREG, CAP_MKNOD/device-node bounds),
462 mseal (munmap/mprotect/mremap/MAP_FIXED/madvise sealing & fork/2M/leak checks).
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
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef __NR_mknod
#define __NR_mknod 133
#endif
#ifndef __NR_mknodat
#define __NR_mknodat 259
#endif
#ifndef __NR_memfd_create
#define __NR_memfd_create 319
#endif
#ifndef __NR_mseal
#define __NR_mseal 462
#endif
#ifndef __NR_statx
#define __NR_statx 332
#endif

#ifndef AT_FDCWD
#define AT_FDCWD (-100)
#endif

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE8_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

#define CHECK_ERR(call, exp_err, msg) do { \
    errno = 0; \
    long _rc = (long)(call); \
    if (_rc != -1 || errno != (exp_err)) { \
        fprintf(stderr, "BUNDLE8_FAIL [%s:%d]: %s expected rc=-1 errno=%d got rc=%ld errno=%d (%s)\n", \
                __FILE__, __LINE__, (msg), (exp_err), _rc, errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static long read_live_pages(void) {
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

static volatile sig_atomic_t got_sigpipe = 0;
static volatile sig_atomic_t got_sigusr1 = 0;
static void sigpipe_handler(int sig) { (void)sig; got_sigpipe = 1; }
static void sigusr1_handler(int sig) { (void)sig; got_sigusr1 = 1; }

static uint64_t mk_dev(unsigned int maj, unsigned int min) {
    return ((uint64_t)(maj & 0xfffU) << 8) | ((uint64_t)(min & 0xffU)) |
           ((uint64_t)(min & ~0xffU) << 12) | ((uint64_t)(maj & ~0xfffU) << 32);
}

static int test_mknod_modes_umask_and_bounds(void) {
    mode_t old_um = umask(0027);
    const char *dirs[2] = { "/tmp", "/mnt" };
    for (int d = 0; d < 2; d++) {
        char p_reg0[128], p_reg1[128], p_chr[128], p_blk[128], p_sock[128], p_bad[128], p_slash[128];
        snprintf(p_reg0, sizeof(p_reg0), "%s/b8_reg0_%d", dirs[d], d);
        snprintf(p_reg1, sizeof(p_reg1), "%s/b8_reg1_%d", dirs[d], d);
        snprintf(p_chr, sizeof(p_chr), "%s/b8_chr_%d", dirs[d], d);
        snprintf(p_blk, sizeof(p_blk), "%s/b8_blk_%d", dirs[d], d);
        snprintf(p_sock, sizeof(p_sock), "%s/b8_sock_%d", dirs[d], d);
        snprintf(p_bad, sizeof(p_bad), "%s/b8_bad_%d", dirs[d], d);
        snprintf(p_slash, sizeof(p_slash), "%s/b8_reg0_%d/", dirs[d], d);

        unlink(p_reg0); unlink(p_reg1); unlink(p_chr); unlink(p_blk); unlink(p_sock);

        /* mode file type 0 -> S_IFREG, umask 027 -> 0640 */
        CHECK(syscall(__NR_mknod, p_reg0, (long)0666, 0L) == 0, "mknod mode=0 S_IFREG");
        struct stat st;
        CHECK(lstat(p_reg0, &st) == 0, "lstat reg0");
        CHECK(S_ISREG(st.st_mode), "mode=0 created S_IFREG");
        CHECK((st.st_mode & 0777) == 0640, "umask applied to reg0");

        /* Trailing slash -> EEXIST if exists, ENOENT if absent */
        CHECK_ERR(syscall(__NR_mknod, p_slash, (long)(S_IFIFO | 0644), 0L), EEXIST, "trailing slash existing");
        char p_nosuch[128];
        snprintf(p_nosuch, sizeof(p_nosuch), "%s/b8_nosuch_%d/", dirs[d], d);
        CHECK_ERR(syscall(__NR_mknod, p_nosuch, (long)(S_IFIFO | 0644), 0L), ENOENT, "trailing slash absent");

        /* EEXIST on duplicate */
        CHECK_ERR(syscall(__NR_mknodat, (long)AT_FDCWD, p_reg0, (long)(S_IFREG | 0644), 0L), EEXIST, "mknodat EEXIST");

        /* Explicit S_IFREG */
        int dfd = open(dirs[d], O_RDONLY | O_DIRECTORY);
        CHECK(dfd >= 0, "open dirfd");
        char base_reg1[64];
        snprintf(base_reg1, sizeof(base_reg1), "b8_reg1_%d", d);
        CHECK(syscall(__NR_mknodat, (long)dfd, base_reg1, (long)(S_IFREG | 0644), 0L) == 0, "mknodat S_IFREG");
        CHECK(fstatat(dfd, base_reg1, &st, 0) == 0 && S_ISREG(st.st_mode), "fstatat S_IFREG");
        close(dfd);

        /* S_IFDIR / S_IFLNK -> EINVAL */
        CHECK_ERR(syscall(__NR_mknod, p_bad, (long)(S_IFDIR | 0755), 0L), EINVAL, "S_IFDIR EINVAL");
        CHECK_ERR(syscall(__NR_mknod, p_bad, (long)(S_IFLNK | 0777), 0L), EINVAL, "S_IFLNK EINVAL");

        /* S_IFCHR / S_IFBLK as root: metadata succeeds, open returns -ENXIO, execve -> -EACCES */
        uint64_t dev_null_rdev = mk_dev(1, 3);
        uint64_t dev_loop_rdev = mk_dev(7, 2);
        CHECK(syscall(__NR_mknod, p_chr, (long)(S_IFCHR | 0666), (long)dev_null_rdev) == 0, "mknod S_IFCHR");
        CHECK(syscall(__NR_mknod, p_blk, (long)(S_IFBLK | 0660), (long)dev_loop_rdev) == 0, "mknod S_IFBLK");
        CHECK(stat(p_chr, &st) == 0 && S_ISCHR(st.st_mode) && st.st_rdev == dev_null_rdev, "stat S_IFCHR rdev");
        CHECK(stat(p_blk, &st) == 0 && S_ISBLK(st.st_mode) && st.st_rdev == dev_loop_rdev, "stat S_IFBLK rdev");
        CHECK_ERR(open(p_chr, O_RDONLY), ENXIO, "open mknod chr ENXIO");
        CHECK_ERR(open(p_blk, O_RDONLY), ENXIO, "open mknod blk ENXIO");

        /* O_PATH still opens node metadata without device open */
        int opfd = open(p_chr, O_PATH);
        CHECK(opfd >= 0, "open O_PATH on mknod chr");
        close(opfd);

        /* execve on S_IFCHR / S_IFBLK / S_IFREG(empty) */
        char *const argv_n[] = { (char *)p_chr, NULL };
        char *const envp_n[] = { NULL };
        CHECK_ERR(execve(p_chr, argv_n, envp_n), EACCES, "execve S_IFCHR EACCES");

        /* S_IFSOCK created, open -> ENXIO */
        CHECK(syscall(__NR_mknod, p_sock, (long)(S_IFSOCK | 0755), 0L) == 0, "mknod S_IFSOCK");
        CHECK(stat(p_sock, &st) == 0 && S_ISSOCK(st.st_mode), "stat S_IFSOCK");
        CHECK_ERR(open(p_sock, O_RDONLY), ENXIO, "open S_IFSOCK ENXIO");

        /* Unprivileged CAP_MKNOD enforcement in forked child */
        char sub_u[128];
        snprintf(sub_u, sizeof(sub_u), "%s/b8_usub_%d", dirs[d], d);
        rmdir(sub_u);
        CHECK(mkdir(sub_u, 0777) == 0 && chmod(sub_u, 0777) == 0, "mkdir writable subdir");
        pid_t cp = fork();
        CHECK(cp >= 0, "fork unpriv");
        if (cp == 0) {
            if (setgid(1000) != 0 || setuid(1000) != 0) _exit(10);
            char p_uc[160], p_uf[160];
            snprintf(p_uc, sizeof(p_uc), "%s/uchr", sub_u);
            snprintf(p_uf, sizeof(p_uf), "%s/ufifo", sub_u);
            errno = 0;
            if (syscall(__NR_mknod, p_uc, (long)(S_IFCHR | 0666), (long)dev_null_rdev) != -1 || errno != EPERM)
                _exit(11);
            errno = 0;
            if (syscall(__NR_mknodat, (long)AT_FDCWD, p_uc, (long)(S_IFBLK | 0666), (long)dev_loop_rdev) != -1 || errno != EPERM)
                _exit(12);
            if (syscall(__NR_mknod, p_uf, (long)(S_IFIFO | 0644), 0L) != 0)
                _exit(13);
            unlink(p_uf);
            _exit(0);
        }
        int wst = 0;
        CHECK(waitpid(cp, &wst, 0) == cp && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "unpriv child CAP_MKNOD");
        rmdir(sub_u);

        unlink(p_reg0); unlink(p_reg1); unlink(p_chr); unlink(p_blk); unlink(p_sock);
    }
    umask(old_um);
    return 0;
}

static int test_fifo_semantics_one(const char *path) {
    unlink(path);
    CHECK(mkfifo(path, 0644) == 0, "mkfifo");

    struct stat st;
    CHECK(stat(path, &st) == 0 && S_ISFIFO(st.st_mode), "stat S_ISFIFO");

    /* execve on FIFO must fail with EACCES */
    char *const argv_f[] = { (char *)path, NULL };
    char *const envp_f[] = { NULL };
    CHECK_ERR(execve(path, argv_f, envp_f), EACCES, "execve FIFO EACCES");

    /* O_WRONLY | O_NONBLOCK with no reader -> -ENXIO */
    CHECK_ERR(open(path, O_WRONLY | O_NONBLOCK), ENXIO, "O_WRONLY|O_NONBLOCK no reader ENXIO");

    /* O_RDONLY | O_NONBLOCK succeeds immediately; poll shows NO POLLHUP before any writer */
    int rfd = open(path, O_RDONLY | O_NONBLOCK);
    CHECK(rfd >= 0, "open O_RDONLY|O_NONBLOCK");
    struct pollfd pfd = { .fd = rfd, .events = POLLIN, .revents = 0 };
    CHECK(poll(&pfd, 1, 0) == 0 && pfd.revents == 0, "poll before first writer is 0 (no POLLHUP)");
    char tmp[16];
    CHECK_ERR(read(rfd, tmp, sizeof(tmp)), EAGAIN, "nonblock read before writer -> EAGAIN");

    /* Open writer nonblock now succeeds */
    int wfd = open(path, O_WRONLY | O_NONBLOCK);
    CHECK(wfd >= 0, "open O_WRONLY|O_NONBLOCK with reader");
    CHECK(write(wfd, "hello-fifo", 10) == 10, "write FIFO");
    pfd.events = POLLIN; pfd.revents = 0;
    CHECK(poll(&pfd, 1, 100) == 1 && (pfd.revents & POLLIN) != 0, "poll POLLIN");
    memset(tmp, 0, sizeof(tmp));
    CHECK(read(rfd, tmp, sizeof(tmp)) == 10 && memcmp(tmp, "hello-fifo", 10) == 0, "read FIFO");

    /* Close writer -> EOF and POLLHUP */
    close(wfd);
    pfd.events = POLLIN; pfd.revents = 0;
    CHECK(poll(&pfd, 1, 100) == 1 && (pfd.revents & POLLHUP) != 0, "poll POLLHUP after writer close");
    CHECK(read(rfd, tmp, sizeof(tmp)) == 0, "read EOF after writer close");

    /* Re-open second writer clears POLLHUP */
    wfd = open(path, O_WRONLY | O_NONBLOCK);
    CHECK(wfd >= 0, "reopen writer");
    pfd.events = POLLIN; pfd.revents = 0;
    CHECK(poll(&pfd, 1, 0) == 0 && pfd.revents == 0, "POLLHUP cleared by new writer");
    close(rfd);

    /* Writing after reader close -> SIGPIPE + EPIPE */
    got_sigpipe = 0;
    struct sigaction sa = { 0 }, old_sa = { 0 };
    sa.sa_handler = sigpipe_handler;
    sigaction(SIGPIPE, &sa, &old_sa);
    CHECK_ERR(write(wfd, "x", 1), EPIPE, "write closed FIFO EPIPE");
    CHECK(got_sigpipe == 1, "SIGPIPE delivered");
    sigaction(SIGPIPE, &old_sa, NULL);
    close(wfd);

    /* O_RDWR opens without blocking and transfers */
    int rwfd = open(path, O_RDWR);
    CHECK(rwfd >= 0, "open FIFO O_RDWR");
    struct pollfd pwr = { .fd = rwfd, .events = POLLIN | POLLOUT, .revents = 0 };
    CHECK(poll(&pwr, 1, 0) == 1 && (pwr.revents & POLLOUT) != 0 && (pwr.revents & POLLIN) == 0, "O_RDWR poll POLLOUT");
    CHECK(write(rwfd, "rdwr!", 5) == 5, "O_RDWR write");
    pwr.revents = 0;
    CHECK(poll(&pwr, 1, 0) == 1 && (pwr.revents & (POLLIN | POLLOUT)) == (POLLIN | POLLOUT), "O_RDWR poll IN|OUT");
    CHECK(read(rwfd, tmp, 5) == 5 && memcmp(tmp, "rdwr!", 5) == 0, "O_RDWR read");
    close(rwfd);

    /* Blocking open(O_RDONLY) waits for child writer + transfers 16 KiB */
    pid_t pid = fork();
    CHECK(pid >= 0, "fork fifo writer");
    if (pid == 0) {
        usleep(25000);
        int cw = open(path, O_WRONLY);
        if (cw < 0) _exit(20);
        char buf[4096];
        for (int k = 0; k < 4; k++) {
            memset(buf, 'A' + k, sizeof(buf));
            size_t off = 0;
            while (off < sizeof(buf)) {
                ssize_t w = write(cw, buf + off, sizeof(buf) - off);
                if (w <= 0) _exit(21);
                off += (size_t)w;
            }
        }
        close(cw);
        _exit(0);
    }
    int br = open(path, O_RDONLY);
    CHECK(br >= 0, "blocking open O_RDONLY");
    char rbuf[4096];
    for (int k = 0; k < 4; k++) {
        size_t off = 0;
        while (off < sizeof(rbuf)) {
            ssize_t r = read(br, rbuf + off, sizeof(rbuf) - off);
            CHECK(r > 0, "blocking FIFO read");
            off += (size_t)r;
        }
        for (size_t i = 0; i < sizeof(rbuf); i++) {
            CHECK(rbuf[i] == (char)('A' + k), "FIFO byte check");
        }
    }
    CHECK(read(br, rbuf, 16) == 0, "FIFO child EOF");
    close(br);
    int wst = 0;
    CHECK(waitpid(pid, &wst, 0) == pid && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "fifo child exit 0");

    /* Blocking open(O_WRONLY) waits for child reader */
    pid = fork();
    CHECK(pid >= 0, "fork fifo reader");
    if (pid == 0) {
        usleep(25000);
        int cr = open(path, O_RDONLY);
        if (cr < 0) _exit(30);
        char msg[16] = {0};
        ssize_t r = read(cr, msg, sizeof(msg));
        close(cr);
        _exit((r == 7 && memcmp(msg, "ping-b8", 7) == 0) ? 0 : 31);
    }
    int bw = open(path, O_WRONLY);
    CHECK(bw >= 0, "blocking open O_WRONLY");
    CHECK(write(bw, "ping-b8", 7) == 7, "blocking write");
    close(bw);
    CHECK(waitpid(pid, &wst, 0) == pid && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "fifo reader exit 0");

    /* Signal interruption of blocked open(O_RDONLY) -> -EINTR cleanly */
    got_sigusr1 = 0;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sigusr1_handler;
    sigaction(SIGUSR1, &sa, &old_sa);
    pid_t killer = fork();
    CHECK(killer >= 0, "fork killer");
    if (killer == 0) {
        usleep(25000);
        kill(getppid(), SIGUSR1);
        _exit(0);
    }
    errno = 0;
    int irq_fd = open(path, O_RDONLY);
    CHECK(irq_fd == -1 && errno == EINTR && got_sigusr1 == 1, "blocked FIFO open interrupted by SIGUSR1 -> EINTR");
    sigaction(SIGUSR1, &old_sa, NULL);
    CHECK(waitpid(killer, &wst, 0) == killer && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "killer wait");

    unlink(path);
    return 0;
}

static int test_mseal_boundaries_and_fork(void) {
    size_t pgsz = (size_t)getpagesize();

    /* Validation checks */
    void *p = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(p != MAP_FAILED, "mmap 4 pages");
    ((volatile char *)p)[0] = 0x42;
    ((volatile char *)p)[3 * pgsz] = 0x55;

    CHECK_ERR(syscall(__NR_mseal, p, pgsz, 1L), EINVAL, "mseal nonzero flags EINVAL");
    CHECK_ERR(syscall(__NR_mseal, (char *)p + 1, pgsz, 0L), EINVAL, "mseal unaligned EINVAL");
    CHECK(syscall(__NR_mseal, (char *)p + 1, 0L, 0L) == -1 && errno == EINVAL, "mseal unaligned len=0 EINVAL");
    CHECK(syscall(__NR_mseal, p, 0L, 0L) == 0, "mseal len=0 succeeds");
    CHECK_ERR(syscall(__NR_mseal, p, (size_t)-100, 0L), EINVAL, "mseal length wraparound EINVAL");

    /* Hole -> ENOMEM */
    CHECK(munmap((char *)p + 2 * pgsz, pgsz) == 0, "create hole");
    CHECK_ERR(syscall(__NR_mseal, p, 4 * pgsz, 0L), ENOMEM, "mseal over hole -> ENOMEM");
    CHECK(mmap((char *)p + 2 * pgsz, pgsz, PROT_READ | PROT_WRITE,
               MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) != MAP_FAILED, "refill hole");

    /* Seal middle 2 pages */
    CHECK(syscall(__NR_mseal, (char *)p + pgsz, 2 * pgsz, 0L) == 0, "mseal middle 2 pages");

    /* Operations overlapping sealed pages must return -EPERM atomically */
    CHECK_ERR(munmap(p, 4 * pgsz), EPERM, "munmap spanning sealed -> EPERM");
    CHECK(((volatile char *)p)[0] == 0x42 && ((volatile char *)p)[3 * pgsz] == 0x55, "atomic munmap left pages intact");

    CHECK_ERR(mprotect(p, 4 * pgsz, PROT_READ), EPERM, "mprotect spanning sealed -> EPERM");
    CHECK_ERR(mmap(p, 4 * pgsz, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0), EPERM, "MAP_FIXED overwrite -> EPERM");
    CHECK(mremap((char *)p + pgsz, 2 * pgsz, 2 * pgsz, MREMAP_MAYMOVE) == MAP_FAILED && errno == EPERM, "mremap sealed -> EPERM");

    /* madvise(MADV_DONTNEED) on RW sealed succeeds; on RO anon sealed fails EPERM; on memfd RO sealed succeeds */
    CHECK(madvise((char *)p + pgsz, pgsz, MADV_DONTNEED) == 0, "MADV_DONTNEED on sealed RW anon succeeds");

    void *ro = mmap(NULL, 2 * pgsz, PROT_READ, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(ro != MAP_FAILED, "mmap RO anon");
    CHECK(syscall(__NR_mseal, ro, 2 * pgsz, 0L) == 0, "mseal RO anon");
    CHECK_ERR(madvise(ro, 2 * pgsz, MADV_DONTNEED), EPERM, "MADV_DONTNEED sealed RO anon -> EPERM");
    CHECK_ERR(madvise(ro, 2 * pgsz, MADV_FREE), EPERM, "MADV_FREE sealed RO anon -> EPERM");

    int mfd = (int)syscall(__NR_memfd_create, "b8_seal_mfd", 0);
    CHECK(mfd >= 0 && ftruncate(mfd, (off_t)pgsz) == 0, "memfd_create");
    void *fmap = mmap(NULL, pgsz, PROT_READ, MAP_PRIVATE, mfd, 0);
    CHECK(fmap != MAP_FAILED, "mmap RO file-backed");
    CHECK(syscall(__NR_mseal, fmap, pgsz, 0L) == 0, "mseal RO file-backed");
    CHECK(madvise(fmap, pgsz, MADV_DONTNEED) == 0, "MADV_DONTNEED sealed RO file-backed succeeds");
    close(mfd);

    /* Unsealed outer pages still unmappable */
    CHECK(munmap(p, pgsz) == 0, "munmap unsealed head");
    CHECK(munmap((char *)p + 3 * pgsz, pgsz) == 0, "munmap unsealed tail");

    /* 2 MiB huge/demand page mseal + partial split */
    void *h = mmap(NULL, 2 * 1024 * 1024, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(h != MAP_FAILED, "mmap 2M");
    CHECK(syscall(__NR_mseal, (char *)h + pgsz, pgsz, 0L) == 0, "mseal 1 page inside 2M");
    CHECK_ERR(munmap(h, 2 * 1024 * 1024), EPERM, "munmap 2M containing sealed page -> EPERM");
    CHECK_ERR(mprotect(h, 2 * 1024 * 1024, PROT_NONE), EPERM, "mprotect 2M containing sealed page -> EPERM");
    CHECK(munmap(h, pgsz) == 0, "munmap unsealed before 2M split");
    CHECK(munmap((char *)h + 2 * pgsz, 2 * 1024 * 1024 - 2 * pgsz) == 0, "munmap unsealed rest of 2M");

    /* Fork preserves sealing in child */
    pid_t cp = fork();
    CHECK(cp >= 0, "fork mseal");
    if (cp == 0) {
        errno = 0;
        if (munmap((char *)p + pgsz, pgsz) != -1 || errno != EPERM) _exit(40);
        errno = 0;
        if (mprotect(ro, pgsz, PROT_READ | PROT_WRITE) != -1 || errno != EPERM) _exit(41);
        _exit(0);
    }
    int wst = 0;
    CHECK(waitpid(cp, &wst, 0) == cp && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "fork preserves seal");
    return 0;
}

struct thread_arg {
    int id;
    int ok;
    char fifo_path[128];
};

static void *mt_worker(void *argp) {
    struct thread_arg *a = (struct thread_arg *)argp;
    size_t pgsz = (size_t)getpagesize();
    for (int iter = 0; iter < 5; iter++) {
        void *m = mmap(NULL, pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (m == MAP_FAILED) return NULL;
        *(volatile char *)m = (char)a->id;
        if (syscall(__NR_mseal, m, pgsz, 0L) != 0) return NULL;
        if (mprotect(m, pgsz, PROT_READ) != -1 || errno != EPERM) return NULL;
    }
    char path[160];
    snprintf(path, sizeof(path), "%s_%d", a->fifo_path, a->id);
    unlink(path);
    if (syscall(__NR_mknodat, (long)AT_FDCWD, path, (long)(S_IFIFO | 0644), 0L) != 0) return NULL;
    int fd = open(path, O_RDWR);
    if (fd < 0) return NULL;
    char b = (char)('0' + a->id), got = 0;
    if (write(fd, &b, 1) != 1 || read(fd, &got, 1) != 1 || got != b) {
        close(fd);
        unlink(path);
        return NULL;
    }
    close(fd);
    unlink(path);
    a->ok = 1;
    return NULL;
}

static int test_clone_thread_concurrency(void) {
    pthread_t th[4];
    struct thread_arg args[4];
    memset(args, 0, sizeof(args));
    for (int i = 0; i < 4; i++) {
        args[i].id = i;
        snprintf(args[i].fifo_path, sizeof(args[i].fifo_path), "%s/b8_mt_fifo", (i % 2 == 0) ? "/mnt" : "/tmp");
        CHECK(pthread_create(&th[i], NULL, mt_worker, &args[i]) == 0, "pthread_create");
    }
    for (int i = 0; i < 4; i++) {
        CHECK(pthread_join(th[i], NULL) == 0 && args[i].ok == 1, "pthread_join mt_worker");
    }
    return 0;
}

static int test_zero_frame_leak(void) {
    /* Warm up + check live_pages stability across FIFO create/open/close/unlink + child fork/munmap */
    size_t pgsz = (size_t)getpagesize();
    long before = -1;
    for (int round = 0; round < 9; round++) {
        if (round == 1) before = read_live_pages();
        pid_t cp = fork();
        CHECK(cp >= 0, "fork leak child");
        if (cp == 0) {
            const char *fp = "/mnt/b8_leak_fifo";
            unlink(fp);
            if (mkfifo(fp, 0644) != 0) _exit(1);
            int fd = open(fp, O_RDWR);
            if (fd < 0) _exit(2);
            if (write(fd, "leaktest", 8) != 8) _exit(3);
            close(fd);
            unlink(fp);

            const char *vfp = "/tmp/b8_leak_vfs_fifo";
            unlink(vfp);
            if (mkfifo(vfp, 0644) != 0) _exit(4);
            int vfd = open(vfp, O_RDWR);
            if (vfd < 0) _exit(5);
            close(vfd);
            unlink(vfp);

            void *s = mmap(NULL, 4 * pgsz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (s == MAP_FAILED) _exit(6);
            ((volatile char *)s)[0] = 1;
            ((volatile char *)s)[3 * pgsz] = 2;
            if (syscall(__NR_mseal, s, 4 * pgsz, 0L) != 0) _exit(7);
            _exit(0);
        }
        int wst = 0;
        CHECK(waitpid(cp, &wst, 0) == cp && WIFEXITED(wst) && WEXITSTATUS(wst) == 0, "leak child exit 0");
    }
    long after = read_live_pages();
    CHECK(before > 0 && after <= before, "zero live_pages leak");
    printf("PASS: zero live_pages leak (before=%ld after=%ld)\n", before, after);
    return 0;
}

int main(void) {
    /* Wait briefly for /mnt to finish mounting */
    for (int i = 0; i < 100; i++) {
        struct stat st;
        if (stat("/mnt", &st) == 0) break;
        usleep(10000);
    }

    if (test_mknod_modes_umask_and_bounds() != 0) return 1;
    printf("PASS: mknod/mknodat mode=0/S_IFREG/S_IFCHR/S_IFBLK/S_IFSOCK, umask, CAP_MKNOD, ENXIO\n");

    if (test_fifo_semantics_one("/tmp/b8_vfs_fifo") != 0) return 1;
    if (test_fifo_semantics_one("/mnt/b8_ext4_fifo") != 0) return 1;
    printf("PASS: named FIFO VFS + ext4 blocking/nonblock/O_RDWR/poll/POLLHUP/EPIPE/SIGPIPE/EINTR\n");

    if (test_mseal_boundaries_and_fork() != 0) return 1;
    printf("PASS: mseal validation, munmap/mprotect/mremap/MAP_FIXED/madvise, 2M split, fork\n");

    if (test_clone_thread_concurrency() != 0) return 1;
    printf("PASS: 4-core CLONE_THREAD concurrent mknodat/FIFO/mseal\n");

    if (test_zero_frame_leak() != 0) return 1;

    printf("BUNDLE8_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel-bundle8-") as tmp:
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

        c_path = tmpdir / "bundle8_test.c"
        bin_path = tmpdir / "bundle8_test"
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

        print("[Bundle 8] Running 4-core KVM tests via lexkernel-run...")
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

        for bad in ("-ENOSYS sysno=133", "-ENOSYS sysno=259", "-ENOSYS sysno=462"):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: mknod/mknodat mode=0/S_IFREG/S_IFCHR/S_IFBLK/S_IFSOCK, umask, CAP_MKNOD, ENXIO",
            "PASS: named FIFO VFS + ext4 blocking/nonblock/O_RDWR/poll/POLLHUP/EPIPE/SIGPIPE/EINTR",
            "PASS: mseal validation, munmap/mprotect/mremap/MAP_FIXED/madvise, 2M split, fork",
            "PASS: 4-core CLONE_THREAD concurrent mknodat/FIFO/mseal",
            "PASS: zero live_pages leak",
            "BUNDLE8_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 8] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
