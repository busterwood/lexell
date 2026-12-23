/* userspace/phase19_wlm_bench.c
 * Phase 19 (Gate 24B): Live WLM P99 Latency Benchmark under 100% Batch Saturation.
 * Compile with:
 *   musl-gcc -static -O2 userspace/phase19_wlm_bench.c -o build/phase19_wlm_bench.elf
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

#define SYS_LEXELL_SET_ENCLAVE 1452
#define QOS_LATENCY_SLA        1
#define QOS_BATCH_BG           3
#define N_TX                   200

static volatile sig_atomic_t g_stop_batch = 0;

static void on_sigterm(int sig) {
    (void)sig;
    g_stop_batch = 1;
}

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
    double us = (double)dt_ns / 1000.0;
    return (double)(c1 - c0) / us;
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

static uint64_t run_sla_tx(uint8_t *buf, int iter) {
    uint64_t t0 = rdtsc_ordered();
    off_t off = (off_t)(iter & 15) * 4096;
    ssize_t n = pread64(3, buf, 4096, off);
    if (n != 4096) {
        fprintf(stderr, "FAIL: SLA pread64 returned %zd (errno=%d)\n", n, errno);
        exit(1);
    }
    volatile uint32_t csum = 0;
    for (int i = 0; i < 4096; i += 4) {
        csum += (uint32_t)buf[i];
    }
    (void)csum;
    uint64_t t1 = rdtsc_ordered();
    return t1 - t0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    double tsc_per_us = calibrate_tsc_per_us();

    if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 2, 0) != 0) {
        fprintf(stderr, "FAIL: parent SYS_LEXELL_SET_ENCLAVE failed (errno=%d)\n", errno);
        return 1;
    }

    uint8_t *buf = aligned_alloc(4096, 4096);
    if (!buf) {
        fprintf(stderr, "FAIL: aligned_alloc\n");
        return 1;
    }

    /* Warmup 4 reads */
    for (int i = 0; i < 4; i++) {
        (void)run_sla_tx(buf, i);
    }

    /* Phase 1: 200 unloaded SLA transactions */
    uint64_t unloaded_cyc[N_TX];
    struct timespec u_t0, u_t1;
    clock_gettime(CLOCK_MONOTONIC, &u_t0);
    for (int i = 0; i < N_TX; i++) {
        unloaded_cyc[i] = run_sla_tx(buf, i);
    }
    clock_gettime(CLOCK_MONOTONIC, &u_t1);
    qsort(unloaded_cyc, N_TX, sizeof(uint64_t), cmp_u64);

    uint64_t unloaded_p50_us = cycles_to_us(unloaded_cyc[N_TX / 2], tsc_per_us);
    uint64_t unloaded_p99_us = cycles_to_us(unloaded_cyc[(N_TX * 99) / 100], tsc_per_us);
    uint64_t unloaded_max_us = cycles_to_us(unloaded_cyc[N_TX - 1], tsc_per_us);

    /* Phase 2: 200 SLA transactions under 100% saturation by 2 QOS_BATCH_BG children */
    int ready_pfd[2];
    int res_pfd[2];
    if (pipe(ready_pfd) != 0 || pipe(res_pfd) != 0) {
        fprintf(stderr, "FAIL: pipe\n");
        free(buf);
        return 1;
    }

    pid_t batch_pids[2];
    for (int b = 0; b < 2; b++) {
        pid_t pid = fork();
        if (pid < 0) {
            fprintf(stderr, "FAIL: fork\n");
            free(buf);
            return 1;
        }
        if (pid == 0) {
            close(ready_pfd[0]);
            close(res_pfd[0]);

            struct sigaction sa;
            memset(&sa, 0, sizeof(sa));
            sa.sa_handler = on_sigterm;
            sa.sa_flags = SA_RESTART;
            sigaction(SIGTERM, &sa, NULL);

            if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0, 0) != 0) {
                _exit(10 + b);
            }

            uint8_t *bbuf = aligned_alloc(4096, 4096);
            if (!bbuf) {
                _exit(20 + b);
            }

            char mark = 'B';
            if (write(ready_pfd[1], &mark, 1) != 1) {
                free(bbuf);
                _exit(30 + b);
            }
            close(ready_pfd[1]);

            uint64_t ops = 0;
            volatile uint64_t acc = 0;
            while (!g_stop_batch) {
                ssize_t rn = pread64(3, bbuf, 4096, (off_t)(ops & 15) * 4096);
                if (rn == 4096) {
                    for (int k = 0; k < 25000; k++) {
                        acc += (uint64_t)k ^ bbuf[k & 4095];
                    }
                    ops++;
                }
            }
            (void)acc;
            free(bbuf);
            if (write(res_pfd[1], &ops, sizeof(ops)) != (ssize_t)sizeof(ops)) {
                _exit(40 + b);
            }
            close(res_pfd[1]);
            _exit(0);
        }
        batch_pids[b] = pid;
    }
    close(ready_pfd[1]);
    close(res_pfd[1]);

    for (int b = 0; b < 2; b++) {
        char ch = 0;
        if (read(ready_pfd[0], &ch, 1) != 1 || ch != 'B') {
            fprintf(stderr, "FAIL: ready read\n");
            free(buf);
            return 1;
        }
    }
    close(ready_pfd[0]);

    /* Let batch children enter saturation briefly */
    struct timespec warmup_ts = {0, 5000000L}; /* 5 ms */
    nanosleep(&warmup_ts, NULL);

    uint64_t loaded_cyc[N_TX];
    struct timespec l_t0, l_t1;
    clock_gettime(CLOCK_MONOTONIC, &l_t0);
    for (int i = 0; i < N_TX; i++) {
        loaded_cyc[i] = run_sla_tx(buf, i);
    }
    clock_gettime(CLOCK_MONOTONIC, &l_t1);
    qsort(loaded_cyc, N_TX, sizeof(uint64_t), cmp_u64);

    for (int b = 0; b < 2; b++) {
        kill(batch_pids[b], SIGTERM);
    }

    uint64_t total_batch_ops = 0;
    for (int b = 0; b < 2; b++) {
        uint64_t ops = 0;
        ssize_t rn = read(res_pfd[0], &ops, sizeof(ops));
        if (rn != (ssize_t)sizeof(ops)) {
            fprintf(stderr, "FAIL: read batch ops %d failed (rn=%zd)\n", b, rn);
            free(buf);
            return 1;
        }
        total_batch_ops += ops;
    }
    close(res_pfd[0]);

    for (int b = 0; b < 2; b++) {
        int st = 0;
        if (waitpid(batch_pids[b], &st, 0) != batch_pids[b] || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "FAIL: batch child %d status=0x%x\n", b, st);
            free(buf);
            return 1;
        }
    }

    uint64_t loaded_p50_us = cycles_to_us(loaded_cyc[N_TX / 2], tsc_per_us);
    uint64_t loaded_p99_us = cycles_to_us(loaded_cyc[(N_TX * 99) / 100], tsc_per_us);
    uint64_t loaded_max_us = cycles_to_us(loaded_cyc[N_TX - 1], tsc_per_us);

    free(buf);

    uint64_t u_ms = (ts_ns(u_t1) - ts_ns(u_t0)) / 1000000ULL;
    uint64_t l_ms = (ts_ns(l_t1) - ts_ns(l_t0)) / 1000000ULL;

    printf("[phase19_wlm_bench @ core 0] tsc_per_us=%.1f unloaded_ms=%llu loaded_ms=%llu "
           "unloaded_max=%lluus loaded_max=%lluus\n",
           tsc_per_us, (unsigned long long)u_ms, (unsigned long long)l_ms,
           (unsigned long long)unloaded_max_us, (unsigned long long)loaded_max_us);

    if (total_batch_ops == 0) {
        fprintf(stderr, "FAIL: batch workers starved (batch_ops == 0)\n");
        return 2;
    }
    if (loaded_p99_us > unloaded_p99_us * 2ULL && loaded_p99_us > 3000ULL) {
        fprintf(stderr, "FAIL: SLA P99 exceeded bound: loaded=%lluus unloaded=%lluus\n",
                (unsigned long long)loaded_p99_us, (unsigned long long)unloaded_p99_us);
        return 3;
    }

    printf("WLM_BENCH_PASS unloaded_p50_us=%llu unloaded_p99_us=%llu loaded_p50_us=%llu loaded_p99_us=%llu batch_ops=%llu\n",
           (unsigned long long)unloaded_p50_us,
           (unsigned long long)unloaded_p99_us,
           (unsigned long long)loaded_p50_us,
           (unsigned long long)loaded_p99_us,
           (unsigned long long)total_batch_ops);
    return 0;
}
