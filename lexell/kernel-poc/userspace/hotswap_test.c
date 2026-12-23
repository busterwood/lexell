/* userspace/hotswap_test.c
 * Core 0 static musl test for Phase B Milestone B4 (Gate 19B):
 * Live Per-Core Kernel Hot-Swap (SYS_LEXELL_KEXEC_CORE = 1456) while an active
 * forked pipe child is streaming chunks across the hot-swap boundary.
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_KEXEC_CORE 1456
#define TOTAL_CHUNKS          64
#define PRE_SWAP_CHUNKS       10
#define CHUNK_LEN             9

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static int read_exact(int fd, char *buf, size_t n) {
    size_t got = 0;
    while (got < n) {
        ssize_t r = read(fd, buf + got, n - got);
        if (r <= 0) {
            return -1;
        }
        got += (size_t)r;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    struct utsname u1;
    if (uname(&u1) != 0) {
        fprintf(stderr, "FAIL: initial uname() failed\n");
        return 1;
    }
    if (strcmp(u1.release, "0.1.0-shared-nothing") != 0) {
        fprintf(stderr, "FAIL: unexpected v1 release=%s\n", u1.release);
        return 2;
    }

    int pfd[2];
    if (pipe2(pfd, 0) != 0) {
        fprintf(stderr, "FAIL: pipe2 failed\n");
        return 3;
    }

    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "FAIL: fork failed\n");
        return 4;
    }
    if (pid == 0) {
        close(pfd[0]);
        struct timespec ts = { .tv_sec = 0, .tv_nsec = 1000000L };
        for (int i = 0; i < TOTAL_CHUNKS; i++) {
            char msg[16];
            int len = snprintf(msg, sizeof(msg), "CHUNK_%02d\n", i);
            if (len != CHUNK_LEN || write(pfd[1], msg, CHUNK_LEN) != CHUNK_LEN) {
                _exit(10 + i);
            }
            nanosleep(&ts, NULL);
        }
        close(pfd[1]);
        _exit(0);
    }

    close(pfd[1]);

    char buf[16];
    char exp[16];
    for (int i = 0; i < PRE_SWAP_CHUNKS; i++) {
        if (read_exact(pfd[0], buf, CHUNK_LEN) != 0) {
            fprintf(stderr, "FAIL: pre-swap read_exact failed at %d\n", i);
            return 5;
        }
        buf[CHUNK_LEN] = '\0';
        snprintf(exp, sizeof(exp), "CHUNK_%02d\n", i);
        if (memcmp(buf, exp, CHUNK_LEN) != 0) {
            fprintf(stderr, "FAIL: pre-swap chunk %d mismatch got=%s exp=%s\n", i, buf, exp);
            return 6;
        }
    }

    int64_t kret = raw_syscall1(SYS_LEXELL_KEXEC_CORE, (uint64_t)(uintptr_t)"/boot/kernel_v2.elf");
    if (kret != 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_KEXEC_CORE returned %ld\n", (long)kret);
        return 7;
    }

    struct utsname u2;
    if (uname(&u2) != 0) {
        fprintf(stderr, "FAIL: post-swap uname() failed\n");
        return 8;
    }
    if (strcmp(u2.release, "0.2.0-hotswap-v2") != 0) {
        fprintf(stderr, "FAIL: unexpected v2 release=%s\n", u2.release);
        return 9;
    }

    for (int i = PRE_SWAP_CHUNKS; i < TOTAL_CHUNKS; i++) {
        if (read_exact(pfd[0], buf, CHUNK_LEN) != 0) {
            fprintf(stderr, "FAIL: post-swap read_exact failed at %d\n", i);
            return 10;
        }
        buf[CHUNK_LEN] = '\0';
        snprintf(exp, sizeof(exp), "CHUNK_%02d\n", i);
        if (memcmp(buf, exp, CHUNK_LEN) != 0) {
            fprintf(stderr, "FAIL: post-swap chunk %d mismatch got=%s exp=%s\n", i, buf, exp);
            return 11;
        }
    }
    close(pfd[0]);

    int st = 0;
    if (waitpid(pid, &st, 0) != pid || !WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        fprintf(stderr, "FAIL: child exit status=0x%x\n", st);
        return 12;
    }

    printf("[hotswap_test @ core 0] PASS: v1=%s v2=%s chunks=%d/%d dropped=0\n",
           u1.release, u2.release, TOTAL_CHUNKS, TOTAL_CHUNKS);
    printf("HOTSWAP_V2_PASS\n");
    return 0;
}
