/* userspace/hotswap_chain_test.c
 * Gate 19C: one live kernel swap after another, under load.
 *
 * /boot/chain.conf says what to do, a line each:
 *     port N                  the host's echo server, at 10.0.2.2 (0: no network load)
 *     cpus N                  the guest's cores
 *     quiet 1                 no load but one computing thread a core, to time the stall
 *     wait                    no swap: a stretch to compare the others with
 *     swap PATH RELEASE       swap to this kernel; uname must then say RELEASE
 *     refuse PATH             the kernel must refuse this image and stay as it is
 *
 * Meanwhile threads compute, stream through pipes, map and unmap, fork, read and write the
 * disk at /mnt (more of them than the file server's queue holds, some waiting for file
 * locks) and talk to the host. Everything they read is checked against what was written.
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_KEXEC_CORE 1456
#define MAX_STEPS   16
#define MAX_SPIN    16
#define DISK_THREADS 192         /* more than the slots, the ring and the lock waiters hold */
#define NET_THREADS  4
#define LOCK_PROCS   6
#define LOCK_ROUNDS  40
#define FLOCKERS     48          /* the kernel parks 64 waiting lock requests, no more */

static volatile int g_stop;
static volatile int g_phase;            /* 0 before the first step, then the step's number */
static uint64_t g_gap[MAX_SPIN][MAX_STEPS + 1];
static uint64_t g_work[8];              /* progress of each kind of load */
static int g_port;

enum { W_SPIN, W_PIPE, W_MM, W_FORK, W_DISK, W_FLOCK, W_NET };
static const char *g_kind[] = {"spin", "pipe", "mmap", "fork", "disk", "flock", "net"};

static void die(const char *what, long a, long b) {
    printf("[chain] FAIL %s (%ld, %ld) errno=%d phase=%d\n", what, a, b, errno, g_phase);
    fflush(stdout);
    _exit(1);
}

static void count(int kind) { __atomic_add_fetch(&g_work[kind], 1, __ATOMIC_RELAXED); }

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

/* Computes, and reads the clock: how long it stood still is how long its core did. Every other
 * one makes a system call as well; the rest stay in user mode. */
static void *spin_thread(void *arg) {
    long id = (long)arg;
    uint64_t last = now_ns(), x = 1;
    while (!g_stop) {
        for (int i = 0; i < 200; i++) x = x * 6364136223846793005ull + 1442695040888963407ull;
        if (id & 1) { if (getpid() <= 0) die("getpid", id, 0); }
        uint64_t t = now_ns();
        if (t < last) die("clock went back", (long)last, (long)t);
        int p = g_phase;
        if (t - last > g_gap[id][p]) g_gap[id][p] = t - last;
        last = t;
        if ((x >> 17 & 0xfff) == 0) count(W_SPIN);
    }
    return NULL;
}

struct pipe_pair { int fd[2]; };

static void *pipe_writer(void *arg) {
    struct pipe_pair *p = arg;
    uint64_t seq = 0, buf[32];
    while (!g_stop) {
        for (int i = 0; i < 32; i++) buf[i] = seq++;
        for (size_t off = 0; off < sizeof buf;) {
            ssize_t n = write(p->fd[1], (char *)buf + off, sizeof buf - off);
            if (n <= 0) die("pipe write", n, (long)seq);
            off += (size_t)n;
        }
    }
    close(p->fd[1]);
    return NULL;
}

static void *pipe_reader(void *arg) {
    struct pipe_pair *p = arg;
    uint64_t seq = 0, v;
    size_t have = 0;
    for (;;) {
        ssize_t n = read(p->fd[0], (char *)&v + have, sizeof v - have);
        if (n == 0 && have == 0) break;
        if (n <= 0) die("pipe read", n, (long)seq);
        have += (size_t)n;
        if (have == sizeof v) {
            if (v != seq) die("pipe order", (long)v, (long)seq);
            seq++;
            have = 0;
            if ((seq & 4095) == 0) count(W_PIPE);
        }
    }
    close(p->fd[0]);
    return NULL;
}

static void *mm_thread(void *arg) {
    long id = (long)arg;
    for (uint64_t round = 0; !g_stop; round++) {
        size_t len = 64 * 4096;
        uint64_t *m = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (m == MAP_FAILED) die("mmap", id, (long)round);
        for (int i = 0; i < 64; i++) m[i * 512] = round * 100 + (uint64_t)i + (uint64_t)id;
        for (int i = 0; i < 64; i++)
            if (m[i * 512] != round * 100 + (uint64_t)i + (uint64_t)id) die("mmap data", id, i);
        if (munmap(m, len) != 0) die("munmap", id, (long)round);
        count(W_MM);
    }
    return NULL;
}

