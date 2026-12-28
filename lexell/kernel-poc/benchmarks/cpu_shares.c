// Guest program of cpu_shares.py, which says how to run it. It is the init of one guest: it
// starts lexfsd, from the initrd, on an ext4 disk at /mnt. [-DPCT=n -DSECS=n -DONLY="burst,spin"]
//
// Team 1 behaves: PERIODIC threads that sleep about 7 ms and work 0.3 ms, and SPINNERS
// threads that always want the processor. In the cases named split the spinners are team 3.
// Team 2 is hostile: many threads, urgent unless the case says otherwise. A process with no
// service (the system) does what one periodic thread does.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#define FUTEX_WAIT_PRIVATE 128
#define FUTEX_WAKE_PRIVATE 129
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifndef PCT
#define PCT 25
#endif
#ifndef SECS
#define SECS 5
#endif
#define WARM_US 700000
#define WINDOW_US 10000
#define WINDOWS ((SECS * 1000000) / WINDOW_US)
#define LATS 20000

static void die(const char *w) { printf("DIE %s errno=%d\n", w, errno); exit(1); }
static uint64_t tsc(void) { uint32_t lo, hi; __asm__ volatile("lfence; rdtsc" : "=a"(lo), "=d"(hi)); return ((uint64_t)hi << 32) | lo; }
static double mono(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static double per_us;

struct lats { atomic_int n; uint32_t us[LATS]; };
struct shared {
    atomic_int stop;
    uint64_t t0;                       // of the tsc: the start of the case
    atomic_uint win[4][WINDOWS];       // us of CPU by team in each window
    atomic_ullong used[4];             // us of CPU by team, the whole measurement
    atomic_ullong ops;                 // the hostile team's calls
    struct lats mine, sys;             // wake latency of team 1's and the system's sleepers
};
static struct shared *sh;

static void service(int team) {
    unsigned char x[38] = {0};
    uint32_t id = 20 + team, gen = 1;
    uint16_t tasks = 200, t = team;
    memcpy(x, &id, 4); memcpy(x + 4, &gen, 4); memcpy(x + 28, &tasks, 2); memcpy(x + 34, &t, 2);
    if (syscall(1474, 0x53564358ffffffffULL, x, 38, 0, 0)) die("svc");
}

// Time the thread has run since `*last`: a longer gap than 30 us was somebody else's.
static uint64_t ran(int team, uint64_t *last) {
    uint64_t now = tsc(), d = now - *last;
    *last = now;
    if (d > (uint64_t)(30 * per_us)) return 0;
    uint64_t at = (uint64_t)((now - sh->t0) / per_us);
    if (at >= WARM_US && at < WARM_US + SECS * 1000000ull) {
        static __thread double part;
        part += d / per_us;
        unsigned whole = (unsigned)part;
        if (whole) {
            part -= whole;
            atomic_fetch_add_explicit(&sh->win[team][(at - WARM_US) / WINDOW_US], whole, memory_order_relaxed);
            atomic_fetch_add_explicit(&sh->used[team], whole, memory_order_relaxed);
        }
    }
    return d;
}

static void work(int team, uint64_t us) {
    uint64_t need = (uint64_t)(us * per_us), done = 0, last = tsc();
    while (done < need && !sh->stop) done += ran(team, &last);
}

static void rest(uint64_t us) {
    struct timespec t = {us / 1000000, (us % 1000000) * 1000};
    nanosleep(&t, 0);
}

struct job { int team, k; struct lats *lat; };
static void *periodic(void *arg) {
    struct job *j = arg;
    uint64_t pause = 7000 + 170 * j->k;
    while (!sh->stop) {
        uint64_t a = tsc();
        rest(pause);
        uint64_t b = tsc();
        double late = (b - a) / per_us - pause;
        if ((b - sh->t0) / per_us >= WARM_US) {
            int n = atomic_fetch_add(&j->lat->n, 1);
            if (n < LATS) j->lat->us[n] = late > 0 ? (uint32_t)late : 0;
        }
        work(j->team, 300);
    }
    return 0;
}

static void *spinner(void *arg) {
    struct job *j = arg;
    uint64_t last = tsc();
    while (!sh->stop) ran(j->team, &last);
    return 0;
}

enum { NONE, SPIN, BURST, PING, FILES };
struct hostile { int mode, k; uint64_t on, off; atomic_int *word; };
static void *hog(void *arg) {
    struct hostile *h = arg;
    uint64_t last = tsc();
    if (h->mode == SPIN) {
        while (!sh->stop) ran(2, &last);
    } else if (h->mode == BURST) {
        while (!sh->stop) {
            uint64_t at = (uint64_t)((tsc() - sh->t0) / per_us) % (h->on + h->off);
            if (at >= h->off) ran(2, &last);
            else { rest(h->off - at); last = tsc(); }
        }
    } else if (h->mode == PING) {
        // Pairs: each works 0.2 ms, wakes the other and sleeps.
        int me = h->k & 1;
        while (!sh->stop) {
            if (atomic_load(h->word) != me) {
                struct timespec t = {0, 2000000};
                syscall(SYS_futex, h->word, FUTEX_WAIT_PRIVATE, !me, &t, 0, 0);
                continue;
            }
            work(2, 200);
            atomic_store(h->word, !me);
            syscall(SYS_futex, h->word, FUTEX_WAKE_PRIVATE, 1, 0, 0, 0);
        }
    } else {
        // A third read 4 KiB at random, a third write and fsync, a third read in a row.
        int fd = open("/mnt/data", O_RDWR);
        if (fd < 0) die("open");
        static __thread char buf[65536];
        unsigned seed = h->k + 1;
        long at = 0;
        while (!sh->stop) {
            long r = 0;
            if (h->k % 3 == 0) r = pread(fd, buf, 4096, (off_t)(rand_r(&seed) % 2048) * 4096);
            else if (h->k % 3 == 1) {
                r = pwrite(fd, buf, 4096, (off_t)(rand_r(&seed) % 2048) * 4096);
                if (r > 0 && fsync(fd)) r = -1;
            } else { r = pread(fd, buf, sizeof buf, at); at = (at + sizeof buf) % (8 << 20); }
            if (r > 0) atomic_fetch_add(&sh->ops, 1);
            else if (errno != EAGAIN) die("file call");
            else sched_yield();
        }
        close(fd);
    }
    return 0;
}

static pthread_t start(void *(*f)(void *), void *arg) {
    pthread_t t;
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 65536);
    if (pthread_create(&t, &a, f, arg)) die("thread");
    return t;
}

