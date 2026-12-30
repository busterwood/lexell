#!/usr/bin/env python3
"""Live QEMU/KVM NVMe SYS_LEXELL_BLK_BATCH Enclave QoS & 25% Reservation Gate (Issue #2).

Verifies end-to-end on real multi-queue MSI-X NVMe (`-machine q35 -smp 2`, zero virtio-blk):
  1. Unprivileged `QOS_BATCH_BG` direct raw `/dev/nvme0n1` `SYS_LEXELL_BLK_BATCH` saturation:
     - `pad == 0` inherits caller `QOS_BATCH_BG` and triggers `nvme_batch_deferred > 0`.
     - Monotonic clamping in Ring 0: unprivileged caller attempting to escalate via
       `blk_batch_req.pad` (`QOS_LATENCY_SLA`, `QOS_INTERACTIVE`, `QOS_CRITICAL_SYS` + deadline,
       invalid `0xff`) is clamped to `QOS_BATCH_BG` (`nvme_batch_deferred` increases on every wave).
     - Monotonic demotion: `QOS_INTERACTIVE` caller runs 32-entry waves with 0 deferrals when
       `pad == QOS_INTERACTIVE`, and is actively gated at 24 slots when `pad == QOS_BATCH_BG`.
     - `nvme_batch_max_inflight <= 24` and `0` spurious `-EIO` errors across all waves.
  2. Ring-0 LexFS SHM -> Ring-3 `lexfsd` -> `SYS_LEXELL_BLK_BATCH` QoS propagation:
     - `QOS_BATCH_BG` client writing + `fsync`ing 512 KiB on `/mnt` propagates `QOS_BATCH_BG`
       through `LexFsShmHdr` into `lexfsd`'s `blk_batch_submit` (`nvme_batch_deferred` increases).
     - `QOS_LATENCY_SLA` client writing + `fsync`ing 512 KiB on `/mnt` causes `0` batch deferrals
       (proving `lexfsd` resets `G.cur_qos` and never leaks `QOS_BATCH_BG` onto SLA clients).
  3. Concurrent same-core `QOS_LATENCY_SLA` NVMe I/O + `QOS_BATCH_BG` saturation:
     - Core 0: `lexring` submits 24 `QOS_BATCH_BG` `LXL_OP_BLK_READ_4K` ops plus immediate
       8 `QOS_LATENCY_SLA` `LXL_OP_BLK_READ_4K` ops + `SYS_LEXELL_BLK_BATCH` SLA reads into
       the 8 reserved slots without waiting behind batch waves; concurrently a `QOS_BATCH_BG`
       child saturates `lexfsd` (Core 0) while parent (`QOS_LATENCY_SLA`, Core 0) issues NVMe reads.
     - Core 1: `QOS_BATCH_BG` thread saturates direct raw `SYS_LEXELL_BLK_BATCH` concurrently
       with a `QOS_LATENCY_SLA` thread issuing NVMe reads on the exact same Core 1.
  4. Zero leaked physical frames (identical `live_pages` at clean shutdown vs baseline boot)
     and host `e2fsck -fn` exits `0`.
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
MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")


QOS_GATE_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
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

static int read_nvme_qos_stats(uint64_t *def_out, uint64_t *max_out) {
    char lk[4096];
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0) return -1;
    if (parse_u64(lk, "nvme_batch_deferred=", def_out) != 0) return -1;
    if (parse_u64(lk, "nvme_batch_max_inflight=", max_out) != 0) return -1;
    return 0;
}

static int read_nvme_total_max_inflight(uint64_t *tot_max_out) {
    char lk[4096];
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0) return -1;
    if (parse_u64(lk, "nvme_max_inflight=", tot_max_out) != 0) return -1;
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

static int submit_read_wave(int nvfd, uint8_t *buf, int count, uint64_t base_blk, uint32_t pad_tag) {
    struct blk_batch_req reqs[32];
    if (count > 32) return -EINVAL;
    for (int i = 0; i < count; i++) {
        reqs[i].byte_off = (base_blk + (uint64_t)i) * 4096ULL;
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
        reqs[i].is_write = 0U;
        reqs[i].pad      = pad_tag;
    }
    long r = syscall(SYS_LEXELL_BLK_BATCH, (long)nvfd, reqs, (long)count);
    return (r == (long)count) ? 0 : -EIO;
}

struct core1_shared {
    int nvfd;
    volatile int bg_ready;
    volatile int bg_in_syscall;
    volatile int bg_calls_done;
    volatile int bg_waves;
    volatile int bg_err;
    volatile int bg_cpu;
    volatile int sla_waves;
    volatile int sla_mid_batch_ok;
    volatile int sla_err;
    volatile int sla_cpu;
};

static void *core1_bg_worker(void *arg) {
    struct core1_shared *st = (struct core1_shared *)arg;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) {
        st->bg_err = 101;
        return NULL;
    }
    st->bg_cpu = sched_getcpu();
    const int GIANT_CNT = 512;
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, (size_t)GIANT_CNT * 4096U) != 0) {
        st->bg_err = 102;
        return NULL;
    }
    memset(buf, 0, (size_t)GIANT_CNT * 4096U);
    struct blk_batch_req *reqs = (struct blk_batch_req *)calloc((size_t)GIANT_CNT, sizeof(*reqs));
    if (!reqs) {
        free(buf);
        st->bg_err = 104;
        return NULL;
    }
    __atomic_store_n(&st->bg_ready, 1, __ATOMIC_RELEASE);
    /* Issue 4 giant multi-wave SYS_LEXELL_BLK_BATCH(512) syscalls (~22 waves each)
     * so same-core QOS_LATENCY_SLA overlaps mid-batch and acquires slots > 24! */
    for (int call = 0; call < 4; call++) {
        uint32_t tag = (call & 1) ? QOS_LATENCY_SLA : 0U;
        for (int i = 0; i < GIANT_CNT; i++) {
            reqs[i].byte_off = (uint64_t)((call * 64 + i) % 1024) * 4096ULL;
            reqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
            reqs[i].is_write = 0U;
            reqs[i].pad      = tag;
        }
        __atomic_store_n(&st->bg_in_syscall, 1, __ATOMIC_RELEASE);
        long r = syscall(SYS_LEXELL_BLK_BATCH, (long)st->nvfd, reqs, (long)GIANT_CNT);
        __atomic_store_n(&st->bg_in_syscall, 0, __ATOMIC_RELEASE);
        if (r != (long)GIANT_CNT) {
            st->bg_err = 103;
            free(reqs);
            free(buf);
            return NULL;
        }
        __atomic_fetch_add(&st->bg_waves, 16, __ATOMIC_RELEASE);
        __atomic_fetch_add(&st->bg_calls_done, 1, __ATOMIC_RELEASE);
    }
    free(reqs);
    free(buf);
    return NULL;
}

static void *core1_sla_worker(void *arg) {
    struct core1_shared *st = (struct core1_shared *)arg;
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
    while (!__atomic_load_n(&st->bg_ready, __ATOMIC_ACQUIRE) && !st->bg_err) {
        sched_yield();
    }
    struct blk_batch_req sreqs[8];
    int w = 0;
    while (__atomic_load_n(&st->bg_calls_done, __ATOMIC_ACQUIRE) < 4 || w < 64) {
        if (st->bg_err != 0) break;
        /* Non-sequential stride-2 blocks so SLA submits 8 distinct SQEs (driving inFlight > 24!) */
        for (int i = 0; i < 8; i++) {
            uint64_t blk = ((w % 16) == 0 && i == 0) ? 0ULL : (uint64_t)(((w * 2 + i * 2) % 512));
            sreqs[i].byte_off = blk * 4096ULL;
            sreqs[i].buf_va   = (uint64_t)(uintptr_t)(buf + (size_t)i * 4096U);
            sreqs[i].is_write = 0U;
            sreqs[i].pad      = QOS_LATENCY_SLA;
        }
        int mid_before = __atomic_load_n(&st->bg_in_syscall, __ATOMIC_ACQUIRE);
        long r = syscall(SYS_LEXELL_BLK_BATCH, (long)st->nvfd, sreqs, 8L);
        int mid_after  = __atomic_load_n(&st->bg_in_syscall, __ATOMIC_ACQUIRE);
        if (r != 8L) {
            st->sla_err = 203;
            free(buf);
            return NULL;
        }
        if ((w % 16) == 0) {
            uint16_t magic = (uint16_t)buf[1080] | ((uint16_t)buf[1081] << 8);
            if (magic != 0xEF53U) {
                st->sla_err = 204;
                free(buf);
                return NULL;
            }
        }
        if (mid_before != 0 && mid_after != 0) {
            __atomic_fetch_add(&st->sla_mid_batch_ok, 1, __ATOMIC_RELEASE);
        }
        w++;
        __atomic_fetch_add(&st->sla_waves, 1, __ATOMIC_RELEASE);
        if (w >= 256 && __atomic_load_n(&st->bg_calls_done, __ATOMIC_ACQUIRE) >= 4) break;
    }
    free(buf);
    return NULL;
}

struct ring_livelock_ctx {
    volatile struct RingCtrlPage *ctrl;
    volatile struct SqEntry *sq;
    volatile struct CqEntry *cq;
    uint32_t sqt;
    uint32_t cqh;
    volatile int ready;
    volatile int stop;
    volatile int cpu_seen;
    volatile int err;
    volatile uint64_t cqs_reaped;
};

static void *core1_ring_producer(void *arg) {
    struct ring_livelock_ctx *ctx = (struct ring_livelock_ctx *)arg;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    ctx->cpu_seen = sched_getcpu();
    uint32_t sqt = ctx->sqt;
    uint32_t cqh = ctx->cqh;
    while (!__atomic_load_n(&ctx->stop, __ATOMIC_ACQUIRE)) {
        /* Drain CQEs so CQ never fills */
        uint32_t cqt = __atomic_load_n(&ctx->ctrl->cqTail, __ATOMIC_ACQUIRE);
        while (cqh != cqt) {
            struct CqEntry e = ctx->cq[cqh & CQ_MASK];
            cqh++;
            __atomic_store_n(&ctx->ctrl->cqHead, cqh, __ATOMIC_RELEASE);
            if (e.result != 4096) {
                ctx->err = 301;
                goto done;
            }
            __atomic_fetch_add(&ctx->cqs_reaped, 1ULL, __ATOMIC_RELEASE);
        }
        /* Keep SQ continuously fed with QOS_BATCH_BG ops (up to 48 outstanding) */
        uint32_t sqh = __atomic_load_n(&ctx->ctrl->sqHead, __ATOMIC_ACQUIRE);
        while ((uint32_t)(sqt - sqh) < 48U && (uint32_t)(sqt - cqh) < 192U) {
            volatile struct SqEntry *e = &ctx->sq[sqt & SQ_MASK];
            memset((void *)e, 0, sizeof(*e));
            e->opcode = LXL_OP_BLK_READ_4K;
            e->arenaOffset = (uint32_t)((sqt & 31U) * 4096U);
            e->byteLen = 4096U;
            e->sectorOrArg = (uint64_t)((sqt & 63U) * 8U);
            e->coroPtr = 0xC000ULL | (uint64_t)(sqt & 0xFFFU);
            e->qosClass = QOS_BATCH_BG;
            sqt++;
        }
        __atomic_store_n(&ctx->ctrl->sqTail, sqt, __ATOMIC_RELEASE);
        if (!__atomic_load_n(&ctx->ready, __ATOMIC_ACQUIRE) && (uint32_t)(sqt - sqh) >= 40U) {
            __atomic_store_n(&ctx->ready, 1, __ATOMIC_RELEASE);
        }
        __asm__ volatile("pause" ::: "memory");
    }
done:
    ctx->sqt = sqt;
    ctx->cqh = cqh;
    return NULL;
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

int main(void) {
    struct stat st_mnt;
    if (stat("/mnt", &st_mnt) != 0) {
        printf("[qos_gate] FAIL /mnt not mounted errno=%d\n", errno);
        return 1;
    }

    int nvfd = open("/dev/nvme0n1", O_RDONLY);
    if (nvfd < 0) {
        printf("[qos_gate] FAIL open(/dev/nvme0n1) errno=%d\n", errno);
        return 2;
    }

    /* =========================================================================
     * PHASE 1: Unprivileged QOS_BATCH_BG direct raw /dev/nvme0n1 + clamping
     * ========================================================================= */
    uint64_t def0 = 0, max0 = 0;
    if (read_nvme_qos_stats(&def0, &max0) != 0) {
        printf("[qos_gate] FAIL read initial /proc/lexkernel\n");
        return 3;
    }

    pid_t p1 = fork();
    if (p1 < 0) { printf("[qos_gate] FAIL fork phase1\n"); return 4; }
    if (p1 == 0) {
        if (setgid(1000) != 0 || setuid(1000) != 0) _exit(10);
        if (syscall(SYS_LEXELL_DROP_CAPS, ~0ULL) != 0) _exit(11);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) _exit(12);
        /* Verify unprivileged process cannot escalate via SYS_LEXELL_SET_ENCLAVE */
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L) != -1 || errno != EPERM) {
            _exit(13);
        }

        uint8_t *buf = NULL;
        if (posix_memalign((void **)&buf, 4096, 32U * 4096U) != 0) _exit(14);
        memset(buf, 0, 32U * 4096U);

        uint64_t d_a = 0, m_a = 0, d_b = 0, m_b = 0, d_c = 0, m_c = 0;
        if (read_nvme_qos_stats(&d_a, &m_a) != 0) _exit(15);

        /* 1a. 16 waves x 32 blocks with pad=0 (inherit QOS_BATCH_BG) */
        for (int w = 0; w < 16; w++) {
            if (submit_read_wave(nvfd, buf, 32, (uint64_t)(w * 32), 0U) != 0) _exit(16);
        }
        if (read_nvme_qos_stats(&d_b, &m_b) != 0) _exit(17);
        if (d_b < d_a + 16 || m_b == 0 || m_b > 24) {
            printf("[qos_gate] FAIL phase1a inherit d_a=%llu d_b=%llu m_b=%llu\n",
                   (unsigned long long)d_a, (unsigned long long)d_b, (unsigned long long)m_b);
            _exit(18);
        }

        /* 1b. 16 waves x 32 blocks trying to escalate via blk_batch_req.pad */
        const uint32_t bad_tags[4] = {
            QOS_LATENCY_SLA,
            QOS_INTERACTIVE,
            (1U << 16) | QOS_CRITICAL_SYS,
            0x000000FFU
        };
        for (int w = 0; w < 16; w++) {
            if (submit_read_wave(nvfd, buf, 32, (uint64_t)(w * 32), bad_tags[w & 3]) != 0) _exit(19);
        }
        if (read_nvme_qos_stats(&d_c, &m_c) != 0) _exit(20);
        if (d_c < d_b + 16 || m_c > 24) {
            printf("[qos_gate] FAIL phase1b escalation clamp d_b=%llu d_c=%llu m_c=%llu\n",
                   (unsigned long long)d_b, (unsigned long long)d_c, (unsigned long long)m_c);
            _exit(21);
        }
        free(buf);
        _exit(0);
    }
    int st1 = 0;
    if (waitpid(p1, &st1, 0) != p1 || !WIFEXITED(st1) || WEXITSTATUS(st1) != 0) {
        printf("[qos_gate] FAIL phase1 child status=0x%x\n", st1);
        return 5;
    }

    uint64_t def1 = 0, max1 = 0;
    if (read_nvme_qos_stats(&def1, &max1) != 0 || def1 < def0 + 32 || max1 == 0 || max1 > 24) {
        printf("[qos_gate] FAIL phase1 stats def0=%llu def1=%llu max1=%llu\n",
               (unsigned long long)def0, (unsigned long long)def1, (unsigned long long)max1);
        return 6;
    }

    /* 1c. Privileged QOS_INTERACTIVE: pad=QOS_INTERACTIVE (0 deferrals), pad=QOS_BATCH_BG (demoted & gated!) */
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_INTERACTIVE, 0L, 0L) != 0) {
        printf("[qos_gate] FAIL set_enclave QOS_INTERACTIVE\n");
        return 7;
    }
    uint8_t *pbuf = NULL;
    if (posix_memalign((void **)&pbuf, 4096, 32U * 4096U) != 0) return 8;
    memset(pbuf, 0, 32U * 4096U);
    uint64_t def_i0 = 0, max_i0 = 0, def_i1 = 0, max_i1 = 0, def_i2 = 0, max_i2 = 0;
    if (read_nvme_qos_stats(&def_i0, &max_i0) != 0) return 9;
    for (int w = 0; w < 8; w++) {
        if (submit_read_wave(nvfd, pbuf, 32, (uint64_t)(w * 32), QOS_INTERACTIVE) != 0) return 10;
    }
    if (read_nvme_qos_stats(&def_i1, &max_i1) != 0) return 11;
    if (def_i1 != def_i0) {
        printf("[qos_gate] FAIL QOS_INTERACTIVE should not defer: before=%llu after=%llu\n",
               (unsigned long long)def_i0, (unsigned long long)def_i1);
        return 12;
    }
    for (int w = 0; w < 8; w++) {
        if (submit_read_wave(nvfd, pbuf, 32, (uint64_t)(w * 32), QOS_BATCH_BG) != 0) return 13;
    }
    if (read_nvme_qos_stats(&def_i2, &max_i2) != 0) return 14;
    if (def_i2 < def_i1 + 8 || max_i2 > 24) {
        printf("[qos_gate] FAIL monotonic demotion INTERACTIVE->BATCH_BG before=%llu after=%llu max=%llu\n",
               (unsigned long long)def_i1, (unsigned long long)def_i2, (unsigned long long)max_i2);
        return 15;
    }
    printf("[qos_gate] PASS phase1 direct_raw_and_clamp deferred=%llu max_inflight=%llu\n",
           (unsigned long long)(def_i2 - def0), (unsigned long long)max_i2);
    fflush(stdout);

    /* =========================================================================
     * PHASE 2: Ring-0 LexFS SHM -> Ring-3 lexfsd -> SYS_LEXELL_BLK_BATCH QoS
     * ========================================================================= */
    const size_t FILE_SZ = 512U * 1024U; /* 128 x 4 KiB blocks */
    uint8_t *wbuf = (uint8_t *)malloc(FILE_SZ);
    uint8_t *rbuf = (uint8_t *)malloc(FILE_SZ);
    if (!wbuf || !rbuf) return 16;
    for (size_t i = 0; i < FILE_SZ; i++) wbuf[i] = (uint8_t)((i * 37U + 13U) & 0xFFU);

    uint64_t def_fs0 = 0, max_fs0 = 0;
    if (read_nvme_qos_stats(&def_fs0, &max_fs0) != 0) return 17;

    /* 2a. QOS_BATCH_BG client writes + fsyncs 512 KiB via lexfsd */
    pid_t p2 = fork();
    if (p2 < 0) return 18;
    if (p2 == 0) {
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) _exit(30);
        int fd = open("/mnt/qos_batch_wr.bin", O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) _exit(31);
        if (write_all(fd, wbuf, FILE_SZ) != 0) _exit(32);
        if (fsync(fd) != 0) _exit(33);
        close(fd);
        _exit(0);
    }
    int st2 = 0;
    if (waitpid(p2, &st2, 0) != p2 || !WIFEXITED(st2) || WEXITSTATUS(st2) != 0) {
        printf("[qos_gate] FAIL phase2a lexfsd QOS_BATCH_BG write status=0x%x\n", st2);
        return 19;
    }
    uint64_t def_fs1 = 0, max_fs1 = 0;
    if (read_nvme_qos_stats(&def_fs1, &max_fs1) != 0) return 20;
    if (def_fs1 <= def_fs0 || max_fs1 > 24) {
        printf("[qos_gate] FAIL phase2a lexfsd did not propagate QOS_BATCH_BG: before=%llu after=%llu max=%llu\n",
               (unsigned long long)def_fs0, (unsigned long long)def_fs1, (unsigned long long)max_fs1);
        return 21;
    }

    /* Verify written file contents byte-for-byte */
    int vfd = open("/mnt/qos_batch_wr.bin", O_RDONLY);
    if (vfd < 0 || read_all(vfd, rbuf, FILE_SZ) != 0 || memcmp(wbuf, rbuf, FILE_SZ) != 0) {
        printf("[qos_gate] FAIL phase2a verify /mnt/qos_batch_wr.bin\n");
        return 22;
    }
    close(vfd);

    /* 2b. QOS_LATENCY_SLA client writes + fsyncs 512 KiB via lexfsd: must NOT defer! */
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L) != 0) return 23;
    uint64_t def_fs2 = 0, max_fs2 = 0;
    if (read_nvme_qos_stats(&def_fs2, &max_fs2) != 0) return 24;
    for (size_t i = 0; i < FILE_SZ; i++) wbuf[i] ^= 0x5AU;
    int sfd = open("/mnt/qos_sla_wr.bin", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (sfd < 0 || write_all(sfd, wbuf, FILE_SZ) != 0 || fsync(sfd) != 0) {
        printf("[qos_gate] FAIL phase2b lexfsd SLA write errno=%d\n", errno);
        return 25;
    }
    close(sfd);
    uint64_t def_fs3 = 0, max_fs3 = 0;
    if (read_nvme_qos_stats(&def_fs3, &max_fs3) != 0) return 26;
    if (def_fs3 != def_fs2) {
        printf("[qos_gate] FAIL phase2b lexfsd leaked QOS_BATCH_BG onto SLA write: before=%llu after=%llu\n",
               (unsigned long long)def_fs2, (unsigned long long)def_fs3);
        return 27;
    }
    printf("[qos_gate] PASS phase2 lexfsd_qos_propagation bg_deferred=%llu sla_deferred=0 max_inflight=%llu\n",
           (unsigned long long)(def_fs1 - def_fs0), (unsigned long long)max_fs3);
    fflush(stdout);

    /* =========================================================================
     * PHASE 3B: True same-core (AP Core 1) async overlap during giant BG batch
     * Run BEFORE Phase 3A lexring 24+8 so nvme_max_inflight > 24 proves overlap
     * strictly from SYS_LEXELL_BLK_BATCH async park/yield!
     * ========================================================================= */
    uint64_t def_c1_before = 0, max_c1_before = 0, tot_max_before = 0;
    if (read_nvme_qos_stats(&def_c1_before, &max_c1_before) != 0) return 40;
    if (read_nvme_total_max_inflight(&tot_max_before) != 0) return 40;

    struct core1_shared c1;
    memset(&c1, 0, sizeof(c1));
    c1.nvfd = nvfd;
    c1.bg_cpu = -1;
    c1.sla_cpu = -1;
    /* Spawn th_sla first (placed on AP Core 1 by SMP thread balancer), then spawn th_bg
     * with QOS_BATCH_BG inherited so Elastic Service Core ALSO places th_bg on AP Core 1. */
    pthread_t th_sla, th_bg;
    if (pthread_create(&th_sla, NULL, core1_sla_worker, &c1) != 0) {
        printf("[qos_gate] FAIL phase3b pthread_create th_sla\n");
        return 41;
    }
    if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) {
        printf("[qos_gate] FAIL phase3b set_enclave BG before th_bg\n");
        return 41;
    }
    if (pthread_create(&th_bg, NULL, core1_bg_worker, &c1) != 0) {
        (void)syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L);
        printf("[qos_gate] FAIL phase3b pthread_create th_bg\n");
        return 41;
    }
    (void)syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_LATENCY_SLA, 5L, 0L);
    pthread_join(th_bg, NULL);
    pthread_join(th_sla, NULL);

    uint64_t def_c1_after = 0, max_c1_after = 0, tot_max_after = 0;
    if (read_nvme_qos_stats(&def_c1_after, &max_c1_after) != 0) return 42;
    if (read_nvme_total_max_inflight(&tot_max_after) != 0) return 42;
    if (c1.bg_err != 0 || c1.sla_err != 0 || c1.bg_calls_done != 4 || c1.sla_waves < 64 ||
        c1.sla_mid_batch_ok < 8 || c1.bg_cpu != 1 || c1.sla_cpu != 1 ||
        def_c1_after < def_c1_before + 64 || max_c1_after > 24 || tot_max_after <= 24) {
        printf("[qos_gate] FAIL phase3b core1 bg_err=%d sla_err=%d bg_calls=%d sla_w=%d mid_ok=%d bg_cpu=%d sla_cpu=%d def=%llu batch_max=%llu tot_max=%llu\n",
               c1.bg_err, c1.sla_err, c1.bg_calls_done, c1.sla_waves, c1.sla_mid_batch_ok,
               c1.bg_cpu, c1.sla_cpu,
               (unsigned long long)(def_c1_after - def_c1_before),
               (unsigned long long)max_c1_after, (unsigned long long)tot_max_after);
        return 43;
    }
    printf("[qos_gate] PASS phase3b core1_same_core_direct bg_waves=%d sla_waves=%d sla_mid_batch=%d deferred=%llu batch_max=%llu tot_max=%llu\n",
           c1.bg_waves, c1.sla_waves, c1.sla_mid_batch_ok,
           (unsigned long long)(def_c1_after - def_c1_before),
           (unsigned long long)max_c1_after, (unsigned long long)tot_max_after);
    fflush(stdout);

    /* =========================================================================
     * PHASE 3A: Same-core (Core 0) reserved-slot acquisition + lexring 64K cap + concurrent lexfsd
     * ========================================================================= */
    int main_cpu = sched_getcpu();
    if (main_cpu != 0) {
        printf("[qos_gate] FAIL expected main on Core 0, got %d\n", main_cpu);
        return 28;
    }

    /* Fork BG lexfsd saturator BEFORE SYS_LEXELL_SETUP_RINGS so fork CoW never
     * detaches the parent's nativeRing ctrl/sq/cq/arena DMA pages. */
    int go_pipe[2];
    if (pipe(go_pipe) != 0) return 34;
    pid_t p3 = fork();
    if (p3 < 0) return 34;
    if (p3 == 0) {
        close(go_pipe[1]);
        char ch = 0;
        if (read(go_pipe[0], &ch, 1) != 1) _exit(39);
        close(go_pipe[0]);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, (long)QOS_BATCH_BG, 0L, 0L) != 0) _exit(40);
        for (int r = 0; r < 6; r++) {
            int fd = open("/mnt/qos_conc_bg.bin", O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd < 0) _exit(41);
            if (write_all(fd, wbuf, FILE_SZ) != 0) _exit(42);
            if (fsync(fd) != 0) _exit(43);
            close(fd);
        }
        _exit(0);
    }
    close(go_pipe[0]);

    long ring_base = syscall(SYS_LEXELL_SETUP_RINGS, 0L);
    if (ring_base < 0x1000L) {
        printf("[qos_gate] FAIL SYS_LEXELL_SETUP_RINGS r=%ld errno=%d\n", ring_base, errno);
        return 29;
    }
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)(ring_base + 0x0000L);
    volatile struct SqEntry *sq = (volatile struct SqEntry *)(uintptr_t)(ring_base + 0x1000L);
    volatile struct CqEntry *cq = (volatile struct CqEntry *)(uintptr_t)(ring_base + 0x2000L);
    uint8_t *arena_mem = (uint8_t *)(uintptr_t)(ring_base + 0x200000UL);
    uint32_t sqt = 0, cqh = 0;

    /* Verify lexring QOS_BATCH_BG transfer cap: 128 KiB rejected (-EINVAL), 64 KiB & SLA 128 KiB accepted */
    {
        volatile struct SqEntry *e0 = &sq[sqt & SQ_MASK];
        memset((void *)e0, 0, sizeof(*e0));
        e0->opcode = LXL_OP_BLK_READ_4K;
        e0->arenaOffset = 0U;
        e0->byteLen = 128U * 1024U;
        e0->sectorOrArg = 0ULL;
        e0->coroPtr = 0xE001ULL;
        e0->qosClass = QOS_BATCH_BG;
        sqt++;
        volatile struct SqEntry *e1 = &sq[sqt & SQ_MASK];
        memset((void *)e1, 0, sizeof(*e1));
        e1->opcode = LXL_OP_BLK_READ_4K;
        e1->arenaOffset = 0U;
        e1->byteLen = 64U * 1024U;
        e1->sectorOrArg = 0ULL;
        e1->coroPtr = 0xE002ULL;
        e1->qosClass = QOS_BATCH_BG;
        sqt++;
        volatile struct SqEntry *e2 = &sq[sqt & SQ_MASK];
        memset((void *)e2, 0, sizeof(*e2));
        e2->opcode = LXL_OP_BLK_READ_4K;
        e2->arenaOffset = 64U * 1024U;
        e2->byteLen = 128U * 1024U;
        e2->sectorOrArg = 0ULL;
        e2->coroPtr = 0xE003ULL;
        e2->qosClass = QOS_LATENCY_SLA;
        sqt++;
        __atomic_store_n(&ctrl->sqTail, sqt, __ATOMIC_RELEASE);
        int got_cap = 0, ok_rej = 0, ok_64k = 0, ok_sla128k = 0;
        int spins = 0;
        while (got_cap < 3) {
            uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
            if (cqh == tail) {
                (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
                if (++spins > 5000) {
                    printf("[qos_gate] FAIL lexring 64K cap timeout got=%d\n", got_cap);
                    return 29;
                }
                continue;
            }
            while (cqh != tail && got_cap < 3) {
                struct CqEntry ce = cq[cqh & CQ_MASK];
                cqh++;
                __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
                if (ce.coroPtr == 0xE001ULL && ce.result == -EINVAL) ok_rej = 1;
                if (ce.coroPtr == 0xE002ULL && ce.result == 65536)   ok_64k = 1;
                if (ce.coroPtr == 0xE003ULL && ce.result == 131072)  ok_sla128k = 1;
                got_cap++;
            }
        }
        if (!ok_rej || !ok_64k || !ok_sla128k) {
            printf("[qos_gate] FAIL lexring cap check rej=%d 64k=%d sla128k=%d\n", ok_rej, ok_64k, ok_sla128k);
            return 29;
        }
    }

    /* Submit 24 QOS_BATCH_BG ops (fill slots 0..23) + 8 QOS_LATENCY_SLA ops (acquire reserved 24..31!) */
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
    __atomic_store_n(&ctrl->sqTail, sqt, __ATOMIC_RELEASE);
    /* Non-blocking kick to put 24 batch slots in flight immediately */
    (void)syscall(SYS_LEXELL_KICK, 0L, 0L);

    /* Immediately enqueue 8 QOS_LATENCY_SLA ops into the 8 reserved slots + kick! */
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

    /* While 24 batch + 8 SLA lexring ops are active/draining, also run SLA SYS_LEXELL_BLK_BATCH on Core 0 */
    if (submit_read_wave(nvfd, pbuf, 4, 0ULL, QOS_LATENCY_SLA) != 0) {
        printf("[qos_gate] FAIL phase3a concurrent SLA SYS_LEXELL_BLK_BATCH\n");
        return 30;
    }
    int sla_seen = 0, bg_seen = 0;
    if (drain_ring_cqs(ctrl, cq, &cqh, 32, &sla_seen, &bg_seen) != 0 || sla_seen != 8 || bg_seen != 24) {
        printf("[qos_gate] FAIL phase3a ring drain sla=%d bg=%d\n", sla_seen, bg_seen);
        return 31;
    }
    /* Verify ext4 superblock magic 0xEF53 in reserved-slot SLA arena page 24 */
    uint16_t sb_magic = (uint16_t)arena_mem[24 * 4096 + 1080] | ((uint16_t)arena_mem[24 * 4096 + 1081] << 8);
    if (sb_magic != 0xEF53U) {
        printf("[qos_gate] FAIL phase3a arena magic=0x%04x (expected 0xEF53)\n", sb_magic);
        return 32;
    }

    /* Now release BG lexfsd saturator (runs on lexfsd Core 0) + parent QOS_LATENCY_SLA reads (Core 0) */
    uint64_t def_c0_before = 0, max_c0_before = 0;
    if (read_nvme_qos_stats(&def_c0_before, &max_c0_before) != 0) return 33;
    char go_ch = 'G';
    if (write(go_pipe[1], &go_ch, 1) != 1) return 34;
    close(go_pipe[1]);

    /* Parent (QOS_LATENCY_SLA, Core 0) runs 48 rounds of SLA NVMe reads while lexfsd serves BG on Core 0 */
    int c0_sla_ok = 0;
    for (int r = 0; r < 48; r++) {
        if (submit_read_wave(nvfd, pbuf, 8, (uint64_t)((r % 16) * 8), QOS_LATENCY_SLA) != 0) {
            printf("[qos_gate] FAIL phase3a concurrent Core 0 SLA read r=%d\n", r);
            return 35;
        }
        volatile struct SqEntry *e = &sq[sqt & SQ_MASK];
        memset((void *)e, 0, sizeof(*e));
        e->opcode = LXL_OP_BLK_READ_4K;
        e->arenaOffset = 0U;
        e->byteLen = 4096U;
        e->sectorOrArg = 0ULL;
        e->coroPtr = 0xA100ULL | (uint64_t)r;
        e->qosClass = QOS_LATENCY_SLA;
        sqt++;
        __atomic_store_n(&ctrl->sqTail, sqt, __ATOMIC_RELEASE);
        int s1 = 0, b1 = 0;
        if (drain_ring_cqs(ctrl, cq, &cqh, 1, &s1, &b1) != 0 || s1 != 1) {
            printf("[qos_gate] FAIL phase3a Core 0 lexring SLA read r=%d\n", r);
            return 36;
        }
        c0_sla_ok++;
    }

    int st3 = 0;
    if (waitpid(p3, &st3, 0) != p3 || !WIFEXITED(st3) || WEXITSTATUS(st3) != 0) {
        printf("[qos_gate] FAIL phase3a lexfsd BG child status=0x%x\n", st3);
        return 37;
    }
    uint64_t def_c0_after = 0, max_c0_after = 0;
    if (read_nvme_qos_stats(&def_c0_after, &max_c0_after) != 0) return 38;
    if (def_c0_after <= def_c0_before || max_c0_after > 24) {
        printf("[qos_gate] FAIL phase3a Core 0 concurrent deferred=%llu max=%llu\n",
               (unsigned long long)(def_c0_after - def_c0_before), (unsigned long long)max_c0_after);
        return 39;
    }
    printf("[qos_gate] PASS phase3a core0_concurrent_lexfsd_and_sla sla_ops=%d deferred=%llu max_inflight=%llu\n",
           c0_sla_ok, (unsigned long long)(def_c0_after - def_c0_before), (unsigned long long)max_c0_after);
    fflush(stdout);

    /* =========================================================================
     * PHASE 3C: Cross-core nativeRing refill anti-livelock test
     * Core 1 thread continuously feeds Core 0's shared nativeRing SQ with QOS_BATCH_BG
     * while Core 0 issues deferred QOS_BATCH_BG SYS_LEXELL_BLK_BATCH waves!
     * ========================================================================= */
    uint64_t def_3c_before = 0, max_3c_before = 0;
    if (read_nvme_qos_stats(&def_3c_before, &max_3c_before) != 0) return 44;

    struct ring_livelock_ctx rl;
    memset(&rl, 0, sizeof(rl));
    rl.ctrl = ctrl;
    rl.sq = sq;
    rl.cq = cq;
    rl.sqt = sqt;
    rl.cqh = cqh;
    rl.cpu_seen = -1;

    pthread_t th_prod;
    if (pthread_create(&th_prod, NULL, core1_ring_producer, &rl) != 0) {
        printf("[qos_gate] FAIL phase3c pthread_create producer\n");
        return 45;
    }
    while (!__atomic_load_n(&rl.ready, __ATOMIC_ACQUIRE) && rl.err == 0) {
        sched_yield();
    }
    /* Non-blocking kick puts 24 nativeRing QOS_BATCH_BG ops in flight on Core 0! */
    (void)syscall(SYS_LEXELL_KICK, 0L, 0L);

    /* Now Core 0 runs 16 x 32-block QOS_BATCH_BG SYS_LEXELL_BLK_BATCH waves under continuous refill */
    int bg_3c_ok = 0;
    for (int w = 0; w < 16; w++) {
        if (submit_read_wave(nvfd, pbuf, 32, (uint64_t)((w % 16) * 32), QOS_BATCH_BG) != 0) {
            __atomic_store_n(&rl.stop, 1, __ATOMIC_RELEASE);
            pthread_join(th_prod, NULL);
            printf("[qos_gate] FAIL phase3c BG batch wave w=%d\n", w);
            return 46;
        }
        bg_3c_ok++;
    }
    __atomic_store_n(&rl.stop, 1, __ATOMIC_RELEASE);
    pthread_join(th_prod, NULL);
    sqt = rl.sqt;
    cqh = rl.cqh;

    /* Drain any remaining in-flight nativeRing CQEs cleanly before exit */
    int rem_s = 0, rem_b = 0;
    int rem_need = (int)(uint32_t)(sqt - cqh);
    if (rem_need > 0) {
        int got_rem = 0, spins = 0;
        while (got_rem < rem_need) {
            uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
            if (cqh == tail) {
                (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
                if (++spins > 5000) {
                    printf("[qos_gate] FAIL phase3c drain remaining=%d got=%d\n", rem_need, got_rem);
                    return 47;
                }
                continue;
            }
            while (cqh != tail && got_rem < rem_need) {
                struct CqEntry ce = cq[cqh & CQ_MASK];
                cqh++;
                __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
                if (ce.result != 4096) return 47;
                got_rem++;
                rem_b++;
            }
        }
    }
    (void)rem_s;
    uint64_t total_ring_cqs = rl.cqs_reaped + (uint64_t)rem_b;
    uint64_t def_3c_after = 0, max_3c_after = 0;
    if (read_nvme_qos_stats(&def_3c_after, &max_3c_after) != 0) return 48;
    if (rl.err != 0 || rl.cpu_seen != 1 || bg_3c_ok != 16 || total_ring_cqs <= 24ULL ||
        def_3c_after <= def_3c_before || max_3c_after > 24) {
        printf("[qos_gate] FAIL phase3c anti_livelock err=%d cpu=%d bg_ok=%d ring_cqs=%llu def=%llu max=%llu\n",
               rl.err, rl.cpu_seen, bg_3c_ok, (unsigned long long)total_ring_cqs,
               (unsigned long long)(def_3c_after - def_3c_before), (unsigned long long)max_3c_after);
        return 49;
    }
    printf("[qos_gate] PASS phase3c cross_core_nativering_anti_livelock bg_waves=%d ring_cqs=%llu deferred=%llu max_inflight=%llu\n",
           bg_3c_ok, (unsigned long long)total_ring_cqs,
           (unsigned long long)(def_3c_after - def_3c_before), (unsigned long long)max_3c_after);
    fflush(stdout);

    free(wbuf);
    free(rbuf);
    free(pbuf);
    close(nvfd);
    sync();

    printf("[qos_gate] ALL_PASS total_deferred=%llu max_inflight=%llu\n",
           (unsigned long long)def_3c_after, (unsigned long long)max_3c_after);
    fflush(stdout);
    return 0;
}
"""

