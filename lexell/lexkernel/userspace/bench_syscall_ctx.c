/* userspace/bench_syscall_ctx.c
 * Suite 4: Head-to-Head Syscall, Context-Switch & VM Fault Benchmark (LexKernel vs. Linux 7.3.6).
 * Single static musl binary booted identically on both OSes (-smp 2 -m 512M).
 *
 *   4A: 50,000 raw syscall(SYS_getpid) calls -> avg ns, P50 ns, P99 ns
 *   4B: fork() + 2 pipes, 1,000 round-trips (2,000 context switches) -> P50 us, P99 us
 *   4C: 500 cycles of mmap(4 KiB) + page-fault write + munmap -> P50 us, P99 us
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define N_GETPID_WARMUP 1000U
#define N_GETPID        50000U
#define N_PIPE_WARMUP   16U
#define N_PIPE_ITERS    1000U
#define N_MMAP_WARMUP   16U
#define N_MMAP_ITERS    500U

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
        return 3800.0;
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

static void pin_cpu0_linux(int is_linux) {
    if (!is_linux) return;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(0, &set);
    (void)sched_setaffinity(0, sizeof(set), &set);
}

static void init_linux_guest_env(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
}

static int exit_guest(int is_linux, int rc) {
    fflush(stdout);
    fflush(stderr);
    if (is_linux) {
        sync();
        reboot(RB_POWER_OFF);
    }
    return rc;
}

static int write_exact(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, buf + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int read_exact(int fd, uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = read(fd, buf + off, len - off);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname uts;
    memset(&uts, 0, sizeof(uts));
    int is_linux = (uname(&uts) == 0 && strcmp(uts.sysname, "Linux") == 0);
    if (is_linux) {
        init_linux_guest_env();
    }
    pin_cpu0_linux(is_linux);

    double tsc_per_us = calibrate_tsc_per_us();
    const char *os_name = is_linux ? "linux" : "lexkernel";

    /* --- 4A: 50,000 raw syscall(SYS_getpid) calls --- */
    for (uint32_t i = 0; i < N_GETPID_WARMUP; i++) {
        (void)syscall(SYS_getpid);
    }
    uint64_t *getpid_cyc = malloc(N_GETPID * sizeof(uint64_t));
    if (!getpid_cyc) {
        fprintf(stderr, "FAIL: malloc getpid_cyc\n");
        return exit_guest(is_linux, 1);
    }
    uint64_t getpid_sum = 0;
    for (uint32_t i = 0; i < N_GETPID; i++) {
        uint64_t t0 = rdtsc_ordered();
        long pid = syscall(SYS_getpid);
        uint64_t t1 = rdtsc_ordered();
        (void)pid;
        uint64_t dt = t1 - t0;
        getpid_cyc[i] = dt;
        getpid_sum += dt;
    }
    qsort(getpid_cyc, N_GETPID, sizeof(uint64_t), cmp_u64);
    uint64_t getpid_avg_ns = (uint64_t)(((double)getpid_sum / (double)N_GETPID) * 1000.0 / tsc_per_us + 0.5);
    uint64_t getpid_p50_ns = cycles_to_ns(getpid_cyc[N_GETPID / 2U], tsc_per_us);
    uint64_t getpid_p99_ns = cycles_to_ns(getpid_cyc[(N_GETPID * 99U) / 100U], tsc_per_us);
    free(getpid_cyc);

    /* --- 4B: fork() + 2 pipes ping-pong (1,000 round-trips = 2,000 context switches) --- */
    int p2c[2], c2p[2];
    if (pipe(p2c) != 0 || pipe(c2p) != 0) {
        fprintf(stderr, "FAIL: pipe errno=%d\n", errno);
        return exit_guest(is_linux, 1);
    }
    pid_t child = fork();
    if (child < 0) {
        fprintf(stderr, "FAIL: fork errno=%d\n", errno);
        return exit_guest(is_linux, 1);
    }
    if (child == 0) {
        pin_cpu0_linux(is_linux);
        close(p2c[1]);
        close(c2p[0]);
        uint8_t tok = 0;
        for (uint32_t i = 0; i < N_PIPE_WARMUP + N_PIPE_ITERS; i++) {
            if (read_exact(p2c[0], &tok, 1) != 0) _exit(2);
            if (write_exact(c2p[1], &tok, 1) != 0) _exit(3);
        }
        close(p2c[0]);
        close(c2p[1]);
        _exit(0);
    }
    close(p2c[0]);
    close(c2p[1]);

    uint8_t tok = 0x5A;
    for (uint32_t i = 0; i < N_PIPE_WARMUP; i++) {
        if (write_exact(p2c[1], &tok, 1) != 0 || read_exact(c2p[0], &tok, 1) != 0) {
            fprintf(stderr, "FAIL: pipe warmup\n");
            return exit_guest(is_linux, 1);
        }
    }
    uint64_t pipe_cyc[N_PIPE_ITERS];
    uint64_t pipe_sum = 0;
    for (uint32_t i = 0; i < N_PIPE_ITERS; i++) {
        uint64_t t0 = rdtsc_ordered();
        if (write_exact(p2c[1], &tok, 1) != 0 || read_exact(c2p[0], &tok, 1) != 0) {
            fprintf(stderr, "FAIL: pipe iter %u\n", i);
            return exit_guest(is_linux, 1);
        }
        uint64_t t1 = rdtsc_ordered();
        pipe_cyc[i] = t1 - t0;
        pipe_sum += pipe_cyc[i];
    }
    close(p2c[1]);
    close(c2p[0]);
    int st = 0;
    if (waitpid(child, &st, 0) != child || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: waitpid st=%d\n", st);
        return exit_guest(is_linux, 1);
    }
    qsort(pipe_cyc, N_PIPE_ITERS, sizeof(uint64_t), cmp_u64);
    uint64_t pipe_p50_us = cycles_to_us(pipe_cyc[N_PIPE_ITERS / 2U], tsc_per_us);
    uint64_t pipe_p99_us = cycles_to_us(pipe_cyc[(N_PIPE_ITERS * 99U) / 100U], tsc_per_us);
    uint64_t pipe_p50_ns = cycles_to_ns(pipe_cyc[N_PIPE_ITERS / 2U], tsc_per_us);
    uint64_t pipe_p99_ns = cycles_to_ns(pipe_cyc[(N_PIPE_ITERS * 99U) / 100U], tsc_per_us);
    uint64_t pipe_avg_ns = (uint64_t)(((double)pipe_sum / (double)N_PIPE_ITERS) * 1000.0 / tsc_per_us + 0.5);

    /* --- 4C: 500 cycles of mmap(4 KiB) + page-fault write + munmap --- */
    for (uint32_t i = 0; i < N_MMAP_WARMUP; i++) {
        void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            fprintf(stderr, "FAIL: mmap warmup errno=%d\n", errno);
            return exit_guest(is_linux, 1);
        }
        volatile uint8_t *buf = (volatile uint8_t *)p;
        buf[0] = 1;
        if (munmap(p, 4096) != 0) {
            fprintf(stderr, "FAIL: munmap warmup errno=%d\n", errno);
            return exit_guest(is_linux, 1);
        }
    }
    uint64_t mmap_cyc[N_MMAP_ITERS];
    uint64_t mmap_sum = 0;
    for (uint32_t i = 0; i < N_MMAP_ITERS; i++) {
        uint64_t t0 = rdtsc_ordered();
        void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            fprintf(stderr, "FAIL: mmap iter %u errno=%d\n", i, errno);
            return exit_guest(is_linux, 1);
        }
        volatile uint8_t *buf = (volatile uint8_t *)p;
        buf[0] = 1;
        if (munmap(p, 4096) != 0) {
            fprintf(stderr, "FAIL: munmap iter %u errno=%d\n", i, errno);
            return exit_guest(is_linux, 1);
        }
        uint64_t t1 = rdtsc_ordered();
        mmap_cyc[i] = t1 - t0;
        mmap_sum += mmap_cyc[i];
    }
    qsort(mmap_cyc, N_MMAP_ITERS, sizeof(uint64_t), cmp_u64);
    uint64_t mmap_p50_us = cycles_to_us(mmap_cyc[N_MMAP_ITERS / 2U], tsc_per_us);
    uint64_t mmap_p99_us = cycles_to_us(mmap_cyc[(N_MMAP_ITERS * 99U) / 100U], tsc_per_us);
    uint64_t mmap_p50_ns = cycles_to_ns(mmap_cyc[N_MMAP_ITERS / 2U], tsc_per_us);
    uint64_t mmap_p99_ns = cycles_to_ns(mmap_cyc[(N_MMAP_ITERS * 99U) / 100U], tsc_per_us);
    uint64_t mmap_avg_ns = (uint64_t)(((double)mmap_sum / (double)N_MMAP_ITERS) * 1000.0 / tsc_per_us + 0.5);

    printf(
        "BENCH_S4 os=%s tsc_per_us=%.2f "
        "getpid_avg_ns=%llu getpid_p50_ns=%llu getpid_p99_ns=%llu "
        "pipe_p50_us=%llu pipe_p99_us=%llu pipe_p50_ns=%llu pipe_p99_ns=%llu pipe_avg_ns=%llu "
        "mmap_p50_us=%llu mmap_p99_us=%llu mmap_p50_ns=%llu mmap_p99_ns=%llu mmap_avg_ns=%llu\n",
        os_name,
        tsc_per_us,
        (unsigned long long)getpid_avg_ns,
        (unsigned long long)getpid_p50_ns,
        (unsigned long long)getpid_p99_ns,
        (unsigned long long)pipe_p50_us,
        (unsigned long long)pipe_p99_us,
        (unsigned long long)pipe_p50_ns,
        (unsigned long long)pipe_p99_ns,
        (unsigned long long)pipe_avg_ns,
        (unsigned long long)mmap_p50_us,
        (unsigned long long)mmap_p99_us,
        (unsigned long long)mmap_p50_ns,
        (unsigned long long)mmap_p99_ns,
        (unsigned long long)mmap_avg_ns
    );

    return exit_guest(is_linux, 0);
}
