/* userspace/bench_ext4.c
 * Suite 6: Persistent ext4 Durability Benchmark (Ring-3 lexfsd vs. Linux 7.3.6 Ring-0 ext4).
 * Single static musl binary booted identically on both OSes (-smp 2 -m 512M) on an
 * identical 16 MiB mke2fs -t ext4 -b 4096 disk image mounted at /mnt.
 *
 *   6A: Create + 4 KiB write + fsync + close (32 files) -> P50 us, P99 us
 *   6B: 1 MiB sequential write + fsync + 1 MiB sequential read -> write ms, read ms
 *   6C: stat + unlink (32 files) -> P50 us, P99 us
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
#include <time.h>
#include <unistd.h>

#define N_SMALL_FILES 32U
#define SMALL_SIZE    4096U
#define ONE_MIB       (1024U * 1024U)
#define IO_CHUNK      65536U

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

static void init_linux_guest_env(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mkdir("/mnt", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
}

static int exit_guest(int is_linux, int rc) {
    fflush(stdout);
    fflush(stderr);
    if (is_linux) {
        umount("/mnt");
        sync();
        reboot(RB_POWER_OFF);
    }
    return rc;
}

static int write_full(int fd, const uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        size_t chunk = len - off;
        if (chunk > IO_CHUNK) chunk = IO_CHUNK;
        ssize_t n = write(fd, buf + off, chunk);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int read_full(int fd, uint8_t *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        size_t chunk = len - off;
        if (chunk > IO_CHUNK) chunk = IO_CHUNK;
        ssize_t n = read(fd, buf + off, chunk);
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
        int mounted = 0;
        for (int i = 0; i < 200; i++) {
            if (mount("/dev/vda", "/mnt", "ext4", 0, NULL) == 0) {
                mounted = 1;
                break;
            }
            usleep(10000);
        }
        if (!mounted) {
            fprintf(stderr, "FAIL: mount /dev/vda on /mnt errno=%d (%s)\n", errno, strerror(errno));
            return exit_guest(is_linux, 1);
        }
    } else {
        struct stat st;
        int ready = 0;
        for (int i = 0; i < 400; i++) {
            if (stat("/mnt", &st) == 0) {
                ready = 1;
                break;
            }
            usleep(10000);
        }
        if (!ready) {
            fprintf(stderr, "FAIL: timeout waiting for lexfsd /mnt errno=%d\n", errno);
            return exit_guest(is_linux, 1);
        }
    }

    double tsc_per_us = calibrate_tsc_per_us();
    const char *os_name = is_linux ? "linux" : "lexkernel";

    uint8_t small_buf[SMALL_SIZE];
    for (uint32_t i = 0; i < SMALL_SIZE; i++) {
        small_buf[i] = (uint8_t)((i * 17U + 3U) & 0xffU);
    }

    /* --- 6A: Create + 4 KiB write + fsync + close (32 files) --- */
    uint64_t cwrite_cyc[N_SMALL_FILES];
    char path[64];
    for (uint32_t i = 0; i < N_SMALL_FILES; i++) {
        snprintf(path, sizeof(path), "/mnt/f_%02u.bin", i);
        uint64_t t0 = rdtsc_ordered();
        int fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 0644);
        if (fd < 0) {
            fprintf(stderr, "FAIL: 6A open %s errno=%d\n", path, errno);
            return exit_guest(is_linux, 1);
        }
        if (write_full(fd, small_buf, SMALL_SIZE) != 0) {
            fprintf(stderr, "FAIL: 6A write %s errno=%d\n", path, errno);
            close(fd);
            return exit_guest(is_linux, 1);
        }
        if (fsync(fd) != 0) {
            fprintf(stderr, "FAIL: 6A fsync %s errno=%d\n", path, errno);
            close(fd);
            return exit_guest(is_linux, 1);
        }
        close(fd);
        uint64_t t1 = rdtsc_ordered();
        cwrite_cyc[i] = t1 - t0;
    }
    qsort(cwrite_cyc, N_SMALL_FILES, sizeof(uint64_t), cmp_u64);
    uint64_t cwrite_p50_us = cycles_to_us(cwrite_cyc[N_SMALL_FILES / 2U], tsc_per_us);
    uint64_t cwrite_p99_us = cycles_to_us(cwrite_cyc[(N_SMALL_FILES * 99U) / 100U], tsc_per_us);

    /* --- 6B: 1 MiB sequential write + fsync + 1 MiB sequential read --- */
    uint8_t *wbuf = malloc(ONE_MIB);
    uint8_t *rbuf = malloc(ONE_MIB);
    if (!wbuf || !rbuf) {
        fprintf(stderr, "FAIL: malloc 1 MiB\n");
        return exit_guest(is_linux, 1);
    }
    for (uint32_t i = 0; i < ONE_MIB; i++) {
        wbuf[i] = (uint8_t)((i * 131U + (i >> 8)) & 0xffU);
    }

    uint64_t tw0 = rdtsc_ordered();
    int sfd = open("/mnt/seq_1m.bin", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (sfd < 0 || write_full(sfd, wbuf, ONE_MIB) != 0 || fsync(sfd) != 0) {
        fprintf(stderr, "FAIL: 6B seq write errno=%d\n", errno);
        if (sfd >= 0) close(sfd);
        return exit_guest(is_linux, 1);
    }
    close(sfd);
    uint64_t tw1 = rdtsc_ordered();

    uint64_t tr0 = rdtsc_ordered();
    sfd = open("/mnt/seq_1m.bin", O_RDONLY);
    if (sfd < 0 || read_full(sfd, rbuf, ONE_MIB) != 0) {
        fprintf(stderr, "FAIL: 6B seq read errno=%d\n", errno);
        if (sfd >= 0) close(sfd);
        return exit_guest(is_linux, 1);
    }
    close(sfd);
    uint64_t tr1 = rdtsc_ordered();

    if (memcmp(wbuf, rbuf, ONE_MIB) != 0) {
        fprintf(stderr, "FAIL: 6B 1 MiB verify mismatch\n");
        return exit_guest(is_linux, 1);
    }
    free(wbuf);
    free(rbuf);

    uint64_t seq_write_us = cycles_to_us(tw1 - tw0, tsc_per_us);
    uint64_t seq_read_us  = cycles_to_us(tr1 - tr0, tsc_per_us);
    double seq_write_ms = (double)(tw1 - tw0) / (tsc_per_us * 1000.0);
    double seq_read_ms  = (double)(tr1 - tr0) / (tsc_per_us * 1000.0);

    /* --- 6C: stat + unlink (32 files) --- */
    uint64_t sunlink_cyc[N_SMALL_FILES];
    for (uint32_t i = 0; i < N_SMALL_FILES; i++) {
        snprintf(path, sizeof(path), "/mnt/f_%02u.bin", i);
        struct stat st;
        uint64_t t0 = rdtsc_ordered();
        if (stat(path, &st) != 0 || st.st_size != SMALL_SIZE) {
            fprintf(stderr, "FAIL: 6C stat %s errno=%d size=%lld\n", path, errno, (long long)st.st_size);
            return exit_guest(is_linux, 1);
        }
        if (unlink(path) != 0) {
            fprintf(stderr, "FAIL: 6C unlink %s errno=%d\n", path, errno);
            return exit_guest(is_linux, 1);
        }
        uint64_t t1 = rdtsc_ordered();
        sunlink_cyc[i] = t1 - t0;
    }
    (void)unlink("/mnt/seq_1m.bin");

    qsort(sunlink_cyc, N_SMALL_FILES, sizeof(uint64_t), cmp_u64);
    uint64_t sunlink_p50_us = cycles_to_us(sunlink_cyc[N_SMALL_FILES / 2U], tsc_per_us);
    uint64_t sunlink_p99_us = cycles_to_us(sunlink_cyc[(N_SMALL_FILES * 99U) / 100U], tsc_per_us);

    printf(
        "BENCH_S6 os=%s tsc_per_us=%.2f "
        "cwrite_p50_us=%llu cwrite_p99_us=%llu "
        "seq_write_us=%llu seq_write_ms=%.2f seq_read_us=%llu seq_read_ms=%.2f "
        "sunlink_p50_us=%llu sunlink_p99_us=%llu\n",
        os_name,
        tsc_per_us,
        (unsigned long long)cwrite_p50_us,
        (unsigned long long)cwrite_p99_us,
        (unsigned long long)seq_write_us,
        seq_write_ms,
        (unsigned long long)seq_read_us,
        seq_read_ms,
        (unsigned long long)sunlink_p50_us,
        (unsigned long long)sunlink_p99_us
    );

    return exit_guest(is_linux, 0);
}
