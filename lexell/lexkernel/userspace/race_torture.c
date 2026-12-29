#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef RACE_SEED
#define RACE_SEED 42ULL
#endif

#ifndef FUTEX_WAIT
#define FUTEX_WAIT 0
#endif
#ifndef FUTEX_WAKE
#define FUTEX_WAKE 1
#endif
#ifndef FUTEX_REQUEUE
#define FUTEX_REQUEUE 3
#endif
#ifndef FUTEX_PRIVATE_FLAG
#define FUTEX_PRIVATE_FLAG 128
#endif
#ifndef __NR_futex
#define __NR_futex 202
#endif
#ifndef __NR_memfd_create
#define __NR_memfd_create 319
#endif
#ifndef __NR_getcpu
#define __NR_getcpu 309
#endif
#ifndef __NR_gettid
#define __NR_gettid 186
#endif
#ifndef __NR_tgkill
#define __NR_tgkill 234
#endif
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif

/* Deterministic xorshift64* PRNG */
static uint64_t rng_next(uint64_t *state) {
    uint64_t x = *state;
    if (x == 0) {
        x = 0x9e3779b97f4a7c15ULL;
    }
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    *state = x;
    return x * 0x2545f4914f6cdd1dULL;
}

static void fail_msg(const char *where, const char *detail) {
    fprintf(stderr, "[race_torture] RACE_FAIL in %s: %s (errno=%d: %s)\n",
            where, detail, errno, strerror(errno));
    fflush(stderr);
    _exit(1);
}

static void jitter_us(uint64_t *rng, unsigned max_us) {
    if (max_us == 0) return;
    unsigned d = (unsigned)(rng_next(rng) % (uint64_t)(max_us + 1));
    if (d == 0) {
        sched_yield();
        return;
    }
    struct timespec ts;
    ts.tv_sec = d / 1000000U;
    ts.tv_nsec = (long)((d % 1000000U) * 1000U);
    nanosleep(&ts, NULL);
}

static int get_current_cpu(void) {
    unsigned cpu = 0, node = 0;
    long r = syscall(__NR_getcpu, &cpu, &node, NULL);
    if (r == 0) return (int)cpu;
    return -1;
}

static long sys_futex(volatile uint32_t *uaddr, int op, uint32_t val,
                      const struct timespec *timeout,
                      volatile uint32_t *uaddr2, uint32_t val3) {
    return syscall(__NR_futex, (void *)uaddr, op, val, timeout, (void *)uaddr2, val3);
}

static int set_nonblock(int fd, int on) {
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags < 0) return -1;
    if (on) flags |= O_NONBLOCK;
    else flags &= ~O_NONBLOCK;
    return fcntl(fd, F_SETFL, flags);
}

static size_t fill_pipe_until_full(int wfd) {
    if (set_nonblock(wfd, 1) != 0) fail_msg("fill_pipe", "F_SETFL O_NONBLOCK failed");
    uint8_t chunk[4096];
    memset(chunk, 0xA5, sizeof(chunk));
    size_t total = 0;
    for (;;) {
        ssize_t n = write(wfd, chunk, sizeof(chunk));
        if (n > 0) {
            total += (size_t)n;
        } else if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            break;
        } else {
            fail_msg("fill_pipe", "unexpected write error");
        }
    }
    if (set_nonblock(wfd, 0) != 0) fail_msg("fill_pipe", "clear O_NONBLOCK failed");
    return total;
}

/* =========================================================================
 * Scenario A: Async SIGKILL Mid-Blocking-Syscall + Immediate TCB Reuse Storm
 * ========================================================================= */
enum wait_kind {
    WK_PIPE_READ = 0,
    WK_PIPE_WRITE = 1,
    WK_UNIX_STREAM = 2,
    WK_UNIX_SEQPACKET = 3,
    WK_POLL = 4,
    WK_EPOLL = 5,
    WK_FUTEX = 6,
    WK_NANOSLEEP = 7,
    WK_COUNT = 8
};

struct scen_a_stats {
    int waves;
    int killed;
    int reused;
    int probes_ok;
};

static void run_blocking_child(int kind, int p_read_fd, int p_write_fd,
                               int us_stream_fd, int us_seq_fd,
                               int shared_epfd, volatile uint32_t *shm_futex,
                               uint64_t child_seed) {
    uint8_t buf[4096];
    memset(buf, 0x5A, sizeof(buf));
    for (;;) {
        switch (kind) {
        case WK_PIPE_READ:
            (void)read(p_read_fd, buf, 64);
            break;
        case WK_PIPE_WRITE:
            (void)write(p_write_fd, buf, sizeof(buf));
            break;
        case WK_UNIX_STREAM:
            (void)recv(us_stream_fd, buf, 64, 0);
            break;
        case WK_UNIX_SEQPACKET:
            (void)recv(us_seq_fd, buf, 64, 0);
            break;
        case WK_POLL: {
            struct pollfd pfds[3];
            pfds[0].fd = p_read_fd;    pfds[0].events = POLLIN; pfds[0].revents = 0;
            pfds[1].fd = us_stream_fd; pfds[1].events = POLLIN; pfds[1].revents = 0;
            pfds[2].fd = us_seq_fd;    pfds[2].events = POLLIN; pfds[2].revents = 0;
            (void)poll(pfds, 3, 10000);
            break;
        }
        case WK_EPOLL: {
            struct epoll_event evs[4];
            if ((child_seed & 1) == 0) {
                /* Wait on parent's shared epoll fd */
                (void)epoll_wait(shared_epfd, evs, 4, 10000);
            } else {
                /* Wait on a private child epoll fd watching shared pipes/sockets */
                int ep = epoll_create1(EPOLL_CLOEXEC);
                if (ep >= 0) {
                    struct epoll_event e;
                    e.events = EPOLLIN; e.data.u32 = 1;
                    (void)epoll_ctl(ep, EPOLL_CTL_ADD, p_read_fd, &e);
                    e.data.u32 = 2;
                    (void)epoll_ctl(ep, EPOLL_CTL_ADD, us_stream_fd, &e);
                    e.data.u32 = 3;
                    (void)epoll_ctl(ep, EPOLL_CTL_ADD, us_seq_fd, &e);
                    (void)epoll_wait(ep, evs, 4, 10000);
                    close(ep);
                }
            }
            break;
        }
        case WK_FUTEX:
            (void)sys_futex(&shm_futex[0], FUTEX_WAIT, 0, NULL, NULL, 0);
            break;
        case WK_NANOSLEEP: {
            struct timespec ts = { 10, 0 };
            (void)nanosleep(&ts, NULL);
            break;
        }
        default:
            break;
        }
        /* Keep blocking forever until SIGKILL arrives */
        struct timespec fallback = { 10, 0 };
        (void)nanosleep(&fallback, NULL);
    }
}

