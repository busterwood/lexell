/* userspace/phase20_smp8_test.c
 * Gate 25A: Live 8-core SMP (-smp 8) musl pthreads + futex + targeted TLB shootdowns
 */
#define _GNU_SOURCE
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>

#define NUM_THREADS 12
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
    cpu_set_t set;
    CPU_ZERO(&set);
    if (sched_getaffinity(0, sizeof(set), &set) != 0) {
        printf("[phase20_smp8] FAIL: sched_getaffinity failed\n");
        return 1;
    }
    int ncpus = CPU_COUNT(&set);
    if (ncpus != 8) {
        printf("[phase20_smp8] FAIL: expected 8 CPUs in affinity mask, got %d\n", ncpus);
        return 1;
    }

    pthread_t threads[NUM_THREADS];
    struct worker_arg args[NUM_THREADS];
    for (int i = 0; i < NUM_THREADS; i++) {
        args[i].idx = i;
        args[i].sse_checksum = 0.0;
        if (pthread_create(&threads[i], NULL, worker_fn, &args[i]) != 0) {
            printf("[phase20_smp8] FAIL: pthread_create(%d) failed\n", i);
            return 1;
        }
    }

    if (pthread_mutex_lock(&g_gate_lock) != 0) {
        return 1;
    }
    while (g_ready_count < NUM_THREADS) {
        pthread_cond_wait(&g_ready_cv, &g_gate_lock);
    }

    /* Trigger targeted TLB shootdown across all 8 cores while worker threads are live */
    void *tmp_page = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (tmp_page == MAP_FAILED) {
        pthread_mutex_unlock(&g_gate_lock);
        return 1;
    }
    *(volatile uint64_t *)tmp_page = 0x123456789abcdef0ULL;
    munmap(tmp_page, 4096);

    g_go = 1;
    pthread_cond_broadcast(&g_start_cv);
    pthread_mutex_unlock(&g_gate_lock);

    for (int i = 0; i < NUM_THREADS; i++) {
        void *ret = NULL;
        if (pthread_join(threads[i], &ret) != 0 || ret != NULL) {
            printf("[phase20_smp8] FAIL: pthread_join(%d) failed (ret=%p)\n", i, ret);
            return 1;
        }
    }

    if (g_shared_counter != NUM_THREADS * ITERS_PER_THREAD) {
        printf("[phase20_smp8] FAIL: counter=%ld != %d\n",
               g_shared_counter, NUM_THREADS * ITERS_PER_THREAD);
        return 1;
    }

    for (int i = 0; i < NUM_THREADS; i++) {
        double expected = compute_expected_sse(i);
        double diff = fabs(args[i].sse_checksum - expected);
        if (diff > 1e-9) {
            printf("[phase20_smp8] FAIL: thread %d SSE checksum mismatch (diff=%g)\n", i, diff);
            return 1;
        }
    }

    printf("[phase20_smp8 @ 8-core] cpus=%d threads=%d counter=%ld SSE=ok\n",
           ncpus, NUM_THREADS, g_shared_counter);
    printf("PHASE20_SMP8_PASS\n");
    fflush(stdout);
    return 0;
}
