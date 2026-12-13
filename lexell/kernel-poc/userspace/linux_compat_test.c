/* userspace/linux_compat_test.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/linux_compat_test.c -o build/linux_compat_test.elf
 *
 * Exercises unmodified static musl-libc compatibility, Gate 4 (pwrite64/pread64 on /dev/vda),
 * real timespec nanosleep + clock_gettime, and Gate 2 (SSE/FPU preemption integrity with sibling
 * preempt_worker on Core 0).
 */
#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE

#include <errno.h>
#include <math.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[compat test @ core 0] FAIL: %s (errno=%d)\n", msg, errno);
    fflush(stdout);
    return 1;
}

static long long elapsed_ms(struct timespec t0, struct timespec t1) {
    long long ms = (long long)(t1.tv_sec - t0.tv_sec) * 1000LL +
                   (long long)(t1.tv_nsec - t0.tv_nsec) / 1000000LL;
    return ms < 0 ? 0 : ms;
}

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;

    /* 1. uname */
    struct utsname u;
    if (uname(&u) != 0) {
        return fail("uname failed");
    }
    if (strcmp(u.sysname, "LexellKernel") != 0 || strcmp(u.machine, "x86_64") != 0) {
        printf("[compat test @ core 0] FAIL: uname sysname=%s machine=%s\n", u.sysname, u.machine);
        fflush(stdout);
        return 1;
    }

    /* 2. getpid & gettid */
    pid_t pid = getpid();
    long tid = syscall(SYS_gettid);
    if (pid != 1 || tid != (long)pid) {
        printf("[compat test @ core 0] FAIL: pid=%d tid=%ld\n", (int)pid, tid);
        fflush(stdout);
        return 1;
    }

    /* 3. fstat(1), fstat(3), lseek(0) */
    struct stat st1, st3;
    if (fstat(1, &st1) != 0 || st1.st_blksize != 4096) {
        return fail("fstat(1) failed or st_blksize != 4096");
    }
    if (fstat(3, &st3) != 0 || st3.st_blksize != 4096) {
        return fail("fstat(3) failed or st_blksize != 4096");
    }
    errno = 0;
    if (lseek(0, 0, SEEK_CUR) != (off_t)-1 || errno != ESPIPE) {
        return fail("lseek(0, 0, SEEK_CUR) did not return -1/ESPIPE");
    }

    /* 4. getrandom */
    unsigned char rnd[64];
    memset(rnd, 0, sizeof(rnd));
    ssize_t gr = getrandom(rnd, sizeof(rnd), 0);
    if (gr != (ssize_t)sizeof(rnd)) {
        return fail("getrandom returned unexpected byte count");
    }
    int nonzero = 0;
    for (size_t i = 0; i < sizeof(rnd); i++) {
        if (rnd[i] != 0) {
            nonzero = 1;
            break;
        }
    }
    if (!nonzero) {
        return fail("getrandom returned all zeroes");
    }

    /* 5. malloc / calloc / realloc / free (small 1 KiB + large 256 KiB mmap-backed) */
    unsigned char *small = malloc(1024);
    if (!small) {
        return fail("malloc(1024) failed");
    }
    for (size_t i = 0; i < 1024; i++) {
        small[i] = (unsigned char)((i * 37 + 11) & 0xff);
    }
    small = realloc(small, 2048);
    if (!small) {
        return fail("realloc(1024 -> 2048) failed");
    }
    for (size_t i = 0; i < 1024; i++) {
        if (small[i] != (unsigned char)((i * 37 + 11) & 0xff)) {
            free(small);
            return fail("realloc corrupted existing prefix");
        }
    }
    for (size_t i = 1024; i < 2048; i++) {
        small[i] = (unsigned char)((i * 19 + 3) & 0xff);
    }
    for (size_t i = 1024; i < 2048; i++) {
        if (small[i] != (unsigned char)((i * 19 + 3) & 0xff)) {
            free(small);
            return fail("realloc suffix verification failed");
        }
    }
    free(small);

    unsigned char *cz = calloc(256, 4);
    if (!cz) {
        return fail("calloc(256, 4) failed");
    }
    for (size_t i = 0; i < 1024; i++) {
        if (cz[i] != 0) {
            free(cz);
            return fail("calloc(256, 4) not zero-initialized");
        }
        cz[i] = (unsigned char)(i ^ 0x55);
    }
    for (size_t i = 0; i < 1024; i++) {
        if (cz[i] != (unsigned char)(i ^ 0x55)) {
            free(cz);
            return fail("calloc pattern verification failed");
        }
    }
    free(cz);

    const size_t big_sz = 256 * 1024;
    unsigned char *big = malloc(big_sz);
    if (!big) {
        return fail("malloc(256 KiB) failed");
    }
    for (size_t i = 0; i < big_sz; i++) {
        big[i] = (unsigned char)((i * 73 + 0x29) & 0xff);
    }
    for (size_t i = 0; i < big_sz; i++) {
        if (big[i] != (unsigned char)((i * 73 + 0x29) & 0xff)) {
            free(big);
            return fail("256 KiB malloc pattern verification failed");
        }
    }
    free(big);

    /* 6. Gate 4: pwrite64 + pread64 on fd = 3 (/dev/vda) */
    unsigned char *wbuf = aligned_alloc(4096, 4096);
    unsigned char *rbuf = aligned_alloc(4096, 4096);
    if (!wbuf || !rbuf || (((uintptr_t)wbuf & 0xfff) != 0) || (((uintptr_t)rbuf & 0xfff) != 0)) {
        free(wbuf);
        free(rbuf);
        return fail("aligned_alloc(4096, 4096) failed");
    }

    memset(rbuf, 0, 4096);
    ssize_t rn = pread64(3, rbuf, 4096, 0);
    if (rn != 4096) {
        free(wbuf);
        free(rbuf);
        return fail("pread64(3, sector 0) failed");
    }
    const char *hdr = "lexell shared-nothing single-stack kernel line test";
    if (memcmp(rbuf, hdr, strlen(hdr)) != 0) {
        free(wbuf);
        free(rbuf);
        return fail("sector 0 header mismatch");
    }

    for (size_t i = 0; i < 4096; i++) {
        wbuf[i] = (unsigned char)((i * 131 + 0x5a) & 0xff);
    }
    ssize_t wn = pwrite64(3, wbuf, 4096, 65536);
    if (wn != 4096) {
        free(wbuf);
        free(rbuf);
        return fail("pwrite64(3, offset 65536) failed");
    }

    memset(rbuf, 0, 4096);
    rn = pread64(3, rbuf, 4096, 65536);
    if (rn != 4096 || memcmp(rbuf, wbuf, 4096) != 0) {
        free(wbuf);
        free(rbuf);
        return fail("pread64(3, offset 65536) bit-for-bit verification failed");
    }

    for (int iter = 0; iter < 8; iter++) {
        sched_yield();
        memset(rbuf, 0, 4096);
        rn = pread64(3, rbuf, 4096, 65536);
        if (rn != 4096 || memcmp(rbuf, wbuf, 4096) != 0) {
            free(wbuf);
            free(rbuf);
            return fail("repeated pread64 after sched_yield failed");
        }
    }
    free(wbuf);
    free(rbuf);

    /* 7. Real timespec nanosleep + clock_gettime */
    struct timespec t0, t1;
    if (clock_gettime(CLOCK_MONOTONIC, &t0) != 0) {
        return fail("clock_gettime(t0) failed");
    }
    struct timespec req = {0, 15000000L}; /* 15 ms */
    if (nanosleep(&req, NULL) != 0) {
        return fail("nanosleep(15 ms) failed");
    }
    if (clock_gettime(CLOCK_MONOTONIC, &t1) != 0) {
        return fail("clock_gettime(t1) failed");
    }
    if (elapsed_ms(t0, t1) < 10) {
        printf("[compat test @ core 0] FAIL: nanosleep elapsed=%lld ms (< 10 ms)\n", elapsed_ms(t0, t1));
        fflush(stdout);
        return 1;
    }

    /* 8. SSE/FPU preemption integrity loop (~20+ ms across 1 ms timer preemptions) */
    struct timespec s0, s1;
    clock_gettime(CLOCK_MONOTONIC, &s0);

    volatile int rounds = 1500;
    volatile int inner  = 10000;
    volatile double m0 = 1.0, m1 = 2.0, m2 = 3.0, m3 = 0.5;
    double a = 0.0, b = 0.0, c = 0.0, d = 0.0;

    for (int r = 0; r < rounds; r++) {
        for (int i = 1; i <= inner; i++) {
            double x = (double)i;
            a += x * m0;
            b += x * m1;
            c += (x + 1.0) * m2;
            d += x * m3;
            __asm__ volatile("" : "+x"(a), "+x"(b), "+x"(c), "+x"(d));
        }
    }
    clock_gettime(CLOCK_MONOTONIC, &s1);

    double round_sum = (double)inner * (double)(inner + 1) * 0.5;
    double exp_a = (double)rounds * round_sum * 1.0;
    double exp_b = (double)rounds * round_sum * 2.0;
    double exp_c = (double)rounds * (round_sum + (double)inner) * 3.0;
    double exp_d = (double)rounds * round_sum * 0.5;

    if (fabs(a - exp_a) > 1e-9 || fabs(b - exp_b) > 1e-9 ||
        fabs(c - exp_c) > 1e-9 || fabs(d - exp_d) > 1e-9) {
        printf("[compat test @ core 0] FAIL: SSE corruption! got=(%.1f, %.1f, %.1f, %.1f) exp=(%.1f, %.1f, %.1f, %.1f)\n",
               a, b, c, d, exp_a, exp_b, exp_c, exp_d);
        fflush(stdout);
        return 1;
    }

    printf("[compat test @ core 0] SSE loop verified (elapsed=%lld ms)\n", elapsed_ms(s0, s1));
    printf("[compat test @ core 0] ALL LINUX COMPAT + PWRITE64/PREAD64 + SSE CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}
