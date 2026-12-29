/* userspace/tickless_idle_test.c -- Gate 39: Tickless Zero-Wakeup Idle & IPI_WAKE_VECTOR (0x21) Latency */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#define FUTEX_WAIT 0
#define FUTEX_WAKE 1
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

struct lexkernel_stats {
    uint64_t tickless;
    uint64_t tsc_mhz;
    uint64_t hwp;
    uint64_t c0_wakeups;
    uint64_t c1_wakeups;
};

static int read_proc_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    size_t tot = 0;
    while (tot + 1 < cap) {
        ssize_t n = read(fd, buf + tot, cap - 1 - tot);
        if (n < 0) {
            if (errno == EINTR) continue;
            close(fd);
            return -1;
        }
        if (n == 0) break;
        tot += (size_t)n;
    }
    buf[tot] = '\0';
    close(fd);
    return (int)tot;
}

static int parse_kv_u64(const char *text, const char *key, uint64_t *out) {
    const char *p = strstr(text, key);
    if (!p) return -1;
    p += strlen(key);
    char *end = NULL;
    *out = strtoull(p, &end, 10);
    return (end != p) ? 0 : -1;
}

static int read_lexkernel(struct lexkernel_stats *st) {
    char buf[1024];
    if (read_proc_file("/proc/lexkernel", buf, sizeof(buf)) <= 0) return -1;
    if (parse_kv_u64(buf, "tickless=", &st->tickless) != 0) return -1;
    if (parse_kv_u64(buf, "tsc_mhz=", &st->tsc_mhz) != 0) return -1;
    if (parse_kv_u64(buf, "hwp=", &st->hwp) != 0) return -1;
    if (parse_kv_u64(buf, "c0_wakeups=", &st->c0_wakeups) != 0) return -1;
    if (parse_kv_u64(buf, "c1_wakeups=", &st->c1_wakeups) != 0) return -1;
    return 0;
}

static int read_stat_idle_jiffies(uint64_t *idle0, uint64_t *idle1) {
    char buf[2048];
    if (read_proc_file("/proc/stat", buf, sizeof(buf)) <= 0) return -1;
    const char *c0 = strstr(buf, "\ncpu0 ");
    const char *c1 = strstr(buf, "\ncpu1 ");
    if (!c0 || !c1) return -1;
    uint64_t u, n, s, i;
    if (sscanf(c0 + 1, "cpu0 %lu %lu %lu %lu", &u, &n, &s, &i) != 4) return -1;
    *idle0 = i;
    if (sscanf(c1 + 1, "cpu1 %lu %lu %lu %lu", &u, &n, &s, &i) != 4) return -1;
    *idle1 = i;
    return 0;
}

static inline uint64_t ns_since(struct timespec a, struct timespec b) {
    int64_t s = (int64_t)b.tv_sec - (int64_t)a.tv_sec;
    int64_t ns = (int64_t)b.tv_nsec - (int64_t)a.tv_nsec;
    int64_t tot = s * 1000000000LL + ns;
    return (tot > 0) ? (uint64_t)tot : 0;
}

static uint32_t g_ready = 0;
static uint32_t g_go = 0;
static uint32_t g_done = 0;
static uint32_t g_phase2 = 0;
static uint32_t g_exit_now = 0;
static struct timespec g_t_worker_awake;

static void *worker_fn(void *arg) {
    (void)arg;
    __atomic_store_n(&g_ready, 1, __ATOMIC_RELEASE);
    while (__atomic_load_n(&g_go, __ATOMIC_ACQUIRE) == 0) {
        syscall(SYS_futex, &g_go, FUTEX_WAIT, 0, NULL, NULL, 0);
    }
    clock_gettime(CLOCK_MONOTONIC, &g_t_worker_awake);
    __atomic_store_n(&g_done, 1, __ATOMIC_RELEASE);

    /* Park again so main thread can also test munmap TLB shootdown onto tickless Core 1 */
    __atomic_store_n(&g_phase2, 1, __ATOMIC_RELEASE);
    while (__atomic_load_n(&g_exit_now, __ATOMIC_ACQUIRE) == 0) {
        syscall(SYS_futex, &g_exit_now, FUTEX_WAIT, 0, NULL, NULL, 0);
    }
    return NULL;
}

