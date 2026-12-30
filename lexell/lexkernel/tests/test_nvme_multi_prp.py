#!/usr/bin/env python3
"""Live QEMU q35 Multi-Controller NVMe + Multi-Page PRP (<= 2 MiB) Gate (Issue #4).

Verifies end-to-end on QEMU q35 + intel-iommu + pcie-root-ports (-smp 2):
  - Controller 0 (bus rp1, mdts=7 -> 512 KiB): /dev/nvme0n1 (8 MiB)
  - Controller 1 (bus rp2, mdts=9 -> 2 MiB):   /dev/nvme1n1 (12 MiB) + /dev/nvme1n2 (6 MiB)
  1. Distinct capacities via stat/BLKGETSIZE64/BLKSSZGET/lseek, distinct st_ino/st_rdev,
     -ENOENT for nonexistent controller/namespace paths, and independent data integrity
     across /dev/nvme0n1, /dev/nvme1n1, and /dev/nvme1n2 (zero cross-device aliasing).
  2. Multi-page PRP transfers: 8 KiB (PRP1+PRP2), 64 KiB, 512 KiB, and 2 MiB (full 511-entry
     PRP list) across scattered non-contiguous user pages via pwrite/pread, SYS_LEXELL_BLK_BATCH
     (reversed page order), and lexring (multi-controller + multi-page handleIdx), confirming:
       - Controller 1 (mdts=9): 1 hardware NVMe SQE for a 2 MiB transfer (not 512 x 4 KiB).
       - Controller 0 (mdts=7): MDTS clamping cleanly splits 2 MiB into 4 x 512 KiB SQEs.
  3. Concurrent multi-core (Core 0 + Core 1) I/O across both controllers with MSI-X
     completions on BSP and AP (nvme_c0 > 0, nvme_c1 > 0), fsync & BLKDISCARD on /dev/nvme1n1,
     host backing file verification, and 0 leaked PMM frames on clean shutdown.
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

MULTI_PRP_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#define BLKGETSIZE64 0x80081272UL
#define BLKSSZGET    0x1268UL
#define BLKDISCARD   0x1277UL

#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_KICK        1457L
#define SYS_LEXELL_BLK_BATCH   1467L

#define LXL_OP_BLK_READ_4K   1U
#define LXL_OP_BLK_WRITE_4K  2U
#define LXL_HANDLE_NVME      0x80000000U
#define LXL_KICK_F_WAIT_ONE  1U
#define SQ_MASK              63U
#define CQ_MASK              255U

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
    uint32_t enclave;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

static int read_proc_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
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

static uint64_t read_nvme_io_ops(void) {
    char lk[4096];
    uint64_t ops = 0;
    if (read_proc_file("/proc/lexkernel", lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_io_ops=", &ops) != 0) {
        return UINT64_MAX;
    }
    return ops;
}

static uint32_t crc32_buf(const uint8_t *data, size_t len) {
    uint32_t crc = 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) {
        crc ^= data[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc >> 1) ^ (0xEDB88320U & (uint32_t)-(int32_t)(crc & 1U));
        }
    }
    return ~crc;
}

static void fill_pattern(uint8_t *buf, size_t len, uint32_t seed) {
    for (size_t pg = 0; pg < len / 4096; pg++) {
        uint64_t *w = (uint64_t *)(buf + pg * 4096);
        for (size_t j = 0; j < 512; j++) {
            uint64_t v = ((uint64_t)seed << 32) ^ ((uint64_t)pg << 16) ^ (uint64_t)j;
            v = v * 6364136223846793005ULL + 1442695040888963407ULL;
            w[j] = v;
        }
    }
}

/* Allocate a 2 MiB buffer backed by intentionally non-contiguous physical pages
 * by faulting pages in scrambled order interleaved with dummy allocations. */
static uint8_t *alloc_scattered_buf(size_t sz) {
    uint8_t *buf = (uint8_t *)mmap(NULL, sz, PROT_READ | PROT_WRITE,
                                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (buf == MAP_FAILED) return NULL;
    size_t npg = sz / 4096;
    uint8_t *noise = (uint8_t *)mmap(NULL, npg * 4096, PROT_READ | PROT_WRITE,
                                     MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    /* Touch buf pages in non-linear coprime stride order interleaved with noise pages */
    for (size_t i = 0; i < npg; i++) {
        size_t pg = (i * 137U + 29U) % npg;
        buf[pg * 4096] = (uint8_t)(pg & 0xFFU);
        if (noise != MAP_FAILED) {
            noise[i * 4096] = (uint8_t)(i & 0xFFU);
        }
    }
    if (noise != MAP_FAILED) {
        munmap(noise, npg * 4096);
    }
    return buf;
}

static int verify_dev_meta(const char *path, int fd, uint64_t want_bytes,
                           ino_t *ino_out, dev_t *rdev_out) {
    struct stat st;
    if (fstat(fd, &st) != 0) {
        printf("[multi_prp] FAIL fstat(%s) errno=%d\n", path, errno);
        return -1;
    }
    if (!S_ISBLK(st.st_mode) || (uint64_t)st.st_size != want_bytes) {
        printf("[multi_prp] FAIL stat(%s) mode=0x%x size=%llu want=%llu\n",
               path, (unsigned)st.st_mode, (unsigned long long)st.st_size,
               (unsigned long long)want_bytes);
        return -1;
    }
    uint64_t bsz = 0;
    uint32_t ssz = 0;
    if (ioctl(fd, BLKGETSIZE64, &bsz) != 0 || bsz != want_bytes) {
        printf("[multi_prp] FAIL BLKGETSIZE64(%s) got=%llu want=%llu errno=%d\n",
               path, (unsigned long long)bsz, (unsigned long long)want_bytes, errno);
        return -1;
    }
    if (ioctl(fd, BLKSSZGET, &ssz) != 0 || (ssz != 512 && ssz != 4096)) {
        printf("[multi_prp] FAIL BLKSSZGET(%s) got=%u errno=%d\n", path, ssz, errno);
        return -1;
    }
    off_t end = lseek(fd, 0, SEEK_END);
    if ((uint64_t)end != want_bytes) {
        printf("[multi_prp] FAIL lseek(%s, SEEK_END) got=%lld want=%llu\n",
               path, (long long)end, (unsigned long long)want_bytes);
        return -1;
    }
    lseek(fd, 0, SEEK_SET);
    *ino_out = st.st_ino;
    *rdev_out = st.st_rdev;
    return 0;
}

static int test_prp_size(int fd, uint8_t *wbuf, uint8_t *rbuf, size_t sz,
                         uint64_t off, uint32_t seed, uint64_t max_expected_ops,
                         const char *label) {
    fill_pattern(wbuf, sz, seed);
    memset(rbuf, 0xCC, sz);
    uint32_t expect_crc = crc32_buf(wbuf, sz);

    uint64_t ops0 = read_nvme_io_ops();
    ssize_t w = pwrite(fd, wbuf, sz, (off_t)off);
    if (w != (ssize_t)sz) {
        printf("[multi_prp] FAIL %s pwrite got=%ld want=%zu errno=%d\n",
               label, (long)w, sz, errno);
        return -1;
    }
    ssize_t r = pread(fd, rbuf, sz, (off_t)off);
    if (r != (ssize_t)sz) {
        printf("[multi_prp] FAIL %s pread got=%ld want=%zu errno=%d\n",
               label, (long)r, sz, errno);
        return -1;
    }
    uint64_t ops1 = read_nvme_io_ops();
    uint32_t got_crc = crc32_buf(rbuf, sz);
    if (got_crc != expect_crc || memcmp(wbuf, rbuf, sz) != 0) {
        printf("[multi_prp] FAIL %s checksum mismatch expect=0x%08x got=0x%08x\n",
               label, expect_crc, got_crc);
        return -1;
    }
    uint64_t delta = ops1 - ops0;
    if (delta == 0 || delta > max_expected_ops) {
        printf("[multi_prp] FAIL %s ioOps delta=%llu expected <= %llu\n",
               label, (unsigned long long)delta, (unsigned long long)max_expected_ops);
        return -1;
    }
    printf("[multi_prp] PASS %s size=%zu crc=0x%08x ioOps_delta=%llu (<= %llu)\n",
           label, sz, got_crc, (unsigned long long)delta, (unsigned long long)max_expected_ops);
    fflush(stdout);
    return 0;
}

static int run_batch_2m(int fd, uint8_t *wbuf, uint8_t *rbuf, uint64_t off, uint32_t seed) {
    const int N = 512; /* 2 MiB */
    fill_pattern(wbuf, (size_t)N * 4096U, seed);
    memset(rbuf, 0x55, (size_t)N * 4096U);

    struct blk_batch_req *reqs = (struct blk_batch_req *)calloc((size_t)N, sizeof(*reqs));
    if (!reqs) return -1;

    /* Map LBA i -> page (N - 1 - i) so virtual & physical pages are strictly non-contiguous! */
    for (int i = 0; i < N; i++) {
        reqs[i].byte_off = off + (uint64_t)i * 4096ULL;
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(wbuf + (size_t)(N - 1 - i) * 4096U);
        reqs[i].is_write = 1U;
        reqs[i].pad      = 0U;
    }
    uint64_t ops0 = read_nvme_io_ops();
    long rc = syscall(SYS_LEXELL_BLK_BATCH, (long)fd, reqs, (long)N);
    if (rc != (long)N) {
        printf("[multi_prp] FAIL batch 2MiB write rc=%ld errno=%d\n", rc, errno);
        free(reqs);
        return -1;
    }

    for (int i = 0; i < N; i++) {
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(rbuf + (size_t)(N - 1 - i) * 4096U);
        reqs[i].is_write = 0U;
    }
    rc = syscall(SYS_LEXELL_BLK_BATCH, (long)fd, reqs, (long)N);
    uint64_t ops1 = read_nvme_io_ops();
    free(reqs);
    if (rc != (long)N) {
        printf("[multi_prp] FAIL batch 2MiB read rc=%ld errno=%d\n", rc, errno);
        return -1;
    }
    if (memcmp(wbuf, rbuf, (size_t)N * 4096U) != 0) {
        printf("[multi_prp] FAIL batch 2MiB data mismatch\n");
        return -1;
    }
    uint64_t delta = ops1 - ops0;
    if (delta != 2ULL) {
        printf("[multi_prp] FAIL batch 2MiB expected exactly 2 coalesced SQEs, got %llu\n",
               (unsigned long long)delta);
        return -1;
    }
    printf("[multi_prp] PASS batch_2m_reversed_pages crc=0x%08x ioOps_delta=%llu (exact 2 SQEs)\n",
           crc32_buf(rbuf, (size_t)N * 4096U), (unsigned long long)delta);
    fflush(stdout);
    return 0;
}

static int run_lexring_multictrl_64k(void) {
    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[multi_prp] FAIL SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return -1;
    }
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)ring_va;
    struct SqEntry *sq = (struct SqEntry *)(uintptr_t)(ring_va + 0x1000L);
    struct CqEntry *cq = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000L);
    uint8_t *arena = (uint8_t *)(uintptr_t)(ring_va + 0x00200000L);

    const uint32_t LEN = 65536U; /* 16 x 4 KiB pages */
    const uint32_t HANDLE_C1_NS2 = (1U << 8) | 1U; /* ctrl=1, nsIdx=1 (/dev/nvme1n2) */
    const uint64_t SECTOR_BASE = (1024ULL * 1024ULL) / 512ULL; /* 1 MiB offset on nvme1n2 */

    fill_pattern(arena, LEN, 0xCAFE1234U);
    memset(arena + LEN, 0x99, LEN);
    uint32_t expect_crc = crc32_buf(arena, LEN);

    uint64_t ops0 = read_nvme_io_ops();
    uint32_t sqt = ctrl->sqTail;
    uint32_t cqh = ctrl->cqHead;

    /* Submit 64 KiB write on /dev/nvme1n2 */
    memset(&sq[sqt & SQ_MASK], 0, sizeof(struct SqEntry));
    sq[sqt & SQ_MASK].opcode      = LXL_OP_BLK_WRITE_4K;
    sq[sqt & SQ_MASK].handleIdx   = HANDLE_C1_NS2;
    sq[sqt & SQ_MASK].arenaOffset = 0;
    sq[sqt & SQ_MASK].byteLen     = LEN;
    sq[sqt & SQ_MASK].sectorOrArg = SECTOR_BASE;
    sq[sqt & SQ_MASK].coroPtr     = 0x7701ULL;
    __atomic_store_n(&ctrl->sqTail, sqt + 1U, __ATOMIC_RELEASE);
    sqt++;

    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == cqh) {
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
    }
    struct CqEntry cqe = cq[cqh & CQ_MASK];
    cqh++;
    __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
    if (cqe.coroPtr != 0x7701ULL || cqe.result != (int32_t)LEN) {
        printf("[multi_prp] FAIL lexring 64K write cqe=(0x%llx, %d)\n",
               (unsigned long long)cqe.coroPtr, cqe.result);
        return -1;
    }

    /* Submit 64 KiB read back into arena + LEN */
    memset(&sq[sqt & SQ_MASK], 0, sizeof(struct SqEntry));
    sq[sqt & SQ_MASK].opcode      = LXL_OP_BLK_READ_4K;
    sq[sqt & SQ_MASK].handleIdx   = HANDLE_C1_NS2;
    sq[sqt & SQ_MASK].arenaOffset = LEN;
    sq[sqt & SQ_MASK].byteLen     = LEN;
    sq[sqt & SQ_MASK].sectorOrArg = SECTOR_BASE;
    sq[sqt & SQ_MASK].coroPtr     = 0x7702ULL;
    __atomic_store_n(&ctrl->sqTail, sqt + 1U, __ATOMIC_RELEASE);
    sqt++;

    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == cqh) {
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
    }
    cqe = cq[cqh & CQ_MASK];
    cqh++;
    __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
    uint64_t ops1 = read_nvme_io_ops();
    if (cqe.coroPtr != 0x7702ULL || cqe.result != (int32_t)LEN) {
        printf("[multi_prp] FAIL lexring 64K read cqe=(0x%llx, %d)\n",
               (unsigned long long)cqe.coroPtr, cqe.result);
        return -1;
    }
    if (crc32_buf(arena + LEN, LEN) != expect_crc || memcmp(arena, arena + LEN, LEN) != 0) {
        printf("[multi_prp] FAIL lexring 64K data mismatch\n");
        return -1;
    }
    uint64_t delta = ops1 - ops0;
    if (delta != 2ULL) {
        printf("[multi_prp] FAIL lexring 64K expected 2 SQEs, got %llu\n", (unsigned long long)delta);
        return -1;
    }

    /* Phase 2C: lexring negative tests (must post error CQEs & NEVER wedge SQ!) */
    /* nvme1n2 is 6 MiB = 1536 4K blocks = 12288 512B sectors; nvme0n1 has mdts=512 KiB */
    struct {
        uint32_t handle;
        uint32_t byte_len;
        uint64_t sector;
        int32_t  want_err;
        const char *name;
    } neg_cases[] = {
        { LXL_HANDLE_NVME | HANDLE_C1_NS2, 4096U, 1536ULL * 8ULL,                -22, "oob_exact_end" },
        { LXL_HANDLE_NVME | HANDLE_C1_NS2, 4096U, (1536ULL - 1ULL) * 8ULL + 7ULL,-22, "unaligned_eod_1pg" },
        { LXL_HANDLE_NVME | HANDLE_C1_NS2, 8192U, (1536ULL - 2ULL) * 8ULL + 7ULL,-22, "unaligned_eod_2pg" },
        { 0x00010000U,                     4096U, 0ULL,                          -22, "reserved_handle_bit" },
        { LXL_HANDLE_NVME | 0x00010101U,   4096U, 0ULL,                          -22, "reserved_handle_with_flag" },
        { LXL_HANDLE_NVME | (7U << 8),     4096U, 0ULL,                          -22, "invalid_ctrl_idx" },
        { LXL_HANDLE_NVME | (1U << 8) | 7U,4096U, 0ULL,                          -22, "invalid_ns_idx" },
        { LXL_HANDLE_NVME | 0U,         1048576U, 0ULL,                          -22, "exceeds_mdts_ctrl0" },
    };
    for (size_t i = 0; i < sizeof(neg_cases) / sizeof(neg_cases[0]); i++) {
        uint64_t tag = 0x7800ULL + (uint64_t)i;
        memset(&sq[sqt & SQ_MASK], 0, sizeof(struct SqEntry));
        sq[sqt & SQ_MASK].opcode      = LXL_OP_BLK_READ_4K;
        sq[sqt & SQ_MASK].handleIdx   = neg_cases[i].handle;
        sq[sqt & SQ_MASK].arenaOffset = 2U * LEN;
        sq[sqt & SQ_MASK].byteLen     = neg_cases[i].byte_len;
        sq[sqt & SQ_MASK].sectorOrArg = neg_cases[i].sector;
        sq[sqt & SQ_MASK].coroPtr     = tag;
        __atomic_store_n(&ctrl->sqTail, sqt + 1U, __ATOMIC_RELEASE);
        sqt++;
        while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == cqh) {
            (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
        }
        cqe = cq[cqh & CQ_MASK];
        cqh++;
        __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
        if (cqe.coroPtr != tag || cqe.result != neg_cases[i].want_err) {
            printf("[multi_prp] FAIL lexring neg(%s) cqe=(0x%llx, %d) want=(0x%llx, %d)\n",
                   neg_cases[i].name, (unsigned long long)cqe.coroPtr, cqe.result,
                   (unsigned long long)tag, neg_cases[i].want_err);
            return -1;
        }
    }
    /* Follow-up valid op proves SQ did NOT stall after all negative cases */
    memset(arena + 2U * LEN, 0x33, 4096U);
    memset(&sq[sqt & SQ_MASK], 0, sizeof(struct SqEntry));
    sq[sqt & SQ_MASK].opcode      = LXL_OP_BLK_READ_4K;
    sq[sqt & SQ_MASK].handleIdx   = LXL_HANDLE_NVME | HANDLE_C1_NS2;
    sq[sqt & SQ_MASK].arenaOffset = 2U * LEN;
    sq[sqt & SQ_MASK].byteLen     = 4096U;
    sq[sqt & SQ_MASK].sectorOrArg = SECTOR_BASE;
    sq[sqt & SQ_MASK].coroPtr     = 0x78FFULL;
    __atomic_store_n(&ctrl->sqTail, sqt + 1U, __ATOMIC_RELEASE);
    sqt++;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == cqh) {
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
    }
    cqe = cq[cqh & CQ_MASK];
    cqh++;
    __atomic_store_n(&ctrl->cqHead, cqh, __ATOMIC_RELEASE);
    if (cqe.coroPtr != 0x78FFULL || cqe.result != 4096 || memcmp(arena, arena + 2U * LEN, 4096U) != 0) {
        printf("[multi_prp] FAIL lexring post-neg valid read cqe=(0x%llx, %d)\n",
               (unsigned long long)cqe.coroPtr, cqe.result);
        return -1;
    }

    printf("[multi_prp] PASS lexring_nvme1n2_64k_and_neg crc=0x%08x ioOps_delta=%llu\n",
           expect_crc, (unsigned long long)delta);
    fflush(stdout);
    return 0;
}

struct mp_worker_ctx {
    int fd0;
    int fd1n1;
    int fd1n2;
    int cpu_seen;
    int rc;
};

static int batch_rw_verify(int fd, uint64_t off, int n_pages, uint32_t seed) {
    size_t sz = (size_t)n_pages * 4096U;
    uint8_t *wb = alloc_scattered_buf(sz);
    uint8_t *rb = alloc_scattered_buf(sz);
    struct blk_batch_req *reqs = (struct blk_batch_req *)calloc((size_t)n_pages, sizeof(*reqs));
    if (!wb || !rb || !reqs) {
        if (wb) munmap(wb, sz);
        if (rb) munmap(rb, sz);
        free(reqs);
        return -1;
    }
    fill_pattern(wb, sz, seed);
    memset(rb, 0xAA, sz);
    for (int i = 0; i < n_pages; i++) {
        reqs[i].byte_off = off + (uint64_t)i * 4096ULL;
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(wb + (size_t)i * 4096U);
        reqs[i].is_write = 1U;
    }
    if (syscall(SYS_LEXELL_BLK_BATCH, (long)fd, reqs, (long)n_pages) != (long)n_pages) {
        munmap(wb, sz); munmap(rb, sz); free(reqs); return -2;
    }
    for (int i = 0; i < n_pages; i++) {
        reqs[i].buf_va   = (uint64_t)(uintptr_t)(rb + (size_t)i * 4096U);
        reqs[i].is_write = 0U;
    }
    if (syscall(SYS_LEXELL_BLK_BATCH, (long)fd, reqs, (long)n_pages) != (long)n_pages) {
        munmap(wb, sz); munmap(rb, sz); free(reqs); return -3;
    }
    int ok = (memcmp(wb, rb, sz) == 0) ? 0 : -4;
    munmap(wb, sz);
    munmap(rb, sz);
    free(reqs);
    return ok;
}

static void *ap_core1_worker(void *arg) {
    struct mp_worker_ctx *ctx = (struct mp_worker_ctx *)arg;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    ctx->cpu_seen = sched_getcpu();

    /* Exercise MSI-X async batch I/O on Core 1 across ALL 3 devices */
    for (int r = 0; r < 6; r++) {
        if (batch_rw_verify(ctx->fd0,   5ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xA100U + (uint32_t)r) != 0) {
            ctx->rc = 10; return NULL;
        }
        if (batch_rw_verify(ctx->fd1n1, 8ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xB200U + (uint32_t)r) != 0) {
            ctx->rc = 11; return NULL;
        }
        if (batch_rw_verify(ctx->fd1n2, 3ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xC300U + (uint32_t)r) != 0) {
            ctx->rc = 12; return NULL;
        }
    }

    /* Exercise fsync + BLKDISCARD on /dev/nvme1n1 from AP Core 1 */
    uint8_t *dbuf = alloc_scattered_buf(65536U);
    if (!dbuf) { ctx->rc = 13; return NULL; }
    memset(dbuf, 0xE7, 65536U);
    const uint64_t DISC_OFF = 10ULL * 1024ULL * 1024ULL;
    if (pwrite(ctx->fd1n1, dbuf, 65536U, (off_t)DISC_OFF) != 65536) {
        munmap(dbuf, 65536U); ctx->rc = 14; return NULL;
    }
    if (fsync(ctx->fd1n1) != 0) {
        munmap(dbuf, 65536U); ctx->rc = 15; return NULL;
    }
    uint64_t range[2] = { DISC_OFF, 65536ULL };
    if (ioctl(ctx->fd1n1, BLKDISCARD, range) != 0) {
        munmap(dbuf, 65536U); ctx->rc = 16; return NULL;
    }
    memset(dbuf, 0xAA, 65536U);
    if (pread(ctx->fd1n1, dbuf, 65536U, (off_t)DISC_OFF) != 65536) {
        munmap(dbuf, 65536U); ctx->rc = 17; return NULL;
    }
    for (size_t i = 0; i < 65536U; i++) {
        if (dbuf[i] != 0) {
            munmap(dbuf, 65536U); ctx->rc = 18; return NULL;
        }
    }
    munmap(dbuf, 65536U);
    ctx->rc = 0;
    return NULL;
}

int main(void) {
    char lk[4096];
    uint64_t ctrls = 0, fl0 = 0, dsm0 = 0;
    if (read_proc_file("/proc/lexkernel", lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_ctrls=", &ctrls) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl0) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm0) != 0) {
        printf("[multi_prp] FAIL read /proc/lexkernel: %s\n", lk);
        return 1;
    }
    if (ctrls != 2ULL) {
        printf("[multi_prp] FAIL expected nvme_ctrls=2, got %llu\n", (unsigned long long)ctrls);
        return 2;
    }

    char pci[4096];
    if (read_proc_file("/proc/pci", pci, sizeof(pci)) != 0) {
        printf("[multi_prp] FAIL read /proc/pci\n");
        return 3;
    }
    int ring0_nvme_cnt = 0;
    char *line = pci;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x010802") && strstr(line, "owner=ring0")) {
            ring0_nvme_cnt++;
        }
        line = nl ? nl + 1 : NULL;
    }
    if (ring0_nvme_cnt != 2) {
        printf("[multi_prp] FAIL expected 2 ring0 NVMe controllers in /proc/pci, got %d\n", ring0_nvme_cnt);
        return 4;
    }

    /* Nonexistent paths must fail with ENOENT */
    const char *bad_paths[] = {
        "/dev/nvme0n2", "/dev/nvme1n3", "/dev/nvme2n1", "/dev/nvme0n0", "/dev/nvme00n1"
    };
    for (size_t i = 0; i < sizeof(bad_paths) / sizeof(bad_paths[0]); i++) {
        int bfd = open(bad_paths[i], O_RDONLY);
        if (bfd >= 0 || errno != ENOENT) {
            printf("[multi_prp] FAIL bad path %s returned fd=%d errno=%d (want ENOENT)\n",
                   bad_paths[i], bfd, errno);
            if (bfd >= 0) close(bfd);
            return 5;
        }
    }

    int fd0   = open("/dev/nvme0n1", O_RDWR);
    int fd1n1 = open("/dev/nvme1n1", O_RDWR);
    int fd1n2 = open("/dev/nvme1n2", O_RDWR);
    if (fd0 < 0 || fd1n1 < 0 || fd1n2 < 0) {
        printf("[multi_prp] FAIL open devices fd0=%d fd1n1=%d fd1n2=%d errno=%d\n",
               fd0, fd1n1, fd1n2, errno);
        return 6;
    }

    ino_t ino0 = 0, ino1 = 0, ino2 = 0;
    dev_t rdev0 = 0, rdev1 = 0, rdev2 = 0;
    if (verify_dev_meta("/dev/nvme0n1", fd0,   8ULL * 1024ULL * 1024ULL,  &ino0, &rdev0) != 0 ||
        verify_dev_meta("/dev/nvme1n1", fd1n1, 12ULL * 1024ULL * 1024ULL, &ino1, &rdev1) != 0 ||
        verify_dev_meta("/dev/nvme1n2", fd1n2, 6ULL * 1024ULL * 1024ULL,  &ino2, &rdev2) != 0) {
        return 7;
    }
    if (ino0 != 0x4000 || ino1 != 0x4010 || ino2 != 0x4011 ||
        rdev0 == rdev1 || rdev1 == rdev2 || rdev0 == rdev2) {
        printf("[multi_prp] FAIL device st_ino/st_rdev unexpected ino=(0x%llx,0x%llx,0x%llx)\n",
               (unsigned long long)ino0, (unsigned long long)ino1, (unsigned long long)ino2);
        return 8;
    }
    printf("[multi_prp] PASS phase1_discovery_and_meta ctrls=%llu ring0=%d sizes=8M/12M/6M\n",
           (unsigned long long)ctrls, ring0_nvme_cnt);
    fflush(stdout);

    /* Phase 1B: Independent data integrity across all 3 devices (zero aliasing) */
    const size_t TWO_MIB = 2U * 1024U * 1024U;
    uint8_t *wbuf = alloc_scattered_buf(TWO_MIB);
    uint8_t *rbuf = alloc_scattered_buf(TWO_MIB);
    if (!wbuf || !rbuf) return 9;

    fill_pattern(wbuf, 65536U, 0x11110001U);
    if (pwrite(fd0,   wbuf, 65536U, 0) != 65536) return 10;
    fill_pattern(wbuf, 65536U, 0x22220002U);
    if (pwrite(fd1n1, wbuf, 65536U, 0) != 65536) return 11;
    fill_pattern(wbuf, 65536U, 0x33330003U);
    if (pwrite(fd1n2, wbuf, 65536U, 0) != 65536) return 12;

    fill_pattern(wbuf, 65536U, 0x11110001U);
    if (pread(fd0, rbuf, 65536U, 0) != 65536 || memcmp(wbuf, rbuf, 65536U) != 0) return 13;
    fill_pattern(wbuf, 65536U, 0x22220002U);
    if (pread(fd1n1, rbuf, 65536U, 0) != 65536 || memcmp(wbuf, rbuf, 65536U) != 0) return 14;
    fill_pattern(wbuf, 65536U, 0x33330003U);
    if (pread(fd1n2, rbuf, 65536U, 0) != 65536 || memcmp(wbuf, rbuf, 65536U) != 0) return 15;
    printf("[multi_prp] PASS phase1b_no_cross_device_aliasing\n");
    fflush(stdout);

    /* Phase 2: Multi-page PRP transfers (8K PRP1+PRP2, 64K, 512K, 2M) + MDTS clamping */
    if (test_prp_size(fd1n1, wbuf, rbuf, 8192U,          1U * 1024U * 1024U, 0x4001U, 2ULL, "nvme1n1_8k_prp12") != 0) return 20;
    if (test_prp_size(fd1n1, wbuf, rbuf, 65536U,         2U * 1024U * 1024U, 0x4002U, 2ULL, "nvme1n1_64k_prplist") != 0) return 21;
    if (test_prp_size(fd1n1, wbuf, rbuf, 512U * 1024U,   3U * 1024U * 1024U, 0x4003U, 2ULL, "nvme1n1_512k_prplist") != 0) return 22;
    if (test_prp_size(fd1n1, wbuf, rbuf, TWO_MIB,        4U * 1024U * 1024U, 0x4004U, 2ULL, "nvme1n1_2m_single_sqe") != 0) return 23;
    /* Controller 0 has mdts=7 (512 KiB), so 2 MiB splits into 4x512 KiB write + 4x512 KiB read = 8 SQEs */
    if (test_prp_size(fd0,   wbuf, rbuf, TWO_MIB,        1U * 1024U * 1024U, 0x5001U, 8ULL, "nvme0n1_2m_mdts512k") != 0) return 24;
    if (run_batch_2m(fd1n1,  wbuf, rbuf,                 6U * 1024U * 1024U, 0x6001U) != 0) return 25;

    munmap(wbuf, TWO_MIB);
    munmap(rbuf, TWO_MIB);

    /* Phase 2B: lexring multi-controller + multi-page 64 KiB on /dev/nvme1n2 */
    if (run_lexring_multictrl_64k() != 0) return 26;

    /* Phase 3: Concurrent multi-core I/O across both controllers + fsync/BLKDISCARD on /dev/nvme1n1 */
    struct mp_worker_ctx wctx;
    memset(&wctx, 0, sizeof(wctx));
    wctx.fd0   = fd0;
    wctx.fd1n1 = fd1n1;
    wctx.fd1n2 = fd1n2;
    wctx.cpu_seen = -1;
    wctx.rc = -1;

    pthread_t thr;
    if (pthread_create(&thr, NULL, ap_core1_worker, &wctx) != 0) {
        printf("[multi_prp] FAIL pthread_create errno=%d\n", errno);
        return 30;
    }

    /* Core 0 concurrently runs multi-page batch I/O across both controllers */
    for (int r = 0; r < 6; r++) {
        if (batch_rw_verify(fd0,   4ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xD100U + (uint32_t)r) != 0) return 31;
        if (batch_rw_verify(fd1n1, 9ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xE200U + (uint32_t)r) != 0) return 32;
        if (batch_rw_verify(fd1n2, 2ULL * 1024ULL * 1024ULL + (uint64_t)r * 65536ULL, 16, 0xF300U + (uint32_t)r) != 0) return 33;
    }
    if (fsync(fd1n1) != 0 || fsync(fd0) != 0 || fsync(fd1n2) != 0) {
        printf("[multi_prp] FAIL fsync errno=%d\n", errno);
        return 34;
    }

    pthread_join(thr, NULL);
    if (wctx.rc != 0 || wctx.cpu_seen != 1) {
        printf("[multi_prp] FAIL Core 1 worker rc=%d cpu=%d\n", wctx.rc, wctx.cpu_seen);
        return 35;
    }

    uint64_t fl1 = 0, dsm1 = 0;
    if (read_proc_file("/proc/lexkernel", lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl1) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm1) != 0) {
        return 36;
    }
    if (fl1 < fl0 + 4ULL || dsm1 < dsm0 + 1ULL) {
        printf("[multi_prp] FAIL flush/dsm counters fl=(%llu->%llu) dsm=(%llu->%llu)\n",
               (unsigned long long)fl0, (unsigned long long)fl1,
               (unsigned long long)dsm0, (unsigned long long)dsm1);
        return 37;
    }

    char acpi[4096];
    uint64_t nv_c0 = 0, nv_c1 = 0, nv_q = 0;
    if (read_proc_file("/proc/acpi", acpi, sizeof(acpi)) != 0 ||
        parse_u64(acpi, "nvme_queues=", &nv_q) != 0 ||
        parse_u64(acpi, "nvme_c0=", &nv_c0) != 0 ||
        parse_u64(acpi, "nvme_c1=", &nv_c1) != 0) {
        printf("[multi_prp] FAIL read /proc/acpi: %s\n", acpi);
        return 38;
    }
    if (nv_q < 4ULL || nv_c0 == 0ULL || nv_c1 == 0ULL) {
        printf("[multi_prp] FAIL MSI-X queues=%llu c0=%llu c1=%llu\n",
               (unsigned long long)nv_q, (unsigned long long)nv_c0, (unsigned long long)nv_c1);
        return 39;
    }

    close(fd0);
    close(fd1n1);
    close(fd1n2);
    printf("[multi_prp] PASS phase3_multicore_msix_flush_dsm queues=%llu c0=%llu c1=%llu flushes=%llu dsm=%llu\n",
           (unsigned long long)nv_q, (unsigned long long)nv_c0, (unsigned long long)nv_c1,
           (unsigned long long)(fl1 - fl0), (unsigned long long)(dsm1 - dsm0));
    printf("NVME_MULTI_PRP_GATE_PASS\n");
    fflush(stdout);
    return 0;
}
"""

