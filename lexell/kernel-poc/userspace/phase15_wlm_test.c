#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sendfile.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SET_ENCLAVE 452
#define SYS_LEXELL_DROP_CAPS   468
#define QOS_LATENCY_SLA        1
#define QOS_INTERACTIVE        2
#define QOS_BATCH_BG           3

static volatile sig_atomic_t g_eevdf_stop = 0;

static void on_eevdf_stop(int sig) {
    (void)sig;
    g_eevdf_stop = 1;
}

static int read_text_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return (int)n;
}

static int read_self_qos(void) {
    int fd = open("/proc/self/status", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    char *p = strstr(buf, "Qos:\t");
    if (!p) return -1;
    return atoi(p + 5);
}

static int read_self_stat_nice(int *prio_out, int *nice_out) {
    int fd = open("/proc/self/stat", O_RDONLY);
    if (fd < 0) return -1;
    char buf[512];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    char *rp = strrchr(buf, ')');
    if (!rp) return -1;
    /* Fields after ") ": 3=state 4=ppid ... 18=priority 19=nice */
    int field = 3;
    char *s = rp + 2;
    while (*s && field < 18) {
        while (*s && *s != ' ') s++;
        while (*s == ' ') s++;
        field++;
    }
    if (field != 18) return -1;
    *prio_out = atoi(s);
    while (*s && *s != ' ') s++;
    while (*s == ' ') s++;
    *nice_out = atoi(s);
    return 0;
}

static int test_linux_priority_wlm(void) {
    long gp = syscall(SYS_getpriority, 0, 0);
    if (gp != 20 || read_self_qos() != 2) {
        fprintf(stderr, "FAIL: default getpriority=%ld qos=%d\n", gp, read_self_qos());
        return 1;
    }

    if (syscall(SYS_setpriority, 0, 0, 19) != 0) {
        fprintf(stderr, "FAIL: setpriority(19) errno=%d\n", errno);
        return 1;
    }
    gp = syscall(SYS_getpriority, 0, 0);
    int pr = 0, ni = 0;
    if (gp != 1 || read_self_qos() != 3 || read_self_stat_nice(&pr, &ni) != 0 || pr != 39 || ni != 19) {
        fprintf(stderr, "FAIL: nice=19 gp=%ld qos=%d stat=(%d,%d)\n", gp, read_self_qos(), pr, ni);
        return 1;
    }
    char enc_buf[1024];
    char st_buf[1024];
    if (read_text_file("/proc/self/enclave", enc_buf, sizeof(enc_buf)) <= 0 ||
        !strstr(enc_buf, "qos: 3 (batch-bg)\n") ||
        !strstr(enc_buf, "nice: 19\n") ||
        !strstr(enc_buf, "ioprio: 0x4004\n") ||
        !strstr(enc_buf, "vip: 0.0.0.0\n") ||
        !strstr(enc_buf, "weight=33 slice=8 vruntime=") ||
        !strstr(enc_buf, " vdeadline=")) {
        fprintf(stderr, "FAIL: /proc/self/enclave mismatch for nice=19:\n%s\n", enc_buf);
        return 1;
    }
    if (read_text_file("/proc/self/status", st_buf, sizeof(st_buf)) <= 0 ||
        !strstr(st_buf, "Qos:\t3\nEnclave:\tbatch-bg\n")) {
        fprintf(stderr, "FAIL: /proc/self/status Enclave mismatch for nice=19:\n%s\n", st_buf);
        return 1;
    }

    if (syscall(SYS_setpriority, 0, 0, -5) != 0) {
        fprintf(stderr, "FAIL: setpriority(-5) errno=%d\n", errno);
        return 1;
    }
    gp = syscall(SYS_getpriority, 0, 0);
    if (gp != 25 || read_self_qos() != 1 || read_self_stat_nice(&pr, &ni) != 0 || pr != 15 || ni != -5) {
        fprintf(stderr, "FAIL: nice=-5 gp=%ld qos=%d stat=(%d,%d)\n", gp, read_self_qos(), pr, ni);
        return 1;
    }
    if (read_text_file("/proc/self/enclave", enc_buf, sizeof(enc_buf)) <= 0 ||
        !strstr(enc_buf, "qos: 1 (latency-sla)\n") ||
        !strstr(enc_buf, "nice: -5\n") ||
        !strstr(enc_buf, "ioprio: 0x4004\n") ||
        !strstr(enc_buf, "weight=5096 slice=2 vruntime=") ||
        !strstr(enc_buf, " vdeadline=")) {
        fprintf(stderr, "FAIL: /proc/self/enclave mismatch for nice=-5:\n%s\n", enc_buf);
        return 1;
    }
    if (read_text_file("/proc/self/status", st_buf, sizeof(st_buf)) <= 0 ||
        !strstr(st_buf, "Qos:\t1\nEnclave:\tlatency-sla\n")) {
        fprintf(stderr, "FAIL: /proc/self/status Enclave mismatch for nice=-5:\n%s\n", st_buf);
        return 1;
    }

    if (syscall(SYS_setpriority, 0, 0, 0) != 0 || syscall(SYS_getpriority, 0, 0) != 20 || read_self_qos() != 2) {
        fprintf(stderr, "FAIL: setpriority(0) restore failed\n");
        return 1;
    }

    long iop = syscall(SYS_ioprio_get, 1, 0);
    if (iop != ((2L << 13) | 4L)) {
        fprintf(stderr, "FAIL: default ioprio_get=0x%lx\n", iop);
        return 1;
    }
    if (syscall(SYS_ioprio_set, 1, 0, (3L << 13) | 0L) != 0 ||
        syscall(SYS_ioprio_get, 1, 0) != ((3L << 13) | 0L) || read_self_qos() != 3) {
        fprintf(stderr, "FAIL: ioprio IDLE -> BATCH_BG failed\n");
        return 1;
    }
    if (read_text_file("/proc/self/enclave", enc_buf, sizeof(enc_buf)) <= 0 ||
        !strstr(enc_buf, "ioprio: 0x6000\n") || !strstr(enc_buf, "qos: 3 (batch-bg)\n")) {
        fprintf(stderr, "FAIL: /proc/self/enclave mismatch for ioprio IDLE:\n%s\n", enc_buf);
        return 1;
    }
    if (syscall(SYS_ioprio_set, 1, 0, (1L << 13) | 0L) != 0 ||
        syscall(SYS_ioprio_get, 1, 0) != ((1L << 13) | 0L) || read_self_qos() != 1) {
        fprintf(stderr, "FAIL: ioprio RT -> LATENCY_SLA failed\n");
        return 1;
    }
    if (syscall(SYS_ioprio_set, 1, 0, (2L << 13) | 7L) != 0 || read_self_qos() != 3) {
        fprintf(stderr, "FAIL: ioprio BE(7) -> BATCH_BG failed\n");
        return 1;
    }
    if (syscall(SYS_ioprio_set, 1, 0, (2L << 13) | 3L) != 0 || read_self_qos() != 2) {
        fprintf(stderr, "FAIL: ioprio BE(3) -> INTERACTIVE failed\n");
        return 1;
    }
    errno = 0;
    if (syscall(SYS_ioprio_set, 1, 0, (4L << 13)) != -1 || errno != EINVAL) {
        fprintf(stderr, "FAIL: invalid ioprio class expected EINVAL, errno=%d\n", errno);
        return 1;
    }
    errno = 0;
    if (syscall(SYS_ioprio_set, 1, 0, (2L << 13) | 8L) != -1 || errno != EINVAL) {
        fprintf(stderr, "FAIL: invalid ioprio data expected EINVAL, errno=%d\n", errno);
        return 1;
    }

    pid_t unpriv = fork();
    if (unpriv < 0) return 1;
    if (unpriv == 0) {
        if (syscall(SYS_LEXELL_DROP_CAPS, ~0ULL) != 0) _exit(40);
        if (setuid(1000) != 0) _exit(41);
        errno = 0;
        if (syscall(SYS_setpriority, 0, 0, -5) != -1 || errno != EACCES) _exit(42);
        errno = 0;
        if (syscall(SYS_ioprio_set, 1, 0, (1L << 13)) != -1 || errno != EPERM) _exit(43);
        if (syscall(SYS_setpriority, 0, 0, 15) != 0 || read_self_qos() != 3) _exit(44);
        _exit(0);
    }
    int ust = 0;
    if (waitpid(unpriv, &ust, 0) != unpriv || !WIFEXITED(ust) || WEXITSTATUS(ust) != 0) {
        fprintf(stderr, "FAIL: unpriv priority check failed status=0x%x\n", ust);
        return 1;
    }
    char lk_buf[2048];
    if (read_text_file("/proc/lexkernel", lk_buf, sizeof(lk_buf)) <= 0 ||
        !strstr(lk_buf, "kernel_ver=1 ") ||
        !strstr(lk_buf, "hotswaps=0 ") ||
        !strstr(lk_buf, "wlm_dma_reserved=8") ||
        !strstr(lk_buf, "eevdf_picks=") ||
        !strstr(lk_buf, "eevdf_preempts=") ||
        !strstr(lk_buf, "eevdf_vclock=")) {
        fprintf(stderr, "FAIL: /proc/lexkernel telemetry mismatch:\n%s\n", lk_buf);
        return 1;
    }
    char *ep = strstr(lk_buf, "eevdf_picks=");
    unsigned long long picks = ep ? strtoull(ep + 12, NULL, 10) : 0ULL;
    if (picks == 0ULL) {
        fprintf(stderr, "FAIL: expected eevdf_picks > 0 in /proc/lexkernel:\n%s\n", lk_buf);
        return 1;
    }
    printf("[phase15_wlm @ core 0] PASS: nice/ioprio -> WLM EnclaveTag + /proc/self/enclave + /proc/lexkernel verified (eevdf_picks=%llu)\n", picks);
    return 0;
}

static int test_eevdf_weighted_share(void) {
    int ready_pfd[2];
    int inter_pfd[2];
    int batch_pfd[2];
    if (pipe(ready_pfd) != 0 || pipe(inter_pfd) != 0 || pipe(batch_pfd) != 0) {
        fprintf(stderr, "FAIL: pipe for eevdf weighted share\n");
        return 1;
    }

    pid_t pids[2];
    for (int role = 0; role < 2; role++) {
        pid_t pid = fork();
        if (pid < 0) return 1;
        if (pid == 0) {
            close(ready_pfd[0]);
            close(inter_pfd[0]);
            close(batch_pfd[0]);
            int out_fd = (role == 0) ? inter_pfd[1] : batch_pfd[1];
            close((role == 0) ? batch_pfd[1] : inter_pfd[1]);

            struct sigaction sa;
            memset(&sa, 0, sizeof(sa));
            sa.sa_handler = on_eevdf_stop;
            sigaction(SIGTERM, &sa, NULL);

            int qos = (role == 0) ? QOS_INTERACTIVE : QOS_BATCH_BG;
            if (syscall(SYS_LEXELL_SET_ENCLAVE, qos, 0, 0) != 0) _exit(50 + role);

            char mark = (role == 0) ? 'I' : 'B';
            if (write(ready_pfd[1], &mark, 1) != 1) _exit(60 + role);
            close(ready_pfd[1]);

            uint64_t iters = 0;
            volatile uint64_t acc = 0;
            while (!g_eevdf_stop) {
                for (int k = 0; k < 2000; k++) {
                    acc += (uint64_t)k;
                }
                iters++;
            }
            (void)acc;
            if (write(out_fd, &iters, sizeof(iters)) != (ssize_t)sizeof(iters)) _exit(70 + role);
            close(out_fd);
            _exit(0);
        }
        pids[role] = pid;
    }
    close(ready_pfd[1]);
    close(inter_pfd[1]);
    close(batch_pfd[1]);

    for (int r = 0; r < 2; r++) {
        char ch = 0;
        if (read(ready_pfd[0], &ch, 1) != 1) return 1;
    }
    close(ready_pfd[0]);

    struct timespec win = {0, 150000000L}; /* 150 ms */
    nanosleep(&win, NULL);

    kill(pids[0], SIGTERM);
    kill(pids[1], SIGTERM);

    uint64_t inter_iters = 0, batch_iters = 0;
    if (read(inter_pfd[0], &inter_iters, sizeof(inter_iters)) != (ssize_t)sizeof(inter_iters)) return 1;
    if (read(batch_pfd[0], &batch_iters, sizeof(batch_iters)) != (ssize_t)sizeof(batch_iters)) return 1;
    close(inter_pfd[0]);
    close(batch_pfd[0]);

    for (int r = 0; r < 2; r++) {
        int st = 0;
        if (waitpid(pids[r], &st, 0) != pids[r] || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
            fprintf(stderr, "FAIL: eevdf share child %d status=0x%x\n", r, st);
            return 1;
        }
    }

    if (batch_iters == 0 || inter_iters < batch_iters * 3ULL) {
        fprintf(stderr, "FAIL: EEVDF weighted share out of bounds: inter=%llu batch=%llu\n",
                (unsigned long long)inter_iters, (unsigned long long)batch_iters);
        return 1;
    }
    printf("[phase15_wlm @ core 0] PASS: EEVDF weighted CPU share verified (inter=%llu batch=%llu)\n",
           (unsigned long long)inter_iters, (unsigned long long)batch_iters);
    return 0;
}

static int test_sendfile_to_tcp_socket(void) {
    const size_t file_sz = 20480;
    uint8_t *orig = malloc(file_sz);
    uint8_t *rx   = malloc(file_sz);
    if (!orig || !rx) return 1;
    for (size_t i = 0; i < file_sz; i++) {
        orig[i] = (uint8_t)((i * 37U + 11U) & 0xffU);
    }
    int ffd = open("/tmp/sf_test.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (ffd < 0) { free(orig); free(rx); return 1; }
    if (write(ffd, orig, file_sz) != (ssize_t)file_sz) {
        close(ffd); unlink("/tmp/sf_test.bin"); free(orig); free(rx); return 1;
    }

    int srv = socket(AF_INET, SOCK_STREAM, 0);
    int cli = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0 || cli < 0) return 1;
    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    sa.sin_port = htons(18089);
    if (bind(srv, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(srv, 4) != 0) {
        fprintf(stderr, "FAIL: sendfile tcp bind/listen errno=%d\n", errno);
        return 1;
    }
    if (connect(cli, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        fprintf(stderr, "FAIL: sendfile tcp connect errno=%d\n", errno);
        return 1;
    }
    int peer = accept(srv, NULL, NULL);
    if (peer < 0) {
        fprintf(stderr, "FAIL: sendfile tcp accept errno=%d\n", errno);
        return 1;
    }

    off_t off = 123;
    const size_t expect_len = file_sz - 123;
    size_t sent_tot = 0;
    while (sent_tot < expect_len) {
        ssize_t n = sendfile(cli, ffd, &off, expect_len - sent_tot);
        if (n <= 0) {
            fprintf(stderr, "FAIL: sendfile returned %ld errno=%d\n", (long)n, errno);
            return 1;
        }
        sent_tot += (size_t)n;
    }
    if ((size_t)off != file_sz) {
        fprintf(stderr, "FAIL: sendfile off=%lld expected=%zu\n", (long long)off, file_sz);
        return 1;
    }

    size_t got_tot = 0;
    while (got_tot < expect_len) {
        ssize_t n = recv(peer, rx + got_tot, expect_len - got_tot, 0);
        if (n <= 0) {
            fprintf(stderr, "FAIL: recv returned %ld errno=%d\n", (long)n, errno);
            return 1;
        }
        got_tot += (size_t)n;
    }
    if (memcmp(rx, orig + 123, expect_len) != 0) {
        fprintf(stderr, "FAIL: sendfile payload mismatch\n");
        return 1;
    }

    close(peer);
    close(cli);
    close(srv);
    close(ffd);
    unlink("/tmp/sf_test.bin");
    free(orig);
    free(rx);
    printf("[phase15_wlm @ core 0] PASS: sendfile(tcp_sock, vfs_file, off=123, %zu B) verified\n", expect_len);
    return 0;
}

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
    if (test_linux_priority_wlm() != 0) return 1;
    if (test_eevdf_weighted_share() != 0) return 1;
    if (test_sendfile_to_tcp_socket() != 0) return 1;
    printf("WLM_SLA_PASS\n");
    return 0;
}
