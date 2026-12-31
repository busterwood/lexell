#!/usr/bin/env python3
"""Live 2-vCPU QEMU/KVM Gate for LexFS Extension A:
Ring-0 `lease_expiry_tsc` NVMe / VirtIO-Blk / LexRing DMA Fencing (`SYS_LEXELL_BLK_LEASE = 1486`).

Verifies on live QEMU q35 + intel-iommu + NVMe (/dev/nvme0n1) + VirtIO-Blk (/dev/vda) (-smp 2):
  1. Unarmed writes succeed; `ARM_RENEW` sets monotonic `lease_gen_64` and `expiry_tsc` with
     NVMe command-timeout guard band subtraction (`guardBandMs`), `BLK_LEASE_F_ABS_TSC` horizon cap,
     unknown-flag `-EINVAL`, and monotonic high-water `lease_gen` preservation across `DISARM`.
  2. Mid-stream primary stall past `expiry_tsc` fences ALL Ring-0 write paths (`pwrite`, `write`,
     `writev`, `SYS_LEXELL_BLK_BATCH`, `BLKDISCARD`, `lexring` NVMe & VirtIO) with `-ESTALE` (116),
     leaving 0 stale bytes on host flash images while reads still succeed.
  3. Fork inheritance, `REVOKE`, `DISARM`, `SANDBOX_NO_HW`, `SANDBOX_NO_RAW_DEV`, and non-root `-EPERM`.
  4. SMP AP-Core 1 pthread gate: AP-core `ARM_RENEW`/`REVOKE`/`DISARM` leader proxying, AP-core
     proxied `write`/`writev`/`BLKDISCARD` fencing (`-ESTALE`), and AP-core `fork()` lease inheritance.
  5. Exact PMM leak gate: `live_pages(test) == live_pages(baseline)` (0 leaked frames).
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

MUSL_GCC = os.environ.get("MUSL_GCC") or "musl-gcc"
QEMU = os.environ.get("QEMU") or "qemu-system-x86_64"
XORRISO = os.environ.get("XORRISO") or "xorriso"
LIMINE = os.environ.get("LIMINE") or "limine"
LIMINE_DIR = Path(os.environ.get("LIMINE_DIR") or "/usr/share/limine")

FENCING_TEST_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define BLKDISCARD 0x1277UL

#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_KICK        1457L
#define SYS_LEXELL_BLK_BATCH   1467L
#define SYS_LEXELL_SET_SANDBOX 1480L
#define SYS_LEXELL_BLK_LEASE   1486L

#define BLK_LEASE_OP_ARM_RENEW 0UL
#define BLK_LEASE_OP_REVOKE    1UL
#define BLK_LEASE_OP_QUERY     2UL
#define BLK_LEASE_OP_DISARM    3UL
#define BLK_LEASE_F_ABS_TSC    2UL
#define BLK_LEASE_F_STRICT_GEN 4UL

#define SANDBOX_NO_HW          1UL
#define SANDBOX_NO_RAW_DEV     8UL

#define LXL_OP_BLK_READ_4K     1U
#define LXL_OP_BLK_WRITE_4K    2U
#define LXL_HANDLE_NVME        0x80000000U
#define LXL_KICK_F_WAIT_ONE    1U
#define SQ_MASK                63U
#define CQ_MASK                255U

struct blk_batch_req {
    uint64_t byte_off;
    uint64_t buf_va;
    uint32_t is_write;
    uint32_t pad;
};

struct blk_lease_query {
    uint32_t armed;
    uint32_t fenced;
    uint64_t lease_gen;
    uint64_t expiry_tsc;
    uint64_t fenced_writes;
    uint64_t now_tsc;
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

static long raw_blk_lease(uint64_t op, uint64_t a2, uint64_t a3, uint64_t a4) {
    return syscall(SYS_LEXELL_BLK_LEASE, op, a2, a3, a4);
}

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static int lexring_submit_4k(
    volatile struct RingCtrlPage *ctrl,
    volatile struct SqEntry *sq,
    volatile struct CqEntry *cq,
    uint32_t opcode,
    uint32_t handle_idx,
    uint32_t arena_off,
    uint64_t lba_4k,
    uint64_t tag
) {
    uint32_t tail = ctrl->sqTail;
    volatile struct SqEntry *e = &sq[tail & SQ_MASK];
    e->opcode      = opcode;
    e->handleIdx   = handle_idx;
    e->arenaOffset = arena_off;
    e->byteLen     = 4096U;
    e->sectorOrArg = lba_4k * 8ULL; // 512-byte sector index
    e->coroPtr     = tag;
    e->enclave     = 0U;
    e->flags       = 0U;
    __sync_synchronize();
    ctrl->sqTail = tail + 1U;
    __sync_synchronize();
    for (int tries = 0; tries < 200; tries++) {
        uint32_t cq_head = ctrl->cqHead;
        uint32_t cq_tail = ctrl->cqTail;
        if (cq_head != cq_tail) {
            int32_t res = cq[cq_head & CQ_MASK].result;
            __sync_synchronize();
            ctrl->cqHead = cq_head + 1U;
            return res;
        }
        syscall(SYS_LEXELL_KICK, LXL_KICK_F_WAIT_ONE, 0, 0, 0);
    }
    return -ETIMEDOUT;
}

static void fail(const char *msg) {
    fprintf(stderr, "[lease_fence] FAIL: %s (errno=%d)\n", msg, errno);
    _exit(1);
}

int main(void) {
    int nv_fd = open("/dev/nvme0n1", O_RDWR);
    if (nv_fd < 0) fail("open /dev/nvme0n1");
    int vt_fd = open("/dev/vda", O_RDWR);
    if (vt_fd < 0) fail("open /dev/vda");

    static uint8_t pg_ok[4096] __attribute__((aligned(4096)));
    static uint8_t pg_bad[4096] __attribute__((aligned(4096)));
    static uint8_t pg_rd[4096] __attribute__((aligned(4096)));
    memset(pg_ok, 0xAA, sizeof(pg_ok));
    memset(pg_bad, 0xDE, sizeof(pg_bad));

    // Phase 1: Unarmed baseline & monotonic lease_gen_64 + guard band checks
    struct blk_lease_query q;
    memset(&q, 0, sizeof(q));
    if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&q, 0, 0) != 0) fail("initial query");
    if (q.armed != 0 || q.fenced != 0 || q.fenced_writes != 0) fail("expected unarmed initially");

    // Guard band >= duration must fail closed with -ESTALE
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 20, 1, (25ULL << 16)) != -1 || errno != ESTALE) {
        fail("guardBandMs >= durationMs must return -ESTALE");
    }
    // gen == 0 must fail with -EINVAL
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 200, 0, 0) != -1 || errno != EINVAL) {
        fail("leaseGen == 0 must return -EINVAL");
    }
    // Arm gen=1 for 250ms with 20ms guard band
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 1, (20ULL << 16)) != 0) fail("arm gen=1");
    if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&q, 0, 0) != 0) fail("query gen=1");
    if (q.armed != 1 || q.fenced != 0 || q.lease_gen != 1 || q.expiry_tsc <= q.now_tsc) {
        fail("unexpected query state after arm gen=1");
    }
    // Advance to gen=2
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 2, (20ULL << 16)) != 0) fail("arm gen=2");
    // Regressive gen=1 must return -ESTALE
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 1, 0) != -1 || errno != ESTALE) {
        fail("regressive gen=1 must return -ESTALE");
    }
    // Strict gen=2 must return -ESTALE
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 2, BLK_LEASE_F_STRICT_GEN) != -1 || errno != ESTALE) {
        fail("strict same-gen renewal must return -ESTALE");
    }
    // Non-strict heartbeat renewal gen=2 must succeed
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 2, 0) != 0) fail("heartbeat renew gen=2");
    // Disarm parent before spawning stall child test
    if (raw_blk_lease(BLK_LEASE_OP_DISARM, 1, 0, 0) != -1 || errno != ESTALE) {
        fail("disarm with wrong gen must return -ESTALE");
    }
    if (raw_blk_lease(BLK_LEASE_OP_DISARM, 2, 0, 0) != 0) fail("disarm gen=2");
    // Monotonic high-water leaseGen MUST persist across DISARM (regression to gen=1 rejected!)
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 1, 0) != -1 || errno != ESTALE) {
        fail("post-disarm regression to gen=1 must return -ESTALE");
    }
    // Unknown flag bits in a4 must fail with -EINVAL
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 3, 1UL) != -1 || errno != EINVAL) {
        fail("unknown low flag bit must return -EINVAL");
    }
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 250, 3, (1ULL << 32)) != -1 || errno != EINVAL) {
        fail("unknown high flag bit must return -EINVAL");
    }
    // ABS_TSC exceeding 1-hour horizon must fail with -EINVAL
    errno = 0;
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, UINT64_MAX, 3, BLK_LEASE_F_ABS_TSC) != -1 || errno != EINVAL) {
        fail("unbounded ABS_TSC must return -EINVAL");
    }
    printf("[lease_fence] PASS phase1_arm_monotonic_guardband\n");
    fflush(stdout);

    // Phase 2: Mid-stream primary stall past lease_expiry_tsc across ALL 8 Ring-0 write paths
    int pfd_ready[2], pfd_resume[2];
    if (pipe(pfd_ready) != 0 || pipe(pfd_resume) != 0) fail("pipe");

    pid_t child = fork();
    if (child < 0) fail("fork writer");
    if (child == 0) {
        close(pfd_ready[0]);
        close(pfd_resume[1]);
        // Attach LexRing in writer child
        long rbase = syscall(SYS_LEXELL_SETUP_RINGS, 0, 0, 0, 0);
        if (rbase < 0) fail("child setup_rings");
        uint64_t ring_base = (rbase == 0) ? 0x0000600000000000ULL : (uint64_t)rbase;
        volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)(ring_base + 0x0000);
        volatile struct SqEntry      *sq   = (volatile struct SqEntry      *)(uintptr_t)(ring_base + 0x1000);
        volatile struct CqEntry      *cq   = (volatile struct CqEntry      *)(uintptr_t)(ring_base + 0x2000);
        uint8_t *arena                     = (uint8_t                      *)(uintptr_t)(ring_base + 0x200000);

        // Arm gen=3 for 120 ms (guard band 20 ms -> effective 100 ms)
        if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 120, 3, (20ULL << 16)) != 0) fail("child arm gen=3");

        // Pre-expiry valid writes to LBA 0 on both NVMe and VirtIO-Blk MUST succeed
        if (pwrite(nv_fd, pg_ok, 4096, 0) != 4096) fail("child pre-expiry nvme pwrite");
        if (pwrite(vt_fd, pg_ok, 4096, 0) != 4096) fail("child pre-expiry virtio pwrite");

        // Signal parent that valid writes landed and lease is ticking; freeze until parent resumes us
        char ready = 'R';
        if (write(pfd_ready[1], &ready, 1) != 1) fail("child signal ready");
        close(pfd_ready[1]);

        char go = 0;
        if (read(pfd_resume[0], &go, 1) != 1 || go != 'G') fail("child wait resume");
        close(pfd_resume[0]);

        // Confirm kernel immediately reports fenced=1 right after unblocking
        struct blk_lease_query cq_state;
        if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&cq_state, 0, 0) != 0) fail("child query");
        if (!cq_state.fenced) fail("child did not observe fenced=1 after stall");

        // 1. pwrite NVMe -> -ESTALE
        errno = 0;
        if (pwrite(nv_fd, pg_bad, 4096, 4096) != -1 || errno != ESTALE) fail("post-expiry nvme pwrite not -ESTALE");
        // 2. pwrite VirtIO -> -ESTALE
        errno = 0;
        if (pwrite(vt_fd, pg_bad, 4096, 4096) != -1 || errno != ESTALE) fail("post-expiry virtio pwrite not -ESTALE");
        // 3. write NVMe -> -ESTALE
        if (lseek(nv_fd, 8192, SEEK_SET) != 8192) fail("lseek nvme");
        errno = 0;
        if (write(nv_fd, pg_bad, 4096) != -1 || errno != ESTALE) fail("post-expiry nvme write not -ESTALE");
        // 4. SYS_LEXELL_BLK_BATCH write NVMe -> -ESTALE
        struct blk_batch_req breq;
        breq.byte_off = 12288;
        breq.buf_va   = (uint64_t)(uintptr_t)pg_bad;
        breq.is_write = 1;
        breq.pad      = 0;
        errno = 0;
        if (syscall(SYS_LEXELL_BLK_BATCH, nv_fd, &breq, 1) != -1 || errno != ESTALE) {
            fail("post-expiry nvme blk_batch not -ESTALE");
        }
        // 5. SYS_LEXELL_BLK_BATCH write VirtIO -> -ESTALE
        errno = 0;
        if (syscall(SYS_LEXELL_BLK_BATCH, vt_fd, &breq, 1) != -1 || errno != ESTALE) {
            fail("post-expiry virtio blk_batch not -ESTALE");
        }
        // 6. BLKDISCARD on NVMe -> -ESTALE
        uint64_t drange[2] = { 0, 4096 };
        errno = 0;
        if (ioctl(nv_fd, BLKDISCARD, drange) != -1 || errno != ESTALE) {
            fail("post-expiry nvme BLKDISCARD not -ESTALE");
        }
        // 7. LexRing LXL_OP_BLK_WRITE_4K on NVMe -> CQ result == -ESTALE (-116)
        memset(arena, 0xDE, 4096);
        int lr_nv = lexring_submit_4k(ctrl, sq, cq, LXL_OP_BLK_WRITE_4K, LXL_HANDLE_NVME, 0, 4, 0x1001);
        if (lr_nv != -ESTALE) {
            fprintf(stderr, "[lease_fence] lexring nvme write returned %d (expected -116)\n", lr_nv);
            _exit(1);
        }
        // 8. LexRing LXL_OP_BLK_WRITE_4K on VirtIO -> CQ result == -ESTALE (-116)
        int lr_vt = lexring_submit_4k(ctrl, sq, cq, LXL_OP_BLK_WRITE_4K, 0, 0, 4, 0x1002);
        if (lr_vt != -ESTALE) {
            fprintf(stderr, "[lease_fence] lexring virtio write returned %d (expected -116)\n", lr_vt);
            _exit(1);
        }
        // 9. Read-only pread & lexring read MUST still succeed!
        memset(pg_rd, 0, sizeof(pg_rd));
        if (pread(nv_fd, pg_rd, 4096, 0) != 4096 || pg_rd[0] != 0xAA) fail("fenced nvme pread failed");
        memset(pg_rd, 0, sizeof(pg_rd));
        if (pread(vt_fd, pg_rd, 4096, 0) != 4096 || pg_rd[0] != 0xAA) fail("fenced virtio pread failed");
        memset(arena + 4096, 0, 4096);
        int lr_rd = lexring_submit_4k(ctrl, sq, cq, LXL_OP_BLK_READ_4K, LXL_HANDLE_NVME, 4096, 0, 0x1003);
        if (lr_rd < 0 || arena[4096] != 0xAA) fail("fenced lexring nvme read failed");

        // 10. QUERY must report armed=1, fenced=1, leaseGen=3, fencedWrites >= 8
        if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&cq_state, 0, 0) != 0) fail("child final query");
        if (cq_state.armed != 1 || cq_state.fenced != 1 || cq_state.lease_gen != 3 || cq_state.fenced_writes < 8) {
            fprintf(stderr, "[lease_fence] bad final query: armed=%u fenced=%u gen=%llu fw=%llu\n",
                    cq_state.armed, cq_state.fenced,
                    (unsigned long long)cq_state.lease_gen,
                    (unsigned long long)cq_state.fenced_writes);
            _exit(1);
        }
        printf("[lease_fence] PASS phase2_stall_all_8_paths_fenced fenced_writes=%llu\n",
               (unsigned long long)cq_state.fenced_writes);
        fflush(stdout);
        _exit(0);
    }

    close(pfd_ready[1]);
    close(pfd_resume[0]);
    char ch = 0;
    if (read(pfd_ready[0], &ch, 1) != 1 || ch != 'R') fail("parent read ready");
    close(pfd_ready[0]);

    // Hold writer stalled past expiry_tsc (260 ms > 100 ms effective lease), then resume
    sleep_ms(260);
    char go = 'G';
    if (write(pfd_resume[1], &go, 1) != 1) fail("parent write resume");
    close(pfd_resume[1]);

    int status = 0;
    if (waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fail("stalled writer child failed");
    }

    // Phase 3: Fork inheritance + explicit REVOKE + DISARM + SANDBOX_NO_HW enforcement
    if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 5000, 10, 0) != 0) fail("parent arm gen=10");
    if (raw_blk_lease(BLK_LEASE_OP_REVOKE, 0, 0, 0) != 0) fail("parent revoke");
    errno = 0;
    if (pwrite(nv_fd, pg_bad, 4096, 8192) != -1 || errno != ESTALE) fail("revoked pwrite not -ESTALE");

    // Forked child must inherit revoked/fenced lease from parent
    pid_t inh = fork();
    if (inh < 0) fail("fork inherit");
    if (inh == 0) {
        errno = 0;
        if (pwrite(nv_fd, pg_bad, 4096, 8192) != -1 || errno != ESTALE) fail("inherited fence bypassed");
        _exit(0);
    }
    if (waitpid(inh, &status, 0) != inh || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fail("inherited fence child failed");
    }

    // Disarm parent -> writes work again
    if (raw_blk_lease(BLK_LEASE_OP_DISARM, 10, 0, 0) != 0) fail("parent disarm gen=10");
    if (pwrite(nv_fd, pg_ok, 4096, 65536) != 4096) fail("post-disarm nvme pwrite failed");

    // Sandbox child: SANDBOX_NO_HW and SANDBOX_NO_RAW_DEV both block SYS_LEXELL_BLK_LEASE with -EPERM
    pid_t sb = fork();
    if (sb < 0) fail("fork sandbox");
    if (sb == 0) {
        if (syscall(SYS_LEXELL_SET_SANDBOX, SANDBOX_NO_HW) != 0) fail("set sandbox NO_HW");
        errno = 0;
        if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 100, 11, 0) != -1 || errno != EPERM) {
            fail("SANDBOX_NO_HW did not block SYS_LEXELL_BLK_LEASE");
        }
        _exit(0);
    }
    if (waitpid(sb, &status, 0) != sb || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fail("sandbox NO_HW child failed");
    }
    pid_t sb2 = fork();
    if (sb2 < 0) fail("fork sandbox2");
    if (sb2 == 0) {
        if (syscall(SYS_LEXELL_SET_SANDBOX, SANDBOX_NO_RAW_DEV) != 0) fail("set sandbox NO_RAW_DEV");
        errno = 0;
        if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 100, 11, 0) != -1 || errno != EPERM) {
            fail("SANDBOX_NO_RAW_DEV did not block SYS_LEXELL_BLK_LEASE");
        }
        _exit(0);
    }
    if (waitpid(sb2, &status, 0) != sb2 || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fail("sandbox NO_RAW_DEV child failed");
    }
    // Unprivileged child (uid=1000) must get -EPERM
    pid_t unp = fork();
    if (unp < 0) fail("fork unpriv");
    if (unp == 0) {
        if (setuid(1000) != 0) fail("setuid 1000");
        errno = 0;
        if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 100, 11, 0) != -1 || errno != EPERM) {
            fail("non-root caller was not blocked with -EPERM");
        }
        _exit(0);
    }
    if (waitpid(unp, &status, 0) != unp || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fail("unpriv child failed");
    }
    printf("[lease_fence] PASS phase3_revoke_fork_inherit_disarm_sandbox\n");

    // Phase 4: SMP AP-Core 1 pthread gate (C1, C2, C3, M1)
    // Spawns a worker thread on AP Core 1 sharing fdTableL0Phys with Core 0 leader!
    struct ap_ctx {
        int nv_fd;
        int vt_fd;
        uint8_t *pg_bad;
        int ran_cpu;
        pid_t ap_child;
        int ok;
    } ctx = { nv_fd, vt_fd, pg_bad, -1, -1, 0 };

    void *ap_worker(void *arg) {
        struct ap_ctx *c = (struct ap_ctx *)arg;
        c->ran_cpu = sched_getcpu();
        // C2: ARM_RENEW & REVOKE from AP Core 1 must proxy to leaderCore (Core 0)!
        if (raw_blk_lease(BLK_LEASE_OP_ARM_RENEW, 5000, 20, 0) != 0) { fprintf(stderr, "[ap] arm failed errno=%d\n", errno); return NULL; }
        struct blk_lease_query q_ap;
        memset(&q_ap, 0, sizeof(q_ap));
        if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&q_ap, 0, 0) != 0) { fprintf(stderr, "[ap] query failed errno=%d\n", errno); return NULL; }
        if (q_ap.armed != 1 || q_ap.lease_gen != 20) { fprintf(stderr, "[ap] bad query armed=%u gen=%llu\n", q_ap.armed, (unsigned long long)q_ap.lease_gen); return NULL; }

        if (raw_blk_lease(BLK_LEASE_OP_REVOKE, 0, 0, 0) != 0) { fprintf(stderr, "[ap] revoke failed errno=%d\n", errno); return NULL; }

        // C1: AP-core proxied write, writev, virtio write, and BLKDISCARD MUST ALL fail with -ESTALE!
        if (lseek(c->nv_fd, 16384, SEEK_SET) != 16384) { fprintf(stderr, "[ap] lseek nv failed errno=%d\n", errno); return NULL; }
        errno = 0;
        if (write(c->nv_fd, c->pg_bad, 4096) != -1 || errno != ESTALE) { fprintf(stderr, "[ap] nv write not ESTALE errno=%d\n", errno); return NULL; }

        struct iovec iov = { c->pg_bad, 4096 };
        errno = 0;
        if (writev(c->nv_fd, &iov, 1) != -1 || errno != ESTALE) { fprintf(stderr, "[ap] nv writev not ESTALE errno=%d\n", errno); return NULL; }

        if (lseek(c->vt_fd, 16384, SEEK_SET) != 16384) { fprintf(stderr, "[ap] lseek vt failed errno=%d\n", errno); return NULL; }
        errno = 0;
        if (write(c->vt_fd, c->pg_bad, 4096) != -1 || errno != ESTALE) { fprintf(stderr, "[ap] vt write not ESTALE errno=%d\n", errno); return NULL; }

        uint64_t drange[2] = { 0, 4096 };
        errno = 0;
        if (ioctl(c->nv_fd, BLKDISCARD, drange) != -1 || errno != ESTALE) { fprintf(stderr, "[ap] BLKDISCARD not ESTALE errno=%d\n", errno); return NULL; }

        // C3 + N-C1: fork() from AP-core non-leader thread MUST inherit the fenced lease, AND
        // both fresh-opened /dev/nvme0n1 pwrite AND direct-proxied write/writev on inherited
        // Core-0-owned nv_fd (oc=0 != lCore=1) MUST fail closed with -ESTALE!
        volatile int *ap_shm = (volatile int *)mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
        if (ap_shm == MAP_FAILED) { fprintf(stderr, "[ap] mmap failed\n"); return NULL; }
        *ap_shm = 0;
        pid_t ap_child = fork();
        if (ap_child < 0) { fprintf(stderr, "[ap] fork failed errno=%d\n", errno); munmap((void *)ap_shm, 4096); return NULL; }
        if (ap_child == 0) {
            int pass = 1;
            // N-C1: Direct-proxied write & writev on inherited Core-0 FD from Core-1 child!
            errno = 0;
            if (write(c->nv_fd, c->pg_bad, 4096) != -1 || errno != ESTALE) pass = 0;
            struct iovec ciov = { c->pg_bad, 4096 };
            errno = 0;
            if (writev(c->nv_fd, &ciov, 1) != -1 || errno != ESTALE) pass = 0;
            // C3: Fresh-opened /dev/nvme0n1 pwrite on child's own core
            int cfd = open("/dev/nvme0n1", O_RDWR);
            if (cfd >= 0) {
                errno = 0;
                ssize_t wr = pwrite(cfd, c->pg_bad, 4096, 20480);
                if (wr != -1 || errno != ESTALE) pass = 0;
                close(cfd);
            } else {
                pass = 0;
            }
            __sync_synchronize();
            *ap_shm = pass ? 1 : 2;
            _exit(pass ? 0 : 2);
        }
        for (int tries = 0; tries < 500 && *ap_shm == 0; tries++) {
            sleep_ms(2);
            __sync_synchronize();
        }
        int child_res = *ap_shm;
        munmap((void *)ap_shm, 4096);
        if (child_res != 1) {
            fprintf(stderr, "[ap] ap_child did not inherit fence (res=%d)\n", child_res);
            return NULL;
        }
        c->ap_child = ap_child;

        // C2: DISARM from AP Core 1 must clear Core 0's lease!
        if (raw_blk_lease(BLK_LEASE_OP_DISARM, 20, 0, 0) != 0) { fprintf(stderr, "[ap] disarm failed errno=%d\n", errno); return NULL; }
        c->ok = 1;
        return NULL;
    }

    pthread_t th;
    if (pthread_create(&th, NULL, ap_worker, &ctx) != 0) fail("pthread_create AP worker");
    if (pthread_join(th, NULL) != 0) fail("pthread_join AP worker");
    if (!ctx.ok) fail("AP worker fencing gate failed");
    if (ctx.ap_child > 0) {
        int st = 0;
        (void)waitpid(ctx.ap_child, &st, WNOHANG);
    }
    // Confirm Core 0 leader sees gen=20, armed=0 after AP-core ARM->REVOKE->DISARM
    memset(&q, 0, sizeof(q));
    if (raw_blk_lease(BLK_LEASE_OP_QUERY, (uint64_t)(uintptr_t)&q, 0, 0) != 0) fail("post-AP query");
    if (q.armed != 0 || q.lease_gen != 20) fail("Core 0 did not observe AP-proxied lease mutations");
    printf("[lease_fence] PASS phase4_ap_core_proxy_writev_discard_fork_inherit cpu=%d\n", ctx.ran_cpu);
    printf("LEXFS_EXT_A_FENCING_KVM_PASS\n");
    fflush(stdout);
    close(vt_fd);
    close(nv_fd);
    return 0;
}
"""

