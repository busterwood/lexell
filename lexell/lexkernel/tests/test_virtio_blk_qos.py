#!/usr/bin/env python3
"""Live QEMU/KVM VirtIO-Blk SYS_LEXELL_BLK_BATCH QoS & lexbtrfsd QoS Propagation Gate (Issue #12).

Verifies end-to-end on dual-queue MSI-X VirtIO-Blk (`-smp 2`) with `lexbtrfsd.elf` mounted on `/mnt`:
  1. Direct raw `/dev/vda` VirtIO-Blk `SYS_LEXELL_BLK_BATCH` QoS & monotonic clamping:
     - Unprivileged `QOS_BATCH_BG` (`pad == 0` inherit and escalation tags `QOS_LATENCY_SLA`,
       `QOS_INTERACTIVE`, `(1 << 16) | QOS_CRITICAL_SYS`, `0xff`) triggers `blk_batch_deferred > 0`
       with `0` spurious `-EIO`.
     - `QOS_INTERACTIVE` runs 32-entry waves with `0` deferrals when `pad == QOS_INTERACTIVE`,
       and is gated (`blk_batch_deferred` increases) when demoted via `pad == QOS_BATCH_BG`.
     - 64 scattered non-contiguous pages as `QOS_BATCH_BG` complete with `0` errors.
  2. VirtIO-Blk `WaitBlkBatch(waitMask=0)` deferral, entry `freeSlotMask == 0` async parking,
     and same-core overlap:
     - Core 0: fill all 32 VirtIO-Blk slots via `lexring` (`24 BG + 8 SLA`, `freeSlotMask == 0`),
       then immediately invoke `SYS_LEXELL_BLK_BATCH` as `QOS_LATENCY_SLA` (parks cleanly via
       `WaitBlkBatch(waitMask=0)` without busy-spinning and completes with `0` spurious `-EIO`).
     - AP Core 1: two concurrent `QOS_BATCH_BG` threads + one `QOS_LATENCY_SLA` thread pinned to
       Core 1, exercising `WaitBlkBatch(waitMask=0, deferBatch=1)` deferral/wakeup and mid-batch
       SLA overlap (`sla_mid_batch > 0`) with `0` spurious `-EIO`.
  3. Ring-0 LexFS SHM -> Ring-3 `lexbtrfsd.lxl` -> `SYS_LEXELL_BLK_BATCH` QoS propagation:
     - `QOS_BATCH_BG` client writing + `fsync`ing 512 KiB of incompressible data on `/mnt`
       propagates `QOS_BATCH_BG` into `lexbtrfsd`'s `BtrfsDevice.writePhys` (`blk_batch_deferred`
       increases) with byte-for-byte verified contents.
     - `QOS_LATENCY_SLA` client writing + `fsync`ing 512 KiB on `/mnt` causes `0` additional
       `blk_batch_deferred` (proving `lexbtrfsd` resets `curQos` cleanly).
  4. Zero leaked physical frames (`live_pages == baseline`) and host `btrfs check --readonly` == 0.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
KERNEL_POC = TESTS_DIR.parent
REPO_ROOT = KERNEL_POC.parent.parent

LXLC = Path(os.environ.get("LEXELLC") or os.environ.get("LXLC") or (REPO_ROOT / "lexell" / "compiler" / "out" / "lxlc"))
LXL_LIB = REPO_ROOT / "lexell" / "lib"
BTRFS_DIR = KERNEL_POC / "userspace" / "btrfs"
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")
MKFS_BTRFS = Path("/usr/bin/mkfs.btrfs")
BTRFS_BIN = Path("/usr/bin/btrfs")


VIRTIO_QOS_GATE_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_SET_ENCLAVE 1452L
#define SYS_LEXELL_KICK        1457L
#define SYS_LEXELL_BLK_BATCH   1467L
#define SYS_LEXELL_DROP_CAPS   1468L

#define QOS_CRITICAL_SYS 0U
#define QOS_LATENCY_SLA  1U
#define QOS_INTERACTIVE  2U
#define QOS_BATCH_BG     3U

#define LXL_OP_BLK_READ_4K  1U
#define LXL_KICK_F_WAIT_ONE 1U
#define SQ_MASK             63U
#define CQ_MASK             255U
#define BTRFS_SUPER_MAGIC   0x9123683eULL

struct blk_batch_req {
    uint64_t byte_off;
    uint64_t buf_va;
    uint32_t is_write;
    uint32_t pad;
};

struct RingCtrlPage {
    uint32_t sqTail;
    uint32_t needWakeup;
    uint32_t defaultPipeHandle;
    uint8_t  pad0[52];
    uint32_t sqHead;
    uint32_t cqTail;
    uint32_t kernelAwake;
    uint8_t  pad1[52];
    uint32_t cqHead;
    uint8_t  pad2[60];
};

struct SqEntry {
    uint32_t opcode;
    uint32_t handleIdx;
    uint32_t arenaOffset;
    uint32_t byteLen;
    uint64_t sectorOrArg;
    uint64_t coroPtr;
    uint8_t  qosClass;
    uint8_t  enclaveFlags;
    uint16_t deadlineTicks;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

static int read_proc_lexkernel(char *buf, size_t cap) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return 0;
}

static int parse_u64(const char *buf, const char *key, uint64_t *out) {
    const char *p = strstr(buf, key);
    if (!p) return -1;
    p += strlen(key);
    char *end = NULL;
    unsigned long long v = strtoull(p, &end, 10);
    if (end == p) return -1;
    *out = (uint64_t)v;
    return 0;
}

static int read_blk_deferred(uint64_t *def_out) {
    char lk[4096];
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0) return -1;
    if (parse_u64(lk, "blk_batch_deferred=", def_out) != 0) return -1;
    return 0;
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t w = write(fd, p + done, len - done);
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            return -1;
        }
        done += (size_t)w;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t r = read(fd, p + done, len - done);
        if (r <= 0) {
            if (r < 0 && errno == EINTR) continue;
            return -1;
        }
        done += (size_t)r;
    }
    return 0;
}

static void fill_incompressible(uint8_t *buf, size_t len, uint64_t seed) {
    uint64_t s = seed;
    for (size_t i = 0; i < len; i += 8) {
        s = s * 6364136223846793005ULL + 1442695040888963407ULL;
        uint64_t x = s ^ (s >> 29);
        memcpy(buf + i, &x, 8);
    }
}

static int submit_read_wave(int vfd, uint8_t *buf, int count, uint64_t base_blk, uint32_t pad_tag) {
    struct blk_batch_req reqs[64];
    if (count > 64) return -EINVAL;
    for (int i = 0; i < count; i++) {
        reqs[i].byte_off = (base_blk + (uint64_t)i) * 4096ULL;
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
        reqs[i].is_write = 0U;
        reqs[i].pad      = pad_tag;
    }
    long r = syscall(SYS_LEXELL_BLK_BATCH, (long)vfd, reqs, (long)count);
    return (r == (long)count) ? 0 : -EIO;
}

static int drain_ring_cqs(volatile struct RingCtrlPage *ctrl, volatile struct CqEntry *cq,
                          uint32_t *cqh, int want, int *sla_seen, int *bg_seen) {
    int got = 0;
    int spins = 0;
    while (got < want) {
        uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        if (*cqh == tail) {
            (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
            if (++spins > 5000) return -ETIMEDOUT;
            continue;
        }
        while (*cqh != tail && got < want) {
            struct CqEntry e = cq[*cqh & CQ_MASK];
            (*cqh)++;
            __atomic_store_n(&ctrl->cqHead, *cqh, __ATOMIC_RELEASE);
            if (e.result != 4096) return -EIO;
            if ((e.coroPtr & 0xF000ULL) == 0xA000ULL) (*sla_seen)++;
            if ((e.coroPtr & 0xF000ULL) == 0xB000ULL) (*bg_seen)++;
            got++;
        }
    }
    return 0;
}

struct virtio_c1_ctx {
    int vfd;
    volatile int bg_ready;
    volatile int bg_in_syscall;
    volatile int bg_done;
    volatile int bg_err[2];
    volatile int bg_cpu[2];
    volatile int sla_waves;
    volatile int sla_mid_batch;
    volatile int sla_err;
    volatile int sla_cpu;
};

struct bg_arg {
    struct virtio_c1_ctx *st;
    int id;
};

static void *c1_bg_worker(void *arg) {
    struct bg_arg *ba = (struct bg_arg *)arg;
    struct virtio_c1_ctx *st = ba->st;
    int id = ba->id;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) {
        st->bg_err[id] = 101;
        return NULL;
    }
    st->bg_cpu[id] = sched_getcpu();
    const int CNT = 256;
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, (size_t)CNT * 4096U) != 0) {
        st->bg_err[id] = 102;
        return NULL;
    }
    memset(buf, 0, (size_t)CNT * 4096U);
    struct blk_batch_req *reqs = (struct blk_batch_req *)calloc((size_t)CNT, sizeof(*reqs));
    if (!reqs) { free(buf); st->bg_err[id] = 103; return NULL; }
    __atomic_fetch_add(&st->bg_ready, 1, __ATOMIC_RELEASE);
    for (int c = 0; c < 4; c++) {
        for (int i = 0; i < CNT; i++) {
            reqs[i].byte_off = (uint64_t)((id * 256 + c * 32 + i) % 1024) * 4096ULL;
            reqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
            reqs[i].is_write = 0U;
            reqs[i].pad      = (c & 1) ? QOS_LATENCY_SLA : 0U;
        }
        __atomic_fetch_add(&st->bg_in_syscall, 1, __ATOMIC_RELEASE);
        long r = syscall(SYS_LEXELL_BLK_BATCH, (long)st->vfd, reqs, (long)CNT);
        __atomic_fetch_sub(&st->bg_in_syscall, 1, __ATOMIC_RELEASE);
        if (r != (long)CNT) {
            st->bg_err[id] = 104;
            free(reqs);
            free(buf);
            return NULL;
        }
    }
    __atomic_fetch_add(&st->bg_done, 1, __ATOMIC_RELEASE);
    free(reqs);
    free(buf);
    return NULL;
}

static void *c1_sla_worker(void *arg) {
    struct virtio_c1_ctx *st = (struct virtio_c1_ctx *)arg;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L) != 0) {
        st->sla_err = 201;
        return NULL;
    }
    st->sla_cpu = sched_getcpu();
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, 8U * 4096U) != 0) {
        st->sla_err = 202;
        return NULL;
    }
    memset(buf, 0, 8U * 4096U);
    while (__atomic_load_n(&st->bg_ready, __ATOMIC_ACQUIRE) < 2 &&
           st->bg_err[0] == 0 && st->bg_err[1] == 0) {
        sched_yield();
    }
    struct blk_batch_req sreqs[8];
    int w = 0;
    while (__atomic_load_n(&st->bg_done, __ATOMIC_ACQUIRE) < 2 || w < 48) {
        if (st->bg_err[0] != 0 || st->bg_err[1] != 0) break;
        for (int i = 0; i < 8; i++) {
            sreqs[i].byte_off = (uint64_t)((w * 2 + i * 2) % 512) * 4096ULL;
            sreqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
            sreqs[i].is_write = 0U;
            sreqs[i].pad      = QOS_LATENCY_SLA;
        }
        int mid_b = __atomic_load_n(&st->bg_in_syscall, __ATOMIC_ACQUIRE);
        long r = syscall(SYS_LEXELL_BLK_BATCH, (long)st->vfd, sreqs, 8L);
        int mid_a = __atomic_load_n(&st->bg_in_syscall, __ATOMIC_ACQUIRE);
        if (r != 8L) {
            st->sla_err = 203;
            free(buf);
            return NULL;
        }
        if (mid_b > 0 && mid_a > 0) {
            __atomic_fetch_add(&st->sla_mid_batch, 1, __ATOMIC_RELEASE);
        }
        w++;
        __atomic_fetch_add(&st->sla_waves, 1, __ATOMIC_RELEASE);
        if (w >= 256 && __atomic_load_n(&st->bg_done, __ATOMIC_ACQUIRE) >= 2) break;
    }
    free(buf);
    return NULL;
}

int main(void) {
    struct statfs sf;
    if (statfs("/mnt", &sf) != 0 || (uint64_t)sf.f_type != BTRFS_SUPER_MAGIC) {
        printf("[vqos_gate] FAIL /mnt not btrfs (f_type=0x%llx errno=%d)\n",
               (unsigned long long)sf.f_type, errno);
        return 1;
    }
    int vfd = open("/dev/vda", O_RDONLY);
    if (vfd < 0) {
        printf("[vqos_gate] FAIL open(/dev/vda) errno=%d\n", errno);
        return 2;
    }

    /* =========================================================================
     * PHASE 1: Direct VirtIO-Blk /dev/vda QOS_BATCH_BG deferral & clamping
     * ========================================================================= */
    uint64_t def0 = 0;
    if (read_blk_deferred(&def0) != 0) return 3;

    pid_t p1 = fork();
    if (p1 < 0) return 4;
    if (p1 == 0) {
        if (setgid(1000) != 0 || setuid(1000) != 0) _exit(10);
        if (syscall(SYS_LEXELL_DROP_CAPS, ~0ULL) != 0) _exit(11);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) _exit(12);
        uint8_t *buf = (uint8_t *)mmap(NULL, 64U * 4096U, PROT_READ | PROT_WRITE,
                                       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (buf == MAP_FAILED) _exit(13);
        /* Fault pages in scrambled order */
        for (size_t i = 0; i < 64; i++) buf[((i * 19U + 7U) % 64U) * 4096U] = (uint8_t)i;

        uint64_t d_a = 0, d_b = 0, d_c = 0;
        if (read_blk_deferred(&d_a) != 0) _exit(14);
        for (int w = 0; w < 16; w++) {
            if (submit_read_wave(vfd, buf, 32, (uint64_t)(w * 32), 0U) != 0) _exit(15);
        }
        if (read_blk_deferred(&d_b) != 0 || d_b < d_a + 16) _exit(16);

        const uint32_t bad_tags[4] = {
            QOS_LATENCY_SLA,
            QOS_INTERACTIVE,
            (1U << 16) | QOS_CRITICAL_SYS,
            0x000000FFU
        };
        for (int w = 0; w < 16; w++) {
            if (submit_read_wave(vfd, buf, 32, (uint64_t)(w * 32), bad_tags[w & 3]) != 0) _exit(17);
        }
        if (read_blk_deferred(&d_c) != 0 || d_c < d_b + 16) _exit(18);

        /* 64 scattered pages as QOS_BATCH_BG (verifies >30 segs never lock queue or EIO) */
        if (submit_read_wave(vfd, buf, 64, 0ULL, 0U) != 0) _exit(19);
        munmap(buf, 64U * 4096U);
        _exit(0);
    }
    int st1 = 0;
    if (waitpid(p1, &st1, 0) != p1 || !WIFEXITED(st1) || WEXITSTATUS(st1) != 0) {
        printf("[vqos_gate] FAIL phase1 child status=0x%x\n", st1);
        return 5;
    }

    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_INTERACTIVE, 0L, 0L) != 0) return 6;
    uint8_t *pbuf = NULL;
    if (posix_memalign((void **)&pbuf, 4096, 32U * 4096U) != 0) return 7;
    memset(pbuf, 0, 32U * 4096U);
    uint64_t di0 = 0, di1 = 0, di2 = 0;
    if (read_blk_deferred(&di0) != 0) return 8;
    for (int w = 0; w < 8; w++) {
        if (submit_read_wave(vfd, pbuf, 32, (uint64_t)(w * 32), QOS_INTERACTIVE) != 0) return 9;
    }
    if (read_blk_deferred(&di1) != 0 || di1 != di0) {
        printf("[vqos_gate] FAIL phase1 QOS_INTERACTIVE deferred before=%llu after=%llu\n",
               (unsigned long long)di0, (unsigned long long)di1);
        return 10;
    }
    for (int w = 0; w < 8; w++) {
        if (submit_read_wave(vfd, pbuf, 32, (uint64_t)(w * 32), QOS_BATCH_BG) != 0) return 11;
    }
    if (read_blk_deferred(&di2) != 0 || di2 < di1 + 8) {
        printf("[vqos_gate] FAIL phase1 demotion before=%llu after=%llu\n",
               (unsigned long long)di1, (unsigned long long)di2);
        return 12;
    }
    printf("[vqos_gate] PASS phase1 virtio_direct_and_clamp deferred=%llu\n",
           (unsigned long long)(di2 - def0));
    fflush(stdout);

    /* =========================================================================
     * PHASE 2: WaitBlkBatch(waitMask=0) entry freeSlotMask==0 parking + same-core overlap
     * ========================================================================= */
    uint64_t d2_before = 0;
    if (read_blk_deferred(&d2_before) != 0) return 13;

    struct virtio_c1_ctx c1;
    memset(&c1, 0, sizeof(c1));
    c1.vfd = vfd;
    c1.bg_cpu[0] = -1;
    c1.bg_cpu[1] = -1;
    c1.sla_cpu = -1;
    struct bg_arg ba0 = { &c1, 0 };
    struct bg_arg ba1 = { &c1, 1 };

    pthread_t th_sla, th_bg0, th_bg1;
    if (pthread_create(&th_sla, NULL, c1_sla_worker, &c1) != 0) return 14;
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) return 14;
    if (pthread_create(&th_bg0, NULL, c1_bg_worker, &ba0) != 0) return 14;
    if (pthread_create(&th_bg1, NULL, c1_bg_worker, &ba1) != 0) return 14;
    (void)syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L);

    pthread_join(th_bg0, NULL);
    pthread_join(th_bg1, NULL);
    pthread_join(th_sla, NULL);

    uint64_t d2_after = 0;
    if (read_blk_deferred(&d2_after) != 0) return 15;
    if (c1.bg_err[0] != 0 || c1.bg_err[1] != 0 || c1.sla_err != 0 || c1.bg_done != 2 ||
        c1.sla_waves < 48 || c1.sla_mid_batch < 4 || c1.bg_cpu[0] != 1 || c1.bg_cpu[1] != 1 ||
        c1.sla_cpu != 1 || d2_after <= d2_before) {
        printf("[vqos_gate] FAIL phase2 core1 bg_err=(%d,%d) sla_err=%d done=%d sla_w=%d mid=%d cpus=(%d,%d,%d) def=%llu\n",
               c1.bg_err[0], c1.bg_err[1], c1.sla_err, c1.bg_done, c1.sla_waves, c1.sla_mid_batch,
               c1.bg_cpu[0], c1.bg_cpu[1], c1.sla_cpu, (unsigned long long)(d2_after - d2_before));
        return 16;
    }

    /* Phase 3 (lexbtrfsd) forks a child, so run Phase 3 BEFORE SYS_LEXELL_SETUP_RINGS */
    const size_t FILE_SZ = 512U * 1024U;
    uint8_t *wbuf = (uint8_t *)malloc(FILE_SZ);
    uint8_t *rbuf = (uint8_t *)malloc(FILE_SZ);
    if (!wbuf || !rbuf) return 17;
    fill_incompressible(wbuf, FILE_SZ, 0xB7F50001ULL);

    uint64_t d_fs0 = 0, d_fs1 = 0, d_fs2 = 0, d_fs3 = 0;
    if (read_blk_deferred(&d_fs0) != 0) return 18;

    pid_t p3 = fork();
    if (p3 < 0) return 19;
    if (p3 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) _exit(30);
        int fd = open("/mnt/btrfs_qos_bg.bin", O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) _exit(31);
        if (write_all(fd, wbuf, FILE_SZ) != 0) _exit(32);
        if (fsync(fd) != 0) _exit(33);
        close(fd);
        _exit(0);
    }
    int st3 = 0;
    if (waitpid(p3, &st3, 0) != p3 || !WIFEXITED(st3) || WEXITSTATUS(st3) != 0) {
        printf("[vqos_gate] FAIL phase3a lexbtrfsd BG write status=0x%x\n", st3);
        return 20;
    }
    if (read_blk_deferred(&d_fs1) != 0 || d_fs1 <= d_fs0) {
        printf("[vqos_gate] FAIL phase3a lexbtrfsd did not propagate QOS_BATCH_BG: before=%llu after=%llu\n",
               (unsigned long long)d_fs0, (unsigned long long)d_fs1);
        return 21;
    }
    int vfd_bg = open("/mnt/btrfs_qos_bg.bin", O_RDONLY);
    if (vfd_bg < 0 || read_all(vfd_bg, rbuf, FILE_SZ) != 0 || memcmp(wbuf, rbuf, FILE_SZ) != 0) {
        printf("[vqos_gate] FAIL phase3a verify /mnt/btrfs_qos_bg.bin\n");
        return 22;
    }
    close(vfd_bg);

    /* SLA write via lexbtrfsd must cause 0 additional blk_batch_deferred */
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L) != 0) return 23;
    fill_incompressible(wbuf, FILE_SZ, 0xB7F50002ULL);
    if (read_blk_deferred(&d_fs2) != 0) return 24;
    int sfd = open("/mnt/btrfs_qos_sla.bin", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (sfd < 0 || write_all(sfd, wbuf, FILE_SZ) != 0 || fsync(sfd) != 0) {
        printf("[vqos_gate] FAIL phase3b lexbtrfsd SLA write errno=%d\n", errno);
        return 25;
    }
    close(sfd);
    if (read_blk_deferred(&d_fs3) != 0 || d_fs3 != d_fs2) {
        printf("[vqos_gate] FAIL phase3b lexbtrfsd leaked QOS_BATCH_BG onto SLA: before=%llu after=%llu\n",
               (unsigned long long)d_fs2, (unsigned long long)d_fs3);
        return 26;
    }
    int vfd_sla = open("/mnt/btrfs_qos_sla.bin", O_RDONLY);
    if (vfd_sla < 0 || read_all(vfd_sla, rbuf, FILE_SZ) != 0 || memcmp(wbuf, rbuf, FILE_SZ) != 0) {
        printf("[vqos_gate] FAIL phase3b verify /mnt/btrfs_qos_sla.bin\n");
        return 27;
    }
    close(vfd_sla);
    printf("[vqos_gate] PASS phase3 lexbtrfsd_qos_propagation bg_deferred=%llu sla_deferred=0\n",
           (unsigned long long)(d_fs1 - d_fs0));
    fflush(stdout);

    /* Core 0 entry freeSlotMask==0 parking via lexring (24 BG + 8 SLA = all 32 slots full) */
    long ring_base = syscall(SYS_LEXELL_SETUP_RINGS, 0L);
    if (ring_base < 0x1000L) return 28;
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)(ring_base + 0x0000L);
    volatile struct SqEntry *sq = (volatile struct SqEntry *)(uintptr_t)(ring_base + 0x1000L);
    volatile struct CqEntry *cq = (volatile struct CqEntry *)(uintptr_t)(ring_base + 0x2000L);
    uint32_t sqt = 0, cqh = 0;

    for (int round = 0; round < 8; round++) {
        for (int i = 0; i < 24; i++) {
            volatile struct SqEntry *e = &sq[sqt & SQ_MASK];
            memset((void *)e, 0, sizeof(*e));
            e->opcode = LXL_OP_BLK_READ_4K;
            e->arenaOffset = (uint32_t)(i * 4096);
            e->byteLen = 4096U;
            e->sectorOrArg = (uint64_t)(i * 8);
            e->coroPtr = 0xB000ULL | (uint64_t)i;
            e->qosClass = QOS_BATCH_BG;
            sqt++;
        }
        for (int i = 0; i < 8; i++) {
            volatile struct SqEntry *e = &sq[sqt & SQ_MASK];
            memset((void *)e, 0, sizeof(*e));
            e->opcode = LXL_OP_BLK_READ_4K;
            e->arenaOffset = (uint32_t)((24 + i) * 4096);
            e->byteLen = 4096U;
            e->sectorOrArg = (uint64_t)(i * 8);
            e->coroPtr = 0xA000ULL | (uint64_t)i;
            e->qosClass = QOS_LATENCY_SLA;
            sqt++;
        }
        __atomic_store_n(&ctrl->sqTail, sqt, __ATOMIC_RELEASE);
        (void)syscall(SYS_LEXELL_KICK, 0L, 0L);

        /* Queue has 32/32 slots full (freeSlotMask==0) -> parks via WaitBlkBatch(waitMask=0)! */
        if (submit_read_wave(vfd, pbuf, 8, (uint64_t)(round * 8), QOS_LATENCY_SLA) != 0) {
            printf("[vqos_gate] FAIL phase2 core0 full-queue WaitBlkBatch round=%d\n", round);
            return 29;
        }
        int s_seen = 0, b_seen = 0;
        if (drain_ring_cqs(ctrl, cq, &cqh, 32, &s_seen, &b_seen) != 0 || s_seen != 8 || b_seen != 24) {
            printf("[vqos_gate] FAIL phase2 core0 ring drain round=%d s=%d b=%d\n", round, s_seen, b_seen);
            return 30;
        }
    }
    printf("[vqos_gate] PASS phase2 virtio_waitblkbatch_deferral_and_overlap sla_mid=%d deferred=%llu\n",
           c1.sla_mid_batch, (unsigned long long)(d2_after - d2_before));
    fflush(stdout);

    uint64_t def_final = 0;
    if (read_blk_deferred(&def_final) != 0) return 31;
    free(wbuf);
    free(rbuf);
    free(pbuf);
    close(vfd);
    sync();

    printf("[vqos_gate] ALL_PASS total_blk_deferred=%llu\n", (unsigned long long)def_final);
    fflush(stdout);
    return 0;
}
"""