BASELINE_C = r"""
#include <stdio.h>
int main(void) {
    printf("NVME_MULTI_PRP_BASELINE_PASS\n");
    fflush(stdout);
    return 0;
}
"""

COEXIST_4K_SPARSE_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#define BLKGETSIZE64 0x80081272UL
#define BLKSSZGET    0x1268UL

#define SYS_LEXELL_SETUP_RINGS  1450L
#define SYS_LEXELL_KICK         1457L
#define SYS_LEXELL_VFIO_CLAIM   1460L
#define SYS_LEXELL_VFIO_RELEASE 1462L

#define LXL_OP_BLK_READ_4K   1U
#define LXL_OP_BLK_WRITE_4K  2U
#define LXL_HANDLE_NVME      0x80000000U
#define LXL_KICK_F_WAIT_ONE  1U
#define SQ_MASK              63U
#define CQ_MASK              255U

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
    uint32_t enclave;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct VfioDeviceInfo {
    uint64_t bar0_va;
    uint64_t bar0_size;
    uint64_t dma_va;
    uint64_t dma_iova;
    uint32_t dma_size;
    uint32_t handle;
    uint16_t bdf;
    uint16_t vendor_id;
    uint16_t device_id;
    uint16_t generation;
    uint32_t class_code;
    uint8_t  has_msix;
    uint8_t  has_flr;
    uint16_t domain_id;
    uint64_t bar0_mapped;
};

