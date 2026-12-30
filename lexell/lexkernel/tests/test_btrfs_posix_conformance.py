#!/usr/bin/env python3
"""Wave 3 Btrfs & LexFS v5 POSIX / Subvolume-Boundary / Multi-UID DAC Conformance Suite.

100% clean-room Apache-2.0 `pjdfstest`-class POSIX filesystem conformance suite
(`test_btrfs_posix_conformance.py`), compiled as a static C binary (`musl-gcc -static -O2
-Wall -Wextra`) and executed inside live 2-vCPU QEMU/KVM across BOTH:
  1. `lexkernel-run --cpus 2 --mem 512M --fs btrfs --fsck`
     (all 7 sections, 280+ distinct assertions, verifying `BTRFS_SUPER_MAGIC = 0x9123683e`
      + post-shutdown `/usr/bin/btrfs check --readonly == 0`)
  2. `lexkernel-run --cpus 2 --mem 512M --fs ext4 --fsck`
     (all portable POSIX sections 1..6, 220+ distinct assertions, verifying
      `EXT4_SUPER_MAGIC = 0xef53` + post-shutdown `e2fsck -fn == 0`)

Sections covered:
  - Section 1: `open` / `openat` / `openat2` (`RESOLVE_*`), dangling symlink `O_CREAT` vs
               `O_EXCL`/`O_NOFOLLOW`, trailing slashes, 255/256-byte names, 40-hop `ELOOP`,
               and Btrfs `RESOLVE_NO_XDEV` across subvolume boundaries.
  - Section 2: `chmod` / `chown`, `setgroups` supplementary GIDs, Owner > Group > Other
               negative DAC precedence, `S_ISUID`/`S_ISGID` privilege-bit clearing on
               `chown` / non-root `write` / non-root `truncate` / `O_TRUNC`, and `02777`
               `S_ISGID` directory group inheritance (+ `CVE-2018-13405` strip).
  - Section 3: Sticky-bit (`01777`) multi-user matrix (`unlink`, `rmdir`, `rename`,
               target-overwrite `rename`, and `RENAME_EXCHANGE` across UIDs `0/1000/2000/3000`).
  - Section 4: `rename` / `renameat2` (`RENAME_NOREPLACE`, cross-directory `RENAME_EXCHANGE`
               between regular file and non-empty directory + `d_type` + `fchdir`/`getcwd`/`..`,
               hardlink same-inode POSIX no-op, descendant loop `EINVAL`, trailing slashes,
               and Btrfs cross-subvolume `EXDEV` & subvol `rmdir` `EBUSY`).
  - Section 5: `link` / `linkat` (`AT_SYMLINK_FOLLOW` & protected-hardlinks DAC), `unlink`,
               `symlink` / `readlink` (4095-byte round-trip), `mkdir` / `rmdir`, and
               `mknod` / `mkfifo` (`S_IFIFO`, `S_IFCHR`, `S_IFBLK` + extended `makedev` via
               `stat` & `statx`, `ENXIO` vs `O_PATH`, `S_IFSOCK`).
  - Section 6: `utimensat` / `futimens` (`UTIME_OMIT`, `UTIME_NOW`, explicit nanosecond
               timestamps across owner/non-owner `0400` vs `0666`, `AT_SYMLINK_NOFOLLOW`) and
               Extended Attributes (`user.*`, `XATTR_CREATE`/`XATTR_REPLACE`, `ERANGE`,
               symlink `lsetxattr`/`lgetxattr`, and `trusted.*` root-only filtering).
  - Section 7: Btrfs CoW `FICLONE` / `FICLONERANGE` / Subvolume & `RO`-Snapshot Errno & DAC
               Matrix (`EBADF`, `EINVAL`, `EISDIR`, `EROFS`, unaligned vs tail-EOF subrange
               clones, intra-file non-overlapping vs overlapping clones, and cross-subvolume
               `RO`-snapshot -> `RW`-file zero-copy clones).
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(
    os.environ.get("LEXELLC")
    or os.environ.get("LXLC")
    or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc")
)
LXL_LIB = REPO_ROOT / "lexell" / "lib"
BTRFS_DIR = KERNEL_POC / "userspace" / "btrfs"
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"


POSIX_CONFORMANCE_C = r"""
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_openat2
#define SYS_openat2 437
#endif
#ifndef SYS_renameat2
#define SYS_renameat2 316
#endif
#ifndef SYS_statx
#define SYS_statx 332
#endif

#ifndef RESOLVE_NO_XDEV
#define RESOLVE_NO_XDEV       0x01ULL
#define RESOLVE_NO_MAGICLINKS 0x02ULL
#define RESOLVE_NO_SYMLINKS   0x04ULL
#define RESOLVE_BENEATH       0x08ULL
#define RESOLVE_IN_ROOT       0x10ULL
#endif

#ifndef RENAME_NOREPLACE
#define RENAME_NOREPLACE (1U << 0)
#endif
#ifndef RENAME_EXCHANGE
#define RENAME_EXCHANGE  (1U << 1)
#endif

#ifndef XATTR_CREATE
#define XATTR_CREATE  1
#define XATTR_REPLACE 2
#endif

#define BTRFS_SUPER_MAGIC_VAL 0x9123683eULL
#define EXT4_SUPER_MAGIC_VAL  0xef53ULL

#define FICLONE_IOCTL                    0x40049409UL
#define FICLONERANGE_IOCTL               0x4020940dUL
#define BTRFS_IOC_SYNC_IOCTL             0x00009408UL
#define BTRFS_IOC_SNAP_CREATE_V2_IOCTL   0x50009417UL
#define BTRFS_IOC_SUBVOL_CREATE_V2_IOCTL 0x50009418UL
#define BTRFS_SUBVOL_RDONLY_FLAG         (1ULL << 1)

struct open_how_abi {
    uint64_t flags;
    uint64_t mode;
    uint64_t resolve;
};

struct file_clone_range_abi {
    int64_t  src_fd;
    uint64_t src_offset;
    uint64_t src_length;
    uint64_t dest_offset;
};

struct btrfs_ioctl_vol_args_v2_abi {
    int64_t  fd;
    uint64_t transid;
    uint64_t flags;
    uint64_t unused[4];
    char     name[4039 + 1];
};

struct statx_timestamp_abi {
    int64_t  tv_sec;
    uint32_t tv_nsec;
    int32_t  pad;
};

struct statx_abi {
    uint32_t stx_mask;
    uint32_t stx_blksize;
    uint64_t stx_attributes;
    uint32_t stx_nlink;
    uint32_t stx_uid;
    uint32_t stx_gid;
    uint16_t stx_mode;
    uint16_t pad1;
    uint64_t stx_ino;
    uint64_t stx_size;
    uint64_t stx_blocks;
    uint64_t stx_attributes_mask;
    struct statx_timestamp_abi stx_atime;
    struct statx_timestamp_abi stx_btime;
    struct statx_timestamp_abi stx_ctime;
    struct statx_timestamp_abi stx_mtime;
    uint32_t stx_rdev_major;
    uint32_t stx_rdev_minor;
    uint32_t stx_dev_major;
    uint32_t stx_dev_minor;
    uint64_t spare[14];
};

struct shared_stats {
    uint32_t cur_section;
    uint32_t sec_passed[8];
    uint32_t total_passed;
    uint32_t total_failed;
};

static struct shared_stats *g_stats = NULL;
static int g_is_btrfs = 0;
static char g_big_sym_in[4100];
static char g_big_sym_out[4100];
static struct btrfs_ioctl_vol_args_v2_abi g_vol_args;
static uint8_t g_io_buf_a[16384];
static uint8_t g_io_buf_b[16384];

static void note_pass(void) {
    uint32_t s = g_stats->cur_section;
    if (s < 8) __sync_fetch_and_add(&g_stats->sec_passed[s], 1);
    __sync_fetch_and_add(&g_stats->total_passed, 1);
}

static void note_fail(int line, const char *expr, long got, long exp, int eno) {
    __sync_fetch_and_add(&g_stats->total_failed, 1);
    fprintf(stderr, "[FAIL sec=%u line=%d] %s (got=%ld, exp=%ld, errno=%d: %s)\n",
            g_stats->cur_section, line, expr, got, exp, eno, strerror(eno));
}

