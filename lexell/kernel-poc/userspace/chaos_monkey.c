/* userspace/chaos_monkey.c -- Live 4-Core KVM Chaos Agent Orchestrator (--only chaos).
 *
 * Proves LexKernel + Ring-3 Resource Managers + pure-Lexell lexinit supervisor/watchdog/guardian
 * survive repeated lethal SIGKILLs, deadlocked service freezes, Guardian death, user SIGSEGV
 * faults, and mid-write ext4 client SIGKILLs while keeping foreground HTTP & ext4 traffic alive,
 * preserving ext4 consistency (host e2fsck -fn == 0), and leaking 0 physical frames (live_pages == 22).
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef CHAOS_SEED
#define CHAOS_SEED 42ULL
#endif

#define CHAOS_DEV_PATH        "/dev/lexres_chaos"
#define CHAOS_RESTARTS_PATH   "/mnt/resmgr_restarts"
#define CHAOS_DATA_DIR        "/mnt/chaos_data"
#define CHAOS_VICTIM_PATH     "/mnt/chaos_victim.bin"
#define CHAOS_STATUS_PATH     "/run/lexinit/status"
#define CHAOS_HTTP_PORT       18080

struct chaos_res_info {
    uint32_t pid;
    uint32_t instance_id;
    uint32_t ops_served;
    uint32_t reserved;
};

struct chaos_res_xform {
    uint32_t a;
    uint32_t b;
    uint32_t sum;
    uint32_t xor_val;
};

#define CHAOS_RES_IOCTL_PING     _IOR('C', 1, struct chaos_res_info)
#define CHAOS_RES_IOCTL_ECHO     _IOWR('C', 2, struct chaos_res_xform)
#define CHAOS_RES_IOCTL_ARM_POLL _IO('C', 3)

struct svc_status {
    char name[32];
    char state[24];
    int pid;
    int restarts;
    int wd_kills;
    int hb_age_ms;
};

struct lexinit_status {
    int sup_pid;
    int guardian_pid;
    int uptime_ms;
    int num_svcs;
    struct svc_status svcs[8];
};

static volatile int g_probes_stop = 0;
static volatile int g_current_wave = 0;
static volatile int g_http_ok = 0;
static volatile int g_http_err = 0;
static volatile int g_http_wave_ok[6] = { 0, 0, 0, 0, 0, 0 };
static volatile int g_ext4_files = 0;
static volatile int g_ext4_err = 0;
static volatile uint32_t g_cpu_mask = 0;
static uint64_t g_seed = CHAOS_SEED;

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static void record_cpu(void) {
    int c = sched_getcpu();
    if (c >= 0 && c < 32) {
        __atomic_fetch_or(&g_cpu_mask, (1U << (unsigned)c), __ATOMIC_RELAXED);
    }
}

static uint64_t xorshift64(uint64_t *state) {
    uint64_t x = *state;
    if (x == 0) x = 0x9e3779b97f4a7c15ULL;
    x ^= x << 13;
    x ^= x >> 7;
    x ^= x << 17;
    *state = x;
    return x;
}

static uint32_t fnv1a_32(const uint8_t *data, size_t len) {
    uint32_t h = 2166136261U;
    for (size_t i = 0; i < len; i++) {
        h ^= data[i];
        h *= 16777619U;
    }
    return h;
}

static uint64_t load_seed(void) {
    int fd = open("/etc/chaos_seed", O_RDONLY);
    if (fd < 0) return CHAOS_SEED;
    char buf[64];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return CHAOS_SEED;
    buf[n] = '\0';
    return strtoull(buf, NULL, 10);
}

static int parse_kv_int(const char *line, const char *key, int dflt) {
    const char *p = strstr(line, key);
    if (!p) return dflt;
    p += strlen(key);
    return (int)strtol(p, NULL, 10);
}

static void parse_kv_str(const char *line, const char *key, char *out, size_t out_sz) {
    out[0] = '\0';
    const char *p = strstr(line, key);
    if (!p) return;
    p += strlen(key);
    size_t i = 0;
    while (p[i] != '\0' && p[i] != ' ' && p[i] != '\t' && p[i] != '\n' && p[i] != '\r' && i + 1 < out_sz) {
        out[i] = p[i];
        i++;
    }
    out[i] = '\0';
}

static int read_lexinit_status(struct lexinit_status *st) {
    memset(st, 0, sizeof(*st));
    int fd = open(CHAOS_STATUS_PATH, O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';

    char *save = NULL;
    char *line = strtok_r(buf, "\n", &save);
    while (line != NULL) {
        if (strncmp(line, "supervisor ", 11) == 0) {
            st->sup_pid = parse_kv_int(line, "pid=", 0);
            st->guardian_pid = parse_kv_int(line, "guardian_pid=", 0);
            st->uptime_ms = parse_kv_int(line, "uptime_ms=", 0);
        } else if (strncmp(line, "service=", 8) == 0 && st->num_svcs < 8) {
            struct svc_status *sv = &st->svcs[st->num_svcs++];
            parse_kv_str(line, "service=", sv->name, sizeof(sv->name));
            parse_kv_str(line, "state=", sv->state, sizeof(sv->state));
            sv->pid = parse_kv_int(line, "pid=", 0);
            sv->restarts = parse_kv_int(line, "restarts=", 0);
            sv->wd_kills = parse_kv_int(line, "wd_kills=", 0);
            sv->hb_age_ms = parse_kv_int(line, "hb_age_ms=", -1);
        }
        line = strtok_r(NULL, "\n", &save);
    }
    return (st->sup_pid > 0) ? 0 : -1;
}

static const struct svc_status *find_svc(const struct lexinit_status *st, const char *name) {
    for (int i = 0; i < st->num_svcs; i++) {
        if (strcmp(st->svcs[i].name, name) == 0) {
            return &st->svcs[i];
        }
    }
    return NULL;
}

static int http_ping_once(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return -1;

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(CHAOS_HTTP_PORT);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        close(fd);
        return -2;
    }

    const char *req = "GET /ping HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n";
    size_t rlen = strlen(req);
    size_t off = 0;
    while (off < rlen) {
        ssize_t n = send(fd, req + off, rlen - off, 0);
        if (n <= 0) {
            close(fd);
            return -3;
        }
        off += (size_t)n;
    }

    char resp[512];
    size_t got = 0;
    while (got + 1 < sizeof(resp)) {
        ssize_t n = recv(fd, resp + got, sizeof(resp) - 1 - got, 0);
        if (n <= 0) break;
        got += (size_t)n;
        resp[got] = '\0';
        if (strstr(resp, "PONG ") != NULL && strchr(strstr(resp, "PONG "), '\n') != NULL) {
            break;
        }
    }
    close(fd);
    resp[got] = '\0';
    if (strstr(resp, "200 OK") == NULL || strstr(resp, "PONG ") == NULL) {
        return -4;
    }
    return 0;
}

static void *http_probe_thread(void *arg) {
    (void)arg;
    int errs_logged = 0;
    while (!__atomic_load_n(&g_probes_stop, __ATOMIC_ACQUIRE)) {
        record_cpu();
        int rc = http_ping_once();
        if (rc == 0) {
            __atomic_fetch_add(&g_http_ok, 1, __ATOMIC_RELAXED);
            int w = __atomic_load_n(&g_current_wave, __ATOMIC_RELAXED);
            if (w >= 0 && w < 6) {
                __atomic_fetch_add(&g_http_wave_ok[w], 1, __ATOMIC_RELAXED);
            }
        } else {
            if (!__atomic_load_n(&g_probes_stop, __ATOMIC_ACQUIRE)) {
                __atomic_fetch_add(&g_http_err, 1, __ATOMIC_RELAXED);
                if (errs_logged < 3) {
                    errs_logged++;
                    printf("[chaos_monkey] WARN http_probe error rc=%d errno=%d wave=%d\n",
                           rc, errno, __atomic_load_n(&g_current_wave, __ATOMIC_RELAXED));
                    fflush(stdout);
                }
            }
        }
        sleep_ms(15);
    }
    return NULL;
}

static void *ext4_probe_thread(void *arg) {
    (void)arg;
    uint64_t rng = g_seed ^ 0x517cc1b727220a95ULL;
    int idx = 0;
    while (!__atomic_load_n(&g_probes_stop, __ATOMIC_ACQUIRE)) {
        record_cpu();
        char path[128];
        snprintf(path, sizeof(path), "%s/rec_%04d.bin", CHAOS_DATA_DIR, idx);

        uint8_t payload[512];
        for (size_t i = 0; i < sizeof(payload) - 4; i += 8) {
            uint64_t v = xorshift64(&rng);
            size_t rem = (sizeof(payload) - 4) - i;
            if (rem > 8) rem = 8;
            memcpy(payload + i, &v, rem);
        }
        uint32_t csum = fnv1a_32(payload, sizeof(payload) - 4);
        memcpy(payload + sizeof(payload) - 4, &csum, 4);

        int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (fd < 0) {
            __atomic_fetch_add(&g_ext4_err, 1, __ATOMIC_RELAXED);
            sleep_ms(30);
            continue;
        }
        ssize_t wn = write(fd, payload, sizeof(payload));
        int fsr = fsync(fd);
        close(fd);
        if (wn != (ssize_t)sizeof(payload) || fsr != 0) {
            __atomic_fetch_add(&g_ext4_err, 1, __ATOMIC_RELAXED);
            sleep_ms(30);
            continue;
        }

        uint8_t verify[512];
        int rfd = open(path, O_RDONLY);
        if (rfd < 0) {
            __atomic_fetch_add(&g_ext4_err, 1, __ATOMIC_RELAXED);
            sleep_ms(30);
            continue;
        }
        ssize_t rn = read(rfd, verify, sizeof(verify));
        close(rfd);
        if (rn != (ssize_t)sizeof(verify) || memcmp(payload, verify, sizeof(payload)) != 0) {
            __atomic_fetch_add(&g_ext4_err, 1, __ATOMIC_RELAXED);
            sleep_ms(30);
            continue;
        }

        idx++;
        __atomic_fetch_add(&g_ext4_files, 1, __ATOMIC_RELAXED);
        sleep_ms(40);
    }
    return NULL;
}

static int verify_resmgr_live(int expected_pid, uint32_t expected_instance) {
    int fd = open(CHAOS_DEV_PATH, O_RDWR);
    if (fd < 0) {
        printf("[chaos_monkey] CHAOS_FAIL open(%s) failed errno=%d\n", CHAOS_DEV_PATH, errno);
        return -1;
    }

    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISCHR(st.st_mode)) {
        printf("[chaos_monkey] CHAOS_FAIL fstat(%s) not S_IFCHR mode=0%o\n",
               CHAOS_DEV_PATH, (unsigned)st.st_mode);
        close(fd);
        return -1;
    }

    struct chaos_res_info info;
    memset(&info, 0, sizeof(info));
    if (ioctl(fd, CHAOS_RES_IOCTL_PING, &info) != 0) {
        printf("[chaos_monkey] CHAOS_FAIL ioctl(PING) failed errno=%d\n", errno);
        close(fd);
        return -1;
    }
    if ((int)info.pid != expected_pid || info.instance_id != expected_instance) {
        printf("[chaos_monkey] CHAOS_FAIL resmgr identity mismatch: got pid=%u inst=%u expected pid=%d inst=%u\n",
               info.pid, info.instance_id, expected_pid, expected_instance);
        close(fd);
        return -1;
    }

    struct chaos_res_xform xf = { .a = 0x1234U + expected_instance, .b = 0x5678U, .sum = 0, .xor_val = 0 };
    if (ioctl(fd, CHAOS_RES_IOCTL_ECHO, &xf) != 0 ||
        xf.sum != xf.a + xf.b || xf.xor_val != (xf.a ^ xf.b)) {
        printf("[chaos_monkey] CHAOS_FAIL ioctl(ECHO) failed errno=%d\n", errno);
        close(fd);
        return -1;
    }

    char wmsg[64];
    int wlen = snprintf(wmsg, sizeof(wmsg), "chaos-resmgr-inst-%u", expected_instance);
    if (write(fd, wmsg, (size_t)wlen) != wlen) {
        printf("[chaos_monkey] CHAOS_FAIL write(%s) failed errno=%d\n", CHAOS_DEV_PATH, errno);
        close(fd);
        return -1;
    }
    char rbuf[64];
    memset(rbuf, 0, sizeof(rbuf));
    ssize_t rn = read(fd, rbuf, sizeof(rbuf) - 1);
    if (rn != wlen || memcmp(rbuf, wmsg, (size_t)wlen) != 0) {
        printf("[chaos_monkey] CHAOS_FAIL read(%s) mismatch rn=%ld got='%s'\n",
               CHAOS_DEV_PATH, (long)rn, rbuf);
        close(fd);
        return -1;
    }

    /* Verify async poll() wake path */
    if (ioctl(fd, CHAOS_RES_IOCTL_ARM_POLL) != 0) {
        printf("[chaos_monkey] CHAOS_FAIL ioctl(ARM_POLL) failed errno=%d\n", errno);
        close(fd);
        return -1;
    }
    struct pollfd pfd = { .fd = fd, .events = POLLIN, .revents = 0 };
    int pr = poll(&pfd, 1, 1000);
    if (pr <= 0 || !(pfd.revents & POLLIN)) {
        printf("[chaos_monkey] CHAOS_FAIL poll(%s) failed pr=%d revents=0x%x\n",
               CHAOS_DEV_PATH, pr, (unsigned)pfd.revents);
        close(fd);
        return -1;
    }
    memset(rbuf, 0, sizeof(rbuf));
    rn = read(fd, rbuf, sizeof(rbuf) - 1);
    char expected_poll[64];
    snprintf(expected_poll, sizeof(expected_poll), "chaos-poll-ok-%u", expected_instance);
    if (rn <= 0 || strcmp(rbuf, expected_poll) != 0) {
        printf("[chaos_monkey] CHAOS_FAIL poll read mismatch got='%s' expected='%s'\n",
               rbuf, expected_poll);
        close(fd);
        return -1;
    }

    close(fd);
    return 0;
}

