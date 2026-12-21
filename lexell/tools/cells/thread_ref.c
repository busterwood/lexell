// thread_ref.c: in-process pthread comparison for the Cells ping-pong, worker and
// 1 MiB ArenaBuf pipeline benchmarks.
//
// Build:
//     gcc -O2 -std=gnu11 -pthread -Wall -Wextra -o /tmp/cells_thread_ref lexell/tools/cells/thread_ref.c
//
// Subcommands (each verifies every checksum/count and exits 1 on a mismatch or
// thread error, 2 on bad arguments; --mutex is the default mechanism, --atomic
// selects the lock-free variant, and the option may appear anywhere after the
// subcommand):
//     thread_ref pingpong [roundtrips] [--mutex|--atomic]        (default 1000000)
//     thread_ref worker [messages] [reps] [--mutex|--atomic]     (defaults 200000 and 1)
//     thread_ref pipe [chunks] [chunk_bytes] [--mutex|--atomic]  (defaults 1024 and 1048576)
//
// Mutex queues are canonical bounded SPSC rings protected by one pthread_mutex_t
// and not_empty/not_full condition variables; atomic queues are lock-free C11
// SPSC rings with power-of-two capacity, acquire/release head/tail and a pause
// spin with a periodic sched_yield fallback. Both store messages inline in
// queue slots (int64_t, Msg, or a buffer pointer).
#define _GNU_SOURCE

#include <errno.h>
#include <inttypes.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum {
    MAIN_CPU = 4,
    WORKER_CPU = 5,
    RELAY1_CPU = 5,
    RELAY2_CPU = 6,
    PINGPONG_CAP = 64,
    WORKER_CAP = 64,
    PIPE_CAP = 16,
    PIPE_W = 8,
    PIPE_WARMUP = 8,
};

typedef struct {
    int64_t seq;
    int64_t value;
} Msg;

typedef struct {
    int64_t count;
    int64_t checksum;
} Summary;

_Static_assert(sizeof(Msg) == 16, "Msg must be 16 bytes");

// One inline slot type shared by every queue: one int64_t, a 16-byte Msg, or
// the pointer handoff used by the pipe workload.
typedef union {
    int64_t i64;
    Msg msg;
    unsigned char *ptr;
} Slot;

enum Mechanism {
    MECH_MUTEX,
    MECH_ATOMIC,
};

static const char *mechanism_name(enum Mechanism mech) {
    return mech == MECH_ATOMIC ? "atomic" : "mutex";
}

typedef struct {
    pthread_mutex_t mutex;
    pthread_cond_t not_empty;
    pthread_cond_t not_full;
    Slot *slots;
    size_t cap;
    size_t head;
    size_t tail;
    size_t count;
    bool closed;
    bool aborted;
} MutexQueue;

typedef struct {
    _Atomic uint64_t head;
    _Atomic uint64_t tail;
    _Atomic bool closed;
    _Atomic bool aborted;
    size_t cap;
    size_t mask;
    Slot *slots;
} AtomicQueue;

static void usage(void) {
    fprintf(stderr,
        "usage: thread_ref pingpong [roundtrips] [--mutex|--atomic]\n"
        "       thread_ref worker [messages] [reps] [--mutex|--atomic]\n"
        "       thread_ref pipe [chunks] [chunk_bytes] [--mutex|--atomic]\n");
}

static void die_errno(const char *what) {
    fprintf(stderr, "thread_ref: %s: %s\n", what, strerror(errno));
    exit(1);
}

static void check_pthread(int rc, const char *what) {
    if (rc != 0) {
        fprintf(stderr, "thread_ref: %s: %s\n", what, strerror(rc));
        exit(1);
    }
}

static int64_t parse_positive(const char *s, const char *name) {
    errno = 0;
    char *end = NULL;
    long long v = strtoll(s, &end, 10);
    if (errno != 0 || s[0] < '0' || s[0] > '9' || end == s || *end != '\0' || v <= 0) {
        fprintf(stderr, "thread_ref: invalid %s '%s': expected a positive integer\n", name, s);
        exit(2);
    }
    return (int64_t)v;
}

// Checks that a computed checksum or count fits in int64; exits 2 when the
// user's arguments would overflow.
static int64_t check_i64(__int128 v, const char *what) {
    if (v < 0 || v > INT64_MAX) {
        fprintf(stderr, "thread_ref: %s overflows int64\n", what);
        exit(2);
    }
    return (int64_t)v;
}

static int64_t now_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        die_errno("clock_gettime");
    }
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}

static int pin_cpu(int cpu) {
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    return sched_setaffinity(0, sizeof set, &set);
}

static void barrier_wait(pthread_barrier_t *barrier) {
    int rc = pthread_barrier_wait(barrier);
    if (rc != 0 && rc != PTHREAD_BARRIER_SERIAL_THREAD) {
        check_pthread(rc, "pthread_barrier_wait");
    }
}

typedef struct {
    enum Mechanism mech;
    const char *pos[4];
    int npos;
} SubArgs;

static int parse_sub_args(int argc, char **argv, SubArgs *out) {
    out->mech = MECH_MUTEX;
    out->npos = 0;
    for (int i = 0; i < argc; i++) {
        if (strcmp(argv[i], "--mutex") == 0) {
            out->mech = MECH_MUTEX;
        } else if (strcmp(argv[i], "--atomic") == 0) {
            out->mech = MECH_ATOMIC;
        } else if (argv[i][0] == '-') {
            usage();
            return 2;
        } else {
            if (out->npos >= (int)(sizeof out->pos / sizeof out->pos[0])) {
                usage();
                return 2;
            }
            out->pos[out->npos++] = argv[i];
        }
    }
    return 0;
}

