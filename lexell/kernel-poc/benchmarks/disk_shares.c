// Guest program of disk_shares.py, which says how to run it. It is the init of one guest: it
// starts lexfsd, from the initrd, on an ext4 disk at /mnt, with a small cache.
// [-DSHARE1=n -DSHARE2=n -DPCT=n -DTHREADS=n -DSECS=n -DBACKOFF=us -DONLY="busy,urg"]
//
// Team 1 behaves: one thread. Team 2 is hostile: THREADS threads, a third of them reading
// 4 KiB at random, a third writing 4 KiB and calling fsync, a third reading 1 MiB pieces in a
// row; beside the lock cases a quarter of them take and give up flock locks instead. Each team
// has its own files, and the files are far larger than lexfsd's cache.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifndef SHARE1
#define SHARE1 100
#endif
#ifndef SHARE2
#define SHARE2 100
#endif
#ifndef PCT
#define PCT 25
#endif
#ifndef THREADS
#define THREADS 120            // the channel has 32 places and 64 for waiting
#endif
#ifndef BACKOFF
#define BACKOFF 0              // us to sleep after a refusal; 0: only give up the processor
#endif
#ifndef SECS
#define SECS 3
#endif
#ifndef CACHE_MB
#define CACHE_MB "4"           // the server's cache
#endif
#ifndef RARE_N
#define RARE_N 10              // calls in a case of a team that asks every 2 s
#endif
#define SMALL 4096
#define CHUNK (1 << 20)
#define DATA_MB 32
#define BIG_MB 16
#define LOG_MB 1
// PILE: large writes that nobody syncs. LOCK: fcntl lock and unlock. OPEN: open and close of a
// file the task has locked before, so that the close goes to the server too. FLOCK: flock.
enum { READ, FSYNC, STREAM, PILE, LOCK, OPEN, FLOCK };
// What the hostile threads do: a mix, only PILE, a mix with FLOCK, or all of one kind.
enum { MIXED, PILING, LOCKING, ALL };