static void verify_scen_a_endpoints(int p_read[2], int p_write[2],
                                    int us_stream[2], int us_seq[2],
                                    int shared_epfd, volatile uint32_t *shm_futex,
                                    int wave) {
    uint8_t tok[16], rbuf[16];
    for (int i = 0; i < 16; i++) tok[i] = (uint8_t)((wave * 31 + i * 17) & 0xff);

    /* 1. Pipe read + shared epoll liveness */
    if (write(p_read[1], tok, sizeof(tok)) != (ssize_t)sizeof(tok))
        fail_msg("scen_a_probe", "write(p_read[1]) failed");
    struct epoll_event evs[4];
    int n = epoll_wait(shared_epfd, evs, 4, 200);
    if (n < 1) fail_msg("scen_a_probe", "shared epoll_wait missed p_read readiness");
    struct pollfd pfd = { .fd = p_read[0], .events = POLLIN, .revents = 0 };
    if (poll(&pfd, 1, 200) != 1 || !(pfd.revents & POLLIN))
        fail_msg("scen_a_probe", "poll missed p_read readiness");
    memset(rbuf, 0, sizeof(rbuf));
    if (read(p_read[0], rbuf, sizeof(rbuf)) != (ssize_t)sizeof(rbuf) ||
        memcmp(rbuf, tok, sizeof(tok)) != 0)
        fail_msg("scen_a_probe", "p_read data mismatch");

    /* 2. Full pipe drain + write liveness, then refill */
    uint8_t drain[512];
    if (read(p_write[0], drain, sizeof(drain)) != (ssize_t)sizeof(drain))
        fail_msg("scen_a_probe", "drain p_write[0] failed");
    if (write(p_write[1], drain, sizeof(drain)) != (ssize_t)sizeof(drain))
        fail_msg("scen_a_probe", "refill write(p_write[1]) failed");
    (void)fill_pipe_until_full(p_write[1]);

    /* 3. UNIX SOCK_STREAM liveness */
    if (send(us_stream[1], tok, sizeof(tok), 0) != (ssize_t)sizeof(tok))
        fail_msg("scen_a_probe", "send(us_stream) failed");
    n = epoll_wait(shared_epfd, evs, 4, 200);
    if (n < 1) fail_msg("scen_a_probe", "shared epoll_wait missed us_stream readiness");
    memset(rbuf, 0, sizeof(rbuf));
    if (recv(us_stream[0], rbuf, sizeof(rbuf), 0) != (ssize_t)sizeof(rbuf) ||
        memcmp(rbuf, tok, sizeof(tok)) != 0)
        fail_msg("scen_a_probe", "us_stream data mismatch");

    /* 4. UNIX SOCK_SEQPACKET liveness */
    if (send(us_seq[1], tok, sizeof(tok), 0) != (ssize_t)sizeof(tok))
        fail_msg("scen_a_probe", "send(us_seq) failed");
    n = epoll_wait(shared_epfd, evs, 4, 200);
    if (n < 1) fail_msg("scen_a_probe", "shared epoll_wait missed us_seq readiness");
    memset(rbuf, 0, sizeof(rbuf));
    if (recv(us_seq[0], rbuf, sizeof(rbuf), 0) != (ssize_t)sizeof(rbuf) ||
        memcmp(rbuf, tok, sizeof(tok)) != 0)
        fail_msg("scen_a_probe", "us_seq data mismatch");

    /* 5. Shared futex liveness: fork a fresh waiter, wake it, verify clean exit */
    shm_futex[1] = 0;
    shm_futex[2] = 0;
    pid_t fp = fork();
    if (fp < 0) fail_msg("scen_a_probe", "fork futex probe failed");
    if (fp == 0) {
        shm_futex[2] = 1;
        while (shm_futex[1] == 0) {
            (void)sys_futex(&shm_futex[1], FUTEX_WAIT, 0, NULL, NULL, 0);
        }
        _exit(55);
    }
    while (shm_futex[2] == 0) sched_yield();
    struct timespec brief = { 0, 1000000L }; /* 1 ms */
    nanosleep(&brief, NULL);
    shm_futex[1] = 1;
    (void)sys_futex(&shm_futex[1], FUTEX_WAKE, 1, NULL, NULL, 0);
    int st = 0;
    if (waitpid(fp, &st, 0) != fp || !WIFEXITED(st) || WEXITSTATUS(st) != 55)
        fail_msg("scen_a_probe", "futex probe child failed to wake/exit cleanly");
}

static struct scen_a_stats scenario_a_sigkill_reuse(uint64_t seed) {
    uint64_t rng = seed ^ 0xA11CE5EED0000001ULL;
    struct scen_a_stats stats = { 0, 0, 0, 0 };

    int p_read[2], p_write[2], us_stream[2], us_seq[2];
    if (pipe2(p_read, 0) != 0) fail_msg("scen_a", "pipe2(p_read)");
    if (pipe2(p_write, 0) != 0) fail_msg("scen_a", "pipe2(p_write)");
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, us_stream) != 0) fail_msg("scen_a", "socketpair(STREAM)");
    if (socketpair(AF_UNIX, SOCK_SEQPACKET, 0, us_seq) != 0) fail_msg("scen_a", "socketpair(SEQPACKET)");

    (void)fill_pipe_until_full(p_write[1]);

    int shared_epfd = epoll_create1(EPOLL_CLOEXEC);
    if (shared_epfd < 0) fail_msg("scen_a", "epoll_create1");
    struct epoll_event ev;
    ev.events = EPOLLIN; ev.data.u32 = 10;
    if (epoll_ctl(shared_epfd, EPOLL_CTL_ADD, p_read[0], &ev) != 0) fail_msg("scen_a", "epoll ADD p_read");
    ev.data.u32 = 11;
    if (epoll_ctl(shared_epfd, EPOLL_CTL_ADD, us_stream[0], &ev) != 0) fail_msg("scen_a", "epoll ADD us_stream");
    ev.data.u32 = 12;
    if (epoll_ctl(shared_epfd, EPOLL_CTL_ADD, us_seq[0], &ev) != 0) fail_msg("scen_a", "epoll ADD us_seq");

    volatile uint32_t *shm_futex = (volatile uint32_t *)mmap(
        NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shm_futex == MAP_FAILED) fail_msg("scen_a", "mmap MAP_SHARED futex");
    shm_futex[0] = 0;

    const int WAVES = 44;
    for (int w = 0; w < WAVES; w++) {
        pid_t kids[4];
        int kinds[4];
        if (w < 34) {
            /* 4 distinct wait kinds per wave covering all 8 blocking wait states */
            int base = (w * 4) % WK_COUNT;
            for (int i = 0; i < 4; i++) {
                kinds[i] = (base + i) % WK_COUNT;
            }
            /* Fisher-Yates shuffle within the wave */
            for (int i = 3; i > 0; i--) {
                int j = (int)(rng_next(&rng) % (uint64_t)(i + 1));
                int tmp = kinds[i]; kinds[i] = kinds[j]; kinds[j] = tmp;
            }
        } else {
            /* Contended waves: multiple children parked on the SAME resource */
            int hot = (int)(rng_next(&rng) % WK_COUNT);
            kinds[0] = hot;
            kinds[1] = hot;
            kinds[2] = (hot + 1) % WK_COUNT;
            kinds[3] = (hot + 2) % WK_COUNT;
        }

        for (int i = 0; i < 4; i++) {
            uint64_t cseed = rng_next(&rng);
            pid_t pid = fork();
            if (pid < 0) fail_msg("scen_a", "fork blocking child failed");
            if (pid == 0) {
                run_blocking_child(kinds[i], p_read[0], p_write[1],
                                   us_stream[0], us_seq[0],
                                   shared_epfd, shm_futex, cseed);
                _exit(99);
            }
            kids[i] = pid;
        }

        /* Randomized jitter 0..3 ms before firing SIGKILL */
        jitter_us(&rng, 3000);

        /* Fire SIGKILL in randomized order */
        int order[4] = { 0, 1, 2, 3 };
        for (int i = 3; i > 0; i--) {
            int j = (int)(rng_next(&rng) % (uint64_t)(i + 1));
            int tmp = order[i]; order[i] = order[j]; order[j] = tmp;
        }
        for (int i = 0; i < 4; i++) {
            if (kill(kids[order[i]], SIGKILL) != 0)
                fail_msg("scen_a", "kill(SIGKILL) failed");
            if ((rng_next(&rng) & 3) == 0) jitter_us(&rng, 300);
        }

        /* Reap every killed child cleanly */
        for (int i = 0; i < 4; i++) {
            int st = 0;
            pid_t r = waitpid(kids[i], &st, 0);
            if (r != kids[i]) fail_msg("scen_a", "waitpid returned wrong pid");
            if (!WIFSIGNALED(st) || WTERMSIG(st) != SIGKILL) {
                fprintf(stderr, "[race_torture] RACE_FAIL scen_a wave=%d kind=%d unexpected status=0x%x\n",
                        w, kinds[i], st);
                fflush(stderr);
                _exit(1);
            }
            stats.killed++;
        }

        /* Immediate TCB slot reuse storm: fork 2 short-lived replacement tasks */
        pid_t rep[2];
        for (int r = 0; r < 2; r++) {
            pid_t rp = fork();
            if (rp < 0) fail_msg("scen_a", "fork reuse child failed");
            if (rp == 0) {
                int tp[2];
                if (pipe2(tp, O_CLOEXEC) != 0) _exit(2);
                char c = (char)('A' + r), out = 0;
                if (write(tp[1], &c, 1) != 1 || read(tp[0], &out, 1) != 1 || out != c) _exit(3);
                close(tp[0]);
                close(tp[1]);
                sched_yield();
                _exit(42);
            }
            rep[r] = rp;
        }
        for (int r = 0; r < 2; r++) {
            int st = 0;
            if (waitpid(rep[r], &st, 0) != rep[r] || !WIFEXITED(st) || WEXITSTATUS(st) != 42)
                fail_msg("scen_a", "reuse child failed");
            stats.reused++;
        }

        /* Periodic endpoint liveness probe */
        if ((w % 11) == 10 || w == WAVES - 1) {
            verify_scen_a_endpoints(p_read, p_write, us_stream, us_seq, shared_epfd, shm_futex, w);
            stats.probes_ok++;
        }
        stats.waves++;
    }

    munmap((void *)shm_futex, 4096);
    close(shared_epfd);
    close(p_read[0]); close(p_read[1]);
    close(p_write[0]); close(p_write[1]);
    close(us_stream[0]); close(us_stream[1]);
    close(us_seq[0]); close(us_seq[1]);
    return stats;
}

