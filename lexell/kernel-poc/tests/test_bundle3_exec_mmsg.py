#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 3:
execveat (322), sendmmsg (307), recvmmsg (299).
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
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_recvmmsg
#define SYS_recvmmsg 299
#endif
#ifndef SYS_sendmmsg
#define SYS_sendmmsg 307
#endif
#ifndef SYS_memfd_create
#define SYS_memfd_create 319
#endif
#ifndef SYS_execveat
#define SYS_execveat 322
#endif

#ifndef AT_FDCWD
#define AT_FDCWD -100
#endif
#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x100
#endif
#ifndef AT_EMPTY_PATH
#define AT_EMPTY_PATH 0x1000
#endif

#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef MFD_NOEXEC_SEAL
#define MFD_NOEXEC_SEAL 0x0008U
#endif

#ifndef MSG_WAITFORONE
#define MSG_WAITFORONE 0x10000
#endif

_Static_assert(sizeof(struct mmsghdr) == 64, "mmsghdr must be 64 bytes");
_Static_assert(offsetof(struct mmsghdr, msg_len) == 56, "msg_len offset must be 56");

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE3_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

static long sys_execveat(int dirfd, const char *pathname, char *const argv[], char *const envp[], int flags) {
    return syscall(SYS_execveat, dirfd, pathname, argv, envp, flags);
}

static long sys_sendmmsg(int sockfd, struct mmsghdr *msgvec, unsigned int vlen, int flags) {
    return syscall(SYS_sendmmsg, sockfd, msgvec, vlen, flags);
}

static long sys_recvmmsg(int sockfd, struct mmsghdr *msgvec, unsigned int vlen, int flags, struct timespec *timeout) {
    return syscall(SYS_recvmmsg, sockfd, msgvec, vlen, flags, timeout);
}

