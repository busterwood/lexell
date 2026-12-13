/* userspace/shadow_standby.c
 * Core 0 static musl Standby Replica for Phase B Milestone B4 (Gate 19A):
 * Receives 4 teed OP_SHADOW_CQE checkpoints from Core 1 Primary, catches
 * OP_SHADOW_PROMOTE on Primary crash, promotes to Primary, executes remaining
 * VirtIO-Blk transactions cleanly, and exits 0.
 */
#include <stdint.h>
#include <stdio.h>
#include <time.h>

#define SYS_LEXELL_SETUP_RINGS 450
#define SYS_LEXELL_SHADOW_RECV 455

#define LXL_OP_BLK_READ_4K     1
#define SHADOW_EVENT_CQE       1U
#define SHADOW_EVENT_PROMOTE   2U

#define SQ_MASK                63
#define CQ_MASK                255

struct ShadowEvent {
    uint32_t kind;
    uint32_t seq;
    int32_t  result;
    uint32_t trapCode;
    uint64_t coroPtr;
    uint64_t failTick;
};

_Static_assert(sizeof(struct ShadowEvent) == 32, "ShadowEvent sizeof mismatch");

struct RingCtrlPage {
    uint32_t sqTail;
    uint32_t needWakeup;
    uint32_t defaultPipeHandle;
    uint8_t  pad0[52];

    uint32_t sqHead;
    uint32_t cqTail;
    uint8_t  pad1[56];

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

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static inline int64_t raw_syscall2(uint64_t n, uint64_t a1, uint64_t a2) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1), "S"(a2) : "rcx", "r11", "memory");
    return ret;
}

static inline void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64U) {
            sq[tail & SQ_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1U, __ATOMIC_RELEASE);
            return;
        }
        __asm__ volatile("pause" ::: "memory");
    }
}

static struct CqEntry cq_wait_one(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        __asm__ volatile("pause" ::: "memory");
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    /* Pre-arm standby ring on Core 0 so failover promotion is instant */
    int64_t base = raw_syscall1(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_SETUP_RINGS returned %ld\n", (long)base);
        return 1;
    }
    struct RingCtrlPage *ctrl  = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq    = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq    = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    const uint8_t       *arena = (const uint8_t *)(uintptr_t)(base + 0x200000ULL);

    uint32_t mirrored = 0;
    uint32_t last_seq = 0;
    uint32_t trap_code = 0;
    uint64_t fail_tick = 0;
    uint64_t promo_tick = 0;

    for (;;) {
        struct ShadowEvent ev;
        int64_t rc = raw_syscall2(SYS_LEXELL_SHADOW_RECV, (uint64_t)(uintptr_t)&ev, 10000ULL);
        if (rc != 0) {
            fprintf(stderr, "FAIL: SYS_LEXELL_SHADOW_RECV returned %ld\n", (long)rc);
            return 2;
        }
        if (ev.kind == SHADOW_EVENT_CQE) {
            mirrored++;
            if (ev.seq != mirrored || ev.result != 4096 || ev.coroPtr != (0x5000ULL + mirrored)) {
                fprintf(stderr, "FAIL: bad CQE seq=%u (exp=%u) res=%d coro=0x%llx\n",
                        ev.seq, mirrored, ev.result, (unsigned long long)ev.coroPtr);
                return 3;
            }
            last_seq = ev.seq;
        } else if (ev.kind == SHADOW_EVENT_PROMOTE) {
            struct timespec ts;
            clock_gettime(CLOCK_MONOTONIC, &ts);
            promo_tick = (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
            trap_code = ev.trapCode;
            fail_tick = ev.failTick;
            if (ev.seq != 4U || mirrored != 4U) {
                fprintf(stderr, "FAIL: promote at seq=%u mirrored=%u (expected 4)\n", ev.seq, mirrored);
                return 4;
            }
            break;
        } else {
            fprintf(stderr, "FAIL: unexpected ShadowEvent kind=%u\n", ev.kind);
            return 5;
        }
    }

    int64_t delta_ms = (int64_t)promo_tick - (int64_t)fail_tick;
    if (delta_ms < 0) {
        delta_ms = 0;
    }
    if (delta_ms > 2) {
        fprintf(stderr, "FAIL: failover took %ld ms (expected <= 2 ms)\n", (long)delta_ms);
        return 6;
    }

    /* Promoted to Primary on Core 0: execute remaining transactions (blocks 4..7) */
    for (uint32_t i = 0; i < 4U; i++) {
        uint32_t blk = 4U + i;
        struct SqEntry rd = {
            .opcode      = LXL_OP_BLK_READ_4K,
            .handleIdx   = 0,
            .arenaOffset = i * 4096U,
            .byteLen     = 4096U,
            .sectorOrArg = (uint64_t)blk * 8ULL,
            .coroPtr     = 0x6001ULL + i,
            .qosClass    = 1,
            .flags       = 0
        };
        sq_push(ctrl, sq, rd);
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.coroPtr != (0x6001ULL + i) || cqe.result != 4096) {
            fprintf(stderr, "FAIL: post-failover CQE failed res=%d\n", cqe.result);
            return 7;
        }
        for (uint32_t k = 0; k < 4096U; k++) {
            uint8_t exp = (uint8_t)((blk * 37U + k * 13U + 7U) & 0xffU);
            if (arena[i * 4096U + k] != exp) {
                fprintf(stderr, "FAIL: post-failover block %u byte %u mismatch\n", blk, k);
                return 8;
            }
        }
    }

    printf("[shadow_standby @ core 0] PASS: mirrored=%u last_seq=%u trap=%u failover_ms=%ld resumed_tx=4\n",
           mirrored, last_seq, trap_code, (long)delta_ms);
    printf("SHADOW_PAIR_PASS\n");
    return 0;
}