static void mutex_queue_init(MutexQueue *q, Slot *slots, size_t cap) {
    q->slots = slots;
    q->cap = cap;
    q->head = 0;
    q->tail = 0;
    q->count = 0;
    q->closed = false;
    q->aborted = false;
    check_pthread(pthread_mutex_init(&q->mutex, NULL), "pthread_mutex_init");
    check_pthread(pthread_cond_init(&q->not_empty, NULL), "pthread_cond_init");
    check_pthread(pthread_cond_init(&q->not_full, NULL), "pthread_cond_init");
}

static void mutex_queue_destroy(MutexQueue *q) {
    check_pthread(pthread_cond_destroy(&q->not_full), "pthread_cond_destroy");
    check_pthread(pthread_cond_destroy(&q->not_empty), "pthread_cond_destroy");
    check_pthread(pthread_mutex_destroy(&q->mutex), "pthread_mutex_destroy");
}

static bool mutex_queue_push(MutexQueue *q, Slot s) {
    check_pthread(pthread_mutex_lock(&q->mutex), "pthread_mutex_lock");
    while (q->count == q->cap && !q->closed && !q->aborted) {
        check_pthread(pthread_cond_wait(&q->not_full, &q->mutex), "pthread_cond_wait");
    }
    if (q->closed || q->aborted) {
        check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
        return false;
    }
    q->slots[q->tail] = s;
    q->tail = (q->tail + 1) % q->cap;
    q->count += 1;
    check_pthread(pthread_cond_signal(&q->not_empty), "pthread_cond_signal");
    check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
    return true;
}

static bool mutex_queue_pop(MutexQueue *q, Slot *out) {
    check_pthread(pthread_mutex_lock(&q->mutex), "pthread_mutex_lock");
    while (q->count == 0 && !q->closed && !q->aborted) {
        check_pthread(pthread_cond_wait(&q->not_empty, &q->mutex), "pthread_cond_wait");
    }
    if (q->aborted || q->count == 0) {
        check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
        return false;
    }
    *out = q->slots[q->head];
    q->head = (q->head + 1) % q->cap;
    q->count -= 1;
    check_pthread(pthread_cond_signal(&q->not_full), "pthread_cond_signal");
    check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
    return true;
}

static void mutex_queue_close(MutexQueue *q) {
    check_pthread(pthread_mutex_lock(&q->mutex), "pthread_mutex_lock");
    q->closed = true;
    check_pthread(pthread_cond_broadcast(&q->not_empty), "pthread_cond_broadcast");
    check_pthread(pthread_cond_broadcast(&q->not_full), "pthread_cond_broadcast");
    check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
}

static void mutex_queue_abort(MutexQueue *q) {
    check_pthread(pthread_mutex_lock(&q->mutex), "pthread_mutex_lock");
    q->aborted = true;
    q->closed = true;
    check_pthread(pthread_cond_broadcast(&q->not_empty), "pthread_cond_broadcast");
    check_pthread(pthread_cond_broadcast(&q->not_full), "pthread_cond_broadcast");
    check_pthread(pthread_mutex_unlock(&q->mutex), "pthread_mutex_unlock");
}

static inline void cpu_relax(void) {
#if defined(__x86_64__) || defined(__i386__)
    __builtin_ia32_pause();
#elif defined(__aarch64__)
    __asm__ __volatile__("yield" ::: "memory");
#else
    atomic_signal_fence(memory_order_seq_cst);
#endif
}

static inline void spin_wait(uint64_t *spins) {
    cpu_relax();
    if (++*spins >= (1ULL << 16)) {
        sched_yield();
        *spins = 0;
    }
}

static void atomic_queue_init(AtomicQueue *q, Slot *slots, size_t cap) {
    if (cap == 0 || (cap & (cap - 1)) != 0) {
        fprintf(stderr, "thread_ref: atomic queue capacity %zu is not a power of two\n", cap);
        exit(1);
    }
    atomic_init(&q->head, 0);
    atomic_init(&q->tail, 0);
    atomic_init(&q->closed, false);
    atomic_init(&q->aborted, false);
    q->cap = cap;
    q->mask = cap - 1;
    q->slots = slots;
}

static bool atomic_queue_push(AtomicQueue *q, Slot s) {
    uint64_t tail = atomic_load_explicit(&q->tail, memory_order_relaxed);
    uint64_t spins = 0;
    if (atomic_load_explicit(&q->closed, memory_order_acquire) ||
        atomic_load_explicit(&q->aborted, memory_order_acquire)) {
        return false;
    }
    for (;;) {
        uint64_t head = atomic_load_explicit(&q->head, memory_order_acquire);
        if (tail - head < q->cap) {
            break;
        }
        if (atomic_load_explicit(&q->closed, memory_order_acquire) ||
            atomic_load_explicit(&q->aborted, memory_order_acquire)) {
            return false;
        }
        spin_wait(&spins);
    }
    q->slots[tail & q->mask] = s;
    atomic_store_explicit(&q->tail, tail + 1, memory_order_release);
    return true;
}