struct active_client_ctx {
    int fd;
    int mode; /* 0 = ioctl loop, 1 = blocking epoll_wait */
    volatile int ready;
    volatile int saw_err;
    volatile int err_code;
};

static void *resmgr_active_client_thread(void *arg) {
    struct active_client_ctx *ctx = (struct active_client_ctx *)arg;
    record_cpu();
    if (ctx->mode == 1) {
        int ep = epoll_create1(0);
        if (ep < 0) {
            __atomic_store_n(&ctx->ready, 1, __ATOMIC_RELEASE);
            return NULL;
        }
        struct epoll_event ev;
        memset(&ev, 0, sizeof(ev));
        ev.events = EPOLLIN;
        ev.data.fd = ctx->fd;
        if (epoll_ctl(ep, EPOLL_CTL_ADD, ctx->fd, &ev) != 0) {
            close(ep);
            __atomic_store_n(&ctx->ready, 1, __ATOMIC_RELEASE);
            return NULL;
        }
        __atomic_store_n(&ctx->ready, 1, __ATOMIC_RELEASE);
        struct epoll_event out;
        memset(&out, 0, sizeof(out));
        /* Must wake immediately with EPOLLHUP|EPOLLERR when resmgr_svc is SIGKILLed! */
        int n = epoll_wait(ep, &out, 1, 2000);
        close(ep);
        if (n > 0 && (out.events & (EPOLLHUP | EPOLLERR))) {
            ctx->err_code = (int)out.events;
            __atomic_store_n(&ctx->saw_err, 1, __ATOMIC_RELEASE);
        }
        return NULL;
    }

    __atomic_store_n(&ctx->ready, 1, __ATOMIC_RELEASE);

    /* Continuously exercise the open FD while chaos_monkey blasts SIGKILL at resmgr_svc. */
    for (int i = 0; i < 400; i++) {
        struct chaos_res_xform xf = { .a = (uint32_t)i, .b = 7U, .sum = 0, .xor_val = 0 };
        if (ioctl(ctx->fd, CHAOS_RES_IOCTL_ECHO, &xf) != 0) {
            ctx->err_code = errno;
            __atomic_store_n(&ctx->saw_err, 1, __ATOMIC_RELEASE);
            return NULL;
        }
        sleep_ms(2);
    }
    return NULL;
}

