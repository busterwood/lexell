#!/usr/bin/env python3
"""NVMe FLUSH/FUA/DSM, /dev/vdb flush, and Hard Power-Loss Durability Gate.

Verifies:
  1. Multi-queue MSI-X NVMe (`-machine q35 -smp 2`, `write-cache=on`, `discard=unmap`):
     - Identify Controller parses `vwc=1 dsm=1` and hands off to AP cores.
     - `fsync`, `fdatasync`, and `syncfs` on `/dev/nvme0n1` submit & complete real
       hardware `NVME_CMD_FLUSH` commands (`nvme_flushes` counter in `/proc/lexkernel`).
     - `BLKDISCARD` ioctl validates permissions/alignment/bounds (`EBADF`/`EINVAL`)
       and issues real `NVME_CMD_DSM` deallocate (`nvme_dsm` counter + zeroed blocks).
     - Secondary VirtIO-Blk `/dev/vdb` (`FD_BLKDEV_B`) `fsync`/`fdatasync`/`syncfs` work.
     - Worker thread on Core 1 executes NVMe flush & `BLKDISCARD` on Core 1's queue.
  2. Secondary-core NVMe proxy flush & discard (`-machine pc -smp 2`, single queue on
     Core 0, `localQid == 0` on Core 1):
     - Core 1 thread executes `fsync`/`fdatasync`/`syncfs` and `BLKDISCARD` on
       `/dev/nvme0n1`, exercising `RPC_NVME_PROXY` flush/DSM routing to Core 0 and
       polled-mode NVMe completion.
  3. Hard Power-Loss Durability on NVMe (`-machine q35 -smp 2`, `cache=writeback`,
     `write-cache=on`, no `/dev/vda` so `lexfsd` mounts `/dev/nvme0n1`):
     - 3 randomized mid-write `SIGKILL` rounds with JBD2 replay.
     - Preserves all committed records 1..60 byte-for-byte with CRC32 verification.
     - Confirms real `NVME_CMD_FLUSH` completions on `fsync(G.dev_fd)`.
     - Verifies 0 leaked physical frames (identical `live_pages` across clean exit)
       and host `e2fsck -fn` exits 0.
"""

from __future__ import annotations

import os
from pathlib import Path
import random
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