static bool atomic_queue_pop(AtomicQueue *q, Slot *out) {
    uint64_t head = atomic_load_explicit(&q->head, memory_order_relaxed);
    uint64_t spins = 0;
    for (;;) {
        uint64_t tail = atomic_load_explicit(&q->tail, memory_order_acquire);
        if (head != tail) {
            *out = q->slots[head & q->mask];
            atomic_store_explicit(&q->head, head + 1, memory_order_release);
            return true;
        }
        if (atomic_load_explicit(&q->aborted, memory_order_acquire)) {
            return false;
        }
        if (atomic_load_explicit(&q->closed, memory_order_acquire)) {
            // The producer stored tail before storing closed; re-check tail
            // after the acquire load of closed so no queued message is lost.
            if (head != atomic_load_explicit(&q->tail, memory_order_acquire)) {
                continue;
            }
            return false;
        }
        spin_wait(&spins);
    }
}

static void atomic_queue_close(AtomicQueue *q) {
    atomic_store_explicit(&q->closed, true, memory_order_release);
}

static void atomic_queue_abort(AtomicQueue *q) {
    atomic_store_explicit(&q->aborted, true, memory_order_release);
    atomic_store_explicit(&q->closed, true, memory_order_release);
}

// ---------------------------------------------------------------------------
// pingpong: main CPU 4 <-> worker CPU 5, one int64_t in flight.

typedef struct {
    int64_t count;
    int64_t checksum;
    int error;
} ThreadSummary;

typedef struct {
    pthread_barrier_t barrier;
    _Atomic int failed;
    enum Mechanism mech;
    MutexQueue in_m;
    MutexQueue out_m;
    Slot in_mslots[PINGPONG_CAP];
    Slot out_mslots[PINGPONG_CAP];
    AtomicQueue in_a;
    AtomicQueue out_a;
    Slot in_aslots[PINGPONG_CAP];
    Slot out_aslots[PINGPONG_CAP];
    ThreadSummary result;
} PingpongState;

static void *pingpong_worker(void *arg) {
    PingpongState *st = arg;
    if (pin_cpu(WORKER_CPU) != 0) {
        fprintf(stderr, "thread_ref: pingpong worker sched_setaffinity: %s\n", strerror(errno));
        atomic_store(&st->failed, 1);
        barrier_wait(&st->barrier);
        return NULL;
    }
    barrier_wait(&st->barrier);
    if (atomic_load(&st->failed)) {
        return NULL;
    }
    if (st->mech == MECH_MUTEX) {
        for (;;) {
            Slot in;
            if (!mutex_queue_pop(&st->in_m, &in)) {
                break;
            }
            st->result.count += 1;
            st->result.checksum += in.i64;
            Slot out;
            out.i64 = in.i64 + 1;
            if (!mutex_queue_push(&st->out_m, out)) {
                st->result.error = 1;
                break;
            }
        }
        mutex_queue_close(&st->out_m);
    } else {
        for (;;) {
            Slot in;
            if (!atomic_queue_pop(&st->in_a, &in)) {
                break;
            }
            st->result.count += 1;
            st->result.checksum += in.i64;
            Slot out;
            out.i64 = in.i64 + 1;
            if (!atomic_queue_push(&st->out_a, out)) {
                st->result.error = 1;
                break;
            }
        }
        atomic_queue_close(&st->out_a);
    }
    return NULL;
}

static void pingpong_cleanup(PingpongState *st) {
    check_pthread(pthread_barrier_destroy(&st->barrier), "pthread_barrier_destroy");
    if (st->mech == MECH_MUTEX) {
        mutex_queue_destroy(&st->in_m);
        mutex_queue_destroy(&st->out_m);
    }
}

