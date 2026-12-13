/* userspace/bench_grant_producer.c
 * Gate 30: Dedicated Per-Grant Microsecond Microbenchmark (Core 1 producer).
 * Measures calibrated RDTSC round-trip latency of LXL_OP_GRANT_PAGES
 * (GRANT_MODE_SHARE_RO 64 KiB x 100, GRANT_MODE_MOVE 32 KiB x 32) across Core 1 -> Core 0.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/bench_grant_producer.c -o build/bench_grant_producer.elf
 */
#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include <sched.h>

#define SYS_LEXELL_SETUP_RINGS 450L
#define SYS_LEXELL_PARK        451L

#define LXL_OP_GRANT_PAGES     6U
#define GRANT_MODE_SHARE_RO    0U
#define GRANT_MODE_MOVE        1U

#define SQ_MASK                63U
#define CQ_MASK                255U

#define N_WARMUP               4U
#define N_SHARE_RO             100U
#define N_MOVE                 32U

#define SHARE_RO_OFFSET        0x00000U
#define SHARE_RO_BYTES         65536U
#define MOVE_BASE_OFFSET       0x10000U
#define MOVE_BYTES             32768U
#define STATS_OFFSET           0x1F0000U
#define STATS_SEQ              9999U

struct RingCtrlPage {
    volatile uint32_t sqTail;
    volatile uint32_t needWakeup;
    volatile uint32_t defaultPipeHandle;
    uint8_t  pad0[52];

    volatile uint32_t sqHead;
    volatile uint32_t cqTail;
    uint8_t  pad1[56];