DIRECT_TEST_C = r"""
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
#include <sys/stat.h>
#include <unistd.h>

#define BLKGETSIZE64 0x80081272UL
#define BLKSSZGET    0x1268UL
#define BLKDISCARD   0x1277UL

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

struct worker_args {
    int nvfd;
    int vdbfd;
    int cpu_seen;
    int vdb_flushed;
    int rc;
};

static void *core1_worker(void *arg) {
    struct worker_args *wa = (struct worker_args *)arg;
    wa->cpu_seen = sched_getcpu();
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, 4096) != 0) {
        wa->rc = 101;
        return NULL;
    }
    memset(buf, 0x5A, 4096);
    if (pwrite(wa->nvfd, buf, 4096, 65536) != 4096) {
        printf("[nvme_direct] FAIL worker pwrite errno=%d\n", errno);
        free(buf);
        wa->rc = 102;
        return NULL;
    }
    if (fsync(wa->nvfd) != 0) {
        printf("[nvme_direct] FAIL worker fsync errno=%d\n", errno);
        free(buf);
        wa->rc = 103;
        return NULL;
    }
    if (fdatasync(wa->nvfd) != 0) {
        printf("[nvme_direct] FAIL worker fdatasync errno=%d\n", errno);
        free(buf);
        wa->rc = 104;
        return NULL;
    }
    if (syncfs(wa->nvfd) != 0) {
        printf("[nvme_direct] FAIL worker syncfs errno=%d\n", errno);
        free(buf);
        wa->rc = 105;
        return NULL;
    }
    uint64_t range[2] = { 65536ULL, 8192ULL };
    if (ioctl(wa->nvfd, BLKDISCARD, range) != 0) {
        printf("[nvme_direct] FAIL worker BLKDISCARD errno=%d\n", errno);
        free(buf);
        wa->rc = 106;
        return NULL;
    }
    if (wa->vdbfd >= 0) {
        if (fsync(wa->vdbfd) != 0 || fdatasync(wa->vdbfd) != 0 || syncfs(wa->vdbfd) != 0) {
            printf("[nvme_direct] FAIL worker /dev/vdb flush errno=%d\n", errno);
            free(buf);
            wa->rc = 107;
            return NULL;
        }
        wa->vdb_flushed = 1;
    }
    free(buf);
    wa->rc = 0;
    return NULL;
}

int main(void) {
    char lk[4096];
    uint64_t fl0 = 0, dsm0 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl0) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm0) != 0) {
        printf("[nvme_direct] FAIL read initial /proc/lexkernel\n");
        return 1;
    }

    int rofd = open("/dev/nvme0n1", O_RDONLY);
    if (rofd < 0) {
        printf("[nvme_direct] FAIL open RO /dev/nvme0n1 errno=%d\n", errno);
        return 2;
    }
    uint64_t ro_range[2] = { 4096ULL, 4096ULL };
    errno = 0;
    if (ioctl(rofd, BLKDISCARD, ro_range) != -1 || errno != EBADF) {
        printf("[nvme_direct] FAIL expected EBADF on RO BLKDISCARD, got errno=%d\n", errno);
        close(rofd);
        return 3;
    }
    close(rofd);

    int nvfd = open("/dev/nvme0n1", O_RDWR);
    if (nvfd < 0) {
        printf("[nvme_direct] FAIL open RW /dev/nvme0n1 errno=%d\n", errno);
        return 4;
    }

    uint64_t dev_bytes = 0;
    uint32_t sec_sz = 0;
    if (ioctl(nvfd, BLKGETSIZE64, &dev_bytes) != 0 || dev_bytes < 1024 * 1024 ||
        ioctl(nvfd, BLKSSZGET, &sec_sz) != 0 || (sec_sz != 512 && sec_sz != 4096)) {
        printf("[nvme_direct] FAIL size/ssz ioctl bytes=%llu ssz=%u\n",
               (unsigned long long)dev_bytes, sec_sz);
        close(nvfd);
        return 5;
    }

    /* Validation checks for BLKDISCARD */
    uint64_t bad_cases[4][2] = {
        { 123ULL, 4096ULL },
        { 4096ULL, 123ULL },
        { 4096ULL, 0ULL },
        { dev_bytes - 4096ULL, 8192ULL },
    };
    for (int i = 0; i < 4; i++) {
        errno = 0;
        if (ioctl(nvfd, BLKDISCARD, bad_cases[i]) != -1 || errno != EINVAL) {
            printf("[nvme_direct] FAIL bad BLKDISCARD case %d errno=%d\n", i, errno);
            close(nvfd);
            return 6;
        }
    }

    uint8_t *wbuf = NULL, *rbuf = NULL;
    if (posix_memalign((void **)&wbuf, 4096, 16384) != 0 ||
        posix_memalign((void **)&rbuf, 4096, 16384) != 0) {
        close(nvfd);
        return 7;
    }

    /* Core 0 write + fsync/fdatasync/syncfs */
    memset(wbuf, 0xA5, 16384);
    if (pwrite(nvfd, wbuf, 16384, 32768) != 16384) {
        printf("[nvme_direct] FAIL pwrite errno=%d\n", errno);
        return 8;
    }
    if (fsync(nvfd) != 0 || fdatasync(nvfd) != 0 || syncfs(nvfd) != 0) {
        printf("[nvme_direct] FAIL core0 flush syscalls errno=%d\n", errno);
        return 9;
    }

    uint64_t fl1 = 0, dsm1 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl1) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm1) != 0) {
        return 10;
    }
    if (fl1 < fl0 + 3) {
        printf("[nvme_direct] FAIL core0 nvme_flushes did not advance: before=%llu after=%llu\n",
               (unsigned long long)fl0, (unsigned long long)fl1);
        return 11;
    }

    /* Verify data present before BLKDISCARD */
    memset(rbuf, 0, 16384);
    if (pread(nvfd, rbuf, 16384, 32768) != 16384 || memcmp(rbuf, wbuf, 16384) != 0) {
        printf("[nvme_direct] FAIL readback before BLKDISCARD\n");
        return 12;
    }

    /* Issue real NVME_CMD_DSM deallocate via BLKDISCARD */
    uint64_t ok_range[2] = { 32768ULL, 16384ULL };
    if (ioctl(nvfd, BLKDISCARD, ok_range) != 0) {
        printf("[nvme_direct] FAIL BLKDISCARD errno=%d\n", errno);
        return 13;
    }

    uint64_t fl2 = 0, dsm2 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl2) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm2) != 0) {
        return 14;
    }
    if (dsm2 < dsm1 + 1) {
        printf("[nvme_direct] FAIL nvme_dsm did not advance: before=%llu after=%llu\n",
               (unsigned long long)dsm1, (unsigned long long)dsm2);
        return 15;
    }

    /* With QEMU discard=unmap on raw file, deallocated blocks read back as zeros */
    memset(rbuf, 0xFF, 16384);
    if (pread(nvfd, rbuf, 16384, 32768) != 16384) {
        printf("[nvme_direct] FAIL readback after BLKDISCARD\n");
        return 16;
    }
    int nonzero = 0;
    for (int i = 0; i < 16384; i++) {
        if (rbuf[i] != 0) { nonzero = 1; break; }
    }
    if (nonzero) {
        printf("[nvme_direct] FAIL expected zeroed blocks after discard=unmap\n");
        return 17;
    }

    /* Optional /dev/vdb (FD_BLKDEV_B) flush + BLKDISCARD -EOPNOTSUPP verification when attached */
    int vdb_ok = 0;
    uint64_t blkb0 = 0, blkb1 = 0, blkb2 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 || parse_u64(lk, "blk_b_flushes=", &blkb0) != 0) {
        printf("[nvme_direct] FAIL read blk_b_flushes from /proc/lexkernel\n");
        return 18;
    }
    int vdbfd = open("/dev/vdb", O_RDWR);
    if (vdbfd >= 0) {
        uint64_t vdb_disc[2] = { 4096ULL, 4096ULL };
        errno = 0;
        if (ioctl(vdbfd, BLKDISCARD, vdb_disc) != -1 || errno != EOPNOTSUPP) {
            printf("[nvme_direct] FAIL expected EOPNOTSUPP on /dev/vdb BLKDISCARD, got errno=%d\n", errno);
            close(vdbfd);
            return 18;
        }
        memset(wbuf, 0x3C, 4096);
        if (pwrite(vdbfd, wbuf, 4096, 4096) != 4096 ||
            fsync(vdbfd) != 0 || fdatasync(vdbfd) != 0 || syncfs(vdbfd) != 0) {
            printf("[nvme_direct] FAIL /dev/vdb flush errno=%d\n", errno);
            close(vdbfd);
            return 18;
        }
        if (read_proc_lexkernel(lk, sizeof(lk)) != 0 || parse_u64(lk, "blk_b_flushes=", &blkb1) != 0 ||
            blkb1 < blkb0 + 3) {
            printf("[nvme_direct] FAIL blk_b_flushes did not advance: before=%llu after=%llu\n",
                   (unsigned long long)blkb0, (unsigned long long)blkb1);
            close(vdbfd);
            return 18;
        }
        vdb_ok = 1;
    }
    int vdafd = open("/dev/vda", O_RDWR);
    if (vdafd >= 0) {
        uint64_t vda_disc[2] = { 4096ULL, 4096ULL };
        errno = 0;
        if (ioctl(vdafd, BLKDISCARD, vda_disc) != -1 || errno != EOPNOTSUPP) {
            printf("[nvme_direct] FAIL expected EOPNOTSUPP on /dev/vda BLKDISCARD, got errno=%d\n", errno);
            close(vdafd);
            if (vdbfd >= 0) close(vdbfd);
            return 18;
        }
        close(vdafd);
    }

    /* Secondary-core thread flush + BLKDISCARD + AP-core /dev/vdb flush */
    struct worker_args wa;
    memset(&wa, 0, sizeof(wa));
    wa.nvfd = nvfd;
    wa.vdbfd = vdbfd;
    wa.cpu_seen = -1;
    wa.vdb_flushed = 0;
    wa.rc = -1;
    pthread_t th;
    if (pthread_create(&th, NULL, core1_worker, &wa) != 0 ||
        pthread_join(th, NULL) != 0 || wa.rc != 0) {
        printf("[nvme_direct] FAIL worker thread rc=%d cpu=%d\n", wa.rc, wa.cpu_seen);
        if (vdbfd >= 0) close(vdbfd);
        return 19;
    }
    if (vdbfd >= 0) {
        close(vdbfd);
        if (!wa.vdb_flushed ||
            read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
            parse_u64(lk, "blk_b_flushes=", &blkb2) != 0 ||
            blkb2 < blkb1 + 3) {
            printf("[nvme_direct] FAIL AP-core blk_b_flushes did not advance: before=%llu after=%llu\n",
                   (unsigned long long)blkb1, (unsigned long long)blkb2);
            return 19;
        }
    }

    uint64_t fl3 = 0, dsm3 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl3) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm3) != 0) {
        return 20;
    }
    if (fl3 < fl2 + 3 || dsm3 < dsm2 + 1) {
        printf("[nvme_direct] FAIL worker counters fl=%llu->%llu dsm=%llu->%llu\n",
               (unsigned long long)fl2, (unsigned long long)fl3,
               (unsigned long long)dsm2, (unsigned long long)dsm3);
        return 21;
    }

    free(wbuf);
    free(rbuf);
    close(nvfd);
    printf("[nvme_direct] PASS flushes=%llu dsm=%llu blk_b_flushes=%llu worker_cpu=%d vdb_ok=%d\n",
           (unsigned long long)fl3, (unsigned long long)dsm3,
           (unsigned long long)blkb2, wa.cpu_seen, vdb_ok);
    fflush(stdout);
    return 0;
}
"""