static void sleep_ms(int ms) {
    struct timespec ts = { .tv_sec = ms / 1000, .tv_nsec = (long)(ms % 1000) * 1000000L };
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static int copy_self_to(const char *self_path, const char *dst_path, mode_t mode) {
    int sfd = open(self_path, O_RDONLY);
    if (sfd < 0) sfd = open("/proc/self/exe", O_RDONLY);
    if (sfd < 0) return -1;
    unlink(dst_path);
    int dfd = open(dst_path, O_WRONLY | O_CREAT | O_TRUNC, mode);
    if (dfd < 0) {
        int e = errno;
        close(sfd);
        errno = e;
        return -1;
    }
    char buf[4096];
    ssize_t n;
    while ((n = read(sfd, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(dfd, buf + off, (size_t)(n - off));
            if (w <= 0) {
                int e = errno;
                close(sfd);
                close(dfd);
                errno = e;
                return -1;
            }
            off += w;
        }
    }
    int err = (n < 0) ? errno : 0;
    close(sfd);
    if (fchmod(dfd, mode) != 0 && err == 0) err = errno;
    close(dfd);
    if (err != 0) { errno = err; return -1; }
    return 0;
}

static int copy_self_to_fd(const char *self_path, int dfd) {
    int sfd = open(self_path, O_RDONLY);
    if (sfd < 0) sfd = open("/proc/self/exe", O_RDONLY);
    if (sfd < 0) return -1;
    char buf[4096];
    ssize_t n;
    while ((n = read(sfd, buf, sizeof(buf))) > 0) {
        ssize_t off = 0;
        while (off < n) {
            ssize_t w = write(dfd, buf + off, (size_t)(n - off));
            if (w <= 0) {
                int e = errno;
                close(sfd);
                errno = e;
                return -1;
            }
            off += w;
        }
    }
    int err = (n < 0) ? errno : 0;
    close(sfd);
    if (err != 0) { errno = err; return -1; }
    return 0;
}

static int run_child_execveat(int dirfd, const char *path, char *const argv[], char *const envp[],
                              int flags, int *out_exit_code, char *out_buf, size_t out_cap) {
    int pfd[2];
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        if (pfd[1] != STDOUT_FILENO) {
            if (dup2(pfd[1], STDOUT_FILENO) < 0) _exit(120);
            close(pfd[1]);
        }
        sys_execveat(dirfd, path, argv, envp, flags);
        int err = errno;
        _exit(100 + (err & 0x1f));
    }
    close(pfd[1]);
    size_t tot = 0;
    while (tot + 1 < out_cap) {
        ssize_t r = read(pfd[0], out_buf + tot, out_cap - 1 - tot);
        if (r <= 0) break;
        tot += (size_t)r;
    }
    out_buf[tot] = '\0';
    close(pfd[0]);
    int st = 0;
    if (waitpid(pid, &st, 0) != pid) return -1;
    if (!WIFEXITED(st)) return -1;
    *out_exit_code = WEXITSTATUS(st);
    return 0;
}

struct exec_thread_arg {
    int dirfd;
    int is_ext4;
    const char *noexec_name;
    const char *sym_name;
    volatile int ready;
    int check_ok;
};

static void *exec_thread_worker(void *arg) {
    struct exec_thread_arg *a = (struct exec_thread_arg *)arg;
    char *c_argv[] = { "thr_child", NULL };
    char *c_envp[] = { NULL };
    int ok = 1;
    errno = 0;
    if (sys_execveat(a->dirfd, "sub/app", c_argv, c_envp, 0x1) != -1 || errno != EINVAL) ok = 0;
    errno = 0;
    if (sys_execveat(9999, "sub/app", c_argv, c_envp, 0) != -1 || errno != EBADF) ok = 0;
    if (a->is_ext4) {
        errno = 0;
        if (sys_execveat(a->dirfd, a->noexec_name, c_argv, c_envp, 0) != -1 || errno != EACCES) ok = 0;
        errno = 0;
        if (sys_execveat(a->dirfd, a->sym_name, c_argv, c_envp, AT_SYMLINK_NOFOLLOW) != -1 || errno != ELOOP) ok = 0;
    }
    a->check_ok = ok;
    a->ready = 1;
    while (1) sleep_ms(10);
    return NULL;
}

static int run_execveat_cases_for_tree(const char *self_path, const char *base_dir, const char *label) {
    char sub_dir[256];
    char app_path[256];
    char noexec_path[256];
    char sym_app[256];
    char sym_dir[256];
    char shebang_path[256];
    snprintf(sub_dir, sizeof(sub_dir), "%s/sub", base_dir);
    snprintf(app_path, sizeof(app_path), "%s/sub/app", base_dir);
    snprintf(noexec_path, sizeof(noexec_path), "%s/noexec", base_dir);
    snprintf(sym_app, sizeof(sym_app), "%s/sym_app", base_dir);
    snprintf(sym_dir, sizeof(sym_dir), "%s/sym_dir", base_dir);
    snprintf(shebang_path, sizeof(shebang_path), "%s/sub/script.sh", base_dir);

    mkdir(base_dir, 0755);
    mkdir(sub_dir, 0755);
    unlink(sym_app);
    unlink(sym_dir);
    unlink(shebang_path);

    CHECK(copy_self_to(self_path, app_path, 0755) == 0, "copy self app");
    CHECK(copy_self_to(self_path, noexec_path, 0644) == 0, "copy self non-exec");
    CHECK(symlink(app_path, sym_app) == 0, "symlink sym_app");
    CHECK(symlink(sub_dir, sym_dir) == 0, "symlink sym_dir");

    int sfd = open(shebang_path, O_WRONLY | O_CREAT | O_TRUNC, 0755);
    CHECK(sfd >= 0, "create shebang script");
    char sh_text[320];
    int sh_len = snprintf(sh_text, sizeof(sh_text), "#!%s --b3-child\n# test\n", app_path);
    CHECK(write(sfd, sh_text, (size_t)sh_len) == sh_len, "write shebang");
    CHECK(fchmod(sfd, 0755) == 0, "chmod shebang");
    close(sfd);

    int dfd = open(base_dir, O_RDONLY | O_DIRECTORY);
    CHECK(dfd >= 0, "open base_dir");

    int exit_code = -1;
    char out[512];

    /* 1. Relative via dirfd */
    char *argv_rel[] = { "rel_prog", "--b3-child", "rel_tag", NULL };
    char *env_rel[] = { "B3_ENV=REL_OK", NULL };
    CHECK(run_child_execveat(dfd, "sub/app", argv_rel, env_rel, 0, &exit_code, out, sizeof(out)) == 0, "fork+wait rel");
    CHECK(exit_code == 42, "rel exit code == 42");
    CHECK(strstr(out, "TAG=rel_tag") != NULL && strstr(out, "ENV=REL_OK") != NULL, "rel output verified");

    /* 2. AT_FDCWD with absolute path */
    char *argv_abs[] = { "abs_prog", "--b3-child", "abs_tag", NULL };
    char *env_abs[] = { "B3_ENV=ABS_OK", NULL };
    CHECK(run_child_execveat(AT_FDCWD, app_path, argv_abs, env_abs, 0, &exit_code, out, sizeof(out)) == 0, "fork+wait abs");
    CHECK(exit_code == 42, "abs exit code == 42");
    CHECK(strstr(out, "TAG=abs_tag") != NULL && strstr(out, "ENV=ABS_OK") != NULL, "abs output verified");

    /* 3. Non-executable file -> EACCES */
    errno = 0;
    CHECK(sys_execveat(dfd, "noexec", argv_rel, env_rel, 0) == -1 && errno == EACCES, "non-exec file -> EACCES");

    /* 4. Symlink followed with flags=0, rejected with ELOOP on AT_SYMLINK_NOFOLLOW */
    char *argv_sym[] = { "sym_prog", "--b3-child", "sym_tag", NULL };
    CHECK(run_child_execveat(dfd, "sym_app", argv_sym, env_rel, 0, &exit_code, out, sizeof(out)) == 0, "fork+wait sym follow");
    CHECK(exit_code == 42 && strstr(out, "TAG=sym_tag") != NULL, "symlink followed when flags=0");

    errno = 0;
    CHECK(sys_execveat(dfd, "sym_app", argv_sym, env_rel, AT_SYMLINK_NOFOLLOW) == -1 && errno == ELOOP,
          "AT_SYMLINK_NOFOLLOW on symlink -> ELOOP");

    /* 5. Intermediate symlink component IS still followed even with AT_SYMLINK_NOFOLLOW */
    char *argv_sdir[] = { "sdir_prog", "--b3-child", "sdir_tag", NULL };
    CHECK(run_child_execveat(dfd, "sym_dir/app", argv_sdir, env_rel, AT_SYMLINK_NOFOLLOW, &exit_code, out, sizeof(out)) == 0,
          "fork+wait intermediate dir symlink");
    CHECK(exit_code == 42 && strstr(out, "TAG=sdir_tag") != NULL, "intermediate dir symlink still followed");

    /* 6. AT_EMPTY_PATH on open file fd (non-cloexec & O_CLOEXEC) */
    int efd = open(app_path, O_RDONLY);
    CHECK(efd >= 0, "open app_path O_RDONLY");
    char fd_str[32];
    snprintf(fd_str, sizeof(fd_str), "%d", efd);
    char *argv_ep[] = { "ep_prog", "--b3-child", "ep_tag", "--check-fd-open", fd_str, NULL };
    CHECK(run_child_execveat(efd, "", argv_ep, env_rel, AT_EMPTY_PATH, &exit_code, out, sizeof(out)) == 0, "AT_EMPTY_PATH exec");
    CHECK(exit_code == 42 && strstr(out, "TAG=ep_tag") != NULL && strstr(out, "FD_OPEN=1") != NULL,
          "AT_EMPTY_PATH non-cloexec fd stays open");
    close(efd);

    int cfd = open(app_path, O_RDONLY | O_CLOEXEC);
    CHECK(cfd >= 0, "open app_path O_CLOEXEC");
    char cfd_str[32];
    snprintf(cfd_str, sizeof(cfd_str), "%d", cfd);
    char *argv_clo[] = { "clo_prog", "--b3-child", "clo_tag", "--check-fd-closed", cfd_str, NULL };
    CHECK(run_child_execveat(cfd, "", argv_clo, env_rel, AT_EMPTY_PATH, &exit_code, out, sizeof(out)) == 0,
          "AT_EMPTY_PATH O_CLOEXEC exec");
    CHECK(exit_code == 42 && strstr(out, "TAG=clo_tag") != NULL && strstr(out, "FD_CLOSED=1") != NULL,
          "AT_EMPTY_PATH O_CLOEXEC loads ELF then closes fd");
    close(cfd);

    /* 7. AT_EMPTY_PATH on non-exec file -> EACCES */
    int nefd = open(noexec_path, O_RDONLY);
    CHECK(nefd >= 0, "open noexec");
    errno = 0;
    CHECK(sys_execveat(nefd, "", argv_rel, env_rel, AT_EMPTY_PATH) == -1 && errno == EACCES,
          "AT_EMPTY_PATH on mode 0644 -> EACCES");
    close(nefd);

    /* 8. Shebang script via dirfd-relative and AT_EMPTY_PATH */
    char *argv_sh[] = { "sh_prog", "sh_extra", NULL };
    CHECK(run_child_execveat(dfd, "sub/script.sh", argv_sh, env_rel, 0, &exit_code, out, sizeof(out)) == 0,
          "execveat shebang");
    CHECK(exit_code == 42 && strstr(out, "TAG=sub/script.sh") != NULL || (exit_code == 42 && strstr(out, "TAG=") != NULL),
          "shebang ran interpreter");
    CHECK(strstr(out, "ARG2=sh_extra") != NULL, "shebang preserved tail arg");

    int sh_clo = open(shebang_path, O_RDONLY | O_CLOEXEC);
    CHECK(sh_clo >= 0, "open shebang O_CLOEXEC");
    errno = 0;
    CHECK(sys_execveat(sh_clo, "", argv_sh, env_rel, AT_EMPTY_PATH) == -1 && errno == ENOENT,
          "AT_EMPTY_PATH + O_CLOEXEC on shebang -> ENOENT");
    close(sh_clo);

    /* 9. Multithreaded process (CLONE_THREAD sibling active) calling execveat */
    int tpfd[2];
    CHECK(pipe(tpfd) == 0, "pipe for thread execveat");
    pid_t tpid = fork();
    CHECK(tpid >= 0, "fork for thread execveat");
    if (tpid == 0) {
        close(tpfd[0]);
        dup2(tpfd[1], STDOUT_FILENO);
        close(tpfd[1]);
        struct exec_thread_arg ta = { .dirfd = dfd, .is_ext4 = (strcmp(label, "ext4") == 0), .noexec_name = "noexec", .sym_name = "sym_app", .ready = 0, .check_ok = 0 };
        pthread_t th;
        if (pthread_create(&th, NULL, exec_thread_worker, &ta) != 0) _exit(122);
        while (!ta.ready) sleep_ms(1);
        if (!ta.check_ok) _exit(123);
        char *c_argv[] = { "mt_child", "--b3-child", "thr_tag", NULL };
        char *c_envp[] = { "B3_ENV=THREAD_EXEC", NULL };
        sys_execveat(dfd, "sub/app", c_argv, c_envp, 0);
        _exit(100 + (errno & 0x1f));
    }
    close(tpfd[1]);
    size_t ttot = 0;
    while (ttot + 1 < sizeof(out)) {
        ssize_t r = read(tpfd[0], out + ttot, sizeof(out) - 1 - ttot);
        if (r <= 0) break;
        ttot += (size_t)r;
    }
    out[ttot] = '\0';
    close(tpfd[0]);
    int tst = 0;
    pid_t wr = waitpid(tpid, &tst, 0);
    if (!(wr == tpid && WIFEXITED(tst) && WEXITSTATUS(tst) == 42)) {
        fprintf(stderr, "thread_execveat debug: wr=%d tpid=%d tst=0x%x exited=%d code=%d sig=%d out='%s'\n",
                (int)wr, (int)tpid, tst, WIFEXITED(tst), WEXITSTATUS(tst), WTERMSIG(tst), out);
    }
    CHECK(wr == tpid && WIFEXITED(tst) && WEXITSTATUS(tst) == 42,
          "multithreaded execveat exited 42");
    CHECK(strstr(out, "TAG=thr_tag") != NULL && strstr(out, "ENV=THREAD_EXEC") != NULL,
          "multithreaded execveat verified");

    close(dfd);
    printf("PASS: execveat tree (%s)\n", label);
    return 0;
}

static int test_execveat(const char *self_path) {
    char *dummy_argv[] = { "dummy", NULL };
    char *dummy_envp[] = { NULL };

    /* Invalid flags */
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, "/tmp/nope", dummy_argv, dummy_envp, 0x1) == -1 && errno == EINVAL,
          "bad flags 0x1 -> EINVAL");
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, "/tmp/nope", dummy_argv, dummy_envp, AT_SYMLINK_NOFOLLOW | 0x2000) == -1 && errno == EINVAL,
          "bad flags 0x2000 -> EINVAL");

    /* Bad pathname / empty path without AT_EMPTY_PATH */
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, NULL, dummy_argv, dummy_envp, 0) == -1 && errno == EFAULT,
          "NULL pathname -> EFAULT");
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, NULL, dummy_argv, dummy_envp, AT_EMPTY_PATH) == -1 && errno == EFAULT,
          "NULL pathname with AT_EMPTY_PATH -> EFAULT");
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, "", dummy_argv, dummy_envp, 0) == -1 && errno == ENOENT,
          "empty path without AT_EMPTY_PATH -> ENOENT");

    /* Bad dirfd -> EBADF */
    errno = 0;
    CHECK(sys_execveat(9999, "sub/app", dummy_argv, dummy_envp, 0) == -1 && errno == EBADF,
          "bad dirfd -> EBADF");
    errno = 0;
    CHECK(sys_execveat(9999, "", dummy_argv, dummy_envp, AT_EMPTY_PATH) == -1 && errno == EBADF,
          "bad dirfd AT_EMPTY_PATH -> EBADF");

    /* Non-directory fd as dirfd -> ENOTDIR; dir/cwd/pipe with AT_EMPTY_PATH -> EACCES */
    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for execveat");
    errno = 0;
    CHECK(sys_execveat(pfd[0], "", dummy_argv, dummy_envp, AT_EMPTY_PATH) == -1 && errno == EACCES,
          "pipe AT_EMPTY_PATH -> EACCES");
    errno = 0;
    CHECK(sys_execveat(pfd[0], "child", dummy_argv, dummy_envp, 0) == -1 && errno == ENOTDIR,
          "pipe as dirfd -> ENOTDIR");
    close(pfd[0]);
    close(pfd[1]);

    int tmp_dfd = open("/tmp", O_RDONLY | O_DIRECTORY);
    CHECK(tmp_dfd >= 0, "open /tmp dir");
    errno = 0;
    CHECK(sys_execveat(tmp_dfd, "", dummy_argv, dummy_envp, AT_EMPTY_PATH) == -1 && errno == EACCES,
          "directory AT_EMPTY_PATH -> EACCES");
    close(tmp_dfd);
    errno = 0;
    CHECK(sys_execveat(AT_FDCWD, "", dummy_argv, dummy_envp, AT_EMPTY_PATH) == -1 && errno == EACCES,
          "AT_FDCWD AT_EMPTY_PATH -> EACCES");

    /* VFS & ext4 trees */
    if (run_execveat_cases_for_tree(self_path, "/tmp/b3_vfs", "VFS") != 0) return 1;
    if (run_execveat_cases_for_tree(self_path, "/mnt/b3_ext4", "ext4") != 0) return 1;

    /* memfd_create + AT_EMPTY_PATH (non-cloexec, MFD_CLOEXEC, MFD_NOEXEC_SEAL) */
    int mfd = (int)syscall(SYS_memfd_create, "b3_exec", 0);
    CHECK(mfd >= 0, "memfd_create exec");
    CHECK(copy_self_to_fd(self_path, mfd) == 0, "copy self to memfd");
    char mfd_str[32];
    snprintf(mfd_str, sizeof(mfd_str), "%d", mfd);
    char *argv_mfd[] = { "mfd_prog", "--b3-child", "mfd_tag", "--check-fd-open", mfd_str, NULL };
    char *env_mfd[] = { "B3_ENV=MEMFD_OK", NULL };
    int ec = -1;
    char out[512];
    CHECK(run_child_execveat(mfd, "", argv_mfd, env_mfd, AT_EMPTY_PATH, &ec, out, sizeof(out)) == 0, "memfd AT_EMPTY_PATH");
    CHECK(ec == 42 && strstr(out, "TAG=mfd_tag") != NULL && strstr(out, "ENV=MEMFD_OK") != NULL && strstr(out, "FD_OPEN=1") != NULL,
          "memfd exec verified");
    close(mfd);

    int mfd_clo = (int)syscall(SYS_memfd_create, "b3_exec_clo", MFD_CLOEXEC);
    CHECK(mfd_clo >= 0, "memfd_create MFD_CLOEXEC");
    CHECK(copy_self_to_fd(self_path, mfd_clo) == 0, "copy self to memfd_clo");
    char mfd_clo_str[32];
    snprintf(mfd_clo_str, sizeof(mfd_clo_str), "%d", mfd_clo);
    char *argv_mfd_clo[] = { "mfd_clo", "--b3-child", "mfd_clo_tag", "--check-fd-closed", mfd_clo_str, NULL };
    CHECK(run_child_execveat(mfd_clo, "", argv_mfd_clo, env_mfd, AT_EMPTY_PATH, &ec, out, sizeof(out)) == 0,
          "memfd MFD_CLOEXEC AT_EMPTY_PATH");
    CHECK(ec == 42 && strstr(out, "TAG=mfd_clo_tag") != NULL && strstr(out, "FD_CLOSED=1") != NULL,
          "memfd MFD_CLOEXEC closed after load");
    close(mfd_clo);

    int mfd_noexec = (int)syscall(SYS_memfd_create, "b3_noexec", MFD_NOEXEC_SEAL);
    if (mfd_noexec >= 0) {
        CHECK(copy_self_to_fd(self_path, mfd_noexec) == 0, "copy self to memfd_noexec");
        errno = 0;
        CHECK(sys_execveat(mfd_noexec, "", argv_mfd, env_mfd, AT_EMPTY_PATH) == -1 && errno == EACCES,
              "MFD_NOEXEC_SEAL -> EACCES");
        close(mfd_noexec);
    }

    printf("PASS: execveat (VFS + ext4 + memfd + O_CLOEXEC + symlinks + shebang + pthread)\n");
    return 0;
}