static void cleanup_lexinit_tmpfs(void) {
    /* Remove tmpfs files/dirs created by lexinit in /run and /var/log so live_pages == 22. */
    const char *files[] = {
        "/run/lexinit/status",
        "/run/lexinit/status.tmp",
        "/run/lexinit/supervisor.hb",
        "/run/lexinit/supervisor.hb.tmp",
        "/run/lexinit/guardian.alert",
        "/run/lexinit/guardian.alert.tmp",
        "/run/lexinit/hb/watched_worker",
        "/run/lexos.mode",
        "/var/log/lexinit.log",
    };
    for (size_t i = 0; i < sizeof(files) / sizeof(files[0]); i++) {
        (void)unlink(files[i]);
    }
    const char *dirs[] = {
        "/run/lexinit/hb",
        "/run/lexinit",
        "/run/secrets",
        "/run",
        "/var/log",
        "/var",
    };
    for (size_t i = 0; i < sizeof(dirs) / sizeof(dirs[0]); i++) {
        (void)rmdir(dirs[i]);
    }
}

static void stop_lexinit_and_reap(pid_t lexinit_pid, int *out_rc) {
    if (lexinit_pid <= 0) return;
    (void)kill(lexinit_pid, SIGTERM);
    uint64_t deadline = now_ms() + 5000ULL;
    while (now_ms() < deadline) {
        int st = 0;
        pid_t r = waitpid(lexinit_pid, &st, WNOHANG);
        if (r == lexinit_pid) {
            if (out_rc) {
                *out_rc = WIFEXITED(st) ? WEXITSTATUS(st) : -WTERMSIG(st);
            }
            return;
        }
        sleep_ms(25);
    }
    (void)kill(lexinit_pid, SIGKILL);
    int st = 0;
    (void)waitpid(lexinit_pid, &st, 0);
    if (out_rc) *out_rc = -99;
}

