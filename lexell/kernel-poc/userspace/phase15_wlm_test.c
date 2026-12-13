#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE
#include <errno.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE 452
#define QOS_LATENCY_SLA        1
#define QOS_BATCH_BG           3

static long long elapsed_ms(struct timespec a, struct timespec b) {
    return (long long)(b.tv_sec - a.tv_sec) * 1000LL +
           (long long)(b.tv_nsec - a.tv_nsec) / 1000000LL;
}

static void die(const char *msg) {
    fprintf(stderr, "FAIL: %s (errno=%d)\n", msg, errno);
    exit(1);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[phase15_wlm @ core 0] starting Phase B Milestone B1 WLM SLA test...\n");

    /* 1. Verify SYS_LEXELL_SET_ENCLAVE (452) validation */
    errno = 0;
    long r0 = syscall(SYS_LEXELL_SET_ENCLAVE, 0, 0, 0);
    if (r0 != -1 || errno != EINVAL) {
        fprintf(stderr, "FAIL: syscall(452, 0, 0, 0) expected -1/EINVAL, got %ld errno=%d\n", r0, errno);
        return 1;
    }
    errno = 0;
    long r4 = syscall(SYS_LEXELL_SET_ENCLAVE, 4, 0, 0);
    if (r4 != -1 || errno != EINVAL) {
        fprintf(stderr, "FAIL: syscall(452, 4, 0, 0) expected -1/EINVAL, got %ld errno=%d\n", r4, errno);
        return 1;
    }
    printf("[phase15_wlm @ core 0] PASS: SYS_LEXELL_SET_ENCLAVE rejects invalid qosClass with -EINVAL\n");

    /* 2. Spawn 2 QOS_BATCH_BG CPU spin children */
    int ready_pfd[2];
    if (pipe(ready_pfd) != 0) {
        die("pipe");
    }

    pid_t batch_pids[2];
    for (int b = 0; b < 2; b++) {
        pid_t pid = fork();
        if (pid < 0) {
            die("fork batch");
        }
        if (pid == 0) {
            close(ready_pfd[0]);
            if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0, 0) != 0) {
                _exit(10 + b);
            }
            char mark = 'B';
            if (write(ready_pfd[1], &mark, 1) != 1) {
                _exit(20 + b);
            }
            close(ready_pfd[1]);

            struct timespec t0, now;
            clock_gettime(CLOCK_MONOTONIC, &t0);
            volatile uint64_t acc = 0;
            for (;;) {
                for (int k = 0; k < 100000; k++) {
                    acc += (uint64_t)k;
                }
                clock_gettime(CLOCK_MONOTONIC, &now);
                if (elapsed_ms(t0, now) >= 220) {
                    break;
                }
            }
            (void)acc;
            _exit(0);
        }
        batch_pids[b] = pid;
    }
    close(ready_pfd[1]);
    for (int b = 0; b < 2; b++) {
        char ch = 0;
        if (read(ready_pfd[0], &ch, 1) != 1 || ch != 'B') {
            die("batch ready read");
        }
    }
    close(ready_pfd[0]);

    /* 3. Spawn 1 QOS_LATENCY_SLA child doing 20 yield/sleep + pread64(fd=3) iterations */
    int sla_pfd[2];
    if (pipe(sla_pfd) != 0) {
        die("pipe sla");
    }
    pid_t sla_pid = fork();
    if (sla_pid < 0) {
        die("fork sla");
    }
    if (sla_pid == 0) {
        close(sla_pfd[0]);
        if (syscall(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 5, 0) != 0) {
            _exit(30);
        }
        unsigned char *buf = aligned_alloc(4096, 4096);
        if (!buf) {
            _exit(31);
        }
        struct timespec t0, t1;
        clock_gettime(CLOCK_MONOTONIC, &t0);

        for (int iter = 0; iter < 20; iter++) {
            struct timespec req = {0, 1000000L}; /* 1 ms */
            if (nanosleep(&req, NULL) != 0) {
                free(buf);
                _exit(32);
            }
            memset(buf, 0, 4096);
            ssize_t rn = pread64(3, buf, 4096, 0);
            if (rn != 4096 || buf[0] != 'L') {
                free(buf);
                _exit(33);
            }
            sched_yield();
        }
        clock_gettime(CLOCK_MONOTONIC, &t1);
        long long ms = elapsed_ms(t0, t1);
        free(buf);
        if (write(sla_pfd[1], &ms, sizeof(ms)) != (ssize_t)sizeof(ms)) {
            _exit(34);
        }
        close(sla_pfd[1]);
        _exit(0);
    }
    close(sla_pfd[1]);

    long long sla_ms = -1;
    if (read(sla_pfd[0], &sla_ms, sizeof(sla_ms)) != (ssize_t)sizeof(sla_ms)) {
        die("read sla_ms");
    }
    close(sla_pfd[0]);

    int st_sla = 0;
    if (waitpid(sla_pid, &st_sla, 0) != sla_pid || !WIFEXITED(st_sla) || WEXITSTATUS(st_sla) != 0) {
        fprintf(stderr, "FAIL: SLA child failed status=0x%x\n", st_sla);
        return 1;
    }
    if (sla_ms < 10 || sla_ms > 200) {
        fprintf(stderr, "FAIL: SLA child latency out of bounds: %lld ms\n", sla_ms);
        return 1;
    }

    for (int b = 0; b < 2; b++) {
        int st_b = 0;
        if (waitpid(batch_pids[b], &st_b, 0) != batch_pids[b] ||
            !WIFEXITED(st_b) || WEXITSTATUS(st_b) != 0) {
            fprintf(stderr, "FAIL: batch child %d failed status=0x%x\n", b, st_b);
            return 1;
        }
    }

    printf("[phase15_wlm @ core 0] PASS: SLA child completed 20 sleep+pread64+yield iters in %lld ms; 2 batch spinners finished with 0 starvation\n",
           sla_ms);
    printf("WLM_SLA_PASS\n");
    return 0;
}