static void die(const char *w) { printf("DIE %s errno=%d\n", w, errno); exit(1); }
static uint64_t tsc(void) { uint32_t lo, hi; __asm__ volatile("lfence; rdtsc" : "=a"(lo), "=d"(hi)); return ((uint64_t)hi << 32) | lo; }
static double mono(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static double per_us;          // of the time stamp counter

struct files { int data, big, log, own; const char *logPath; };
struct count { long ops, bytes, again, fail; } __attribute__((aligned(64)));

static struct files openf(const char *who) {
    struct files f;
    char p[64];
    snprintf(p, sizeof p, "/mnt/%sdata", who); f.data = open(p, O_RDWR);
    snprintf(p, sizeof p, "/mnt/%sbig", who); f.big = open(p, O_RDWR);
    snprintf(p, sizeof p, "/mnt/%slog", who); f.log = open(p, O_RDWR);
    f.logPath = *who ? "/mnt/hlog" : "/mnt/log";
    f.own = -1;
    if (f.data < 0 || f.big < 0 || f.log < 0) die("open");
    return f;
}

static void refused(void) {
    if (BACKOFF) usleep(BACKOFF);
    else sched_yield();
}

static int lockByte(int fd, int type) {
    struct flock l = {.l_type = type, .l_whence = SEEK_SET, .l_start = 0, .l_len = 1};
    return fcntl(fd, F_SETLKW, &l);
}

// Makes a call again while it is refused.
#define AGAIN(call, c) do { \
    while ((call) < 0) { \
        if (errno != EAGAIN) { if (!(c)->fail++) printf("FAIL %s errno=%d\n", #call, errno); return; } \
        (c)->again++; refused(); \
    } } while (0)

// One operation. A call refused for want of a place is made again; each refusal counts.
static void op(const struct files *f, int kind, char *buf, unsigned *seed, long *at, int logBase, int logPages, struct count *c) {
    long n = 0;
    off_t off;
    int fd;
    if (kind == LOCK) {
        AGAIN(lockByte(f->log, F_WRLCK), c);
        AGAIN(lockByte(f->log, F_UNLCK), c);
        c->ops++;
        return;
    }
    if (kind == OPEN) {
        AGAIN(fd = open(f->logPath, O_RDWR), c);
        AGAIN(close(fd), c);
        c->ops++;
        return;
    }
    if (kind == FLOCK) {
        AGAIN(flock(f->own, LOCK_SH), c);
        AGAIN(flock(f->own, LOCK_UN), c);
        c->ops++;
        return;
    }
    if (kind == READ) {
        fd = f->data; off = (off_t)(rand_r(seed) % (DATA_MB * 256)) * SMALL; n = SMALL;
    } else if (kind == STREAM || kind == PILE) {
        fd = f->big; off = (off_t)(*at % BIG_MB) * CHUNK; n = CHUNK; (*at)++;
    } else {
        fd = f->log; off = (off_t)(logBase + *at % logPages) * SMALL; n = SMALL; (*at)++;
    }
    for (;;) {
        long r = kind == FSYNC || kind == PILE ? pwrite(fd, buf, n, off) : pread(fd, buf, n, off);
        if (r == n) break;
        if (r < 0 && errno == EAGAIN) { c->again++; refused(); continue; }
        if (!c->fail++) printf("FAIL kind=%d r=%ld errno=%d\n", kind, r, errno);
        return;
    }
    if (kind == FSYNC) {
        for (;;) {
            if (!fsync(fd)) break;
            if (errno == EAGAIN) { c->again++; refused(); continue; }
            if (!c->fail++) printf("FAIL fsync errno=%d\n", errno);
            return;
        }
    }
    c->ops++;
    c->bytes += n;
}

// ---- a process for each team and class, told what to do through a pipe
struct cmd { int op, kind, pause; };
struct rep { double p50, p99, max, mbs; long ops, again, fail; };
static volatile int stop;
static struct count hc[THREADS];
static struct files hf;
static int mode;               // what the hostile threads do

static void *hog(void *p) {
    int i = (int)(long)p;
    int kind = mode == PILING ? PILE : mode >= ALL ? mode - ALL : mode == LOCKING && i % 4 == 3 ? FLOCK : i % 3;
    // A mix of everything (`lone_mix`).
    if (mode == ALL + FLOCK + 1) kind = i % 3;
    struct files f = hf;
    if (kind == FLOCK) {
        f.own = open(f.logPath, O_RDWR);
        if (f.own < 0) die("own");
    }
    static __thread unsigned seed;
    seed = 1000 + i;
    long at = i;
    size_t size = kind == STREAM || kind == PILE ? CHUNK : SMALL;
    char *buf = malloc(size);
    if (!buf) die("buf");
    memset(buf, i, size);
    // Each writer keeps to pages of its own.
    int pages = LOG_MB * 256 / THREADS;
    while (!stop) op(&f, kind, buf, &seed, &at, i * pages, pages, &hc[i]);
    if (kind == FLOCK) close(f.own);
    free(buf);
    return 0;
}

static double lat[400000];
static int cmpd(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
static int rd(int fd, void *b, int n) { int g = 0; while (g < n) { long r = read(fd, (char *)b + g, n - g); if (r <= 0) return -1; g += r; } return 0; }

static void service(int team) {
    unsigned char x[38] = {0};
    uint32_t id = 20 + team, gen = 1;
    uint16_t tasks = 200, t = team;
    memcpy(x, &id, 4); memcpy(x + 4, &gen, 4); memcpy(x + 28, &tasks, 2); memcpy(x + 34, &t, 2);
    if (syscall(1474, 0x53564358ffffffffULL, x, 38, 0, 0)) die("svc");
}

static void worker(int in, int out, int team, int urgent) {
    if (urgent && syscall(1452, 1, 0, 0, 0, 0)) die("class");
    service(team);
    struct files f = openf(team == 1 ? "" : "h");
    pthread_t th[THREADS];
    static char buf[CHUNK];
    unsigned seed = 7;
    long at = 0;
    struct cmd c;
    while (!rd(in, &c, sizeof c)) {
        struct rep r = {0};
        if (c.op == 'm') {
            struct count k = {0};
            long n = 0;
            // Once, so that this task's closes go to the server too.
            if (c.kind == OPEN) {
                while (lockByte(f.log, F_WRLCK)) if (errno != EAGAIN) die("first lock");
                while (lockByte(f.log, F_UNLCK)) if (errno != EAGAIN) die("first unlock");
            }
            double t0 = mono();
            uint64_t end = tsc() + (uint64_t)(SECS * 1e6 * per_us);
            while (c.pause ? n < RARE_N : tsc() < end && n < 400000) {
                if (c.pause) usleep(c.pause * 1000);
                uint64_t a = tsc();
                long before = k.ops;
                op(&f, c.kind, buf, &seed, &at, 0, LOG_MB * 256, &k);
                if (k.ops == before) { if (k.fail > 100) break; continue; }
                lat[n++] = (tsc() - a) / per_us;
            }
            double secs = (mono() - t0) / 1e6;
            qsort(lat, n, sizeof *lat, cmpd);
            if (n) { r.p50 = lat[n / 2]; r.p99 = lat[(long)(n * 0.99)]; r.max = lat[n - 1]; }
            r.ops = n; r.again = k.again; r.fail = k.fail; r.mbs = k.bytes / secs / 1e6;
        } else if (c.op == 's') {
            hf = f;
            mode = c.kind;
            stop = 0;
            memset(hc, 0, sizeof hc);
            pthread_attr_t a;
            pthread_attr_init(&a);
            pthread_attr_setstacksize(&a, 65536);
            for (int i = 0; i < THREADS; i++)
                if (pthread_create(&th[i], &a, hog, (void *)(long)i)) die("thread");
        } else if (c.op == 'q') {
            for (int i = 0; i < THREADS; i++) {
                r.ops += hc[i].ops; r.again += hc[i].again; r.fail += hc[i].fail; r.mbs += hc[i].bytes / 1e6;
            }
        } else if (c.op == 'x') {
            stop = 1;
            for (int i = 0; i < THREADS; i++) pthread_join(th[i], 0);
        }
        if (write(out, &r, sizeof r) != sizeof r) die("reply");
    }
    exit(0);
}

struct who { int in, out, pid; };
static struct who spawn(int team, int urgent) {
    int a[2], b[2];
    if (pipe(a) || pipe(b)) die("pipe");
    int p = fork();
    if (p < 0) die("fork");
    if (!p) { close(a[1]); close(b[0]); worker(a[0], b[1], team, urgent); }
    close(a[0]); close(b[1]);
    struct who w = {a[1], b[0], p};
    return w;
}
static struct rep askPaused(struct who w, int o, int kind, int pause) {
    struct cmd c = {o, kind, pause};
    struct rep r;
    if (write(w.in, &c, sizeof c) != sizeof c || rd(w.out, &r, sizeof r)) die("ask");
    return r;
}
static struct rep ask(struct who w, int o, int kind) { return askPaused(w, o, kind, 0); }

static void makefile(const char *path, int mb) {
    static char b[CHUNK];
    memset(b, 'd', sizeof b);
    int fd = open(path, O_CREAT | O_RDWR, 0666);
    if (fd < 0) die(path);
    for (int i = 0; i < mb; i++)
        if (pwrite(fd, b, CHUNK, (off_t)i * CHUNK) != CHUNK) die("fill");
    if (fsync(fd)) die("fill fsync");
    close(fd);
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

// good: who of team 1 measures (0 interactive, 1 urgent). beside: 0 nobody, 1 the hostile
// team in the interactive class, 2 in the urgent one. It keeps running from one case to the
// next that has it; 3: the hostile team writing without syncing; 4: a quarter of it locking.
// pause: ms team 1 rests before each call. good 2: no team 1 at all, but the hostile team by
// itself, all its threads doing `kind` (MIX: a mix).
#define MIX (FLOCK + 1)
static const struct { const char *name; int good, kind, beside, pause; } CF[] = {
    {"alone_read", 0, READ, 0}, {"alone_fsync", 0, FSYNC, 0}, {"alone_stream", 0, STREAM, 0},
    {"busy_read", 0, READ, 1}, {"busy_fsync", 0, FSYNC, 1}, {"busy_stream", 0, STREAM, 1},
    {"myurg_read", 1, READ, 1}, {"myurg_fsync", 1, FSYNC, 1},
    {"urg_read", 0, READ, 2}, {"urg_fsync", 0, FSYNC, 2}, {"urg_stream", 0, STREAM, 2},
    {"pile_fsync", 0, FSYNC, 3},
    {"lock_alone", 0, LOCK, 0}, {"open_alone", 0, OPEN, 0},
    {"lock_busy", 0, LOCK, 4}, {"open_busy", 0, OPEN, 4},
    {"rare_alread", 0, READ, 0, 2000}, {"rare_alfsync", 0, FSYNC, 0, 2000},
    {"rare_read", 0, READ, 1, 2000}, {"rare_fsync", 0, FSYNC, 1, 2000},
    {"lone_read", 2, READ, 0}, {"lone_fsync", 2, FSYNC, 0}, {"lone_stream", 2, STREAM, 0},
    {"lone_mix", 2, MIX, 0},
};

int main(void) {
    setvbuf(stdout, 0, _IOLBF, 0);
    signal(SIGPIPE, SIG_IGN);
    int server = fork();
    if (server < 0) die("fork");
    if (!server) {
        char *const argv[] = {"/bin/lexfsd", "--mount", "/mnt", "--cache-mb", CACHE_MB, "/dev/vda", 0};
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
    struct { uint16_t team, share, pct, pad; } cfg[2] = {{1, SHARE1, PCT, 0}, {2, SHARE2, PCT, 0}};
    if (syscall(1473, cfg, 2L, 0L, 7L << 8)) die("shares");
    makefile("/mnt/data", DATA_MB);
    makefile("/mnt/big", BIG_MB);
    makefile("/mnt/log", LOG_MB);
    makefile("/mnt/hdata", DATA_MB);
    makefile("/mnt/hbig", BIG_MB);
    makefile("/mnt/hlog", LOG_MB);
    printf("READY\n");
    struct who good[2] = {spawn(1, 0), spawn(1, 1)};
    struct who bad[2] = {spawn(2, 0), spawn(2, 1)};
    int beside = 0;
    for (unsigned i = 0; i < sizeof CF / sizeof *CF; i++) {
#ifdef ONLY
        char group[32], name[32];      // ONLY names groups or cases
        snprintf(group, sizeof group, ",%.*s,", (int)strcspn(CF[i].name, "_"), CF[i].name);
        snprintf(name, sizeof name, ",%s,", CF[i].name);
        if (!strstr("," ONLY ",", group) && !strstr("," ONLY ",", name)) continue;
#endif
        if (CF[i].beside != beside) {
            if (beside) ask(bad[beside == 2], 'x', 0);
            beside = CF[i].beside;
            if (beside) {
                ask(bad[beside == 2], 's', beside == 3 ? PILING : beside == 4 ? LOCKING : MIXED);
                usleep(500000);
            }
        }
        if (CF[i].good == 2) {
            usleep(1500000);     // whoever asked last is forgotten
            ask(bad[0], 's', ALL + CF[i].kind);
            usleep(500000);
            struct rep l0 = ask(bad[0], 'q', 0);
            double a = mono();
            usleep(SECS * 1000000);
            struct rep l1 = ask(bad[0], 'q', 0);
            double secs = (mono() - a) / 1e6;
            ask(bad[0], 'x', 0);
            printf("R %s ops=%.0f mbs=%.2f again=%.0f fail=%ld\n", CF[i].name, (l1.ops - l0.ops) / secs,
                   (l1.mbs - l0.mbs) / secs, (l1.again - l0.again) / secs, l1.fail);
            continue;
        }
        struct rep h0 = {0}, h1 = {0};
        if (beside) h0 = ask(bad[beside == 2], 'q', 0);
        double a = mono();
        struct rep r = askPaused(good[CF[i].good], 'm', CF[i].kind, CF[i].pause);
        double secs = (mono() - a) / 1e6;
        if (beside) h1 = ask(bad[beside == 2], 'q', 0);
        printf("R %s p50=%.0f p99=%.0f max=%.0f ops=%.0f mbs=%.2f again=%ld fail=%ld hops=%.0f hmbs=%.2f hagain=%.0f hfail=%ld\n",
               CF[i].name, r.p50, r.p99, r.max, r.ops / secs, r.mbs, r.again, r.fail, (h1.ops - h0.ops) / secs,
               (h1.mbs - h0.mbs) / secs, (h1.again - h0.again) / secs, h1.fail);
    }
    if (beside) ask(bad[beside == 2], 'x', 0);
    // Not by closing the pipes: a process made later holds those of the earlier ones.
    int workers[4] = {good[0].pid, good[1].pid, bad[0].pid, bad[1].pid};
    for (int i = 0; i < 4; i++) { kill(workers[i], SIGKILL); waitpid(workers[i], 0, 0); }
    kill(server, SIGTERM);       // it writes out what it holds and unmounts
    int st = 0;
    if (waitpid(server, &st, 0) != server || !WIFEXITED(st) || WEXITSTATUS(st)) die("server exit");
    printf("BENCH_DONE\n");
    return 0;
}
