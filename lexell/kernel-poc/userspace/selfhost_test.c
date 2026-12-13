/* userspace/selfhost_test.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/selfhost_test.c -o selfhost_test.elf
 *
 * Exercises Rung 2 / Gate 9 on live 2-core KVM:
 *   1. Writes a real Lexell program to /tmp/app.lxl.
 *   2. Forks and execs /bin/lxlc (/tmp/app.lxl --native -o /tmp/app) with LXL_LIB=/lib.
 *   3. Stats /tmp/app and prints compile time in ms and output ELF size in bytes.
 *   4. Forks and execs the freshly compiled native ELF64 binary /tmp/app in Ring 3.
 *   5. Cleans up /tmp/app and /tmp/app.lxl via unlink() and verifies exit 0.
 */
#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static const char *APP_SRC_PATH = "/tmp/app.lxl";
static const char *APP_BIN_PATH = "/tmp/app";

static const char APP_LXL_SOURCE[] =
    "fn factorial(n: int): int {\n"
    "    if n <= 1 { return 1 }\n"
    "    return n * factorial(n - 1)\n"
    "}\n"
    "fn main() {\n"
    "    var xs: []int = []\n"
    "    for i in 1..11 { append(mut &xs, i * i) }\n"
    "    var sum = 0\n"
    "    for x in xs { sum += x }\n"
    "    assert(sum == 385)\n"
    "    println(\"[compiled on LexellKernel!] factorial(10)=\" + intToStr(factorial(10)) + \" sumSq=\" + intToStr(sum))\n"
    "}\n";

static int fail(const char *msg) {
    printf("[selfhost @ core 0] FAIL: %s (errno=%d)\n", msg, errno);
    fflush(stdout);
    return 1;
}

static int write_all(int fd, const char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t w = write(fd, buf + off, len - off);
        if (w < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        off += (size_t)w;
    }
    return 0;
}

static long long elapsed_ms(const struct timespec *t0, const struct timespec *t1) {
    long long sec = (long long)(t1->tv_sec - t0->tv_sec);
    long long nsec = (long long)(t1->tv_nsec - t0->tv_nsec);
    return sec * 1000LL + nsec / 1000000LL;
}

int main(void) {
    printf("[selfhost @ core 0] writing %s (%zu bytes)...\n",
           APP_SRC_PATH, sizeof(APP_LXL_SOURCE) - 1);
    fflush(stdout);

    int fd = open(APP_SRC_PATH, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) {
        return fail("open /tmp/app.lxl failed");
    }
    if (write_all(fd, APP_LXL_SOURCE, sizeof(APP_LXL_SOURCE) - 1) != 0) {
        close(fd);
        return fail("write /tmp/app.lxl failed");
    }
    if (close(fd) != 0) {
        return fail("close /tmp/app.lxl failed");
    }

    struct timespec t0, t1;
    if (clock_gettime(CLOCK_MONOTONIC, &t0) != 0) {
        return fail("clock_gettime t0 failed");
    }

    fflush(stdout);
    pid_t comp_pid = fork();
    if (comp_pid < 0) {
        return fail("fork for /bin/lxlc failed");
    }
    if (comp_pid == 0) {
        char *const argv[] = {
            "/bin/lxlc",
            "/tmp/app.lxl",
            "--native",
            "-o",
            "/tmp/app",
            NULL
        };
        char *const envp[] = {
            "LXL_LIB=/lib",
            NULL
        };
        execve("/bin/lxlc", argv, envp);
        _exit(127);
    }

    int st = 0;
    if (waitpid(comp_pid, &st, 0) != comp_pid) {
        return fail("waitpid for /bin/lxlc failed");
    }
    if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) {
        printf("[selfhost @ core 0] FAIL: /bin/lxlc failed (wstatus=0x%x)\n", st);
        fflush(stdout);
        return 1;
    }

    if (clock_gettime(CLOCK_MONOTONIC, &t1) != 0) {
        return fail("clock_gettime t1 failed");
    }

    struct stat sb;
    memset(&sb, 0, sizeof(sb));
    if (stat(APP_BIN_PATH, &sb) != 0) {
        return fail("stat /tmp/app failed");
    }

    long long compile_ms = elapsed_ms(&t0, &t1);
    printf("[selfhost @ core 0] compiled /tmp/app.lxl -> /tmp/app (%lld bytes) in %lld ms\n",
           (long long)sb.st_size, compile_ms);
    fflush(stdout);

    pid_t app_pid = fork();
    if (app_pid < 0) {
        return fail("fork for /tmp/app failed");
    }
    if (app_pid == 0) {
        char *const argv[] = { "/tmp/app", NULL };
        char *const envp[] = { NULL };
        execve("/tmp/app", argv, envp);
        _exit(127);
    }

    int app_st = 0;
    if (waitpid(app_pid, &app_st, 0) != app_pid) {
        return fail("waitpid for /tmp/app failed");
    }
    if (!WIFEXITED(app_st) || WEXITSTATUS(app_st) != 0) {
        printf("[selfhost @ core 0] FAIL: /tmp/app failed (wstatus=0x%x)\n", app_st);
        fflush(stdout);
        return 1;
    }

    if (unlink(APP_BIN_PATH) != 0) {
        return fail("unlink /tmp/app failed");
    }
    if (unlink(APP_SRC_PATH) != 0) {
        return fail("unlink /tmp/app.lxl failed");
    }

    printf("[selfhost @ core 0] ALL GATE 9 SELF-HOSTING CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}
