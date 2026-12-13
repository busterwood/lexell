/* userspace/phase7_test.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/phase7_test.c -o build/phase7_test.elf
 *
 * Exercises Phase 7B Gate 7 on live 2-core KVM:
 *   Test A: Ring-3 fault isolation (child NULL deref -> SIGSEGV, parent survives)
 *   Test B: Demand user stack growth (64 KiB stack array > 32 KiB initial stack)
 *   Test C: fork() + execve("/bin/mod2") + waitpid() -> exit status 77
 *   Test D: 100 rounds mmap/munmap (256 KiB) + 200 sequential fork/waitpid cycles
 *   Test E: kill(pid, SIGKILL) + waitpid(-1) ECHILD verification
 */
#define _GNU_SOURCE

#include <errno.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[phase7 test @ core 0] FAIL: %s (errno=%d)\n", msg, errno);
    fflush(stdout);
    return 1;
}

static __attribute__((noinline)) int test_demand_stack(void) {
    volatile unsigned char buf[65536];
    for (size_t i = 0; i < sizeof(buf); i++) {
        buf[i] = (unsigned char)((i * 37 + 13) & 0xff);
    }
    for (size_t i = 0; i < sizeof(buf); i++) {
        if (buf[i] != (unsigned char)((i * 37 + 13) & 0xff)) {
            return 1;
        }
    }
    return 42;
}

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;

    /* Test A: Ring-3 Fault Isolation */
    fflush(stdout);
    pid_t pid_a = fork();
    if (pid_a < 0) {
        return fail("Test A fork failed");
    }
    if (pid_a == 0) {
        *(volatile int *)0 = 42;
        _exit(1);
    }
    int st_a = 0;
    if (waitpid(pid_a, &st_a, 0) != pid_a) {
        return fail("Test A waitpid failed");
    }
    if (!WIFSIGNALED(st_a) || WTERMSIG(st_a) != SIGSEGV) {
        printf("[phase7 test @ core 0] FAIL: Test A expected SIGSEGV(11), got wstatus=0x%x\n", st_a);
        fflush(stdout);
        return 1;
    }

    /* Test B: Demand User Stack Growth (64 KiB on stack) */
    fflush(stdout);
    pid_t pid_b = fork();
    if (pid_b < 0) {
        return fail("Test B fork failed");
    }
    if (pid_b == 0) {
        _exit(test_demand_stack());
    }
    int st_b = 0;
    if (waitpid(pid_b, &st_b, 0) != pid_b) {
        return fail("Test B waitpid failed");
    }
    if (!WIFEXITED(st_b) || WEXITSTATUS(st_b) != 42) {
        printf("[phase7 test @ core 0] FAIL: Test B expected exit 42, got wstatus=0x%x\n", st_b);
        fflush(stdout);
        return 1;
    }

    /* Test C: fork + execve("/bin/mod2") + waitpid */
    fflush(stdout);
    pid_t pid_c = fork();
    if (pid_c < 0) {
        return fail("Test C fork failed");
    }
    if (pid_c == 0) {
        char *const c_argv[] = { "/bin/mod2", NULL };
        char *const c_envp[] = { NULL };
        execve("/bin/mod2", c_argv, c_envp);
        _exit(99);
    }
    int st_c = 0;
    if (waitpid(pid_c, &st_c, 0) != pid_c) {
        return fail("Test C waitpid failed");
    }
    if (!WIFEXITED(st_c) || WEXITSTATUS(st_c) != 77) {
        printf("[phase7 test @ core 0] FAIL: Test C expected exit 77, got wstatus=0x%x\n", st_c);
        fflush(stdout);
        return 1;
    }

    /* Test D1: 100 rounds of mmap(256 KiB) -> touch every page -> munmap(256 KiB) */
    const size_t map_sz = 256 * 1024;
    for (int r = 0; r < 100; r++) {
        volatile unsigned char *p = mmap(NULL, map_sz, PROT_READ | PROT_WRITE,
                                         MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            return fail("Test D1 mmap(256 KiB) failed");
        }
        for (size_t off = 0; off < map_sz; off += 4096) {
            p[off] = (unsigned char)((r + (off >> 12)) & 0xff);
        }
        for (size_t off = 0; off < map_sz; off += 4096) {
            if (p[off] != (unsigned char)((r + (off >> 12)) & 0xff)) {
                munmap((void *)p, map_sz);
                return fail("Test D1 mmap page verification failed");
            }
        }
        if (munmap((void *)p, map_sz) != 0) {
            return fail("Test D1 munmap(256 KiB) failed");
        }
    }

    /* Test D2: 200 sequential fork/waitpid cycles with per-child allocation */
    fflush(stdout);
    for (int i = 0; i < 200; i++) {
        pid_t c = fork();
        if (c < 0) {
            return fail("Test D2 fork failed");
        }
        if (c == 0) {
            unsigned char *m = malloc(8192);
            if (!m) {
                _exit(127);
            }
            m[0] = (unsigned char)(i & 0xff);
            m[4096] = (unsigned char)((i + 1) & 0xff);
            if (m[0] != (unsigned char)(i & 0xff) || m[4096] != (unsigned char)((i + 1) & 0xff)) {
                free(m);
                _exit(126);
            }
            free(m);
            _exit(i & 0x7f);
        }
        int st = 0;
        if (waitpid(c, &st, 0) != c) {
            return fail("Test D2 waitpid failed");
        }
        if (!WIFEXITED(st) || WEXITSTATUS(st) != (i & 0x7f)) {
            printf("[phase7 test @ core 0] FAIL: Test D2 iter=%d expected=%d got wstatus=0x%x\n",
                   i, i & 0x7f, st);
            fflush(stdout);
            return 1;
        }
    }

    /* Test E: kill(SIGKILL) + WNOHANG + ECHILD check */
    fflush(stdout);
    pid_t pid_e = fork();
    if (pid_e < 0) {
        return fail("Test E fork failed");
    }
    if (pid_e == 0) {
        for (;;) {
            sched_yield();
        }
    }
    if (kill(pid_e, 0) != 0) {
        return fail("Test E kill(0) failed");
    }
    int st_e = 0;
    if (waitpid(pid_e, &st_e, WNOHANG) != 0) {
        return fail("Test E waitpid(WNOHANG) expected 0");
    }
    if (kill(pid_e, SIGKILL) != 0) {
        return fail("Test E kill(SIGKILL) failed");
    }
    if (waitpid(pid_e, &st_e, 0) != pid_e) {
        return fail("Test E waitpid failed");
    }
    if (!WIFSIGNALED(st_e) || WTERMSIG(st_e) != SIGKILL) {
        printf("[phase7 test @ core 0] FAIL: Test E expected SIGKILL(9), got wstatus=0x%x\n", st_e);
        fflush(stdout);
        return 1;
    }
    errno = 0;
    if (waitpid(-1, &st_e, 0) != -1 || errno != ECHILD) {
        return fail("Test E expected -1/ECHILD when no children remain");
    }

    printf("[phase7 test @ core 0] ALL GATE 7 CHECKS PASSED (SIGSEGV isolation, demand stack, execve, 200 forks, 100 mmap/munmap)!\n");
    fflush(stdout);
    return 0;
}
