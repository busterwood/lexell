#!/usr/bin/env python3
"""Live 4-core KVM verification for Syscall Bundle 6:
105 setuid, 106 setgid, 113 setreuid, 114 setregid, 116 setgroups (+ 115 getgroups),
117 setresuid, 119 setresgid, 122 setfsuid, 123 setfsgid, PR_SET_KEEPCAPS/DUMPABLE,
VFS + ext4 supplementary-group & fsuid/fsgid DAC, signals, fork/execve/pthread, zero frame leaks.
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
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef SYS_setuid
#define SYS_setuid 105
#endif
#ifndef SYS_setgid
#define SYS_setgid 106
#endif
#ifndef SYS_setreuid
#define SYS_setreuid 113
#endif
#ifndef SYS_setregid
#define SYS_setregid 114
#endif
#ifndef SYS_getgroups
#define SYS_getgroups 115
#endif
#ifndef SYS_setgroups
#define SYS_setgroups 116
#endif
#ifndef SYS_setresuid
#define SYS_setresuid 117
#endif
#ifndef SYS_getresuid
#define SYS_getresuid 118
#endif
#ifndef SYS_setresgid
#define SYS_setresgid 119
#endif
#ifndef SYS_getresgid
#define SYS_getresgid 120
#endif
#ifndef SYS_setfsuid
#define SYS_setfsuid 122
#endif
#ifndef SYS_setfsgid
#define SYS_setfsgid 123
#endif
#ifndef SYS_capget
#define SYS_capget 125
#endif
#ifndef SYS_capset
#define SYS_capset 126
#endif
#ifndef PR_GET_DUMPABLE
#define PR_GET_DUMPABLE 3
#endif
#ifndef PR_SET_DUMPABLE
#define PR_SET_DUMPABLE 4
#endif
#ifndef PR_GET_KEEPCAPS
#define PR_GET_KEEPCAPS 7
#endif
#ifndef PR_SET_KEEPCAPS
#define PR_SET_KEEPCAPS 8
#endif

#define CHECK(cond, msg) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE6_FAIL [%s:%d]: %s (errno=%d: %s)\n", \
                __FILE__, __LINE__, (msg), errno, strerror(errno)); \
        return 1; \
    } \
} while (0)

#define CHILD_CHECK(cond, code) do { \
    if (!(cond)) { \
        fprintf(stderr, "BUNDLE6_CHILD_FAIL [%s:%d]: code=%d (errno=%d: %s)\n", \
                __FILE__, __LINE__, (code), errno, strerror(errno)); \
        _exit(code); \
    } \
} while (0)

struct cap_hdr {
    uint32_t version;
    int pid;
};

struct cap_data {
    uint32_t effective;
    uint32_t permitted;
    uint32_t inheritable;
};

static long k_setuid(uid_t u) { return syscall(SYS_setuid, u); }
static long k_setgid(gid_t g) { return syscall(SYS_setgid, g); }
static long k_setreuid(uid_t r, uid_t e) { return syscall(SYS_setreuid, r, e); }
static long k_setregid(gid_t r, gid_t e) { return syscall(SYS_setregid, r, e); }
static long k_getgroups(int n, gid_t *list) { return syscall(SYS_getgroups, n, list); }
static long k_setgroups(size_t n, const gid_t *list) { return syscall(SYS_setgroups, n, list); }
static long k_setresuid(uid_t r, uid_t e, uid_t s) { return syscall(SYS_setresuid, r, e, s); }
static long k_getresuid(uid_t *r, uid_t *e, uid_t *s) { return syscall(SYS_getresuid, r, e, s); }
static long k_setresgid(gid_t r, gid_t e, gid_t s) { return syscall(SYS_setresgid, r, e, s); }
static long k_getresgid(gid_t *r, gid_t *e, gid_t *s) { return syscall(SYS_getresgid, r, e, s); }
static long k_setfsuid(uid_t u) { return syscall(SYS_setfsuid, u); }
static long k_setfsgid(gid_t g) { return syscall(SYS_setfsgid, g); }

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

static int run_in_child(int (*fn)(void)) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        int rc = fn();
        _exit(rc);
    }
    int st = 0;
    if (waitpid(pid, &st, 0) != pid) return -1;
    if (!WIFEXITED(st)) return -1;
    return WEXITSTATUS(st);
}

static int child_uid_transitions(void) {
    uid_t r = 0, e = 0, s = 0;
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 0 && e == 0 && s == 0, 10);

    errno = 0;
    CHILD_CHECK(k_setuid((uid_t)-1) == -1 && errno == EINVAL, 11);
    errno = 0;
    CHILD_CHECK(k_setuid(65536) == -1 && errno == EINVAL, 12);
    errno = 0;
    CHILD_CHECK(k_setreuid(65536, (uid_t)-1) == -1 && errno == EINVAL, 13);
    errno = 0;
    CHILD_CHECK(k_setresuid((uid_t)-1, 65536, (uid_t)-1) == -1 && errno == EINVAL, 14);

    /* Saved-set-UID restoration: ruid=1000, euid=1000, suid=0 */
    CHILD_CHECK(k_setresuid(1000, 1000, 0) == 0, 15);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1000 && e == 1000 && s == 0, 16);
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 1000, 17);

    /* Unprivileged setuid(2000) must fail with EPERM */
    errno = 0;
    CHILD_CHECK(k_setuid(2000) == -1 && errno == EPERM, 18);

    /* Unprivileged setuid(0) allowed via saved-set-UID (suid == 0), only changes euid & fsuid */
    CHILD_CHECK(k_setuid(0) == 0, 19);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1000 && e == 0 && s == 0, 20);
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 0, 21);

    /* Re-drop via setreuid(-1, 1000): euid=1000, ruid=1000, suid=0 (since eu == oldUid) */
    CHILD_CHECK(k_setreuid((uid_t)-1, 1000) == 0, 22);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1000 && e == 1000 && s == 0, 23);

    /* Regain root once more, set distinct {1000, 1001, 1002} and verify unpriv transitions */
    CHILD_CHECK(k_setresuid(1000, 0, 0) == 0, 24);
    CHILD_CHECK(k_setresuid(1000, 1001, 1002) == 0, 25);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1000 && e == 1001 && s == 1002, 26);

    /* Permanently dropped root: 0 is denied */
    errno = 0;
    CHILD_CHECK(k_setuid(0) == -1 && errno == EPERM, 27);
    errno = 0;
    CHILD_CHECK(k_setresuid(1003, (uid_t)-1, (uid_t)-1) == -1 && errno == EPERM, 28);

    /* Unprivileged transitions within {1000, 1001, 1002} */
    CHILD_CHECK(k_setreuid(1001, 1002) == 0, 29);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1001 && e == 1002 && s == 1002, 30);
    /* 1000 is no longer in {1001, 1002, 1002}, so setting 1000 must fail with EPERM */
    errno = 0;
    CHILD_CHECK(k_setresuid(1002, 1000, 1001) == -1 && errno == EPERM, 31);
    CHILD_CHECK(k_setresuid(1002, 1001, 1001) == 0, 32);
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 1002 && e == 1001 && s == 1001, 33);

    /* Permanent drop via setuid(1000) when root */
    return 0;
}

static int child_gid_transitions(void) {
    gid_t r = 0, e = 0, s = 0;
    CHILD_CHECK(k_getresgid(&r, &e, &s) == 0 && r == 0 && e == 0 && s == 0, 40);

    errno = 0;
    CHILD_CHECK(k_setgid((gid_t)-1) == -1 && errno == EINVAL, 41);
    errno = 0;
    CHILD_CHECK(k_setgid(65536) == -1 && errno == EINVAL, 42);
    errno = 0;
    CHILD_CHECK(k_setregid(65536, (gid_t)-1) == -1 && errno == EINVAL, 43);
    errno = 0;
    CHILD_CHECK(k_setresgid((gid_t)-1, (gid_t)-1, 65536) == -1 && errno == EINVAL, 44);

    /* Set GIDs {2000, 2001, 2002}, then drop UID to 1000 */
    CHILD_CHECK(k_setresgid(2000, 2001, 2002) == 0, 45);
    CHILD_CHECK(k_setuid(1000) == 0, 46);
    CHILD_CHECK(k_getresgid(&r, &e, &s) == 0 && r == 2000 && e == 2001 && s == 2002, 47);

    errno = 0;
    CHILD_CHECK(k_setgid(3000) == -1 && errno == EPERM, 48);
    errno = 0;
    CHILD_CHECK(k_setregid(2002, (gid_t)-1) == -1 && errno == EPERM, 49); /* setregid r only allows {rgid, egid} */

    CHILD_CHECK(k_setregid(2001, 2002) == 0, 50);
    CHILD_CHECK(k_getresgid(&r, &e, &s) == 0 && r == 2001 && e == 2002 && s == 2002, 51);
    CHILD_CHECK(k_setresgid(2002, 2001, 2001) == 0, 52);
    CHILD_CHECK(k_getresgid(&r, &e, &s) == 0 && r == 2002 && e == 2001 && s == 2001, 53);
    CHILD_CHECK(k_setfsgid((gid_t)-1) == 2001, 54);
    return 0;
}

static int child_keepcaps_and_dumpable(void) {
    CHILD_CHECK(prctl(PR_GET_KEEPCAPS, 0, 0, 0, 0) == 0, 60);
    CHILD_CHECK(prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) == 1, 61);

    errno = 0;
    CHILD_CHECK(prctl(PR_SET_KEEPCAPS, 2, 0, 0, 0) == -1 && errno == EINVAL, 62);
    errno = 0;
    CHILD_CHECK(prctl(PR_SET_DUMPABLE, 2, 0, 0, 0) == -1 && errno == EINVAL, 63);

    CHILD_CHECK(prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0) == 0, 64);
    CHILD_CHECK(prctl(PR_GET_KEEPCAPS, 0, 0, 0, 0) == 1, 65);

    /* Drop root -> non-root while keepcaps=1: dumpable becomes 0, effective=0, permitted kept */
    CHILD_CHECK(k_setuid(1000) == 0, 66);
    CHILD_CHECK(prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) == 0, 67);

    struct cap_hdr hdr = { .version = 0x20080522U, .pid = 0 };
    struct cap_data data[2];
    memset(data, 0, sizeof(data));
    CHILD_CHECK(syscall(SYS_capget, &hdr, data) == 0, 68);
    CHILD_CHECK(data[0].effective == 0U, 69);
    CHILD_CHECK((data[0].permitted & ((1U << 6) | (1U << 7))) == ((1U << 6) | (1U << 7)), 70);

    /* Without CAP_SETUID/CAP_SETGID in effective, setuid(2000) & setgroups fail */
    errno = 0;
    CHILD_CHECK(k_setuid(2000) == -1 && errno == EPERM, 71);
    gid_t g1 = 4444;
    errno = 0;
    CHILD_CHECK(k_setgroups(1, &g1) == -1 && errno == EPERM, 72);

    /* Re-enable CAP_SETGID (bit 6) and CAP_SETUID (bit 7) in effective from permitted */
    data[0].effective = (1U << 6) | (1U << 7);
    data[0].permitted = (1U << 6) | (1U << 7);
    data[0].inheritable = 0U;
    data[1].effective = 0U;
    data[1].permitted = 0U;
    data[1].inheritable = 0U;
    CHILD_CHECK(syscall(SYS_capset, &hdr, data) == 0, 73);

    /* Now as euid=1000 with CAP_SETGID/CAP_SETUID effective, setgroups and setuid(2000) succeed! */
    CHILD_CHECK(k_setgroups(1, &g1) == 0, 74);
    gid_t out_g = 0;
    CHILD_CHECK(k_getgroups(1, &out_g) == 1 && out_g == 4444, 75);
    CHILD_CHECK(k_setuid(2000) == 0, 76);
    uid_t r = 0, e = 0, s = 0;
    CHILD_CHECK(k_getresuid(&r, &e, &s) == 0 && r == 2000 && e == 2000 && s == 2000, 77);

    /* PR_SET_DUMPABLE(1) works */
    CHILD_CHECK(prctl(PR_SET_DUMPABLE, 1, 0, 0, 0) == 0, 78);
    CHILD_CHECK(prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) == 1, 79);
    return 0;
}

static int child_setfsuid_setfsgid_dac(void) {
    /* Seed root-only files on VFS (/tmp) and ext4 (/mnt), plus a world-writable dir on /mnt */
    CHILD_CHECK(mkdir("/mnt/b6_wdir", 0777) == 0, 79);
    CHILD_CHECK(chmod("/mnt/b6_wdir", 0777) == 0, 79);
    int vfd = open("/tmp/b6_root.txt", O_CREAT | O_RDWR | O_TRUNC, 0600);
    CHILD_CHECK(vfd >= 0, 80);
    CHILD_CHECK(write(vfd, "vfs_secret", 10) == 10, 81);
    close(vfd);

    int efd = open("/mnt/b6_root.txt", O_CREAT | O_RDWR | O_TRUNC, 0600);
    CHILD_CHECK(efd >= 0, 82);
    CHILD_CHECK(write(efd, "ext_secret", 10) == 10, 83);
    close(efd);

    /* Query current fsuid/fsgid via -1 */
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 0, 84);
    CHILD_CHECK(k_setfsgid((gid_t)-1) == 0, 85);

    /* Set fsuid=1000, fsgid=2000 while keeping euid=0, egid=0 */
    CHILD_CHECK(k_setfsuid(1000) == 0, 86);
    CHILD_CHECK(k_setfsgid(2000) == 0, 87);
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 1000, 88);
    CHILD_CHECK(k_setfsgid((gid_t)-1) == 2000, 89);
    CHILD_CHECK(geteuid() == 0 && getegid() == 0, 90);

    /* Opening 0600 root:root files MUST fail with EACCES because fsuid=1000 */
    errno = 0;
    CHILD_CHECK(open("/tmp/b6_root.txt", O_RDONLY) == -1 && errno == EACCES, 91);
    errno = 0;
    CHILD_CHECK(open("/mnt/b6_root.txt", O_RDONLY) == -1 && errno == EACCES, 92);

    /* Creating files uses fsuid=1000, fsgid=2000 */
    int cv = open("/tmp/b6_fsuid.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHILD_CHECK(cv >= 0, 93);
    close(cv);
    struct stat st;
    CHILD_CHECK(stat("/tmp/b6_fsuid.txt", &st) == 0 && st.st_uid == 1000 && st.st_gid == 2000, 94);

    int ce = open("/mnt/b6_wdir/b6_fsuid.txt", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHILD_CHECK(ce >= 0, 95);
    close(ce);
    CHILD_CHECK(stat("/mnt/b6_wdir/b6_fsuid.txt", &st) == 0 && st.st_uid == 1000 && st.st_gid == 2000, 96);

    /* Restore fsuid=0, fsgid=0; cleanup */
    CHILD_CHECK(k_setfsuid(0) == 1000, 97);
    CHILD_CHECK(k_setfsgid(0) == 2000, 98);
    CHILD_CHECK(unlink("/tmp/b6_root.txt") == 0 && unlink("/tmp/b6_fsuid.txt") == 0, 99);
    CHILD_CHECK(unlink("/mnt/b6_root.txt") == 0 && unlink("/mnt/b6_wdir/b6_fsuid.txt") == 0 && rmdir("/mnt/b6_wdir") == 0, 100);

    /* Unprivileged setfsuid/setfsgid never returns -EPERM, always returns old value */
    CHILD_CHECK(k_setresgid(2000, 2000, 2001) == 0, 101);
    CHILD_CHECK(k_setresuid(1000, 1000, 1001) == 0, 102);
    CHILD_CHECK(k_setfsuid(9999) == 1000, 103); /* denied silently */
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 1000, 104);
    CHILD_CHECK(k_setfsuid(1001) == 1000, 105); /* allowed (matches suid=1001) */
    CHILD_CHECK(k_setfsuid((uid_t)-1) == 1001, 106);

    CHILD_CHECK(k_setfsgid(9999) == 2000, 107); /* denied silently */
    CHILD_CHECK(k_setfsgid((gid_t)-1) == 2000, 108);
    CHILD_CHECK(k_setfsgid(2001) == 2000, 109); /* allowed (matches sgid=2001) */
    CHILD_CHECK(k_setfsgid((gid_t)-1) == 2001, 110);
    return 0;
}

struct pthread_cred_res {
    int ok;
    uid_t uid;
    gid_t gid;
    int ngroups;
    gid_t g0;
    gid_t g1;
    int vfs_rd_ok;
    int ext_rd_ok;
};

static void *pthread_cred_worker(void *arg) {
    struct pthread_cred_res *res = (struct pthread_cred_res *)arg;
    gid_t gs[16];
    res->uid = geteuid();
    res->gid = getegid();
    res->ngroups = (int)k_getgroups(16, gs);
    res->g0 = (res->ngroups >= 1) ? gs[0] : 0;
    res->g1 = (res->ngroups >= 2) ? gs[1] : 0;

    int fd1 = open("/tmp/b6_grp_dir/secret.txt", O_RDONLY);
    if (fd1 >= 0) {
        char buf[16] = {0};
        res->vfs_rd_ok = (read(fd1, buf, sizeof(buf)) == 5 && memcmp(buf, "vfsok", 5) == 0);
        close(fd1);
    }
    int fd2 = open("/mnt/b6_grp_dir/secret.txt", O_RDONLY);
    if (fd2 >= 0) {
        char buf[16] = {0};
        res->ext_rd_ok = (read(fd2, buf, sizeof(buf)) == 5 && memcmp(buf, "extok", 5) == 0);
        close(fd2);
    }
    res->ok = (res->uid == 1000 && res->gid == 1000 && res->ngroups == 2 &&
               res->g0 == 3001 && res->g1 == 3002 && res->vfs_rd_ok && res->ext_rd_ok);
    return NULL;
}

static int child_supp_groups_no_access(void) {
    CHILD_CHECK(k_setgroups(0, NULL) == 0, 120);
    CHILD_CHECK(k_setgid(1000) == 0 && k_setuid(1000) == 0, 121);
    CHILD_CHECK(k_getgroups(0, NULL) == 0, 122);

    errno = 0;
    CHILD_CHECK(open("/tmp/b6_grp_dir/secret.txt", O_RDONLY) == -1 && errno == EACCES, 123);
    errno = 0;
    CHILD_CHECK(open("/mnt/b6_grp_dir/secret.txt", O_RDONLY) == -1 && errno == EACCES, 124);
    errno = 0;
    CHILD_CHECK(access("/tmp/b6_grp_dir/secret.txt", R_OK) == -1 && errno == EACCES, 125);
    errno = 0;
    CHILD_CHECK(access("/mnt/b6_grp_dir/secret.txt", R_OK) == -1 && errno == EACCES, 126);
    return 0;
}

static int child_supp_groups_with_access(void) {
    /* Validation errors */
    errno = 0;
    CHILD_CHECK(k_setgroups((size_t)-1, NULL) == -1 && errno == EINVAL, 130);
    errno = 0;
    CHILD_CHECK(k_setgroups(17, NULL) == -1 && errno == EINVAL, 131);
    errno = 0;
    CHILD_CHECK(k_setgroups(2, NULL) == -1 && errno == EFAULT, 132);
    gid_t bad[2] = { 3001, 65536 };
    errno = 0;
    CHILD_CHECK(k_setgroups(2, bad) == -1 && errno == EINVAL, 133);

    gid_t list[3] = { 3001, 3002, 3003 };
    CHILD_CHECK(k_setgroups(3, list) == 0, 134);
    CHILD_CHECK(k_getgroups(0, NULL) == 3, 135);
    gid_t small[2];
    errno = 0;
    CHILD_CHECK(k_getgroups(2, small) == -1 && errno == EINVAL, 136);
    errno = 0;
    CHILD_CHECK(k_getgroups(3, NULL) == -1 && errno == EFAULT, 137);
    gid_t out[4] = {0};
    CHILD_CHECK(k_getgroups(4, out) == 3 && out[0] == 3001 && out[1] == 3002 && out[2] == 3003, 138);

    /* Shrink to {3001, 3002} and drop to uid=1000 gid=1000 */
    gid_t two[2] = { 3001, 3002 };
    CHILD_CHECK(k_setgroups(2, two) == 0, 139);
    CHILD_CHECK(k_setgid(1000) == 0 && k_setuid(1000) == 0, 140);

    /* Unprivileged setgroups must fail with EPERM */
    errno = 0;
    CHILD_CHECK(k_setgroups(0, NULL) == -1 && errno == EPERM, 141);
    errno = 0;
    CHILD_CHECK(k_setgroups(1, two) == -1 && errno == EPERM, 142);

    /* Read via supplementary group 3002 on VFS and ext4 */
    int fd1 = open("/tmp/b6_grp_dir/secret.txt", O_RDONLY);
    CHILD_CHECK(fd1 >= 0, 143);
    char b1[16] = {0};
    CHILD_CHECK(read(fd1, b1, sizeof(b1)) == 5 && memcmp(b1, "vfsok", 5) == 0, 144);
    close(fd1);

    int fd2 = open("/mnt/b6_grp_dir/secret.txt", O_RDONLY);
    CHILD_CHECK(fd2 >= 0, 145);
    char b2[16] = {0};
    CHILD_CHECK(read(fd2, b2, sizeof(b2)) == 5 && memcmp(b2, "extok", 5) == 0, 146);
    close(fd2);

    /* Write must fail (mode is 0640) */
    errno = 0;
    CHILD_CHECK(open("/tmp/b6_grp_dir/secret.txt", O_RDWR) == -1 && errno == EACCES, 147);
    errno = 0;
    CHILD_CHECK(open("/mnt/b6_grp_dir/secret.txt", O_RDWR) == -1 && errno == EACCES, 148);
    CHILD_CHECK(access("/tmp/b6_grp_dir/secret.txt", R_OK) == 0, 149);
    CHILD_CHECK(access("/mnt/b6_grp_dir/secret.txt", R_OK) == 0, 150);

    /* Cross-core pthread inheritance of suppGroups + DAC */
    pthread_t th[4];
    struct pthread_cred_res res[4];
    memset(res, 0, sizeof(res));
    for (int i = 0; i < 4; i++) {
        CHILD_CHECK(pthread_create(&th[i], NULL, pthread_cred_worker, &res[i]) == 0, 151);
    }
    for (int i = 0; i < 4; i++) {
        pthread_join(th[i], NULL);
        CHILD_CHECK(res[i].ok == 1, 152);
    }
    return 0;
}

static int test_supp_groups_and_dac(void) {
    /* Create 0710 root:3002 dir and 0640 root:3002 file on VFS and ext4 */
    CHECK(mkdir("/tmp/b6_grp_dir", 0710) == 0, "mkdir /tmp/b6_grp_dir");
    CHECK(chown("/tmp/b6_grp_dir", 0, 3002) == 0, "chown /tmp/b6_grp_dir");
    int f1 = open("/tmp/b6_grp_dir/secret.txt", O_CREAT | O_RDWR | O_TRUNC, 0640);
    CHECK(f1 >= 0, "create /tmp/b6_grp_dir/secret.txt");
    CHECK(write(f1, "vfsok", 5) == 5, "write /tmp/b6_grp_dir/secret.txt");
    close(f1);
    CHECK(chown("/tmp/b6_grp_dir/secret.txt", 0, 3002) == 0, "chown vfs secret");

    CHECK(mkdir("/mnt/b6_grp_dir", 0710) == 0, "mkdir /mnt/b6_grp_dir");
    CHECK(chown("/mnt/b6_grp_dir", 0, 3002) == 0, "chown /mnt/b6_grp_dir");
    int f2 = open("/mnt/b6_grp_dir/secret.txt", O_CREAT | O_RDWR | O_TRUNC, 0640);
    CHECK(f2 >= 0, "create /mnt/b6_grp_dir/secret.txt");
    CHECK(write(f2, "extok", 5) == 5, "write /mnt/b6_grp_dir/secret.txt");
    close(f2);
    CHECK(chown("/mnt/b6_grp_dir/secret.txt", 0, 3002) == 0, "chown ext4 secret");

    CHECK(run_in_child(child_supp_groups_no_access) == 0, "supp groups no access");
    CHECK(run_in_child(child_supp_groups_with_access) == 0, "supp groups with access + pthread");

    CHECK(unlink("/tmp/b6_grp_dir/secret.txt") == 0, "unlink vfs secret");
    CHECK(rmdir("/tmp/b6_grp_dir") == 0, "rmdir vfs grp dir");
    CHECK(unlink("/mnt/b6_grp_dir/secret.txt") == 0, "unlink ext4 secret");
    CHECK(rmdir("/mnt/b6_grp_dir") == 0, "rmdir ext4 grp dir");
    return 0;
}

static int test_signal_perm_creds(void) {
    int p1[2], p2[2];
    CHECK(pipe(p1) == 0 && pipe(p2) == 0, "pipes for signal test");

    pid_t pid_a = fork();
    CHECK(pid_a >= 0, "fork pid_a");
    if (pid_a == 0) {
        close(p1[1]);
        CHILD_CHECK(k_setuid(1000) == 0, 160);
        char c;
        (void)read(p1[0], &c, 1);
        close(p1[0]);
        _exit(0);
    }

    pid_t pid_b = fork();
    CHECK(pid_b >= 0, "fork pid_b");
    if (pid_b == 0) {
        close(p1[0]); close(p1[1]);
        close(p2[0]); close(p2[1]);
        /* Child B as uid=1001 cannot signal uid=1000 (pid_a) or uid=0 (parent) */
        CHILD_CHECK(k_setuid(1001) == 0, 161);
        errno = 0;
        CHILD_CHECK(kill(pid_a, 0) == -1 && errno == EPERM, 162);
        errno = 0;
        CHILD_CHECK(kill(getppid(), 0) == -1 && errno == EPERM, 163);
        _exit(0);
    }

    pid_t pid_c = fork();
    CHECK(pid_c >= 0, "fork pid_c");
    if (pid_c == 0) {
        close(p1[0]); close(p1[1]);
        close(p2[0]); close(p2[1]);
        /* Child C has ruid=1000, euid=1002 -> callerUid == pid_a.uid -> allowed */
        CHILD_CHECK(k_setresuid(1000, 1002, 1002) == 0, 164);
        CHILD_CHECK(kill(pid_a, 0) == 0, 165);
        _exit(0);
    }

    int st_b = 0, st_c = 0, st_a = 0;
    CHECK(waitpid(pid_b, &st_b, 0) == pid_b && WIFEXITED(st_b) && WEXITSTATUS(st_b) == 0, "pid_b signal perm");
    CHECK(waitpid(pid_c, &st_c, 0) == pid_c && WIFEXITED(st_c) && WEXITSTATUS(st_c) == 0, "pid_c signal perm");
    close(p1[0]);
    CHECK(write(p1[1], "x", 1) == 1, "release pid_a");
    close(p1[1]);
    close(p2[0]); close(p2[1]);
    CHECK(waitpid(pid_a, &st_a, 0) == pid_a && WIFEXITED(st_a) && WEXITSTATUS(st_a) == 0, "pid_a exit");
    return 0;
}

static int test_execve_creds(const char *self_path) {
    pid_t pid = fork();
    CHECK(pid >= 0, "fork for execve");
    if (pid == 0) {
        gid_t gs[2] = { 3010, 3020 };
        CHILD_CHECK(k_setgroups(2, gs) == 0, 170);
        CHILD_CHECK(prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0) == 0, 171);
        CHILD_CHECK(prctl(PR_SET_DUMPABLE, 0, 0, 0, 0) == 0, 172);
        CHILD_CHECK(k_setgid(1000) == 0 && k_setuid(1000) == 0, 173);
        char *argv[] = { (char *)self_path, "--check-exec-creds", NULL };
        char *envp[] = { NULL };
        execve(self_path, argv, envp);
        _exit(174);
    }
    int st = 0;
    CHECK(waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 0, "execve creds child");
    return 0;
}

static int check_exec_creds_main(void) {
    /* keepcaps must be cleared on execve; dumpable reset to 1; suppGroups & uid/gid preserved */
    CHILD_CHECK(getuid() == 1000 && geteuid() == 1000, 180);
    CHILD_CHECK(getgid() == 1000 && getegid() == 1000, 181);
    CHILD_CHECK(prctl(PR_GET_KEEPCAPS, 0, 0, 0, 0) == 0, 182);
    CHILD_CHECK(prctl(PR_GET_DUMPABLE, 0, 0, 0, 0) == 1, 183);
    gid_t gs[4] = {0};
    CHILD_CHECK(k_getgroups(4, gs) == 2 && gs[0] == 3010 && gs[1] == 3020, 184);
    return 0;
}

static int child_leak_iter(void) {
    gid_t gs[4] = { 3001, 3002, 3003, 3004 };
    CHILD_CHECK(k_setgroups(4, gs) == 0, 190);
    CHILD_CHECK(prctl(PR_SET_KEEPCAPS, 1, 0, 0, 0) == 0, 191);
    CHILD_CHECK(k_setfsuid(1000) == 0, 192);
    CHILD_CHECK(k_setfsgid(2000) == 0, 193);
    CHILD_CHECK(k_setgid(1000) == 0 && k_setuid(1000) == 0, 194);
    return 0;
}

static int test_zero_frame_leak(void) {
    /* Warm up once then verify loop causes zero frame leaks */
    CHECK(run_in_child(child_leak_iter) == 0, "warmup leak iter");
    long before = read_core0_live_pages();
    for (int i = 0; i < 20; i++) {
        CHECK(run_in_child(child_leak_iter) == 0, "leak loop iter");
    }
    long after = read_core0_live_pages();
    CHECK(before > 0 && after <= before, "zero PMM frame leak across credAux/taskAux lifecycle");
    printf("PASS: zero live_pages leak (before=%ld after=%ld)\n", before, after);
    return 0;
}

int main(int argc, char **argv) {
    if (argc >= 2 && strcmp(argv[1], "--check-exec-creds") == 0) {
        return check_exec_creds_main();
    }
    CHECK(run_in_child(child_uid_transitions) == 0, "uid transitions");
    printf("PASS: setuid/setreuid/setresuid transitions, -1 sentinels, saved-set-UID, EINVAL/EPERM\n");

    CHECK(run_in_child(child_gid_transitions) == 0, "gid transitions");
    printf("PASS: setgid/setregid/setresgid transitions, -1 sentinels, saved-set-GID, EINVAL/EPERM\n");

    CHECK(run_in_child(child_keepcaps_and_dumpable) == 0, "keepcaps + dumpable + capset");
    printf("PASS: PR_SET_KEEPCAPS/PR_GET_KEEPCAPS, PR_SET_DUMPABLE/PR_GET_DUMPABLE, capset\n");

    CHECK(run_in_child(child_setfsuid_setfsgid_dac) == 0, "setfsuid/setfsgid DAC");
    printf("PASS: setfsuid/setfsgid (query -1, VFS+ext4 DAC, unpriv silent denial)\n");

    if (test_supp_groups_and_dac() != 0) return 1;
    printf("PASS: setgroups/getgroups + VFS/ext4 supplementary group DAC + cross-core pthread\n");

    if (test_signal_perm_creds() != 0) return 1;
    printf("PASS: signal permission checks after setuid/setresuid\n");

    if (test_execve_creds(argv[0]) != 0) return 1;
    printf("PASS: execve clears PR_SET_KEEPCAPS, resets dumpable, preserves suppGroups\n");

    if (test_zero_frame_leak() != 0) return 1;

    printf("BUNDLE6_ALL_PASS\n");
    return 0;
}
"""


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexkernel-bundle6-") as tmp:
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

        c_path = tmpdir / "bundle6_test.c"
        bin_path = tmpdir / "bundle6_test"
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

        print("[Bundle 6] Running 4-core KVM tests via lexkernel-run...")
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

        for bad in (
            "-ENOSYS sysno=105", "-ENOSYS sysno=106", "-ENOSYS sysno=113",
            "-ENOSYS sysno=114", "-ENOSYS sysno=115", "-ENOSYS sysno=116",
            "-ENOSYS sysno=117", "-ENOSYS sysno=119", "-ENOSYS sysno=122",
            "-ENOSYS sysno=123",
        ):
            if bad in run_res.stdout or bad in run_res.stderr:
                print(f"FAIL: unexpected {bad} in output", file=sys.stderr)
                return 1

        required = [
            "PASS: setuid/setreuid/setresuid transitions, -1 sentinels, saved-set-UID, EINVAL/EPERM",
            "PASS: setgid/setregid/setresgid transitions, -1 sentinels, saved-set-GID, EINVAL/EPERM",
            "PASS: PR_SET_KEEPCAPS/PR_GET_KEEPCAPS, PR_SET_DUMPABLE/PR_GET_DUMPABLE, capset",
            "PASS: setfsuid/setfsgid (query -1, VFS+ext4 DAC, unpriv silent denial)",
            "PASS: setgroups/getgroups + VFS/ext4 supplementary group DAC + cross-core pthread",
            "PASS: signal permission checks after setuid/setresuid",
            "PASS: execve clears PR_SET_KEEPCAPS, resets dumpable, preserves suppGroups",
            "PASS: zero live_pages leak",
            "BUNDLE6_ALL_PASS",
        ]
        for marker in required:
            if marker not in run_res.stdout:
                print(f"Missing expected marker {marker!r}", file=sys.stderr)
                print(run_res.stderr, file=sys.stderr)
                return 1
        print("[Bundle 6] ALL PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