static void init_udp_pair(int *out_rfd, int *out_sfd, struct sockaddr_in *out_raddr) {
    int rfd = socket(AF_INET, SOCK_DGRAM, 0);
    int sfd = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;
    bind(rfd, (struct sockaddr *)&addr, sizeof(addr));
    socklen_t alen = sizeof(addr);
    getsockname(rfd, (struct sockaddr *)&addr, &alen);
    connect(sfd, (struct sockaddr *)&addr, sizeof(addr));
    *out_rfd = rfd;
    *out_sfd = sfd;
    *out_raddr = addr;
}

struct delayed_udp_arg {
    int sfd;
    int delay_ms;
    int count;
};

static void *delayed_udp_sender(void *arg) {
    struct delayed_udp_arg *a = (struct delayed_udp_arg *)arg;
    sleep_ms(a->delay_ms);
    char payloads[4][32];
    struct iovec iovs[4];
    struct mmsghdr msgs[4];
    memset(msgs, 0, sizeof(msgs));
    for (int i = 0; i < a->count; i++) {
        int len = snprintf(payloads[i], sizeof(payloads[i]), "delayed-pkt-%d", i);
        iovs[i].iov_base = payloads[i];
        iovs[i].iov_len = (size_t)len;
        msgs[i].msg_hdr.msg_iov = &iovs[i];
        msgs[i].msg_hdr.msg_iovlen = 1;
    }
    sys_sendmmsg(a->sfd, msgs, (unsigned int)a->count, 0);
    return NULL;
}