static int cmd_pingpong(int argc, char **argv) {
    SubArgs sa;
    if (parse_sub_args(argc, argv, &sa) != 0) {
        return 2;
    }
    if (sa.npos > 1) {
        usage();
        return 2;
    }
    int64_t roundtrips = 1000000;
    if (sa.npos == 1) {
        roundtrips = parse_positive(sa.pos[0], "roundtrips");
    }
    int64_t expected_main = check_i64((__int128)roundtrips * (roundtrips + 1) / 2,
        "pingpong main checksum");
    int64_t expected_worker = check_i64((__int128)roundtrips * (roundtrips - 1) / 2,
        "pingpong worker checksum");

    PingpongState st;
    memset(&st.result, 0, sizeof st.result);
    atomic_init(&st.failed, 0);
    st.mech = sa.mech;
    if (st.mech == MECH_MUTEX) {
        mutex_queue_init(&st.in_m, st.in_mslots, PINGPONG_CAP);
        mutex_queue_init(&st.out_m, st.out_mslots, PINGPONG_CAP);
    } else {
        atomic_queue_init(&st.in_a, st.in_aslots, PINGPONG_CAP);
        atomic_queue_init(&st.out_a, st.out_aslots, PINGPONG_CAP);
    }
    int rc = pthread_barrier_init(&st.barrier, NULL, 2);
    if (rc != 0) {
        fprintf(stderr, "thread_ref: pthread_barrier_init: %s\n", strerror(rc));
        if (st.mech == MECH_MUTEX) {
            mutex_queue_destroy(&st.in_m);
            mutex_queue_destroy(&st.out_m);
        }
        return 1;
    }

    pthread_t worker;
    rc = pthread_create(&worker, NULL, pingpong_worker, &st);
    if (rc != 0) {
        fprintf(stderr, "thread_ref: pingpong pthread_create: %s\n", strerror(rc));
        check_pthread(pthread_barrier_destroy(&st.barrier), "pthread_barrier_destroy");
        if (st.mech == MECH_MUTEX) {
            mutex_queue_destroy(&st.in_m);
            mutex_queue_destroy(&st.out_m);
        }
        return 1;
    }

    int main_pin_ok = 1;
    if (pin_cpu(MAIN_CPU) != 0) {
        fprintf(stderr, "thread_ref: pingpong main sched_setaffinity: %s\n", strerror(errno));
        main_pin_ok = 0;
        atomic_store(&st.failed, 1);
    }
    barrier_wait(&st.barrier);
    if (!main_pin_ok || atomic_load(&st.failed)) {
        check_pthread(pthread_join(worker, NULL), "pthread_join");
        pingpong_cleanup(&st);
        return 1;
    }

    int ok = 1;
    int64_t checksum = 0;
    int64_t t0 = now_ns();
    if (st.mech == MECH_MUTEX) {
        for (int64_t seq = 0; seq < roundtrips; seq++) {
            Slot send;
            send.i64 = seq;
            if (!mutex_queue_push(&st.in_m, send)) {
                fprintf(stderr, "thread_ref: pingpong send failed at seq %" PRId64 "\n", seq);
                ok = 0;
                break;
            }
            Slot got;
            if (!mutex_queue_pop(&st.out_m, &got)) {
                fprintf(stderr, "thread_ref: pingpong recv failed at seq %" PRId64 "\n", seq);
                ok = 0;
                break;
            }
            if (got.i64 != seq + 1) {
                fprintf(stderr,
                    "thread_ref: pingpong seq %" PRId64 ": got %" PRId64 ", expected %" PRId64 "\n",
                    seq, got.i64, seq + 1);
                ok = 0;
                break;
            }
            checksum += got.i64;
        }
        int64_t elapsed_ns = now_ns() - t0;
        if (ok) {
            mutex_queue_close(&st.in_m);
        } else {
            mutex_queue_abort(&st.in_m);
            mutex_queue_abort(&st.out_m);
        }
        check_pthread(pthread_join(worker, NULL), "pthread_join");
        pingpong_cleanup(&st);
        if (!ok || st.result.error) {
            return 1;
        }
        if (st.result.count != roundtrips || st.result.checksum != expected_worker ||
            checksum != expected_main) {
            fprintf(stderr,
                "thread_ref: pingpong verification failed: checksum %" PRId64
                " expected %" PRId64 ", worker count %" PRId64 " checksum %" PRId64
                " expected count %" PRId64 " checksum %" PRId64 "\n",
                checksum, expected_main, st.result.count, st.result.checksum,
                roundtrips, expected_worker);
            return 1;
        }
        printf("isolation none\n");
        printf("threads 2\n");
        printf("mechanism %s\n", mechanism_name(st.mech));
        printf("verified roundtrips %" PRId64 " checksum %" PRId64
            " worker_checksum %" PRId64 "\n",
            roundtrips, checksum, st.result.checksum);
        printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
        return 0;
    }

    for (int64_t seq = 0; seq < roundtrips; seq++) {
        Slot send;
        send.i64 = seq;
        if (!atomic_queue_push(&st.in_a, send)) {
            fprintf(stderr, "thread_ref: pingpong send failed at seq %" PRId64 "\n", seq);
            ok = 0;
            break;
        }
        Slot got;
        if (!atomic_queue_pop(&st.out_a, &got)) {
            fprintf(stderr, "thread_ref: pingpong recv failed at seq %" PRId64 "\n", seq);
            ok = 0;
            break;
        }
        if (got.i64 != seq + 1) {
            fprintf(stderr,
                "thread_ref: pingpong seq %" PRId64 ": got %" PRId64 ", expected %" PRId64 "\n",
                seq, got.i64, seq + 1);
            ok = 0;
            break;
        }
        checksum += got.i64;
    }
    int64_t elapsed_ns = now_ns() - t0;
    if (ok) {
        atomic_queue_close(&st.in_a);
    } else {
        atomic_queue_abort(&st.in_a);
        atomic_queue_abort(&st.out_a);
    }
    check_pthread(pthread_join(worker, NULL), "pthread_join");
    pingpong_cleanup(&st);
    if (!ok || st.result.error) {
        return 1;
    }
    if (st.result.count != roundtrips || st.result.checksum != expected_worker ||
        checksum != expected_main) {
        fprintf(stderr,
            "thread_ref: pingpong verification failed: checksum %" PRId64
            " expected %" PRId64 ", worker count %" PRId64 " checksum %" PRId64
            " expected count %" PRId64 " checksum %" PRId64 "\n",
            checksum, expected_main, st.result.count, st.result.checksum,
            roundtrips, expected_worker);
        return 1;
    }
    printf("isolation none\n");
    printf("threads 2\n");
    printf("mechanism %s\n", mechanism_name(st.mech));
    printf("verified roundtrips %" PRId64 " checksum %" PRId64
        " worker_checksum %" PRId64 "\n",
        roundtrips, checksum, st.result.checksum);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    return 0;
}

// ---------------------------------------------------------------------------
// worker: one consumer thread per rep, 16-byte Msg in a capacity-64 queue.

typedef struct {
    enum Mechanism mech;
    MutexQueue q_m;
    Slot mslots[WORKER_CAP];
    AtomicQueue q_a;
    Slot aslots[WORKER_CAP];
    ThreadSummary result;
} WorkerState;