/* A process that forks and waits, over and over: a byte to `out` each time, until `in` closes.
 * A process of its own, as waitpid from a thread on another core does not find the child. */
static void forker(int in, int out) {
    fcntl(in, F_SETFL, O_NONBLOCK);
    for (int round = 0;; round++) {
        char c;
        if (read(in, &c, 1) == 0) _exit(0);
        pid_t pid = fork();
        if (pid < 0) die("fork", round, 0);
        if (pid == 0) _exit(round & 0x3f);
        int st = 0;
        if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != (round & 0x3f))
            die("waitpid", st, round);
        if (write(out, "x", 1) != 1) die("forker report", round, 0);
        usleep(2000);
    }
}

static void *fork_reader(void *arg) {
    char c;
    while (read((int)(long)arg, &c, 1) == 1) count(W_FORK);
    return NULL;
}

/* Writes records, asks for them to be on the disk, reads them back; and counts under a lock
 * that all of these want. Far more of them than the server's queue holds. */
static void *disk_thread(void *arg) {
    long id = (long)arg;
    char path[64], rec[512], back[512];
    snprintf(path, sizeof path, "/mnt/chain/w%03ld", id);
    int fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0644);
    int lk = open("/mnt/chain/lock", O_RDWR);
    if (fd < 0 || lk < 0) die("disk open", id, fd);
    uint64_t seq = 0;
    for (; !g_stop; seq++) {
        memset(rec, (int)(id + seq), sizeof rec);
        snprintf(rec, sizeof rec, "thread %ld record %llu", id, (unsigned long long)seq);
        off_t at = (off_t)(seq % 32) * (off_t)sizeof rec;
        if (pwrite(fd, rec, sizeof rec, at) != (ssize_t)sizeof rec) die("pwrite", id, (long)seq);
        if ((seq + (uint64_t)id) % 8 == 0 && fsync(fd) != 0) die("fsync", id, (long)seq);
        if (pread(fd, back, sizeof back, at) != (ssize_t)sizeof back || memcmp(rec, back, sizeof rec))
            die("read back", id, (long)seq);
        count(W_DISK);
        if (id < FLOCKERS && (seq + (uint64_t)id) % 4 == 0) {
            if (flock(lk, LOCK_EX) != 0) die("flock", id, (long)seq);
            uint64_t n[2] = {0, 0};
            int cfd = open("/mnt/chain/counter", O_RDWR);
            if (cfd < 0 || pread(cfd, n, sizeof n, 0) != (ssize_t)sizeof n) die("counter read", id, (long)seq);
            if (n[0] != ~n[1]) die("counter torn", (long)n[0], (long)n[1]);
            n[0]++; n[1] = ~n[0];
            if (pwrite(cfd, n, sizeof n, 0) != (ssize_t)sizeof n) die("counter write", id, (long)seq);
            close(cfd);
            if (flock(lk, LOCK_UN) != 0) die("unlock", id, (long)seq);
            count(W_FLOCK);
        }
    }
    close(lk);
    if (fsync(fd) != 0 || close(fd) != 0) die("disk close", id, (long)seq);
    return NULL;
}

/* A process of its own: POSIX record locks are a process's, not a thread's. */
static void lock_proc(void) {
    int fd = open("/mnt/chain/posix", O_RDWR);
    if (fd < 0) die("posix open", fd, 0);
    for (int i = 0; i < LOCK_ROUNDS; i++) {
        struct flock fl = {.l_type = F_WRLCK, .l_whence = SEEK_SET, .l_start = 0, .l_len = 8};
        if (fcntl(fd, F_SETLKW, &fl) != 0) die("F_SETLKW", i, 0);
        uint64_t n = 0;
        if (pread(fd, &n, sizeof n, 0) != (ssize_t)sizeof n) die("posix read", i, 0);
        n++;
        usleep(3000);
        if (pwrite(fd, &n, sizeof n, 0) != (ssize_t)sizeof n) die("posix write", i, 0);
        fl.l_type = F_UNLCK;
        if (fcntl(fd, F_SETLK, &fl) != 0) die("F_SETLK", i, 0);
        usleep(10000);
    }
    close(fd);
    _exit(0);
}

static int g_sock[NET_THREADS];

/* Connected by the main thread: connect from a thread on another core is refused. */
static int echo_socket(long id) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)g_port)};
    a.sin_addr.s_addr = inet_addr("10.0.2.2");
    if (s < 0 || connect(s, (struct sockaddr *)&a, sizeof a) != 0) die("connect", id, s);
    return s;
}

