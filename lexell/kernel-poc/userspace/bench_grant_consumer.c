/* userspace/bench_grant_consumer.c
 * Gate 30: Dedicated Per-Grant Microsecond Microbenchmark (Core 0 consumer).
 * Receives 100 x 64 KiB SHARE_RO + 32 x 32 KiB MOVE zero-copy grants from Core 1,
 * touches/mutates live mapped bytes, releases each grant, and prints GRANT_BENCH_PASS.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/bench_grant_consumer.c -o build/bench_grant_consumer.elf
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE   452L
#define SYS_LEXELL_RECV_GRANT    453L
#define SYS_LEXELL_RELEASE_GRANT 454L

#define QOS_LATENCY_SLA          1L
#define QOS_BATCH_BG             3L

#define GRANT_MODE_SHARE_RO      0U
#define GRANT_MODE_MOVE          1U
#define EXPECTED_GRANT_VADDR     0x0000610000000000ULL

#define N_WARMUP                 4U
#define N_SHARE_RO               100U
#define N_MOVE                   32U
#define STATS_SEQ                9999U

struct GrantInfo {
    uint64_t userVaddr;
    uint32_t byteLen;
    uint32_t mode;
    uint32_t grantSeq;
    uint32_t pageCount;
    uint64_t reserved;
};

struct GrantBenchStats {
    uint64_t magic;
    uint64_t share_ro_64k_p50_us;
    uint64_t share_ro_64k_p99_us;
    uint64_t share_ro_64k_min_us;
    uint64_t share_ro_64k_avg_ns;
    uint64_t move_32k_p50_us;
    uint64_t move_32k_p99_us;
    uint64_t move_32k_min_us;
    uint64_t move_32k_avg_ns;
    uint64_t tsc_per_us_x10;
    uint32_t n_share_ro;
    uint32_t n_move;
};

static volatile sig_atomic_t g_stop_helper = 0;

static void on_sigterm(int sig) {
    (void)sig;
    g_stop_helper = 1;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    (void)syscall(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 0, 0);

    /* Keep Core 0 awake during the tight cross-core microbenchmark so SPSC grant
     * wakeups are not gated by the 1 ms idle APIC timer tick. */
    pid_t helper = fork();
    if (helper < 0) {
        fprintf(stderr, "FAIL: fork helper\n");
        return 1;
    }
    if (helper == 0) {
        struct sigaction sa;
        memset(&sa, 0, sizeof(sa));
        sa.sa_handler = on_sigterm;
        sa.sa_flags = SA_RESTART;
        sigaction(SIGTERM, &sa, NULL);
        (void)syscall(SYS_LEXELL_SET_ENCLAVE, QOS_BATCH_BG, 0, 0);
        while (!g_stop_helper) {
            sched_yield();
        }
        _exit(0);
    }

    uint32_t seq = 1U;
    uint32_t share_total = N_WARMUP + N_SHARE_RO;
    for (uint32_t i = 0; i < share_total; i++) {
        struct GrantInfo g;
        if (syscall(SYS_LEXELL_RECV_GRANT, (long)&g, 0) != 0) {
            fprintf(stderr, "FAIL: RECV_GRANT share_ro %u (errno=%d)\n", i, errno);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 2;
        }
        if (g.userVaddr != EXPECTED_GRANT_VADDR || g.byteLen != 65536U ||
            g.mode != GRANT_MODE_SHARE_RO || g.grantSeq != seq || g.pageCount != 16U) {
            fprintf(stderr, "FAIL: bad GrantInfo share_ro seq=%u got=%u len=%u mode=%u\n",
                    seq, g.grantSeq, g.byteLen, g.mode);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 3;
        }
        volatile const uint8_t *ro = (volatile const uint8_t *)(uintptr_t)g.userVaddr;
        uint8_t first = ro[0];
        uint8_t last  = ro[65535];
        if (first != 0xA0U || last != 0x5AU) {
            fprintf(stderr, "FAIL: share_ro data mismatch first=0x%02x last=0x%02x\n", first, last);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 4;
        }
        if (syscall(SYS_LEXELL_RELEASE_GRANT) != 0) {
            fprintf(stderr, "FAIL: RELEASE_GRANT share_ro %u\n", i);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 5;
        }
        seq++;
    }

    uint32_t move_total = N_WARMUP + N_MOVE;
    for (uint32_t i = 0; i < move_total; i++) {
        struct GrantInfo g;
        if (syscall(SYS_LEXELL_RECV_GRANT, (long)&g, 0) != 0) {
            fprintf(stderr, "FAIL: RECV_GRANT move %u (errno=%d)\n", i, errno);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 6;
        }
        if (g.userVaddr != EXPECTED_GRANT_VADDR || g.byteLen != 32768U ||
            g.mode != GRANT_MODE_MOVE || g.grantSeq != seq || g.pageCount != 8U) {
            fprintf(stderr, "FAIL: bad GrantInfo move seq=%u got=%u len=%u mode=%u\n",
                    seq, g.grantSeq, g.byteLen, g.mode);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 7;
        }
        volatile uint8_t *rw = (volatile uint8_t *)(uintptr_t)g.userVaddr;
        uint8_t exp_first = (uint8_t)(0x30U + (i & 0x3fU));
        uint8_t exp_last  = (uint8_t)(0xC0U ^ (i & 0x3fU));
        if (rw[0] != exp_first || rw[32767] != exp_last) {
            fprintf(stderr, "FAIL: move data mismatch iter=%u first=0x%02x(exp 0x%02x) last=0x%02x(exp 0x%02x)\n",
                    i, rw[0], exp_first, rw[32767], exp_last);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 8;
        }
        rw[0]     = (uint8_t)(exp_first ^ 0xffU);
        rw[32767] = (uint8_t)(exp_last ^ 0xffU);
        if (rw[0] != (uint8_t)(exp_first ^ 0xffU) || rw[32767] != (uint8_t)(exp_last ^ 0xffU)) {
            fprintf(stderr, "FAIL: move mutation readback failed iter=%u\n", i);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 9;
        }
        if (syscall(SYS_LEXELL_RELEASE_GRANT) != 0) {
            fprintf(stderr, "FAIL: RELEASE_GRANT move %u\n", i);
            kill(helper, SIGTERM);
            waitpid(helper, NULL, 0);
            return 10;
        }
        seq++;
    }

    /* Receive final stats grant from Core 1 */
    struct GrantInfo gst;
    if (syscall(SYS_LEXELL_RECV_GRANT, (long)&gst, 0) != 0 ||
        gst.grantSeq != STATS_SEQ || gst.byteLen != 4096U) {
        fprintf(stderr, "FAIL: RECV_GRANT stats failed\n");
        kill(helper, SIGTERM);
        waitpid(helper, NULL, 0);
        return 11;
    }
    struct GrantBenchStats stats;
    memcpy(&stats, (const void *)(uintptr_t)gst.userVaddr, sizeof(stats));
    (void)syscall(SYS_LEXELL_RELEASE_GRANT);

    kill(helper, SIGTERM);
    int st = 0;
    if (waitpid(helper, &st, 0) != helper || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: helper waitpid st=0x%x\n", st);
        return 12;
    }

    if (stats.magic != 0x4742454E43483330ULL) {
        fprintf(stderr, "FAIL: bad stats magic 0x%llx\n", (unsigned long long)stats.magic);
        return 13;
    }

    printf("[bench_grant @ core 0] tsc_per_us=%.1f n_share_ro=%u n_move=%u "
           "share_ro_min=%lluus share_ro_avg=%lluns move_min=%lluus move_avg=%lluns\n",
           (double)stats.tsc_per_us_x10 / 10.0,
           stats.n_share_ro, stats.n_move,
           (unsigned long long)stats.share_ro_64k_min_us,
           (unsigned long long)stats.share_ro_64k_avg_ns,
           (unsigned long long)stats.move_32k_min_us,
           (unsigned long long)stats.move_32k_avg_ns);

    printf("GRANT_BENCH_PASS share_ro_64k_p50_us=%llu share_ro_64k_p99_us=%llu "
           "share_ro_64k_min_us=%llu share_ro_64k_avg_ns=%llu "
           "move_32k_p50_us=%llu move_32k_p99_us=%llu "
           "move_32k_min_us=%llu move_32k_avg_ns=%llu copies=0\n",
           (unsigned long long)stats.share_ro_64k_p50_us,
           (unsigned long long)stats.share_ro_64k_p99_us,
           (unsigned long long)stats.share_ro_64k_min_us,
           (unsigned long long)stats.share_ro_64k_avg_ns,
           (unsigned long long)stats.move_32k_p50_us,
           (unsigned long long)stats.move_32k_p99_us,
           (unsigned long long)stats.move_32k_min_us,
           (unsigned long long)stats.move_32k_avg_ns);
    return 0;
}