static void *worker_consumer(void *arg) {
    WorkerState *st = arg;
    if (pin_cpu(WORKER_CPU) != 0) {
        fprintf(stderr, "thread_ref: worker consumer sched_setaffinity: %s\n", strerror(errno));
        st->result.error = 1;
        if (st->mech == MECH_MUTEX) {
            mutex_queue_abort(&st->q_m);
        } else {
            atomic_queue_abort(&st->q_a);
        }
        return NULL;
    }
    if (st->mech == MECH_MUTEX) {
        for (;;) {
            Slot s;
            if (!mutex_queue_pop(&st->q_m, &s)) {
                break;
            }
            st->result.count += 1;
            st->result.checksum += s.msg.seq * 131 + s.msg.value;
        }
    } else {
        for (;;) {
            Slot s;
            if (!atomic_queue_pop(&st->q_a, &s)) {
                break;
            }
            st->result.count += 1;
            st->result.checksum += s.msg.seq * 131 + s.msg.value;
        }
    }
    return NULL;
}

static int cmd_worker(int argc, char **argv) {
    SubArgs sa;
    if (parse_sub_args(argc, argv, &sa) != 0) {
        return 2;
    }
    if (sa.npos > 2) {
        usage();
        return 2;
    }
    int64_t messages = 200000;
    int64_t reps = 1;
    if (sa.npos > 0) {
        messages = parse_positive(sa.pos[0], "messages");
    }
    if (sa.npos > 1) {
        reps = parse_positive(sa.pos[1], "reps");
    }
    // value = seq * 3 + 7, so the checksum is 134 * sum(seq) + 7 * n.
    int64_t expected_rep = check_i64(
        (__int128)134 * messages * (messages - 1) / 2 + (__int128)7 * messages,
        "worker checksum");
    int64_t expected_total_count = check_i64((__int128)messages * reps, "worker total count");
    int64_t expected_total_checksum = check_i64((__int128)expected_rep * reps,
        "worker total checksum");

    if (pin_cpu(MAIN_CPU) != 0) {
        fprintf(stderr, "thread_ref: worker main sched_setaffinity: %s\n", strerror(errno));
        return 1;
    }

    WorkerState st;
    st.mech = sa.mech;
    int64_t t0 = now_ns();
    int64_t total_count = 0;
    int64_t total_checksum = 0;
    for (int64_t rep = 0; rep < reps; rep++) {
        memset(&st.result, 0, sizeof st.result);
        if (st.mech == MECH_MUTEX) {
            mutex_queue_init(&st.q_m, st.mslots, WORKER_CAP);
        } else {
            atomic_queue_init(&st.q_a, st.aslots, WORKER_CAP);
        }
        pthread_t consumer;
        int rc = pthread_create(&consumer, NULL, worker_consumer, &st);
        if (rc != 0) {
            fprintf(stderr, "thread_ref: worker pthread_create: %s\n", strerror(rc));
            if (st.mech == MECH_MUTEX) {
                mutex_queue_destroy(&st.q_m);
            }
            return 1;
        }

        int rep_ok = 1;
        if (st.mech == MECH_MUTEX) {
            for (int64_t seq = 0; seq < messages; seq++) {
                Slot s;
                s.msg.seq = seq;
                s.msg.value = seq * 3 + 7;
                if (!mutex_queue_push(&st.q_m, s)) {
                    fprintf(stderr,
                        "thread_ref: worker rep %" PRId64 " send failed at seq %" PRId64 "\n",
                        rep, seq);
                    rep_ok = 0;
                    break;
                }
            }
            if (rep_ok) {
                mutex_queue_close(&st.q_m);
            } else {
                mutex_queue_abort(&st.q_m);
            }
            check_pthread(pthread_join(consumer, NULL), "pthread_join");
            mutex_queue_destroy(&st.q_m);
        } else {
            for (int64_t seq = 0; seq < messages; seq++) {
                Slot s;
                s.msg.seq = seq;
                s.msg.value = seq * 3 + 7;
                if (!atomic_queue_push(&st.q_a, s)) {
                    fprintf(stderr,
                        "thread_ref: worker rep %" PRId64 " send failed at seq %" PRId64 "\n",
                        rep, seq);
                    rep_ok = 0;
                    break;
                }
            }
            if (rep_ok) {
                atomic_queue_close(&st.q_a);
            } else {
                atomic_queue_abort(&st.q_a);
            }
            check_pthread(pthread_join(consumer, NULL), "pthread_join");
        }
        if (!rep_ok || st.result.error) {
            return 1;
        }
        if (st.result.count != messages || st.result.checksum != expected_rep) {
            fprintf(stderr,
                "thread_ref: worker rep %" PRId64 " got count %" PRId64
                " checksum %" PRId64 ", expected count %" PRId64 " checksum %" PRId64 "\n",
                rep, st.result.count, st.result.checksum, messages, expected_rep);
            return 1;
        }
        total_count += st.result.count;
        total_checksum += st.result.checksum;
    }
    int64_t elapsed_ns = now_ns() - t0;
    if (total_count != expected_total_count || total_checksum != expected_total_checksum) {
        fprintf(stderr,
            "thread_ref: worker verification failed: count %" PRId64 " expected %" PRId64
            ", checksum %" PRId64 " expected %" PRId64 "\n",
            total_count, expected_total_count, total_checksum, expected_total_checksum);
        return 1;
    }

    printf("isolation none\n");
    printf("threads 2\n");
    printf("mechanism %s\n", mechanism_name(st.mech));
    printf("verified count %" PRId64 " checksum %" PRId64 "\n", total_count, total_checksum);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    return 0;
}