/* =========================================================================
 * Scenario B: 4-Core Shared-FD + epoll + mmap/munmap TLB Shootdown + SIGUSR1 Storm
 * ========================================================================= */
static atomic_int g_sigusr1_hits = 0;
static atomic_int g_sigusr1_bad = 0;
static atomic_int g_scen_b_ready = 0;
static atomic_int g_scen_b_go = 0;
static atomic_int g_scen_b_done_workers = 0;
static atomic_uint g_scen_b_cpu_mask = 0;
static int g_scen_b_epfd = -1;
static volatile uint32_t g_scen_b_futex_a = 0;
static volatile uint32_t g_scen_b_futex_b = 0;
static atomic_int g_scen_b_tids[4];

static void sigusr1_handler(int sig) {
    if (sig != SIGUSR1) {
        atomic_fetch_add(&g_sigusr1_bad, 1);
    }
    /* Exercise a tiny amount of FP inside the handler to verify XMM isolation */
    volatile double x = 1.25;
    x = x * 3.5 + 0.75;
    if (x < 5.0) atomic_fetch_add(&g_sigusr1_bad, 1);
    atomic_fetch_add(&g_sigusr1_hits, 1);
}

struct scen_b_worker_arg {
    int idx;
    uint64_t seed;
    int ops_done;
    double sse_got;
    double sse_expected;
    int failed;
    char fail_reason[96];
};

static double expected_sse_val(int idx, int iters) {
    double acc = 1.0 + (double)idx * 0.375;
    for (int i = 0; i < iters; i++) {
        acc = acc * 1.000125 + 0.00025 * (double)((i & 7) + 1);
    }
    return acc;
}

static void record_cpu(void) {
    int c = get_current_cpu();
    if (c >= 0 && c < 32) {
        atomic_fetch_or(&g_scen_b_cpu_mask, (1U << (unsigned)c));
    }
}

static void *scen_b_vm_worker(void *raw) {
    struct scen_b_worker_arg *arg = (struct scen_b_worker_arg *)raw;
    uint64_t rng = arg->seed;
    const int ITERS = 110;
    atomic_store(&g_scen_b_tids[arg->idx], (int)syscall(__NR_gettid));
    record_cpu();
    atomic_fetch_add(&g_scen_b_ready, 1);
    while (atomic_load(&g_scen_b_go) == 0) sched_yield();

    double acc = 1.0 + (double)arg->idx * 0.375;
    for (int i = 0; i < ITERS; i++) {
        record_cpu();
        size_t pages = 1U + (size_t)(rng_next(&rng) % 16U); /* 4 KiB..64 KiB */
        size_t len = pages * 4096U;
        int use_memfd = (int)((rng_next(&rng) % 3U) == 0);
        int mfd = -1;
        void *p = MAP_FAILED;

        if (use_memfd) {
            mfd = (int)syscall(__NR_memfd_create, "rt_mfd", MFD_CLOEXEC);
            if (mfd < 0) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "memfd_create failed errno=%d", errno);
                arg->failed = 1;
                break;
            }
            if (ftruncate(mfd, (off_t)len) != 0) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "ftruncate(memfd) failed errno=%d", errno);
                close(mfd);
                arg->failed = 1;
                break;
            }
            p = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
        } else {
            p = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        }

        if (p == MAP_FAILED) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "mmap(%zu) failed errno=%d", len, errno);
            if (mfd >= 0) close(mfd);
            arg->failed = 1;
            break;
        }

        uint8_t *bytes = (uint8_t *)p;
        uint8_t pat = (uint8_t)((arg->idx * 53 + i * 19 + 7) & 0xff);
        for (size_t pg = 0; pg < pages; pg++) {
            bytes[pg * 4096U] = (uint8_t)(pat ^ (uint8_t)pg);
            bytes[pg * 4096U + 4095U] = (uint8_t)(pat + (uint8_t)pg);
        }

        /* mprotect RO -> RW (forces PTE updates + cross-core TLB shootdowns) */
        if (mprotect(p, len, PROT_READ) != 0) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "mprotect(RO) failed errno=%d", errno);
            munmap(p, len);
            if (mfd >= 0) close(mfd);
            arg->failed = 1;
            break;
        }
        for (size_t pg = 0; pg < pages; pg++) {
            if (bytes[pg * 4096U] != (uint8_t)(pat ^ (uint8_t)pg)) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "RO readback mismatch pg=%zu", pg);
                arg->failed = 1;
                break;
            }
        }
        if (arg->failed) {
            munmap(p, len);
            if (mfd >= 0) close(mfd);
            break;
        }

        if (use_memfd) {
            /* Kernel security invariant: RO PTE_SHARED mappings refuse mprotect -> RW (-EACCES). */
            errno = 0;
            if (mprotect(p, len, PROT_READ | PROT_WRITE) != -1 || errno != EACCES) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason),
                         "memfd mprotect(RO->RW) expected EACCES, got errno=%d", errno);
                munmap(p, len);
                if (mfd >= 0) close(mfd);
                arg->failed = 1;
                break;
            }
        } else {
            if (mprotect(p, len, PROT_READ | PROT_WRITE) != 0) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "mprotect(RW) failed errno=%d", errno);
                munmap(p, len);
                arg->failed = 1;
                break;
            }
        }

        if (!use_memfd) {
            /* MADV_DONTNEED -> verify zero-fill */
            if (madvise(p, len, MADV_DONTNEED) != 0) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "madvise(DONTNEED) failed errno=%d", errno);
                munmap(p, len);
                arg->failed = 1;
                break;
            }
            if (bytes[0] != 0 || bytes[(pages - 1) * 4096U] != 0) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "MADV_DONTNEED not zero-filled");
                munmap(p, len);
                arg->failed = 1;
                break;
            }
            bytes[0] = 0xEE;
        } else {
            if (bytes[(pages - 1) * 4096U + 4095U] != (uint8_t)(pat + (uint8_t)(pages - 1))) {
                snprintf(arg->fail_reason, sizeof(arg->fail_reason), "memfd RO tail readback mismatch");
                munmap(p, len);
                if (mfd >= 0) close(mfd);
                arg->failed = 1;
                break;
            }
        }

        if (munmap(p, len) != 0) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "munmap failed errno=%d", errno);
            if (mfd >= 0) close(mfd);
            arg->failed = 1;
            break;
        }
        if (mfd >= 0) close(mfd);

        acc = acc * 1.000125 + 0.00025 * (double)((i & 7) + 1);
        arg->ops_done++;
    }

    arg->sse_got = acc;
    arg->sse_expected = expected_sse_val(arg->idx, ITERS);
    atomic_fetch_add(&g_scen_b_done_workers, 1);
    return NULL;
}