static int read_int_file(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    char buf[32];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return (int)strtol(buf, NULL, 10);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    signal(SIGPIPE, SIG_IGN);
    g_seed = load_seed();
    record_cpu();

    printf("[chaos_monkey] starting live 4-core KVM Chaos Agent (seed=%llu)\n",
           (unsigned long long)g_seed);

    /* Ensure /mnt ext4 is mounted and prepare /mnt/chaos_data */
    struct stat mnt_st;
    if (stat("/mnt", &mnt_st) != 0 || !S_ISDIR(mnt_st.st_mode)) {
        printf("[chaos_monkey] CHAOS_FAIL /mnt not available errno=%d\n", errno);
        return 1;
    }
    (void)mkdir(CHAOS_DATA_DIR, 0755);
    (void)unlink(CHAOS_RESTARTS_PATH);
    (void)unlink(CHAOS_VICTIM_PATH);

    /* Launch pure-Lexell lexinit supervisor as a supervised child */
    pid_t lexinit_pid = fork();
    if (lexinit_pid < 0) {
        printf("[chaos_monkey] CHAOS_FAIL fork(lexinit) failed errno=%d\n", errno);
        return 1;
    }
    if (lexinit_pid == 0) {
        char *argv[] = { "/bin/lexinit", "--config", "/etc/chaos_lexos.yaml", NULL };
        char *envp[] = {
            "LEXINIT_ROOT=/",
            "LEXINIT_RUN_DIR=/run",
            "LEXINIT_CONFIG=/etc/chaos_lexos.yaml",
            "LEXINIT_CMDLINE=console=ttyS0",
            "LXL_NO_PIDFD=1",
            NULL
        };
        execve("/bin/lexinit", argv, envp);
        fprintf(stderr, "[chaos_monkey] execve(/bin/lexinit) failed errno=%d\n", errno);
        _exit(127);
    }

    int failed = 0;
    int probes_started = 0;
    pthread_t th_http, th_ext4;

    /* Wait for lexinit status to report guardian + all 3 services running */
    struct lexinit_status st;
    int resmgr_pid = 0, watched_pid = 0, http_pid = 0, guardian_pid = 0;
    uint64_t deadline = now_ms() + 5000ULL;
    while (now_ms() < deadline) {
        if (read_lexinit_status(&st) == 0 && st.guardian_pid > 0) {
            const struct svc_status *sr = find_svc(&st, "resmgr_svc");
            const struct svc_status *sw = find_svc(&st, "watched_worker");
            const struct svc_status *sh = find_svc(&st, "http_svc");
            if (sr && sw && sh &&
                sr->pid > 0 && strcmp(sr->state, "running") == 0 &&
                sw->pid > 0 && strcmp(sw->state, "running") == 0 &&
                sh->pid > 0 && strcmp(sh->state, "running") == 0) {
                resmgr_pid = sr->pid;
                watched_pid = sw->pid;
                http_pid = sh->pid;
                guardian_pid = st.guardian_pid;
                break;
            }
        }
        sleep_ms(30);
    }
    if (resmgr_pid <= 0 || watched_pid <= 0 || http_pid <= 0 || guardian_pid <= 0) {
        printf("[chaos_monkey] CHAOS_FAIL lexinit services did not become ready\n");
        failed = 1;
        goto teardown;
    }
    printf("[chaos_monkey] lexinit ready sup=%d guardian=%d resmgr=%d watched=%d http=%d\n",
           (int)lexinit_pid, guardian_pid, resmgr_pid, watched_pid, http_pid);

    /* Wait for /dev/lexres_chaos mount and 127.0.0.1:18080 readiness */
    deadline = now_ms() + 3000ULL;
    int dev_ready = 0, http_ready = 0;
    while (now_ms() < deadline && (!dev_ready || !http_ready)) {
        if (!dev_ready) {
            int dfd = open(CHAOS_DEV_PATH, O_RDWR);
            if (dfd >= 0) {
                close(dfd);
                dev_ready = 1;
            }
        }
        if (!http_ready) {
            if (http_ping_once() == 0) {
                http_ready = 1;
            }
        }
        if (!dev_ready || !http_ready) sleep_ms(25);
    }
    if (!dev_ready || !http_ready) {
        printf("[chaos_monkey] CHAOS_FAIL initial endpoints not ready dev=%d http=%d\n",
               dev_ready, http_ready);
        failed = 1;
        goto teardown;
    }

    /* Start continuous background foreground probes (HTTP + ext4) across AP cores */
    if (pthread_create(&th_http, NULL, http_probe_thread, NULL) != 0 ||
        pthread_create(&th_ext4, NULL, ext4_probe_thread, NULL) != 0) {
        printf("[chaos_monkey] CHAOS_FAIL pthread_create background probes failed\n");
        failed = 1;
        goto teardown;
    }
    probes_started = 1;

    /* Baseline Wave 0: Verify resmgr_svc before any chaos injection */
    if (verify_resmgr_live(resmgr_pid, 1U) != 0) {
        failed = 1;
        goto teardown;
    }
    printf("[chaos_monkey] wave0_ok resmgr_pid=%d instance=1\n", resmgr_pid);

    /* ======================================================================
     * WAVE 1: Lethal SIGKILL of Ring-3 Resource Manager (/dev/lexres_chaos) x 2
     * ====================================================================== */
    __atomic_store_n(&g_current_wave, 1, __ATOMIC_RELEASE);
    int resmgr_recoveries = 0;
    int cur_resmgr_pid = resmgr_pid;

    for (int round = 1; round <= 2; round++) {
        int held_fd = open(CHAOS_DEV_PATH, O_RDWR);
        if (held_fd < 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave1 round=%d open held_fd failed errno=%d\n",
                   round, errno);
            failed = 1;
            goto teardown;
        }
        struct active_client_ctx cctx = {
            .fd = held_fd, .mode = (round == 2 ? 1 : 0), .ready = 0, .saw_err = 0, .err_code = 0
        };
        pthread_t th_cli;
        if (pthread_create(&th_cli, NULL, resmgr_active_client_thread, &cctx) != 0) {
            close(held_fd);
            printf("[chaos_monkey] CHAOS_FAIL wave1 pthread_create client failed\n");
            failed = 1;
            goto teardown;
        }
        while (!__atomic_load_n(&cctx.ready, __ATOMIC_ACQUIRE)) {
            sleep_ms(2);
        }
        sleep_ms(25);

        printf("[chaos_monkey] Wave 1.%d: blasting resmgr_svc pid=%d with SIGKILL\n",
               round, cur_resmgr_pid);
        if (kill(cur_resmgr_pid, SIGKILL) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave1 kill(%d, SIGKILL) failed errno=%d\n",
                   cur_resmgr_pid, errno);
            pthread_join(th_cli, NULL);
            close(held_fd);
            failed = 1;
            goto teardown;
        }

        pthread_join(th_cli, NULL);
        close(held_fd);
        if (!cctx.saw_err) {
            printf("[chaos_monkey] CHAOS_FAIL wave1 round=%d active client did not observe error on SIGKILL\n",
                   round);
            failed = 1;
            goto teardown;
        }

        /* Wait for lexinit to respawn resmgr_svc with a new PID */
        int new_pid = 0;
        deadline = now_ms() + 4500ULL;
        while (now_ms() < deadline) {
            if (read_lexinit_status(&st) == 0) {
                const struct svc_status *sr = find_svc(&st, "resmgr_svc");
                if (sr && sr->pid > 0 && sr->pid != cur_resmgr_pid &&
                    sr->restarts >= round && strcmp(sr->state, "running") == 0) {
                    new_pid = sr->pid;
                    break;
                }
            }
            sleep_ms(40);
        }
        if (new_pid <= 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave1 round=%d resmgr_svc did not respawn\n", round);
            failed = 1;
            goto teardown;
        }

        /* Wait for respawned resmgr_svc to mount /dev/lexres_chaos */
        int remounted = 0;
        deadline = now_ms() + 2000ULL;
        while (now_ms() < deadline) {
            int tfd = open(CHAOS_DEV_PATH, O_RDWR);
            if (tfd >= 0) {
                close(tfd);
                remounted = 1;
                break;
            }
            sleep_ms(25);
        }
        if (!remounted) {
            printf("[chaos_monkey] CHAOS_FAIL wave1 round=%d /dev/lexres_chaos did not remount\n", round);
            failed = 1;
            goto teardown;
        }

        if (verify_resmgr_live(new_pid, (uint32_t)(round + 1)) != 0) {
            failed = 1;
            goto teardown;
        }
        printf("[chaos_monkey] Wave 1.%d PASS: client_err=%d respawned pid=%d->%d remounted inst=%d\n",
               round, cctx.err_code, cur_resmgr_pid, new_pid, round + 1);
        cur_resmgr_pid = new_pid;
        resmgr_recoveries++;
    }

    int restart_cnt = read_int_file(CHAOS_RESTARTS_PATH);
    if (restart_cnt != 3) {
        printf("[chaos_monkey] CHAOS_FAIL /mnt/resmgr_restarts=%d (expected 3)\n", restart_cnt);
        failed = 1;
        goto teardown;
    }

    /* ======================================================================
     * WAVE 2: Hung-Service Freeze (SIGUSR2) -> Heartbeat Watchdog Recovery
     * ====================================================================== */
    __atomic_store_n(&g_current_wave, 2, __ATOMIC_RELEASE);
    int wd_kills_seen = 0;
    {
        /* Confirm watched_worker is alive and heartbeating before freezing it */
        int wd_pid1 = 0;
        deadline = now_ms() + 1500ULL;
        while (now_ms() < deadline) {
            if (read_lexinit_status(&st) == 0) {
                const struct svc_status *sw = find_svc(&st, "watched_worker");
                if (sw && sw->pid > 0 && strcmp(sw->state, "running") == 0 && sw->hb_age_ms >= 0) {
                    wd_pid1 = sw->pid;
                    break;
                }
            }
            sleep_ms(30);
        }
        if (wd_pid1 <= 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave2 watched_worker not healthy before freeze\n");
            failed = 1;
            goto teardown;
        }

        printf("[chaos_monkey] Wave 2: freezing watched_worker pid=%d with SIGUSR2\n", wd_pid1);
        if (kill(wd_pid1, SIGUSR2) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave2 kill(%d, SIGUSR2) failed errno=%d\n",
                   wd_pid1, errno);
            failed = 1;
            goto teardown;
        }

        int wd_pid2 = 0;
        deadline = now_ms() + 4500ULL;
        while (now_ms() < deadline) {
            if (read_lexinit_status(&st) == 0) {
                const struct svc_status *sw = find_svc(&st, "watched_worker");
                if (sw && sw->pid > 0 && sw->pid != wd_pid1 &&
                    sw->wd_kills >= 1 && sw->restarts >= 1 &&
                    strcmp(sw->state, "running") == 0) {
                    wd_pid2 = sw->pid;
                    wd_kills_seen = sw->wd_kills;
                    break;
                }
            }
            sleep_ms(40);
        }
        if (wd_pid2 <= 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave2 watched_worker did not recover via watchdog\n");
            failed = 1;
            goto teardown;
        }

        /* Confirm recovered watched_worker stays alive past another watchdog window */
        sleep_ms(500);
        if (read_lexinit_status(&st) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave2 status unreadable after recovery\n");
            failed = 1;
            goto teardown;
        }
        const struct svc_status *sw2 = find_svc(&st, "watched_worker");
        if (!sw2 || sw2->pid != wd_pid2 || strcmp(sw2->state, "running") != 0 ||
            sw2->wd_kills != wd_kills_seen || sw2->hb_age_ms < 0 || sw2->hb_age_ms >= 400) {
            printf("[chaos_monkey] CHAOS_FAIL wave2 recovered watched_worker unhealthy (pid=%d state=%s hb_age=%d)\n",
                   sw2 ? sw2->pid : -1, sw2 ? sw2->state : "none", sw2 ? sw2->hb_age_ms : -1);
            failed = 1;
            goto teardown;
        }
        printf("[chaos_monkey] Wave 2 PASS: watchdog escalated SIGTERM->SIGKILL->respawn pid=%d->%d wd_kills=%d hb_age=%dms\n",
               wd_pid1, wd_pid2, wd_kills_seen, sw2->hb_age_ms);
    }

    /* ======================================================================
     * WAVE 3: Lethal SIGKILL of lexinit's Sibling Guardian
     * ====================================================================== */
    __atomic_store_n(&g_current_wave, 3, __ATOMIC_RELEASE);
    int guardian_respawns = 0;
    {
        if (read_lexinit_status(&st) != 0 || st.guardian_pid <= 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave3 missing guardian_pid\n");
            failed = 1;
            goto teardown;
        }
        int g1 = st.guardian_pid;
        printf("[chaos_monkey] Wave 3: blasting sibling guardian pid=%d with SIGKILL\n", g1);
        if (kill(g1, SIGKILL) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave3 kill(%d, SIGKILL) failed errno=%d\n", g1, errno);
            failed = 1;
            goto teardown;
        }

        int g2 = 0;
        deadline = now_ms() + 2500ULL;
        while (now_ms() < deadline) {
            if (read_lexinit_status(&st) == 0 && st.guardian_pid > 0 && st.guardian_pid != g1) {
                g2 = st.guardian_pid;
                break;
            }
            sleep_ms(30);
        }
        if (g2 <= 0 || kill(g2, 0) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave3 guardian did not respawn (g1=%d g2=%d)\n", g1, g2);
            failed = 1;
            goto teardown;
        }
        guardian_respawns = 1;
        printf("[chaos_monkey] Wave 3 PASS: guardian respawned pid=%d->%d\n", g1, g2);
    }

    /* ======================================================================
     * WAVE 4: User-Space Crash Fault (SIGSEGV) + Mid-Write ext4 Client SIGKILL
     * ====================================================================== */
    __atomic_store_n(&g_current_wave, 4, __ATOMIC_RELEASE);
    int segv_isolated = 0;
    {
        /* 4a: Trigger real Ring-3 SIGSEGV in isolated child */
        pid_t segv_pid = fork();
        if (segv_pid < 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave4a fork(segv) failed\n");
            failed = 1;
            goto teardown;
        }
        if (segv_pid == 0) {
            volatile int *bad = (volatile int *)0;
            *bad = 1;
            _exit(0);
        }
        int sst = 0;
        if (waitpid(segv_pid, &sst, 0) != segv_pid || !WIFSIGNALED(sst) || WTERMSIG(sst) != SIGSEGV) {
            printf("[chaos_monkey] CHAOS_FAIL wave4a expected SIGSEGV, got status=0x%x\n", sst);
            failed = 1;
            goto teardown;
        }
        segv_isolated = 1;

        /* 4b: Mid-write ext4 client blasted with SIGKILL */
        int pfd[2];
        if (pipe(pfd) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave4b pipe() failed\n");
            failed = 1;
            goto teardown;
        }
        pid_t victim_pid = fork();
        if (victim_pid < 0) {
            close(pfd[0]);
            close(pfd[1]);
            printf("[chaos_monkey] CHAOS_FAIL wave4b fork(victim) failed\n");
            failed = 1;
            goto teardown;
        }
        if (victim_pid == 0) {
            close(pfd[0]);
            int vfd = open(CHAOS_VICTIM_PATH, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (vfd < 0) _exit(2);
            char ready_ch = 'W';
            if (write(pfd[1], &ready_ch, 1) != 1) _exit(3);
            close(pfd[1]);
            uint8_t blk[4096];
            memset(blk, 0xA5, sizeof(blk));
            for (int k = 0; k < 200; k++) {
                blk[0] = (uint8_t)k;
                if (write(vfd, blk, sizeof(blk)) != (ssize_t)sizeof(blk)) break;
                (void)fsync(vfd);
                if ((k & 7) == 7) {
                    (void)lseek(vfd, 0, SEEK_SET);
                }
            }
            close(vfd);
            _exit(0);
        }
        close(pfd[1]);
        char rch = 0;
        if (read(pfd[0], &rch, 1) != 1 || rch != 'W') {
            close(pfd[0]);
            (void)kill(victim_pid, SIGKILL);
            (void)waitpid(victim_pid, NULL, 0);
            printf("[chaos_monkey] CHAOS_FAIL wave4b victim sync failed\n");
            failed = 1;
            goto teardown;
        }
        close(pfd[0]);
        sleep_ms(20);
        (void)kill(victim_pid, SIGKILL);
        int vst = 0;
        if (waitpid(victim_pid, &vst, 0) != victim_pid || !WIFSIGNALED(vst) || WTERMSIG(vst) != SIGKILL) {
            printf("[chaos_monkey] CHAOS_FAIL wave4b expected victim SIGKILL, got status=0x%x\n", vst);
            failed = 1;
            goto teardown;
        }

        /* Confirm all supervised services stayed healthy and http_svc never restarted */
        sleep_ms(120);
        if (read_lexinit_status(&st) != 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave4 status unreadable\n");
            failed = 1;
            goto teardown;
        }
        const struct svc_status *sh = find_svc(&st, "http_svc");
        const struct svc_status *sr = find_svc(&st, "resmgr_svc");
        const struct svc_status *sw = find_svc(&st, "watched_worker");
        if (!sh || !sr || !sw ||
            sh->pid != http_pid || sh->restarts != 0 || strcmp(sh->state, "running") != 0 ||
            strcmp(sr->state, "running") != 0 || strcmp(sw->state, "running") != 0 ||
            st.guardian_pid <= 0) {
            printf("[chaos_monkey] CHAOS_FAIL wave4 service health check failed (http pid=%d/%d restarts=%d)\n",
                   sh ? sh->pid : -1, http_pid, sh ? sh->restarts : -1);
            failed = 1;
            goto teardown;
        }
        printf("[chaos_monkey] Wave 4 PASS: segv_isolated=1 ext4_victim_killed=1 all_services_healthy=1\n");
    }

    /* ======================================================================
     * WAVE 5: Stop Probes, Verify Traffic Floors, Clean Teardown & Zero-Leak
     * ====================================================================== */
    __atomic_store_n(&g_current_wave, 5, __ATOMIC_RELEASE);

teardown:
    if (probes_started) {
        __atomic_store_n(&g_probes_stop, 1, __ATOMIC_RELEASE);
        pthread_join(th_http, NULL);
        pthread_join(th_ext4, NULL);
    }

    int lexinit_rc = -1;
    stop_lexinit_and_reap(lexinit_pid, &lexinit_rc);
    cleanup_lexinit_tmpfs();

    if (failed) {
        return 1;
    }

    int http_ok = __atomic_load_n(&g_http_ok, __ATOMIC_ACQUIRE);
    int http_err = __atomic_load_n(&g_http_err, __ATOMIC_ACQUIRE);
    int ext4_files = __atomic_load_n(&g_ext4_files, __ATOMIC_ACQUIRE);
    int ext4_err = __atomic_load_n(&g_ext4_err, __ATOMIC_ACQUIRE);
    uint32_t cpu_mask = __atomic_load_n(&g_cpu_mask, __ATOMIC_ACQUIRE);
    int cpus = __builtin_popcount(cpu_mask);

    printf("[chaos_monkey] telemetry: http_ok=%d http_err=%d waves=[w1=%d,w2=%d,w3=%d,w4=%d] ext4_files=%d ext4_err=%d lexinit_rc=%d cpus=%d (mask=0x%x)\n",
           http_ok, http_err,
           g_http_wave_ok[1], g_http_wave_ok[2], g_http_wave_ok[3], g_http_wave_ok[4],
           ext4_files, ext4_err, lexinit_rc, cpus, cpu_mask);

    if (lexinit_rc != 0) {
        printf("[chaos_monkey] CHAOS_FAIL lexinit clean shutdown rc=%d (expected 0)\n", lexinit_rc);
        return 1;
    }
    if (http_ok < 50 || http_err != 0) {
        printf("[chaos_monkey] CHAOS_FAIL foreground HTTP check failed: http_ok=%d http_err=%d\n",
               http_ok, http_err);
        return 1;
    }
    if (g_http_wave_ok[1] <= 0 || g_http_wave_ok[2] <= 0 || g_http_wave_ok[3] <= 0 || g_http_wave_ok[4] <= 0) {
        printf("[chaos_monkey] CHAOS_FAIL HTTP foreground probe had 0 successes in a chaos wave: [%d,%d,%d,%d]\n",
               g_http_wave_ok[1], g_http_wave_ok[2], g_http_wave_ok[3], g_http_wave_ok[4]);
        return 1;
    }
    if (ext4_files < 10 || ext4_err != 0) {
        printf("[chaos_monkey] CHAOS_FAIL ext4 writer probe failed: ext4_files=%d ext4_err=%d\n",
               ext4_files, ext4_err);
        return 1;
    }

    printf("[chaos_monkey] CHAOS_PASS seed=%llu http_ok=%d resmgr_recoveries=%d wd_kills=%d guardian_respawns=%d segv_isolated=%d ext4_files=%d\n",
           (unsigned long long)g_seed,
           http_ok, resmgr_recoveries, wd_kills_seen, guardian_respawns, segv_isolated, ext4_files);
    return 0;
}
