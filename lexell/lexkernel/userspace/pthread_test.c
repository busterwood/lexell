/* userspace/pthread_test.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/pthread_test.c -o build/pthread_test.elf
 *
 * Exercises Gate 11 on live 4-core KVM (-smp 4):
 *   - 6 POSIX pthreads distributed across all 4 cores (Cores 0..3)
 *   - Phase 1: pthread_cond_wait + pthread_cond_broadcast start gate
 *            (FUTEX_WAIT + FUTEX_REQUEUE + FUTEX_WAKE across cores)
 *   - Phase 2: 6 * 2,000 = 12,000 mutex-protected shared_counter increments
 *            + per-thread SSE double-precision checksums across context switches
 *   - Phase 3: pthread_join on all 6 threads (CLONE_CHILD_CLEARTID + SYS_EXIT
 *            futex wake + munmap targeted SPSC TLB shootdowns)
 */
#include <math.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>

#define NUM_THREADS 6
#define ITERS_PER_THREAD 2000

static pthread_mutex_t g_gate_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_ready_cv = PTHREAD_COND_INITIALIZER;
static pthread_cond_t g_start_cv = PTHREAD_COND_INITIALIZER;
static int g_ready_count = 0;
static int g_go = 0;

static pthread_mutex_t g_counter_lock = PTHREAD_MUTEX_INITIALIZER;
static volatile long g_shared_counter = 0;

struct worker_arg {
    int idx;
    double sse_checksum;
};

static double compute_expected_sse(int idx) {
    double acc = 1.0 + (double)idx * 0.25;
    for (int i = 0; i < ITERS_PER_THREAD; i++) {
        acc = acc * 1.0001 + 0.0003 * (double)((i & 7) + 1);
    }
    return acc;
}

static void *worker_fn(void *raw) {
    struct worker_arg *arg = (struct worker_arg *)raw;
    int idx = arg->idx;

    /* Phase 1: Wait on pthread_cond_t start gate */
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

    /* Phase 2: 2,000 mutex-protected increments + SSE double-precision checksum */
    double acc = 1.0 + (double)idx * 0.25;
    for (int i = 0; i < ITERS_PER_THREAD; i++) {
        if (pthread_mutex_lock(&g_counter_lock) != 0) {
            return (void *)3;
        }
        g_shared_counter++;
        pthread_mutex_unlock(&g_counter_lock);
        acc = acc * 1.0001 + 0.0003 * (double)((i & 7) + 1);
    }

    arg->sse_checksum = acc;
    return NULL;
}

int main(void) {
    pthread_t threads[NUM_THREADS];
    struct worker_arg args[NUM_THREADS];

    for (int i = 0; i < NUM_THREADS; i++) {
        args[i].idx = i;
        args[i].sse_checksum = 0.0;
        if (pthread_create(&threads[i], NULL, worker_fn, &args[i]) != 0) {
            printf("[pthread test @ 4-core] FAIL: pthread_create(%d) failed\n", i);
            fflush(stdout);
            return 1;
        }
    }

    if (pthread_mutex_lock(&g_gate_lock) != 0) {
        return 1;
    }
    while (g_ready_count < NUM_THREADS) {
        pthread_cond_wait(&g_ready_cv, &g_gate_lock);
    }
    /* Deterministic live 4-core targeted TLB shootdown while all 6 AP threads share CR3 */
    void *tlb_probe = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (tlb_probe == MAP_FAILED) {
        return 1;
    }
    *(volatile uint64_t *)tlb_probe = 0x544c4253484f4f54ULL;
    if (munmap(tlb_probe, 4096) != 0) {
        return 1;
    }
    g_go = 1;
    pthread_cond_broadcast(&g_start_cv);
    pthread_mutex_unlock(&g_gate_lock);

    for (int i = 0; i < NUM_THREADS; i++) {
        void *ret = NULL;
        if (pthread_join(threads[i], &ret) != 0 || ret != NULL) {
            printf("[pthread test @ 4-core] FAIL: pthread_join(%d) failed (ret=%p)\n", i, ret);
            fflush(stdout);
            return 1;
        }
    }

    if (g_shared_counter != NUM_THREADS * ITERS_PER_THREAD) {
        printf("[pthread test @ 4-core] FAIL: counter=%ld != %d\n",
               g_shared_counter, NUM_THREADS * ITERS_PER_THREAD);
        fflush(stdout);
        return 1;
    }

    for (int i = 0; i < NUM_THREADS; i++) {
        double expected = compute_expected_sse(i);
        double diff = fabs(args[i].sse_checksum - expected);
        if (diff > 1e-9) {
            printf("[pthread test @ 4-core] FAIL: thread %d SSE checksum mismatch (diff=%g)\n",
                   i, diff);
            fflush(stdout);
            return 1;
        }
    }

    printf("[pthread test @ 4-core] ALL GATE 11 PTHREAD CHECKS PASSED (6 threads, counter=%ld, SSE ok)!\n",
           g_shared_counter);
    fflush(stdout);
    return 0;
}
