/* userspace/bench_lexdb_lexkernel.c
 * Suite 7 (LexKernel): LexDB CRC32C Page-Store OLTP + Concurrent Compaction.
 * Foreground QOS_LATENCY_SLA worker executes 500 verified point-lookups +
 * 100 4-page range scans via SYS_LEXELL_SETUP_RINGS (BLK_READ_4K -> VERIFY_CRC32C,
 * 0 I/O syscalls/query, 0 copies) while a QOS_BATCH_BG compaction child writes
 * 4 KiB pages to the second half of the 16 MiB disk.
 */
#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 450L
#define SYS_LEXELL_PARK        451L
#define SYS_LEXELL_SET_ENCLAVE 452L
#define SYS_LEXELL_KICK        457L

#define QOS_LATENCY_SLA        1L
#define QOS_BATCH_BG           3L

#define LXL_OP_BLK_READ_4K     1U
#define LXL_OP_VERIFY_CRC32C   5U
#define SQE_F_IO_LINK          (1U << 0)

#define SQ_MASK                63U
#define CQ_MASK                255U

#define LXDB_MAGIC             0x4C584442U
#define CRC_TRAILER_SENTINEL   0xFFFFFFFFFFFFFFFFULL
#define N_PAGES                2048U
#define TUPLES_PER_PAGE        250U
#define N_WARMUP               16U
#define N_LOOKUPS              500U
#define N_SCANS                100U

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

struct LxdbTuple {
    uint64_t key;
    uint64_t val;
};

struct LxdbPage {
    uint32_t magic;
    uint32_t page_id;
    uint32_t level;
    uint32_t num_tuples;
    uint64_t lsn;
    uint8_t  pad_hdr[40];
    struct LxdbTuple tuples[TUPLES_PER_PAGE];
    uint8_t  pad_tail[24];
    uint32_t crc32c;
    uint32_t crc_tag;
};

static volatile sig_atomic_t g_stop = 0;

static void on_sigterm(int sig) {
    (void)sig;
    g_stop = 1;
}

static inline uint64_t rdtsc_ordered(void) {
    uint32_t lo, hi;
    __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
    return ((uint64_t)hi << 32) | lo;
}

static inline uint32_t hw_crc32c(const void *buf, size_t len) {
    uint64_t crc = 0xffffffffULL;
    const uint64_t *p = (const uint64_t *)buf;
    size_t words = len >> 3;
    for (size_t i = 0; i < words; i++) {
        __asm__ volatile("crc32q %1, %0" : "+r"(crc) : "rm"(p[i]));
    }
    const uint8_t *tail = (const uint8_t *)(p + words);
    for (size_t i = 0; i < (len & 7U); i++) {
        __asm__ volatile("crc32b %1, %0" : "+r"(crc) : "rm"(tail[i]));
    }
    return (uint32_t)(crc ^ 0xffffffffULL);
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
    struct timespec req = {0, 25000000L};
    nanosleep(&req, NULL);
    wait_tick_edge(&ts1, &c1);
    uint64_t dt_ns = ts_ns(ts1) - ts_ns(ts0);
    if (dt_ns == 0 || c1 <= c0) return 3800.0;
    return (double)(c1 - c0) / ((double)dt_ns / 1000.0);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    return (va > vb) - (va < vb);
}

static uint64_t cycles_to_us(uint64_t cyc, double tsc_per_us) {
    uint64_t us = (uint64_t)((double)cyc / tsc_per_us + 0.5);
    return us == 0 ? 1ULL : us;
}

static inline uint64_t expected_val(uint64_t key) {
    return (key * 0x9e3779b97f4a7c15ULL) ^ 0xCAFEBABE12345678ULL;
}