static void *scen_b_fd_worker(void *raw) {
    struct scen_b_worker_arg *arg = (struct scen_b_worker_arg *)raw;
    uint64_t rng = arg->seed;
    const int ITERS = 110;
    const int priv_dup_slot = 60 + arg->idx; /* dedicated high FD slot */
    const int shared_dup_slot = 70;          /* deliberately contested dup2/close slot */

    atomic_store(&g_scen_b_tids[arg->idx], (int)syscall(__NR_gettid));
    record_cpu();
    atomic_fetch_add(&g_scen_b_ready, 1);
    while (atomic_load(&g_scen_b_go) == 0) sched_yield();

    double acc = 1.0 + (double)arg->idx * 0.375;
    for (int i = 0; i < ITERS; i++) {
        record_cpu();
        int p[2] = { -1, -1 };
        int sv[2] = { -1, -1 };
        if (pipe2(p, O_NONBLOCK | O_CLOEXEC) != 0) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "pipe2 failed errno=%d", errno);
            arg->failed = 1;
            break;
        }
        if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0, sv) != 0) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "socketpair failed errno=%d", errno);
            close(p[0]); close(p[1]);
            arg->failed = 1;
            break;
        }

        /* Dedicated dup2 + write/read verification */
        int d = dup2(p[1], priv_dup_slot);
        if (d != priv_dup_slot) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "dup2(priv) failed d=%d errno=%d", d, errno);
            close(p[0]); close(p[1]); close(sv[0]); close(sv[1]);
            arg->failed = 1;
            break;
        }

        /* Shared epoll ADD -> write -> MOD -> epoll_wait -> read -> DEL */
        struct epoll_event ev;
        ev.events = EPOLLIN;
        ev.data.u64 = ((uint64_t)(unsigned)arg->idx << 32) | (uint64_t)(unsigned)i;
        int added_p = (epoll_ctl(g_scen_b_epfd, EPOLL_CTL_ADD, p[0], &ev) == 0);
        int added_s = (epoll_ctl(g_scen_b_epfd, EPOLL_CTL_ADD, sv[0], &ev) == 0);

        uint8_t msg[8];
        for (int k = 0; k < 8; k++) msg[k] = (uint8_t)((arg->idx * 17 + i + k) & 0xff);
        ssize_t wn = write(priv_dup_slot, msg, sizeof(msg));
        if (wn != (ssize_t)sizeof(msg)) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "write(dup) failed wn=%zd errno=%d", wn, errno);
            arg->failed = 1;
        }
        ssize_t sn = send(sv[1], msg, sizeof(msg), 0);
        if (sn != (ssize_t)sizeof(msg)) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "send(sv) failed sn=%zd errno=%d", sn, errno);
            arg->failed = 1;
        }

        if (added_p) {
            ev.events = EPOLLIN | EPOLLRDHUP;
            (void)epoll_ctl(g_scen_b_epfd, EPOLL_CTL_MOD, p[0], &ev);
        }
        struct epoll_event out_evs[8];
        (void)epoll_wait(g_scen_b_epfd, out_evs, 8, (i & 7) == 0 ? 1 : 0);

        uint8_t rbuf[8];
        memset(rbuf, 0, sizeof(rbuf));
        if (!arg->failed && (read(p[0], rbuf, sizeof(rbuf)) != (ssize_t)sizeof(rbuf) ||
                             memcmp(rbuf, msg, sizeof(msg)) != 0)) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "pipe readback mismatch");
            arg->failed = 1;
        }
        memset(rbuf, 0, sizeof(rbuf));
        if (!arg->failed && (recv(sv[0], rbuf, sizeof(rbuf), 0) != (ssize_t)sizeof(rbuf) ||
                             memcmp(rbuf, msg, sizeof(msg)) != 0)) {
            snprintf(arg->fail_reason, sizeof(arg->fail_reason), "socketpair readback mismatch");
            arg->failed = 1;
        }

        if (added_p) (void)epoll_ctl(g_scen_b_epfd, EPOLL_CTL_DEL, p[0], NULL);
        if (added_s) (void)epoll_ctl(g_scen_b_epfd, EPOLL_CTL_DEL, sv[0], NULL);

        /* Contended shared FD slot dup2/close race (errors expected & harmless) */
        if ((rng_next(&rng) & 1) == 0) {
            (void)dup2(sv[1], shared_dup_slot);
            if ((rng_next(&rng) & 1) == 0) {
                (void)close(shared_dup_slot);
            }
        }

        close(priv_dup_slot);
        close(p[0]); close(p[1]);
        close(sv[0]); close(sv[1]);

        /* Cross-core futex WAIT/WAKE/REQUEUE churn between Threads 2 & 3 */
        if (arg->idx == 2) {
            struct timespec short_to = { 0, 500000L }; /* 0.5 ms */
            if ((i & 3) == 0) {
                (void)sys_futex(&g_scen_b_futex_a, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 0, &short_to, NULL, 0);
            } else {
                (void)sys_futex(&g_scen_b_futex_b, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 1, NULL, NULL, 0);
            }
        } else {
            if ((i & 3) == 0) {
                (void)sys_futex(&g_scen_b_futex_a, FUTEX_REQUEUE | FUTEX_PRIVATE_FLAG, 1,
                                (const struct timespec *)(uintptr_t)1, &g_scen_b_futex_b, 0);
                (void)sys_futex(&g_scen_b_futex_b, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 4, NULL, NULL, 0);
            } else {
                (void)sys_futex(&g_scen_b_futex_a, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 2, NULL, NULL, 0);
            }
        }

        if (arg->failed) break;
        acc = acc * 1.000125 + 0.00025 * (double)((i & 7) + 1);
        arg->ops_done++;
    }

    /* Clean up contested slot best-effort */
    (void)close(shared_dup_slot);

    arg->sse_got = acc;
    arg->sse_expected = expected_sse_val(arg->idx, ITERS);
    atomic_fetch_add(&g_scen_b_done_workers, 1);
    return NULL;
}