CONCURRENT_SAT_TEST_C = r"""
/* Concurrent NVMe 32-slot async lexring saturation + proxied fsync/BLKDISCARD/pread/pwrite on localQid==0.
 * Verifies: 0 hung waiters, 0 CID collisions, 0 unintended LBA erasures (canary sectors intact).
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#define BLKDISCARD             0x1277UL
#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_KICK        1457L
#define LXL_OP_BLK_READ_4K     1U
#define LXL_KICK_F_WAIT_ONE    1U
#define SQ_MASK                63U
#define CQ_MASK                255U

#define CANARY_LO_BLK   16U
#define CANARY_LO_CNT   16U   /* blocks 16..31 */
#define DISCARD_BLK     64U
#define DISCARD_CNT     32U   /* blocks 64..95 */
#define CANARY_HI_BLK   128U
#define CANARY_HI_CNT   16U   /* blocks 128..143 */
#define SCRATCH_BLK     160U
#define SCRATCH_CNT     16U   /* blocks 160..175 */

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

static uint8_t canary_byte(uint32_t blk, uint32_t off) {
    return (uint8_t)(((blk * 131U) ^ (off * 17U) ^ 0x5AU) & 0xFFU);
}

static void fill_canary_block(uint8_t *buf, uint32_t blk) {
    for (uint32_t i = 0; i < 4096; i++) buf[i] = canary_byte(blk, i);
}

static int verify_canary_block(const uint8_t *buf, uint32_t blk) {
    for (uint32_t i = 0; i < 4096; i++) {
        if (buf[i] != canary_byte(blk, i)) return -1;
    }
    return 0;
}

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

struct sat_worker_args {
    int nvfd;
    int cpu_seen;
    int ops_done;
    int rc;
};

static atomic_int g_start = 0;

static void *proxy_flush_dsm_worker(void *arg) {
    struct sat_worker_args *wa = (struct sat_worker_args *)arg;
    wa->cpu_seen = sched_getcpu();
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, 4096) != 0) {
        wa->rc = 201;
        return NULL;
    }
    while (!atomic_load(&g_start)) sched_yield();
    for (int it = 0; it < 40; it++) {
        uint32_t blk = DISCARD_BLK + (uint32_t)(it % DISCARD_CNT);
        memset(buf, (int)(0xB0 + (it & 0x3F)), 4096);
        if (pwrite(wa->nvfd, buf, 4096, (off_t)blk * 4096) != 4096) {
            printf("[nvme_sat] FAIL dsm-worker pwrite it=%d errno=%d\n", it, errno);
            free(buf);
            wa->rc = 202;
            return NULL;
        }
        if (fsync(wa->nvfd) != 0) {
            printf("[nvme_sat] FAIL dsm-worker fsync it=%d errno=%d\n", it, errno);
            free(buf);
            wa->rc = 203;
            return NULL;
        }
        uint64_t range[2] = { (uint64_t)blk * 4096ULL, 4096ULL };
        if (ioctl(wa->nvfd, BLKDISCARD, range) != 0) {
            printf("[nvme_sat] FAIL dsm-worker BLKDISCARD it=%d errno=%d\n", it, errno);
            free(buf);
            wa->rc = 204;
            return NULL;
        }
        if ((it & 3) == 0 && fdatasync(wa->nvfd) != 0) {
            printf("[nvme_sat] FAIL dsm-worker fdatasync it=%d errno=%d\n", it, errno);
            free(buf);
            wa->rc = 205;
            return NULL;
        }
        wa->ops_done++;
    }
    free(buf);
    wa->rc = 0;
    return NULL;
}

static void *proxy_rw_worker(void *arg) {
    struct sat_worker_args *wa = (struct sat_worker_args *)arg;
    wa->cpu_seen = sched_getcpu();
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, 4096) != 0) {
        wa->rc = 301;
        return NULL;
    }
    while (!atomic_load(&g_start)) sched_yield();
    for (int it = 0; it < 48; it++) {
        uint32_t cblk = (it & 1) ? (CANARY_HI_BLK + (uint32_t)((it >> 1) % CANARY_HI_CNT))
                                 : (CANARY_LO_BLK + (uint32_t)((it >> 1) % CANARY_LO_CNT));
        if (pread(wa->nvfd, buf, 4096, (off_t)cblk * 4096) != 4096) {
            printf("[nvme_sat] FAIL rw-worker pread blk=%u errno=%d\n", cblk, errno);
            free(buf);
            wa->rc = 302;
            return NULL;
        }
        if (verify_canary_block(buf, cblk) != 0) {
            printf("[nvme_sat] FAIL rw-worker canary corrupted blk=%u\n", cblk);
            free(buf);
            wa->rc = 303;
            return NULL;
        }
        uint32_t sblk = SCRATCH_BLK + (uint32_t)(it % SCRATCH_CNT);
        memset(buf, (int)(0x40 + (it & 0x3F)), 4096);
        if (pwrite(wa->nvfd, buf, 4096, (off_t)sblk * 4096) != 4096) {
            printf("[nvme_sat] FAIL rw-worker pwrite blk=%u errno=%d\n", sblk, errno);
            free(buf);
            wa->rc = 304;
            return NULL;
        }
        wa->ops_done++;
    }
    free(buf);
    wa->rc = 0;
    return NULL;
}

int main(void) {
    char lk[4096];
    uint64_t fl0 = 0, dsm0 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl0) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm0) != 0) {
        printf("[nvme_sat] FAIL read initial /proc/lexkernel\n");
        return 1;
    }

    int nvfd = open("/dev/nvme0n1", O_RDWR);
    if (nvfd < 0) {
        printf("[nvme_sat] FAIL open /dev/nvme0n1 errno=%d\n", errno);
        return 2;
    }

    uint8_t *blkbuf = NULL;
    if (posix_memalign((void **)&blkbuf, 4096, 4096) != 0) return 3;

    /* Populate canary blocks before & after discard region */
    for (uint32_t i = 0; i < CANARY_LO_CNT; i++) {
        fill_canary_block(blkbuf, CANARY_LO_BLK + i);
        if (pwrite(nvfd, blkbuf, 4096, (off_t)(CANARY_LO_BLK + i) * 4096) != 4096) return 4;
    }
    for (uint32_t i = 0; i < CANARY_HI_CNT; i++) {
        fill_canary_block(blkbuf, CANARY_HI_BLK + i);
        if (pwrite(nvfd, blkbuf, 4096, (off_t)(CANARY_HI_BLK + i) * 4096) != 4096) return 5;
    }
    if (fsync(nvfd) != 0) return 6;

    /* Setup lexring on Core 0 to saturate all 32 async NVMe slots */
    uintptr_t ring_base = (uintptr_t)syscall(SYS_LEXELL_SETUP_RINGS, 0L);
    if ((long)ring_base < 0x1000L) {
        printf("[nvme_sat] FAIL SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return 7;
    }
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)ring_base;
    struct SqEntry *sq = (struct SqEntry *)(ring_base + 0x1000UL);
    struct CqEntry *cq = (struct CqEntry *)(ring_base + 0x2000UL);
    uint8_t *arena = (uint8_t *)(ring_base + 0x200000UL);

    struct sat_worker_args wa_dsm = { .nvfd = nvfd, .cpu_seen = -1, .ops_done = 0, .rc = -1 };
    struct sat_worker_args wa_rw  = { .nvfd = nvfd, .cpu_seen = -1, .ops_done = 0, .rc = -1 };
    pthread_t th_dsm, th_rw;
    if (pthread_create(&th_dsm, NULL, proxy_flush_dsm_worker, &wa_dsm) != 0 ||
        pthread_create(&th_rw, NULL, proxy_rw_worker, &wa_rw) != 0) {
        printf("[nvme_sat] FAIL pthread_create\n");
        return 8;
    }
    atomic_store(&g_start, 1);

    /* Core 0: 20 waves of 32 simultaneous lexring NVMe reads (640 total async ops),
     * interleaved with local pread, fsync, and BLKDISCARD while slots are in flight! */
    uint64_t next_tag = 0x10000ULL;
    uint32_t total_ring_ops = 0;
    for (int wave = 0; wave < 20; wave++) {
        uint64_t wave_tags[32];
        uint32_t wave_blks[32];
        uint32_t sq_t = ctrl->sqTail;
        for (int s = 0; s < 32; s++) {
            uint32_t cblk = (s < 16) ? (CANARY_LO_BLK + (uint32_t)s)
                                     : (CANARY_HI_BLK + (uint32_t)(s - 16));
            uint64_t tag = next_tag++;
            wave_tags[s] = tag;
            wave_blks[s] = cblk;
            struct SqEntry *e = &sq[sq_t & SQ_MASK];
            memset(e, 0, sizeof(*e));
            e->opcode = LXL_OP_BLK_READ_4K;
            e->handleIdx = 0;
            e->arenaOffset = (uint32_t)s * 4096U;
            e->byteLen = 4096U;
            e->sectorOrArg = (uint64_t)cblk * 8ULL;
            e->coroPtr = tag;
            e->qosClass = 1; /* QOS_LATENCY_SLA: fills all 32 slots! */
            sq_t++;
        }
        __atomic_store_n(&ctrl->sqTail, sq_t, __ATOMIC_RELEASE);
        /* Kick without waiting first so all 32 slots go in flight simultaneously */
        syscall(SYS_LEXELL_KICK, 0L, 0L);

        /* While slots are in flight on Core 0, interleave local pread/fsync/BLKDISCARD! */
        if ((wave & 3) == 0) {
            if (pread(nvfd, blkbuf, 4096, (off_t)CANARY_LO_BLK * 4096) != 4096 ||
                verify_canary_block(blkbuf, CANARY_LO_BLK) != 0) {
                printf("[nvme_sat] FAIL core0 interleaved pread wave=%d\n", wave);
                return 9;
            }
        } else if ((wave & 3) == 1) {
            if (fsync(nvfd) != 0) {
                printf("[nvme_sat] FAIL core0 interleaved fsync wave=%d errno=%d\n", wave, errno);
                return 10;
            }
        } else if ((wave & 3) == 2) {
            uint64_t range[2] = { (uint64_t)(DISCARD_BLK + (uint32_t)(wave % DISCARD_CNT)) * 4096ULL, 4096ULL };
            if (ioctl(nvfd, BLKDISCARD, range) != 0) {
                printf("[nvme_sat] FAIL core0 interleaved BLKDISCARD wave=%d errno=%d\n", wave, errno);
                return 11;
            }
        }

        /* Reap all 32 async lexring CQEs and verify 0 CID collisions / 0 missing tags / intact canary data */
        uint32_t seen_mask = 0;
        int got = 0;
        while (got < 32) {
            uint32_t cq_h = ctrl->cqHead;
            uint32_t cq_t = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
            if (cq_h == cq_t) {
                syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 1L);
                continue;
            }
            while (cq_h != cq_t && got < 32) {
                struct CqEntry ce = cq[cq_h & CQ_MASK];
                cq_h++;
                if (ce.result != 4096) {
                    printf("[nvme_sat] FAIL ring CQE err=%d wave=%d\n", ce.result, wave);
                    return 12;
                }
                int matched = -1;
                for (int s = 0; s < 32; s++) {
                    if (wave_tags[s] == ce.coroPtr) { matched = s; break; }
                }
                if (matched < 0 || (seen_mask & (1U << matched)) != 0) {
                    printf("[nvme_sat] FAIL CID/tag collision tag=%llu wave=%d\n",
                           (unsigned long long)ce.coroPtr, wave);
                    return 13;
                }
                if (verify_canary_block(arena + (size_t)matched * 4096, wave_blks[matched]) != 0) {
                    printf("[nvme_sat] FAIL ring canary data mismatch blk=%u wave=%d\n", wave_blks[matched], wave);
                    return 14;
                }
                seen_mask |= (1U << matched);
                got++;
                total_ring_ops++;
            }
            __atomic_store_n(&ctrl->cqHead, cq_h, __ATOMIC_RELEASE);
        }
        if (seen_mask != 0xFFFFFFFFU) {
            printf("[nvme_sat] FAIL incomplete wave=%d mask=0x%x\n", wave, seen_mask);
            return 15;
        }
    }

    if (pthread_join(th_dsm, NULL) != 0 || pthread_join(th_rw, NULL) != 0) {
        printf("[nvme_sat] FAIL pthread_join\n");
        return 16;
    }
    if (wa_dsm.rc != 0 || wa_rw.rc != 0) {
        printf("[nvme_sat] FAIL worker rc dsm=%d rw=%d\n", wa_dsm.rc, wa_rw.rc);
        return 17;
    }

    /* Final full verification: every canary sector outside discard range is 100% intact! */
    for (uint32_t i = 0; i < CANARY_LO_CNT; i++) {
        if (pread(nvfd, blkbuf, 4096, (off_t)(CANARY_LO_BLK + i) * 4096) != 4096 ||
            verify_canary_block(blkbuf, CANARY_LO_BLK + i) != 0) {
            printf("[nvme_sat] FAIL final canary_lo corrupted blk=%u\n", CANARY_LO_BLK + i);
            return 18;
        }
    }
    for (uint32_t i = 0; i < CANARY_HI_CNT; i++) {
        if (pread(nvfd, blkbuf, 4096, (off_t)(CANARY_HI_BLK + i) * 4096) != 4096 ||
            verify_canary_block(blkbuf, CANARY_HI_BLK + i) != 0) {
            printf("[nvme_sat] FAIL final canary_hi corrupted blk=%u\n", CANARY_HI_BLK + i);
            return 19;
        }
    }

    uint64_t fl1 = 0, dsm1 = 0;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 ||
        parse_u64(lk, "nvme_flushes=", &fl1) != 0 ||
        parse_u64(lk, "nvme_dsm=", &dsm1) != 0) {
        return 20;
    }
    if (fl1 < fl0 + 50 || dsm1 < dsm0 + 45) {
        printf("[nvme_sat] FAIL counters fl=%llu->%llu dsm=%llu->%llu\n",
               (unsigned long long)fl0, (unsigned long long)fl1,
               (unsigned long long)dsm0, (unsigned long long)dsm1);
        return 21;
    }

    free(blkbuf);
    close(nvfd);
    printf("[nvme_sat] PASS ring_ops=%u dsm_ops=%d rw_ops=%d flushes=%llu dsm=%llu cpus=%d,%d\n",
           total_ring_ops, wa_dsm.ops_done, wa_rw.ops_done,
           (unsigned long long)fl1, (unsigned long long)dsm1,
           wa_dsm.cpu_seen, wa_rw.cpu_seen);
    fflush(stdout);
    return 0;
}
"""