BASELINE_C = r"""
#include <stdio.h>
int main(void) {
    printf("LEXFS_EXT_A_FENCING_BASELINE_PASS\n");
    fflush(stdout);
    return 0;
}
"""


def run_checked(cmd: list[str], *, cwd: Path | None = None, timeout: int = 120) -> subprocess.CompletedProcess[str]:
    res = subprocess.run(
        cmd, cwd=cwd or KERNEL_POC, stdin=subprocess.DEVNULL,
        capture_output=True, text=True, timeout=timeout, check=False,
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
    subprocess.run([LIMINE, "bios-install", str(iso_out)], stdin=subprocess.DEVNULL, capture_output=True, check=False)


def parse_live_pages(log: str, label: str) -> int:
    m = re.search(
        r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
        log, re.MULTILINE,
    )
    if not m:
        raise RuntimeError(f"{label}: missing telemetry line\n{log}")
    return int(m.group(5))


def run_q35_nvme_virtio_qemu(iso_path: Path, nvme_img: Path, virtio_img: Path, timeout: int = 35) -> tuple[int, str]:
    cmd = [
        QEMU,
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "2",
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-cdrom", str(iso_path),
        "-drive", f"file={virtio_img},if=none,id=vt0,format=raw",
        "-device", "virtio-blk-pci,drive=vt0,disable-legacy=on",
        "-device", "pcie-root-port,id=rp1,slot=1,chassis=1",
        "-drive", f"file={nvme_img},if=none,id=nv0,format=raw",
        "-device", "nvme,serial=lexfence0,id=nvmec0,bus=rp1",
        "-device", "nvme-ns,drive=nv0,bus=nvmec0,nsid=1",
    ]
    res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=timeout, check=False)
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, log