struct scen_b_stats {
    int vm_ops;
    int fd_ops;
    int sigusr1_sent;
    int sigusr1_hits;
    unsigned cpu_mask;
    int cpu_count;
    int mt_kills;
};

static volatile uint32_t g_mt_kill_futex = 0;

static void *mt_kill_subthread(void *raw) {
    int id = (int)(intptr_t)raw;
    for (;;) {
        if (id == 0) {
            void *p = mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (p != MAP_FAILED) {
                ((volatile uint8_t *)p)[0] = 0x42;
                ((volatile uint8_t *)p)[4096] = 0x24;
                munmap(p, 8192);
            }
        } else if (id == 1) {
            int pf[2];
            if (pipe2(pf, O_NONBLOCK | O_CLOEXEC) == 0) {
                char b = 'X';
                (void)write(pf[1], &b, 1);
                (void)read(pf[0], &b, 1);
                close(pf[0]);
                close(pf[1]);
            }
        } else {
            struct timespec to = { 0, 2000000L }; /* 2 ms */
            (void)sys_futex(&g_mt_kill_futex, FUTEX_WAIT | FUTEX_PRIVATE_FLAG, 0, &to, NULL, 0);
        }
    }
    return NULL;
}

static struct scen_b_stats scenario_b_multicore_storm(uint64_t seed) {
    uint64_t rng = seed ^ 0xB0075700B0000002ULL;
    struct scen_b_stats stats = { 0, 0, 0, 0, 0, 0, 0 };

    atomic_store(&g_sigusr1_hits, 0);
    atomic_store(&g_sigusr1_bad, 0);
    atomic_store(&g_scen_b_ready, 0);
    atomic_store(&g_scen_b_go, 0);
    atomic_store(&g_scen_b_done_workers, 0);
    atomic_store(&g_scen_b_cpu_mask, 0);
    for (int i = 0; i < 4; i++) atomic_store(&g_scen_b_tids[i], 0);
    g_scen_b_futex_a = 0;
    g_scen_b_futex_b = 0;

    struct sigaction sa, old_sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sigusr1_handler;
    sa.sa_flags = SA_RESTART;
    sigemptyset(&sa.sa_mask);
    if (sigaction(SIGUSR1, &sa, &old_sa) != 0) fail_msg("scen_b", "sigaction(SIGUSR1)");

    g_scen_b_epfd = epoll_create1(EPOLL_CLOEXEC);
    if (g_scen_b_epfd < 0) fail_msg("scen_b", "epoll_create1");

    pthread_t threads[4];
    struct scen_b_worker_arg args[4];
    memset(args, 0, sizeof(args));
    for (int i = 0; i < 4; i++) {
        args[i].idx = i;
        args[i].seed = rng_next(&rng);
        void *(*fn)(void *) = (i < 2) ? scen_b_vm_worker : scen_b_fd_worker;
        if (pthread_create(&threads[i], NULL, fn, &args[i]) != 0)
            fail_msg("scen_b", "pthread_create failed");
    }

    while (atomic_load(&g_scen_b_ready) < 4) sched_yield();
    record_cpu();
    atomic_store(&g_scen_b_go, 1);

    /* Main thread drives a cross-core SIGUSR1 storm while workers run */
    pid_t self_pid = getpid();
    for (int s = 0; s < 160 && atomic_load(&g_scen_b_done_workers) < 4; s++) {
        int target = (int)(rng_next(&rng) % 4U);
        int tid = atomic_load(&g_scen_b_tids[target]);
        if (tid > 0) {
            if (syscall(__NR_tgkill, self_pid, tid, SIGUSR1) == 0) {
                stats.sigusr1_sent++;
            }
        }
        jitter_us(&rng, 400);
    }
    /* Wake any futex waiter just in case */
    (void)sys_futex(&g_scen_b_futex_a, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 4, NULL, NULL, 0);
    (void)sys_futex(&g_scen_b_futex_b, FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 4, NULL, NULL, 0);

    for (int i = 0; i < 4; i++) {
        if (pthread_join(threads[i], NULL) != 0) fail_msg("scen_b", "pthread_join failed");
    }

    close(g_scen_b_epfd);
    g_scen_b_epfd = -1;
    (void)sigaction(SIGUSR1, &old_sa, NULL);

    for (int i = 0; i < 4; i++) {
        if (args[i].failed) {
            fprintf(stderr, "[race_torture] RACE_FAIL scen_b worker %d failed: %s\n",
                    i, args[i].fail_reason);
            fflush(stderr);
            _exit(1);
        }
        double diff = fabs(args[i].sse_got - args[i].sse_expected);
        if (diff > 1e-6) {
            fprintf(stderr, "[race_torture] RACE_FAIL scen_b worker %d SSE/FPU corruption! got=%.12f exp=%.12f diff=%g\n",
                    i, args[i].sse_got, args[i].sse_expected, diff);
            fflush(stderr);
            _exit(1);
        }
        if (i < 2) stats.vm_ops += args[i].ops_done;
        else stats.fd_ops += args[i].ops_done;
    }

    if (atomic_load(&g_sigusr1_bad) != 0) {
        fail_msg("scen_b", "SIGUSR1 handler detected corrupted signal/FP state");
    }
    stats.sigusr1_hits = atomic_load(&g_sigusr1_hits);
    if (stats.sigusr1_sent > 0 && stats.sigusr1_hits == 0) {
        fail_msg("scen_b", "zero SIGUSR1 signals delivered during storm");
    }

    stats.cpu_mask = atomic_load(&g_scen_b_cpu_mask);
    int pop = 0;
    for (unsigned b = 0; b < 32; b++) {
        if (stats.cpu_mask & (1U << b)) pop++;
    }
    stats.cpu_count = pop;
    if (stats.cpu_count < 2) {
        fprintf(stderr, "[race_torture] RACE_FAIL scen_b did not spread across multiple cores (cpu_mask=0x%x)\n",
                stats.cpu_mask);
        fflush(stderr);
        _exit(1);
    }

    /* Part B2: Multi-threaded process (4 threads across Cores 0-3) SIGKILL teardown storm */
    for (int w = 0; w < 6; w++) {
        pid_t mt_pid = fork();
        if (mt_pid < 0) fail_msg("scen_b2", "fork mt child");
        if (mt_pid == 0) {
            pthread_t th[3];
            for (int t = 0; t < 3; t++) {
                (void)pthread_create(&th[t], NULL, mt_kill_subthread, (void *)(intptr_t)t);
            }
            for (;;) {
                int ep = epoll_create1(EPOLL_CLOEXEC);
                if (ep >= 0) {
                    struct epoll_event evs[2];
                    (void)epoll_wait(ep, evs, 2, 1);
                    close(ep);
                }
            }
            _exit(0);
        }
        jitter_us(&rng, 2500);
        if (kill(mt_pid, SIGKILL) != 0) fail_msg("scen_b2", "kill(SIGKILL) mt child");
        int st = 0;
        if (waitpid(mt_pid, &st, 0) != mt_pid || !WIFSIGNALED(st) || WTERMSIG(st) != SIGKILL)
            fail_msg("scen_b2", "waitpid mt child unexpected status");
        stats.mt_kills++;
    }