static struct CqEntry submit_and_wait(
    volatile struct RingCtrlPage *ctrl,
    struct SqEntry *sq,
    struct CqEntry *cq,
    uint32_t *sqt,
    uint32_t *cqh,
    uint32_t opcode,
    uint32_t handleIdx,
    uint32_t arenaOffset,
    uint32_t byteLen,
    uint64_t sectorOrArg,
    uint64_t tag
) {
    struct SqEntry *e = &sq[*sqt & SQ_MASK];
    memset(e, 0, sizeof(*e));
    e->opcode      = opcode;
    e->handleIdx   = handleIdx;
    e->arenaOffset = arenaOffset;
    e->byteLen     = byteLen;
    e->sectorOrArg = sectorOrArg;
    e->coroPtr     = tag;
    __atomic_store_n(&ctrl->sqTail, *sqt + 1U, __ATOMIC_RELEASE);
    (*sqt)++;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == *cqh) {
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
    }
    struct CqEntry cqe = cq[*cqh & CQ_MASK];
    (*cqh)++;
    __atomic_store_n(&ctrl->cqHead, *cqh, __ATOMIC_RELEASE);
    return cqe;
}

static int find_second_nvme_bdf(uint32_t *bdf_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    int seen = 0;
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x010802") && strstr(line, "owner=ring0")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                seen++;
                if (seen == 2) {
                    *bdf_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                    return 0;
                }
            }
        }
        line = nl ? nl + 1 : NULL;
    }
    return -1;
}