    volatile uint32_t cqHead;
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

struct GrantBenchStats {
    uint64_t magic;
    uint64_t share_ro_64k_p50_us;
    uint64_t share_ro_64k_p99_us;
    uint64_t share_ro_64k_min_us;
    uint64_t share_ro_64k_avg_ns;
    uint64_t move_32k_p50_us;
    uint64_t move_32k_p99_us;
    uint64_t move_32k_min_us;
    uint64_t move_32k_avg_ns;
    uint64_t tsc_per_us_x10;
    uint32_t n_share_ro;
    uint32_t n_move;
};

static inline uint64_t rdtsc_ordered(void) {
    uint32_t lo, hi;
    __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
    return ((uint64_t)hi << 32) | lo;
}

static uint64_t ts_ns(struct timespec ts) {
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void wait_tick_edge(struct timespec *out_ts, uint64_t *out_tsc) {
    struct timespec prev, cur;
    clock_gettime(CLOCK_MONOTONIC, &prev);
    do {
        clock_gettime(CLOCK_MONOTONIC, &cur);
    } while (cur.tv_sec == prev.tv_sec && cur.tv_nsec == prev.tv_nsec);
    *out_tsc = rdtsc_ordered();
    *out_ts = cur;
}

static double calibrate_tsc_per_us(void) {
    struct timespec ts0, ts1;
    uint64_t c0 = 0, c1 = 0;
    wait_tick_edge(&ts0, &c0);
    struct timespec req = {0, 25000000L}; /* 25 ms */
    nanosleep(&req, NULL);
    wait_tick_edge(&ts1, &c1);
    uint64_t dt_ns = ts_ns(ts1) - ts_ns(ts0);
    if (dt_ns == 0 || c1 <= c0) {
        return 2000.0;
    }
    return (double)(c1 - c0) / ((double)dt_ns / 1000.0);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

static uint64_t cycles_to_us(uint64_t cyc, double tsc_per_us) {
    uint64_t us = (uint64_t)((double)cyc / tsc_per_us + 0.5);
    return us == 0 ? 1ULL : us;
}

static uint64_t cycles_to_ns(uint64_t cyc, double tsc_per_us) {
    return (uint64_t)(((double)cyc * 1000.0) / tsc_per_us + 0.5);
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
        sched_yield();
    }
}

static struct CqEntry cq_wait_yield(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        sched_yield();
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

static uint64_t do_grant(
    struct RingCtrlPage *ctrl,
    struct SqEntry *sq,
    struct CqEntry *cq,
    uint32_t offset,
    uint32_t len,
    uint32_t mode,
    uint32_t seq
) {
    uint64_t tag = 0x500000ULL | (uint64_t)seq;
    struct SqEntry g = {
        .opcode      = LXL_OP_GRANT_PAGES,
        .handleIdx   = 0,
        .arenaOffset = offset,
        .byteLen     = len,
        .sectorOrArg = ((uint64_t)mode << 32) | (uint64_t)seq,
        .coroPtr     = tag,
        .qosClass    = 1,
        .flags       = 0
    };
    uint64_t t0 = rdtsc_ordered();
    sq_push(ctrl, sq, g);
    struct CqEntry cqe = cq_wait_yield(ctrl, cq);
    uint64_t t1 = rdtsc_ordered();
    if (cqe.coroPtr != tag || cqe.result != (int32_t)len) {
        _exit(10);
    }
    return t1 - t0;
}

int main(void) {
    double tsc_per_us = calibrate_tsc_per_us();

    int64_t base = syscall(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        return 1;
    }

    struct RingCtrlPage *ctrl  = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq    = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq    = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    volatile uint8_t    *arena = (volatile uint8_t *)(uintptr_t)(base + 0x200000);

    /* Pre-warm SHARE_RO (16 pages = 64 KiB) and MOVE (36 x 32 KiB) slots */
    for (uint32_t p = 0; p < 16U; p++) {
        arena[SHARE_RO_OFFSET + p * 4096U] = (uint8_t)(0xA0U + p);
    }
    arena[SHARE_RO_OFFSET + SHARE_RO_BYTES - 1U] = 0x5AU;

    uint32_t total_move = N_WARMUP + N_MOVE;
    for (uint32_t i = 0; i < total_move; i++) {
        uint32_t off = MOVE_BASE_OFFSET + i * MOVE_BYTES;
        for (uint32_t p = 0; p < 8U; p++) {
            arena[off + p * 4096U] = (uint8_t)(0x30U + ((i + p) & 0x3fU));
        }
        arena[off + MOVE_BYTES - 1U] = (uint8_t)(0xC0U ^ (i & 0x3fU));
    }

    uint32_t seq = 1U;

    /* Warmup SHARE_RO */
    for (uint32_t i = 0; i < N_WARMUP; i++) {
        (void)do_grant(ctrl, sq, cq, SHARE_RO_OFFSET, SHARE_RO_BYTES, GRANT_MODE_SHARE_RO, seq++);
    }

    /* Timed 100 iterations of 64 KiB SHARE_RO */
    uint64_t share_cyc[N_SHARE_RO];
    uint64_t share_sum = 0;
    for (uint32_t i = 0; i < N_SHARE_RO; i++) {
        uint64_t dt = do_grant(ctrl, sq, cq, SHARE_RO_OFFSET, SHARE_RO_BYTES, GRANT_MODE_SHARE_RO, seq++);
        share_cyc[i] = dt;
        share_sum += dt;
    }

    /* Warmup MOVE across first N_WARMUP slots */
    for (uint32_t i = 0; i < N_WARMUP; i++) {
        uint32_t off = MOVE_BASE_OFFSET + i * MOVE_BYTES;
        (void)do_grant(ctrl, sq, cq, off, MOVE_BYTES, GRANT_MODE_MOVE, seq++);
    }

    /* Timed 32 iterations of 32 KiB MOVE across distinct slots */
    uint64_t move_cyc[N_MOVE];
    uint64_t move_sum = 0;
    for (uint32_t i = 0; i < N_MOVE; i++) {
        uint32_t off = MOVE_BASE_OFFSET + (N_WARMUP + i) * MOVE_BYTES;
        uint64_t dt = do_grant(ctrl, sq, cq, off, MOVE_BYTES, GRANT_MODE_MOVE, seq++);
        move_cyc[i] = dt;
        move_sum += dt;
    }

    qsort(share_cyc, N_SHARE_RO, sizeof(uint64_t), cmp_u64);
    qsort(move_cyc, N_MOVE, sizeof(uint64_t), cmp_u64);

    struct GrantBenchStats *st = (struct GrantBenchStats *)(uintptr_t)(base + 0x200000 + STATS_OFFSET);
    st->magic               = 0x4742454E43483330ULL; /* "GBENCH30" */
    st->share_ro_64k_p50_us = cycles_to_us(share_cyc[N_SHARE_RO / 2U], tsc_per_us);
    st->share_ro_64k_p99_us = cycles_to_us(share_cyc[(N_SHARE_RO * 99U) / 100U], tsc_per_us);
    st->share_ro_64k_min_us = cycles_to_us(share_cyc[0], tsc_per_us);
    st->share_ro_64k_avg_ns = cycles_to_ns(share_sum / N_SHARE_RO, tsc_per_us);
    st->move_32k_p50_us     = cycles_to_us(move_cyc[N_MOVE / 2U], tsc_per_us);
    st->move_32k_p99_us     = cycles_to_us(move_cyc[(N_MOVE * 99U) / 100U], tsc_per_us);
    st->move_32k_min_us     = cycles_to_us(move_cyc[0], tsc_per_us);
    st->move_32k_avg_ns     = cycles_to_ns(move_sum / N_MOVE, tsc_per_us);
    st->tsc_per_us_x10      = (uint64_t)(tsc_per_us * 10.0 + 0.5);
    st->n_share_ro          = N_SHARE_RO;
    st->n_move              = N_MOVE;

    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    (void)do_grant(ctrl, sq, cq, STATS_OFFSET, 4096U, GRANT_MODE_MOVE, STATS_SEQ);

    return 0;
}