VWC_OFF_TEST_C = r"""
/* Negative-path test: write-cache=off (vwc=0) returns fsync()==0 with nvme_flushes==0. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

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

struct vwc_worker_args {
    int nvfd;
    int rc;
};

static void *vwc_worker(void *arg) {
    struct vwc_worker_args *wa = (struct vwc_worker_args *)arg;
    if (fsync(wa->nvfd) != 0 || fdatasync(wa->nvfd) != 0 || syncfs(wa->nvfd) != 0) {
        wa->rc = 10;
        return NULL;
    }
    wa->rc = 0;
    return NULL;
}

int main(void) {
    int nvfd = open("/dev/nvme0n1", O_RDWR);
    if (nvfd < 0) {
        printf("[nvme_vwc0] FAIL open /dev/nvme0n1 errno=%d\n", errno);
        return 1;
    }
    uint8_t *buf = NULL;
    if (posix_memalign((void **)&buf, 4096, 4096) != 0) return 2;
    memset(buf, 0x77, 4096);
    if (pwrite(nvfd, buf, 4096, 4096) != 4096) return 3;
    if (fsync(nvfd) != 0 || fdatasync(nvfd) != 0 || syncfs(nvfd) != 0) {
        printf("[nvme_vwc0] FAIL core0 flush errno=%d\n", errno);
        return 4;
    }
    struct vwc_worker_args wa = { .nvfd = nvfd, .rc = -1 };
    pthread_t th;
    if (pthread_create(&th, NULL, vwc_worker, &wa) != 0 ||
        pthread_join(th, NULL) != 0 || wa.rc != 0) {
        printf("[nvme_vwc0] FAIL worker rc=%d\n", wa.rc);
        return 5;
    }
    char lk[4096];
    uint64_t fl = 999;
    if (read_proc_lexkernel(lk, sizeof(lk)) != 0 || parse_u64(lk, "nvme_flushes=", &fl) != 0) {
        printf("[nvme_vwc0] FAIL read /proc/lexkernel\n");
        return 6;
    }
    if (fl != 0) {
        printf("[nvme_vwc0] FAIL expected nvme_flushes==0 with write-cache=off, got %llu\n",
               (unsigned long long)fl);
        return 7;
    }
    free(buf);
    close(nvfd);
    printf("[nvme_vwc0] PASS nvme_flushes=%llu\n", (unsigned long long)fl);
    fflush(stdout);
    return 0;
}
"""

