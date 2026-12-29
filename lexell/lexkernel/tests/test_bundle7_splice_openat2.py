#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 7:
275 splice, 276 tee, 278 vmsplice, 437 openat2.
Covers VFS (/tmp), ext4 (/mnt), memfd, AF_UNIX sockets, pipes (blocking/nonblocking/SIGPIPE),
RESOLVE_* flags, extensible ABI, cross-core pthreads (CLONE_THREAD), and zero frame leaks.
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
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef __NR_splice
#define __NR_splice 275
#endif
#ifndef __NR_tee
#define __NR_tee 276
#endif
#ifndef __NR_vmsplice
#define __NR_vmsplice 278
#endif
#ifndef __NR_memfd_create
#define __NR_memfd_create 319
#endif
#ifndef __NR_openat2
#define __NR_openat2 437
#endif

#ifndef O_PATH
#define O_PATH 0x200000
#endif
#ifndef O_EMPTYPATH
#define O_EMPTYPATH (1 << 26)
#endif
#ifndef OPENAT2_REGULAR
#define OPENAT2_REGULAR (1ULL << 32)
#endif
#ifndef EFTYPE
#define EFTYPE 134
#endif

#ifndef RESOLVE_NO_XDEV
#define RESOLVE_NO_XDEV       0x01
#define RESOLVE_NO_MAGICLINKS 0x02
#define RESOLVE_NO_SYMLINKS   0x04
#define RESOLVE_BENEATH       0x08
#define RESOLVE_IN_ROOT       0x10
#define RESOLVE_CACHED        0x20
#endif

#ifndef SPLICE_F_MOVE
#define SPLICE_F_MOVE     1
#define SPLICE_F_NONBLOCK 2
#define SPLICE_F_MORE     4
#define SPLICE_F_GIFT     8
#endif

struct k_open_how {
    uint64_t flags;
    uint64_t mode;
    uint64_t resolve;
};

struct k_open_how_ext {
    struct k_open_how h;
    uint64_t extra[4];
};

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE7_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

#define CHILD_CHECK(cond, code) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE7_CHILD_FAIL [%s:%d]: code=%d (errno=%d: %s)\n", \
                __FILE__, __LINE__, (code), errno, strerror(errno)); \
        _exit(code); \
    } \
} while (0)

static long k_openat2(int dirfd, const char *path, const void *how, size_t size) {
    return syscall(__NR_openat2, dirfd, path, how, size);
}

static long k_splice(int fd_in, off_t *off_in, int fd_out, off_t *off_out, size_t len, unsigned int flags) {
    return syscall(__NR_splice, fd_in, off_in, fd_out, off_out, len, (unsigned long)flags);
}

static long k_tee(int fd_in, int fd_out, size_t len, unsigned int flags) {
    return syscall(__NR_tee, fd_in, fd_out, len, (unsigned long)flags);
}

static long k_vmsplice(int fd, const struct iovec *iov, unsigned long nr_segs, unsigned int flags) {
    return syscall(__NR_vmsplice, fd, iov, nr_segs, (unsigned long)flags);
}

static volatile sig_atomic_t g_sigpipe_count = 0;
static void on_sigpipe(int sig) {
    (void)sig;
    g_sigpipe_count++;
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

static int write_all(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n <= 0) return -1;
        off += (size_t)n;
    }
    return 0;
}

static int read_all(int fd, uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = read(fd, buf + off, len - off);
        if (n <= 0) return -1;
        off += (size_t)n;
    }
    return 0;
}

static void fill_pattern(uint8_t *buf, size_t len, uint8_t seed) {
    for (size_t i = 0; i < len; i++) {
        buf[i] = (uint8_t)((i * 131U + seed) & 0xffU);
    }
}