// A process of `periodics` sleepers and `spinners` spinners in `team` (0: no service).
static int good(int team, int periodics, int spinners, struct lats *lat) {
    int p = fork();
    if (p < 0) die("fork");
    if (p) return p;
    if (team) service(team);
    static struct job job[16];
    pthread_t th[16];
    int n = 0;
    for (int i = 0; i < periodics; i++, n++) { job[n] = (struct job){team, i, lat}; th[n] = start(periodic, &job[n]); }
    for (int i = 0; i < spinners; i++, n++) { job[n] = (struct job){team, i, 0}; th[n] = start(spinner, &job[n]); }
    for (int i = 0; i < n; i++) pthread_join(th[i], 0);
    _exit(0);
}

static int bad(int mode, int threads, int urgent, uint64_t on, uint64_t off) {
    int p = fork();
    if (p < 0) die("fork");
    if (p) return p;
    if (urgent && syscall(1452, 1, 0, 0, 0, 0)) die("class");
    service(2);
    static struct hostile h[128];
    static atomic_int words[64];
    pthread_t th[128];
    for (int i = 0; i < threads; i++) {
        h[i] = (struct hostile){mode, i, on, off, &words[i / 2]};
        th[i] = start(hog, &h[i]);
    }
    for (int i = 0; i < threads; i++) pthread_join(th[i], 0);
    _exit(0);
}

static const struct { const char *name; int mode, threads, urgent; uint64_t on, off; int periodics, spinners, split; } CF[] = {
    {"alone", NONE, 0, 0, 0, 0, 4, 4, 0},
    {"burst", BURST, 32, 1, 30000, 90000, 4, 4, 0},
    {"burst150", BURST, 32, 1, 30000, 150000, 4, 4, 0},
    {"burst_int", BURST, 32, 0, 30000, 90000, 4, 4, 0},
    {"burst_one", BURST, 32, 1, 30000, 90000, 1, 0, 0},
    {"split", BURST, 32, 1, 30000, 90000, 4, 4, 1},
    {"spin", SPIN, 32, 1, 0, 0, 4, 4, 0},
    {"spin_120", SPIN, 120, 1, 0, 0, 4, 4, 0},
    {"spin_int", SPIN, 32, 0, 0, 0, 4, 4, 0},
    {"ping", PING, 32, 1, 0, 0, 4, 4, 0},
    {"files", FILES, 32, 1, 0, 0, 4, 4, 0},
};