#define CHECK_TRUE(cond) do { \
    if (cond) { note_pass(); } \
    else { note_fail(__LINE__, #cond, 0, 1, errno); } \
} while (0)

#define CHECK_EQ(got_expr, exp_expr) do { \
    long _g = (long)(got_expr); \
    long _e = (long)(exp_expr); \
    if (_g == _e) { note_pass(); } \
    else { note_fail(__LINE__, #got_expr " == " #exp_expr, _g, _e, errno); } \
} while (0)

#define CHECK_OK(call_expr) do { \
    errno = 0; \
    long _rc = (long)(call_expr); \
    if (_rc >= 0) { note_pass(); } \
    else { note_fail(__LINE__, #call_expr, _rc, 0, errno); } \
} while (0)

#define CHECK_ERRNO(call_expr, want_errno) do { \
    errno = 0; \
    long _rc = (long)(call_expr); \
    int _en = errno; \
    if (_rc == -1 && _en == (want_errno)) { note_pass(); } \
    else { note_fail(__LINE__, #call_expr " -> " #want_errno, _rc == -1 ? _en : _rc, (want_errno), _en); } \
} while (0)

#define CHECK_ERRNO2(call_expr, e1, e2) do { \
    errno = 0; \
    long _rc = (long)(call_expr); \
    int _en = errno; \
    if (_rc == -1 && (_en == (e1) || _en == (e2))) { note_pass(); } \
    else { note_fail(__LINE__, #call_expr " -> " #e1 "|" #e2, _rc == -1 ? _en : _rc, (e1), _en); } \
} while (0)

static int sys_openat2(int dfd, const char *path, uint64_t flags, uint64_t mode, uint64_t resolve) {
    struct open_how_abi how;
    memset(&how, 0, sizeof(how));
    how.flags = flags;
    how.mode = mode;
    how.resolve = resolve;
    return (int)syscall(SYS_openat2, dfd, path, &how, sizeof(how));
}

static int sys_renameat2(int odfd, const char *opath, int ndfd, const char *npath, unsigned int flags) {
    return (int)syscall(SYS_renameat2, odfd, opath, ndfd, npath, flags);
}

static int create_small_file(const char *path, mode_t mode, const char *content) {
    int fd = open(path, O_RDWR | O_CREAT | O_TRUNC, mode);
    if (fd < 0) return -1;
    if (content && content[0]) {
        size_t l = strlen(content);
        if (write(fd, content, l) != (ssize_t)l) {
            close(fd);
            return -1;
        }
    }
    close(fd);
    return 0;
}

static int btrfs_create_subvol(const char *parent_dir, const char *name, int ro) {
    int dfd = open(parent_dir, O_RDONLY | O_DIRECTORY);
    if (dfd < 0) return -1;
    memset(&g_vol_args, 0, sizeof(g_vol_args));
    if (ro) g_vol_args.flags = BTRFS_SUBVOL_RDONLY_FLAG;
    strncpy(g_vol_args.name, name, sizeof(g_vol_args.name) - 1);
    int rc = ioctl(dfd, BTRFS_IOC_SUBVOL_CREATE_V2_IOCTL, &g_vol_args);
    int saved = errno;
    close(dfd);
    errno = saved;
    return rc;
}

static int btrfs_create_snap(const char *src_subvol, const char *dst_parent, const char *name, int ro) {
    int sfd = open(src_subvol, O_RDONLY | O_DIRECTORY);
    if (sfd < 0) return -1;
    int dfd = open(dst_parent, O_RDONLY | O_DIRECTORY);
    if (dfd < 0) {
        int sv = errno;
        close(sfd);
        errno = sv;
        return -1;
    }
    memset(&g_vol_args, 0, sizeof(g_vol_args));
    g_vol_args.fd = sfd;
    if (ro) g_vol_args.flags = BTRFS_SUBVOL_RDONLY_FLAG;
    strncpy(g_vol_args.name, name, sizeof(g_vol_args.name) - 1);
    int rc = ioctl(dfd, BTRFS_IOC_SNAP_CREATE_V2_IOCTL, &g_vol_args);
    int saved = errno;
    close(dfd);
    close(sfd);
    errno = saved;
    return rc;
}

typedef void (*cred_worker_fn)(void *arg);

static void run_as_creds(
    uid_t uid,
    gid_t gid,
    const gid_t *groups,
    size_t ngroups,
    cred_worker_fn fn,
    void *arg
) {
    uint32_t fails_before = g_stats->total_failed;
    pid_t pid = fork();
    if (pid < 0) {
        note_fail(__LINE__, "fork() in run_as_creds", -1, 0, errno);
        return;
    }
    if (pid == 0) {
        umask(0);
        if (setgroups(ngroups, groups) != 0) {
            note_fail(__LINE__, "setgroups", -1, 0, errno);
            _exit(2);
        }
        if (setresgid(gid, gid, gid) != 0) {
            note_fail(__LINE__, "setresgid", -1, 0, errno);
            _exit(2);
        }
        if (setresuid(uid, uid, uid) != 0) {
            note_fail(__LINE__, "setresuid", -1, 0, errno);
            _exit(2);
        }
        fn(arg);
        _exit(g_stats->total_failed > fails_before ? 1 : 0);
    }
    int status = 0;
    CHECK_EQ(waitpid(pid, &status, 0), pid);
    CHECK_TRUE(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

/* =========================================================================
 * SECTION 1: open / openat / openat2 (RESOLVE_*) & Path Edge Cases
 * ========================================================================= */
static void run_section_1(void) {
    g_stats->cur_section = 1;
    CHECK_OK(mkdir("/mnt/sec1", 0755));
    CHECK_OK(mkdir("/mnt/sec1/sub", 0755));
    CHECK_OK(create_small_file("/mnt/sec1/existing.txt", 0644, "hello"));

    /* O_CREAT | O_EXCL on existing file, existing dir, and dangling symlink */
    CHECK_ERRNO(open("/mnt/sec1/existing.txt", O_CREAT | O_EXCL | O_RDWR, 0644), EEXIST);
    CHECK_ERRNO(open("/mnt/sec1/sub", O_CREAT | O_EXCL | O_RDONLY, 0644), EEXIST);
    CHECK_OK(symlink("excl_must_not_create.txt", "/mnt/sec1/dangle_excl"));
    CHECK_ERRNO(open("/mnt/sec1/dangle_excl", O_CREAT | O_EXCL | O_RDWR, 0644), EEXIST);
    struct stat st;
    CHECK_ERRNO(lstat("/mnt/sec1/excl_must_not_create.txt", &st), ENOENT);

    /* O_CREAT (no O_EXCL, no O_NOFOLLOW) on dangling relative, parent-relative, chained & /mnt/... symlinks */
    CHECK_OK(symlink("created_via_rel.txt", "/mnt/sec1/dangle_rel"));
    int fd = open("/mnt/sec1/dangle_rel", O_CREAT | O_RDWR, 0640);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) {
        CHECK_EQ(write(fd, "rel-ok", 6), 6);
        close(fd);
    }
    CHECK_OK(stat("/mnt/sec1/created_via_rel.txt", &st));
    CHECK_EQ(st.st_size, 6);
    CHECK_EQ(st.st_mode & 0777, 0640);

    CHECK_OK(symlink("../created_via_up.txt", "/mnt/sec1/sub/dangle_up"));
    fd = open("/mnt/sec1/sub/dangle_up", O_CREAT | O_RDWR, 0600);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) {
        CHECK_EQ(write(fd, "up-ok", 5), 5);
        close(fd);
    }
    CHECK_OK(stat("/mnt/sec1/created_via_up.txt", &st));
    CHECK_EQ(st.st_size, 5);

    CHECK_OK(symlink("chain_hop2", "/mnt/sec1/chain_hop1"));
    CHECK_OK(symlink("created_via_chain.txt", "/mnt/sec1/chain_hop2"));
    fd = open("/mnt/sec1/chain_hop1", O_CREAT | O_RDWR, 0644);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(stat("/mnt/sec1/created_via_chain.txt", &st));

    CHECK_OK(symlink("/mnt/sec1/created_via_abs.txt", "/mnt/sec1/dangle_abs"));
    fd = open("/mnt/sec1/dangle_abs", O_CREAT | O_RDWR, 0644);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(stat("/mnt/sec1/created_via_abs.txt", &st));

    /* Dangling symlink errors: missing intermediate dir -> ENOENT, O_NOFOLLOW -> ELOOP, trailing slash -> EISDIR */
    CHECK_OK(symlink("missing_parent_dir/nope.txt", "/mnt/sec1/dangle_nopar"));
    CHECK_ERRNO(open("/mnt/sec1/dangle_nopar", O_CREAT | O_RDWR, 0644), ENOENT);
    CHECK_ERRNO(open("/mnt/sec1/dangle_nopar", O_CREAT | O_NOFOLLOW | O_RDWR, 0644), ELOOP);
    CHECK_OK(symlink("slash_target/", "/mnt/sec1/dangle_slash"));
    CHECK_ERRNO(open("/mnt/sec1/dangle_slash", O_CREAT | O_RDWR, 0644), EISDIR);

    /* O_DIRECTORY, directory write rejection, and trailing slashes */
    CHECK_ERRNO(open("/mnt/sec1/existing.txt", O_RDONLY | O_DIRECTORY), ENOTDIR);
    CHECK_OK(symlink("existing.txt", "/mnt/sec1/sym_to_file"));
    CHECK_ERRNO(open("/mnt/sec1/sym_to_file", O_RDONLY | O_DIRECTORY), ENOTDIR);
    CHECK_OK(symlink("sub", "/mnt/sec1/sym_to_dir"));
    fd = open("/mnt/sec1/sym_to_dir", O_RDONLY | O_DIRECTORY);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);

    CHECK_ERRNO(open("/mnt/sec1/sub", O_WRONLY), EISDIR);
    CHECK_ERRNO(open("/mnt/sec1/sub", O_RDWR), EISDIR);
    CHECK_ERRNO(open("/mnt/sec1/existing.txt/", O_RDONLY), ENOTDIR);
    CHECK_ERRNO(stat("/mnt/sec1/existing.txt/", &st), ENOTDIR);
    CHECK_ERRNO(open("/mnt/sec1/no_such_file/", O_RDONLY), ENOENT);
    CHECK_ERRNO(open("/mnt/sec1/new_with_slash/", O_CREAT | O_RDWR, 0644), EISDIR);

    /* 255-byte name succeeds; 256-byte name -> ENAMETOOLONG */
    char name255[256];
    char name256[257];
    memset(name255, 'a', 255);
    name255[255] = '\0';
    memset(name256, 'b', 256);
    name256[256] = '\0';

    int sec1_dfd = open("/mnt/sec1", O_RDONLY | O_DIRECTORY);
    CHECK_TRUE(sec1_dfd >= 0);
    fd = openat(sec1_dfd, name255, O_CREAT | O_EXCL | O_RDWR, 0644);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(fstatat(sec1_dfd, name255, &st, 0));
    CHECK_OK(unlinkat(sec1_dfd, name255, 0));
    CHECK_ERRNO(openat(sec1_dfd, name256, O_CREAT | O_RDWR, 0644), ENAMETOOLONG);
    CHECK_ERRNO(fstatat(sec1_dfd, name256, &st, 0), ENAMETOOLONG);

    /* 40-hop symlink chain & 2-node symlink cycle -> ELOOP */
    for (int i = 0; i < 40; i++) {
        char link_nm[32], next_nm[32];
        snprintf(link_nm, sizeof(link_nm), "hop_%d", i);
        if (i == 39) snprintf(next_nm, sizeof(next_nm), "existing.txt");
        else snprintf(next_nm, sizeof(next_nm), "hop_%d", i + 1);
        CHECK_OK(symlinkat(next_nm, sec1_dfd, link_nm));
    }
    CHECK_ERRNO(openat(sec1_dfd, "hop_0", O_RDONLY), ELOOP);
    CHECK_ERRNO(openat(sec1_dfd, "hop_0", O_CREAT | O_RDWR, 0644), ELOOP);
    CHECK_OK(symlinkat("cyc_b", sec1_dfd, "cyc_a"));
    CHECK_OK(symlinkat("cyc_a", sec1_dfd, "cyc_b"));
    CHECK_ERRNO(openat(sec1_dfd, "cyc_a", O_RDONLY), ELOOP);
    CHECK_OK(fstatat(sec1_dfd, "cyc_a", &st, AT_SYMLINK_NOFOLLOW));
    CHECK_TRUE(S_ISLNK(st.st_mode));

    /* openat2: RESOLVE_NO_SYMLINKS, RESOLVE_BENEATH, RESOLVE_IN_ROOT */
    struct open_how_abi bad_how = {0, 0, 0};
    CHECK_ERRNO(syscall(SYS_openat2, sec1_dfd, "existing.txt", &bad_how, 8), EINVAL);
    CHECK_ERRNO(sys_openat2(sec1_dfd, "existing.txt", O_RDONLY, 0, 0x800000ULL), EINVAL);

    CHECK_ERRNO(sys_openat2(sec1_dfd, "sym_to_file", O_RDONLY, 0, RESOLVE_NO_SYMLINKS), ELOOP);
    CHECK_OK(create_small_file("/mnt/sec1/sub/inner.txt", 0644, "inner"));
    CHECK_ERRNO(sys_openat2(sec1_dfd, "sym_to_dir/inner.txt", O_RDONLY, 0, RESOLVE_NO_SYMLINKS), ELOOP);
    fd = sys_openat2(sec1_dfd, "sub/inner.txt", O_RDONLY, 0, RESOLVE_NO_SYMLINKS);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);

    int sub_dfd = open("/mnt/sec1/sub", O_RDONLY | O_DIRECTORY);
    CHECK_TRUE(sub_dfd >= 0);
    CHECK_ERRNO(sys_openat2(sub_dfd, "../existing.txt", O_RDONLY, 0, RESOLVE_BENEATH), EXDEV);
    CHECK_ERRNO(sys_openat2(sub_dfd, "dangle_up", O_CREAT | O_RDWR, 0644, RESOLVE_BENEATH), EXDEV);
    CHECK_OK(symlink("/mnt/sec1/existing.txt", "/mnt/sec1/sub/abs_out"));
    CHECK_ERRNO(sys_openat2(sub_dfd, "abs_out", O_RDONLY, 0, RESOLVE_BENEATH), EXDEV);
    fd = sys_openat2(sec1_dfd, "sub/../existing.txt", O_RDONLY, 0, RESOLVE_BENEATH);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);

    CHECK_OK(symlink("/inner.txt", "/mnt/sec1/sub/inroot_sym"));
    fd = sys_openat2(sub_dfd, "../../../../inner.txt", O_RDONLY, 0, RESOLVE_IN_ROOT);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    fd = sys_openat2(sub_dfd, "inroot_sym", O_RDONLY, 0, RESOLVE_IN_ROOT);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(symlink("/inroot_created.txt", "/mnt/sec1/sub/inroot_dangle"));
    fd = sys_openat2(sub_dfd, "inroot_dangle", O_CREAT | O_RDWR, 0644, RESOLVE_IN_ROOT);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(stat("/mnt/sec1/sub/inroot_created.txt", &st));

    /* Btrfs-specific RESOLVE_NO_XDEV across subvolume st_dev boundary */
    if (g_is_btrfs) {
        CHECK_OK(btrfs_create_subvol("/mnt/sec1", "@sub_s1", 0));
        CHECK_OK(create_small_file("/mnt/sec1/@sub_s1/subfile.txt", 0644, "subvol-data"));
        struct stat st_root, st_sub;
        CHECK_OK(stat("/mnt/sec1", &st_root));
        CHECK_OK(stat("/mnt/sec1/@sub_s1", &st_sub));
        CHECK_TRUE(st_root.st_dev != st_sub.st_dev);

        CHECK_ERRNO(sys_openat2(sec1_dfd, "@sub_s1", O_RDONLY, 0, RESOLVE_NO_XDEV), EXDEV);
        CHECK_ERRNO(sys_openat2(sec1_dfd, "@sub_s1/subfile.txt", O_RDONLY, 0, RESOLVE_NO_XDEV), EXDEV);
        CHECK_ERRNO(sys_openat2(sec1_dfd, "@sub_s1/new_cross.txt", O_CREAT | O_RDWR, 0644, RESOLVE_NO_XDEV), EXDEV);

        int sv_dfd = open("/mnt/sec1/@sub_s1", O_RDONLY | O_DIRECTORY);
        CHECK_TRUE(sv_dfd >= 0);
        fd = sys_openat2(sv_dfd, "subfile.txt", O_RDONLY, 0, RESOLVE_NO_XDEV);
        CHECK_TRUE(fd >= 0);
        if (fd >= 0) close(fd);
        fd = sys_openat2(sv_dfd, "new_same_subvol.txt", O_CREAT | O_RDWR, 0644, RESOLVE_NO_XDEV);
        CHECK_TRUE(fd >= 0);
        if (fd >= 0) close(fd);
        CHECK_ERRNO(sys_openat2(sv_dfd, "../existing.txt", O_RDONLY, 0, RESOLVE_NO_XDEV), EXDEV);
        close(sv_dfd);
    }

    close(sub_dfd);
    close(sec1_dfd);
}

/* =========================================================================
 * SECTION 2: chmod / chown / SuppGIDs / S_ISUID & S_ISGID Clearing & Inheritance
 * ========================================================================= */
static void sec2_supp_with_2002(void *arg) {
    (void)arg;
    int fd = open("/mnt/sec2/grp_0040", O_RDONLY);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
    CHECK_OK(access("/mnt/sec2/grp_0040", R_OK));
    CHECK_ERRNO(open("/mnt/sec2/grp_0040", O_RDWR), EACCES);
    /* Negative group precedence: 0404 (r-----r--) denies group member 2002! */
    CHECK_ERRNO(open("/mnt/sec2/neg_grp_0404", O_RDONLY), EACCES);
}

static void sec2_supp_without_2002(void *arg) {
    (void)arg;
    CHECK_ERRNO(open("/mnt/sec2/grp_0040", O_RDONLY), EACCES);
    CHECK_ERRNO(access("/mnt/sec2/grp_0040", R_OK), EACCES);
    /* Non-owner, non-group 2002 matches OTHER 'r' on 0404! */
    int fd = open("/mnt/sec2/neg_grp_0404", O_RDONLY);
    CHECK_TRUE(fd >= 0);
    if (fd >= 0) close(fd);
}

static void sec2_owner_1000_worker(void *arg) {
    (void)arg;
    struct stat st;
    /* Negative owner precedence: 0044 (----r--r--) denies owner 1000 even when in group 2002! */
    CHECK_ERRNO(open("/mnt/sec2/neg_own_0044", O_RDONLY), EACCES);

    /* Non-root owner chown to supp group 2002 and back to 1000 succeeds; foreign group/uid -> EPERM */
    CHECK_OK(chown("/mnt/sec2/own_chown", (uid_t)-1, 2002));
    CHECK_OK(stat("/mnt/sec2/own_chown", &st));
    CHECK_EQ(st.st_gid, 2002);
    /* S_ISUID + S_ISGID (with S_IXGRP) on 06755 must have been cleared by owner chown! */
    CHECK_EQ(st.st_mode & 07777, 0755);

    CHECK_OK(chown("/mnt/sec2/own_chown", 1000, 1000));
    CHECK_OK(stat("/mnt/sec2/own_chown", &st));
    CHECK_EQ(st.st_gid, 1000);
    CHECK_ERRNO(chown("/mnt/sec2/own_chown", (uid_t)-1, 3999), EPERM);
    CHECK_ERRNO(chown("/mnt/sec2/own_chown", 2000, (gid_t)-1), EPERM);

    /* Non-root write clears S_ISUID & S_ISGID (when S_IXGRP set), while 0-byte write preserves! */
    int fd0 = open("/mnt/sec2/suid_write0", O_RDWR);
    CHECK_TRUE(fd0 >= 0);
    if (fd0 >= 0) {
        CHECK_EQ(write(fd0, "", 0), 0);
        CHECK_OK(fstat(fd0, &st));
        CHECK_EQ(st.st_mode & 07777, 04755);
        close(fd0);
    }

    int fdw = open("/mnt/sec2/suid_write", O_RDWR);
    CHECK_TRUE(fdw >= 0);
    if (fdw >= 0) {
        CHECK_EQ(write(fdw, "X", 1), 1);
        CHECK_OK(fstat(fdw, &st));
        CHECK_EQ(st.st_mode & 07777, 0755);
        close(fdw);
    }
    CHECK_OK(stat("/mnt/sec2/suid_write", &st));
    CHECK_EQ(st.st_mode & 07777, 0755);

    /* Non-root truncate / ftruncate / O_TRUNC clear S_ISUID & S_ISGID */
    CHECK_OK(truncate("/mnt/sec2/suid_trunc", 2));
    CHECK_OK(stat("/mnt/sec2/suid_trunc", &st));
    CHECK_EQ(st.st_mode & 07777, 0755);

    int fdt = open("/mnt/sec2/suid_ftrunc", O_RDWR);
    CHECK_TRUE(fdt >= 0);
    if (fdt >= 0) {
        CHECK_OK(ftruncate(fdt, 1));
        CHECK_OK(fstat(fdt, &st));
        CHECK_EQ(st.st_mode & 07777, 0755);
        close(fdt);
    }

    int fdot = open("/mnt/sec2/suid_otrunc", O_WRONLY | O_TRUNC);
    CHECK_TRUE(fdot >= 0);
    if (fdot >= 0) {
        CHECK_OK(fstat(fdot, &st));
        CHECK_EQ(st.st_mode & 07777, 0755);
        close(fdot);
    }
}

static void sec2_sgid_dir_creator_3000(void *arg) {
    (void)arg;
    struct stat st;
    /* Foreign non-owner cannot chmod/chown UID 1000's file */
    CHECK_ERRNO(chmod("/mnt/sec2/own_chown", 0777), EPERM);
    CHECK_ERRNO(chown("/mnt/sec2/own_chown", (uid_t)-1, 3000), EPERM);

    /* Inside 02777 sgid_dir (owned by 0:2002), UID 3000 (not in 2002!) creates entries */
    CHECK_OK(create_small_file("/mnt/sec2/sgid_dir/reg_child", 0644, "sgid"));
    CHECK_OK(stat("/mnt/sec2/sgid_dir/reg_child", &st));
    CHECK_EQ(st.st_uid, 3000);
    CHECK_EQ(st.st_gid, 2002);
    CHECK_EQ(st.st_mode & 07777, 0644);

    /* CVE-2018-13405: unprivileged non-member requesting 02755 on reg file gets S_ISGID stripped! */
    int sfd = open("/mnt/sec2/sgid_dir/sneaky_exec", O_CREAT | O_EXCL | O_RDWR, 02755);
    CHECK_TRUE(sfd >= 0);
    if (sfd >= 0) close(sfd);
    CHECK_OK(stat("/mnt/sec2/sgid_dir/sneaky_exec", &st));
    CHECK_EQ(st.st_gid, 2002);
    CHECK_EQ(st.st_mode & 07777, 0755);
    /* Attempting chmod 02755 on reg_child (gid=2002) as non-member 3000 also strips S_ISGID! */
    CHECK_OK(chmod("/mnt/sec2/sgid_dir/reg_child", 02755));
    CHECK_OK(stat("/mnt/sec2/sgid_dir/reg_child", &st));
    CHECK_EQ(st.st_mode & 07777, 0755);

    /* Subdirectory inherits BOTH gid=2002 AND S_ISGID (02755)! */
    CHECK_OK(mkdir("/mnt/sec2/sgid_dir/sub_child", 0755));
    CHECK_OK(stat("/mnt/sec2/sgid_dir/sub_child", &st));
    CHECK_EQ(st.st_uid, 3000);
    CHECK_EQ(st.st_gid, 2002);
    CHECK_EQ(st.st_mode & 07777, 02755);

    CHECK_OK(create_small_file("/mnt/sec2/sgid_dir/sub_child/grandchild", 0640, "gc"));
    CHECK_OK(stat("/mnt/sec2/sgid_dir/sub_child/grandchild", &st));
    CHECK_EQ(st.st_gid, 2002);

    CHECK_OK(mkfifo("/mnt/sec2/sgid_dir/fifo_child", 0640));
    CHECK_OK(stat("/mnt/sec2/sgid_dir/fifo_child", &st));
    CHECK_EQ(st.st_gid, 2002);
}

static void run_section_2(void) {
    g_stats->cur_section = 2;
    struct stat st;
    CHECK_OK(mkdir("/mnt/sec2", 0755));

    CHECK_OK(create_small_file("/mnt/sec2/grp_0040", 0040, "secret-group-data"));
    CHECK_OK(chown("/mnt/sec2/grp_0040", 1000, 2002));
    CHECK_OK(chmod("/mnt/sec2/grp_0040", 0040));

    CHECK_OK(create_small_file("/mnt/sec2/neg_own_0044", 0044, "no-owner"));
    CHECK_OK(chown("/mnt/sec2/neg_own_0044", 1000, 2002));
    CHECK_OK(chmod("/mnt/sec2/neg_own_0044", 0044));

    CHECK_OK(create_small_file("/mnt/sec2/neg_grp_0404", 0404, "no-group"));
    CHECK_OK(chown("/mnt/sec2/neg_grp_0404", 1000, 2002));
    CHECK_OK(chmod("/mnt/sec2/neg_grp_0404", 0404));

    const gid_t supp_with[] = {2001, 2002};
    const gid_t supp_without[] = {2001};
    run_as_creds(3000, 3000, supp_with, 2, sec2_supp_with_2002, NULL);
    run_as_creds(3000, 3000, supp_without, 1, sec2_supp_without_2002, NULL);

    /* Root chown privilege-bit clearing rules */
    CHECK_OK(create_small_file("/mnt/sec2/root_chown_6755", 0644, "bin"));
    CHECK_OK(chmod("/mnt/sec2/root_chown_6755", 06755));
    CHECK_OK(chown("/mnt/sec2/root_chown_6755", (uid_t)-1, (gid_t)-1));
    CHECK_OK(stat("/mnt/sec2/root_chown_6755", &st));
    CHECK_EQ(st.st_mode & 07777, 06755); /* (-1, -1) preserves suid/sgid! */
    CHECK_OK(chown("/mnt/sec2/root_chown_6755", 1000, 1000));
    CHECK_OK(stat("/mnt/sec2/root_chown_6755", &st));
    CHECK_EQ(st.st_mode & 07777, 0755);  /* real chown clears both S_ISUID & S_ISGID! */

    /* Mandatory-lock S_ISGID without S_IXGRP (06644 -> 02644 on chown) */
    CHECK_OK(create_small_file("/mnt/sec2/root_chown_6644", 0644, "mand"));
    CHECK_OK(chmod("/mnt/sec2/root_chown_6644", 06644));
    CHECK_OK(chown("/mnt/sec2/root_chown_6644", 1000, 1000));
    CHECK_OK(stat("/mnt/sec2/root_chown_6644", &st));
    CHECK_EQ(st.st_mode & 07777, 02644); /* S_ISUID cleared, S_ISGID preserved! */

    /* Directory S_ISGID preserved across chown */
    CHECK_OK(mkdir("/mnt/sec2/sgid_keep_dir", 02755));
    CHECK_OK(chmod("/mnt/sec2/sgid_keep_dir", 02755));
    CHECK_OK(chown("/mnt/sec2/sgid_keep_dir", 1000, 2002));
    CHECK_OK(stat("/mnt/sec2/sgid_keep_dir", &st));
    CHECK_EQ(st.st_mode & 07777, 02755);

    /* Prepare files for UID 1000 non-root chown/write/truncate suid-clearing checks */
    const char *u1000_files[] = {
        "/mnt/sec2/own_chown",
        "/mnt/sec2/suid_write0",
        "/mnt/sec2/suid_write",
        "/mnt/sec2/suid_trunc",
        "/mnt/sec2/suid_ftrunc",
        "/mnt/sec2/suid_otrunc"
    };
    for (size_t i = 0; i < 6; i++) {
        CHECK_OK(create_small_file(u1000_files[i], 0644, "payload"));
        CHECK_OK(chown(u1000_files[i], 1000, 1000));
        CHECK_OK(chmod(u1000_files[i], i == 1 || i == 5 ? 04755 : 06755));
    }
    const gid_t u1000_supp[] = {2002};
    run_as_creds(1000, 1000, u1000_supp, 1, sec2_owner_1000_worker, NULL);

    /* Prepare 02777 setgid directory owned by 0:2002 */
    CHECK_OK(mkdir("/mnt/sec2/sgid_dir", 0777));
    CHECK_OK(chown("/mnt/sec2/sgid_dir", 0, 2002));
    CHECK_OK(chmod("/mnt/sec2/sgid_dir", 02777));
    run_as_creds(3000, 3000, NULL, 0, sec2_sgid_dir_creator_3000, NULL);
}

/* =========================================================================
 * SECTION 3: Sticky-Bit (01777) Multi-User Matrix
 * ========================================================================= */
static void sec3_setup_2000(void *arg) {
    (void)arg;
    CHECK_OK(create_small_file("/mnt/sec3_sticky/f2000", 0666, "u2000"));
    CHECK_OK(create_small_file("/mnt/sec3_sticky/target2000", 0666, "tgt2000"));
    CHECK_OK(create_small_file("/mnt/sec3_sticky/exch2000", 0666, "exch2000"));
    CHECK_OK(mkdir("/mnt/sec3_sticky/d2000", 0777));
}

static void sec3_attack_3000(void *arg) {
    (void)arg;
    CHECK_OK(create_small_file("/mnt/sec3_sticky/f3000", 0666, "u3000"));
    CHECK_ERRNO2(unlink("/mnt/sec3_sticky/f2000"), EACCES, EPERM);
    CHECK_ERRNO2(rmdir("/mnt/sec3_sticky/d2000"), EACCES, EPERM);
    CHECK_ERRNO2(rename("/mnt/sec3_sticky/f2000", "/mnt/sec3_sticky/stolen"), EACCES, EPERM);
    CHECK_ERRNO2(rename("/mnt/sec3_sticky/f3000", "/mnt/sec3_sticky/target2000"), EACCES, EPERM);
    CHECK_ERRNO2(
        sys_renameat2(AT_FDCWD, "/mnt/sec3_sticky/f3000", AT_FDCWD, "/mnt/sec3_sticky/exch2000", RENAME_EXCHANGE),
        EACCES,
        EPERM
    );
}

static void sec3_owner_2000_cleanup(void *arg) {
    (void)arg;
    CHECK_OK(rename("/mnt/sec3_sticky/f2000", "/mnt/sec3_sticky/f2000_renamed"));
    CHECK_OK(unlink("/mnt/sec3_sticky/f2000_renamed"));
    CHECK_OK(rmdir("/mnt/sec3_sticky/d2000"));
}

static void sec3_dir_owner_1000_cleanup(void *arg) {
    (void)arg;
    /* Sticky directory owner (UID 1000) CAN remove/rename UID 2000 and UID 3000 entries! */
    CHECK_OK(unlink("/mnt/sec3_sticky/target2000"));
    CHECK_OK(rename("/mnt/sec3_sticky/f3000", "/mnt/sec3_sticky/f3000_by_dirowner"));
    CHECK_OK(unlink("/mnt/sec3_sticky/f3000_by_dirowner"));
}

static void run_section_3(void) {
    g_stats->cur_section = 3;
    CHECK_OK(mkdir("/mnt/sec3_sticky", 01777));
    CHECK_OK(chown("/mnt/sec3_sticky", 1000, 1000));
    CHECK_OK(chmod("/mnt/sec3_sticky", 01777));

    run_as_creds(2000, 2000, NULL, 0, sec3_setup_2000, NULL);
    run_as_creds(3000, 3000, NULL, 0, sec3_attack_3000, NULL);
    run_as_creds(2000, 2000, NULL, 0, sec3_owner_2000_cleanup, NULL);
    run_as_creds(1000, 1000, NULL, 0, sec3_dir_owner_1000_cleanup, NULL);
    CHECK_OK(unlink("/mnt/sec3_sticky/exch2000"));
}

/* =========================================================================
 * SECTION 4: rename / renameat2 & Subvolume Boundaries
 * ========================================================================= */
static int find_dirent_dtype(const char *dir_path, const char *want_name) {
    DIR *dp = opendir(dir_path);
    if (!dp) return -1;
    struct dirent *de;
    int found = -2;
    while ((de = readdir(dp)) != NULL) {
        if (strcmp(de->d_name, want_name) == 0) {
            found = (int)de->d_type;
            break;
        }
    }
    closedir(dp);
    return found;
}

static void run_section_4(void) {
    g_stats->cur_section = 4;
    struct stat st, st2;
    CHECK_OK(mkdir("/mnt/sec4", 0755));
    CHECK_OK(create_small_file("/mnt/sec4/reg_a", 0644, "alpha-bytes"));
    CHECK_OK(mkdir("/mnt/sec4/empty_dir", 0755));
    CHECK_OK(mkdir("/mnt/sec4/nonempty_dir", 0755));
    CHECK_OK(create_small_file("/mnt/sec4/nonempty_dir/inside", 0644, "x"));

    /* Type mismatch & non-empty checks */
    CHECK_ERRNO(rename("/mnt/sec4/reg_a", "/mnt/sec4/empty_dir"), EISDIR);
    CHECK_ERRNO(rename("/mnt/sec4/empty_dir", "/mnt/sec4/reg_a"), ENOTDIR);
    CHECK_ERRNO2(rename("/mnt/sec4/empty_dir", "/mnt/sec4/nonempty_dir"), ENOTEMPTY, EEXIST);

    /* Dir over empty dir atomic replacement */
    CHECK_OK(mkdir("/mnt/sec4/src_dir", 0755));
    CHECK_OK(create_small_file("/mnt/sec4/src_dir/child", 0644, "survived"));
    CHECK_OK(stat("/mnt/sec4/src_dir", &st));
    ino_t orig_dir_ino = st.st_ino;
    CHECK_OK(rename("/mnt/sec4/src_dir", "/mnt/sec4/empty_dir"));
    CHECK_OK(stat("/mnt/sec4/empty_dir", &st2));
    CHECK_EQ(st2.st_ino, orig_dir_ino);
    CHECK_OK(stat("/mnt/sec4/empty_dir/child", &st2));
    CHECK_EQ(st2.st_size, 8);

    /* Loop prevention & dot/dotdot & trailing slashes on regular files */
    CHECK_OK(mkdir("/mnt/sec4/anc", 0755));
    CHECK_OK(mkdir("/mnt/sec4/anc/mid", 0755));
    CHECK_ERRNO(rename("/mnt/sec4/anc", "/mnt/sec4/anc/mid/desc"), EINVAL);
    CHECK_ERRNO(sys_renameat2(AT_FDCWD, "/mnt/sec4/anc", AT_FDCWD, "/mnt/sec4/anc/mid", RENAME_EXCHANGE), EINVAL);
    CHECK_ERRNO2(rename("/mnt/sec4/anc/.", "/mnt/sec4/anc_dot"), EINVAL, EBUSY);
    CHECK_ERRNO2(rename("/mnt/sec4/anc/..", "/mnt/sec4/anc_dotdot"), EINVAL, EBUSY);
    CHECK_ERRNO(rmdir("/mnt/sec4/anc/."), EINVAL);
    CHECK_ERRNO2(rmdir("/mnt/sec4/anc/.."), ENOTEMPTY, EBUSY);
    CHECK_ERRNO(rename("/mnt/sec4/reg_a/", "/mnt/sec4/reg_b"), ENOTDIR);
    CHECK_ERRNO(rename("/mnt/sec4/reg_a", "/mnt/sec4/reg_b/"), ENOTDIR);
    CHECK_ERRNO(unlink("/mnt/sec4/reg_a/"), ENOTDIR);

    /* Hardlink same-inode rename POSIX no-op */
    CHECK_OK(link("/mnt/sec4/reg_a", "/mnt/sec4/reg_a_hl"));
    CHECK_OK(rename("/mnt/sec4/reg_a", "/mnt/sec4/reg_a_hl"));
    CHECK_OK(stat("/mnt/sec4/reg_a", &st));
    CHECK_OK(stat("/mnt/sec4/reg_a_hl", &st2));
    CHECK_EQ(st.st_ino, st2.st_ino);
    CHECK_EQ(st.st_nlink, 2);

    /* RENAME_NOREPLACE */
    CHECK_ERRNO(sys_renameat2(AT_FDCWD, "/mnt/sec4/reg_a", AT_FDCWD, "/mnt/sec4/nonempty_dir", RENAME_NOREPLACE), EEXIST);
    CHECK_OK(sys_renameat2(AT_FDCWD, "/mnt/sec4/reg_a_hl", AT_FDCWD, "/mnt/sec4/reg_norep_ok", RENAME_NOREPLACE));

    /* Cross-directory RENAME_EXCHANGE between regular file and non-empty directory! */
    CHECK_OK(mkdir("/mnt/sec4/dir1", 0755));
    CHECK_OK(mkdir("/mnt/sec4/dir2", 0755));
    CHECK_OK(create_small_file("/mnt/sec4/dir1/slot_one", 0644, "was-file-in-dir1"));
    CHECK_OK(mkdir("/mnt/sec4/dir2/slot_two", 0755));
    CHECK_OK(create_small_file("/mnt/sec4/dir2/slot_two/deep.txt", 0644, "deep-inside-dir"));

    CHECK_OK(sys_renameat2(AT_FDCWD, "/mnt/sec4/dir1/slot_one", AT_FDCWD, "/mnt/sec4/dir2/slot_two", RENAME_EXCHANGE));

    CHECK_OK(stat("/mnt/sec4/dir1/slot_one", &st));
    CHECK_TRUE(S_ISDIR(st.st_mode));
    CHECK_OK(stat("/mnt/sec4/dir1/slot_one/deep.txt", &st));
    CHECK_EQ(st.st_size, 15);
    CHECK_EQ(find_dirent_dtype("/mnt/sec4/dir1", "slot_one"), DT_DIR);

    CHECK_OK(stat("/mnt/sec4/dir2/slot_two", &st2));
    CHECK_TRUE(S_ISREG(st2.st_mode));
    CHECK_EQ(st2.st_size, 16);
    CHECK_EQ(find_dirent_dtype("/mnt/sec4/dir2", "slot_two"), DT_REG);

    /* Verify parent `..` and `fchdir` + `getcwd` inside the exchanged directory! */
    char prev_cwd[256], exch_cwd[256];
    CHECK_TRUE(getcwd(prev_cwd, sizeof(prev_cwd)) != NULL);
    int ex_dfd = open("/mnt/sec4/dir1/slot_one", O_RDONLY | O_DIRECTORY);
    CHECK_TRUE(ex_dfd >= 0);
    if (ex_dfd >= 0) {
        CHECK_OK(fchdir(ex_dfd));
        CHECK_TRUE(getcwd(exch_cwd, sizeof(exch_cwd)) != NULL);
        CHECK_EQ(strcmp(exch_cwd, "/mnt/sec4/dir1/slot_one"), 0);
        struct stat st_up, st_dir1;
        CHECK_OK(stat("..", &st_up));
        CHECK_OK(stat("/mnt/sec4/dir1", &st_dir1));
        CHECK_EQ(st_up.st_ino, st_dir1.st_ino);
        CHECK_OK(chdir(prev_cwd));
        close(ex_dfd);
    }

    /* Btrfs-specific subvolume rename EXDEV & rmdir EBUSY */
    if (g_is_btrfs) {
        CHECK_OK(btrfs_create_subvol("/mnt/sec4", "@sub_s4", 0));
        CHECK_ERRNO(rmdir("/mnt/sec4/@sub_s4"), EBUSY);
        CHECK_OK(create_small_file("/mnt/sec4/@sub_s4/in_sub.txt", 0644, "sub"));
        CHECK_ERRNO(rename("/mnt/sec4/reg_a", "/mnt/sec4/@sub_s4/moved.txt"), EXDEV);
        CHECK_ERRNO(rename("/mnt/sec4/@sub_s4/in_sub.txt", "/mnt/sec4/moved_out.txt"), EXDEV);
        CHECK_ERRNO(
            sys_renameat2(AT_FDCWD, "/mnt/sec4/reg_a", AT_FDCWD, "/mnt/sec4/@sub_s4/in_sub.txt", RENAME_EXCHANGE),
            EXDEV
        );
    }
}

/* =========================================================================
 * SECTION 5: link, unlink, symlink, readlink, mkdir, rmdir, mknod, mkfifo
 * ========================================================================= */
static void sec5_hardlink_setup_2000(void *arg) {
    (void)arg;
    CHECK_OK(create_small_file("/mnt/sec5/hl_dir/priv_0600", 0600, "p"));
    CHECK_OK(create_small_file("/mnt/sec5/hl_dir/ro_0644", 0644, "r"));
    CHECK_OK(create_small_file("/mnt/sec5/hl_dir/suid_4666", 0666, "s"));
    CHECK_OK(chmod("/mnt/sec5/hl_dir/suid_4666", 04666));
    CHECK_OK(create_small_file("/mnt/sec5/hl_dir/rw_0666", 0666, "w"));
}

static void sec5_hardlink_try_3000(void *arg) {
    (void)arg;
    CHECK_ERRNO(link("/mnt/sec5/hl_dir/priv_0600", "/mnt/sec5/hl_dir/l1"), EPERM);
    CHECK_ERRNO(link("/mnt/sec5/hl_dir/ro_0644", "/mnt/sec5/hl_dir/l2"), EPERM);
    CHECK_ERRNO(link("/mnt/sec5/hl_dir/suid_4666", "/mnt/sec5/hl_dir/l3"), EPERM);
    CHECK_OK(link("/mnt/sec5/hl_dir/rw_0666", "/mnt/sec5/hl_dir/l4_ok"));
}

static void run_section_5(void) {
    g_stats->cur_section = 5;
    struct stat st;
    CHECK_OK(mkdir("/mnt/sec5", 0755));
    CHECK_OK(mkdir("/mnt/sec5/subdir", 0755));
    CHECK_ERRNO(link("/mnt/sec5/subdir", "/mnt/sec5/subdir_link"), EPERM);

    if (g_is_btrfs) {
        CHECK_OK(create_small_file("/mnt/sec5/base.txt", 0644, "b"));
        CHECK_ERRNO(link("/mnt/sec5/base.txt", "/mnt/sec4/@sub_s4/cross_hl.txt"), EXDEV);
    }

    /* Protected hardlinks DAC */
    CHECK_OK(mkdir("/mnt/sec5/hl_dir", 0777));
    CHECK_OK(chmod("/mnt/sec5/hl_dir", 0777));
    run_as_creds(2000, 2000, NULL, 0, sec5_hardlink_setup_2000, NULL);
    run_as_creds(3000, 3000, NULL, 0, sec5_hardlink_try_3000, NULL);
    CHECK_OK(stat("/mnt/sec5/hl_dir/l4_ok", &st));
    CHECK_EQ(st.st_nlink, 2);

    /* linkat with and without AT_SYMLINK_FOLLOW */
    CHECK_OK(create_small_file("/mnt/sec5/lf_target", 0644, "tgt"));
    CHECK_OK(symlink("lf_target", "/mnt/sec5/lf_sym"));
    CHECK_OK(linkat(AT_FDCWD, "/mnt/sec5/lf_sym", AT_FDCWD, "/mnt/sec5/lf_sym_copy", 0));
    CHECK_OK(lstat("/mnt/sec5/lf_sym_copy", &st));
    CHECK_TRUE(S_ISLNK(st.st_mode));
    CHECK_EQ(st.st_nlink, 2);

    CHECK_OK(linkat(AT_FDCWD, "/mnt/sec5/lf_sym", AT_FDCWD, "/mnt/sec5/lf_tgt_copy", AT_SYMLINK_FOLLOW));
    CHECK_OK(lstat("/mnt/sec5/lf_tgt_copy", &st));
    CHECK_TRUE(S_ISREG(st.st_mode));
    CHECK_EQ(st.st_nlink, 2);

    /* mknod / mkfifo / stat / statx / ENXIO vs O_PATH */
    CHECK_OK(mkfifo("/mnt/sec5/node_fifo", 0640));
    CHECK_OK(stat("/mnt/sec5/node_fifo", &st));
    CHECK_TRUE(S_ISFIFO(st.st_mode));

    dev_t chr_dev = makedev(1, 3);
    dev_t blk_dev = makedev(259, 65537); /* 20-bit extended minor portable across ext4 & btrfs */
    CHECK_OK(mknod("/mnt/sec5/node_chr", S_IFCHR | 0600, chr_dev));
    CHECK_OK(mknod("/mnt/sec5/node_blk", S_IFBLK | 0600, blk_dev));
    CHECK_OK(mknod("/mnt/sec5/node_sock", S_IFSOCK | 0600, 0));

    CHECK_OK(stat("/mnt/sec5/node_chr", &st));
    CHECK_TRUE(S_ISCHR(st.st_mode));
    CHECK_EQ(major(st.st_rdev), 1);
    CHECK_EQ(minor(st.st_rdev), 3);

    CHECK_OK(stat("/mnt/sec5/node_blk", &st));
    CHECK_TRUE(S_ISBLK(st.st_mode));
    CHECK_EQ(major(st.st_rdev), 259);
    CHECK_EQ(minor(st.st_rdev), 65537);

    struct statx_abi stx;
    memset(&stx, 0, sizeof(stx));
    CHECK_OK(syscall(SYS_statx, AT_FDCWD, "/mnt/sec5/node_blk", 0, 0x07ffU, &stx));
    CHECK_EQ(stx.stx_rdev_major, 259);
    CHECK_EQ(stx.stx_rdev_minor, 65537);

    if (g_is_btrfs) {
        /* Btrfs INODE_ITEM stores full 64-bit rdev (> 20-bit minor) */
        dev_t huge_blk = makedev(511, 1048577);
        CHECK_OK(mknod("/mnt/sec5/node_blk_64", S_IFBLK | 0600, huge_blk));
        CHECK_OK(stat("/mnt/sec5/node_blk_64", &st));
        CHECK_EQ(major(st.st_rdev), 511);
        CHECK_EQ(minor(st.st_rdev), 1048577);
    }

    CHECK_ERRNO(open("/mnt/sec5/node_chr", O_RDONLY), ENXIO);
    CHECK_ERRNO(open("/mnt/sec5/node_blk", O_RDONLY), ENXIO);
    CHECK_ERRNO(open("/mnt/sec5/node_sock", O_RDONLY), ENXIO);

    int op_fd = open("/mnt/sec5/node_chr", O_PATH);
    CHECK_TRUE(op_fd >= 0);
    if (op_fd >= 0) {
        CHECK_OK(fstat(op_fd, &st));
        CHECK_TRUE(S_ISCHR(st.st_mode));
        CHECK_EQ(st.st_rdev, chr_dev);
        close(op_fd);
    }

    /* 4095-byte symlink target round-trip & readlink truncation / EINVAL */
    for (int i = 0; i < 4095; i++) {
        g_big_sym_in[i] = (char)('a' + (i % 26));
    }
    g_big_sym_in[4095] = '\0';
    CHECK_OK(symlink(g_big_sym_in, "/mnt/sec5/big_sym_4095"));
    memset(g_big_sym_out, 0, sizeof(g_big_sym_out));
    ssize_t rlen = readlink("/mnt/sec5/big_sym_4095", g_big_sym_out, sizeof(g_big_sym_out));
    CHECK_EQ(rlen, 4095);
    CHECK_EQ(memcmp(g_big_sym_in, g_big_sym_out, 4095), 0);

    char short_buf[8];
    memset(short_buf, 'Z', sizeof(short_buf));
    CHECK_EQ(readlink("/mnt/sec5/big_sym_4095", short_buf, 5), 5);
    CHECK_EQ(memcmp(short_buf, "abcdeZZZ", 8), 0);
    CHECK_ERRNO(readlink("/mnt/sec5/lf_target", short_buf, sizeof(short_buf)), EINVAL);
}

/* =========================================================================
 * SECTION 6: utimensat / futimens & Extended Attributes (xattr)
 * ========================================================================= */
static void sec6_owner_2000_utime(void *arg) {
    (void)arg;
    struct stat st;
    /* File owner CAN set explicit nanosecond timestamps even on a 0400 read-only file! */
    struct timespec ts[2] = {
        {1711111111, 123456789},
        {1722222222, 987654321}
    };
    CHECK_OK(utimensat(AT_FDCWD, "/mnt/sec6/ro_2000", ts, 0));
    CHECK_OK(stat("/mnt/sec6/ro_2000", &st));
    CHECK_EQ(st.st_atim.tv_sec, 1711111111);
    CHECK_EQ(st.st_atim.tv_nsec, 123456789);
    CHECK_EQ(st.st_mtim.tv_sec, 1722222222);
    CHECK_EQ(st.st_mtim.tv_nsec, 987654321);
}

static void sec6_nonowner_3000_utime_xattr(void *arg) {
    (void)arg;
    struct stat st_before, st_after;
    CHECK_OK(stat("/mnt/sec6/ro_2000", &st_before));

    /* UTIME_OMIT + UTIME_OMIT succeeds even for non-owner without write permission! */
    struct timespec omit_both[2] = {
        {0, UTIME_OMIT},
        {0, UTIME_OMIT}
    };
    CHECK_OK(utimensat(AT_FDCWD, "/mnt/sec6/ro_2000", omit_both, 0));
    CHECK_OK(stat("/mnt/sec6/ro_2000", &st_after));
    CHECK_EQ(st_after.st_mtim.tv_sec, st_before.st_mtim.tv_sec);
    CHECK_EQ(st_after.st_mtim.tv_nsec, st_before.st_mtim.tv_nsec);

    /* Non-owner UTIME_NOW on 0400 -> EACCES; on 0666 -> OK! */
    struct timespec now_both[2] = {
        {0, UTIME_NOW},
        {0, UTIME_NOW}
    };
    CHECK_ERRNO(utimensat(AT_FDCWD, "/mnt/sec6/ro_2000", now_both, 0), EACCES);
    CHECK_ERRNO(utimensat(AT_FDCWD, "/mnt/sec6/ro_2000", NULL, 0), EACCES);
    CHECK_OK(utimensat(AT_FDCWD, "/mnt/sec6/rw_2000", now_both, 0));
    CHECK_OK(utimensat(AT_FDCWD, "/mnt/sec6/rw_2000", NULL, 0));

    /* Non-owner explicit timestamp fails with EPERM EVEN on 0666 writable file! */
    struct timespec expl[2] = {
        {1733333333, 555},
        {1733333333, 777}
    };
    CHECK_ERRNO(utimensat(AT_FDCWD, "/mnt/sec6/ro_2000", expl, 0), EPERM);
    CHECK_ERRNO(utimensat(AT_FDCWD, "/mnt/sec6/rw_2000", expl, 0), EPERM);
    struct timespec mixed[2] = {
        {1733333333, 555},
        {0, UTIME_NOW}
    };
    CHECK_ERRNO(utimensat(AT_FDCWD, "/mnt/sec6/rw_2000", mixed, 0), EPERM);

    /* Non-root trusted.* xattr: set/get -> EPERM, and filtered out of listxattr! */
    CHECK_ERRNO(setxattr("/mnt/sec6/xfile", "trusted.hack", "x", 1, 0), EPERM);
    char xbuf[256];
    CHECK_ERRNO(getxattr("/mnt/sec6/xfile", "trusted.root_only", xbuf, sizeof(xbuf)), EPERM);
    ssize_t llen = listxattr("/mnt/sec6/xfile", xbuf, sizeof(xbuf));
    CHECK_TRUE(llen > 0);
    int saw_alpha = 0, saw_trusted = 0;
    for (ssize_t p = 0; p < llen; ) {
        size_t sl = strlen(xbuf + p);
        if (strcmp(xbuf + p, "user.alpha") == 0) saw_alpha = 1;
        if (strncmp(xbuf + p, "trusted.", 8) == 0) saw_trusted = 1;
        p += (ssize_t)sl + 1;
    }
    CHECK_EQ(saw_alpha, 1);
    CHECK_EQ(saw_trusted, 0);
}

static void run_section_6(void) {
    g_stats->cur_section = 6;
    struct stat st_tgt1, st_tgt2, st_sym;
    CHECK_OK(mkdir("/mnt/sec6", 0755));
    CHECK_OK(create_small_file("/mnt/sec6/ro_2000", 0400, "ro"));
    CHECK_OK(chown("/mnt/sec6/ro_2000", 2000, 2000));
    CHECK_OK(chmod("/mnt/sec6/ro_2000", 0400));

    CHECK_OK(create_small_file("/mnt/sec6/rw_2000", 0666, "rw"));
    CHECK_OK(chown("/mnt/sec6/rw_2000", 2000, 2000));
    CHECK_OK(chmod("/mnt/sec6/rw_2000", 0666));

    run_as_creds(2000, 2000, NULL, 0, sec6_owner_2000_utime, NULL);

    /* AT_SYMLINK_NOFOLLOW updates symlink timestamps without touching target */
    CHECK_OK(symlink("ro_2000", "/mnt/sec6/sym_utime"));
    CHECK_OK(stat("/mnt/sec6/ro_2000", &st_tgt1));
    struct timespec sym_ts[2] = {
        {1655555555, 111222333},
        {1666666666, 444555666}
    };
    CHECK_OK(utimensat(AT_FDCWD, "/mnt/sec6/sym_utime", sym_ts, AT_SYMLINK_NOFOLLOW));
    CHECK_OK(lstat("/mnt/sec6/sym_utime", &st_sym));
    CHECK_EQ(st_sym.st_mtim.tv_sec, 1666666666);
    CHECK_OK(stat("/mnt/sec6/ro_2000", &st_tgt2));
    CHECK_EQ(st_tgt2.st_mtim.tv_sec, st_tgt1.st_mtim.tv_sec);
    CHECK_EQ(st_tgt2.st_mtim.tv_nsec, st_tgt1.st_mtim.tv_nsec);

    /* Extended attributes matrix */
    CHECK_OK(create_small_file("/mnt/sec6/xfile", 0644, "xattr-host"));
    CHECK_OK(mkdir("/mnt/sec6/xdir", 0755));
    CHECK_OK(setxattr("/mnt/sec6/xfile", "user.alpha", "val-one", 7, XATTR_CREATE));
    CHECK_ERRNO(setxattr("/mnt/sec6/xfile", "user.alpha", "dup", 3, XATTR_CREATE), EEXIST);
    CHECK_ERRNO(setxattr("/mnt/sec6/xfile", "user.missing", "v", 1, XATTR_REPLACE), ENODATA);
    CHECK_OK(setxattr("/mnt/sec6/xfile", "user.alpha", "val-updated", 11, XATTR_REPLACE));
    CHECK_OK(setxattr("/mnt/sec6/xfile", "user.beta", "b2", 2, 0));
    CHECK_OK(setxattr("/mnt/sec6/xdir", "user.dirtag", "d-ok", 4, 0));

    CHECK_EQ(getxattr("/mnt/sec6/xfile", "user.alpha", NULL, 0), 11);
    char small[4], full[64];
    CHECK_ERRNO(getxattr("/mnt/sec6/xfile", "user.alpha", small, sizeof(small)), ERANGE);
    CHECK_EQ(getxattr("/mnt/sec6/xfile", "user.alpha", full, sizeof(full)), 11);
    CHECK_EQ(memcmp(full, "val-updated", 11), 0);

    /* user.* on symlinks is forbidden by Linux VFS (lsetxattr -> EPERM, lgetxattr -> ENODATA) */
    CHECK_ERRNO(lsetxattr("/mnt/sec6/sym_utime", "user.sym", "no", 2, 0), EPERM);
    CHECK_ERRNO(lgetxattr("/mnt/sec6/sym_utime", "user.sym", full, sizeof(full)), ENODATA);

    /* trusted.* by root succeeds and is visible to root listxattr, hidden from non-root */
    CHECK_OK(setxattr("/mnt/sec6/xfile", "trusted.root_only", "topsecret", 9, 0));
    CHECK_EQ(getxattr("/mnt/sec6/xfile", "trusted.root_only", full, sizeof(full)), 9);
    ssize_t root_llen = listxattr("/mnt/sec6/xfile", full, sizeof(full));
    CHECK_TRUE(root_llen > 0);
    int root_saw_trusted = 0;
    for (ssize_t p = 0; p < root_llen; ) {
        size_t sl = strlen(full + p);
        if (strcmp(full + p, "trusted.root_only") == 0) root_saw_trusted = 1;
        p += (ssize_t)sl + 1;
    }
    CHECK_EQ(root_saw_trusted, 1);

    run_as_creds(3000, 3000, NULL, 0, sec6_nonowner_3000_utime_xattr, NULL);

    CHECK_OK(removexattr("/mnt/sec6/xfile", "user.beta"));
    CHECK_ERRNO(getxattr("/mnt/sec6/xfile", "user.beta", full, sizeof(full)), ENODATA);
}

/* =========================================================================
 * SECTION 7: Btrfs CoW FICLONE / FICLONERANGE / Snapshot Errno & DAC Matrix
 * ========================================================================= */
static void sec7_unpriv_subvol_3000(void *arg) {
    (void)arg;
    CHECK_ERRNO(btrfs_create_subvol("/mnt/sec7", "@denied_sub", 0), EACCES);
    CHECK_ERRNO(btrfs_create_snap("/mnt/sec7/@src_sub", "/mnt/sec7", "@denied_snap", 0), EACCES);
    CHECK_OK(btrfs_create_subvol("/mnt/sec7/u3000_box", "@allowed_sub", 0));
    struct stat st;
    CHECK_OK(stat("/mnt/sec7/u3000_box/@allowed_sub", &st));
    CHECK_EQ(st.st_uid, 3000);
    CHECK_EQ(st.st_gid, 3000);
}

static void run_section_7_btrfs(void) {
    g_stats->cur_section = 7;
    struct stat st;
    CHECK_OK(mkdir("/mnt/sec7", 0755));
    CHECK_OK(btrfs_create_subvol("/mnt/sec7", "@src_sub", 0));

    for (size_t i = 0; i < sizeof(g_io_buf_a); i++) {
        g_io_buf_a[i] = (uint8_t)((i * 37 + 11) & 0xff);
    }
    int sfd = open("/mnt/sec7/@src_sub/origin.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK_TRUE(sfd >= 0);
    CHECK_EQ(write(sfd, g_io_buf_a, 12288), 12288);
    close(sfd);

    /* Take RO snapshot of @src_sub */
    CHECK_OK(btrfs_create_snap("/mnt/sec7/@src_sub", "/mnt/sec7", "@snap_ro_s7", 1));
    CHECK_ERRNO(open("/mnt/sec7/@snap_ro_s7/origin.bin", O_WRONLY), EROFS);
    CHECK_ERRNO(unlink("/mnt/sec7/@snap_ro_s7/origin.bin"), EROFS);
    CHECK_ERRNO(mkdir("/mnt/sec7/@snap_ro_s7/nope_dir", 0755), EROFS);
    CHECK_ERRNO(setxattr("/mnt/sec7/@snap_ro_s7/origin.bin", "user.ro", "1", 1, 0), EROFS);

    /* FICLONE / FICLONERANGE bad FD mode & type errno matrix */
    int ro_src = open("/mnt/sec7/@snap_ro_s7/origin.bin", O_RDONLY);
    int ro_dst = open("/mnt/sec7/@src_sub/origin.bin", O_RDONLY);
    int wo_src = open("/mnt/sec7/@src_sub/origin.bin", O_WRONLY);
    int op_src = open("/mnt/sec7/@src_sub/origin.bin", O_PATH);
    int dir_fd = open("/mnt/sec7", O_RDONLY | O_DIRECTORY);
    int rw_dst = open("/mnt/sec7/clone_target.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK_TRUE(ro_src >= 0 && ro_dst >= 0 && wo_src >= 0 && op_src >= 0 && dir_fd >= 0 && rw_dst >= 0);

    CHECK_ERRNO(ioctl(ro_dst, FICLONE_IOCTL, ro_src), EBADF);
    CHECK_ERRNO(ioctl(rw_dst, FICLONE_IOCTL, wo_src), EBADF);
    CHECK_ERRNO(ioctl(rw_dst, FICLONE_IOCTL, op_src), EBADF);
    CHECK_ERRNO(ioctl(rw_dst, FICLONE_IOCTL, rw_dst), EINVAL);
    CHECK_ERRNO2(ioctl(rw_dst, FICLONE_IOCTL, dir_fd), EBADF, EISDIR);
    CHECK_ERRNO2(ioctl(dir_fd, FICLONE_IOCTL, ro_src), EBADF, EISDIR);

    /* Cross-subvolume RO-snapshot -> RW-file FICLONE succeeds! */
    CHECK_OK(ioctl(rw_dst, FICLONE_IOCTL, ro_src));
    CHECK_OK(fstat(rw_dst, &st));
    CHECK_EQ(st.st_size, 12288);
    memset(g_io_buf_b, 0, sizeof(g_io_buf_b));
    CHECK_EQ(pread(rw_dst, g_io_buf_b, 12288, 0), 12288);
    CHECK_EQ(memcmp(g_io_buf_a, g_io_buf_b, 12288), 0);

    /* FICLONERANGE alignment, bounds, intra-file overlap vs non-overlap, and unaligned EOF tail */
    struct file_clone_range_abi cr;
    cr.src_fd = ro_src; cr.src_offset = 100; cr.src_length = 4096; cr.dest_offset = 0;
    CHECK_ERRNO(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr), EINVAL);

    cr.src_fd = ro_src; cr.src_offset = 0; cr.src_length = 4096; cr.dest_offset = 200;
    CHECK_ERRNO(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr), EINVAL);

    cr.src_fd = ro_src; cr.src_offset = 0; cr.src_length = 1000; cr.dest_offset = 0;
    CHECK_ERRNO(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr), EINVAL);

    cr.src_fd = ro_src; cr.src_offset = 8192; cr.src_length = 8192; cr.dest_offset = 0;
    CHECK_ERRNO(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr), EINVAL);

    /* Overlapping intra-file clone -> EINVAL; non-overlapping intra-file clone -> OK! */
    cr.src_fd = rw_dst; cr.src_offset = 0; cr.src_length = 8192; cr.dest_offset = 4096;
    CHECK_ERRNO(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr), EINVAL);

    cr.src_fd = rw_dst; cr.src_offset = 0; cr.src_length = 4096; cr.dest_offset = 12288;
    CHECK_OK(ioctl(rw_dst, FICLONERANGE_IOCTL, &cr));
    CHECK_OK(fstat(rw_dst, &st));
    CHECK_EQ(st.st_size, 16384);
    CHECK_EQ(pread(rw_dst, g_io_buf_b, 4096, 12288), 4096);
    CHECK_EQ(memcmp(g_io_buf_a, g_io_buf_b, 4096), 0);

    /* Unaligned tail length ending at source EOF onto >= dest EOF succeeds! */
    int tail_src = open("/mnt/sec7/tail_src.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    int tail_dst = open("/mnt/sec7/tail_dst.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    CHECK_TRUE(tail_src >= 0 && tail_dst >= 0);
    CHECK_EQ(write(tail_src, g_io_buf_a, 5000), 5000);
    cr.src_fd = tail_src; cr.src_offset = 4096; cr.src_length = 904; cr.dest_offset = 4096;
    CHECK_OK(ioctl(tail_dst, FICLONERANGE_IOCTL, &cr));
    CHECK_OK(fstat(tail_dst, &st));
    CHECK_EQ(st.st_size, 5000);
    memset(g_io_buf_b, 0, 1024);
    CHECK_EQ(pread(tail_dst, g_io_buf_b, 904, 4096), 904);
    CHECK_EQ(memcmp(g_io_buf_a + 4096, g_io_buf_b, 904), 0);

    close(tail_dst);
    close(tail_src);
    close(rw_dst);
    close(dir_fd);
    close(op_src);
    close(wo_src);
    close(ro_dst);
    close(ro_src);

    /* Subvolume / Snapshot creation DAC check for unprivileged UID 3000 */
    CHECK_OK(mkdir("/mnt/sec7/u3000_box", 0755));
    CHECK_OK(chown("/mnt/sec7/u3000_box", 3000, 3000));
    run_as_creds(3000, 3000, NULL, 0, sec7_unpriv_subvol_3000, NULL);

    int mfd = open("/mnt", O_RDONLY | O_DIRECTORY);
    CHECK_TRUE(mfd >= 0);
    CHECK_OK(ioctl(mfd, BTRFS_IOC_SYNC_IOCTL, 0));
    close(mfd);
}

