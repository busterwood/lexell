/* userspace/linux_ipc_bench.c
 * Linux 7.3.6 Cross-Core pipe() IPC Microbenchmark (Head-to-Head vs Gate 30).
 * Producer pinned to CPU 1, consumer pinned to CPU 0 via sched_setaffinity.
 * Transfers 100 x 64 KiB and 100 x 32 KiB buffers over pipe() with first/last byte touch + 1-byte ack.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/linux_ipc_bench.c -o build/linux_ipc_bench.elf
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define N_WARMUP 4U
#define N_ITER   100U
#define SZ_64K   65536U
#define SZ_32K   32768U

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

static void pin_to_cpu(int cpu) {
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    if (sched_setaffinity(0, sizeof(set), &set) != 0) {
        perror("sched_setaffinity");
    }
}

static void init_linux_guest_env(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
}

static int write_full(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, p + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int read_full(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = read(fd, p + off, len - off);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static void run_consumer(int data_rd, int ack_wr) {
    pin_to_cpu(0);
    uint8_t *buf = aligned_alloc(4096, SZ_64K);
    if (!buf) _exit(1);

    /* Signal ready */
    uint8_t ack = 0x41;
    if (write_full(ack_wr, &ack, 1) != 0) _exit(2);

    /* 64 KiB phase: N_WARMUP + N_ITER */
    for (uint32_t i = 0; i < N_WARMUP + N_ITER; i++) {
        if (read_full(data_rd, buf, SZ_64K) != 0) _exit(3);
        volatile uint8_t first = buf[0];
        volatile uint8_t last  = buf[SZ_64K - 1U];
        ack = (uint8_t)(first ^ last);
        if (write_full(ack_wr, &ack, 1) != 0) _exit(4);
    }

    /* 32 KiB phase: N_WARMUP + N_ITER */
    for (uint32_t i = 0; i < N_WARMUP + N_ITER; i++) {
        if (read_full(data_rd, buf, SZ_32K) != 0) _exit(5);
        volatile uint8_t first = buf[0];
        volatile uint8_t last  = buf[SZ_32K - 1U];
        buf[0] = (uint8_t)(first ^ 0xffU);
        buf[SZ_32K - 1U] = (uint8_t)(last ^ 0xffU);
        ack = (uint8_t)(buf[0] ^ buf[SZ_32K - 1U]);
        if (write_full(ack_wr, &ack, 1) != 0) _exit(6);
    }

    free(buf);
    _exit(0);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    init_linux_guest_env();

    int data_pipe[2], ack_pipe[2];
    if (pipe(data_pipe) != 0 || pipe(ack_pipe) != 0) {
        fprintf(stderr, "FAIL: pipe\n");
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    pid_t child = fork();
    if (child < 0) {
        fprintf(stderr, "FAIL: fork\n");
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }
    if (child == 0) {
        close(data_pipe[1]);
        close(ack_pipe[0]);
        run_consumer(data_pipe[0], ack_pipe[1]);
    }

    close(data_pipe[0]);
    close(ack_pipe[1]);
    pin_to_cpu(1);

    double tsc_per_us = calibrate_tsc_per_us();

    uint8_t *buf = aligned_alloc(4096, SZ_64K);
    if (!buf) {
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }
    for (uint32_t i = 0; i < SZ_64K; i++) {
        buf[i] = (uint8_t)(i & 0xffU);
    }
    buf[0] = 0xA0U;
    buf[SZ_32K - 1U] = 0xC0U;
    buf[SZ_64K - 1U] = 0x5AU;

    uint8_t ack = 0;
    if (read_full(ack_pipe[0], &ack, 1) != 0) {
        fprintf(stderr, "FAIL: consumer ready ack\n");
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    /* Warmup 64 KiB */
    for (uint32_t i = 0; i < N_WARMUP; i++) {
        if (write_full(data_pipe[1], buf, SZ_64K) != 0 || read_full(ack_pipe[0], &ack, 1) != 0) {
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
    }

    uint64_t cyc64[N_ITER];
    uint64_t sum64 = 0;
    for (uint32_t i = 0; i < N_ITER; i++) {
        uint64_t t0 = rdtsc_ordered();
        if (write_full(data_pipe[1], buf, SZ_64K) != 0 || read_full(ack_pipe[0], &ack, 1) != 0) {
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
        uint64_t t1 = rdtsc_ordered();
        cyc64[i] = t1 - t0;
        sum64 += cyc64[i];
    }

    /* Warmup 32 KiB */
    for (uint32_t i = 0; i < N_WARMUP; i++) {
        if (write_full(data_pipe[1], buf, SZ_32K) != 0 || read_full(ack_pipe[0], &ack, 1) != 0) {
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
    }

    uint64_t cyc32[N_ITER];
    uint64_t sum32 = 0;
    for (uint32_t i = 0; i < N_ITER; i++) {
        uint64_t t0 = rdtsc_ordered();
        if (write_full(data_pipe[1], buf, SZ_32K) != 0 || read_full(ack_pipe[0], &ack, 1) != 0) {
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
        uint64_t t1 = rdtsc_ordered();
        cyc32[i] = t1 - t0;
        sum32 += cyc32[i];
    }

    int st = 0;
    if (waitpid(child, &st, 0) != child || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: consumer exit st=0x%x\n", st);
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    qsort(cyc64, N_ITER, sizeof(uint64_t), cmp_u64);
    qsort(cyc32, N_ITER, sizeof(uint64_t), cmp_u64);

    uint64_t p50_64 = cycles_to_us(cyc64[N_ITER / 2U], tsc_per_us);
    uint64_t p99_64 = cycles_to_us(cyc64[(N_ITER * 99U) / 100U], tsc_per_us);
    uint64_t min_64 = cycles_to_us(cyc64[0], tsc_per_us);
    uint64_t avg_64_ns = cycles_to_ns(sum64 / N_ITER, tsc_per_us);

    uint64_t p50_32 = cycles_to_us(cyc32[N_ITER / 2U], tsc_per_us);
    uint64_t p99_32 = cycles_to_us(cyc32[(N_ITER * 99U) / 100U], tsc_per_us);
    uint64_t min_32 = cycles_to_us(cyc32[0], tsc_per_us);
    uint64_t avg_32_ns = cycles_to_ns(sum32 / N_ITER, tsc_per_us);

    uint64_t payload_bytes = (uint64_t)N_ITER * ((uint64_t)SZ_64K + (uint64_t)SZ_32K);
    /* Each pipe transfer performs user->kernel copy in write() and kernel->user copy in read() */
    uint64_t bytes_copied = 2ULL * payload_bytes;

    printf("[linux_ipc_bench @ cpu 1->0] tsc_per_us=%.1f payload_bytes=%llu bytes_copied=%llu\n",
           tsc_per_us, (unsigned long long)payload_bytes, (unsigned long long)bytes_copied);

    printf("LINUX_IPC_BENCH_PASS pipe_64k_p50_us=%llu pipe_64k_p99_us=%llu "
           "pipe_64k_min_us=%llu pipe_64k_avg_ns=%llu "
           "pipe_32k_p50_us=%llu pipe_32k_p99_us=%llu "
           "pipe_32k_min_us=%llu pipe_32k_avg_ns=%llu "
           "payload_bytes=%llu bytes_copied=%llu\n",
           (unsigned long long)p50_64,
           (unsigned long long)p99_64,
           (unsigned long long)min_64,
           (unsigned long long)avg_64_ns,
           (unsigned long long)p50_32,
           (unsigned long long)p99_32,
           (unsigned long long)min_32,
           (unsigned long long)avg_32_ns,
           (unsigned long long)payload_bytes,
           (unsigned long long)bytes_copied);

    free(buf);
    close(data_pipe[1]);
    close(ack_pipe[0]);
    sync();
    reboot(RB_POWER_OFF);
    return 0;
}