    return stats;
}

/* =========================================================================
 * Scenario C: Concurrent fork+COW+mprotect+execve + ext4 LexFsClientWait/flock/fcntl+SIGKILL
 * ========================================================================= */
static uint64_t cow_canary_word(uint64_t seed, int wave, size_t page, size_t word) {
    uint64_t v = seed ^ ((uint64_t)(unsigned)(wave + 1) * 0x9e3779b97f4a7c15ULL);
    v ^= (uint64_t)(page + 1) * 0xbf58476d1ce4e5b9ULL;
    v ^= (uint64_t)(word + 1) * 0x94d049bb133111ebULL;
    return v ^ (v >> 31);
}

struct scen_c_stats {
    int cow_waves;
    int exec_ok;
    int lexfs_kills;
    int fcntl_locks_ok;
    int flock_locks_ok;
};

static struct scen_c_stats scenario_c_cow_exec_lexfs(uint64_t seed) {
    uint64_t rng = seed ^ 0xC0FFEEC000000003ULL;
    struct scen_c_stats stats = { 0, 0, 0, 0, 0 };

    /* --- Part C1: 16-page COW + mprotect + MADV_DONTNEED + mid-COW SIGKILL --- */
    const size_t COW_PAGES = 16;
    const size_t COW_LEN = COW_PAGES * 4096U;
    uint64_t *cow_buf = (uint64_t *)mmap(
        NULL, COW_LEN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (cow_buf == MAP_FAILED) fail_msg("scen_c1", "mmap 16-page COW buffer");

    const size_t WORDS_PER_PAGE = 4096U / sizeof(uint64_t);
    for (int w = 0; w < 8; w++) {
        for (size_t pg = 0; pg < COW_PAGES; pg++) {
            for (size_t wd = 0; wd < WORDS_PER_PAGE; wd++) {
                cow_buf[pg * WORDS_PER_PAGE + wd] = cow_canary_word(seed, w, pg, wd);
            }
        }

        pid_t kids[4];
        int kill_kid[4] = { 0, 1, 0, 1 };
        for (int c = 0; c < 4; c++) {
            uint64_t cseed = rng_next(&rng);
            pid_t pid = fork();
            if (pid < 0) fail_msg("scen_c1", "fork COW child failed");
            if (pid == 0) {
                uint64_t crng = cseed;
                uint64_t tag = 0xDEAD000000000000ULL | (uint64_t)(unsigned)getpid();
                /* Touch all 16 pages in randomized order + mprotect + MADV_DONTNEED */
                for (int round = 0; round < 2; round++) {
                    size_t start_pg = (size_t)(rng_next(&crng) % COW_PAGES);
                    for (size_t step = 0; step < COW_PAGES; step++) {
                        size_t pg = (start_pg + step) % COW_PAGES;
                        uint64_t *pg_ptr = cow_buf + pg * WORDS_PER_PAGE;
                        if (round == 0) {
                            /* Verify inherited canary before writing */
                            if (pg_ptr[0] != cow_canary_word(seed, w, pg, 0) ||
                                pg_ptr[WORDS_PER_PAGE - 1] != cow_canary_word(seed, w, pg, WORDS_PER_PAGE - 1)) {
                                _exit(10);
                            }
                        }
                        if ((pg & 3U) == 1U) {
                            if (mprotect(pg_ptr, 4096, PROT_READ) != 0) _exit(11);
                            if (mprotect(pg_ptr, 4096, PROT_READ | PROT_WRITE) != 0) _exit(12);
                        }
                        if ((pg & 3U) == 2U && round == 1) {
                            if (madvise(pg_ptr, 4096, MADV_DONTNEED) != 0) _exit(13);
                            if (pg_ptr[0] != 0 || pg_ptr[WORDS_PER_PAGE - 1] != 0) _exit(14);
                        }
                        pg_ptr[0] = tag ^ pg;
                        pg_ptr[WORDS_PER_PAGE / 2] = tag + pg;
                        pg_ptr[WORDS_PER_PAGE - 1] = ~tag ^ pg;
                    }
                }
                if (kill_kid[c]) {
                    /* Stay alive briefly so parent SIGKILL can catch us mid-COW or right after */
                    struct timespec ts = { 0, 5000000L };
                    nanosleep(&ts, NULL);
                }
                _exit(0);
            }
            kids[c] = pid;
        }

        /* Kill selected children mid-COW after randomized jitter */
        jitter_us(&rng, 800);
        for (int c = 0; c < 4; c++) {
            if (kill_kid[c]) {
                (void)kill(kids[c], SIGKILL);
            }
        }
        for (int c = 0; c < 4; c++) {
            int st = 0;
            if (waitpid(kids[c], &st, 0) != kids[c]) fail_msg("scen_c1", "waitpid COW child");
            if (kill_kid[c]) {
                if (!((WIFSIGNALED(st) && WTERMSIG(st) == SIGKILL) ||
                      (WIFEXITED(st) && WEXITSTATUS(st) == 0))) {
                    fprintf(stderr, "[race_torture] RACE_FAIL scen_c1 wave=%d killed child bad status=0x%x\n", w, st);
                    fflush(stderr);
                    _exit(1);
                }
            } else {
                if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
                    fprintf(stderr, "[race_torture] RACE_FAIL scen_c1 wave=%d child exited status=0x%x\n", w, st);
                    fflush(stderr);
                    _exit(1);
                }
            }
        }

        /* Verify 100% of parent's 16 pages are untouched */
        for (size_t pg = 0; pg < COW_PAGES; pg++) {
            for (size_t wd = 0; wd < WORDS_PER_PAGE; wd++) {
                uint64_t got = cow_buf[pg * WORDS_PER_PAGE + wd];
                uint64_t exp = cow_canary_word(seed, w, pg, wd);
                if (got != exp) {
                    fprintf(stderr, "[race_torture] RACE_FAIL scen_c1 COW CORRUPTION wave=%d pg=%zu wd=%zu got=0x%llx exp=0x%llx\n",
                            w, pg, wd, (unsigned long long)got, (unsigned long long)exp);
                    fflush(stderr);
                    _exit(1);
                }
            }
        }
        stats.cow_waves++;
    }
    if (munmap(cow_buf, COW_LEN) != 0) fail_msg("scen_c1", "munmap COW buffer");