int main(void) {
    /* 1. Sparse NSID (nsid=5 without nsid=1) + 4K logical_block_size */
    int bad1 = open("/dev/nvme0n1", O_RDONLY);
    if (bad1 >= 0 || errno != ENOENT) {
        printf("[coexist_4k] FAIL /dev/nvme0n1 should be ENOENT got fd=%d errno=%d\n", bad1, errno);
        return 1;
    }
    /* High NSID (> 4095) path must parse cleanly (and return ENOENT since not active, not EINVAL) */
    int bad5000 = open("/dev/nvme0n5000", O_RDONLY);
    if (bad5000 >= 0 || errno != ENOENT) {
        printf("[coexist_4k] FAIL /dev/nvme0n5000 got fd=%d errno=%d\n", bad5000, errno);
        return 2;
    }

    int fd5 = open("/dev/nvme0n5", O_RDWR);
    if (fd5 < 0) {
        printf("[coexist_4k] FAIL open(/dev/nvme0n5) errno=%d\n", errno);
        return 3;
    }
    uint64_t sz = 0;
    uint32_t ssz = 0;
    if (ioctl(fd5, BLKGETSIZE64, &sz) != 0 || sz != 8ULL * 1024ULL * 1024ULL) {
        printf("[coexist_4k] FAIL BLKGETSIZE64 got=%llu errno=%d\n", (unsigned long long)sz, errno);
        return 4;
    }
    if (ioctl(fd5, BLKSSZGET, &ssz) != 0 || ssz != 4096U) {
        printf("[coexist_4k] FAIL BLKSSZGET got=%u (want 4096) errno=%d\n", ssz, errno);
        return 5;
    }
    uint8_t *wbuf = (uint8_t *)mmap(NULL, 65536U, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *rbuf = (uint8_t *)mmap(NULL, 65536U, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (wbuf == MAP_FAILED || rbuf == MAP_FAILED) return 6;
    if (pread(fd5, rbuf, 4096U, 0) != 4096 || memcmp(rbuf, "NVME_4K_NS5_SENTINEL", 20) != 0) {
        printf("[coexist_4k] FAIL initial /dev/nvme0n5 sentinel mismatch\n");
        return 7;
    }
    for (size_t i = 0; i < 65536U; i++) wbuf[i] = (uint8_t)((i * 29U + 7U) & 0xFFU);
    if (pwrite(fd5, wbuf, 65536U, 4096) != 65536 || pread(fd5, rbuf, 65536U, 4096) != 65536 ||
        memcmp(wbuf, rbuf, 65536U) != 0) {
        printf("[coexist_4k] FAIL 64K aligned R/W on 4K-sector /dev/nvme0n5\n");
        return 8;
    }
    munmap(wbuf, 65536U);
    munmap(rbuf, 65536U);
    printf("[coexist_4k] PASS sparse_nsid5_and_4k_sector_posix\n");
    fflush(stdout);

    /* 2. VirtIO-blk + NVMe lexring coexistence & 4K unaligned rejection */
    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[coexist_4k] FAIL SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return 9;
    }
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)ring_va;
    struct SqEntry *sq = (struct SqEntry *)(uintptr_t)(ring_va + 0x1000L);
    struct CqEntry *cq = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000L);
    uint8_t *arena = (uint8_t *)(uintptr_t)(ring_va + 0x00200000L);
    uint32_t sqt = ctrl->sqTail, cqh = ctrl->cqHead;

    /* 2a. handleIdx == 0, 4 KiB -> MUST route to VirtIO-blk */
    memset(arena, 0, 4096);
    struct CqEntry cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                                         LXL_OP_BLK_READ_4K, 0U, 0U, 4096U, 0ULL, 0xA001ULL);
    if (cqe.coroPtr != 0xA001ULL || cqe.result != 4096 ||
        memcmp(arena, "VIRTIO_COEXIST_SENTINEL", 23) != 0) {
        printf("[coexist_4k] FAIL handleIdx=0 4K did not hit VirtIO-blk res=%d\n", cqe.result);
        return 10;
    }

    /* 2b. handleIdx == 0, 8 KiB -> MUST reject with -EINVAL (NEVER silently route to NVMe!) */
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, 0U, 4096U, 8192U, 0ULL, 0xA002ULL);
    if (cqe.coroPtr != 0xA002ULL || cqe.result != -22) {
        printf("[coexist_4k] FAIL handleIdx=0 8K expected -22, got %d\n", cqe.result);
        return 11;
    }

    /* 2c. Explicit LXL_HANDLE_NVME | 0, 4 KiB, sector 0 -> MUST read /dev/nvme0n5 */
    memset(arena + 4096U, 0, 4096);
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME | 0U, 4096U, 4096U, 0ULL, 0xA003ULL);
    if (cqe.coroPtr != 0xA003ULL || cqe.result != 4096 ||
        memcmp(arena + 4096U, "NVME_4K_NS5_SENTINEL", 20) != 0) {
        printf("[coexist_4k] FAIL LXL_HANDLE_NVME|0 4K res=%d\n", cqe.result);
        return 12;
    }

    /* 2d. Unaligned 512B LBA (sector=1) on 4K-sector NVMe -> MUST return -22 without stalling SQ! */
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME | 0U, 8192U, 4096U, 1ULL, 0xA004ULL);
    if (cqe.coroPtr != 0xA004ULL || cqe.result != -22) {
        printf("[coexist_4k] FAIL 4K unaligned sector=1 expected -22, got %d\n", cqe.result);
        return 13;
    }

    /* 2e. Aligned 8 KiB (sector=8) on 4K-sector NVMe -> MUST succeed! */
    memset(arena + 8192U, 0, 8192);
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME | 0U, 8192U, 8192U, 8ULL, 0xA005ULL);
    if (cqe.coroPtr != 0xA005ULL || cqe.result != 8192) {
        printf("[coexist_4k] FAIL 4K aligned 8K read res=%d\n", cqe.result);
        return 14;
    }
    for (size_t i = 0; i < 8192U; i++) {
        if (arena[8192U + i] != (uint8_t)((i * 29U + 7U) & 0xFFU)) {
            printf("[coexist_4k] FAIL 4K aligned 8K data mismatch at %zu\n", i);
            return 15;
        }
    }

    /* 2f. Post-error VirtIO-blk op confirms SQ was NEVER stalled */
    memset(arena, 0, 4096);
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, 0U, 0U, 4096U, 0ULL, 0xA006ULL);
    if (cqe.coroPtr != 0xA006ULL || cqe.result != 4096 ||
        memcmp(arena, "VIRTIO_COEXIST_SENTINEL", 23) != 0) {
        printf("[coexist_4k] FAIL post-error VirtIO-blk read res=%d\n", cqe.result);
        return 16;
    }
    printf("[coexist_4k] PASS virtio_nvme_coexist_and_4k_unaligned_reject\n");
    fflush(stdout);

    /* 3. Dynamic Ring-0 NVMe quiesce/unbind on SYS_LEXELL_VFIO_CLAIM */
    uint32_t nv1_bdf = 0;
    if (find_second_nvme_bdf(&nv1_bdf) != 0) {
        printf("[coexist_4k] FAIL could not find 2nd ring0 NVMe controller in /proc/pci\n");
        return 17;
    }
    int fd1 = open("/dev/nvme1n1", O_RDWR);
    if (fd1 < 0) {
        printf("[coexist_4k] FAIL open(/dev/nvme1n1) errno=%d\n", errno);
        return 18;
    }
    struct VfioDeviceInfo vinfo;
    memset(&vinfo, 0, sizeof(vinfo));
    long rc_busy = syscall(SYS_LEXELL_VFIO_CLAIM, (long)nv1_bdf, (long)&vinfo, 0L);
    if (rc_busy >= 0 || errno != EBUSY) {
        printf("[coexist_4k] FAIL VFIO_CLAIM while fd open got rc=%ld errno=%d (want EBUSY)\n", rc_busy, errno);
        return 19;
    }
    close(fd1);
    long vfh = syscall(SYS_LEXELL_VFIO_CLAIM, (long)nv1_bdf, (long)&vinfo, 0L);
    if (vfh < 0) {
        printf("[coexist_4k] FAIL dynamic VFIO_CLAIM after close got rc=%ld errno=%d\n", vfh, errno);
        return 20;
    }
    int fd1_after = open("/dev/nvme1n1", O_RDONLY);
    if (fd1_after >= 0 || errno != ENOENT) {
        printf("[coexist_4k] FAIL /dev/nvme1n1 still openable after VFIO unbind fd=%d errno=%d\n", fd1_after, errno);
        return 21;
    }
    if (syscall(SYS_LEXELL_VFIO_RELEASE, vfh, 0L) != 0) {
        printf("[coexist_4k] FAIL VFIO_RELEASE errno=%d\n", errno);
        return 22;
    }
    close(fd5);
    printf("[coexist_4k] PASS dynamic_ring0_nvme_vfio_unbind bdf=0x%06x\n", nv1_bdf);
    printf("NVME_COEXIST_4K_SPARSE_PASS\n");
    fflush(stdout);
    return 0;
}
"""

PROXY_LOCALQID0_TEST_C = r"""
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
#include <sys/syscall.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_KICK        1457L