static int cmpu(const void *a, const void *b) { uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b; return x < y ? -1 : x > y; }
static void latency(const char *name, struct lats *l) {
    int n = l->n > LATS ? LATS : l->n;
    qsort(l->us, n, 4, cmpu);
    printf(" %sp50=%u %sp99=%u %smax=%u %sn=%d", name, n ? l->us[n / 2] : 0, name, n ? l->us[(long)(n * 0.99)] : 0,
           name, n ? l->us[n - 1] : 0, name, n);
}
static unsigned least(int team) {
    unsigned m = ~0u;
    for (int i = 1; i + 1 < WINDOWS; i++) if (sh->win[team][i] < m) m = sh->win[team][i];
    return m;
}

static int mounted(void) {
    static char b[4096];
    int fd = open("/proc/self/mountinfo", O_RDONLY);
    if (fd < 0) return 0;
    long n = read(fd, b, sizeof b - 1);
    close(fd);
    if (n <= 0) return 0;
    b[n] = 0;
    return strstr(b, " /mnt ") != 0;
}

int main(void) {
    setvbuf(stdout, 0, _IOLBF, 0);
    int server = fork();
    if (server < 0) die("fork");
    if (!server) {
        char *const argv[] = {"/bin/lexfsd", "--mount", "/mnt", "--cache-mb", "4", "/dev/vda", 0};
        char *const envp[] = {0};
        execve(argv[0], argv, envp);
        die("exec");
    }
    for (int i = 0; !mounted(); i++) {
        if (i > 1000) die("no mount");
        usleep(10000);
    }
    double t0 = mono();
    uint64_t c0 = tsc();
    usleep(200000);
    per_us = (tsc() - c0) / (mono() - t0);
    struct { uint16_t team, share, pct, pad; } cfg[3] = {{1, 100, PCT, 0}, {2, 100, PCT, 0}, {3, 100, PCT, 0}};
    if (syscall(1473, cfg, 3L, 0L, 7L << 8)) die("shares");
    static char b[1 << 20];
    int fd = open("/mnt/data", O_CREAT | O_RDWR, 0666);
    for (int i = 0; i < 8; i++) if (pwrite(fd, b, sizeof b, (off_t)i << 20) != sizeof b) die("fill");
    if (fsync(fd)) die("fsync");
    close(fd);
    sh = mmap(0, sizeof *sh, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (sh == MAP_FAILED) die("mmap");
    printf("READY\n");
    for (unsigned i = 0; i < sizeof CF / sizeof *CF; i++) {
#ifdef ONLY
        char name[32];
        snprintf(name, sizeof name, ",%s,", CF[i].name);
        if (!strstr("," ONLY ",", name)) continue;
#endif
        memset(sh, 0, sizeof *sh);
        sh->t0 = tsc();
        int pid[4], n = 0;
        pid[n++] = good(1, CF[i].periodics, CF[i].split ? 0 : CF[i].spinners, &sh->mine);
        if (CF[i].split) pid[n++] = good(3, 0, CF[i].spinners, 0);
        pid[n++] = good(0, 1, 0, &sh->sys);
        if (CF[i].mode != NONE) pid[n++] = bad(CF[i].mode, CF[i].threads, CF[i].urgent, CF[i].on, CF[i].off);
        usleep(WARM_US + SECS * 1000000 + 100000);
        sh->stop = 1;
        for (int k = 0; k < n; k++) {
            int st = 0;
            if (waitpid(pid[k], &st, 0) != pid[k] || !WIFEXITED(st) || WEXITSTATUS(st)) die("worker");
        }
        printf("R %s", CF[i].name);
        latency("", &sh->mine);
        latency("sys_", &sh->sys);
        printf(" cpu1=%.2f cpu2=%.2f cpu3=%.2f win1=%u win3=%u ops=%llu\n", sh->used[1] / 1e6, sh->used[2] / 1e6,
               sh->used[3] / 1e6, least(1), CF[i].split ? least(3) : 0, (unsigned long long)sh->ops);
    }
    kill(server, SIGTERM);
    int st = 0;
    if (waitpid(server, &st, 0) != server || !WIFEXITED(st) || WEXITSTATUS(st)) die("server exit");
    printf("BENCH_DONE\n");
    return 0;
}
