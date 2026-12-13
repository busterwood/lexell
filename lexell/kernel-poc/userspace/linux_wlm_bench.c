/* userspace/linux_wlm_bench.c
 * Linux 7.3.6 KVM Guest WLM Tail-Latency Benchmark (Head-to-Head vs phase19_wlm_bench.c).
 * Runs as /init in a minimal cpio initramfs against /dev/vda with O_DIRECT.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/linux_wlm_bench.c -o build/linux_wlm_bench.elf
 */
#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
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

#define N_TX     64
#define N_WARMUP 4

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

    for (int i = 0; i < 200; i++) {
        struct stat st;
        if (stat("/dev/vda", &st) == 0) {
            return;
        }
        struct timespec ts = {0, 10000000L}; /* 10 ms */
        nanosleep(&ts, NULL);
    }
}

static uint64_t run_sla_tx(int fd, uint8_t *buf, int iter) {
    uint64_t t0 = rdtsc_ordered();
    off_t off = (off_t)(iter & 15) * 4096;
    ssize_t n = pread(fd, buf, 4096, off);
    if (n != 4096) {
        fprintf(stderr, "FAIL: SLA pread returned %zd (errno=%d)\n", n, errno);
        sync();
        reboot(RB_POWER_OFF);
        _exit(1);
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
    init_linux_guest_env();
    pin_to_cpu(0);

    double tsc_per_us = calibrate_tsc_per_us();

    int fd = open("/dev/vda", O_RDWR | O_DIRECT);
    if (fd < 0) {
        fprintf(stderr, "FAIL: open /dev/vda O_DIRECT failed (errno=%d: %s)\n", errno, strerror(errno));
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    uint8_t *buf = aligned_alloc(4096, 4096);
    if (!buf) {
        fprintf(stderr, "FAIL: aligned_alloc\n");
        close(fd);
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    for (int i = 0; i < N_WARMUP; i++) {
        (void)run_sla_tx(fd, buf, i);
    }

    /* Phase A: Unloaded 64 x 4 KiB reads */
    uint64_t unloaded_cyc[N_TX];
    struct timespec u_t0, u_t1;
    clock_gettime(CLOCK_MONOTONIC, &u_t0);
    for (int i = 0; i < N_TX; i++) {
        unloaded_cyc[i] = run_sla_tx(fd, buf, i);
    }
    clock_gettime(CLOCK_MONOTONIC, &u_t1);
    qsort(unloaded_cyc, N_TX, sizeof(uint64_t), cmp_u64);

    uint64_t unloaded_p50_us = cycles_to_us(unloaded_cyc[N_TX / 2], tsc_per_us);
    uint64_t unloaded_p99_us = cycles_to_us(unloaded_cyc[(N_TX * 99) / 100], tsc_per_us);
    uint64_t unloaded_max_us = cycles_to_us(unloaded_cyc[N_TX - 1], tsc_per_us);

    /* Phase B: 64 x 4 KiB reads under 2 CPU0-pinned nice(19) disk+CPU saturating workers */
    int ready_pfd[2];
    int res_pfd[2];
    if (pipe(ready_pfd) != 0 || pipe(res_pfd) != 0) {
        fprintf(stderr, "FAIL: pipe\n");
        free(buf);
        close(fd);
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    pid_t batch_pids[2];
    for (int b = 0; b < 2; b++) {
        pid_t pid = fork();
        if (pid < 0) {
            fprintf(stderr, "FAIL: fork\n");
            sync();
            reboot(RB_POWER_OFF);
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

            pin_to_cpu(0);
            if (nice(19) == -1 && errno != 0) {
                /* ignore if already clamped */
            }

            uint8_t *bbuf = aligned_alloc(4096, 4096);
            if (!bbuf) {
                _exit(20 + b);
            }
            memset(bbuf, 0x5A + b, 4096);

            char mark = 'B';
            if (write(ready_pfd[1], &mark, 1) != 1) {
                _exit(30 + b);
            }
            close(ready_pfd[1]);

            uint64_t ops = 0;
            volatile uint64_t acc = 0;
            off_t base_blk = (off_t)(16 + b * 16);
            while (!g_stop_batch) {
                off_t woff = (base_blk + (off_t)(ops & 15)) * 4096;
                ssize_t wn = pwrite(fd, bbuf, 4096, woff);
                if (wn == 4096) {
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
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
    }
    close(ready_pfd[0]);

    struct timespec warmup_ts = {0, 5000000L}; /* 5 ms */
    nanosleep(&warmup_ts, NULL);

    uint64_t loaded_cyc[N_TX];
    struct timespec l_t0, l_t1;
    clock_gettime(CLOCK_MONOTONIC, &l_t0);
    for (int i = 0; i < N_TX; i++) {
        loaded_cyc[i] = run_sla_tx(fd, buf, i);
    }
    clock_gettime(CLOCK_MONOTONIC, &l_t1);
    qsort(loaded_cyc, N_TX, sizeof(uint64_t), cmp_u64);

    for (int b = 0; b < 2; b++) {
        kill(batch_pids[b], SIGTERM);
    }

    uint64_t total_batch_ops = 0;
    for (int b = 0; b < 2; b++) {
        uint64_t ops = 0;
        if (read(res_pfd[0], &ops, sizeof(ops)) != (ssize_t)sizeof(ops)) {
            fprintf(stderr, "FAIL: read batch ops %d failed\n", b);
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
        total_batch_ops += ops;
    }
    close(res_pfd[0]);

    for (int b = 0; b < 2; b++) {
        int st = 0;
        if (waitpid(batch_pids[b], &st, 0) != batch_pids[b] || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "FAIL: batch child %d status=0x%x\n", b, st);
            sync();
            reboot(RB_POWER_OFF);
            return 1;
        }
    }

    uint64_t loaded_p50_us = cycles_to_us(loaded_cyc[N_TX / 2], tsc_per_us);
    uint64_t loaded_p99_us = cycles_to_us(loaded_cyc[(N_TX * 99) / 100], tsc_per_us);
    uint64_t loaded_max_us = cycles_to_us(loaded_cyc[N_TX - 1], tsc_per_us);

    free(buf);
    close(fd);

    uint64_t u_ms = (ts_ns(u_t1) - ts_ns(u_t0)) / 1000000ULL;
    uint64_t l_ms = (ts_ns(l_t1) - ts_ns(l_t0)) / 1000000ULL;

    printf("[linux_wlm_bench @ cpu 0] tsc_per_us=%.1f unloaded_ms=%llu loaded_ms=%llu "
           "unloaded_max=%lluus loaded_max=%lluus\n",
           tsc_per_us, (unsigned long long)u_ms, (unsigned long long)l_ms,
           (unsigned long long)unloaded_max_us, (unsigned long long)loaded_max_us);

    printf("LINUX_WLM_BENCH_PASS unloaded_p50_us=%llu unloaded_p99_us=%llu unloaded_max_us=%llu "
           "loaded_p50_us=%llu loaded_p99_us=%llu loaded_max_us=%llu batch_ops=%llu\n",
           (unsigned long long)unloaded_p50_us,
           (unsigned long long)unloaded_p99_us,
           (unsigned long long)unloaded_max_us,
           (unsigned long long)loaded_p50_us,
           (unsigned long long)loaded_p99_us,
           (unsigned long long)loaded_max_us,
           (unsigned long long)total_batch_ops);

    sync();
    reboot(RB_POWER_OFF);
    return 0;
}
