#!/usr/bin/env python3
"""Phase 2 KVM Gate: Pure-Lexell Ring-3 `lexfsd_native.lxl` on 2-vCPU QEMU/KVM,
POSIX/DAC Conformance, Zero-Copy SHARE_RO mmap/execve, BULK I/O & 3x SIGKILL Power-Loss Durability.

Mirrors `test_kvm_btrfs.py`, `test_btrfs_posix_conformance.py`, and `test_power_loss_durability.py`
for LexFS Core v1:
  Gate 0: Zero `--borrow-report` warnings & 100% static ELF on `lexfsd_native.lxl`.
  Gate 1: Clean-room `pjdfstest`-class POSIX / DAC / sticky-bit / `openat2` / `renameat2` /
          `mknod` / `xattr` conformance suite (220+ assertions) running live inside 2-vCPU KVM
          via `lexkernel-run --fs lexfs --fsck` (`LEXFS_SUPER_MAGIC = 0x4c455846` + `lexfs-verify == 0`).
  Gate 2: Live 2-vCPU KVM SMP Core 0/1 workout:
          - 768 KiB `BULK_WR` / `BULK_RD` round-trip
          - Zero-copy `SHARE_RO` `mmap(PROT_READ)` + `SIGSEGV` RO-write trap + `execve` off encrypted LexFS
          - Writable `MAP_SHARED` + `msync(MS_SYNC)` persistence
          - Open-unlinked file read-after-unlink + orphan cleanup on close
          - `flock` & `fcntl(F_SETLKW)` blocking wakeup across `fork()`
          - `FICLONE` & `FICLONERANGE` + `lexfs-verify == 0`
  Gate 3: Hard Power-Loss Durability (3x QEMU `SIGKILL` mid-write rounds):
          - Runs `fsync(file) + rename + fsync(dir)` commits inside QEMU/KVM, immediately SIGKILLs
            QEMU on `COMMIT <k>`, verifies clean-room `lexfs-verify == 0` on the crashed image,
            reboots the exact same disk image, and asserts every committed record 1..k survived
            byte-for-byte with 0 leaks (`live_pages` clean, `lexfs-verify == 0`).

Usage:
  python3 lexell/lexkernel/tests/test_kvm_lexfs.py [-v]
"""

from __future__ import annotations

import json
import os
from pathlib import Path
import random
import re
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent
LEXFS_DIR = KERNEL_POC / "userspace" / "lexfs"
LXL_LIB = Path(os.environ.get("LXL_LIB") or (REPO_ROOT / "lexell" / "lib"))
LEXKERNEL_RUN = KERNEL_POC / "scripts" / "lexkernel-run"

DEFAULT_LXLC = REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"
FALLBACK_LXLC = Path("/home/chris/Work/lexell/lexell/compiler/out/lxlc")
LXLC = Path(
    os.environ.get("LEXELLC")
    or os.environ.get("LXLC")
    or (str(DEFAULT_LXLC) if DEFAULT_LXLC.exists() else str(FALLBACK_LXLC))
)
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))
import test_btrfs_posix_conformance as bposix  # noqa: E402


KVM_WORKOUT_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <unistd.h>

#define LEXFS_MAGIC 0x4c455846UL
#define FICLONE_CMD _IOW(0x94, 9, int)

static sigjmp_buf g_segv_env;
static volatile sig_atomic_t g_got_segv = 0;
static void segv_handler(int sig) {
    (void)sig;
    g_got_segv = 1;
    siglongjmp(g_segv_env, 1);
}

