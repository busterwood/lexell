/* userspace/bench_smp_scaling.c
 * Suite 5: Multi-Core SMP Scaling (2 -> 4 vCPUs, LexKernel vs. Linux 7.3.6).
 * Single static musl binary booted at -smp 2 and -smp 4 (-m 512M).
 *
 * Uses a pthread barrier so all N threads start simultaneously; each thread runs
 * 200 iterations of:
 *   mmap(NULL, 16384, PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0)
 *   touch all 4 pages (p[0]=1; p[4096]=2; p[8192]=3; p[12288]=4)
 *   munmap(p, 16384)
 *   + 50 syscall(SYS_getpid) calls
 */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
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
#include <time.h>
#include <unistd.h>

#define MAX_BENCH_THREADS 16
#define ITERS_PER_THREAD  200U
#define GETPIDS_PER_ITER  50U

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
        struct timespec ts = {0, 20000000L};
        nanosleep(&ts, NULL);
        sync();
        reboot(RB_POWER_OFF);
    }
    return rc;
}

static pthread_mutex_t g_gate_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t  g_ready_cv  = PTHREAD_COND_INITIALIZER;
static pthread_cond_t  g_start_cv  = PTHREAD_COND_INITIALIZER;
static int g_ready_count = 0;
static int g_go = 0;

struct worker_arg {
    int idx;
    uint64_t *lat;
};

static void *worker_fn(void *raw) {
    struct worker_arg *arg = (struct worker_arg *)raw;

    if (pthread_mutex_lock(&g_gate_lock) != 0) {
        return (void *)1;
    }
    g_ready_count++;
    pthread_cond_signal(&g_ready_cv);
    while (!g_go) {
        if (pthread_cond_wait(&g_start_cv, &g_gate_lock) != 0) {
            pthread_mutex_unlock(&g_gate_lock);
            return (void *)2;
        }
    }
    pthread_mutex_unlock(&g_gate_lock);

    for (uint32_t i = 0; i < ITERS_PER_THREAD; i++) {
        uint64_t t0 = rdtsc_ordered();
        void *p = mmap(NULL, 16384, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            return (void *)3;
        }
        volatile uint8_t *b = (volatile uint8_t *)p;
        b[0] = 1;
        b[4096] = 2;
        b[8192] = 3;
        b[12288] = 4;
        if (munmap(p, 16384) != 0) {
            return (void *)4;
        }
        for (uint32_t g = 0; g < GETPIDS_PER_ITER; g++) {
            (void)syscall(SYS_getpid);
        }
        uint64_t t1 = rdtsc_ordered();
        arg->lat[i] = t1 - t0;
    }

    return NULL;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname uts;
    memset(&uts, 0, sizeof(uts));
    int is_linux = (uname(&uts) == 0 && strcmp(uts.sysname, "Linux") == 0);
    if (is_linux) {
        init_linux_guest_env();
    }

    int nthreads = 0;
    if (argc > 1) {
        nthreads = atoi(argv[1]);
    }
    if (nthreads <= 0) {
        const char *env_t = getenv("BENCH_THREADS");
        if (env_t) nthreads = atoi(env_t);
    }
    if (nthreads <= 0) {
        cpu_set_t set;
        CPU_ZERO(&set);
        if (sched_getaffinity(0, sizeof(set), &set) == 0) {
            nthreads = CPU_COUNT(&set);
        }
    }
    if (nthreads < 1) nthreads = 1;
    if (nthreads > MAX_BENCH_THREADS) nthreads = MAX_BENCH_THREADS;

    double tsc_per_us = calibrate_tsc_per_us();
    const char *os_name = is_linux ? "linux" : "lexkernel";

    size_t total_iters = (size_t)nthreads * (size_t)ITERS_PER_THREAD;
    uint64_t *all_lat = malloc(total_iters * sizeof(uint64_t));
    if (!all_lat) {
        fprintf(stderr, "FAIL: malloc all_lat\n");
        return exit_guest(is_linux, 1);
    }

    pthread_t threads[MAX_BENCH_THREADS];
    struct worker_arg args[MAX_BENCH_THREADS];

    for (int i = 0; i < nthreads; i++) {
        args[i].idx = i;
        args[i].lat = all_lat + ((size_t)i * (size_t)ITERS_PER_THREAD);
        if (pthread_create(&threads[i], NULL, worker_fn, &args[i]) != 0) {
            fprintf(stderr, "FAIL: pthread_create(%d)\n", i);
            return exit_guest(is_linux, 1);
        }
    }

    if (pthread_mutex_lock(&g_gate_lock) != 0) {
        fprintf(stderr, "FAIL: gate lock\n");
        return exit_guest(is_linux, 1);
    }
    while (g_ready_count < nthreads) {
        pthread_cond_wait(&g_ready_cv, &g_gate_lock);
    }
    uint64_t t_wall_start = rdtsc_ordered();
    g_go = 1;
    pthread_cond_broadcast(&g_start_cv);
    pthread_mutex_unlock(&g_gate_lock);

    for (int i = 0; i < nthreads; i++) {
        void *ret = NULL;
        if (pthread_join(threads[i], &ret) != 0 || ret != NULL) {
            fprintf(stderr, "FAIL: pthread_join(%d) ret=%p\n", i, ret);
            return exit_guest(is_linux, 1);
        }
    }
    uint64_t t_wall_end = rdtsc_ordered();

    qsort(all_lat, total_iters, sizeof(uint64_t), cmp_u64);
    uint64_t iter_p50_us = cycles_to_us(all_lat[total_iters / 2U], tsc_per_us);
    uint64_t iter_p99_us = cycles_to_us(all_lat[(total_iters * 99U) / 100U], tsc_per_us);
    uint64_t iter_p50_ns = cycles_to_ns(all_lat[total_iters / 2U], tsc_per_us);
    uint64_t iter_p99_ns = cycles_to_ns(all_lat[(total_iters * 99U) / 100U], tsc_per_us);

    uint64_t wall_cyc = (t_wall_end > t_wall_start) ? (t_wall_end - t_wall_start) : 1ULL;
    uint64_t elapsed_us = cycles_to_us(wall_cyc, tsc_per_us);
    double elapsed_ms = (double)wall_cyc / (tsc_per_us * 1000.0);
    double elapsed_s = elapsed_ms / 1000.0;
    uint64_t iters_per_sec = (uint64_t)((elapsed_s > 0.0) ? ((double)total_iters / elapsed_s + 0.5) : 0.0);

    printf(
        "BENCH_S5 os=%s threads=%d total_iters=%zu tsc_per_us=%.2f "
        "iter_p50_us=%llu iter_p99_us=%llu iter_p50_ns=%llu iter_p99_ns=%llu "
        "elapsed_us=%llu elapsed_ms=%.3f iters_per_sec=%llu\n",
        os_name,
        nthreads,
        total_iters,
        tsc_per_us,
        (unsigned long long)iter_p50_us,
        (unsigned long long)iter_p99_us,
        (unsigned long long)iter_p50_ns,
        (unsigned long long)iter_p99_ns,
        (unsigned long long)elapsed_us,
        elapsed_ms,
        (unsigned long long)iters_per_sec
    );

    free(all_lat);
    return exit_guest(is_linux, 0);
}