#define LXL_OP_BLK_READ_4K   1U
#define LXL_HANDLE_NVME      0x80000000U
#define LXL_KICK_F_WAIT_ONE  1U
#define SQ_MASK              63U
#define CQ_MASK              255U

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
    uint32_t enclave;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct proxy_ctx {
    int fd1;
    int cpu_seen;
    int rc;
};

static struct CqEntry submit_and_wait(
    volatile struct RingCtrlPage *ctrl,
    struct SqEntry *sq,
    struct CqEntry *cq,
    uint32_t *sqt,
    uint32_t *cqh,
    uint32_t opcode,
    uint32_t handleIdx,
    uint32_t arenaOffset,
    uint32_t byteLen,
    uint64_t sectorOrArg,
    uint64_t tag
) {
    struct SqEntry *e = &sq[*sqt & SQ_MASK];
    memset(e, 0, sizeof(*e));
    e->opcode      = opcode;
    e->handleIdx   = handleIdx;
    e->arenaOffset = arenaOffset;
    e->byteLen     = byteLen;
    e->sectorOrArg = sectorOrArg;
    e->coroPtr     = tag;
    __atomic_store_n(&ctrl->sqTail, *sqt + 1U, __ATOMIC_RELEASE);
    (*sqt)++;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == *cqh) {
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
    }
    struct CqEntry cqe = cq[*cqh & CQ_MASK];
    (*cqh)++;
    __atomic_store_n(&ctrl->cqHead, *cqh, __ATOMIC_RELEASE);
    return cqe;
}