BASELINE_C = r"""
#define _GNU_SOURCE
#include <stdio.h>
#include <sys/stat.h>

int main(void) {
    struct stat st1, st2;
    if (stat("/mnt/btrfs_qos_bg.bin", &st1) != 0 || st1.st_size != 512 * 1024 ||
        stat("/mnt/btrfs_qos_sla.bin", &st2) != 0 || st2.st_size != 512 * 1024) {
        printf("[vqos_base] FAIL missing verified files\n");
        return 1;
    }
    printf("[vqos_base] OK\n");
    fflush(stdout);
    return 0;
}
"""


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 180) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    res = subprocess.run(
        cmd,
        cwd=cwd or KERNEL_POC,
        env=merged,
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


def build_limine_iso(iso_root: Path, iso_out: Path) -> None:
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(LIMINE_DIR / "limine-bios.sys", boot_dir / "limine-bios.sys")
    shutil.copy2(LIMINE_DIR / "limine-bios-cd.bin", boot_dir / "limine-bios-cd.bin")
    run_checked([
        XORRISO, "-as", "mkisofs",
        "-b", "boot/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
        str(iso_root), "-o", str(iso_out),
    ])
    subprocess.run(
        [LIMINE, "bios-install", str(iso_out)],
        stdin=subprocess.DEVNULL,
        capture_output=True,
        check=False,
    )


def parse_live_pages(log: str, label: str) -> int:
    m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    return int(m.group(5))


def run_qemu_virtio(iso_path: Path, btrfs_img: Path, timeout: int = 45) -> tuple[int, str]:
    try:
        res = subprocess.run(
            [
                QEMU,
                "-enable-kvm",
                "-cpu", "host",
                "-smp", "2",
                "-m", "512M",
                "-serial", "stdio",
                "-no-reboot",
                "-display", "none",
                "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={btrfs_img},if=none,id=vda,format=raw",
                "-device", "virtio-blk-pci,drive=vda,num-queues=2,vectors=3,disable-legacy=on",
                "-cdrom", str(iso_path),
            ],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return res.returncode, res.stdout.replace("\r", "") + ("\n" + res.stderr if res.stderr else "")
    except subprocess.TimeoutExpired as exc:
        out = (exc.stdout or b"").decode("utf-8", errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")
        err = (exc.stderr or b"").decode("utf-8", errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")
        raise RuntimeError(f"QEMU timed out after {timeout}s:\n{out.replace(chr(13), '')}\n{err}") from exc


def main() -> int:
    t0 = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="lexell-virtio-blk-qos-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[VIRTIO-QOS] Building kernel.elf (--link-only --profile full)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--profile", "full"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        print("[VIRTIO-QOS] Compiling lexbtrfsd.elf, virtio_qos_gate, and baseline...")
        lexbtrfsd_elf = tmpdir / "lexbtrfsd.elf"
        run_checked(
            [str(LXLC), str(BTRFS_DIR / "lexbtrfsd.lxl"), "-O", "-L", str(LXL_LIB), "-o", str(lexbtrfsd_elf)],
            cwd=REPO_ROOT,
        )

        gate_c = tmpdir / "virtio_qos_gate.c"
        gate_c.write_text(VIRTIO_QOS_GATE_C)
        gate_elf = tmpdir / "virtio_qos_gate.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(gate_c), "-o", str(gate_elf),
        ])

        base_c = tmpdir / "virtio_qos_base.c"
        base_c.write_text(BASELINE_C)
        base_elf = tmpdir / "virtio_qos_base.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(base_c), "-o", str(base_elf),
        ])

        btrfs_img = tmpdir / "virtio_qos.btrfs"
        with open(btrfs_img, "wb") as f:
            f.truncate(128 * 1024 * 1024)
        run_checked([str(MKFS_BTRFS), "-q", "-f", "-L", "lexvqos", str(btrfs_img)])

        iso_gate_root = tmpdir / "iso_gate"
        (iso_gate_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_gate_root / "boot" / "kernel.elf")
        shutil.copy2(lexbtrfsd_elf, iso_gate_root / "boot" / "lexbtrfsd.elf")
        shutil.copy2(gate_elf, iso_gate_root / "boot" / "virtio_qos_gate.elf")
        (iso_gate_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexbtrfsd.elf\n"
            "    module_cmdline: lexfsd --compress none\n"
            "    module_path: boot():/boot/virtio_qos_gate.elf\n"
            "    module_cmdline: virtio_qos_gate\n"
        )
        iso_gate = tmpdir / "virtio_qos_gate.iso"
        build_limine_iso(iso_gate_root, iso_gate)

        iso_base_root = tmpdir / "iso_base"
        (iso_base_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_base_root / "boot" / "kernel.elf")
        shutil.copy2(lexbtrfsd_elf, iso_base_root / "boot" / "lexbtrfsd.elf")
        shutil.copy2(base_elf, iso_base_root / "boot" / "virtio_qos_base.elf")
        (iso_base_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexbtrfsd.elf\n"
            "    module_cmdline: lexfsd --compress none\n"
            "    module_path: boot():/boot/virtio_qos_base.elf\n"
            "    module_cmdline: virtio_qos_base\n"
        )
        iso_base = tmpdir / "virtio_qos_base.iso"
        build_limine_iso(iso_base_root, iso_base)

        print("[VIRTIO-QOS] Boot 1: Running live QEMU/KVM VirtIO-Blk & lexbtrfsd QoS gate...")
        rc1, log1 = run_qemu_virtio(iso_gate, btrfs_img)
        if rc1 != 33 or "[vqos_gate] ALL_PASS" not in log1:
            raise RuntimeError(f"VirtIO-Blk QoS gate failed (rc={rc1}):\n{log1}")
        for pat in (
            "[lexbtrfsd] mounted persistent btrfs filesystem at /mnt",
            "[vqos_gate] PASS phase1 virtio_direct_and_clamp",
            "[vqos_gate] PASS phase3 lexbtrfsd_qos_propagation",
            "[vqos_gate] PASS phase2 virtio_waitblkbatch_deferral_and_overlap",
        ):
            if pat not in log1:
                raise RuntimeError(f"VirtIO-Blk QoS gate missing marker '{pat}':\n{log1}")
        for line in log1.splitlines():
            if line.startswith("[vqos_gate] "):
                print(" ", line)

        live_gate = parse_live_pages(log1, "Boot 1 (virtio_qos_gate)")
        m_all = re.search(r"\[vqos_gate\] ALL_PASS total_blk_deferred=(\d+)", log1)
        assert m_all is not None
        total_def = int(m_all.group(1))
        if total_def <= 0:
            raise RuntimeError(f"Invalid blk_batch_deferred={total_def}")

        print("[VIRTIO-QOS] Boot 2: Baseline clean shutdown for 0-frame-leak verification...")
        rc2, log2 = run_qemu_virtio(iso_base, btrfs_img)
        if rc2 != 33 or "[vqos_base] OK" not in log2:
            raise RuntimeError(f"Baseline boot failed (rc={rc2}):\n{log2}")
        live_base = parse_live_pages(log2, "Boot 2 (baseline)")
        if live_gate != live_base:
            raise RuntimeError(f"Frame leak detected: live_pages(virtio_qos_gate)={live_gate} != baseline={live_base}")

        print("[VIRTIO-QOS] Running host btrfs check --readonly...")
        run_checked([str(BTRFS_BIN), "check", "--readonly", str(btrfs_img)])

        elapsed = time.monotonic() - t0
        print(
            f"PASS: VirtIO-Blk SYS_LEXELL_BLK_BATCH & lexbtrfsd QoS KVM Gate "
            f"(blk_batch_deferred={total_def}, live_pages={live_gate}=={live_base}, "
            f"btrfs_check=0, elapsed={elapsed:.2f}s)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