int main(void) {
    umask(0);
    g_stats = mmap(NULL, sizeof(*g_stats), PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (g_stats == MAP_FAILED) {
        perror("mmap shared_stats");
        return 2;
    }
    memset(g_stats, 0, sizeof(*g_stats));

    struct statfs sfs;
    if (statfs("/mnt", &sfs) != 0) {
        perror("statfs(/mnt)");
        return 2;
    }
    uint64_t ftype = (uint64_t)sfs.f_type;
    g_is_btrfs = (ftype == BTRFS_SUPER_MAGIC_VAL);
    if (!g_is_btrfs && ftype != EXT4_SUPER_MAGIC_VAL) {
        fprintf(stderr, "Unexpected /mnt statfs f_type=0x%llx\n", (unsigned long long)ftype);
        return 2;
    }

    run_section_1();
    run_section_2();
    run_section_3();
    run_section_4();
    run_section_5();
    run_section_6();
    if (g_is_btrfs) {
        run_section_7_btrfs();
    }
    sync();

    printf(
        "{\"ok\":%s,\"fs\":\"%s\",\"f_type\":\"0x%llx\",\"passed\":%u,\"failed\":%u,"
        "\"sections\":[%u,%u,%u,%u,%u,%u,%u]}\n",
        g_stats->total_failed == 0 ? "true" : "false",
        g_is_btrfs ? "btrfs" : "ext4",
        (unsigned long long)ftype,
        g_stats->total_passed,
        g_stats->total_failed,
        g_stats->sec_passed[1],
        g_stats->sec_passed[2],
        g_stats->sec_passed[3],
        g_stats->sec_passed[4],
        g_stats->sec_passed[5],
        g_stats->sec_passed[6],
        g_stats->sec_passed[7]
    );
    fflush(stdout);
    return g_stats->total_failed == 0 ? 0 : 1;
}
"""


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    timeout: int = 240,
) -> subprocess.CompletedProcess[str]:
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


class TestBtrfsWave3PosixConformance(unittest.TestCase):
    tmpdir_obj: tempfile.TemporaryDirectory[str]
    tmpdir: Path
    runner_elf: Path

    @classmethod
    def setUpClass(cls) -> None:
        cls.tmpdir_obj = tempfile.TemporaryDirectory(prefix="lexell_btrfs_wave3_")
        cls.tmpdir = Path(cls.tmpdir_obj.name)

        # Verify 0 `--borrow-report` warnings on `lexbtrfsd.lxl`
        borrow_out = cls.tmpdir / "lexbtrfsd.borrow"
        res = run_cmd(
            [str(LXLC), str(BTRFS_DIR / "lexbtrfsd.lxl"), "--borrow-report", "-L", str(LXL_LIB), "-o", str(borrow_out)],
            cwd=REPO_ROOT,
        )
        borrow_out.unlink(missing_ok=True)
        combined = (res.stdout + res.stderr).strip()
        if combined:
            raise RuntimeError(f"Borrow-report warnings on lexbtrfsd.lxl:\n{combined}")

        # Compile static C conformance suite with `-Wall -Wextra -Werror`
        c_src = cls.tmpdir / "posix_conformance.c"
        cls.runner_elf = cls.tmpdir / "posix_conformance.elf"
        c_src.write_text(POSIX_CONFORMANCE_C, encoding="utf-8")
        run_cmd(
            [
                MUSL_GCC,
                "-static",
                "-O2",
                "-Wall",
                "-Wextra",
                "-Werror",
                str(c_src),
                "-o",
                str(cls.runner_elf),
            ]
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmpdir_obj.cleanup()

    def _run_kvm_conformance(self, fs_kind: str) -> dict[str, object]:
        res = run_cmd(
            [
                sys.executable,
                str(LEXKERNEL_RUN),
                "--cpus",
                "2",
                "--mem",
                "512M",
                "--fs",
                fs_kind,
                "--fsck",
                "--timeout",
                "180",
                "--",
                str(self.runner_elf),
            ],
            timeout=240,
        )
        json_lines = [ln.strip() for ln in res.stdout.splitlines() if ln.strip().startswith("{")]
        if not json_lines:
            raise RuntimeError(
                f"Missing JSON conformance summary on --fs {fs_kind}:\n"
                f"stdout={res.stdout}\nstderr={res.stderr}"
            )
        return json.loads(json_lines[-1])

    def test_01_btrfs_full_posix_subvol_and_dac_conformance(self) -> None:
        t0 = time.monotonic()
        summary = self._run_kvm_conformance("btrfs")
        elapsed = time.monotonic() - t0
        self.assertTrue(summary["ok"], f"Btrfs conformance failures: {summary}")
        self.assertEqual(summary["fs"], "btrfs")
        self.assertEqual(summary["f_type"], "0x9123683e")
        self.assertEqual(summary["failed"], 0)
        self.assertGreaterEqual(int(summary["passed"]), 250)
        secs = summary["sections"]
        for s_idx in range(7):
            self.assertGreater(secs[s_idx], 0, f"Section {s_idx + 1} executed 0 assertions")
        print(
            f"  [PASS test_01/btrfs_posix_conformance] assertions={summary['passed']} "
            f"failed=0 sections={secs} btrfs_check=OK ({elapsed:.2f}s)"
        )

    def test_02_ext4_cross_filesystem_posix_parity(self) -> None:
        t0 = time.monotonic()
        summary = self._run_kvm_conformance("ext4")
        elapsed = time.monotonic() - t0
        self.assertTrue(summary["ok"], f"ext4 conformance failures: {summary}")
        self.assertEqual(summary["fs"], "ext4")
        self.assertEqual(summary["f_type"], "0xef53")
        self.assertEqual(summary["failed"], 0)
        self.assertGreaterEqual(int(summary["passed"]), 200)
        secs = summary["sections"]
        for s_idx in range(6):
            self.assertGreater(secs[s_idx], 0, f"Section {s_idx + 1} executed 0 assertions")
        self.assertEqual(secs[6], 0)
        print(
            f"  [PASS test_02/ext4_posix_parity] assertions={summary['passed']} "
            f"failed=0 sections={secs[:6]} e2fsck=OK ({elapsed:.2f}s)"
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