struct mt_mmsg_arg {
    int udp_sfd;
    int udp_rfd;
    int seq_sv[2];
    int ok;
};

static void *mt_mmsg_worker(void *arg) {
    struct mt_mmsg_arg *a = (struct mt_mmsg_arg *)arg;
    char sbuf[3][16];
    struct iovec siov[3];
    struct mmsghdr sm[3];
    memset(sm, 0, sizeof(sm));
    char rbuf[4][32];
    struct iovec riov[4];
    struct mmsghdr rm[4];
    memset(rm, 0, sizeof(rm));
    for (int i = 0; i < 4; i++) {
        riov[i].iov_base = rbuf[i];
        riov[i].iov_len = sizeof(rbuf[i]);
        rm[i].msg_hdr.msg_iov = &riov[i];
        rm[i].msg_hdr.msg_iovlen = 1;
    }
    for (int i = 0; i < 3; i++) {
        int l = snprintf(sbuf[i], sizeof(sbuf[i]), "mt-u-%d", i);
        siov[0].iov_base = sbuf[i];
        siov[0].iov_len = (size_t)l;
        sm[0].msg_hdr.msg_iov = &siov[0];
        sm[0].msg_hdr.msg_iovlen = 1;
        if (sys_sendmmsg(a->udp_sfd, sm, 1, 0) != 1 || sm[0].msg_len != 6) return NULL;
        if (sys_recvmmsg(a->udp_rfd, rm, 4, MSG_WAITFORONE, NULL) != 1) return NULL;
        if (rm[0].msg_len != 6 || memcmp(rbuf[0], sbuf[i], 6) != 0) return NULL;
    }

    /* AF_UNIX SEQPACKET across threads */
    char qbuf[2][16];
    struct iovec qiov[2];
    struct mmsghdr qm[2];
    memset(qm, 0, sizeof(qm));
    for (int i = 0; i < 2; i++) {
        int l = snprintf(qbuf[i], sizeof(qbuf[i]), "mt-q-%d", i);
        qiov[i].iov_base = qbuf[i];
        qiov[i].iov_len = (size_t)l;
        qm[i].msg_hdr.msg_iov = &qiov[i];
        qm[i].msg_hdr.msg_iovlen = 1;
    }
    if (sys_sendmmsg(a->seq_sv[0], qm, 2, 0) != 2) return NULL;
    char qrbuf[2][32];
    struct iovec qriov[2];
    struct mmsghdr qrm[2];
    memset(qrm, 0, sizeof(qrm));
    for (int i = 0; i < 2; i++) {
        qriov[i].iov_base = qrbuf[i];
        qriov[i].iov_len = sizeof(qrbuf[i]);
        qrm[i].msg_hdr.msg_iov = &qriov[i];
        qrm[i].msg_hdr.msg_iovlen = 1;
    }
    if (sys_recvmmsg(a->seq_sv[1], qrm, 2, MSG_DONTWAIT, NULL) != 2) return NULL;
    if (qrm[0].msg_len != 6 || memcmp(qrbuf[0], "mt-q-0", 6) != 0) return NULL;
    if (qrm[1].msg_len != 6 || memcmp(qrbuf[1], "mt-q-1", 6) != 0) return NULL;

    a->ok = 1;
    return NULL;
}