BASELINE_C = r"""
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

int main(void) {
    struct stat st1, st2;
    if (stat("/mnt/qos_batch_wr.bin", &st1) != 0 || st1.st_size != 512 * 1024 ||
        stat("/mnt/qos_sla_wr.bin", &st2) != 0 || st2.st_size != 512 * 1024) {
        printf("[qos_base] FAIL missing verified files\n");
        return 1;
    }
    printf("[qos_base] OK\n");
    fflush(stdout);
    return 0;
}
"""


def run_checked(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
                timeout: int = 120) -> subprocess.CompletedProcess[str]:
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


def run_qemu_nvme(iso_path: Path, ext4_img: Path, timeout: int = 30) -> tuple[int, str]:
    try:
        res = subprocess.run(
            [
                QEMU,
                "-machine", "q35",
                "-enable-kvm",
                "-cpu", "host",
                "-smp", "2",
                "-m", "256M",
                "-serial", "stdio",
                "-no-reboot",
                "-display", "none",
                "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={ext4_img},if=none,id=nv0,format=raw,cache=writeback,discard=unmap",
                "-device", "nvme,drive=nv0,serial=LEXNVMEQOS,write-cache=on",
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
    with tempfile.TemporaryDirectory(prefix="lexell-blk-batch-qos-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[QOS-GATE] Building kernel.elf (--link-only --profile full)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--profile", "full"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        print("[QOS-GATE] Compiling lexfsd, qos_gate, and baseline binaries...")
        lexfsd_elf = tmpdir / "lexfsd.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(lexfsd_elf),
        ])

        gate_c = tmpdir / "qos_gate.c"
        gate_c.write_text(QOS_GATE_C)
        gate_elf = tmpdir / "qos_gate.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(gate_c), "-o", str(gate_elf),
        ])

        base_c = tmpdir / "qos_base.c"
        base_c.write_text(BASELINE_C)
        base_elf = tmpdir / "qos_base.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(base_c), "-o", str(base_elf),
        ])

        ext4_img = tmpdir / "nvme_qos_ext4.img"
        ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexnvmeqos", str(ext4_img)])

        iso_gate_root = tmpdir / "iso_gate"
        (iso_gate_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_gate_root / "boot" / "kernel.elf")
        shutil.copy2(lexfsd_elf, iso_gate_root / "boot" / "lexfsd.elf")
        shutil.copy2(gate_elf, iso_gate_root / "boot" / "qos_gate.elf")
        (iso_gate_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/qos_gate.elf\n"
            "    module_cmdline: qos_gate\n"
        )
        iso_gate = tmpdir / "qos_gate.iso"
        build_limine_iso(iso_gate_root, iso_gate)

        iso_base_root = tmpdir / "iso_base"
        (iso_base_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_base_root / "boot" / "kernel.elf")
        shutil.copy2(lexfsd_elf, iso_base_root / "boot" / "lexfsd.elf")
        shutil.copy2(base_elf, iso_base_root / "boot" / "qos_base.elf")
        (iso_base_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/qos_base.elf\n"
            "    module_cmdline: qos_base\n"
        )
        iso_base = tmpdir / "qos_base.iso"
        build_limine_iso(iso_base_root, iso_base)

        print("[QOS-GATE] Boot 1: Running live QEMU/KVM NVMe SYS_LEXELL_BLK_BATCH QoS gate...")
        rc1, log1 = run_qemu_nvme(iso_gate, ext4_img)
        if rc1 != 33 or "[qos_gate] ALL_PASS" not in log1:
            raise RuntimeError(f"QOS gate failed (rc={rc1}):\n{log1}")
        for pat in (
            "queues=2, msix=1",
            "[qos_gate] PASS phase1 direct_raw_and_clamp",
            "[qos_gate] PASS phase2 lexfsd_qos_propagation",
            "[qos_gate] PASS phase3b core1_same_core_direct",
            "[qos_gate] PASS phase3a core0_concurrent_lexfsd_and_sla",
            "[qos_gate] PASS phase3c cross_core_nativering_anti_livelock",
        ):
            if pat not in log1:
                raise RuntimeError(f"QOS gate missing expected marker '{pat}':\n{log1}")
        for line in log1.splitlines():
            if line.startswith("[qos_gate] "):
                print(" ", line)

        live_gate = parse_live_pages(log1, "Boot 1 (qos_gate)")

        m_all = re.search(r"\[qos_gate\] ALL_PASS total_deferred=(\d+) max_inflight=(\d+)", log1)
        assert m_all is not None
        total_def = int(m_all.group(1))
        max_infl = int(m_all.group(2))
        if total_def <= 0 or max_infl == 0 or max_infl > 24:
            raise RuntimeError(f"Invalid QoS metrics: total_deferred={total_def}, max_inflight={max_infl}")

        print("[QOS-GATE] Boot 2: Baseline clean shutdown for 0-frame-leak verification...")
        rc2, log2 = run_qemu_nvme(iso_base, ext4_img)
        if rc2 != 33 or "[qos_base] OK" not in log2:
            raise RuntimeError(f"Baseline boot failed (rc={rc2}):\n{log2}")
        live_base = parse_live_pages(log2, "Boot 2 (baseline)")
        if live_gate != live_base:
            raise RuntimeError(f"Frame leak detected: live_pages(qos_gate)={live_gate} != baseline={live_base}")

        print("[QOS-GATE] Running host e2fsck -fn on NVMe ext4 image...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        elapsed = time.monotonic() - t0
        print(
            f"PASS: SYS_LEXELL_BLK_BATCH Enclave QoS & 25% Reservation KVM Gate "
            f"(nvme_batch_deferred={total_def}, max_inflight={max_infl}<=24, "
            f"live_pages={live_gate}=={live_base}, e2fsck=0, elapsed={elapsed:.2f}s)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