static void *ap_proxy_worker(void *arg) {
    struct proxy_ctx *ctx = (struct proxy_ctx *)arg;
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(1, &cs);
    (void)sched_setaffinity(0, sizeof(cs), &cs);
    ctx->cpu_seen = sched_getcpu();
    if (ctx->cpu_seen != 1) { ctx->rc = 1; return NULL; }

    /* 1. Proxied pwrite/pread + sequential write/read on /dev/nvme1n1 (localQid == 0 on AP Core 1!) */
    uint8_t *wb = (uint8_t *)mmap(NULL, 16384U, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *rb = (uint8_t *)mmap(NULL, 16384U, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (wb == MAP_FAILED || rb == MAP_FAILED) { ctx->rc = 2; return NULL; }
    for (size_t i = 0; i < 16384U; i++) wb[i] = (uint8_t)((i * 41U + 13U) & 0xFFU);
    if (pwrite(ctx->fd1, wb, 16384U, 8192) != 16384) { ctx->rc = 3; return NULL; }
    memset(rb, 0x55, 16384U);
    if (pread(ctx->fd1, rb, 16384U, 8192) != 16384 || memcmp(wb, rb, 16384U) != 0) {
        ctx->rc = 4; return NULL;
    }
    /* Sequential write/read via FD offset update in handleNvmeProxyAck */
    if (lseek(ctx->fd1, 65536, SEEK_SET) != 65536) { ctx->rc = 5; return NULL; }
    for (size_t i = 0; i < 8192U; i++) wb[i] = (uint8_t)((i * 17U + 0xA5U) & 0xFFU);
    if (write(ctx->fd1, wb, 8192U) != 8192) { ctx->rc = 6; return NULL; }
    if (lseek(ctx->fd1, 0, SEEK_CUR) != 65536 + 8192) { ctx->rc = 7; return NULL; }
    if (lseek(ctx->fd1, 65536, SEEK_SET) != 65536) { ctx->rc = 8; return NULL; }
    memset(rb, 0, 8192U);
    if (read(ctx->fd1, rb, 8192U) != 8192 || memcmp(wb, rb, 8192U) != 0) {
        ctx->rc = 9; return NULL;
    }
    munmap(wb, 16384U);
    munmap(rb, 16384U);
    printf("[proxy_q0 @ core 1] PASS ap_localqid0_nvme1n1_rw\n");
    fflush(stdout);

    /* 2. lexring on AP Core 1: ctrl 1 (localQid == 0) MUST return -5 (-EIO) without stalling SQ! */
    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) { ctx->rc = 10; return NULL; }
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)ring_va;
    struct SqEntry *sq = (struct SqEntry *)(uintptr_t)(ring_va + 0x1000L);
    struct CqEntry *cq = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000L);
    uint8_t *arena = (uint8_t *)(uintptr_t)(ring_va + 0x00200000L);
    uint32_t sqt = ctrl->sqTail, cqh = ctrl->cqHead;

    struct CqEntry cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                                         LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME | (1U << 8) | 0U,
                                         0U, 4096U, 0ULL, 0xC001ULL);
    if (cqe.coroPtr != 0xC001ULL || cqe.result != -5) {
        printf("[proxy_q0 @ core 1] FAIL lexring localQid==0 expected -5, got %d\n", cqe.result);
        ctx->rc = 11;
        return NULL;
    }

    /* Immediately read ctrl 0 (localQid == 2 on Core 1) to prove SQ was NOT stalled! */
    memset(arena, 0, 4096U);
    cqe = submit_and_wait(ctrl, sq, cq, &sqt, &cqh,
                          LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME | 0U,
                          0U, 4096U, 0ULL, 0xC002ULL);
    if (cqe.coroPtr != 0xC002ULL || cqe.result != 4096 ||
        memcmp(arena, "NVME0_NATIVE_Q2_SENTINEL", 24) != 0) {
        printf("[proxy_q0 @ core 1] FAIL lexring post-EIO ctrl0 read res=%d\n", cqe.result);
        ctx->rc = 12;
        return NULL;
    }
    printf("[proxy_q0 @ core 1] PASS lexring_localqid0_eio_no_stall\n");
    fflush(stdout);
    ctx->rc = 0;
    return NULL;
}