def main() -> int:
    print("[LexFS Ext A Ring-0 DMA Fencing KVM Gate] Ensuring kernel.elf...")
    kernel_elf = KERNEL_POC / "build" / "iso_root" / "boot" / "kernel.elf"
    if not kernel_elf.exists():
        run_checked([str(KERNEL_POC / "scripts" / "build_and_run_qemu.sh"), "--link-only", "--profile", "full"])

    with tempfile.TemporaryDirectory(prefix="lxl-ext-a-fence-") as tmp:
        tmpdir = Path(tmp)

        def make_iso(name: str, src_code: str, cmdline: str) -> Path:
            src = tmpdir / f"{name}.c"
            src.write_text(src_code)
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

        test_iso = make_iso("fence_test", FENCING_TEST_C, "lease_fence")
        base_iso = make_iso("fence_base", BASELINE_C, "baseline")

        nvme_img = tmpdir / "nvme0n1.img"
        virtio_img = tmpdir / "virtio.img"
        nvme_img.write_bytes(b"\0" * (4 * 1024 * 1024))
        virtio_img.write_bytes(b"\0" * (4 * 1024 * 1024))

        t0 = time.monotonic()
        rc1, log1 = run_q35_nvme_virtio_qemu(test_iso, nvme_img, virtio_img)
        elapsed = time.monotonic() - t0
        if rc1 != 33:
            raise RuntimeError(f"Fencing KVM test exited rc={rc1} (expected 33)\n{log1}")

        for marker in (
            "[lease_fence] PASS phase1_arm_monotonic_guardband",
            "[lease_fence] PASS phase2_stall_all_8_paths_fenced",
            "[lease_fence] PASS phase3_revoke_fork_inherit_disarm_sandbox",
            "[lease_fence] PASS phase4_ap_core_proxy_writev_discard_fork_inherit",
            "LEXFS_EXT_A_FENCING_KVM_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log1:
                raise RuntimeError(f"Missing marker {marker!r}:\n{log1}")

        # Host-side flash verification: LBA 0 has valid 0xAA, LBAs 1..15 MUST be 100% untouched 0x00!
        nv_bytes = nvme_img.read_bytes()
        vt_bytes = virtio_img.read_bytes()
        if nv_bytes[0:4096] != b"\xAA" * 4096:
            raise RuntimeError("Host nvme0n1.img LBA 0 missing pre-expiry 0xAA sentinel!")
        if vt_bytes[0:4096] != b"\xAA" * 4096:
            raise RuntimeError("Host virtio.img LBA 0 missing pre-expiry 0xAA sentinel!")
        if any(b != 0 for b in nv_bytes[4096:65536]):
            raise RuntimeError("SPLIT-BRAIN VIOLATION: stale bytes landed on nvme0n1.img [4K..64K) after lease expiry!")
        if any(b != 0 for b in vt_bytes[4096:65536]):
            raise RuntimeError("SPLIT-BRAIN VIOLATION: stale bytes landed on virtio.img [4K..64K) after lease expiry!")
        if nv_bytes[65536:69632] != b"\xAA" * 4096:
            raise RuntimeError("Host nvme0n1.img [64K..68K) missing post-disarm 0xAA write!")

        live_test = parse_live_pages(log1, "Fencing KVM test")

        # Baseline boot on identical QEMU hardware -> exact live_pages parity
        rc2, log2 = run_q35_nvme_virtio_qemu(base_iso, nvme_img, virtio_img)
        if rc2 != 33 or "LEXFS_EXT_A_FENCING_BASELINE_PASS" not in log2:
            raise RuntimeError(f"Baseline boot failed rc={rc2}\n{log2}")
        live_base = parse_live_pages(log2, "Baseline boot")
        if live_test != live_base:
            raise RuntimeError(
                f"PMM leak detected: live_pages(test)={live_test} != live_pages(baseline)={live_base}\n"
                f"--- test log ---\n{log1}\n--- base log ---\n{log2}"
            )

        for ln in log1.splitlines():
            if ln.startswith("[lease_fence]"):
                print(f"  {ln}")
        print(
            f"PASS LexFS Ext A Ring-0 DMA Fencing KVM Gate: "
            f"primary stall fenced all 8 NVMe/VirtIO/BLK_BATCH/BLKDISCARD/LexRing paths (-ESTALE), "
            f"0 stale bytes on flash, fork-inherit + revoke + disarm + sandbox verified, "
            f"live_pages={live_test}=={live_base} (0 leaks), elapsed={elapsed:.2f}s"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