/* 1. openat2 extensible ABI + flags + OPENAT2_REGULAR + O_PATH + O_EMPTYPATH */
static int test_openat2_abi_and_flags(void) {
    struct k_open_how_ext ext;
    memset(&ext, 0, sizeof(ext));
    ext.h.flags = O_RDONLY | O_CLOEXEC;

    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &ext, 23) == -1 && errno == EINVAL, "usize < 24 EINVAL");
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &ext, 4097) == -1 && errno == E2BIG, "usize > 4096 E2BIG");
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", NULL, 24) == -1 && errno == EFAULT, "NULL how EFAULT");
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, NULL, &ext, 24) == -1 && errno == EFAULT, "NULL path EFAULT");

    /* Zeroed extended struct must succeed */
    int fd = (int)k_openat2(AT_FDCWD, "/tmp", &ext, sizeof(ext));
    CHECK(fd >= 0, "zeroed extended struct succeeds");
    close(fd);

    /* Non-zero trailing byte -> E2BIG */
    ext.extra[2] = 1;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &ext, sizeof(ext)) == -1 && errno == E2BIG, "nonzero trailing bytes E2BIG");
    ext.extra[2] = 0;

    /* Invalid resolve combinations & unknown flags/modes */
    struct k_open_how h = { .flags = O_RDONLY, .mode = 0, .resolve = RESOLVE_BENEATH | RESOLVE_IN_ROOT };
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EINVAL, "BENEATH|IN_ROOT EINVAL");

    h.resolve = 0x40;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EINVAL, "unknown resolve EINVAL");

    h.resolve = 0;
    h.mode = 0644;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EINVAL, "mode without O_CREAT EINVAL");

    h.flags = O_CREAT | O_RDWR;
    h.mode = 010000;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp/b7_badmode", &h, sizeof(h)) == -1 && errno == EINVAL, "mode > 07777 EINVAL");

    h.flags = O_PATH | O_RDWR;
    h.mode = 0;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EINVAL, "O_PATH|O_RDWR EINVAL");

    /* OPENAT2_REGULAR */
    h.flags = OPENAT2_REGULAR | O_RDONLY;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EFTYPE, "OPENAT2_REGULAR on dir EFTYPE");
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/dev/null", &h, sizeof(h)) == -1 && errno == EFTYPE, "OPENAT2_REGULAR on /dev/null EFTYPE");
    h.flags = OPENAT2_REGULAR | O_DIRECTORY;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/tmp", &h, sizeof(h)) == -1 && errno == EINVAL, "OPENAT2_REGULAR|O_DIRECTORY EINVAL");

    /* Create on VFS and ext4 via openat2 + O_PATH + O_EMPTYPATH reopen + F_GETFL */
    const char *bases[] = { "/tmp/b7_reg.txt", "/mnt/b7_reg.txt" };
    for (int i = 0; i < 2; i++) {
        unlink(bases[i]);
        h.flags = O_CREAT | O_RDWR | O_CLOEXEC | OPENAT2_REGULAR;
        h.mode = 0640;
        h.resolve = RESOLVE_CACHED;
        int f = (int)k_openat2(AT_FDCWD, bases[i], &h, sizeof(h));
        CHECK(f >= 0, "openat2 create OPENAT2_REGULAR");
        CHECK(write(f, "hello7", 6) == 6, "write regular");
        close(f);

        h.flags = O_PATH | O_CLOEXEC;
        h.mode = 0;
        h.resolve = 0;
        int op = (int)k_openat2(AT_FDCWD, bases[i], &h, sizeof(h));
        CHECK(op >= 0, "openat2 O_PATH");
        int fl = fcntl(op, F_GETFL);
        CHECK((fl & O_PATH) != 0, "F_GETFL includes O_PATH");
        char rb[8];
        errno = 0;
        CHECK(read(op, rb, sizeof(rb)) == -1 && errno == EBADF, "read on O_PATH EBADF");

        h.flags = O_RDONLY | O_EMPTYPATH;
        h.resolve = RESOLVE_BENEATH | RESOLVE_NO_XDEV;
        int ro = (int)k_openat2(op, "", &h, sizeof(h));
        CHECK(ro >= 0, "O_EMPTYPATH reopen");
        memset(rb, 0, sizeof(rb));
        CHECK(read(ro, rb, 6) == 6 && memcmp(rb, "hello7", 6) == 0, "read reopened");
        close(ro);
        close(op);
        unlink(bases[i]);
    }
    return 0;
}

