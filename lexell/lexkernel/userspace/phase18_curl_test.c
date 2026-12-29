/* userspace/phase18_curl_test.c
 * Phase 18 (Gate 23A): Run unmodified host /usr/bin/curl inside LexellKernel
 * against a live host Python HTTP server returning an 8,192-byte multi-MSS body.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define EXPECTED_SIZE 8192
#define LINE_LEN      32
#define NUM_LINES     (EXPECTED_SIZE / LINE_LEN)

static uint64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)(ts.tv_nsec / 1000000L);
}

static uint32_t fnv1a32(const uint8_t *data, size_t n) {
    uint32_t h = 2166136261u;
    for (size_t i = 0; i < n; i++) {
        h ^= data[i];
        h *= 16777619u;
    }
    return h;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    int pfd = open("/etc/host_port", O_RDONLY);
    if (pfd < 0) {
        fprintf(stderr, "FAIL: open(/etc/host_port) errno=%d\n", errno);
        return 1;
    }
    char port_buf[32];
    ssize_t pr = read(pfd, port_buf, sizeof(port_buf) - 1);
    close(pfd);
    if (pr <= 0) {
        fprintf(stderr, "FAIL: read(/etc/host_port) failed\n");
        return 2;
    }
    port_buf[pr] = '\0';
    int host_port = atoi(port_buf);
    if (host_port <= 0 || host_port > 65535) {
        fprintf(stderr, "FAIL: invalid host_port=%d\n", host_port);
        return 3;
    }

    char url[128];
    snprintf(url, sizeof(url), "http://10.0.2.2:%d/big", host_port);

    uint64_t t0 = now_ms();
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "FAIL: fork errno=%d\n", errno);
        return 4;
    }
    if (pid == 0) {
        char *const argv[] = {
            "/usr/bin/curl",
            "-sS",
            "--noproxy", "*",
            url,
            "-o", "/tmp/curl_out.txt",
            NULL
        };
        char *const envp[] = {
            "PATH=/usr/bin:/bin",
            "LD_LIBRARY_PATH=/usr/lib:/lib",
            "HOME=/tmp",
            NULL
        };
        execve("/usr/bin/curl", argv, envp);
        fprintf(stderr, "FAIL: execve(/usr/bin/curl) errno=%d\n", errno);
        _exit(127);
    }

    int st = 0;
    if (waitpid(pid, &st, 0) != pid) {
        fprintf(stderr, "FAIL: waitpid errno=%d\n", errno);
        return 5;
    }
    uint64_t elapsed_ms = now_ms() - t0;
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: /usr/bin/curl exited with status=0x%x\n", st);
        return 6;
    }

    int ofd = open("/tmp/curl_out.txt", O_RDONLY);
    if (ofd < 0) {
        fprintf(stderr, "FAIL: open(/tmp/curl_out.txt) errno=%d\n", errno);
        return 7;
    }
    uint8_t *buf = malloc(EXPECTED_SIZE + 64);
    if (!buf) {
        close(ofd);
        return 8;
    }
    size_t total = 0;
    while (total < EXPECTED_SIZE + 64) {
        ssize_t n = read(ofd, buf + total, (EXPECTED_SIZE + 64) - total);
        if (n < 0) {
            if (errno == EINTR) continue;
            close(ofd);
            free(buf);
            return 9;
        }
        if (n == 0) break;
        total += (size_t)n;
    }
    close(ofd);
    unlink("/tmp/curl_out.txt");

    if (total != EXPECTED_SIZE) {
        fprintf(stderr, "FAIL: curl_out size=%zu (expected %d)\n", total, EXPECTED_SIZE);
        free(buf);
        return 10;
    }

    uint8_t expected[EXPECTED_SIZE];
    for (int i = 0; i < NUM_LINES; i++) {
        char line[LINE_LEN + 1];
        snprintf(line, sizeof(line), "LEXELL_CURL_%04d_0123456789ABCD\n", i);
        memcpy(expected + i * LINE_LEN, line, LINE_LEN);
    }
    if (memcmp(buf, expected, EXPECTED_SIZE) != 0) {
        fprintf(stderr, "FAIL: curl body byte mismatch\n");
        free(buf);
        return 11;
    }

    uint32_t cksum = fnv1a32(buf, EXPECTED_SIZE);
    uint32_t exp_cksum = fnv1a32(expected, EXPECTED_SIZE);
    free(buf);

    printf("[phase18_curl @ core 0] PASS: url=%s bytes=%zu fnv1a=0x%08x (exp=0x%08x) elapsed_ms=%llu\n",
           url, total, cksum, exp_cksum, (unsigned long long)elapsed_ms);
    printf("PHASE18_CURL_PASS\n");
    return 0;
}
