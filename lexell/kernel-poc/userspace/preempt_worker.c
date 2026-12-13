/* userspace/preempt_worker.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/preempt_worker.c -o build/preempt_worker.elf
 *
 * Loaded as mod2 onto Core 0 TCB slot 1 alongside linux_compat_test.elf on slot 0.
 * Exercises preemptive 1 ms timer switching, cooperative sched_yield(), and lazy
 * fxsave64/fxrstor64 SSE register isolation across sibling tasks on Core 0.
 */
#define _GNU_SOURCE

#include <math.h>
#include <sched.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;

    pid_t pid = getpid();
    if (pid != 2) {
        printf("[preempt worker @ core 0] FAIL: expected pid=2, got pid=%d\n", (int)pid);
        fflush(stdout);
        return 1;
    }

    struct timespec t0, t1;
    if (clock_gettime(CLOCK_MONOTONIC, &t0) != 0) {
        printf("[preempt worker @ core 0] FAIL: clock_gettime(t0) failed\n");
        fflush(stdout);
        return 1;
    }

    volatile int rounds = 2500;
    volatile int inner  = 10000;
    volatile double k0 = 5.0, k1 = 7.0, k2 = 11.0, k3 = 13.0;
    double s0 = 0.0, s1 = 0.0, s2 = 0.0, s3 = 0.0;

    for (int r = 0; r < rounds; r++) {
        for (int i = 1; i <= inner; i++) {
            double x = (double)i;
            s0 += x * k0;
            s1 += (x + 1.0) * k1;
            s2 += x * k2;
            s3 += (x + 2.0) * k3;
            __asm__ volatile("" : "+x"(s0), "+x"(s1), "+x"(s2), "+x"(s3));
        }
        if ((r % 50) == 49) {
            sched_yield();
        }
    }

    if (clock_gettime(CLOCK_MONOTONIC, &t1) != 0) {
        printf("[preempt worker @ core 0] FAIL: clock_gettime(t1) failed\n");
        fflush(stdout);
        return 1;
    }

    long long elapsed_ms = (long long)(t1.tv_sec - t0.tv_sec) * 1000LL +
                           (long long)(t1.tv_nsec - t0.tv_nsec) / 1000000LL;
    if (elapsed_ms <= 0) {
        printf("[preempt worker @ core 0] FAIL: monotonic clock did not advance (elapsed=%lld ms)\n",
               elapsed_ms);
        fflush(stdout);
        return 1;
    }

    double round_sum = (double)inner * (double)(inner + 1) * 0.5;
    double exp0 = (double)rounds * round_sum * 5.0;
    double exp1 = (double)rounds * (round_sum + (double)inner) * 7.0;
    double exp2 = (double)rounds * round_sum * 11.0;
    double exp3 = (double)rounds * (round_sum + 2.0 * (double)inner) * 13.0;

    if (fabs(s0 - exp0) > 1e-9 || fabs(s1 - exp1) > 1e-9 ||
        fabs(s2 - exp2) > 1e-9 || fabs(s3 - exp3) > 1e-9) {
        printf("[preempt worker @ core 0] FAIL: SSE corruption! got=(%.1f, %.1f, %.1f, %.1f) exp=(%.1f, %.1f, %.1f, %.1f)\n",
               s0, s1, s2, s3, exp0, exp1, exp2, exp3);
        fflush(stdout);
        return 1;
    }

    printf("[preempt worker @ core 0] pid=%d SSE/preempt loop PASSED (elapsed=%llu ms)\n",
           (int)pid, (unsigned long long)elapsed_ms);
    fflush(stdout);
    return 0;
}