int main(void) {
    int fd1 = open("/dev/nvme1n1", O_RDWR);
    if (fd1 < 0) {
        printf("[proxy_q0] FAIL open(/dev/nvme1n1) errno=%d\n", errno);
        return 1;
    }
    struct proxy_ctx ctx = { .fd1 = fd1, .cpu_seen = -1, .rc = -1 };
    pthread_t thr;
    if (pthread_create(&thr, NULL, ap_proxy_worker, &ctx) != 0) {
        printf("[proxy_q0] FAIL pthread_create errno=%d\n", errno);
        return 2;
    }
    pthread_join(thr, NULL);
    close(fd1);
    if (ctx.rc != 0 || ctx.cpu_seen != 1) {
        printf("[proxy_q0] FAIL worker rc=%d cpu=%d\n", ctx.rc, ctx.cpu_seen);
        return 3;
    }
    printf("NVME_PROXY_LOCALQID0_PASS\n");
    fflush(stdout);
    return 0;
}
"""


def run_checked(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, check=False)
    if res.returncode != 0:
        raise RuntimeError(
            f"Command failed (rc={res.returncode}): {' '.join(cmd)}\n"
            f"--- stdout ---\n{res.stdout}\n--- stderr ---\n{res.stderr}"
        )
    return res


def build_limine_iso(iso_root: Path, iso_path: Path) -> None:
    limine_dir = iso_root / "boot" / "limine"
    efi_boot = iso_root / "EFI" / "BOOT"
    limine_dir.mkdir(parents=True, exist_ok=True)
    efi_boot.mkdir(parents=True, exist_ok=True)
    for fname in ("limine-bios.sys", "limine-bios-cd.bin", "limine-uefi-cd.bin"):
        shutil.copy2(LIMINE_DIR / fname, limine_dir / fname)
    shutil.copy2(LIMINE_DIR / "BOOTX64.EFI", efi_boot / "BOOTX64.EFI")
    run_checked([
        XORRISO, "-as", "mkisofs", "-R", "-r", "-J",
        "-b", "boot/limine/limine-bios-cd.bin",
        "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table", "-hfsplus",
        "-apm-block-size", "2048",
        "--efi-boot", "boot/limine/limine-uefi-cd.bin",
        "-efi-boot-part", "--efi-boot-image", "--protective-msdos-label",
        str(iso_root), "-o", str(iso_path),
    ])
    run_checked([LIMINE, "bios-install", str(iso_path)])


def pattern_bytes(size: int, seed: int) -> bytes:
    out = bytearray(size)
    mask = (1 << 64) - 1
    for pg in range(size // 4096):
        base = pg * 4096
        for j in range(512):
            v = ((seed << 32) ^ (pg << 16) ^ j) & mask
            v = (v * 6364136223846793005 + 1442695040888963407) & mask
            out[base + j * 8 : base + j * 8 + 8] = v.to_bytes(8, "little")
    return bytes(out)


def run_multi_nvme_qemu(
    iso_path: Path,
    img0: Path,
    img1n1: Path,
    img1n2: Path,
    timeout: int = 60,
) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        # Controller 0 on root port 1: mdts=7 (512 KiB max transfer), 1 namespace (8 MiB)
        "-device", "pcie-root-port,id=rp1,slot=1,chassis=1,bus=pcie.0,addr=0x10",
        "-device", "nvme,id=nvme0,serial=LEXNVME0,bus=rp1,mdts=7",
        "-drive", f"file={img0},if=none,id=d0n1,format=raw,discard=unmap",
        "-device", "nvme-ns,drive=d0n1,bus=nvme0,nsid=1",
        # Controller 1 on root port 2: mdts=9 (2 MiB max transfer), 2 namespaces (12 MiB + 6 MiB)
        "-device", "pcie-root-port,id=rp2,slot=2,chassis=2,bus=pcie.0,addr=0x11",
        "-device", "nvme,id=nvme1,serial=LEXNVME1,bus=rp2,mdts=9",
        "-drive", f"file={img1n1},if=none,id=d1n1,format=raw,discard=unmap",
        "-device", "nvme-ns,drive=d1n1,bus=nvme1,nsid=1",
        "-drive", f"file={img1n2},if=none,id=d1n2,format=raw,discard=unmap",
        "-device", "nvme-ns,drive=d1n2,bus=nvme1,nsid=2",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, check=False)
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log


def run_coexist_4k_sparse_qemu(
    iso_path: Path,
    virtio_img: Path,
    nvme0_ns5_img: Path,
    nvme1_img: Path,
    timeout: int = 60,
) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={virtio_img},if=none,id=vblk0,format=raw",
        "-device", "virtio-blk-pci,drive=vblk0,num-queues=2,vectors=3,disable-legacy=on",
        # Controller 0 on root port 1: sparse NSID=5 ONLY (no NSID=1) with 4K logical_block_size
        "-device", "pcie-root-port,id=rp1,slot=1,chassis=1,bus=pcie.0,addr=0x10",
        "-device", "nvme,id=nvme0,serial=LEX4KNS5,bus=rp1",
        "-drive", f"file={nvme0_ns5_img},if=none,id=d0n5,format=raw",
        "-device", "nvme-ns,drive=d0n5,bus=nvme0,nsid=5,logical_block_size=4096,physical_block_size=4096",
        # Controller 1 on root port 2: Ring-0 claimed at boot, dynamically unbound by LexVFIO
        "-device", "pcie-root-port,id=rp2,slot=2,chassis=2,bus=pcie.0,addr=0x11",
        "-device", "nvme,id=nvme1,serial=DYNSWAP1,bus=rp2",
        "-drive", f"file={nvme1_img},if=none,id=d1n1,format=raw",
        "-device", "nvme-ns,drive=d1n1,bus=nvme1,nsid=1",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, check=False)
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log


def run_proxy_localqid0_qemu(
    iso_path: Path,
    nvme0_img: Path,
    nvme1_img: Path,
    timeout: int = 60,
) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        # Controller 0: standard MSI-X dual-queue (localQid=2 on Core 1)
        "-device", "pcie-root-port,id=rp1,slot=1,chassis=1,bus=pcie.0,addr=0x10",
        "-device", "nvme,id=nvme0,serial=LEXQ2OK0,bus=rp1",
        "-drive", f"file={nvme0_img},if=none,id=d0n1,format=raw",
        "-device", "nvme-ns,drive=d0n1,bus=nvme0,nsid=1",
        # Controller 1: single polled queue (msix_qsize=1 -> hwQueues=1 -> localQid=0 on AP Core 1!)
        "-device", "pcie-root-port,id=rp2,slot=2,chassis=2,bus=pcie.0,addr=0x11",
        "-device", "nvme,id=nvme1,serial=LEXQ0PRX,bus=rp2,msix_qsize=1",
        "-drive", f"file={nvme1_img},if=none,id=d1n1,format=raw",
        "-device", "nvme-ns,drive=d1n1,bus=nvme1,nsid=1",
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, check=False)
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log


def parse_live_pages(log: str, label: str) -> int:
    m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not m:
        raise RuntimeError(f"{label}: missing telemetry line in log:\n{log}")
    return int(m.group(5))


def main() -> int:
    print("[NVMe Multi-Controller + Multi-Page PRP Gate] Building kernel & Ring-3 test...")
    kbuild = KERNEL_POC / "build"
    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    if not kernel_elf.exists():
        run_checked([str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--profile", "full"])

    with tempfile.TemporaryDirectory(prefix="lxl-nvme-multi-prp-") as tmp:
        tmpdir = Path(tmp)
        src_test = tmpdir / "multi_prp_test.c"
        src_base = tmpdir / "baseline.c"
        src_test.write_text(MULTI_PRP_TEST_C)
        src_base.write_text(BASELINE_C)

        def make_iso(name: str, src: Path, cmdline: str) -> Path:
            iso_root = tmpdir / f"iso_{name}"
            boot_dir = iso_root / "boot"
            boot_dir.mkdir(parents=True, exist_ok=True)
            shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
            elf_path = boot_dir / f"{cmdline}.elf"
            run_checked([MUSL_GCC, "-static", "-O2", "-pthread", str(src), "-o", str(elf_path)])
            (boot_dir / "limine.conf").write_text(
                "timeout: 0\n\n"
                "/LexellKernel\n"
                "    protocol: limine\n"
                "    kernel_path: boot():/boot/kernel.elf\n"
                f"    module_path: boot():/boot/{cmdline}.elf\n"
                f"    module_cmdline: {cmdline}\n"
            )
            iso_path = tmpdir / f"{name}.iso"
            build_limine_iso(iso_root, iso_path)
            return iso_path

        test_iso = make_iso("test", src_test, "multi_prp_test")
        base_iso = make_iso("base", src_base, "baseline")

        img0   = tmpdir / "nvme0n1.img"
        img1n1 = tmpdir / "nvme1n1.img"
        img1n2 = tmpdir / "nvme1n2.img"
        img0.write_bytes(b"\0" * (8 * 1024 * 1024))
        img1n1.write_bytes(b"\0" * (12 * 1024 * 1024))
        img1n2.write_bytes(b"\0" * (6 * 1024 * 1024))

        t0 = time.monotonic()
        rc1, log1 = run_multi_nvme_qemu(test_iso, img0, img1n1, img1n2)
        elapsed = time.monotonic() - t0
        if rc1 != 33:
            raise RuntimeError(f"Multi-NVMe PRP test QEMU exited rc={rc1} (expected 33)\n{log1}")

        for marker in (
            "[core 0] iommu: vt-d enabled",
            "[core 0] nvme-pci online (4k_blocks=2048,",
            "mdts_bytes=524288 ns=1",
            "[core 0] nvme-pci ctrl=1 online (4k_blocks=3072,",
            "mdts_bytes=2097152 ns=2",
            "[multi_prp] PASS phase1_discovery_and_meta",
            "[multi_prp] PASS phase1b_no_cross_device_aliasing",
            "[multi_prp] PASS nvme1n1_8k_prp12",
            "[multi_prp] PASS nvme1n1_64k_prplist",
            "[multi_prp] PASS nvme1n1_512k_prplist",
            "[multi_prp] PASS nvme1n1_2m_single_sqe",
            "[multi_prp] PASS nvme0n1_2m_mdts512k",
            "[multi_prp] PASS batch_2m_reversed_pages",
            "[multi_prp] PASS lexring_nvme1n2_64k_and_neg",
            "[multi_prp] PASS phase3_multicore_msix_flush_dsm",
            "NVME_MULTI_PRP_GATE_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log1:
                raise RuntimeError(f"Missing marker {marker!r} in log:\n{log1}")

        # Verify host-side backing files match independent device writes & discarded region
        if img0.read_bytes()[0:65536] != pattern_bytes(65536, 0x11110001):
            raise RuntimeError("Host nvme0n1.img [0..64K) mismatch!")
        if img1n1.read_bytes()[0:65536] != pattern_bytes(65536, 0x22220002):
            raise RuntimeError("Host nvme1n1.img [0..64K) mismatch!")
        if img1n2.read_bytes()[0:65536] != pattern_bytes(65536, 0x33330003):
            raise RuntimeError("Host nvme1n2.img [0..64K) mismatch!")
        # Verify 2 MiB single-SQE write on nvme1n1 [4 MiB..6 MiB)
        if img1n1.read_bytes()[4 * 1024 * 1024 : 6 * 1024 * 1024] != pattern_bytes(2 * 1024 * 1024, 0x4004):
            raise RuntimeError("Host nvme1n1.img [4M..6M) 2 MiB PRP write mismatch!")
        # Verify 2 MiB MDTS-split write on nvme0n1 [1 MiB..3 MiB)
        if img0.read_bytes()[1 * 1024 * 1024 : 3 * 1024 * 1024] != pattern_bytes(2 * 1024 * 1024, 0x5001):
            raise RuntimeError("Host nvme0n1.img [1M..3M) 2 MiB MDTS write mismatch!")
        # Verify lexring 64 KiB write on nvme1n2 [1 MiB..1 MiB+64K)
        if img1n2.read_bytes()[1 * 1024 * 1024 : 1 * 1024 * 1024 + 65536] != pattern_bytes(65536, 0xCAFE1234):
            raise RuntimeError("Host nvme1n2.img [1M..1M+64K) lexring 64K write mismatch!")
        # Verify BLKDISCARD zeroed [10 MiB..10 MiB+64K) on nvme1n1
        if any(b != 0 for b in img1n1.read_bytes()[10 * 1024 * 1024 : 10 * 1024 * 1024 + 65536]):
            raise RuntimeError("Host nvme1n1.img [10M..10M+64K) not zeroed after BLKDISCARD!")

        live_test = parse_live_pages(log1, "Multi-NVMe PRP test")

        # Baseline boot with identical QEMU hardware to verify 0 leaked PMM frames
        rc2, log2 = run_multi_nvme_qemu(base_iso, img0, img1n1, img1n2)
        if rc2 != 33 or "NVME_MULTI_PRP_BASELINE_PASS" not in log2:
            raise RuntimeError(f"Baseline boot failed rc={rc2}\n{log2}")
        live_base = parse_live_pages(log2, "Baseline boot")
        if live_test != live_base:
            raise RuntimeError(
                f"PMM frame leak detected: live_pages(test)={live_test} != live_pages(baseline)={live_base}\n"
                f"--- test log ---\n{log1}\n--- base log ---\n{log2}"
            )

        for ln in log1.splitlines():
            if ln.startswith("[multi_prp]") or ln.startswith("[core 0] nvme-pci"):
                print(f"  {ln}")
        print(
            f"PASS NVMe Multi-Controller + Multi-Page PRP Gate: "
            f"2 ctrls / 3 namespaces / 8K..2MiB PRPs + coalesced ioOps + multicore MSI-X + "
            f"fsync/BLKDISCARD + host disk verified + live_pages={live_test}=={live_base} (0 leaks), "
            f"elapsed={elapsed:.2f}s"
        )

        # Gate B: VirtIO+NVMe coexistence + sparse NSID=5 + 4K logical_block_size + dynamic VFIO unbind
        src_coexist = tmpdir / "coexist_4k_sparse.c"
        src_coexist.write_text(COEXIST_4K_SPARSE_TEST_C)
        coexist_iso = make_iso("coexist", src_coexist, "coexist_4k_sparse")

        virtio_img = tmpdir / "virtio_coexist.img"
        nvme0_ns5_img = tmpdir / "nvme0_ns5_4k.img"
        nvme1_dyn_img = tmpdir / "nvme1_dyn.img"
        virtio_img.write_bytes(b"VIRTIO_COEXIST_SENTINEL" + b"\0" * (4 * 1024 * 1024 - 23))
        nvme0_ns5_img.write_bytes(b"NVME_4K_NS5_SENTINEL" + b"\0" * (8 * 1024 * 1024 - 20))
        nvme1_dyn_img.write_bytes(b"\0" * (4 * 1024 * 1024))

        t1 = time.monotonic()
        rc3, log3 = run_coexist_4k_sparse_qemu(coexist_iso, virtio_img, nvme0_ns5_img, nvme1_dyn_img)
        el3 = time.monotonic() - t1
        if rc3 != 33:
            raise RuntimeError(f"Coexist/4K/Sparse gate QEMU exited rc={rc3} (expected 33)\n{log3}")
        for marker in (
            "[core 0] nvme-pci online (4k_blocks=2048, sector=4096,",
            "[coexist_4k] PASS sparse_nsid5_and_4k_sector_posix",
            "[coexist_4k] PASS virtio_nvme_coexist_and_4k_unaligned_reject",
            "[coexist_4k] PASS dynamic_ring0_nvme_vfio_unbind",
            "NVME_COEXIST_4K_SPARSE_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log3:
                raise RuntimeError(f"Missing marker {marker!r} in Coexist/4K/Sparse log:\n{log3}")
        for ln in log3.splitlines():
            if ln.startswith("[coexist_4k]") or ln.startswith("[core 0] nvme-pci"):
                print(f"  {ln}")
        print(f"PASS NVMe Coexistence + Sparse NSID=5 + 4K Sector + Dynamic VFIO Unbind Gate (elapsed={el3:.2f}s)")

        # Gate C: localQid == 0 multi-controller AP proxy routing + lexring -EIO without stall
        src_proxy = tmpdir / "proxy_localqid0.c"
        src_proxy.write_text(PROXY_LOCALQID0_TEST_C)
        proxy_iso = make_iso("proxy", src_proxy, "proxy_localqid0")

        p_nv0_img = tmpdir / "proxy_nv0.img"
        p_nv1_img = tmpdir / "proxy_nv1.img"
        p_nv0_img.write_bytes(b"NVME0_NATIVE_Q2_SENTINEL" + b"\0" * (4 * 1024 * 1024 - 24))
        p_nv1_img.write_bytes(b"\0" * (4 * 1024 * 1024))

        t2 = time.monotonic()
        rc4, log4 = run_proxy_localqid0_qemu(proxy_iso, p_nv0_img, p_nv1_img)
        el4 = time.monotonic() - t2
        if rc4 != 33:
            raise RuntimeError(f"Proxy localQid==0 gate QEMU exited rc={rc4} (expected 33)\n{log4}")
        for marker in (
            "[core 0] nvme-pci ctrl=1 online (4k_blocks=1024, sector=512, queues=1, msix=0)",
            "[proxy_q0 @ core 1] PASS ap_localqid0_nvme1n1_rw",
            "[proxy_q0 @ core 1] PASS lexring_localqid0_eio_no_stall",
            "NVME_PROXY_LOCALQID0_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log4:
                raise RuntimeError(f"Missing marker {marker!r} in Proxy localQid==0 log:\n{log4}")
        expected_p1 = bytes(((i * 41 + 13) & 0xFF) for i in range(16384))
        if p_nv1_img.read_bytes()[8192 : 8192 + 16384] != expected_p1:
            raise RuntimeError("Host proxy_nv1.img [8192..24576) mismatch after AP proxied pwrite!")
        expected_p2 = bytes(((i * 17 + 0xA5) & 0xFF) for i in range(8192))
        if p_nv1_img.read_bytes()[65536 : 65536 + 8192] != expected_p2:
            raise RuntimeError("Host proxy_nv1.img [65536..73728) mismatch after AP proxied write!")
        for ln in log4.splitlines():
            if ln.startswith("[proxy_q0") or ln.startswith("[core 0] nvme-pci"):
                print(f"  {ln}")
        print(f"PASS NVMe localQid==0 Multi-Controller AP Proxy + lexring -EIO No-Stall Gate (elapsed={el4:.2f}s)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