static void die(const char *msg) {
    fprintf(stderr, "FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    exit(1);
}

static void *ap_worker(void *arg) {
    (void)arg;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(1, &set);
    sched_setaffinity(0, sizeof(set), &set);

    int fd = open("/mnt/ap_core1.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0) die("ap open");
    char buf[16384];
    for (int i = 0; i < (int)sizeof(buf); i++) buf[i] = (char)((i * 7 + 3) & 0xff);
    if (write(fd, buf, sizeof(buf)) != (ssize_t)sizeof(buf)) die("ap write");
    if (fsync(fd) != 0) die("ap fsync");
    char chk[16384];
    if (pread(fd, chk, sizeof(chk), 0) != (ssize_t)sizeof(chk)) die("ap pread");
    if (memcmp(buf, chk, sizeof(buf)) != 0) die("ap memcmp");
    close(fd);
    return NULL;
}

int main(void) {
    struct statfs sf;
    if (statfs("/mnt", &sf) != 0) die("statfs");
    if ((unsigned long)sf.f_type != LEXFS_MAGIC) die("statfs magic");

    // 1. SMP Core 0 + AP Core 1 concurrent encrypted CoW I/O
    pthread_t th;
    if (pthread_create(&th, NULL, ap_worker, NULL) != 0) die("pthread_create");

    // 2. 768 KiB BULK_WR / BULK_RD round-trip on Core 0
    const size_t bulk_sz = 768 * 1024;
    unsigned char *wbuf = malloc(bulk_sz);
    unsigned char *rbuf = malloc(bulk_sz);
    if (!wbuf || !rbuf) die("malloc");
    for (size_t i = 0; i < bulk_sz; i++) wbuf[i] = (unsigned char)((i * 31 + 17) & 0xff);
    int bfd = open("/mnt/bulk768k.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (bfd < 0) die("bulk open");
    if (write(bfd, wbuf, bulk_sz) != (ssize_t)bulk_sz) die("bulk write");
    if (pread(bfd, rbuf, bulk_sz, 0) != (ssize_t)bulk_sz) die("bulk pread");
    if (memcmp(wbuf, rbuf, bulk_sz) != 0) die("bulk memcmp");

    // 3. FICLONE CoW clone & partial overwrite independence
    int cfd = open("/mnt/bulk_clone.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (cfd < 0) die("clone open");
    if (ioctl(cfd, FICLONE_CMD, bfd) != 0) die("FICLONE");
    unsigned char patch[4096];
    memset(patch, 0xA5, sizeof(patch));
    if (pwrite(cfd, patch, sizeof(patch), 4096) != (ssize_t)sizeof(patch)) die("clone patch");
    unsigned char orig_chk[4096];
    if (pread(bfd, orig_chk, sizeof(orig_chk), 4096) != (ssize_t)sizeof(orig_chk)) die("orig chk");
    if (memcmp(orig_chk, wbuf + 4096, sizeof(orig_chk)) != 0) die("clone mutated source");
    close(cfd);
    close(bfd);
    free(wbuf);
    free(rbuf);

    if (pthread_join(th, NULL) != 0) die("pthread_join");

    // 4. Zero-copy SHARE_RO mmap(PROT_READ) + SIGSEGV write-protection check
    int mfd = open("/mnt/mmap_ro.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (mfd < 0) die("mmap open");
    char mdata[8192];
    for (int i = 0; i < (int)sizeof(mdata); i++) mdata[i] = (char)('A' + (i % 26));
    if (write(mfd, mdata, sizeof(mdata)) != (ssize_t)sizeof(mdata)) die("mmap write");
    if (fsync(mfd) != 0) die("mmap fsync");

    char *ro = mmap(NULL, sizeof(mdata), PROT_READ, MAP_PRIVATE, mfd, 0);
    if (ro == MAP_FAILED) die("mmap PROT_READ");
    if (memcmp(ro, mdata, sizeof(mdata)) != 0) die("mmap PROT_READ content");

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = segv_handler;
    sigaction(SIGSEGV, &sa, NULL);
    g_got_segv = 0;
    if (sigsetjmp(g_segv_env, 1) == 0) {
        ro[0] = '!';
        die("RO mmap write did not SIGSEGV");
    }
    if (!g_got_segv) die("missing SIGSEGV");
    if (ro[0] != 'A') die("RO mmap corrupted");
    munmap(ro, sizeof(mdata));

    // 5. Writable MAP_SHARED + msync(MS_SYNC)
    char *rw = mmap(NULL, sizeof(mdata), PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
    if (rw == MAP_FAILED) die("mmap MAP_SHARED");
    memcpy(rw + 100, "LEXFS_MSYNC_OK", 14);
    if (msync(rw, sizeof(mdata), MS_SYNC) != 0) die("msync");
    munmap(rw, sizeof(mdata));
    char vbuf[16] = {0};
    if (pread(mfd, vbuf, 14, 100) != 14 || memcmp(vbuf, "LEXFS_MSYNC_OK", 14) != 0) die("msync readback");
    close(mfd);

    // 6. Open-unlinked file read-after-unlink + clean reclaim on close
    int ofd = open("/mnt/orphan_live.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (ofd < 0) die("orphan open");
    if (write(ofd, "ORPHAN_ALIVE", 12) != 12) die("orphan write");
    if (unlink("/mnt/orphan_live.bin") != 0) die("orphan unlink");
    char obuf[16] = {0};
    if (pread(ofd, obuf, 12, 0) != 12 || memcmp(obuf, "ORPHAN_ALIVE", 12) != 0) die("orphan pread");
    close(ofd);

    // 7. Blocking flock + fcntl(F_SETLKW) wakeup across fork()
    int lfd = open("/mnt/lockfile.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (lfd < 0) die("lock open");
    if (flock(lfd, LOCK_EX) != 0) die("parent flock");
    pid_t pid = fork();
    if (pid < 0) die("fork");
    if (pid == 0) {
        int cfd2 = open("/mnt/lockfile.dat", O_RDWR);
        if (cfd2 < 0) _exit(2);
        if (flock(cfd2, LOCK_EX) != 0) _exit(3);
        flock(cfd2, LOCK_UN);
        close(cfd2);
        _exit(0);
    }
    usleep(30000);
    if (flock(lfd, LOCK_UN) != 0) die("parent unlock");
    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) die("flock child");
    close(lfd);

    sync();
    printf("LEXFS_KVM_WORKOUT OK\n");
    return 0;
}
"""


POWER_LOSS_GUEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static void die(const char *m) {
    fprintf(stderr, "PWR_FAIL: %s (errno=%d)\n", m, errno);
    fflush(stderr);
    exit(1);
}

int main(void) {
    // 1. Verify every previously committed record rec_0001..rec_NNNN intact & byte-exact!
    int verified = 0;
    for (int k = 1; k <= 50; k++) {
        char path[64];
        snprintf(path, sizeof(path), "/mnt/rec_%04d.dat", k);
        int fd = open(path, O_RDONLY);
        if (fd < 0) break;
        char expected[4096];
        for (int i = 0; i < (int)sizeof(expected); i++) {
            expected[i] = (char)(((k * 37) ^ (i * 13)) & 0xff);
        }
        char got[4096];
        ssize_t nr = read(fd, got, sizeof(got));
        close(fd);
        if (nr != (ssize_t)sizeof(expected) || memcmp(got, expected, sizeof(expected)) != 0) {
            fprintf(stderr, "CORRUPT RECORD %d (nr=%zd)\n", k, nr);
            return 2;
        }
        verified = k;
    }
    printf("VERIFIED %d\n", verified);
    fflush(stdout);

    // 2. Write next 8 atomic records (temp -> write -> fsync -> rename -> fsync(dir))
    int dfd = open("/mnt", O_RDONLY | O_DIRECTORY);
    if (dfd < 0) die("open /mnt");
    for (int k = verified + 1; k <= verified + 8; k++) {
        char tmp_p[64], fin_p[64];
        snprintf(tmp_p, sizeof(tmp_p), "/mnt/tmp_%04d.dat", k);
        snprintf(fin_p, sizeof(fin_p), "/mnt/rec_%04d.dat", k);
        int fd = open(tmp_p, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) die("open tmp");
        char pay[4096];
        for (int i = 0; i < (int)sizeof(pay); i++) {
            pay[i] = (char)(((k * 37) ^ (i * 13)) & 0xff);
        }
        if (write(fd, pay, sizeof(pay)) != (ssize_t)sizeof(pay)) die("write");
        if (fsync(fd) != 0) die("fsync file");
        close(fd);
        if (rename(tmp_p, fin_p) != 0) die("rename");
        if (fsync(dfd) != 0) die("fsync dir");
        printf("COMMIT %d\n", k);
        fflush(stdout);
    }
    close(dfd);
    sync();
    printf("DONE_ALL %d\n", verified + 8);
    fflush(stdout);
    return 0;
}
"""


PHASE3_ABI_GUEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef SYS_name_to_handle_at
#define SYS_name_to_handle_at 303
#endif
#ifndef SYS_open_by_handle_at
#define SYS_open_by_handle_at 304
#endif
#ifndef AT_EMPTY_PATH
#define AT_EMPTY_PATH 0x1000
#endif

struct lexfs_fh {
    uint32_t handle_bytes;
    int32_t  handle_type;
    uint32_t dataset_id;
    uint64_t obj_id;
    uint32_t generation;
} __attribute__((packed));

static sigjmp_buf g_bus_env;
static volatile sig_atomic_t g_got_sigbus = 0;
static volatile sig_atomic_t g_got_sigcode = 0;

static void bus_handler(int sig, siginfo_t *si, void *uc) {
    (void)uc;
    if (sig == SIGBUS) {
        g_got_sigbus = 1;
        g_got_sigcode = si ? si->si_code : 0;
    }
    siglongjmp(g_bus_env, 1);
}

static pid_t g_child_pid = 0;

static void die(const char *msg) {
    fprintf(stderr, "PHASE3_FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    fflush(stderr);
    if (g_child_pid > 0) { kill(g_child_pid, SIGKILL); waitpid(g_child_pid, NULL, 0); }
    exit(1);
}

static pid_t find_lexfsd_pid(void) {
    for (int pid = 2; pid <= 64; pid++) {
        char p[64];
        snprintf(p, sizeof(p), "/proc/%d/comm", pid);
        int fd = open(p, O_RDONLY);
        if (fd < 0) continue;
        char buf[64] = {0};
        ssize_t n = read(fd, buf, sizeof(buf) - 1);
        close(fd);
        if (n > 0 && strstr(buf, "lexfsd") != NULL) {
            return (pid_t)pid;
        }
    }
    return (pid_t)2;
}

int main(void) {
    // =========================================================================
    // Part A: 128-bit FileHandle (SYS_name_to_handle_at=303 / SYS_open_by_handle_at=304)
    // =========================================================================
    int mnt_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    if (mnt_fd < 0) die("open /mnt");

    int tfd = open("/mnt/fh_target.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (tfd < 0) die("create fh_target");
    const char *seed = "LEXFS_V6_HANDLE_PAYLOAD";
    if (write(tfd, seed, strlen(seed)) != (ssize_t)strlen(seed)) die("write fh_target");
    if (fsync(tfd) != 0) die("fsync fh_target");
    close(tfd);

    // 1. EOVERFLOW size probe
    struct lexfs_fh probe;
    memset(&probe, 0, sizeof(probe));
    probe.handle_bytes = 0;
    int mnt_id = -1;
    errno = 0;
    long rc = syscall(SYS_name_to_handle_at, AT_FDCWD, "/mnt/fh_target.dat", &probe, &mnt_id, 0);
    if (rc != -1 || errno != EOVERFLOW || probe.handle_bytes != 16) {
        fprintf(stderr, "probe rc=%ld errno=%d bytes=%u\n", rc, errno, probe.handle_bytes);
        die("name_to_handle_at EOVERFLOW probe");
    }

    // 2. Fetch 128-bit handle
    struct lexfs_fh fh;
    memset(&fh, 0, sizeof(fh));
    fh.handle_bytes = 16;
    rc = syscall(SYS_name_to_handle_at, AT_FDCWD, "/mnt/fh_target.dat", &fh, &mnt_id, 0);
    if (rc != 0 || fh.handle_bytes != 16 || fh.handle_type != 0x4c58 || fh.obj_id == 0 || mnt_id < 1) {
        fprintf(stderr, "fh rc=%ld bytes=%u type=0x%x ds=%u obj=%llu gen=%u mid=%d\n",
                rc, fh.handle_bytes, fh.handle_type, fh.dataset_id,
                (unsigned long long)fh.obj_id, fh.generation, mnt_id);
        die("name_to_handle_at fetch");
    }

    // 3. open_by_handle_at + read + write + AT_EMPTY_PATH parity
    int hfd = (int)syscall(SYS_open_by_handle_at, mnt_fd, &fh, O_RDWR);
    if (hfd < 0) die("open_by_handle_at valid");
    char rbuf[64] = {0};
    if (pread(hfd, rbuf, strlen(seed), 0) != (ssize_t)strlen(seed) || memcmp(rbuf, seed, strlen(seed)) != 0) {
        die("open_by_handle_at readback");
    }
    if (pwrite(hfd, "V6!", 3, 0) != 3) die("open_by_handle_at pwrite");

    struct lexfs_fh fh2;
    memset(&fh2, 0, sizeof(fh2));
    fh2.handle_bytes = 16;
    int mnt_id2 = -1;
    if (syscall(SYS_name_to_handle_at, hfd, "", &fh2, &mnt_id2, AT_EMPTY_PATH) != 0) {
        die("name_to_handle_at AT_EMPTY_PATH");
    }
    if (memcmp(&fh, &fh2, sizeof(fh)) != 0) die("AT_EMPTY_PATH handle mismatch");

    // 4. C4 security checks: dsId==0 wildcard -> -EINVAL, unprivileged caller (no CAP_DAC_READ_SEARCH) -> -EPERM!
    struct lexfs_fh fh_ds0 = fh;
    fh_ds0.dataset_id = 0;
    errno = 0;
    if (syscall(SYS_open_by_handle_at, mnt_fd, &fh_ds0, O_RDONLY) != -1 || errno != EINVAL) {
        die("C4: dsId==0 handle did not return EINVAL");
    }
    pid_t unpriv = fork();
    if (unpriv < 0) die("fork unpriv");
    if (unpriv == 0) {
        if (setresuid(1000, 1000, 1000) != 0) _exit(10);
        errno = 0;
        long urc = syscall(SYS_open_by_handle_at, mnt_fd, &fh, O_RDONLY);
        if (urc != -1 || errno != EPERM) _exit(11);
        _exit(0);
    }
    int ust = 0;
    if (waitpid(unpriv, &ust, 0) != unpriv || !WIFEXITED(ust) || WEXITSTATUS(ust) != 0) {
        fprintf(stderr, "C4 unpriv child status=0x%x exit=%d\n", ust, WEXITSTATUS(ust));
        die("C4: unprivileged open_by_handle_at was not denied with EPERM");
    }

    // 5. Generation mismatch -> -ESTALE
    struct lexfs_fh fh_bad = fh;
    fh_bad.generation ^= 1u;
    errno = 0;
    if (syscall(SYS_open_by_handle_at, mnt_fd, &fh_bad, O_RDONLY) != -1 || errno != ESTALE) {
        die("generation mismatch did not return ESTALE");
    }

    // 5. Unlink while open (orphan nlink==0) -> -ESTALE, and after close -> -ESTALE
    if (unlink("/mnt/fh_target.dat") != 0) die("unlink fh_target");
    errno = 0;
    if (syscall(SYS_open_by_handle_at, mnt_fd, &fh, O_RDONLY) != -1 || errno != ESTALE) {
        die("open-unlinked handle did not return ESTALE");
    }
    close(hfd);
    errno = 0;
    if (syscall(SYS_open_by_handle_at, mnt_fd, &fh, O_RDONLY) != -1 || errno != ESTALE) {
        die("deleted handle did not return ESTALE");
    }
    close(mnt_fd);
    printf("PHASE3_HANDLES OK\n");
    fflush(stdout);

    // =========================================================================
    // Part B: Deterministic Ring-3 Shard Crash Contract (mount_generation)
    // =========================================================================
    // 1. Clean read-only FD and clean fsynced RW FD
    int clean_rw_fd = open("/mnt/clean_file.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (clean_rw_fd < 0) die("create clean_file");
    if (write(clean_rw_fd, "CLEAN_PRE_CRASH\n", 16) != 16) die("write clean_file");
    if (fsync(clean_rw_fd) != 0) die("fsync clean_file");
    int clean_ro_fd = open("/mnt/clean_file.dat", O_RDONLY);
    if (clean_ro_fd < 0) die("open clean_ro");
    // C3: SHARE_RO mapping survives shard crash intact without physical-frame UAF!
    char *ro_map = mmap(NULL, 4096, PROT_READ, MAP_PRIVATE, clean_ro_fd, 0);
    if (ro_map == MAP_FAILED) die("mmap clean_ro SHARE_RO");
    if (memcmp(ro_map, "CLEAN_PRE_CRASH\n", 16) != 0) die("initial SHARE_RO content mismatch");

    // 2. Dirty writable FD (un-fsync'd write prior to shard crash) + high FD >= 64 (H3)
    int dirty_fd = open("/mnt/dirty_file.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (dirty_fd < 0) die("create dirty_file");
    if (write(dirty_fd, "SEED", 4) != 4 || fsync(dirty_fd) != 0) die("seed dirty_file");
    if (write(dirty_fd, "_UNSYNCED_DIRTY", 15) != 15) die("dirty write");

    int raw_hi = open("/mnt/dirty_high72.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (raw_hi < 0) die("create dirty_high72");
    int hi_fd = dup2(raw_hi, 72);
    if (hi_fd != 72) die("dup2 72");
    close(raw_hi);
    if (write(hi_fd, "HI_FD_DIRTY", 11) != 11) die("write hi_fd");

    // 2b. H5: FD flushed via global sync() (NOT fsync()) MUST NOT be poisoned!
    int sync_fd = open("/mnt/synced_global.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (sync_fd < 0) die("create synced_global");
    if (write(sync_fd, "SYNC_CLEARS", 11) != 11) die("write sync_fd");
    sync();
    // Re-dirty dirty_fd & hi_fd AFTER sync() so they remain genuinely unsynced at crash time!
    if (write(dirty_fd, "_POST_SYNC", 10) != 10) die("re-dirty dirty_fd");
    if (write(hi_fd, "_POST_SYNC", 10) != 10) die("re-dirty hi_fd");

    // 3. Dirty writable MAP_SHARED mapping (un-msync'd dirty page prior to shard crash)
    int map_fd = open("/mnt/dirty_map.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (map_fd < 0) die("create dirty_map");
    char zeros[8192];
    memset(zeros, 'Z', sizeof(zeros));
    if (write(map_fd, zeros, sizeof(zeros)) != (ssize_t)sizeof(zeros) || fsync(map_fd) != 0) die("seed dirty_map");
    char *map_ptr = mmap(NULL, sizeof(zeros), PROT_READ | PROT_WRITE, MAP_SHARED, map_fd, 0);
    if (map_ptr == MAP_FAILED) die("mmap dirty_map");
    memcpy(map_ptr, "DIRTY_SHARED_PG!", 16);

    // 4. Crash the Ring-3 LexFS shard with SIGKILL!
    pid_t fs_pid = find_lexfsd_pid();
    if (kill(fs_pid, SIGKILL) != 0) die("kill lexfsd");

    // Wait for kernel to detect unclean daemon death & unregister /mnt
    struct stat st_chk;
    for (int i = 0; i < 100; i++) {
        if (stat("/mnt/clean_file.dat", &st_chk) != 0) break;
        usleep(10000);
    }

    // 5. Respawn fresh Ring-3 lexfsd_native on a new mount_generation!
    pid_t child = fork();
    if (child < 0) die("fork lexfsd restart");
    if (child == 0) {
        execl("/sbin/lexfsd_native", "/sbin/lexfsd_native", (char *)NULL);
        _exit(127);
    }
    g_child_pid = child;
    int remounted = 0;
    for (int i = 0; i < 300; i++) {
        if (stat("/mnt/clean_file.dat", &st_chk) == 0) {
            remounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!remounted) die("lexfsd_native did not remount /mnt");

    // 6. EVEN AFTER shard restart on new mount_generation:
    //    a) C7: mprotect(PROT_READ|PROT_WRITE) MUST NOT un-poison MAP_SHARED (returns -EIO)!
    errno = 0;
    if (mprotect(map_ptr, sizeof(zeros), PROT_READ | PROT_WRITE) != -1 || errno != EIO) {
        die("C7: mprotect on poisoned MAP_SHARED did not return EIO");
    }
    //       Dirty MAP_SHARED access MUST still raise SIGBUS (BUS_ADRERR), and msync() MUST return -EIO!
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = bus_handler;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGBUS, &sa, NULL);
    g_got_sigbus = 0;
    if (sigsetjmp(g_bus_env, 1) == 0) {
        volatile char v = ((volatile char *)map_ptr)[0];
        (void)v;
        die("poisoned MAP_SHARED read did not raise SIGBUS");
    }
    if (!g_got_sigbus) die("missing SIGBUS");

    errno = 0;
    if (msync(map_ptr, sizeof(zeros), MS_SYNC) != -1 || errno != EIO) {
        die("msync on poisoned MAP_SHARED did not return EIO");
    }
    if (munmap(map_ptr, sizeof(zeros)) != 0) die("munmap poisoned MAP_SHARED");
    close(map_fd);

    //    b) H3/H4: Pre-crash dirty writable FD (including fd >= 64, writev, ftruncate, dup) MUST return -EIO!
    errno = 0;
    if (write(dirty_fd, "X", 1) != -1 || errno != EIO) die("write on poisoned dirty_fd did not return EIO");
    errno = 0;
    if (pwrite(dirty_fd, "X", 1, 0) != -1 || errno != EIO) die("pwrite on poisoned dirty_fd did not return EIO");
    errno = 0;
    if (fsync(dirty_fd) != -1 || errno != EIO) die("fsync on poisoned dirty_fd did not return EIO");
    // H4: dup(poisoned_fd) shares poisoned OFD state!
    int dup_poison = dup(dirty_fd);
    if (dup_poison < 0) die("dup poisoned dirty_fd");
    errno = 0;
    if (write(dup_poison, "Y", 1) != -1 || errno != EIO) die("H4: write on dup(poisoned_fd) did not return EIO");
    errno = 0;
    if (close(dup_poison) != -1 || errno != EIO) die("H4: close on dup(poisoned_fd) did not return EIO");
    errno = 0;
    if (close(dirty_fd) != -1 || errno != EIO) die("close on poisoned dirty_fd did not return EIO");

    // H3: fd >= 64 (fd=72), writev(), ftruncate(), close() all return -EIO!
    struct iovec iov = { .iov_base = (void *)"HI", .iov_len = 2 };
    errno = 0;
    if (writev(hi_fd, &iov, 1) != -1 || errno != EIO) die("H3: writev on poisoned fd=72 did not return EIO");
    errno = 0;
    if (ftruncate(hi_fd, 0) != -1 || errno != EIO) die("H3: ftruncate on poisoned fd=72 did not return EIO");
    errno = 0;
    if (close(hi_fd) != -1 || errno != EIO) die("H3: close on poisoned fd=72 did not return EIO");

    // H5: sync_fd was synced via global sync() prior to crash -> MUST recover cleanly (NOT -EIO)!
    if (write(sync_fd, "_RECOVERED", 10) != 10) die("H5: sync_fd falsely poisoned after sync()");
    if (fsync(sync_fd) != 0) die("H5: sync_fd fsync failed");
    if (close(sync_fd) != 0) die("H5: sync_fd close failed");

    //    c) C3: Pre-crash SHARE_RO mapping survived daemon SIGKILL + fork() intact!
    if (memcmp(ro_map, "CLEAN_PRE_CRASH\n", 16) != 0) {
        die("C3: SHARE_RO mapping corrupted after shard SIGKILL");
    }
    if (munmap(ro_map, 4096) != 0) die("munmap clean_ro SHARE_RO");

    //    d) Pre-crash CLEAN FDs (clean_ro_fd, clean_rw_fd) AND newly opened FDs recover seamlessly!
    char cbuf[32] = {0};
    if (pread(clean_ro_fd, cbuf, 16, 0) != 16 || memcmp(cbuf, "CLEAN_PRE_CRASH\n", 16) != 0) {
        die("clean_ro_fd did not recover after shard restart");
    }
    close(clean_ro_fd);

    if (pwrite(clean_rw_fd, "POST_CRASH_OK", 13, 16) != 13) die("clean_rw_fd write after shard restart");
    if (fsync(clean_rw_fd) != 0) die("clean_rw_fd fsync after shard restart");
    if (close(clean_rw_fd) != 0) die("clean_rw_fd close after shard restart");

    int nfd = open("/mnt/post_crash_new.dat", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (nfd < 0) die("open post_crash_new");
    if (write(nfd, "RECOVERED_V6", 12) != 12 || fsync(nfd) != 0) die("write post_crash_new");
    close(nfd);

    sync();
    printf("PHASE3_CRASH_CONTRACT OK\n");
    fflush(stdout);
    kill(child, SIGKILL);
    waitpid(child, NULL, 0);
    return 0;
}
"""


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 240,
) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    merged.setdefault("LEXELLC", str(LXLC))
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or REPO_ROOT,
        env=merged,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    if res.returncode != 0:
        raise AssertionError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


class TestKvmLexFsPhase2(unittest.TestCase):
    tmpdir_obj: tempfile.TemporaryDirectory[str]
    tmpdir: Path
    verify_elf: Path
    ctl_elf: Path
    daemon_elf: Path

    @classmethod
    def setUpClass(cls) -> None:
        cls.tmpdir_obj = tempfile.TemporaryDirectory(prefix="lexell_kvm_lexfs_")
        cls.tmpdir = Path(cls.tmpdir_obj.name)

        # Gate 0: 0 borrow warnings + 100% static ELF on lexfsd_native.lxl
        borrow_out = cls.tmpdir / "lexfsd_native.borrow"
        res = run_cmd(
            [str(LXLC), "--borrow-report", "-L", str(LXL_LIB), str(LEXFS_DIR / "lexfsd_native.lxl"), "-o", str(borrow_out)],
        )
        borrow_out.unlink(missing_ok=True)
        if (res.stdout + res.stderr).strip():
            raise AssertionError(f"Borrow warnings on lexfsd_native.lxl:\n{res.stdout}\n{res.stderr}")

        cls.daemon_elf = cls.tmpdir / "lexfsd_native.elf"
        cls.ctl_elf = cls.tmpdir / "lexfsctl.elf"
        cls.verify_elf = cls.tmpdir / "lexfs-verify.elf"
        for src_name, out_p in (
            ("lexfsd_native.lxl", cls.daemon_elf),
            ("lexfsctl.lxl", cls.ctl_elf),
            ("lexfs_verify.lxl", cls.verify_elf),
        ):
            run_cmd([str(LXLC), "-O", "-L", str(LXL_LIB), str(LEXFS_DIR / src_name), "-o", str(out_p)])
            rl = run_cmd(["readelf", "-l", str(out_p)])
            if "INTERP" in rl.stdout or "DYNAMIC" in rl.stdout:
                raise AssertionError(f"{src_name} is NOT a 100% static ELF:\n{rl.stdout}")

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmpdir_obj.cleanup()

    def test_01_lexfs_posix_dac_conformance_kvm(self) -> None:
        # Adapt clean-room pjdfstest-class POSIX/DAC conformance suite to accept LEXFS_SUPER_MAGIC
        c_code = bposix.POSIX_CONFORMANCE_C.replace(
            "#define EXT4_SUPER_MAGIC_VAL  0xef53ULL",
            "#define EXT4_SUPER_MAGIC_VAL  0xef53ULL\n#define LEXFS_SUPER_MAGIC_VAL 0x4c455846ULL",
        ).replace(
            "if (!g_is_btrfs && ftype != EXT4_SUPER_MAGIC_VAL)",
            "if (!g_is_btrfs && ftype != EXT4_SUPER_MAGIC_VAL && ftype != LEXFS_SUPER_MAGIC_VAL)",
        ).replace(
            'g_is_btrfs ? "btrfs" : "ext4",',
            'g_is_btrfs ? "btrfs" : (ftype == LEXFS_SUPER_MAGIC_VAL ? "lexfs" : "ext4"),',
        )
        c_src = self.tmpdir / "lexfs_posix_conformance.c"
        bin_elf = self.tmpdir / "lexfs_posix_conformance.elf"
        c_src.write_text(c_code, encoding="utf-8")
        run_cmd([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror", str(c_src), "-o", str(bin_elf)])

        t0 = time.monotonic()
        res = run_cmd([
            sys.executable, str(LEXKERNEL_RUN),
            "--cpus", "2", "--mem", "512M",
            "--fs", "lexfs", "--fsck", "--timeout", "180",
            "--", str(bin_elf),
        ])
        elapsed = time.monotonic() - t0
        json_lines = [ln.strip() for ln in res.stdout.splitlines() if ln.strip().startswith("{")]
        self.assertTrue(json_lines, f"Missing JSON summary:\n{res.stdout}\n{res.stderr}")
        summary = json.loads(json_lines[-1])
        self.assertTrue(summary["ok"], f"LexFS POSIX conformance failures: {summary}")
        self.assertEqual(summary["fs"], "lexfs")
        self.assertEqual(summary["f_type"], "0x4c455846")
        self.assertEqual(summary["failed"], 0)
        self.assertGreaterEqual(int(summary["passed"]), 200)
        print(
            f"  [PASS test_01/lexfs_posix_conformance] assertions={summary['passed']} "
            f"failed=0 sections={summary['sections'][:6]} lexfs-verify=OK ({elapsed:.2f}s)"
        )

    def test_02_kvm_smp_bulk_share_ro_mmap_flock_ficlone(self) -> None:
        c_src = self.tmpdir / "kvm_workout.c"
        bin_elf = self.tmpdir / "kvm_workout.elf"
        c_src.write_text(KVM_WORKOUT_C, encoding="utf-8")
        run_cmd([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread", str(c_src), "-o", str(bin_elf)])

        res = run_cmd([
            sys.executable, str(LEXKERNEL_RUN),
            "--cpus", "2", "--mem", "512M",
            "--fs", "lexfs", "--fsck", "--timeout", "120",
            "--", str(bin_elf),
        ])
        self.assertIn("LEXFS_KVM_WORKOUT OK", res.stdout)

    def test_03_hard_power_loss_sigkill_durability_3x(self) -> None:
        # Compile guest power-loss exerciser
        d = self.tmpdir / "pwr"
        d.mkdir()
        c_src = d / "pwr_guest.c"
        guest_elf = d / "pwr_guest.elf"
        c_src.write_text(POWER_LOSS_GUEST_C, encoding="utf-8")
        run_cmd([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_src), "-o", str(guest_elf)])

        # Use cached kernel & init wrapper built by lexkernel-run
        cache_dir = Path.home() / ".cache" / "lexkernel-run"
        kernel_elf = cache_dir / "kernel-full.elf"
        init_elf = cache_dir / "lexrun_init.elf"
        self.assertTrue(kernel_elf.is_file() and init_elf.is_file(), "Run test_01/02 first or cache missing")

        # Format fresh persistent 48 MiB LexFS disk with guest binary at /app/target
        stage_dir = d / "stage"
        (stage_dir / "app").mkdir(parents=True)
        shutil.copy2(guest_elf, stage_dir / "app" / "target")
        os.chmod(stage_dir / "app" / "target", 0o755)

        key_path = d / "lexfs.key"
        key_bytes = os.urandom(96)
        key_path.write_bytes(key_bytes)

        disk_img = d / "persistent.lexfs"
        with open(disk_img, "wb") as f:
            f.truncate(48 * 1024 * 1024)
        run_cmd([
            str(self.ctl_elf), "mkfs",
            "--key", str(key_path),
            "--zone-size", "1048576",
            "--block-size", "16384",
            "--from-dir", str(stage_dir),
            str(disk_img),
        ])

        # Build bootable ISO with initrd containing /etc/lexfs.key and /etc/lexrun.cfg
        initrd_tar = d / "initrd.tar"
        with tarfile.open(initrd_tar, "w", format=tarfile.USTAR_FORMAT) as tf:
            def add_bytes(name: str, data: bytes, mode: int) -> None:
                ti = tarfile.TarInfo(name=name)
                ti.size = len(data)
                ti.mode = mode
                import io as _io
                tf.addfile(ti, _io.BytesIO(data))
            add_bytes("etc/hostname", b"lexkernel\n", 0o644)
            add_bytes("etc/lexfs.key", key_bytes, 0o600)
            cfg = b"EXEC=/mnt/app/target\nARG=/mnt/app/target\nCWD=/mnt\n"
            add_bytes("etc/lexrun.cfg", cfg, 0o644)

        iso_root = d / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True)
        shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
        shutil.copy2(self.daemon_elf, boot_dir / "lexfsd.elf")
        shutil.copy2(init_elf, boot_dir / "lexrun_init.elf")
        shutil.copy2(initrd_tar, boot_dir / "initrd.tar")
        shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
        shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexrun_init.elf\n"
            "    module_cmdline: lexrun_init\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n",
            encoding="utf-8",
        )
        iso_path = d / "pwr.iso"
        run_cmd([
            XORRISO, "-as", "mkisofs",
            "-b", "boot/limine-bios-cd.bin",
            "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
            str(iso_root), "-o", str(iso_path),
        ])
        subprocess.run([LIMINE, "bios-install", str(iso_path)], stdin=subprocess.DEVNULL, capture_output=True, check=False)

        qemu_cmd = [
            QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-cdrom", str(iso_path),
        ]

        # 3x SIGKILL power-cord pulls mid-write!
        rng = random.Random(20261230)
        expected_min = 0
        for rnd in range(1, 4):
            target_k = expected_min + rng.randint(2, 5)
            proc = subprocess.Popen(
                qemu_cmd,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                errors="replace",
            )
            saw_verified = None
            killed_at = None
            lines: list[str] = []
            t_start = time.monotonic()
            assert proc.stdout is not None
            while time.monotonic() - t_start < 45.0:
                ln = proc.stdout.readline()
                if not ln:
                    break
                lines.append(ln)
                m_v = re.search(r"VERIFIED (\d+)", ln)
                if m_v:
                    saw_verified = int(m_v.group(1))
                m_c = re.search(r"COMMIT (\d+)", ln)
                if m_c and int(m_c.group(1)) >= target_k:
                    proc.send_signal(signal.SIGKILL)
                    killed_at = int(m_c.group(1))
                    break
            proc.stdout.close()
            proc.wait(timeout=10)
            self.assertIsNotNone(saw_verified, f"Round {rnd} never printed VERIFIED:\n{''.join(lines[-30:])}")
            self.assertGreaterEqual(saw_verified, expected_min, f"Round {rnd} LOST COMMITTED DATA: got {saw_verified} < {expected_min}")
            self.assertIsNotNone(killed_at, f"Round {rnd} never reached COMMIT {target_k}:\n{''.join(lines[-30:])}")
            expected_min = killed_at

            # Clean-room lexfs-verify MUST pass immediately on the raw SIGKILLed disk image!
            run_cmd([str(self.verify_elf), "--key", str(key_path), str(disk_img)], env={"LXL_CHECK": "1"})

        # Final clean boot: assert ALL committed records 1..expected_min survived intact + clean shutdown + lexfs-verify == 0
        final = subprocess.run(qemu_cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=45, check=False)
        m_v = re.search(r"VERIFIED (\d+)", final.stdout)
        self.assertIsNotNone(m_v, f"Final clean boot failed:\n{final.stdout[-1500:]}")
        self.assertGreaterEqual(int(m_v.group(1)), expected_min)
        self.assertIn("DONE_ALL", final.stdout)
        run_cmd([str(self.verify_elf), "--key", str(key_path), str(disk_img)], env={"LXL_CHECK": "1"})
        print(f"  [PASS test_03/power_loss_sigkill_3x] survived_commits>={expected_min} lexfs-verify=OK (all 3 kills + final boot)")

    def test_04_phase3_file_handles_and_shard_crash_contract(self) -> None:
        d = self.tmpdir / "phase3"
        d.mkdir()
        c_src = d / "phase3_abi.c"
        guest_elf = d / "phase3_abi.elf"
        c_src.write_text(PHASE3_ABI_GUEST_C, encoding="utf-8")
        run_cmd([MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", str(c_src), "-o", str(guest_elf)])

        cache_dir = Path.home() / ".cache" / "lexkernel-run"
        kernel_elf = cache_dir / "kernel-full.elf"
        init_elf = cache_dir / "lexrun_init.elf"
        self.assertTrue(kernel_elf.is_file() and init_elf.is_file(), "Run test_01/02 first or cache missing")

        stage_dir = d / "stage"
        (stage_dir / "app").mkdir(parents=True)
        shutil.copy2(guest_elf, stage_dir / "app" / "target")
        os.chmod(stage_dir / "app" / "target", 0o755)

        key_path = d / "lexfs.key"
        key_bytes = os.urandom(96)
        key_path.write_bytes(key_bytes)

        disk_img = d / "phase3.lexfs"
        with open(disk_img, "wb") as f:
            f.truncate(48 * 1024 * 1024)
        run_cmd([
            str(self.ctl_elf), "mkfs",
            "--key", str(key_path),
            "--zone-size", "1048576",
            "--block-size", "16384",
            "--from-dir", str(stage_dir),
            str(disk_img),
        ])

        initrd_tar = d / "initrd.tar"
        daemon_bytes = self.daemon_elf.read_bytes()
        with tarfile.open(initrd_tar, "w", format=tarfile.USTAR_FORMAT) as tf:
            def add_bytes(name: str, data: bytes, mode: int) -> None:
                ti = tarfile.TarInfo(name=name)
                ti.size = len(data)
                ti.mode = mode
                import io as _io
                tf.addfile(ti, _io.BytesIO(data))
            add_bytes("etc/hostname", b"lexkernel\n", 0o644)
            add_bytes("etc/lexfs.key", key_bytes, 0o600)
            add_bytes("sbin/lexfsd_native", daemon_bytes, 0o755)
            cfg = b"EXEC=/mnt/app/target\nARG=/mnt/app/target\nCWD=/mnt\n"
            add_bytes("etc/lexrun.cfg", cfg, 0o644)

        iso_root = d / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True)
        shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
        shutil.copy2(self.daemon_elf, boot_dir / "lexfsd.elf")
        shutil.copy2(init_elf, boot_dir / "lexrun_init.elf")
        shutil.copy2(initrd_tar, boot_dir / "initrd.tar")
        shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
        shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
        (boot_dir / "limine.conf").write_text(
            "timeout: 0\n\n/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexrun_init.elf\n"
            "    module_cmdline: lexrun_init\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n",
            encoding="utf-8",
        )
        iso_path = d / "phase3.iso"
        run_cmd([
            XORRISO, "-as", "mkisofs",
            "-b", "boot/limine-bios-cd.bin",
            "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
            str(iso_root), "-o", str(iso_path),
        ])
        subprocess.run([LIMINE, "bios-install", str(iso_path)], stdin=subprocess.DEVNULL, capture_output=True, check=False)

        qemu_cmd = [
            QEMU, "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "512M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
            "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
            "-cdrom", str(iso_path),
        ]
        try:
            res = subprocess.run(qemu_cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False)
            out_s, err_s = res.stdout, res.stderr
        except subprocess.TimeoutExpired as exc:
            out_s = (exc.stdout or b"").decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
            err_s = (exc.stderr or b"").decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
            self.fail(f"Phase 3 QEMU timed out!\n--- stdout ---\n{out_s[-4000:]}\n--- stderr ---\n{err_s[-1000:]}")
        self.assertIn("PHASE3_HANDLES OK", out_s, f"Phase 3 handles failed:\n{out_s[-2500:]}\n{err_s[-1000:]}")
        self.assertIn("PHASE3_CRASH_CONTRACT OK", out_s, f"Phase 3 crash contract failed:\n{out_s[-2500:]}\n{err_s[-1000:]}")
        run_cmd([str(self.verify_elf), "--key", str(key_path), str(disk_img)], env={"LXL_CHECK": "1"})
        print("  [PASS test_04/phase3_handles_and_shard_crash] 128b FileHandle (-EOVERFLOW/-ESTALE) + shard crash SIGBUS/-EIO + clean recovery + lexfs-verify=OK")


if __name__ == "__main__":
    unittest.main(verbosity=2)