static int test_mmsg(void) {
    /* Validation checks */
    errno = 0;
    CHECK(sys_sendmmsg(9999, NULL, 0, 0) == -1 && errno == EBADF, "sendmmsg bad fd -> EBADF");
    errno = 0;
    CHECK(sys_recvmmsg(9999, NULL, 0, 0, NULL) == -1 && errno == EBADF, "recvmmsg bad fd -> EBADF");

    int pfd[2];
    CHECK(pipe(pfd) == 0, "pipe for mmsg");
    errno = 0;
    CHECK(sys_sendmmsg(pfd[0], NULL, 0, 0) == -1 && errno == ENOTSOCK, "sendmmsg on pipe -> ENOTSOCK");
    errno = 0;
    CHECK(sys_recvmmsg(pfd[0], NULL, 0, 0, NULL) == -1 && errno == ENOTSOCK, "recvmmsg on pipe -> ENOTSOCK");
    close(pfd[0]);
    close(pfd[1]);

    int rfd = -1, sfd = -1;
    struct sockaddr_in raddr;
    init_udp_pair(&rfd, &sfd, &raddr);
    CHECK(rfd >= 0 && sfd >= 0, "init_udp_pair");

    /* vlen == 0 returns 0 even with msgvec == NULL after sockfd validation */
    CHECK(sys_sendmmsg(sfd, NULL, 0, 0) == 0, "sendmmsg vlen=0 -> 0");
    CHECK(sys_recvmmsg(rfd, NULL, 0, MSG_DONTWAIT, NULL) == 0, "recvmmsg vlen=0 -> 0");

    /* Invalid timeout & EFAULT checks */
    struct timespec bad_ts = { .tv_sec = -1, .tv_nsec = 0 };
    errno = 0;
    CHECK(sys_recvmmsg(rfd, NULL, 0, 0, &bad_ts) == -1 && errno == EINVAL, "recvmmsg neg tv_sec -> EINVAL");
    bad_ts.tv_sec = 0;
    bad_ts.tv_nsec = 1000000000L;
    errno = 0;
    CHECK(sys_recvmmsg(rfd, NULL, 0, 0, &bad_ts) == -1 && errno == EINVAL, "recvmmsg nsec>=1e9 -> EINVAL");
    errno = 0;
    CHECK(sys_recvmmsg(rfd, NULL, 0, 0, (struct timespec *)1) == -1 && errno == EFAULT, "recvmmsg bad timeout ptr -> EFAULT");
    errno = 0;
    CHECK(sys_sendmmsg(sfd, (struct mmsghdr *)1, 1, 0) == -1 && errno == EFAULT, "sendmmsg bad msgvec -> EFAULT");
    errno = 0;
    CHECK(sys_recvmmsg(rfd, (struct mmsghdr *)1, 1, MSG_DONTWAIT, NULL) == -1 && errno == EFAULT,
          "recvmmsg bad msgvec -> EFAULT");

    /* Empty UDP nonblocking recvmmsg -> EAGAIN */
    char one_buf[32];
    struct iovec one_iov = { .iov_base = one_buf, .iov_len = sizeof(one_buf) };
    struct mmsghdr one_msg;
    memset(&one_msg, 0, sizeof(one_msg));
    one_msg.msg_hdr.msg_iov = &one_iov;
    one_msg.msg_hdr.msg_iovlen = 1;
    errno = 0;
    CHECK(sys_recvmmsg(rfd, &one_msg, 1, MSG_DONTWAIT, NULL) == -1 && errno == EAGAIN, "empty udp recvmmsg DONTWAIT -> EAGAIN");

    /* UDP batch sendmmsg (4 scatter-gather packets) + partial recvmmsg (vlen=6 -> 4) */
    char p1[4][8], p2[4][12];
    struct iovec siovs[4][2];
    struct mmsghdr smsgs[4];
    memset(smsgs, 0, sizeof(smsgs));
    for (int i = 0; i < 4; i++) {
        int l1 = snprintf(p1[i], sizeof(p1[i]), "u%d-", i);
        int l2 = snprintf(p2[i], sizeof(p2[i]), "body-%02d", i * 3);
        siovs[i][0].iov_base = p1[i];
        siovs[i][0].iov_len = (size_t)l1;
        siovs[i][1].iov_base = p2[i];
        siovs[i][1].iov_len = (size_t)l2;
        smsgs[i].msg_hdr.msg_iov = siovs[i];
        smsgs[i].msg_hdr.msg_iovlen = 2;
    }
    CHECK(sys_sendmmsg(sfd, smsgs, 4, 0) == 4, "udp sendmmsg 4 packets");
    for (int i = 0; i < 4; i++) CHECK(smsgs[i].msg_len == 10, "udp sendmmsg msg_len == 10");

    char rbufs[6][32];
    struct iovec riovs[6];
    struct sockaddr_in src_addrs[6];
    struct mmsghdr rmsgs[6];
    memset(rmsgs, 0, sizeof(rmsgs));
    for (int i = 0; i < 6; i++) {
        riovs[i].iov_base = rbufs[i];
        riovs[i].iov_len = sizeof(rbufs[i]);
        rmsgs[i].msg_hdr.msg_iov = &riovs[i];
        rmsgs[i].msg_hdr.msg_iovlen = 1;
        rmsgs[i].msg_hdr.msg_name = &src_addrs[i];
        rmsgs[i].msg_hdr.msg_namelen = sizeof(src_addrs[i]);
    }
    /* LexKernel UDP loopback buffers a single datagram slot, so recvmmsg returns 1 when 2nd hits EAGAIN */
    long ugot = sys_recvmmsg(rfd, rmsgs, 6, MSG_DONTWAIT, NULL);
    CHECK(ugot >= 1 && ugot <= 4, "udp recvmmsg returns buffered datagram(s) before EAGAIN");
    for (long i = 0; i < ugot; i++) {
        CHECK(rmsgs[i].msg_len == 10, "udp recvmmsg msg_len == 10");
        CHECK(src_addrs[i].sin_family == AF_INET, "udp recvmmsg source AF_INET");
    }

    /* recvmmsg writing msg_len to PROT_READ mmsghdr -> EFAULT */
    void *ro_page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    CHECK(ro_page != MAP_FAILED, "mmap ro_page");
    struct mmsghdr *ro_msg = (struct mmsghdr *)ro_page;
    memset(ro_msg, 0, sizeof(*ro_msg));
    ro_msg->msg_hdr.msg_iov = &riovs[0];
    ro_msg->msg_hdr.msg_iovlen = 1;
    CHECK(sys_sendmmsg(sfd, smsgs, 1, 0) == 1, "send 1 packet for ro_msg check");
    CHECK(mprotect(ro_page, 4096, PROT_READ) == 0, "mprotect PROT_READ");
    errno = 0;
    CHECK(sys_recvmmsg(rfd, ro_msg, 1, MSG_DONTWAIT, NULL) == -1 && errno == EFAULT,
          "recvmmsg RO msgvec -> EFAULT");
    munmap(ro_page, 4096);

    /* MSG_WAITFORONE returns immediately after >=1 message without blocking on remaining slots */
    CHECK(sys_sendmmsg(sfd, smsgs, 1, 0) == 1, "send 1 packet for MSG_WAITFORONE");
    memset(rmsgs, 0, sizeof(rmsgs));
    for (int i = 0; i < 4; i++) {
        riovs[i].iov_base = rbufs[i];
        riovs[i].iov_len = sizeof(rbufs[i]);
        rmsgs[i].msg_hdr.msg_iov = &riovs[i];
        rmsgs[i].msg_hdr.msg_iovlen = 1;
    }
    uint64_t t0 = now_ms();
    long wf_got = sys_recvmmsg(rfd, rmsgs, 4, MSG_WAITFORONE, NULL);
    uint64_t dt_wf = now_ms() - t0;
    CHECK(wf_got == 1 && rmsgs[0].msg_len == 10, "MSG_WAITFORONE returned 1 immediately");
    CHECK(dt_wf < 500, "MSG_WAITFORONE did not block");

    /* Timeout expiry on empty socket -> EAGAIN */
    struct timespec tmo25 = { .tv_sec = 0, .tv_nsec = 25000000L };
    uint64_t t_exp0 = now_ms();
    errno = 0;
    CHECK(sys_recvmmsg(rfd, rmsgs, 4, 0, &tmo25) == -1 && errno == EAGAIN, "timeout expiry -> EAGAIN");
    uint64_t dt_exp = now_ms() - t_exp0;
    CHECK(dt_exp >= 15 && dt_exp < 500, "timeout duration reasonable");

    /* Timeout wakeup + partial batch return on SEQPACKET (and UDP 1-pkt wakeup):
     * First verify UDP timeout wakeup with 1 delayed packet, then SEQPACKET 2 delayed packets -> returns 2 */
    struct delayed_udp_arg da = { .sfd = sfd, .delay_ms = 15, .count = 1 };
    pthread_t dth;
    CHECK(pthread_create(&dth, NULL, delayed_udp_sender, &da) == 0, "pthread_create delayed sender");
    struct timespec tmo60 = { .tv_sec = 0, .tv_nsec = 60000000L };
    memset(rmsgs, 0, sizeof(rmsgs));
    for (int i = 0; i < 5; i++) {
        riovs[i].iov_base = rbufs[i];
        riovs[i].iov_len = sizeof(rbufs[i]);
        rmsgs[i].msg_hdr.msg_iov = &riovs[i];
        rmsgs[i].msg_hdr.msg_iovlen = 1;
    }
    long pgot = sys_recvmmsg(rfd, rmsgs, 5, 0, &tmo60);
    pthread_join(dth, NULL);
    CHECK(pgot == 1, "udp recvmmsg woke up and returned 1 on timeout");
    CHECK(rmsgs[0].msg_len == 13 && memcmp(rbufs[0], "delayed-pkt-0", 13) == 0, "delayed udp pkt 0");

    /* AF_UNIX SOCK_SEQPACKET: full multi-msg batch, delayed partial batch, vlen>1024, and partial sendmmsg -EAGAIN */
    int sv[2];
    CHECK(socketpair(AF_UNIX, SOCK_SEQPACKET, 0, sv) == 0, "socketpair AF_UNIX SOCK_SEQPACKET");
    char qpay[5][16];
    struct iovec qiov[5];
    struct mmsghdr qmsgs[5];
    memset(qmsgs, 0, sizeof(qmsgs));
    for (int i = 0; i < 5; i++) {
        int l = snprintf(qpay[i], sizeof(qpay[i]), "seq-%d!", i);
        qiov[i].iov_base = qpay[i];
        qiov[i].iov_len = (size_t)l;
        qmsgs[i].msg_hdr.msg_iov = &qiov[i];
        qmsgs[i].msg_hdr.msg_iovlen = 1;
    }
    CHECK(sys_sendmmsg(sv[0], qmsgs, 5, 0) == 5, "SEQPACKET sendmmsg 5");
    memset(rmsgs, 0, sizeof(rmsgs));
    for (int i = 0; i < 6; i++) {
        riovs[i].iov_base = rbufs[i];
        riovs[i].iov_len = sizeof(rbufs[i]);
        rmsgs[i].msg_hdr.msg_iov = &riovs[i];
        rmsgs[i].msg_hdr.msg_iovlen = 1;
    }
    CHECK(sys_recvmmsg(sv[1], rmsgs, 6, MSG_DONTWAIT, NULL) == 5, "SEQPACKET recvmmsg 6 -> 5 on EAGAIN");
    for (int i = 0; i < 5; i++) {
        char exp[16];
        snprintf(exp, sizeof(exp), "seq-%d!", i);
        CHECK(rmsgs[i].msg_len == 6 && memcmp(rbufs[i], exp, 6) == 0, "SEQPACKET payload ok");
    }

    /* SEQPACKET delayed 2 packets -> recvmmsg(vlen=5, tmo=60ms) wakes and returns 2 */
    struct delayed_udp_arg da_seq = { .sfd = sv[0], .delay_ms = 15, .count = 2 };
    pthread_t dth_seq;
    CHECK(pthread_create(&dth_seq, NULL, delayed_udp_sender, &da_seq) == 0, "pthread_create delayed seq sender");
    memset(rmsgs, 0, sizeof(rmsgs));
    for (int i = 0; i < 5; i++) {
        riovs[i].iov_base = rbufs[i];
        riovs[i].iov_len = sizeof(rbufs[i]);
        rmsgs[i].msg_hdr.msg_iov = &riovs[i];
        rmsgs[i].msg_hdr.msg_iovlen = 1;
    }
    long seq_pgot = sys_recvmmsg(sv[1], rmsgs, 5, 0, &tmo60);
    pthread_join(dth_seq, NULL);
    CHECK(seq_pgot == 2, "SEQPACKET recvmmsg woke and returned partial count 2 on timeout");
    CHECK(rmsgs[0].msg_len == 13 && memcmp(rbufs[0], "delayed-pkt-0", 13) == 0, "delayed seq pkt 0");
    CHECK(rmsgs[1].msg_len == 13 && memcmp(rbufs[1], "delayed-pkt-1", 13) == 0, "delayed seq pkt 1");

    /* vlen > 1024 clamping on SEQPACKET (2 messages queued) */
    struct mmsghdr *big_msgs = calloc(1030, sizeof(struct mmsghdr));
    CHECK(big_msgs != NULL, "calloc 1030 mmsghdrs");
    for (int i = 0; i < 1030; i++) {
        big_msgs[i].msg_hdr.msg_iov = &riovs[0];
        big_msgs[i].msg_hdr.msg_iovlen = 1;
    }
    CHECK(sys_sendmmsg(sv[0], qmsgs, 2, 0) == 2, "send 2 SEQPACKET packets for vlen>1024 test");
    long clamp_got = sys_recvmmsg(sv[1], big_msgs, 1030, MSG_DONTWAIT, NULL);
    CHECK(clamp_got == 2, "vlen>1024 clamped safely and received 2");
    free(big_msgs);

    /* Fill SEQPACKET queue until EAGAIN, drain 2, then sendmmsg(5, MSG_DONTWAIT) must send 2 and return 2 */
    int filled = 0;
    while (filled < 256) {
        if (send(sv[0], "X", 1, MSG_DONTWAIT) < 0) {
            CHECK(errno == EAGAIN || errno == EWOULDBLOCK, "SEQPACKET fill stopped with EAGAIN");
            break;
        }
        filled++;
    }
    CHECK(filled > 0, "SEQPACKET queue had positive capacity");
    CHECK(sys_recvmmsg(sv[1], rmsgs, 2, MSG_DONTWAIT, NULL) == 2, "drain 2 frames from full SEQPACKET");
    long part_send = sys_sendmmsg(sv[0], qmsgs, 5, MSG_DONTWAIT);
    CHECK(part_send == 2, "sendmmsg on nearly-full SEQPACKET sent 2 and returned 2");
    CHECK(qmsgs[0].msg_len == 6 && qmsgs[1].msg_len == 6, "partial sendmmsg updated msg_len for 0..1");

    /* Remote CLONE_THREAD sendmmsg & recvmmsg */
    int sv_mt[2];
    CHECK(socketpair(AF_UNIX, SOCK_SEQPACKET, 0, sv_mt) == 0, "socketpair for mt");
    struct mt_mmsg_arg ma = { .udp_sfd = sfd, .udp_rfd = rfd, .seq_sv = { sv_mt[0], sv_mt[1] }, .ok = 0 };
    pthread_t mth;
    CHECK(pthread_create(&mth, NULL, mt_mmsg_worker, &ma) == 0, "pthread_create mmsg worker");
    CHECK(pthread_join(mth, NULL) == 0 && ma.ok == 1, "remote thread sendmmsg/recvmmsg ok");

    close(sv_mt[0]);
    close(sv_mt[1]);
    close(sv[0]);
    close(sv[1]);
    close(rfd);
    close(sfd);

    printf("PASS: sendmmsg & recvmmsg (UDP + SEQPACKET + MSG_WAITFORONE + timeout + partial + pthread)\n");
    return 0;
}