/* 2. openat2 RESOLVE_* across VFS (/tmp), ext4 (/mnt), symlinks, and /proc/self/fd */
static int test_openat2_resolve_tree(const char *root_path) {
    char cmd_path[256];
    CHECK(mkdir(root_path, 0755) == 0, "mkdir resolve root");
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub", root_path);
    CHECK(mkdir(cmd_path, 0755) == 0, "mkdir sub");
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/inner", root_path);
    CHECK(mkdir(cmd_path, 0755) == 0, "mkdir sub/inner");

    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/inner/data.txt", root_path);
    int df = open(cmd_path, O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(df >= 0, "create data.txt");
    CHECK(write(df, "inside", 6) == 6, "write data.txt");
    close(df);

    snprintf(cmd_path, sizeof(cmd_path), "%s/outside.txt", root_path);
    int of = open(cmd_path, O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(of >= 0, "create outside.txt");
    CHECK(write(of, "outside", 7) == 7, "write outside.txt");
    close(of);

    /* Symlinks inside sub/ */
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/rel_in", root_path);
    CHECK(symlink("inner/data.txt", cmd_path) == 0, "symlink rel_in");
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/rel_esc", root_path);
    CHECK(symlink("../outside.txt", cmd_path) == 0, "symlink rel_esc");
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/abs_etc", root_path);
    CHECK(symlink("/inner/data.txt", cmd_path) == 0, "symlink abs_etc");
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/abs_root", root_path);
    CHECK(symlink(root_path, cmd_path) == 0, "symlink abs_root");

    snprintf(cmd_path, sizeof(cmd_path), "%s/sub", root_path);
    int sub_fd = open(cmd_path, O_PATH | O_DIRECTORY);
    CHECK(sub_fd >= 0, "open sub_fd");

    struct k_open_how h = { .flags = O_RDONLY, .mode = 0, .resolve = RESOLVE_BENEATH };
    /* RESOLVE_BENEATH allow relative in-tree */
    int fd = (int)k_openat2(sub_fd, "inner/../inner/data.txt", &h, sizeof(h));
    CHECK(fd >= 0, "BENEATH normal relative");
    close(fd);
    fd = (int)k_openat2(sub_fd, "rel_in", &h, sizeof(h));
    CHECK(fd >= 0, "BENEATH relative symlink inside");
    close(fd);

    /* RESOLVE_BENEATH reject escapes */
    errno = 0;
    CHECK(k_openat2(sub_fd, "../outside.txt", &h, sizeof(h)) == -1 && errno == EXDEV, "BENEATH .. escape EXDEV");
    errno = 0;
    CHECK(k_openat2(sub_fd, "/tmp", &h, sizeof(h)) == -1 && errno == EXDEV, "BENEATH abs path EXDEV");
    errno = 0;
    CHECK(k_openat2(sub_fd, "rel_esc", &h, sizeof(h)) == -1 && errno == EXDEV, "BENEATH symlink .. escape EXDEV");
    errno = 0;
    CHECK(k_openat2(sub_fd, "abs_root", &h, sizeof(h)) == -1 && errno == EXDEV, "BENEATH abs symlink EXDEV");

    /* RESOLVE_IN_ROOT clamps absolute and .. */
    h.resolve = RESOLVE_IN_ROOT;
    fd = (int)k_openat2(sub_fd, "/inner/data.txt", &h, sizeof(h));
    CHECK(fd >= 0, "IN_ROOT /inner/data.txt");
    char buf[16] = {0};
    CHECK(read(fd, buf, 6) == 6 && memcmp(buf, "inside", 6) == 0, "IN_ROOT content");
    close(fd);

    fd = (int)k_openat2(sub_fd, "../../../../inner/data.txt", &h, sizeof(h));
    CHECK(fd >= 0, "IN_ROOT clamped ..");
    close(fd);

    fd = (int)k_openat2(sub_fd, "abs_etc", &h, sizeof(h));
    CHECK(fd >= 0, "IN_ROOT abs symlink inside dirfd");
    close(fd);

    /* RESOLVE_NO_SYMLINKS */
    h.resolve = RESOLVE_NO_SYMLINKS;
    fd = (int)k_openat2(sub_fd, "inner/data.txt", &h, sizeof(h));
    CHECK(fd >= 0, "NO_SYMLINKS normal");
    close(fd);
    errno = 0;
    CHECK(k_openat2(sub_fd, "rel_in", &h, sizeof(h)) == -1 && errno == ELOOP, "NO_SYMLINKS symlink ELOOP");

    h.flags = O_PATH | O_NOFOLLOW;
    fd = (int)k_openat2(sub_fd, "rel_in", &h, sizeof(h));
    CHECK(fd >= 0, "NO_SYMLINKS trailing O_NOFOLLOW ok");
    close(fd);

    /* RESOLVE_NO_MAGICLINKS & /proc/self/fd/<n> */
    char procfd[64];
    snprintf(procfd, sizeof(procfd), "/proc/self/fd/%d/inner/data.txt", sub_fd);
    h.flags = O_RDONLY;
    h.resolve = 0;
    fd = (int)k_openat2(AT_FDCWD, procfd, &h, sizeof(h));
    CHECK(fd >= 0, "open via /proc/self/fd/<sub_fd>/inner/data.txt");
    close(fd);

    h.resolve = RESOLVE_NO_MAGICLINKS;
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, procfd, &h, sizeof(h)) == -1 && errno == ELOOP, "NO_MAGICLINKS blocks /proc/self/fd ELOOP");
    errno = 0;
    CHECK(k_openat2(AT_FDCWD, "/proc/self/exe", &h, sizeof(h)) == -1 && errno == ELOOP, "NO_MAGICLINKS blocks /proc/self/exe ELOOP");

    /* Cleanup */
    close(sub_fd);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/rel_in", root_path); unlink(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/rel_esc", root_path); unlink(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/abs_etc", root_path); unlink(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/abs_root", root_path); unlink(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/inner/data.txt", root_path); unlink(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub/inner", root_path); rmdir(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/sub", root_path); rmdir(cmd_path);
    snprintf(cmd_path, sizeof(cmd_path), "%s/outside.txt", root_path); unlink(cmd_path);
    rmdir(root_path);
    return 0;
}