    /* --- Part C2: Concurrent fork() + execve("/bin/exec_target") + SIGKILL race --- */
    for (int w = 0; w < 6; w++) {
        pid_t ekids[3];
        for (int i = 0; i < 3; i++) {
            pid_t p = fork();
            if (p < 0) fail_msg("scen_c2", "fork exec child");
            if (p == 0) {
                char *const argv[] = { "/bin/exec_target", NULL };
                char *const envp[] = { "PATH=/bin", NULL };
                execve("/bin/exec_target", argv, envp);
                _exit(127);
            }
            ekids[i] = p;
        }
        if ((w & 1) == 1) {
            jitter_us(&rng, 500);
            (void)kill(ekids[2], SIGKILL);
        }
        for (int i = 0; i < 3; i++) {
            int st = 0;
            if (waitpid(ekids[i], &st, 0) != ekids[i]) fail_msg("scen_c2", "waitpid exec child");
            if (i == 2 && (w & 1) == 1) {
                if (!((WIFSIGNALED(st) && WTERMSIG(st) == SIGKILL) ||
                      (WIFEXITED(st) && WEXITSTATUS(st) == 77))) {
                    fprintf(stderr, "[race_torture] RACE_FAIL scen_c2 wave=%d killed exec child st=0x%x\n", w, st);
                    fflush(stderr);
                    _exit(1);
                }
            } else {
                if (!WIFEXITED(st) || WEXITSTATUS(st) != 77) {
                    fprintf(stderr, "[race_torture] RACE_FAIL scen_c2 wave=%d exec child st=0x%x\n", w, st);
                    fflush(stderr);
                    _exit(1);
                }
                stats.exec_ok++;
            }
        }
    }

    /* --- Part C3a: ext4 (/mnt via lexfsd) LexFsClientWait + SIGKILL storm --- */
    for (int w = 0; w < 10; w++) {
        pid_t fkids[2];
        char paths[2][64];
        for (int i = 0; i < 2; i++) {
            snprintf(paths[i], sizeof(paths[i]), "/mnt/rt_fs_%d_%d.dat", w, i);
            pid_t p = fork();
            if (p < 0) fail_msg("scen_c3a", "fork lexfs child");
            if (p == 0) {
                uint8_t blk[4096];
                memset(blk, (uint8_t)(0x30 + w + i), sizeof(blk));
                for (;;) {
                    int fd = open(paths[i], O_CREAT | O_RDWR | O_TRUNC, 0644);
                    if (fd >= 0) {
                        (void)write(fd, blk, sizeof(blk));
                        (void)fsync(fd);
                        struct stat stbuf;
                        (void)fstat(fd, &stbuf);
                        (void)pread(fd, blk, 512, 0);
                        close(fd);
                    }
                }
                _exit(0);
            }
            fkids[i] = p;
        }
        jitter_us(&rng, 2500);
        for (int i = 0; i < 2; i++) {
            if (kill(fkids[i], SIGKILL) != 0) fail_msg("scen_c3a", "kill(SIGKILL) lexfs child");
        }
        for (int i = 0; i < 2; i++) {
            int st = 0;
            if (waitpid(fkids[i], &st, 0) != fkids[i] || !WIFSIGNALED(st) || WTERMSIG(st) != SIGKILL)
                fail_msg("scen_c3a", "waitpid lexfs child unexpected status");
            (void)unlink(paths[i]);
            stats.lexfs_kills++;
        }
    }

    /* Probe /mnt liveness + data integrity after LexFsClientWait SIGKILL storm */
    {
        const char *probe = "/mnt/rt_probe.dat";
        int fd = open(probe, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) fail_msg("scen_c3a", "open /mnt/rt_probe.dat failed");
        const char *payload = "RACE_TORTURE_EXT4_PROBE_OK_2026\n";
        size_t plen = strlen(payload);
        if (write(fd, payload, plen) != (ssize_t)plen) fail_msg("scen_c3a", "write probe failed");
        if (fsync(fd) != 0) fail_msg("scen_c3a", "fsync probe failed");
        close(fd);

        fd = open(probe, O_RDONLY);
        if (fd < 0) fail_msg("scen_c3a", "reopen probe failed");
        char rbuf[64];
        memset(rbuf, 0, sizeof(rbuf));
        if (read(fd, rbuf, plen) != (ssize_t)plen || memcmp(rbuf, payload, plen) != 0)
            fail_msg("scen_c3a", "probe content mismatch");
        close(fd);
        if (unlink(probe) != 0) fail_msg("scen_c3a", "unlink probe failed");
    }

    /* --- Part C3b: fcntl(F_SETLKW) + SIGKILL lock-holder & waiter cleanup --- */
    const char *fcntl_path = "/mnt/rt_fcntl.lck";
    {
        int fd = open(fcntl_path, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) fail_msg("scen_c3b", "create fcntl lock file");
        uint8_t z[256];
        memset(z, 0, sizeof(z));
        if (write(fd, z, sizeof(z)) != (ssize_t)sizeof(z)) fail_msg("scen_c3b", "write fcntl file");
        close(fd);
    }
    for (int iter = 0; iter < 5; iter++) {
        int ph[2], pw[2];
        if (pipe(ph) != 0 || pipe(pw) != 0) fail_msg("scen_c3b", "pipe");

        pid_t holder = fork();
        if (holder < 0) fail_msg("scen_c3b", "fork holder");
        if (holder == 0) {
            close(ph[0]); close(pw[0]); close(pw[1]);
            int hfd = open(fcntl_path, O_RDWR);
            if (hfd < 0) _exit(2);
            struct flock fl;
            memset(&fl, 0, sizeof(fl));
            fl.l_type = F_WRLCK; fl.l_whence = SEEK_SET; fl.l_start = 0; fl.l_len = 64;
            if (fcntl(hfd, F_SETLK, &fl) != 0) _exit(3);
            char c = 'H';
            if (write(ph[1], &c, 1) != 1) _exit(4);
            close(ph[1]);
            for (;;) sleep(10);
            _exit(0);
        }
        close(ph[1]);
        char ch = 0;
        if (read(ph[0], &ch, 1) != 1 || ch != 'H') fail_msg("scen_c3b", "holder sync failed");
        close(ph[0]);

        /* Also spawn a doomed waiter and SIGKILL it while blocked in F_SETLKW */
        pid_t doomed = fork();
        if (doomed < 0) fail_msg("scen_c3b", "fork doomed waiter");
        if (doomed == 0) {
            close(pw[0]); close(pw[1]);
            int dfd = open(fcntl_path, O_RDWR);
            if (dfd < 0) _exit(2);
            struct flock wf;
            memset(&wf, 0, sizeof(wf));
            wf.l_type = F_WRLCK; wf.l_whence = SEEK_SET; wf.l_start = 0; wf.l_len = 64;
            (void)fcntl(dfd, F_SETLKW, &wf);
            for (;;) sleep(10);
            _exit(0);
        }

        /* Spawn surviving waiter */
        pid_t waiter = fork();
        if (waiter < 0) fail_msg("scen_c3b", "fork waiter");
        if (waiter == 0) {
            close(pw[0]);
            int wfd = open(fcntl_path, O_RDWR);
            if (wfd < 0) _exit(2);
            struct flock wf;
            memset(&wf, 0, sizeof(wf));
            wf.l_type = F_WRLCK; wf.l_whence = SEEK_SET; wf.l_start = 0; wf.l_len = 64;
            if (fcntl(wfd, F_SETLK, &wf) == 0 || (errno != EAGAIN && errno != EACCES)) _exit(3);
            char b = 'W';
            if (write(pw[1], &b, 1) != 1) _exit(4);
            if (fcntl(wfd, F_SETLKW, &wf) != 0) _exit(5);
            b = 'A';
            if (write(pw[1], &b, 1) != 1) _exit(6);
            close(pw[1]);
            close(wfd);
            _exit(0);
        }
        close(pw[1]);
        char cw = 0;
        if (read(pw[0], &cw, 1) != 1 || cw != 'W') fail_msg("scen_c3b", "waiter sync W failed");

        struct timespec brief = { 0, 5000000L }; /* 5 ms */
        nanosleep(&brief, NULL);
        int wst = 0;
        if (waitpid(waiter, &wst, WNOHANG) != 0) fail_msg("scen_c3b", "F_SETLKW waiter did not block");

        /* Kill doomed waiter first while blocked in F_SETLKW */
        if (kill(doomed, SIGKILL) != 0) fail_msg("scen_c3b", "kill doomed waiter");
        if (waitpid(doomed, &wst, 0) != doomed || !WIFSIGNALED(wst) || WTERMSIG(wst) != SIGKILL)
            fail_msg("scen_c3b", "doomed waiter reap failed");

        /* Now kill holder -> surviving waiter MUST wake and acquire immediately */
        if (kill(holder, SIGKILL) != 0) fail_msg("scen_c3b", "kill holder");
        if (waitpid(holder, &wst, 0) != holder || !WIFSIGNALED(wst) || WTERMSIG(wst) != SIGKILL)
            fail_msg("scen_c3b", "holder reap failed");

        char ca = 0;
        if (read(pw[0], &ca, 1) != 1 || ca != 'A') fail_msg("scen_c3b", "waiter did not wake after holder SIGKILL");
        close(pw[0]);
        if (waitpid(waiter, &wst, 0) != waiter || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0)
            fail_msg("scen_c3b", "waiter failed to exit 0");
        stats.fcntl_locks_ok++;
    }
    (void)unlink(fcntl_path);

