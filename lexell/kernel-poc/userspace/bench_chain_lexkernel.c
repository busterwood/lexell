/* userspace/bench_chain_lexkernel.c
 * Suite 3 (LexKernel): 100-request Verified Disk->CRC32C->TCP Server on Core 0.
 * Uses LXL_OP_NET_RECV + 3-SQE linked chain (BLK_READ_4K -> VERIFY_CRC32C -> NET_SEND)
 * with 0 read/pread/write/send/recv I/O syscalls per request.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/bench_chain_lexkernel.c -o build/bench_chain_lexkernel.elf
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 450L
#define SYS_LEXELL_PARK        451L
#define SYS_LEXELL_SET_ENCLAVE 452L
#define SYS_LEXELL_KICK        457L

#define LXL_OP_BLK_READ_4K     1U
#define LXL_OP_VERIFY_CRC32C   5U
#define LXL_OP_NET_RECV        7U
#define LXL_OP_NET_SEND        8U

#define SQE_F_IO_LINK          (1U << 0)
#define SQE_F_PASS_LEN         (1U << 1)

#define SQ_MASK                63U
#define CQ_MASK                255U

#define N_WARMUP               4U
#define N_REQS                 100U

struct RingCtrlPage {
    volatile uint32_t sqTail;
    volatile uint32_t needWakeup;
    volatile uint32_t defaultPipeHandle;
    uint8_t  pad0[52];

    volatile uint32_t sqHead;
    volatile uint32_t cqTail;
    volatile uint32_t kernelAwake;
    uint8_t  pad1[52];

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

static uint32_t expected_block_crc32c(uint32_t blk_idx) {
    uint32_t crc = 0xffffffffU;
    for (uint32_t i = 0; i < 4096U; i++) {
        uint8_t b = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
        crc ^= (uint32_t)b;
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

static inline void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64U) {
            sq[tail & SQ_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1U, __ATOMIC_RELEASE);
            if (__atomic_load_n(&ctrl->kernelAwake, __ATOMIC_ACQUIRE) == 0U) {
                syscall(SYS_LEXELL_KICK);
            }
            return;
        }
        __asm__ volatile("pause" ::: "memory");
    }
}

static struct CqEntry cq_wait_park(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        __atomic_store_n(&ctrl->needWakeup, 1U, __ATOMIC_RELEASE);
        if (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) != head) {
            __atomic_store_n(&ctrl->needWakeup, 0U, __ATOMIC_RELEASE);
            break;
        }
        syscall(SYS_LEXELL_PARK);
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    (void)syscall(SYS_LEXELL_SET_ENCLAVE, 1L, 0L, 0L);

    double tsc_per_us = calibrate_tsc_per_us();

    uint32_t crc_table[16];
    for (uint32_t b = 0; b < 16U; b++) {
        crc_table[b] = expected_block_crc32c(b);
    }

    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        fprintf(stderr, "FAIL: socket()\n");
        return 1;
    }
    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons(8082);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(s, 4) < 0) {
        fprintf(stderr, "FAIL: bind/listen\n");
        close(s);
        return 2;
    }

    printf("[chain_bench @ lexkernel] listening on 0.0.0.0:8082\n");

    struct sockaddr_in peer;
    socklen_t peer_len = sizeof(peer);
    int c = accept(s, (struct sockaddr *)&peer, &peer_len);
    if (c < 0) {
        fprintf(stderr, "FAIL: accept()\n");
        close(s);
        return 3;
    }

    int64_t base = syscall(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_SETUP_RINGS\n");
        close(c);
        close(s);
        return 4;
    }

    struct RingCtrlPage *ctrl  = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq    = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq    = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    uint8_t             *arena = (uint8_t *)(uintptr_t)(base + 0x200000);

    uint64_t cyc[N_REQS];
    uint64_t sum = 0;
    uint32_t total = N_WARMUP + N_REQS;

    for (uint32_t i = 0; i < total; i++) {
        uint32_t rx_got = 0;
        while (rx_got < 4U) {
            struct SqEntry rx_sqe = {
                .opcode      = LXL_OP_NET_RECV,
                .handleIdx   = (uint32_t)c,
                .arenaOffset = rx_got,
                .byteLen     = 4U - rx_got,
                .sectorOrArg = 0,
                .coroPtr     = 0x1000ULL + i,
                .qosClass    = 1,
                .flags       = 0
            };
            sq_push(ctrl, sq, rx_sqe);
            struct CqEntry rx_cqe = cq_wait_park(ctrl, cq);
            if (rx_cqe.result <= 0) {
                fprintf(stderr, "FAIL: LXL_OP_NET_RECV iter=%u res=%d\n", i, rx_cqe.result);
                close(c);
                close(s);
                return 5;
            }
            rx_got += (uint32_t)rx_cqe.result;
        }

        uint32_t blk_idx = 0;
        memcpy(&blk_idx, arena, 4);
        blk_idx &= 15U;

        uint64_t tag = 0x20000ULL + i;
        struct SqEntry s0 = {
            .opcode      = LXL_OP_BLK_READ_4K,
            .handleIdx   = 0,
            .arenaOffset = 0x1000U,
            .byteLen     = 4096U,
            .sectorOrArg = (uint64_t)blk_idx * 8ULL,
            .coroPtr     = tag,
            .qosClass    = 1,
            .flags       = SQE_F_IO_LINK
        };
        struct SqEntry s1 = {
            .opcode      = LXL_OP_VERIFY_CRC32C,
            .handleIdx   = 0,
            .arenaOffset = 0x1000U,
            .byteLen     = 4096U,
            .sectorOrArg = (uint64_t)crc_table[blk_idx],
            .coroPtr     = tag,
            .qosClass    = 1,
            .flags       = SQE_F_IO_LINK
        };
        struct SqEntry s2 = {
            .opcode      = LXL_OP_NET_SEND,
            .handleIdx   = (uint32_t)c,
            .arenaOffset = 0x1000U,
            .byteLen     = 0,
            .sectorOrArg = 0,
            .coroPtr     = tag,
            .qosClass    = 1,
            .flags       = SQE_F_PASS_LEN
        };

        uint64_t t0 = rdtsc_ordered();
        sq_push(ctrl, sq, s0);
        sq_push(ctrl, sq, s1);
        sq_push(ctrl, sq, s2);
        struct CqEntry cqe = cq_wait_park(ctrl, cq);
        uint64_t t1 = rdtsc_ordered();

        if (cqe.coroPtr != tag || cqe.result != 4096) {
            fprintf(stderr, "FAIL: chain iter=%u res=%d\n", i, cqe.result);
            close(c);
            close(s);
            return 6;
        }

        if (i >= N_WARMUP) {
            uint64_t dt = t1 - t0;
            cyc[i - N_WARMUP] = dt;
            sum += dt;
        }
    }

    /* Wait for client to finish receiving all 4096 bytes and close socket */
    struct SqEntry eof_sqe = {
        .opcode      = LXL_OP_NET_RECV,
        .handleIdx   = (uint32_t)c,
        .arenaOffset = 0,
        .byteLen     = 4,
        .sectorOrArg = 0,
        .coroPtr     = 0x9999ULL,
        .qosClass    = 1,
        .flags       = 0
    };
    sq_push(ctrl, sq, eof_sqe);
    (void)cq_wait_park(ctrl, cq);

    close(c);
    close(s);

    qsort(cyc, N_REQS, sizeof(uint64_t), cmp_u64);
    uint64_t p50_us = cycles_to_us(cyc[N_REQS / 2U], tsc_per_us);
    uint64_t p99_us = cycles_to_us(cyc[(N_REQS * 99U) / 100U], tsc_per_us);
    uint64_t min_us = cycles_to_us(cyc[0], tsc_per_us);
    uint64_t avg_ns = cycles_to_ns(sum / N_REQS, tsc_per_us);

    printf("CHAIN_BENCH_PASS os=lexkernel reqs=%u p50_us=%llu p99_us=%llu min_us=%llu avg_ns=%llu "
           "io_syscalls_per_req=0 setup_syscalls=1 tsc_per_us=%.1f\n",
           N_REQS,
           (unsigned long long)p50_us,
           (unsigned long long)p99_us,
           (unsigned long long)min_us,
           (unsigned long long)avg_ns,
           tsc_per_us);
    return 0;
}