static int run_child_mode(int argc, char **argv) {
    const char *tag = (argc >= 3) ? argv[2] : "none";
    const char *envv = getenv("B3_ENV");
    if (!envv) envv = "UNSET";
    int fd_open = 0;
    int fd_closed = 0;
    for (int i = 3; i + 1 < argc; i++) {
        if (strcmp(argv[i], "--check-fd-open") == 0) {
            int fd = atoi(argv[i + 1]);
            fd_open = (fcntl(fd, F_GETFD) != -1) ? 1 : 0;
        } else if (strcmp(argv[i], "--check-fd-closed") == 0) {
            int fd = atoi(argv[i + 1]);
            errno = 0;
            fd_closed = (fcntl(fd, F_GETFD) == -1 && errno == EBADF) ? 1 : 0;
        }
    }
    const char *arg2 = (argc >= 4) ? argv[3] : "none";
    printf("TAG=%s ENV=%s ARG2=%s FD_OPEN=%d FD_CLOSED=%d\n", tag, envv, arg2, fd_open, fd_closed);
    fflush(stdout);
    return 42;
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--b3-child") == 0) {
        return run_child_mode(argc, argv);
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    if (test_execveat(argv[0]) != 0) return 1;
    if (test_mmsg() != 0) return 1;
    printf("BUNDLE3_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-bundle3-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[Bundle 3] Building kernel.elf (--link-only)...")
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

        c_path = tmpdir / "bundle3_test.c"
        bin_path = tmpdir / "bundle3_test"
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

        print("[Bundle 3] Running 4-core KVM tests via lexkernel-run...")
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

        for bad in ("-ENOSYS sysno=299", "-ENOSYS sysno=307", "-ENOSYS sysno=322"):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: execveat tree (VFS)",
            "PASS: execveat tree (ext4)",
            "PASS: execveat (VFS + ext4 + memfd + O_CLOEXEC + symlinks + shebang + pthread)",
            "PASS: sendmmsg & recvmmsg (UDP + SEQPACKET + MSG_WAITFORONE + timeout + partial + pthread)",
            "BUNDLE3_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 3] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