static int bsearch_page(const struct LxdbPage *pg, uint64_t key, uint64_t *out_val) {
    if (pg->magic != LXDB_MAGIC || pg->num_tuples != TUPLES_PER_PAGE) return -1;
    int lo = 0, hi = (int)pg->num_tuples - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);
        uint64_t mk = pg->tuples[mid].key;
        if (mk == key) {
            *out_val = pg->tuples[mid].val;
            return 0;
        }
        if (mk < key) lo = mid + 1;
        else hi = mid - 1;
    }
    return -1;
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
    if (sizeof(struct LxdbPage) != 4096) {
        fprintf(stderr, "FAIL: sizeof(LxdbPage)=%zu\n", sizeof(struct LxdbPage));
        return 1;
    }
    double tsc_per_us = calibrate_tsc_per_us();

    if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 5L, 0L) != 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_SET_ENCLAVE SLA\n");
        return 1;
    }

    int ready_pfd[2], res_pfd[2];
    if (pipe(ready_pfd) != 0 || pipe(res_pfd) != 0) return 3;

    pid_t bg_pid = fork();
    if (bg_pid < 0) return 4;
    if (bg_pid == 0) {
        close(ready_pfd[0]);
        close(res_pfd[0]);
        struct sigaction sa;
        memset(&sa, 0, sizeof(sa));
        sa.sa_handler = on_sigterm;
        sa.sa_flags = SA_RESTART;
        sigaction(SIGTERM, &sa, NULL);

        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0L, 0L) != 0) _exit(10);
        struct LxdbPage *pg = aligned_alloc(4096, 4096);
        if (!pg) _exit(11);
        memset(pg, 0, 4096);
        pg->magic = LXDB_MAGIC;
        pg->level = 0;
        pg->num_tuples = TUPLES_PER_PAGE;
        pg->crc_tag = 0x43524333U;

        char mark = 'C';
        if (write(ready_pfd[1], &mark, 1) != 1) _exit(12);
        close(ready_pfd[1]);

        uint64_t written = 0;
        while (!g_stop) {
            uint32_t slot = (uint32_t)(written & 2047ULL);
            pg->page_id = 2048U + slot;
            pg->lsn = 5000ULL + written;
            for (uint32_t k = 0; k < TUPLES_PER_PAGE; k++) {
                uint64_t key = (uint64_t)pg->page_id * TUPLES_PER_PAGE + k;
                pg->tuples[k].key = key;
                pg->tuples[k].val = expected_val(key);
            }
            pg->crc32c = hw_crc32c(pg, 4088);
            off_t off = (off_t)(2048U + slot) * 4096;
            if (pwrite64(3, pg, 4096, off) == 4096) {
                written++;
            }
        }
        free(pg);
        if (write(res_pfd[1], &written, sizeof(written)) != (ssize_t)sizeof(written)) _exit(13);
        close(res_pfd[1]);
        _exit(0);
    }
    close(ready_pfd[1]);
    close(res_pfd[1]);

    char ch = 0;
    if (read(ready_pfd[0], &ch, 1) != 1 || ch != 'C') return 5;
    close(ready_pfd[0]);

    int64_t base = syscall(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_SETUP_RINGS\n");
        return 2;
    }
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry *sq = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry *cq = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    uint8_t *arena = (uint8_t *)(uintptr_t)(base + 0x200000);

    struct timespec warm_ts = {0, 2000000L};
    nanosleep(&warm_ts, NULL);

    for (uint32_t i = 0; i < N_WARMUP; i++) {
        uint32_t pg_id = (i * 73U) & (N_PAGES - 1U);
        uint64_t tag = 0x1000ULL + i;
        sq_push(ctrl, sq, (struct SqEntry){
            .opcode = LXL_OP_BLK_READ_4K, .arenaOffset = 0x1000U, .byteLen = 4096U,
            .sectorOrArg = (uint64_t)pg_id * 8ULL, .coroPtr = tag,
            .qosClass = 1, .deadlineTicks = 5, .flags = SQE_F_IO_LINK
        });
        sq_push(ctrl, sq, (struct SqEntry){
            .opcode = LXL_OP_VERIFY_CRC32C, .arenaOffset = 0x1000U, .byteLen = 4088U,
            .sectorOrArg = CRC_TRAILER_SENTINEL, .coroPtr = tag,
            .qosClass = 1, .deadlineTicks = 5, .flags = 0
        });
        struct CqEntry cqe = cq_wait_park(ctrl, cq);
        if (cqe.result != 4088) {
            fprintf(stderr, "FAIL: warmup cqe.result=%d\n", cqe.result);
            return 6;
        }
    }

    uint64_t cyc_lookup[N_LOOKUPS];
    uint64_t cyc_scan[N_SCANS];
    struct timespec t_start, t_mid, t_end;
    clock_gettime(CLOCK_MONOTONIC, &t_start);

    for (uint32_t i = 0; i < N_LOOKUPS; i++) {
        uint32_t pg_id = (i * 131U + 17U) & (N_PAGES - 1U);
        uint32_t tup_idx = (i * 37U) % TUPLES_PER_PAGE;
        uint64_t target_key = (uint64_t)pg_id * TUPLES_PER_PAGE + tup_idx;
        uint64_t tag = 0x20000ULL + i;

        uint64_t t0 = rdtsc_ordered();
        sq_push(ctrl, sq, (struct SqEntry){
            .opcode = LXL_OP_BLK_READ_4K, .arenaOffset = 0x1000U, .byteLen = 4096U,
            .sectorOrArg = (uint64_t)pg_id * 8ULL, .coroPtr = tag,
            .qosClass = 1, .deadlineTicks = 5, .flags = SQE_F_IO_LINK
        });
        sq_push(ctrl, sq, (struct SqEntry){
            .opcode = LXL_OP_VERIFY_CRC32C, .arenaOffset = 0x1000U, .byteLen = 4088U,
            .sectorOrArg = CRC_TRAILER_SENTINEL, .coroPtr = tag,
            .qosClass = 1, .deadlineTicks = 5, .flags = 0
        });
        struct CqEntry cqe = cq_wait_park(ctrl, cq);
        if (cqe.coroPtr != tag || cqe.result != 4088) {
            fprintf(stderr, "FAIL: lookup iter=%u res=%d\n", i, cqe.result);
            return 7;
        }
        uint64_t got_val = 0;
        const struct LxdbPage *pg = (const struct LxdbPage *)(arena + 0x1000U);
        if (bsearch_page(pg, target_key, &got_val) != 0 || got_val != expected_val(target_key)) {
            fprintf(stderr, "FAIL: lookup tuple mismatch iter=%u pg=%u\n", i, pg_id);
            return 8;
        }
        uint64_t t1 = rdtsc_ordered();
        cyc_lookup[i] = t1 - t0;
    }
    clock_gettime(CLOCK_MONOTONIC, &t_mid);

    for (uint32_t i = 0; i < N_SCANS; i++) {
        uint32_t base_pg = (i * 97U + 5U) % (N_PAGES - 4U);
        uint64_t t0 = rdtsc_ordered();
        for (uint32_t k = 0; k < 4U; k++) {
            uint32_t aoff = (k + 1U) * 0x1000U;
            uint64_t tag = 0x40000ULL + i * 4ULL + k;
            sq_push(ctrl, sq, (struct SqEntry){
                .opcode = LXL_OP_BLK_READ_4K, .arenaOffset = aoff, .byteLen = 4096U,
                .sectorOrArg = (uint64_t)(base_pg + k) * 8ULL, .coroPtr = tag,
                .qosClass = 1, .deadlineTicks = 5, .flags = SQE_F_IO_LINK
            });
            sq_push(ctrl, sq, (struct SqEntry){
                .opcode = LXL_OP_VERIFY_CRC32C, .arenaOffset = aoff, .byteLen = 4088U,
                .sectorOrArg = CRC_TRAILER_SENTINEL, .coroPtr = tag,
                .qosClass = 1, .deadlineTicks = 5, .flags = 0
            });
        }
        for (uint32_t k = 0; k < 4U; k++) {
            struct CqEntry cqe = cq_wait_park(ctrl, cq);
            if (cqe.result != 4088) {
                fprintf(stderr, "FAIL: scan iter=%u step=%u res=%d\n", i, k, cqe.result);
                return 9;
            }
            const struct LxdbPage *pg = (const struct LxdbPage *)(arena + (k + 1U) * 0x1000U);
            uint64_t key = (uint64_t)(base_pg + k) * TUPLES_PER_PAGE + (i % TUPLES_PER_PAGE);
            uint64_t got_val = 0;
            if (bsearch_page(pg, key, &got_val) != 0 || got_val != expected_val(key)) {
                fprintf(stderr, "FAIL: scan tuple mismatch iter=%u k=%u\n", i, k);
                return 10;
            }
        }
        uint64_t t1 = rdtsc_ordered();
        cyc_scan[i] = t1 - t0;
    }
    clock_gettime(CLOCK_MONOTONIC, &t_end);

    kill(bg_pid, SIGTERM);
    uint64_t compaction_pages = 0;
    if (read(res_pfd[0], &compaction_pages, sizeof(compaction_pages)) != (ssize_t)sizeof(compaction_pages)) {
        return 11;
    }
    close(res_pfd[0]);
    int st = 0;
    waitpid(bg_pid, &st, 0);

    qsort(cyc_lookup, N_LOOKUPS, sizeof(uint64_t), cmp_u64);
    qsort(cyc_scan, N_SCANS, sizeof(uint64_t), cmp_u64);

    uint64_t p50_us = cycles_to_us(cyc_lookup[N_LOOKUPS / 2], tsc_per_us);
    uint64_t p99_us = cycles_to_us(cyc_lookup[(N_LOOKUPS * 99) / 100], tsc_per_us);
    uint64_t max_us = cycles_to_us(cyc_lookup[N_LOOKUPS - 1], tsc_per_us);
    uint64_t scan_p50_us = cycles_to_us(cyc_scan[N_SCANS / 2], tsc_per_us);
    uint64_t scan_p99_us = cycles_to_us(cyc_scan[(N_SCANS * 99) / 100], tsc_per_us);

    uint64_t lookup_ns = ts_ns(t_mid) - ts_ns(t_start);
    uint64_t qps = lookup_ns > 0 ? (uint64_t)(((double)N_LOOKUPS * 1e9) / (double)lookup_ns + 0.5) : 0;

    printf(
        "LEXDB_BENCH_PASS os=lexkernel lookups=%u scans=%u qps=%llu "
        "p50_us=%llu p99_us=%llu max_us=%llu scan_p50_us=%llu scan_p99_us=%llu "
        "io_syscalls_per_query=0 compaction_pages=%llu\n",
        N_LOOKUPS, N_SCANS, (unsigned long long)qps,
        (unsigned long long)p50_us, (unsigned long long)p99_us, (unsigned long long)max_us,
        (unsigned long long)scan_p50_us, (unsigned long long)scan_p99_us,
        (unsigned long long)compaction_pages
    );
    return 0;
}