NVME_PWRLOSS_WRAPPER_C = r"""
/* Same durability protocol as power_loss_test.c, plus final /proc/lexkernel NVMe flush report. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define TOTAL_RECORDS 60
#define REC_MAGIC     0x5057524CU
#define MAX_PAYLOAD   24576

struct rec_hdr {
    uint32_t magic;
    uint32_t rec_id;
    uint32_t payload_len;
    uint32_t crc32;
};

static uint32_t g_crc_tab[256];
static uint8_t g_buf[MAX_PAYLOAD];
static uint8_t g_churn[8192];

static void crc32_init(void) {
    for (uint32_t i = 0; i < 256; i++) {
        uint32_t c = i;
        for (int b = 0; b < 8; b++) c = (c & 1U) ? (0xEDB88320U ^ (c >> 1)) : (c >> 1);
        g_crc_tab[i] = c;
    }
}

static uint32_t crc32_calc(const void *data, size_t len) {
    const uint8_t *p = (const uint8_t *)data;
    uint32_t c = 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) c = g_crc_tab[(c ^ p[i]) & 0xFFU] ^ (c >> 8);
    return c ^ 0xFFFFFFFFU;
}

static uint32_t record_payload_len(uint32_t id) {
    static const uint32_t sizes[4] = { 256U, 4096U, 12288U, 24576U };
    return sizes[id & 3U];
}

static void fill_pattern(uint8_t *buf, uint32_t len, uint32_t id) {
    uint32_t x = id * 2654435761U ^ 0xA5A55A5AU;
    for (uint32_t i = 0; i < len; i++) {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        buf[i] = (uint8_t)(x & 0xFFU);
    }
}

static int write_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = write(fd, p + done, len - done);
        if (n <= 0) { if (n < 0 && errno == EINTR) continue; return -1; }
        done += (size_t)n;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t n = read(fd, p + done, len - done);
        if (n <= 0) { if (n < 0 && errno == EINTR) continue; return -1; }
        done += (size_t)n;
    }
    return 0;
}

static int verify_one(uint32_t id, int *out_exists) {
    char path[64];
    snprintf(path, sizeof(path), "/mnt/rec_%04u.dat", id);
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        if (errno == ENOENT) { *out_exists = 0; return 0; }
        printf("[pwrloss] CORRUPT open %s errno=%d\n", path, errno);
        fflush(stdout);
        return -1;
    }
    *out_exists = 1;
    struct stat st;
    uint32_t want_len = record_payload_len(id);
    uint32_t want_total = (uint32_t)sizeof(struct rec_hdr) + want_len;
    if (fstat(fd, &st) != 0 || (uint32_t)st.st_size != want_total) {
        printf("[pwrloss] CORRUPT size %s got=%lld want=%u\n", path, (long long)st.st_size, want_total);
        fflush(stdout);
        close(fd);
        return -1;
    }
    struct rec_hdr hdr;
    if (read_all(fd, &hdr, sizeof(hdr)) != 0 ||
        hdr.magic != REC_MAGIC || hdr.rec_id != id || hdr.payload_len != want_len ||
        read_all(fd, g_buf, want_len) != 0) {
        printf("[pwrloss] CORRUPT hdr/payload %s\n", path);
        fflush(stdout);
        close(fd);
        return -1;
    }
    close(fd);
    if (crc32_calc(g_buf, want_len) != hdr.crc32) {
        printf("[pwrloss] CORRUPT crc %s\n", path);
        fflush(stdout);
        return -1;
    }
    uint32_t x = id * 2654435761U ^ 0xA5A55A5AU;
    for (uint32_t i = 0; i < want_len; i++) {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        if (g_buf[i] != (uint8_t)(x & 0xFFU)) {
            printf("[pwrloss] CORRUPT byte %s off=%u\n", path, i);
            fflush(stdout);
            return -1;
        }
    }
    return 0;
}

int main(void) {
    crc32_init();
    uint32_t max_ok = 0;
    int saw_missing = 0;
    for (uint32_t id = 1; id <= TOTAL_RECORDS; id++) {
        int exists = 0;
        if (verify_one(id, &exists) != 0) return 2;
        if (exists) {
            if (saw_missing) {
                printf("[pwrloss] GAP detected before rec_%04u.dat\n", id);
                fflush(stdout);
                return 3;
            }
            max_ok = id;
        } else {
            saw_missing = 1;
        }
        char tpath[64];
        snprintf(tpath, sizeof(tpath), "/mnt/tmp_%04u.dat", id);
        unlink(tpath);
    }
    printf("[pwrloss] VERIFIED_CONTIG=%u\n", max_ok);
    fflush(stdout);

    int dir_fd = open("/mnt", O_RDONLY | O_DIRECTORY);
    if (dir_fd < 0) dir_fd = open("/mnt", O_RDONLY);
    if (dir_fd < 0) {
        printf("[pwrloss] FAIL open /mnt errno=%d\n", errno);
        return 4;
    }

    for (uint32_t id = max_ok + 1; id <= TOTAL_RECORDS; id++) {
        int cfd = open("/mnt/scratch_churn.dat", O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (cfd >= 0) {
            memset(g_churn, (int)(id & 0xFFU), sizeof(g_churn));
            (void)write_all(cfd, g_churn, sizeof(g_churn));
            close(cfd);
        }
        uint32_t plen = record_payload_len(id);
        fill_pattern(g_buf, plen, id);
        struct rec_hdr hdr = { REC_MAGIC, id, plen, crc32_calc(g_buf, plen) };
        char tpath[64], rpath[64];
        snprintf(tpath, sizeof(tpath), "/mnt/tmp_%04u.dat", id);
        snprintf(rpath, sizeof(rpath), "/mnt/rec_%04u.dat", id);
        int fd = open(tpath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0 || write_all(fd, &hdr, sizeof(hdr)) != 0 ||
            write_all(fd, g_buf, plen) != 0 || fsync(fd) != 0) {
            printf("[pwrloss] FAIL write/fsync %s errno=%d\n", tpath, errno);
            if (fd >= 0) close(fd);
            close(dir_fd);
            return 5;
        }
        close(fd);
        if (rename(tpath, rpath) != 0 || fsync(dir_fd) != 0) {
            printf("[pwrloss] FAIL rename/fsync_dir %s errno=%d\n", rpath, errno);
            close(dir_fd);
            return 6;
        }
        printf("[pwrloss] COMMIT %u\n", id);
        fflush(stdout);
    }

    fsync(dir_fd);
    close(dir_fd);
    sync();

    char lk[4096];
    int lfd = open("/proc/lexkernel", O_RDONLY);
    if (lfd >= 0) {
        ssize_t n = read(lfd, lk, sizeof(lk) - 1);
        close(lfd);
        if (n > 0) {
            lk[n] = '\0';
            printf("[pwrloss] /proc/lexkernel: %s", lk);
            fflush(stdout);
        }
    }

    printf("[pwrloss] ALL_DONE %u\n", TOTAL_RECORDS);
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


def qemu_nvme_pwrloss_cmd(iso_path: Path, ext4_img: Path) -> list[str]:
    return [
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
        "-device", "nvme,drive=nv0,serial=LEXNVMEPWRLOSS,write-cache=on",
        "-cdrom", str(iso_path),
    ]


def run_until_commit_then_kill(iso_path: Path, ext4_img: Path, expect_min_k: int, target_k: int,
                               round_idx: int, timeout: int = 60) -> tuple[int, int, str]:
    t0 = time.monotonic()
    proc = subprocess.Popen(
        qemu_nvme_pwrloss_cmd(iso_path, ext4_img),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    )
    assert proc.stdout is not None
    lines: list[str] = []
    verified_k: int | None = None
    killed_at_k: int | None = None
    try:
        while True:
            if time.monotonic() - t0 > timeout:
                proc.kill()
                raise RuntimeError(f"Round {round_idx}: timeout waiting for COMMIT {target_k}\n" + "".join(lines))
            line = proc.stdout.readline()
            if not line:
                break
            clean = line.replace("\r", "")
            lines.append(clean)
            if "[pwrloss] CORRUPT" in clean or "[pwrloss] GAP" in clean or "[pwrloss] FAIL" in clean:
                proc.kill()
                raise RuntimeError(f"Round {round_idx}: durability failure:\n" + "".join(lines))
            m_ver = re.search(r"\[pwrloss\] VERIFIED_CONTIG=(\d+)", clean)
            if m_ver:
                verified_k = int(m_ver.group(1))
                if verified_k < expect_min_k:
                    proc.kill()
                    raise RuntimeError(
                        f"Round {round_idx}: lost committed records! verified={verified_k} < expected={expect_min_k}\n"
                        + "".join(lines)
                    )
            m_com = re.search(r"\[pwrloss\] COMMIT (\d+)", clean)
            if m_com:
                k = int(m_com.group(1))
                if k >= target_k:
                    killed_at_k = k
                    # Brief pause so lexfsd starts dirtying the next scratch/tmp transaction
                    # in the JBD2 journal before sudden power-off SIGKILL.
                    time.sleep(0.015)
                    proc.kill()
                    break
    finally:
        proc.wait(timeout=10)
    log = "".join(lines)
    if verified_k is None or killed_at_k is None:
        raise RuntimeError(
            f"Round {round_idx}: QEMU exited early (rc={proc.returncode}, verified={verified_k}, killed_at={killed_at_k})\n{log}"
        )
    return verified_k, killed_at_k, log


def parse_live_pages(log: str, label: str) -> int:
    tel_m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log,
        re.MULTILINE,
    )
    if not tel_m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    return int(tel_m.group(5))


def run_final_clean_boot(iso_path: Path, ext4_img: Path, expect_min_k: int,
                         min_flushes: int = 20, timeout: int = 90) -> tuple[int, int, int, str, float]:
    t0 = time.monotonic()
    res = subprocess.run(
        qemu_nvme_pwrloss_cmd(iso_path, ext4_img),
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    if "[pwrloss] CORRUPT" in log or "[pwrloss] GAP" in log or "[pwrloss] FAIL" in log:
        raise RuntimeError(f"Final boot: durability failure:\n{log}")
    m_ver = re.search(r"\[pwrloss\] VERIFIED_CONTIG=(\d+)", log)
    if not m_ver:
        raise RuntimeError(f"Final boot: missing VERIFIED_CONTIG (rc={res.returncode})\n{log}")
    verified_k = int(m_ver.group(1))
    if verified_k < expect_min_k:
        raise RuntimeError(f"Final boot: lost committed records! verified={verified_k} < expected={expect_min_k}\n{log}")
    if res.returncode != 33 or "[pwrloss] ALL_DONE 60" not in log or "[core 0] process exited cleanly with status 0" not in log:
        raise RuntimeError(f"Final boot: did not exit cleanly (rc={res.returncode})\n{log}")
    if "vwc=1 dsm=1" not in log:
        raise RuntimeError(f"Final boot: NVMe did not advertise vwc=1 dsm=1\n{log}")
    fl_m = re.search(r"nvme_flushes=(\d+)", log)
    if not fl_m or int(fl_m.group(1)) < min_flushes:
        raise RuntimeError(
            f"Final boot: expected nvme_flushes >= {min_flushes} from fsync(G.dev_fd), "
            f"got {fl_m.group(1) if fl_m else 'none'}\n{log}"
        )
    nvme_flushes = int(fl_m.group(1))
    live_pages = parse_live_pages(log, "Final boot")
    return verified_k, live_pages, nvme_flushes, log, elapsed


def main() -> int:
    rng = random.Random(20261230)
    k1 = rng.randint(5, 16)
    k2 = rng.randint(k1 + 5, k1 + 16)
    k3 = rng.randint(k2 + 5, k2 + 16)
    targets = [k1, k2, k3]

    with tempfile.TemporaryDirectory(prefix="lexell-nvme-durability-") as tmp:
        tmpdir = Path(tmp)
        kbuild = tmpdir / "kernel_build"
        print("[NVME-GATE] Building kernel.elf (--link-only)...")
        run_checked(
            [str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only"],
            env={"BUILD_DIR": str(kbuild), "LEXELLC": str(LXLC)},
        )
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"

        print("[NVME-GATE] Compiling test binaries...")
        direct_c = tmpdir / "nvme_direct.c"
        direct_c.write_text(DIRECT_TEST_C)
        direct_elf = tmpdir / "nvme_direct.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(direct_c), "-o", str(direct_elf),
        ])

        sat_c = tmpdir / "nvme_sat.c"
        sat_c.write_text(CONCURRENT_SAT_TEST_C)
        sat_elf = tmpdir / "nvme_sat.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(sat_c), "-o", str(sat_elf),
        ])

        vwc0_c = tmpdir / "nvme_vwc0.c"
        vwc0_c.write_text(VWC_OFF_TEST_C)
        vwc0_elf = tmpdir / "nvme_vwc0.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-pthread",
            str(vwc0_c), "-o", str(vwc0_elf),
        ])

        pwrloss_c = tmpdir / "nvme_pwrloss.c"
        pwrloss_c.write_text(NVME_PWRLOSS_WRAPPER_C)
        pwrloss_elf = tmpdir / "nvme_pwrloss.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(pwrloss_c), "-o", str(pwrloss_elf),
        ])

        lexfsd_elf = tmpdir / "lexfsd.elf"
        run_checked([
            MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(KERNEL_POC / "userspace" / "lexfsd.c"),
            "-o", str(lexfsd_elf),
        ])

        # --- Stage 1 & 2 ISO (direct NVMe flush + BLKDISCARD + /dev/vdb flush + proxy) ---
        iso_direct_root = tmpdir / "iso_direct"
        (iso_direct_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_direct_root / "boot" / "kernel.elf")
        shutil.copy2(direct_elf, iso_direct_root / "boot" / "nvme_direct.elf")
        (iso_direct_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/nvme_direct.elf\n"
            "    module_cmdline: nvme_direct\n"
        )
        iso_direct = tmpdir / "nvme_direct.iso"
        build_limine_iso(iso_direct_root, iso_direct)

        nvme_scratch = tmpdir / "nvme_scratch.img"
        nvme_scratch.write_bytes(b"\0" * (4 * 1024 * 1024))
        vda_scratch = tmpdir / "vda_scratch.img"
        vda_scratch.write_bytes(b"\0" * (1 * 1024 * 1024))
        vdb_scratch = tmpdir / "vdb_scratch.img"
        vdb_scratch.write_bytes(b"\0" * (1 * 1024 * 1024))

        # Stage 1: Multi-queue MSI-X q35 + write-cache=on + discard=unmap + /dev/vdb flush
        print("[NVME-GATE] Stage 1: Multi-queue MSI-X NVMe flush, BLKDISCARD (DSM), and /dev/vdb flush...")
        res1 = subprocess.run(
            [
                QEMU, "-machine", "q35", "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "256M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={vda_scratch},if=none,id=vd0,format=raw,cache=writeback",
                "-device", "virtio-blk-pci,drive=vd0,num-queues=2,vectors=3,disable-legacy=on",
                "-drive", f"file={vdb_scratch},if=none,id=vd1,format=raw,cache=writeback",
                "-device", "virtio-blk-pci,drive=vd1,disable-legacy=on",
                "-drive", f"file={nvme_scratch},if=none,id=nv0,format=raw,cache=writeback,discard=unmap",
                "-device", "nvme,drive=nv0,serial=LEXNVME1,write-cache=on",
                "-cdrom", str(iso_direct),
            ],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False,
        )
        log1 = res1.stdout.replace("\r", "")
        if res1.returncode != 33 or "[nvme_direct] PASS" not in log1 or "vdb_ok=1" not in log1 or "queues=2, msix=1) vwc=1 dsm=1" not in log1:
            raise RuntimeError(f"Stage 1 failed (rc={res1.returncode}):\n{log1}\n{res1.stderr}")
        m1 = re.search(r"\[nvme_direct\] PASS [^\n]+", log1)
        print(f"  Stage 1: {m1.group(0) if m1 else 'OK'}")

        # Stage 2: Secondary-core RPC_NVME_PROXY flush & BLKDISCARD (-machine pc -> single queue on Core 0, localQid=0 on Core 1)
        print("[NVME-GATE] Stage 2: Secondary-core RPC_NVME_PROXY NVMe flush & BLKDISCARD (polled single-queue)...")
        res2 = subprocess.run(
            [
                QEMU, "-machine", "pc", "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "256M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={nvme_scratch},if=none,id=nv0,format=raw,cache=writeback,discard=unmap",
                "-device", "nvme,drive=nv0,serial=LEXNVME2,write-cache=on",
                "-cdrom", str(iso_direct),
            ],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False,
        )
        log2 = res2.stdout.replace("\r", "")
        if res2.returncode != 33 or "[nvme_direct] PASS" not in log2 or "queues=1, msix=0) vwc=1 dsm=1" not in log2 or "worker_cpu=1" not in log2:
            raise RuntimeError(f"Stage 2 failed (rc={res2.returncode}):\n{log2}\n{res2.stderr}")
        m2 = re.search(r"\[nvme_direct\] PASS [^\n]+", log2)
        print(f"  Stage 2: {m2.group(0) if m2 else 'OK'}")

        # Stage 2b: Concurrent 32-slot lexring saturation + proxied fsync/BLKDISCARD/pread/pwrite on localQid==0
        iso_sat_root = tmpdir / "iso_sat"
        (iso_sat_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_sat_root / "boot" / "kernel.elf")
        shutil.copy2(sat_elf, iso_sat_root / "boot" / "nvme_sat.elf")
        (iso_sat_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/nvme_sat.elf\n"
            "    module_cmdline: nvme_sat\n"
        )
        iso_sat = tmpdir / "nvme_sat.iso"
        build_limine_iso(iso_sat_root, iso_sat)

        print("[NVME-GATE] Stage 2b: Concurrent 32-slot lexring saturation + proxied fsync/BLKDISCARD on localQid==0...")
        sat_cmd = [
            QEMU, "-machine", "pc", "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "256M",
            "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-drive", f"file={nvme_scratch},if=none,id=nv0,format=raw,cache=writeback,discard=unmap",
            "-device", "nvme,drive=nv0,serial=LEXNVMESAT,write-cache=on",
            "-cdrom", str(iso_sat),
        ]
        res2b = subprocess.run(sat_cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False)
        log2b = res2b.stdout.replace("\r", "")
        if res2b.returncode != 33 or "[nvme_sat] PASS" not in log2b or "queues=1, msix=0) vwc=1 dsm=1" not in log2b:
            raise RuntimeError(f"Stage 2b failed (rc={res2b.returncode}):\n{log2b}\n{res2b.stderr}")
        lp2b = parse_live_pages(log2b, "Stage 2b")
        res2b_repeat = subprocess.run(sat_cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False)
        log2b_repeat = res2b_repeat.stdout.replace("\r", "")
        if res2b_repeat.returncode != 33 or "[nvme_sat] PASS" not in log2b_repeat:
            raise RuntimeError(f"Stage 2b repeat failed (rc={res2b_repeat.returncode}):\n{log2b_repeat}")
        lp2b_repeat = parse_live_pages(log2b_repeat, "Stage 2b repeat")
        if lp2b != lp2b_repeat or lp2b > 24:
            raise RuntimeError(f"Stage 2b frame leak check failed: lp={lp2b}, repeat={lp2b_repeat}")
        m2b = re.search(r"\[nvme_sat\] PASS [^\n]+", log2b)
        print(f"  Stage 2b: {m2b.group(0) if m2b else 'OK'} live_pages={lp2b}=={lp2b_repeat}")

        # Stage 2c: Negative path — write-cache=off (vwc=0) -> fsync()==0 with nvme_flushes==0
        iso_vwc0_root = tmpdir / "iso_vwc0"
        (iso_vwc0_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_vwc0_root / "boot" / "kernel.elf")
        shutil.copy2(vwc0_elf, iso_vwc0_root / "boot" / "nvme_vwc0.elf")
        (iso_vwc0_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/nvme_vwc0.elf\n"
            "    module_cmdline: nvme_vwc0\n"
        )
        iso_vwc0 = tmpdir / "nvme_vwc0.iso"
        build_limine_iso(iso_vwc0_root, iso_vwc0)

        print("[NVME-GATE] Stage 2c: Negative path write-cache=off (vwc=0) -> fsync()==0, nvme_flushes==0...")
        res2c = subprocess.run(
            [
                QEMU, "-machine", "q35", "-enable-kvm", "-cpu", "host", "-smp", "2", "-m", "256M",
                "-serial", "stdio", "-no-reboot", "-display", "none", "-monitor", "none",
                "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
                "-drive", f"file={nvme_scratch},if=none,id=nv0,format=raw,cache=writeback,discard=unmap",
                "-device", "nvme,drive=nv0,serial=LEXNVMEVWC0,write-cache=off",
                "-cdrom", str(iso_vwc0),
            ],
            stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60, check=False,
        )
        log2c = res2c.stdout.replace("\r", "")
        if res2c.returncode != 33 or "[nvme_vwc0] PASS nvme_flushes=0" not in log2c or "vwc=0 " not in log2c:
            raise RuntimeError(f"Stage 2c failed (rc={res2c.returncode}):\n{log2c}\n{res2c.stderr}")
        print("  Stage 2c: [nvme_vwc0] PASS vwc=0 nvme_flushes=0")

        # --- Stage 3: NVMe Hard Power-Loss Durability (3 SIGKILL rounds + JBD2 replay + e2fsck -fn) ---
        iso_pwrloss_root = tmpdir / "iso_pwrloss"
        (iso_pwrloss_root / "boot").mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, iso_pwrloss_root / "boot" / "kernel.elf")
        shutil.copy2(lexfsd_elf, iso_pwrloss_root / "boot" / "lexfsd.elf")
        shutil.copy2(pwrloss_elf, iso_pwrloss_root / "boot" / "nvme_pwrloss.elf")
        (iso_pwrloss_root / "boot" / "limine.conf").write_text(
            "timeout: 0\n\n"
            "/LexellKernel\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/nvme_pwrloss.elf\n"
            "    module_cmdline: nvme_pwrloss\n"
        )
        iso_pwrloss = tmpdir / "nvme_pwrloss.iso"
        build_limine_iso(iso_pwrloss_root, iso_pwrloss)

        ext4_img = tmpdir / "nvme_pwrloss_ext4.img"
        ext4_img.write_bytes(b"\0" * (32 * 1024 * 1024))
        run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lexnvmepwr", str(ext4_img)])

        expect_min = 0
        replay_rounds = 0
        for ridx, target_k in enumerate(targets, start=1):
            print(f"[NVME-GATE] Stage 3 Round {ridx}/3: expect>={expect_min}, SIGKILL QEMU on COMMIT {target_k}...")
            verified_k, killed_at_k, log = run_until_commit_then_kill(
                iso_pwrloss, ext4_img, expect_min, target_k, ridx
            )
            replayed = re.findall(r"\[lexfsd\] jbd2: replayed [^\n]+", log)
            if replayed:
                replay_rounds += 1
            replay_note = f" ({replayed[0]})" if replayed else ""
            print(f"  Round {ridx}: VERIFIED_CONTIG={verified_k}, SIGKILL at COMMIT {killed_at_k}{replay_note}")
            expect_min = killed_at_k

        print(f"[NVME-GATE] Stage 3 Final clean boot: expect>={expect_min}, finish to 60...")
        final_ver, live_pages, nvme_flushes, final_log, elapsed = run_final_clean_boot(
            iso_pwrloss, ext4_img, expect_min
        )
        replayed = re.findall(r"\[lexfsd\] jbd2: replayed [^\n]+", final_log)
        if replayed:
            replay_rounds += 1
        replay_note = f" ({replayed[0]})" if replayed else ""
        print(f"  Final: VERIFIED_CONTIG={final_ver}, ALL_DONE=60, nvme_flushes={nvme_flushes}, live_pages={live_pages}{replay_note}")
        if replay_rounds < 1:
            raise RuntimeError(
                "Stage 3 failed: expected at least one crash round to trigger '[lexfsd] jbd2: replayed', got 0"
            )

        # Verify 0 leaked frames by running a second clean read-only verification boot (0 new writes)
        # and checking exact live_pages match!
        ver2, live_pages_baseline, _fl2, _log2, _el2 = run_final_clean_boot(
            iso_pwrloss, ext4_img, 60, min_flushes=0
        )
        if ver2 != 60 or live_pages != live_pages_baseline or live_pages != 24:
            raise RuntimeError(
                f"Frame leak check failed: final live_pages={live_pages}, baseline={live_pages_baseline} (expected 24), ver2={ver2}"
            )

        print("[NVME-GATE] Running e2fsck -fn after final clean shutdown...")
        run_checked(["e2fsck", "-fn", str(ext4_img)])

        print(
            f"PASS: NVMe flush/DSM/proxy & hard power-loss durability gate "
            f"(rounds={targets}, final_boot={elapsed:.2f}s, nvme_flushes={nvme_flushes}, "
            f"live_pages={live_pages}=={live_pages_baseline}, e2fsck=0)"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