// ---------------------------------------------------------------------------
// pipe: main CPU 4 -> relay1 CPU 5 -> relay2 CPU 6 -> main, pointer handoff
// of W preallocated buffers through three capacity-16 queues.

typedef struct {
    pthread_barrier_t barrier;
    _Atomic int failed;
    enum Mechanism mech;
    MutexQueue mq[3];
    Slot mslots[3][PIPE_CAP];
    AtomicQueue aq[3];
    Slot aslots[3][PIPE_CAP];
    int64_t count[2];
    int error[2];
} PipeState;

typedef struct {
    PipeState *st;
    int idx;
} RelayArg;

static void pipe_relay_pin_failed(PipeState *st, int idx) {
    fprintf(stderr, "thread_ref: pipe relay%d sched_setaffinity: %s\n", idx + 1, strerror(errno));
    atomic_store(&st->failed, 1);
    barrier_wait(&st->barrier);
}

static void *pipe_relay_mutex(void *argp) {
    RelayArg *a = argp;
    PipeState *st = a->st;
    int idx = a->idx;
    if (pin_cpu(idx == 0 ? RELAY1_CPU : RELAY2_CPU) != 0) {
        pipe_relay_pin_failed(st, idx);
        return NULL;
    }
    barrier_wait(&st->barrier);
    if (atomic_load(&st->failed)) {
        return NULL;
    }
    MutexQueue *in = &st->mq[idx];
    MutexQueue *out = &st->mq[idx + 1];
    int64_t count = 0;
    for (;;) {
        Slot s;
        if (!mutex_queue_pop(in, &s)) {
            break;
        }
        if (s.ptr == NULL) {
            if (idx == 0) {
                Slot nil;
                nil.ptr = NULL;
                if (!mutex_queue_push(out, nil)) {
                    st->error[idx] = 1;
                }
            }
            break;
        }
        count += 1;
        if (!mutex_queue_push(out, s)) {
            st->error[idx] = 1;
            break;
        }
    }
    st->count[idx] = count;
    if (st->error[idx]) {
        atomic_store(&st->failed, 1);
        for (int i = 0; i < 3; i++) {
            mutex_queue_abort(&st->mq[i]);
        }
    }
    return NULL;
}

static void *pipe_relay_atomic(void *argp) {
    RelayArg *a = argp;
    PipeState *st = a->st;
    int idx = a->idx;
    if (pin_cpu(idx == 0 ? RELAY1_CPU : RELAY2_CPU) != 0) {
        pipe_relay_pin_failed(st, idx);
        return NULL;
    }
    barrier_wait(&st->barrier);
    if (atomic_load(&st->failed)) {
        return NULL;
    }
    AtomicQueue *in = &st->aq[idx];
    AtomicQueue *out = &st->aq[idx + 1];
    int64_t count = 0;
    for (;;) {
        Slot s;
        if (!atomic_queue_pop(in, &s)) {
            break;
        }
        if (s.ptr == NULL) {
            if (idx == 0) {
                Slot nil;
                nil.ptr = NULL;
                if (!atomic_queue_push(out, nil)) {
                    st->error[idx] = 1;
                }
            }
            break;
        }
        count += 1;
        if (!atomic_queue_push(out, s)) {
            st->error[idx] = 1;
            break;
        }
    }
    st->count[idx] = count;
    if (st->error[idx]) {
        atomic_store(&st->failed, 1);
        for (int i = 0; i < 3; i++) {
            atomic_queue_abort(&st->aq[i]);
        }
    }
    return NULL;
}

static void fill_pattern(unsigned char *buf, size_t n) {
    memset(buf, 0x5a, n);
    for (size_t i = 0; i < n; i += 4096) {
        buf[i] = (unsigned char)(i / 4096);
    }
}

static bool check_pattern(const unsigned char *buf, size_t n) {
    for (size_t i = 0; i < n; i++) {
        unsigned char want = (i % 4096 == 0) ? (unsigned char)(i / 4096) : 0x5a;
        if (buf[i] != want) {
            return false;
        }
    }
    return true;
}

static void pipe_cleanup(PipeState *st) {
    check_pthread(pthread_barrier_destroy(&st->barrier), "pthread_barrier_destroy");
    if (st->mech == MECH_MUTEX) {
        for (int i = 0; i < 3; i++) {
            mutex_queue_destroy(&st->mq[i]);
        }
    }
}

