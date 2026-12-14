/* userspace/bench_bb_pipeline.c
 * Suite 8A: Real lexell/busybox shell pipeline benchmark (LexKernel vs. Linux 7.3.6).
 * Times 20 iterations of `/bin/sh -c "cat /data.txt | grep needle | wc -l"`.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define N_WARMUP 2
#define N_ITERS  20

static char *const BB_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    "LXL_URING=0",
    "LXL_HELPERS=0",
    NULL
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

static int run_cmd_capture(char *const argv[], char *out, size_t cap) {
    int pfd[2];
    if (pipe(pfd) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) {
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        if (dup2(pfd[1], STDOUT_FILENO) < 0) _exit(126);
        close(pfd[1]);
        execve(argv[0], argv, BB_ENVP);
        _exit(127);
    }
    close(pfd[1]);
    size_t tot = 0;
    while (tot + 1 < cap) {
        ssize_t n = read(pfd[0], out + tot, cap - 1 - tot);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        tot += (size_t)n;
    }
    out[tot] = '\0';
    close(pfd[0]);
    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) return -1;
    return (int)tot;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname u;
    memset(&u, 0, sizeof(u));
    (void)uname(&u);
    int is_linux = (strcmp(u.sysname, "Linux") == 0);

    if (is_linux) {
        mkdir("/proc", 0755);
        mkdir("/sys", 0755);
        mkdir("/dev", 0755);
        mkdir("/tmp", 0777);
        mount("proc", "/proc", "proc", 0, NULL);
        mount("sysfs", "/sys", "sysfs", 0, NULL);
        mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    }

    double tsc_per_us = calibrate_tsc_per_us();

    char buf[256];
    char *const inst_argv[] = { "/bin/busybox", "--install", "-s", "/bin", NULL };
    if (run_cmd_capture(inst_argv, buf, sizeof(buf)) < 0) {
        fprintf(stderr, "FAIL: busybox --install -s /bin\n");
        if (is_linux) { sync(); reboot(RB_POWER_OFF); }
        return 1;
    }

    int dfd = open("/data.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (dfd < 0) {
        fprintf(stderr, "FAIL: create /data.txt errno=%d\n", errno);
        if (is_linux) { sync(); reboot(RB_POWER_OFF); }
        return 2;
    }
    for (int i = 0; i < 500; i++) {
        char line[64];
        int len = (i % 10 == 0)
            ? snprintf(line, sizeof(line), "row=%04d status=needle payload=lexell\n", i)
            : snprintf(line, sizeof(line), "row=%04d status=haystack payload=other\n", i);
        if (write(dfd, line, (size_t)len) != len) {
            close(dfd);
            if (is_linux) { sync(); reboot(RB_POWER_OFF); }
            return 2;
        }
    }
    close(dfd);

    char *const pipe_argv[] = { "/bin/sh", "-c", "cat /data.txt | grep needle | wc -l", NULL };
    for (int i = 0; i < N_WARMUP; i++) {
        if (run_cmd_capture(pipe_argv, buf, sizeof(buf)) < 0 || atoi(buf) != 50) {
            fprintf(stderr, "FAIL: warmup pipeline out=%s\n", buf);
            if (is_linux) { sync(); reboot(RB_POWER_OFF); }
            return 3;
        }
    }

    uint64_t cyc[N_ITERS];
    for (int i = 0; i < N_ITERS; i++) {
        uint64_t t0 = rdtsc_ordered();
        int n = run_cmd_capture(pipe_argv, buf, sizeof(buf));
        uint64_t t1 = rdtsc_ordered();
        if (n < 0 || atoi(buf) != 50) {
            fprintf(stderr, "FAIL: iter %d pipeline out=%s\n", i, buf);
            if (is_linux) { sync(); reboot(RB_POWER_OFF); }
            return 4;
        }
        cyc[i] = t1 - t0;
    }

    qsort(cyc, N_ITERS, sizeof(uint64_t), cmp_u64);
    uint64_t p50_us = cycles_to_us(cyc[N_ITERS / 2], tsc_per_us);
    uint64_t p99_us = cycles_to_us(cyc[(N_ITERS * 99) / 100], tsc_per_us);

    printf(
        "BENCH_S8A os=%s iters=%d p50_us=%llu p99_us=%llu p50_ms=%.2f p99_ms=%.2f\n",
        is_linux ? "linux" : "lexkernel",
        N_ITERS,
        (unsigned long long)p50_us,
        (unsigned long long)p99_us,
        (double)p50_us / 1000.0,
        (double)p99_us / 1000.0
    );

    if (is_linux) {
        fflush(stdout);
        struct timespec end_ts = {0, 20000000L};
        nanosleep(&end_ts, NULL);
        sync();
        reboot(RB_POWER_OFF);
    }
    return 0;
}