    /* --- Part C3c: flock(LOCK_EX) + SIGKILL lock-holder & waiter cleanup --- */
    const char *flock_path = "/mnt/rt_flock.lck";
    {
        int fd = open(flock_path, O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (fd < 0) fail_msg("scen_c3c", "create flock file");
        close(fd);
    }
    for (int iter = 0; iter < 5; iter++) {
        int ph[2], pw[2];
        if (pipe(ph) != 0 || pipe(pw) != 0) fail_msg("scen_c3c", "pipe");

        pid_t holder = fork();
        if (holder < 0) fail_msg("scen_c3c", "fork flock holder");
        if (holder == 0) {
            close(ph[0]); close(pw[0]); close(pw[1]);
            int hfd = open(flock_path, O_RDWR);
            if (hfd < 0 || flock(hfd, LOCK_EX) != 0) _exit(2);
            char c = 'F';
            if (write(ph[1], &c, 1) != 1) _exit(3);
            close(ph[1]);
            for (;;) sleep(10);
            _exit(0);
        }
        close(ph[1]);
        char cf = 0;
        if (read(ph[0], &cf, 1) != 1 || cf != 'F') fail_msg("scen_c3c", "flock holder sync failed");
        close(ph[0]);

        pid_t doomed = fork();
        if (doomed < 0) fail_msg("scen_c3c", "fork doomed flock waiter");
        if (doomed == 0) {
            close(pw[0]); close(pw[1]);
            int dfd = open(flock_path, O_RDWR);
            if (dfd >= 0) (void)flock(dfd, LOCK_EX);
            for (;;) sleep(10);
            _exit(0);
        }

        pid_t waiter = fork();
        if (waiter < 0) fail_msg("scen_c3c", "fork flock waiter");
        if (waiter == 0) {
            close(pw[0]);
            int wfd = open(flock_path, O_RDWR);
            if (wfd < 0) _exit(2);
            if (flock(wfd, LOCK_EX | LOCK_NB) == 0 || errno != EWOULDBLOCK) _exit(3);
            char b = 'W';
            if (write(pw[1], &b, 1) != 1) _exit(4);
            if (flock(wfd, LOCK_EX) != 0) _exit(5);
            b = 'A';
            if (write(pw[1], &b, 1) != 1) _exit(6);
            close(pw[1]);
            close(wfd);
            _exit(0);
        }
        close(pw[1]);
        char cw = 0;
        if (read(pw[0], &cw, 1) != 1 || cw != 'W') fail_msg("scen_c3c", "flock waiter sync W failed");

        struct timespec brief = { 0, 5000000L }; /* 5 ms */
        nanosleep(&brief, NULL);
        int wst = 0;
        if (waitpid(waiter, &wst, WNOHANG) != 0) fail_msg("scen_c3c", "flock waiter did not block");

        if (kill(doomed, SIGKILL) != 0) fail_msg("scen_c3c", "kill doomed flock waiter");
        if (waitpid(doomed, &wst, 0) != doomed || !WIFSIGNALED(wst) || WTERMSIG(wst) != SIGKILL)
            fail_msg("scen_c3c", "doomed flock waiter reap failed");

        if (kill(holder, SIGKILL) != 0) fail_msg("scen_c3c", "kill flock holder");
        if (waitpid(holder, &wst, 0) != holder || !WIFSIGNALED(wst) || WTERMSIG(wst) != SIGKILL)
            fail_msg("scen_c3c", "flock holder reap failed");

        char ca = 0;
        if (read(pw[0], &ca, 1) != 1 || ca != 'A') fail_msg("scen_c3c", "flock waiter did not wake after holder SIGKILL");
        close(pw[0]);
        if (waitpid(waiter, &wst, 0) != waiter || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0)
            fail_msg("scen_c3c", "flock waiter failed to exit 0");
        stats.flock_locks_ok++;
    }
    (void)unlink(flock_path);

    return stats;
}

int main(void) {
    uint64_t seed = RACE_SEED;
    printf("[race_torture] starting 4-core KVM concurrency & SIGKILL torture (seed=%llu)\n",
           (unsigned long long)seed);
    fflush(stdout);

    struct scen_a_stats sa = scenario_a_sigkill_reuse(seed);
    printf("[race_torture] Scenario A PASS: waves=%d killed=%d reused=%d probes_ok=%d\n",
           sa.waves, sa.killed, sa.reused, sa.probes_ok);
    fflush(stdout);

    struct scen_b_stats sb = scenario_b_multicore_storm(seed);
    printf("[race_torture] Scenario B PASS: vm_ops=%d fd_ops=%d sigusr1_sent=%d sigusr1_hits=%d cpu_mask=0x%x cpus=%d mt_kills=%d\n",
           sb.vm_ops, sb.fd_ops, sb.sigusr1_sent, sb.sigusr1_hits, sb.cpu_mask, sb.cpu_count, sb.mt_kills);
    fflush(stdout);

    struct scen_c_stats sc = scenario_c_cow_exec_lexfs(seed);
    printf("[race_torture] Scenario C PASS: cow_waves=%d exec_ok=%d lexfs_kills=%d fcntl_locks=%d flock_locks=%d\n",
           sc.cow_waves, sc.exec_ok, sc.lexfs_kills, sc.fcntl_locks_ok, sc.flock_locks_ok);
    fflush(stdout);

    printf("[race_torture] RACE_TORTURE_PASS seed=%llu waves=%d killed=%d vm_ops=%d fd_ops=%d sigusr1=%d cpus=%d cow_waves=%d exec_ok=%d lexfs_kills=%d locks=%d\n",
           (unsigned long long)seed,
           sa.waves, sa.killed,
           sb.vm_ops, sb.fd_ops, sb.sigusr1_hits, sb.cpu_count,
           sc.cow_waves, sc.exec_ok, sc.lexfs_kills,
           sc.fcntl_locks_ok + sc.flock_locks_ok);
    fflush(stdout);
    return 0;
}