static int cmd_pipe(int argc, char **argv) {
    SubArgs sa;
    if (parse_sub_args(argc, argv, &sa) != 0) {
        return 2;
    }
    if (sa.npos > 2) {
        usage();
        return 2;
    }
    int64_t chunks = 1024;
    int64_t chunk_bytes_i = 1048576;
    if (sa.npos > 0) {
        chunks = parse_positive(sa.pos[0], "chunks");
    }
    if (sa.npos > 1) {
        chunk_bytes_i = parse_positive(sa.pos[1], "chunk_bytes");
    }
    size_t chunk_bytes = (size_t)chunk_bytes_i;
    if ((int64_t)chunk_bytes != chunk_bytes_i) {
        fprintf(stderr, "thread_ref: chunk_bytes %" PRId64 " is too large for this platform\n",
            chunk_bytes_i);
        return 2;
    }
    check_i64((__int128)chunks * chunk_bytes_i * 1000, "pipe throughput");

    unsigned char *bufs[PIPE_W] = {0};
    for (int i = 0; i < PIPE_W; i++) {
        bufs[i] = malloc(chunk_bytes);
        if (bufs[i] == NULL) {
            fprintf(stderr, "thread_ref: pipe malloc: %s\n", strerror(errno));
            for (int j = 0; j < i; j++) {
                free(bufs[j]);
            }
            return 1;
        }
        fill_pattern(bufs[i], chunk_bytes);
    }

    PipeState st;
    memset(&st, 0, sizeof st);
    st.mech = sa.mech;
    atomic_init(&st.failed, 0);
    if (st.mech == MECH_MUTEX) {
        for (int i = 0; i < 3; i++) {
            mutex_queue_init(&st.mq[i], st.mslots[i], PIPE_CAP);
        }
    } else {
        for (int i = 0; i < 3; i++) {
            atomic_queue_init(&st.aq[i], st.aslots[i], PIPE_CAP);
        }
    }
    int rc = pthread_barrier_init(&st.barrier, NULL, 3);
    if (rc != 0) {
        fprintf(stderr, "thread_ref: pthread_barrier_init: %s\n", strerror(rc));
        if (st.mech == MECH_MUTEX) {
            for (int i = 0; i < 3; i++) {
                mutex_queue_destroy(&st.mq[i]);
            }
        }
        for (int i = 0; i < PIPE_W; i++) {
            free(bufs[i]);
        }
        return 1;
    }

    RelayArg args[2] = {{&st, 0}, {&st, 1}};
    pthread_t relay1;
    pthread_t relay2;
    void *(*relay_fn)(void *) = st.mech == MECH_MUTEX ? pipe_relay_mutex : pipe_relay_atomic;
    rc = pthread_create(&relay1, NULL, relay_fn, &args[0]);
    if (rc != 0) {
        fprintf(stderr, "thread_ref: pipe relay1 pthread_create: %s\n", strerror(rc));
        check_pthread(pthread_barrier_destroy(&st.barrier), "pthread_barrier_destroy");
        if (st.mech == MECH_MUTEX) {
            for (int i = 0; i < 3; i++) {
                mutex_queue_destroy(&st.mq[i]);
            }
        }
        for (int i = 0; i < PIPE_W; i++) {
            free(bufs[i]);
        }
        return 1;
    }
    rc = pthread_create(&relay2, NULL, relay_fn, &args[1]);
    if (rc != 0) {
        fprintf(stderr, "thread_ref: pipe relay2 pthread_create: %s\n", strerror(rc));
        // relay1 may already be at the barrier; end the process cleanly on this
        // exceptional resource failure rather than leave it blocked.
        exit(1);
    }

    int main_pin_ok = 1;
    if (pin_cpu(MAIN_CPU) != 0) {
        fprintf(stderr, "thread_ref: pipe main sched_setaffinity: %s\n", strerror(errno));
        main_pin_ok = 0;
        atomic_store(&st.failed, 1);
    }
    barrier_wait(&st.barrier);
    if (!main_pin_ok || atomic_load(&st.failed)) {
        if (st.mech == MECH_MUTEX) {
            for (int i = 0; i < 3; i++) {
                mutex_queue_abort(&st.mq[i]);
            }
        } else {
            for (int i = 0; i < 3; i++) {
                atomic_queue_abort(&st.aq[i]);
            }
        }
        check_pthread(pthread_join(relay1, NULL), "pthread_join");
        check_pthread(pthread_join(relay2, NULL), "pthread_join");
        pipe_cleanup(&st);
        for (int i = 0; i < PIPE_W; i++) {
            free(bufs[i]);
        }
        return 1;
    }

    int ok = 1;
    int64_t elapsed_ns = 0;
    unsigned char *returned[PIPE_W] = {0};
    if (st.mech == MECH_MUTEX) {
        for (int i = 0; i < PIPE_W && ok; i++) {
            Slot s;
            s.ptr = bufs[i];
            if (!mutex_queue_push(&st.mq[0], s)) {
                fprintf(stderr, "thread_ref: pipe initial send failed\n");
                ok = 0;
            }
        }
        for (int i = 0; i < PIPE_WARMUP && ok; i++) {
            Slot s;
            if (!mutex_queue_pop(&st.mq[2], &s)) {
                fprintf(stderr, "thread_ref: pipe warmup recv failed\n");
                ok = 0;
                break;
            }
            if (!mutex_queue_push(&st.mq[0], s)) {
                fprintf(stderr, "thread_ref: pipe warmup send failed\n");
                ok = 0;
            }
        }
        if (ok) {
            int64_t t0 = now_ns();
            for (int64_t c = 0; c < chunks; c++) {
                Slot s;
                if (!mutex_queue_pop(&st.mq[2], &s)) {
                    fprintf(stderr, "thread_ref: pipe timed recv failed at chunk %" PRId64 "\n", c);
                    ok = 0;
                    break;
                }
                if (!mutex_queue_push(&st.mq[0], s)) {
                    fprintf(stderr, "thread_ref: pipe timed send failed at chunk %" PRId64 "\n", c);
                    ok = 0;
                    break;
                }
            }
            elapsed_ns = now_ns() - t0;
        }
        for (int i = 0; i < PIPE_W && ok; i++) {
            Slot s;
            if (!mutex_queue_pop(&st.mq[2], &s) || s.ptr == NULL) {
                fprintf(stderr, "thread_ref: pipe drain recv failed\n");
                ok = 0;
                break;
            }
            returned[i] = s.ptr;
        }
        if (ok) {
            Slot nil;
            nil.ptr = NULL;
            if (!mutex_queue_push(&st.mq[0], nil)) {
                fprintf(stderr, "thread_ref: pipe sentinel send failed\n");
                ok = 0;
            }
        }
        if (!ok) {
            for (int i = 0; i < 3; i++) {
                mutex_queue_abort(&st.mq[i]);
            }
        }
    } else {
        for (int i = 0; i < PIPE_W && ok; i++) {
            Slot s;
            s.ptr = bufs[i];
            if (!atomic_queue_push(&st.aq[0], s)) {
                fprintf(stderr, "thread_ref: pipe initial send failed\n");
                ok = 0;
            }
        }
        for (int i = 0; i < PIPE_WARMUP && ok; i++) {
            Slot s;
            if (!atomic_queue_pop(&st.aq[2], &s)) {
                fprintf(stderr, "thread_ref: pipe warmup recv failed\n");
                ok = 0;
                break;
            }
            if (!atomic_queue_push(&st.aq[0], s)) {
                fprintf(stderr, "thread_ref: pipe warmup send failed\n");
                ok = 0;
            }
        }
        if (ok) {
            int64_t t0 = now_ns();
            for (int64_t c = 0; c < chunks; c++) {
                Slot s;
                if (!atomic_queue_pop(&st.aq[2], &s)) {
                    fprintf(stderr, "thread_ref: pipe timed recv failed at chunk %" PRId64 "\n", c);
                    ok = 0;
                    break;
                }
                if (!atomic_queue_push(&st.aq[0], s)) {
                    fprintf(stderr, "thread_ref: pipe timed send failed at chunk %" PRId64 "\n", c);
                    ok = 0;
                    break;
                }
            }
            elapsed_ns = now_ns() - t0;
        }
        for (int i = 0; i < PIPE_W && ok; i++) {
            Slot s;
            if (!atomic_queue_pop(&st.aq[2], &s) || s.ptr == NULL) {
                fprintf(stderr, "thread_ref: pipe drain recv failed\n");
                ok = 0;
                break;
            }
            returned[i] = s.ptr;
        }
        if (ok) {
            Slot nil;
            nil.ptr = NULL;
            if (!atomic_queue_push(&st.aq[0], nil)) {
                fprintf(stderr, "thread_ref: pipe sentinel send failed\n");
                ok = 0;
            }
        }
        if (!ok) {
            for (int i = 0; i < 3; i++) {
                atomic_queue_abort(&st.aq[i]);
            }
        }
    }

    check_pthread(pthread_join(relay1, NULL), "pthread_join");
    check_pthread(pthread_join(relay2, NULL), "pthread_join");

    int64_t expected_count = (int64_t)PIPE_W + PIPE_WARMUP + chunks;
    int counts_ok = ok && st.error[0] == 0 && st.error[1] == 0 &&
        st.count[0] == expected_count && st.count[1] == expected_count;
    int pattern_ok = ok;
    if (ok) {
        for (int i = 0; i < PIPE_W; i++) {
            if (returned[i] == NULL || !check_pattern(returned[i], chunk_bytes)) {
                pattern_ok = 0;
                if (returned[i] != NULL) {
                    fprintf(stderr, "thread_ref: pipe buffer %d pattern mismatch\n", i);
                }
                break;
            }
        }
    }
    if (!counts_ok) {
        fprintf(stderr,
            "thread_ref: pipe count verification failed: relay1 %" PRId64
            " relay2 %" PRId64 " expected %" PRId64 " errors %d/%d\n",
            st.count[0], st.count[1], expected_count, st.error[0], st.error[1]);
    }

    pipe_cleanup(&st);
    for (int i = 0; i < PIPE_W; i++) {
        free(bufs[i]);
    }
    if (!counts_ok || !pattern_ok) {
        return 1;
    }

    printf("isolation none\n");
    printf("threads 3\n");
    printf("mechanism %s\n", mechanism_name(st.mech));
    printf("verified chunks %" PRId64 " chunk_bytes %" PRId64 "\n", chunks, chunk_bytes_i);
    printf("elapsed_ns %" PRId64 "\n", elapsed_ns);
    if (elapsed_ns <= 0) {
        fprintf(stderr, "thread_ref: pipe elapsed_ns is not positive\n");
        return 1;
    }
    int64_t gbps_milli = (int64_t)((__int128)chunks * chunk_bytes_i * 1000 / elapsed_ns);
    printf("gbps_milli %" PRId64 "\n", gbps_milli);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        usage();
        return 2;
    }
    const char *cmd = argv[1];
    int sub_argc = argc - 2;
    char **sub_argv = argv + 2;
    if (strcmp(cmd, "pingpong") == 0) {
        return cmd_pingpong(sub_argc, sub_argv);
    }
    if (strcmp(cmd, "worker") == 0) {
        return cmd_worker(sub_argc, sub_argv);
    }
    if (strcmp(cmd, "pipe") == 0) {
        return cmd_pipe(sub_argc, sub_argv);
    }
    usage();
    return 2;
}