static void *net_thread(void *arg) {
    long id = (long)arg;
    int s = g_sock[id];
    static __thread uint64_t out[512], in[512];
    uint64_t seq = (uint64_t)id << 32;
    while (!g_stop) {
        for (int i = 0; i < 512; i++) out[i] = seq++;
        for (size_t off = 0; off < sizeof out;) {
            ssize_t n = send(s, (char *)out + off, sizeof out - off, 0);
            if (n <= 0) die("send", id, n);
            off += (size_t)n;
        }
        for (size_t off = 0; off < sizeof in;) {
            ssize_t n = recv(s, (char *)in + off, sizeof in - off, 0);
            if (n <= 0) die("recv", id, n);
            off += (size_t)n;
        }
        if (memcmp(in, out, sizeof in)) die("echo differs", id, (long)seq);
        count(W_NET);
    }
    close(s);
    return NULL;
}

struct step { int refuse, wait; char path[96]; char release[64]; };

static void release_is(const char *want, int step) {
    struct utsname u;
    if (uname(&u) != 0) die("uname", step, 0);
    if (strcmp(u.release, want)) {
        printf("[chain] uname says %s, wanted %s\n", u.release, want);
        die("release", step, 0);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    static struct step steps[MAX_STEPS];
    int nsteps = 0, cpus = 1, quiet = 0;
    FILE *f = fopen("/boot/chain.conf", "r");
    if (!f) die("no /boot/chain.conf", 0, 0);
    char line[200];
    while (fgets(line, sizeof line, f)) {
        struct step *s = &steps[nsteps];
        if (sscanf(line, "port %d", &g_port) == 1 || sscanf(line, "cpus %d", &cpus) == 1) continue;
        if (sscanf(line, "quiet %d", &quiet) == 1) continue;
        if (nsteps >= MAX_STEPS) die("too many steps", nsteps, 0);
        if (sscanf(line, "swap %95s %63s", s->path, s->release) == 2) nsteps++;
        else if (sscanf(line, "refuse %95s", s->path) == 1) { s->refuse = 1; nsteps++; }
        else if (!strncmp(line, "wait", 4)) { s->wait = 1; strcpy(s->path, "-"); nsteps++; }
    }
    fclose(f);

    struct stat st;
    int disk = 0;
    for (int i = 0; i < 500; i++) {
        if (mkdir("/mnt/chain", 0755) == 0 || errno == EEXIST) { disk = stat("/mnt/chain", &st) == 0; break; }
        usleep(10000);
    }
    if (!disk) die("no disk at /mnt", 0, 0);
    int fd = open("/mnt/chain/lock", O_CREAT | O_RDWR, 0644);
    if (fd < 0) die("lock file", fd, 0);
    close(fd);
    uint64_t zero[2] = {0, ~0ull};
    fd = open("/mnt/chain/counter", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0 || write(fd, zero, sizeof zero) != (ssize_t)sizeof zero) die("counter file", fd, 0);
    close(fd);
    fd = open("/mnt/chain/posix", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0 || write(fd, zero, 8) != 8) die("posix file", fd, 0);
    close(fd);

    pid_t lockers[LOCK_PROCS];
    int nlock = quiet ? 0 : LOCK_PROCS;
    for (int i = 0; i < nlock; i++) {
        lockers[i] = fork();
        if (lockers[i] < 0) die("fork locker", i, 0);
        if (lockers[i] == 0) lock_proc();
    }

    int stop_pipe[2], forks_pipe[2];
    pid_t fork_pid = 0;
    if (!quiet) {
        if (pipe(stop_pipe) || pipe(forks_pipe)) die("forker pipes", 0, 0);
        fork_pid = fork();
        if (fork_pid < 0) die("forker", 0, 0);
        if (fork_pid == 0) { close(stop_pipe[1]); close(forks_pipe[0]); forker(stop_pipe[0], forks_pipe[1]); }
        close(stop_pipe[0]);
        close(forks_pipe[1]);
    }
    for (long i = 0; g_port && !quiet && i < NET_THREADS; i++) g_sock[i] = echo_socket(i);

    static pthread_t th[MAX_SPIN + DISK_THREADS + NET_THREADS + 16];
    int n = 0;
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 64 * 1024);
#define START(fn, a) do { if (pthread_create(&th[n], &attr, fn, (void *)(a))) die("pthread_create", n, 0); n++; } while (0)
    int nspin = quiet ? cpus : cpus * 2;
    if (nspin > MAX_SPIN) nspin = MAX_SPIN;
    for (long i = 0; i < nspin; i++) START(spin_thread, i);
    static struct pipe_pair pairs[2];
    for (int i = 0; i < 2 && !quiet; i++) {
        if (pipe(pairs[i].fd)) die("pipe", i, 0);
        START(pipe_writer, &pairs[i]);
        START(pipe_reader, &pairs[i]);
    }
    if (!quiet) {
        for (long i = 0; i < 2; i++) START(mm_thread, i);
        START(fork_reader, (long)forks_pipe[0]);
        for (long i = 0; i < DISK_THREADS; i++) START(disk_thread, i);
    }
    if (g_port && !quiet) for (long i = 0; i < NET_THREADS; i++) START(net_thread, i);

    usleep(500000);
    char release[64];
    { struct utsname u; uname(&u); snprintf(release, sizeof release, "%s", u.release); }
    for (int i = 0; i < nsteps; i++) {
        struct step *s = &steps[i];
        uint64_t before[7];
        for (int k = 0; k < 7; k++) before[k] = __atomic_load_n(&g_work[k], __ATOMIC_RELAXED);
        g_phase = i + 1;
        uint64_t t0 = now_ns();
        errno = 0;
        long rc = s->wait ? 0 : syscall(SYS_LEXELL_KEXEC_CORE, s->path);
        int err = errno;
        uint64_t took = now_ns() - t0;
        if (s->wait) {
            release_is(release, i);
        } else if (s->refuse) {
            if (rc != -1 || (err != EINVAL && err != ENOMEM)) { errno = err; die("not refused", i, rc); }
            release_is(release, i);
        } else {
            if (rc != 0) { errno = err; die("swap", i, rc); }
            release_is(s->release, i);
            snprintf(release, sizeof release, "%s", s->release);
        }
        usleep(400000);
        /* Every kind of load has gone on under the kernel that is there now. */
        for (int tries = 0; !quiet; tries++) {
            int stuck = -1;
            for (int k = 0; k < 7; k++)
                if ((k != W_NET || g_port) && __atomic_load_n(&g_work[k], __ATOMIC_RELAXED) == before[k]) stuck = k;
            if (stuck < 0) break;
            if (tries > 500) { printf("[chain] %s stands still\n", g_kind[stuck]); die("stalled", i, stuck); }
            usleep(10000);
        }
        uint64_t gap = 0;
        for (int k = 0; k < nspin; k++) if (g_gap[k][i + 1] > gap) gap = g_gap[k][i + 1];
        printf("[chain] step %d %s %s: %s call_us=%llu longest_stall_us=%llu", i + 1,
               s->wait ? "wait" : s->refuse ? "refuse" : "swap", s->path, release,
               (unsigned long long)(took / 1000), (unsigned long long)(gap / 1000));
        for (int k = W_SPIN; k <= W_NET && !quiet; k++)
            printf(" %s+%llu", g_kind[k], (unsigned long long)(__atomic_load_n(&g_work[k], __ATOMIC_RELAXED) - before[k]));
        printf("\n");
    }

    for (int i = 0; i < nlock; i++) {
        int w = 0;
        if (waitpid(lockers[i], &w, 0) != lockers[i] || !WIFEXITED(w) || WEXITSTATUS(w)) die("locker", i, w);
    }
    g_stop = 1;
    if (!quiet) {
        int w = 0;
        close(stop_pipe[1]);
        if (waitpid(fork_pid, &w, 0) != fork_pid || !WIFEXITED(w) || WEXITSTATUS(w)) die("forker end", w, 0);
    }
    for (int i = 0; i < n; i++) if (pthread_join(th[i], NULL)) die("join", i, 0);

    uint64_t v[2] = {0, 0};
    fd = open("/mnt/chain/counter", O_RDONLY);
    if (fd < 0 || read(fd, v, sizeof v) != (ssize_t)sizeof v) die("counter final", fd, 0);
    close(fd);
    if (v[0] != g_work[W_FLOCK] || v[0] != ~v[1]) die("flock counter", (long)v[0], (long)g_work[W_FLOCK]);
    fd = open("/mnt/chain/posix", O_RDONLY);
    if (fd < 0 || read(fd, v, 8) != 8) die("posix final", fd, 0);
    close(fd);
    if (v[0] != (uint64_t)nlock * LOCK_ROUNDS) die("posix counter", (long)v[0], nlock * LOCK_ROUNDS);
    sync();

    printf("[chain] work: spin=%llu pipe=%llu mmap=%llu fork=%llu disk=%llu flock=%llu net=%llu\n",
           (unsigned long long)g_work[0], (unsigned long long)g_work[1], (unsigned long long)g_work[2],
           (unsigned long long)g_work[3], (unsigned long long)g_work[4], (unsigned long long)g_work[5],
           (unsigned long long)g_work[6]);
    printf("CHAIN_PASS steps=%d\n", nsteps);
    return 0;
}