static int test_openat2_no_xdev(void) {
    /* Verify /mnt <-> / crossing blocked by RESOLVE_NO_XDEV */
    int tf = open("/mnt/b7_xdev_file", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(tf >= 0, "create /mnt/b7_xdev_file");
    close(tf);

    CHECK(symlink("/mnt/b7_xdev_file", "/tmp/b7_xdev_sym") == 0, "symlink /tmp/b7_xdev_sym -> /mnt/b7_xdev_file");
    int rootfd = open("/", O_PATH | O_DIRECTORY);
    int mntfd = open("/mnt", O_PATH | O_DIRECTORY);
    int tmpfd = open("/tmp", O_PATH | O_DIRECTORY);
    CHECK(rootfd >= 0 && mntfd >= 0 && tmpfd >= 0, "open dirfds");

    struct k_open_how h = { .flags = O_RDONLY, .mode = 0, .resolve = RESOLVE_NO_XDEV };
    int okf = (int)k_openat2(mntfd, "b7_xdev_file", &h, sizeof(h));
    CHECK(okf >= 0, "NO_XDEV within /mnt ok");
    close(okf);

    errno = 0;
    CHECK(k_openat2(rootfd, "mnt/b7_xdev_file", &h, sizeof(h)) == -1 && errno == EXDEV, "NO_XDEV / -> /mnt EXDEV");
    errno = 0;
    CHECK(k_openat2(mntfd, "../tmp", &h, sizeof(h)) == -1 && errno == EXDEV, "NO_XDEV /mnt/.. -> / EXDEV");
    errno = 0;
    CHECK(k_openat2(tmpfd, "b7_xdev_sym", &h, sizeof(h)) == -1 && errno == EXDEV, "NO_XDEV symlink /tmp -> /mnt EXDEV");

    close(rootfd);
    close(mntfd);
    close(tmpfd);
    unlink("/tmp/b7_xdev_sym");
    unlink("/mnt/b7_xdev_file");
    return 0;
}

/* 3. splice / tee / vmsplice tests */
static int test_splice_tee_vmsplice_validation(void) {
    int p1[2], p2[2];
    CHECK(pipe(p1) == 0 && pipe(p2) == 0, "pipe");
    int vf = open("/tmp/b7_val", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK(vf >= 0, "open /tmp/b7_val");

    /* Neither pipe */
    errno = 0;
    CHECK(k_splice(vf, NULL, vf, NULL, 16, 0) == -1 && errno == EINVAL, "splice file->file EINVAL");
    /* Invalid flags */
    errno = 0;
    CHECK(k_splice(vf, NULL, p1[1], NULL, 16, 0x100) == -1 && errno == EINVAL, "splice bad flags EINVAL");
    /* ESPIPE on pipe offsets */
    off_t off = 0;
    errno = 0;
    CHECK(k_splice(p1[0], &off, p2[1], NULL, 16, 0) == -1 && errno == ESPIPE, "splice off_in on pipe ESPIPE");
    errno = 0;
    CHECK(k_splice(vf, NULL, p1[1], &off, 16, 0) == -1 && errno == ESPIPE, "splice off_out on pipe ESPIPE");
    /* Same pipe */
    errno = 0;
    CHECK(k_splice(p1[0], NULL, p1[1], NULL, 16, 0) == -1 && errno == EINVAL, "splice same pipe EINVAL");
    errno = 0;
    CHECK(k_tee(p1[0], p1[1], 16, 0) == -1 && errno == EINVAL, "tee same pipe EINVAL");
    /* Non-pipe tee / vmsplice */
    errno = 0;
    CHECK(k_tee(vf, p1[1], 16, 0) == -1 && errno == EINVAL, "tee non-pipe EINVAL");
    struct iovec iov = { .iov_base = (void *)"x", .iov_len = 1 };
    errno = 0;
    CHECK(k_vmsplice(vf, &iov, 1, 0) == -1 && errno == EBADF, "vmsplice non-pipe EBADF");
    errno = 0;
    CHECK(k_vmsplice(p1[1], &iov, 1025, 0) == -1 && errno == EINVAL, "vmsplice nr_segs > 1024 EINVAL");

    /* O_APPEND out -> EINVAL */
    int af = open("/tmp/b7_app", O_CREAT | O_WRONLY | O_APPEND, 0644);
    CHECK(af >= 0, "open O_APPEND");
    CHECK(write(p1[1], "abc", 3) == 3, "prime pipe");
    errno = 0;
    CHECK(k_splice(p1[0], NULL, af, NULL, 3, 0) == -1 && errno == EINVAL, "splice to O_APPEND file EINVAL");
    char drain[8];
    CHECK(read(p1[0], drain, 3) == 3, "drain");
    close(af);
    unlink("/tmp/b7_app");

    /* EAGAIN with SPLICE_F_NONBLOCK */
    errno = 0;
    CHECK(k_splice(p1[0], NULL, p2[1], NULL, 8, SPLICE_F_NONBLOCK) == -1 && errno == EAGAIN, "splice empty pipe EAGAIN");
    errno = 0;
    CHECK(k_tee(p1[0], p2[1], 8, SPLICE_F_NONBLOCK) == -1 && errno == EAGAIN, "tee empty pipe EAGAIN");
    errno = 0;
    CHECK(k_vmsplice(p1[0], &iov, 1, SPLICE_F_NONBLOCK) == -1 && errno == EAGAIN, "vmsplice empty pipe EAGAIN");

    /* EPIPE + SIGPIPE */
    struct sigaction sa = {0}, oldsa = {0};
    sa.sa_handler = on_sigpipe;
    CHECK(sigaction(SIGPIPE, &sa, &oldsa) == 0, "sigaction SIGPIPE");
    close(p2[0]);
    g_sigpipe_count = 0;
    CHECK(write(p1[1], "hi", 2) == 2, "write p1");
    errno = 0;
    CHECK(k_tee(p1[0], p2[1], 2, 0) == -1 && errno == EPIPE && g_sigpipe_count == 1, "tee closed read EPIPE+SIGPIPE");
    g_sigpipe_count = 0;
    errno = 0;
    CHECK(k_vmsplice(p2[1], &iov, 1, 0) == -1 && errno == EPIPE && g_sigpipe_count == 1, "vmsplice closed read EPIPE+SIGPIPE");
    g_sigpipe_count = 0;
    errno = 0;
    CHECK(k_splice(p1[0], NULL, p2[1], NULL, 2, 0) == -1 && errno == EPIPE && g_sigpipe_count == 1, "splice closed read EPIPE+SIGPIPE");
    sigaction(SIGPIPE, &oldsa, NULL);

    close(p1[0]); close(p1[1]); close(p2[1]);
    close(vf);
    unlink("/tmp/b7_val");
    return 0;
}

static int test_splice_multipage_crossfs_and_socket(void) {
    const size_t N = 20000; /* > 4096 and > 3584 COPY_BUF_CAP */
    uint8_t *src = malloc(N);
    uint8_t *dst = malloc(N);
    CHECK(src && dst, "malloc");
    fill_pattern(src, N, 17);

    int fv = open("/tmp/b7_src.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    int fm = open("/mnt/b7_ext4.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    int mm = (int)syscall(__NR_memfd_create, "b7_mem", 0);
    CHECK(fv >= 0 && fm >= 0 && mm >= 0, "open files");
    CHECK(write_all(fv, src, N) == 0, "write vfs");

    /* VFS (/tmp) -> pipe -> ext4 (/mnt) via off_in & off_out */
    int p[2];
    CHECK(pipe(p) == 0, "pipe");
    off_t off_in = 100, off_out = 50;
    size_t todo = N - 100;
    size_t done = 0;
    while (done < todo) {
        long s1 = k_splice(fv, &off_in, p[1], NULL, todo - done, 0);
        CHECK(s1 > 0, "splice vfs->pipe");
        long s2 = k_splice(p[0], NULL, fm, &off_out, (size_t)s1, 0);
        CHECK(s2 == s1, "splice pipe->ext4");
        done += (size_t)s2;
    }
    CHECK(off_in == (off_t)N && off_out == (off_t)(50 + todo), "offsets updated");
    CHECK(lseek(fv, 0, SEEK_CUR) == (off_t)N, "fv implicit cur unchanged since write was before");
    CHECK(pread(fm, dst, todo, 50) == (ssize_t)todo && memcmp(dst, src + 100, todo) == 0, "vfs->pipe->ext4 match");

    /* ext4 (/mnt) -> pipe -> memfd (using implicit file offsets) */
    CHECK(lseek(fm, 50, SEEK_SET) == 50, "lseek fm");
    done = 0;
    while (done < todo) {
        long s1 = k_splice(fm, NULL, p[1], NULL, todo - done, 0);
        CHECK(s1 > 0, "splice ext4->pipe");
        long s2 = k_splice(p[0], NULL, mm, NULL, (size_t)s1, 0);
        CHECK(s2 == s1, "splice pipe->memfd");
        done += (size_t)s2;
    }
    memset(dst, 0, N);
    CHECK(pread(mm, dst, todo, 0) == (ssize_t)todo && memcmp(dst, src + 100, todo) == 0, "ext4->pipe->memfd match");

    /* socket <-> pipe */
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0, "socketpair");
    CHECK(write(sv[0], "sockmsg", 7) == 7, "write sock");
    CHECK(k_splice(sv[1], NULL, p[1], NULL, 7, 0) == 7, "splice sock->pipe");
    int p2[2];
    CHECK(pipe(p2) == 0, "pipe2");
    CHECK(k_splice(p[0], NULL, p2[1], NULL, 7, 0) == 7, "splice pipe->pipe");
    CHECK(k_splice(p2[0], NULL, sv[1], NULL, 7, 0) == 7, "splice pipe->sock");
    char sbuf[16] = {0};
    CHECK(read(sv[0], sbuf, 7) == 7 && memcmp(sbuf, "sockmsg", 7) == 0, "socket roundtrip");

    close(sv[0]); close(sv[1]);
    close(p[0]); close(p[1]);
    close(p2[0]); close(p2[1]);
    close(fv); close(fm); close(mm);
    unlink("/tmp/b7_src.bin");
    unlink("/mnt/b7_ext4.bin");
    free(src); free(dst);
    return 0;
}

static int test_tee_and_vmsplice_blocking(void) {
    /* 1. Non-destructive tee */
    int p1[2], p2[2];
    CHECK(pipe(p1) == 0 && pipe(p2) == 0, "pipes");
    CHECK(write(p1[1], "TEEDATA!", 8) == 8, "write p1");
    CHECK(k_tee(p1[0], p2[1], 8, 0) == 8, "tee 8B");
    char b1[16] = {0}, b2[16] = {0};
    CHECK(read(p1[0], b1, 8) == 8 && memcmp(b1, "TEEDATA!", 8) == 0, "p1 intact after tee");
    CHECK(read(p2[0], b2, 8) == 8 && memcmp(b2, "TEEDATA!", 8) == 0, "p2 got tee bytes");

    /* 2. vmsplice scatter-gather write + read (> 1 page) */
    uint8_t seg1[3000], seg2[5000], out1[4000], out2[4000];
    fill_pattern(seg1, sizeof(seg1), 33);
    fill_pattern(seg2, sizeof(seg2), 77);
    struct iovec wiov[2] = { { seg1, sizeof(seg1) }, { seg2, sizeof(seg2) } };
    struct iovec riov[2] = { { out1, sizeof(out1) }, { out2, sizeof(out2) } };
    size_t wdone = 0;
    /* Note: pipe capacity is 65536 or 4096; drain incrementally or single pass if fits */
    long vw = k_vmsplice(p1[1], wiov, 2, 0);
    CHECK(vw == 8000, "vmsplice 8000B write");
    long vr = k_vmsplice(p1[0], riov, 2, 0);
    CHECK(vr == 8000, "vmsplice 8000B read");
    (void)wdone;
    CHECK(memcmp(out1, seg1, 3000) == 0 && memcmp(out1 + 3000, seg2, 1000) == 0 &&
          memcmp(out2, seg2 + 1000, 4000) == 0, "vmsplice scatter/gather exact match");

    /* 3. Blocking splice across fork */
    pid_t pid = fork();
    CHECK(pid >= 0, "fork");
    if (pid == 0) {
        close(p1[0]);
        usleep(20000);
        CHILD_CHECK(write(p1[1], "WAKEY!", 6) == 6, 71);
        close(p1[1]);
        _exit(0);
    }
    close(p1[1]);
    long sr = k_splice(p1[0], NULL, p2[1], NULL, 6, 0);
    CHECK(sr == 6, "blocking splice woke and copied 6B");
    char wb[8] = {0};
    CHECK(read(p2[0], wb, 6) == 6 && memcmp(wb, "WAKEY!", 6) == 0, "blocking splice data");
    CHECK(k_splice(p1[0], NULL, p2[1], NULL, 6, 0) == 0, "EOF splice returns 0");
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "waitpid blocking child");

    close(p1[0]); close(p2[0]); close(p2[1]);
    return 0;
}

/* 4. Cross-core CLONE_THREAD (pthreads) */
struct thr_arg {
    int id;
    int ok;
    int err;
};

static void *pthread_worker(void *arg) {
    struct thr_arg *ta = (struct thr_arg *)arg;
    char path[64];
    snprintf(path, sizeof(path), "/mnt/b7_thr_%d.txt", ta->id);
    struct k_open_how h = { .flags = O_CREAT | O_RDWR | O_TRUNC | OPENAT2_REGULAR, .mode = 0644, .resolve = 0 };
    int fd = (int)k_openat2(AT_FDCWD, path, &h, sizeof(h));
    if (fd < 0) { ta->ok = -1; ta->err = errno; return NULL; }
    char payload[512];
    memset(payload, 'A' + ta->id, sizeof(payload));
    if (write(fd, payload, sizeof(payload)) != (ssize_t)sizeof(payload)) { ta->ok = -2; ta->err = errno; close(fd); return NULL; }

    int p1[2], p2[2];
    if (pipe(p1) != 0 || pipe(p2) != 0) { ta->ok = -3; ta->err = errno; close(fd); return NULL; }
    off_t off = 0;
    long r1 = k_splice(fd, &off, p1[1], NULL, sizeof(payload), 0);
    if (r1 != (long)sizeof(payload)) { ta->ok = -4; ta->err = (int)r1 < 0 ? errno : (int)r1; return NULL; }
    long r2 = k_tee(p1[0], p2[1], sizeof(payload), 0);
    if (r2 != (long)sizeof(payload)) { ta->ok = -5; ta->err = (int)r2 < 0 ? errno : (int)r2; return NULL; }

    char got[512] = {0};
    struct iovec riov = { got, sizeof(got) };
    long r3 = k_vmsplice(p2[0], &riov, 1, 0);
    if (r3 != (long)sizeof(got)) { ta->ok = -6; ta->err = (int)r3 < 0 ? errno : (int)r3; return NULL; }
    if (memcmp(got, payload, sizeof(payload)) != 0) { ta->ok = -7; return NULL; }

    /* Test remote copy state machine reverse direction pipe -> ext4 */
    off_t woff = 512;
    long r4 = k_splice(p1[0], NULL, fd, &woff, sizeof(payload), 0);
    if (r4 != (long)sizeof(payload)) { ta->ok = -8; ta->err = (int)r4 < 0 ? errno : (int)r4; return NULL; }
    char tail[512] = {0};
    if (pread(fd, tail, sizeof(tail), 512) != (ssize_t)sizeof(tail)) { ta->ok = -9; ta->err = errno; return NULL; }
    if (memcmp(tail, payload, sizeof(payload)) != 0) { ta->ok = -10; return NULL; }

    close(p1[0]); close(p1[1]); close(p2[0]); close(p2[1]);
    close(fd);
    unlink(path);
    ta->ok = 1;
    return NULL;
}

static int test_clone_thread_concurrency(void) {
    pthread_t th[4];
    struct thr_arg args[4];
    memset(args, 0, sizeof(args));
    for (int i = 0; i < 4; i++) {
        args[i].id = i;
        CHECK(pthread_create(&th[i], NULL, pthread_worker, &args[i]) == 0, "pthread_create");
    }
    for (int i = 0; i < 4; i++) {
        pthread_join(th[i], NULL);
        if (args[i].ok != 1) {
            fprintf(stderr, "pthread worker %d failed stage=%d err=%d (%s)\n",
                    i, args[i].ok, args[i].err, strerror(args[i].err > 0 ? args[i].err : 0));
        }
        CHECK(args[i].ok == 1, "pthread worker ok");
    }
    return 0;
}

/* 5. Zero live_pages leak loop */
static int leak_iter_child(void) {
    struct k_open_how h = { .flags = O_CREAT | O_RDWR | O_TRUNC, .mode = 0644, .resolve = 0 };
    int fd = (int)k_openat2(AT_FDCWD, "/tmp/b7_leak.txt", &h, sizeof(h));
    CHILD_CHECK(fd >= 0, 81);
    uint8_t buf[4096];
    fill_pattern(buf, sizeof(buf), 99);
    CHILD_CHECK(write(fd, buf, sizeof(buf)) == (ssize_t)sizeof(buf), 82);
    int p1[2], p2[2];
    CHILD_CHECK(pipe(p1) == 0 && pipe(p2) == 0, 83);
    off_t off = 0;
    CHILD_CHECK(k_splice(fd, &off, p1[1], NULL, sizeof(buf), 0) == (long)sizeof(buf), 84);
    CHILD_CHECK(k_tee(p1[0], p2[1], sizeof(buf), 0) == (long)sizeof(buf), 85);
    struct iovec iov = { buf, sizeof(buf) };
    CHILD_CHECK(k_vmsplice(p2[0], &iov, 1, 0) == (long)sizeof(buf), 86);
    close(p1[0]); close(p1[1]); close(p2[0]); close(p2[1]);
    close(fd);
    unlink("/tmp/b7_leak.txt");
    return 0;
}

static int run_child_fn(int (*fn)(void)) {
    pid_t p = fork();
    if (p < 0) return -1;
    if (p == 0) _exit(fn());
    int st = 0;
    if (waitpid(p, &st, 0) != p || !WIFEXITED(st)) return -1;
    return WEXITSTATUS(st);
}

static int test_zero_frame_leak(void) {
    CHECK(run_child_fn(leak_iter_child) == 0, "warmup leak iter");
    long before = read_core0_live_pages();
    for (int i = 0; i < 12; i++) {
        CHECK(run_child_fn(leak_iter_child) == 0, "leak iter");
    }
    long after = read_core0_live_pages();
    CHECK(before > 0 && after <= before, "zero PMM frame leak");
    printf("PASS: zero live_pages leak (before=%ld after=%ld)\n", before, after);
    return 0;
}

int main(void) {
    if (test_openat2_abi_and_flags() != 0) return 1;
    printf("PASS: openat2 extensible ABI, flags/mode, OPENAT2_REGULAR, O_PATH, O_EMPTYPATH\n");

    if (test_openat2_resolve_tree("/tmp/b7_res") != 0) return 1;
    if (test_openat2_resolve_tree("/mnt/b7_res") != 0) return 1;
    if (test_openat2_no_xdev() != 0) return 1;
    printf("PASS: openat2 RESOLVE_BENEATH/IN_ROOT/NO_SYMLINKS/NO_MAGICLINKS/NO_XDEV on VFS + ext4\n");

    if (test_splice_tee_vmsplice_validation() != 0) return 1;
    printf("PASS: splice/tee/vmsplice validation, ESPIPE, O_APPEND, EAGAIN, SIGPIPE/EPIPE\n");

    if (test_splice_multipage_crossfs_and_socket() != 0) return 1;
    printf("PASS: splice multi-page VFS<->pipe<->ext4<->memfd<->AF_UNIX socket transfers\n");

    if (test_tee_and_vmsplice_blocking() != 0) return 1;
    printf("PASS: tee non-destructive dup, vmsplice multi-iov, blocking fork splice + EOF\n");

    if (test_clone_thread_concurrency() != 0) return 1;
    printf("PASS: 4-core CLONE_THREAD concurrent openat2/splice/tee/vmsplice on ext4 + pipes\n");

    if (test_zero_frame_leak() != 0) return 1;

    printf("BUNDLE7_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel-bundle7-") as tmp:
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

        c_path = tmpdir / "bundle7_test.c"
        bin_path = tmpdir / "bundle7_test"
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

        print("[Bundle 7] Running 4-core KVM tests via lexkernel-run...")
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

        for bad in ("-ENOSYS sysno=275", "-ENOSYS sysno=276", "-ENOSYS sysno=278", "-ENOSYS sysno=437"):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: openat2 extensible ABI, flags/mode, OPENAT2_REGULAR, O_PATH, O_EMPTYPATH",
            "PASS: openat2 RESOLVE_BENEATH/IN_ROOT/NO_SYMLINKS/NO_MAGICLINKS/NO_XDEV on VFS + ext4",
            "PASS: splice/tee/vmsplice validation, ESPIPE, O_APPEND, EAGAIN, SIGPIPE/EPIPE",
            "PASS: splice multi-page VFS<->pipe<->ext4<->memfd<->AF_UNIX socket transfers",
            "PASS: tee non-destructive dup, vmsplice multi-iov, blocking fork splice + EOF",
            "PASS: 4-core CLONE_THREAD concurrent openat2/splice/tee/vmsplice on ext4 + pipes",
            "PASS: zero live_pages leak",
            "BUNDLE7_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 7] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