int main(void) {
    struct lexkernel_stats s0, s1;
    uint64_t idle0_a = 0, idle1_a = 0, idle0_b = 0, idle1_b = 0;

    if (read_lexkernel(&s0) != 0) {
        fprintf(stderr, "[tickless_idle_test] failed reading /proc/lexkernel (before)\n");
        return 1;
    }
    if (read_stat_idle_jiffies(&idle0_a, &idle1_a) != 0) {
        fprintf(stderr, "[tickless_idle_test] failed reading /proc/stat (before)\n");
        return 1;
    }
    if (s0.tickless != 1 || s0.tsc_mhz <= 500) {
        fprintf(stderr, "[tickless_idle_test] bad tickless/tsc_mhz: tickless=%lu tsc_mhz=%lu\n",
                s0.tickless, s0.tsc_mhz);
        return 2;
    }

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    struct timespec req = { .tv_sec = 2, .tv_nsec = 0 };
    if (nanosleep(&req, NULL) != 0) {
        fprintf(stderr, "[tickless_idle_test] nanosleep(2s) failed errno=%d\n", errno);
        return 3;
    }
    clock_gettime(CLOCK_MONOTONIC, &t1);

    if (read_lexkernel(&s1) != 0 || read_stat_idle_jiffies(&idle0_b, &idle1_b) != 0) {
        fprintf(stderr, "[tickless_idle_test] failed reading /proc after sleep\n");
        return 4;
    }

    uint64_t elapsed_ms = ns_since(t0, t1) / 1000000ULL;
    uint64_t dc0 = s1.c0_wakeups - s0.c0_wakeups;
    uint64_t dc1 = s1.c1_wakeups - s0.c1_wakeups;
    uint64_t didle0 = idle0_b - idle0_a;
    uint64_t didle1 = idle1_b - idle1_a;

    if (elapsed_ms < 1850 || elapsed_ms > 2400) {
        fprintf(stderr, "[tickless_idle_test] elapsed_ms=%lu outside 1850..2400\n", elapsed_ms);
        return 5;
    }
    if (dc1 > 4) {
        fprintf(stderr, "[tickless_idle_test] Core 1 wakeups too high: dc1=%lu (expected <= 4)\n", dc1);
        return 6;
    }
    if (dc0 > 10) {
        fprintf(stderr, "[tickless_idle_test] Core 0 wakeups too high: dc0=%lu (expected <= 10)\n", dc0);
        return 7;
    }
    if (didle0 < 150 || didle1 < 150) {
        fprintf(stderr, "[tickless_idle_test] /proc/stat idle jiffies too low: didle0=%lu didle1=%lu\n",
                didle0, didle1);
        return 8;
    }

    /* Cross-core IPI_WAKE_VECTOR (0x21) latency test */
    void *page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (page == MAP_FAILED) {
        fprintf(stderr, "[tickless_idle_test] mmap failed\n");
        return 9;
    }
    *(volatile uint32_t *)page = 0x12345678u;

    pthread_t th;
    if (pthread_create(&th, NULL, worker_fn, NULL) != 0) {
        fprintf(stderr, "[tickless_idle_test] pthread_create failed\n");
        return 10;
    }
    while (__atomic_load_n(&g_ready, __ATOMIC_ACQUIRE) == 0) {
        __asm__ volatile("pause");
    }
    /* Wait 50 ms so Core 1 finishes entering tickless idle (IA32_TSC_DEADLINE == 0) */
    struct timespec settle = { .tv_sec = 0, .tv_nsec = 50000000L };
    nanosleep(&settle, NULL);

    struct timespec t_wake0, t_rt1;
    clock_gettime(CLOCK_MONOTONIC, &t_wake0);
    __atomic_store_n(&g_go, 1, __ATOMIC_RELEASE);
    syscall(SYS_futex, &g_go, FUTEX_WAKE, 1, NULL, NULL, 0);

    while (__atomic_load_n(&g_done, __ATOMIC_ACQUIRE) == 0) {
        __asm__ volatile("pause");
    }
    clock_gettime(CLOCK_MONOTONIC, &t_rt1);

    uint64_t oneway_us = ns_since(t_wake0, g_t_worker_awake) / 1000ULL;
    uint64_t rt_us = ns_since(t_wake0, t_rt1) / 1000ULL;

    while (__atomic_load_n(&g_phase2, __ATOMIC_ACQUIRE) == 0) {
        __asm__ volatile("pause");
    }
    nanosleep(&settle, NULL);

    /* Wake tickless Core 1 for munmap TLB shootdown + ack */
    struct timespec t_tlb0, t_tlb1;
    clock_gettime(CLOCK_MONOTONIC, &t_tlb0);
    if (munmap(page, 4096) != 0) {
        fprintf(stderr, "[tickless_idle_test] munmap failed\n");
        return 11;
    }
    clock_gettime(CLOCK_MONOTONIC, &t_tlb1);
    uint64_t tlb_us = ns_since(t_tlb0, t_tlb1) / 1000ULL;

    __atomic_store_n(&g_exit_now, 1, __ATOMIC_RELEASE);
    syscall(SYS_futex, &g_exit_now, FUTEX_WAKE, 1, NULL, NULL, 0);
    pthread_join(th, NULL);

    if (oneway_us >= 500 || rt_us >= 500 || tlb_us >= 500) {
        fprintf(stderr, "[tickless_idle_test] IPI wakeup latency too slow: wake0=%ld.%09ld worker=%ld.%09ld rt1=%ld.%09ld oneway=%luus rt=%luus tlb=%luus\n",
                (long)t_wake0.tv_sec, t_wake0.tv_nsec,
                (long)g_t_worker_awake.tv_sec, g_t_worker_awake.tv_nsec,
                (long)t_rt1.tv_sec, t_rt1.tv_nsec,
                oneway_us, rt_us, tlb_us);
        return 12;
    }

    printf("[tickless_idle_test @ core 0] PASS: tickless=%lu tsc_mhz=%lu hwp=%lu elapsed_ms=%lu "
           "dc0=%lu dc1=%lu didle0=%lu didle1=%lu ipi_oneway_us=%lu ipi_rt_us=%lu tlb_us=%lu\n",
           s1.tickless, s1.tsc_mhz, s1.hwp, elapsed_ms, dc0, dc1, didle0, didle1,
           oneway_us, rt_us, tlb_us);
    fflush(stdout);
    return 0;
}
