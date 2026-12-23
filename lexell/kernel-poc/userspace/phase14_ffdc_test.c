#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_TEST_SOFT_TRAP 1459

static void die(const char *msg) {
    fprintf(stderr, "FAIL: %s (errno=%d)\n", msg, errno);
    exit(1);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[phase14 @ core 0] starting Phase A Gate 15 FRR + FFDC + /proc/ffdc test...\n");

    /* 1. Child 1: opens pipe to parent, maps 16 pages, triggers bounds trap (syscall 1459, 1, 7) */
    int pfd[2];
    if (pipe(pfd) != 0) {
        die("pipe");
    }
    pid_t c1 = fork();
    if (c1 < 0) {
        die("fork child 1");
    }
    if (c1 == 0) {
        close(pfd[0]);
        volatile uint8_t *mem = mmap(
            NULL, 16 * 4096, PROT_READ | PROT_WRITE,
            MAP_PRIVATE | MAP_ANONYMOUS, -1, 0
        );
        if (mem == MAP_FAILED) {
            _exit(10);
        }
        for (int p = 0; p < 16; p++) {
            mem[p * 4096] = (uint8_t)(0xa0 + p);
        }
        const char ready = 'R';
        if (write(pfd[1], &ready, 1) != 1) {
            _exit(11);
        }
        syscall(SYS_LEXELL_TEST_SOFT_TRAP, 1, 7);
        _exit(12);
    }

    close(pfd[1]);
    char ch = 0;
    ssize_t n = read(pfd[0], &ch, 1);
    if (n != 1 || ch != 'R') {
        die("expected ready byte from child 1");
    }
    /* Child 1 triggers Ring-0 bounds trap -> FRR must close pfd[1] -> immediate EOF (0) */
    n = read(pfd[0], &ch, 1);
    if (n != 0) {
        fprintf(stderr, "FAIL: expected pipe EOF (0) after child 1 FRR, got %zd\n", n);
        return 1;
    }
    close(pfd[0]);

    int st1 = 0;
    if (waitpid(c1, &st1, 0) != c1) {
        die("waitpid child 1");
    }
    if (!WIFSIGNALED(st1) || WTERMSIG(st1) != SIGABRT) {
        fprintf(stderr, "FAIL: child 1 expected SIGABRT (%d), got wstatus=0x%x\n", SIGABRT, st1);
        return 1;
    }
    printf("[phase14 @ core 0] PASS: child 1 Ring-0 bounds trap recovered via FRR (pipe EOF + SIGABRT)\n");

    /* 2. Child 2: deliberate panic("test frr") via syscall(1459, 2, 0) */
    pid_t c2 = fork();
    if (c2 < 0) {
        die("fork child 2");
    }
    if (c2 == 0) {
        volatile uint8_t *mem = mmap(
            NULL, 8 * 4096, PROT_READ | PROT_WRITE,
            MAP_PRIVATE | MAP_ANONYMOUS, -1, 0
        );
        if (mem == MAP_FAILED) {
            _exit(20);
        }
        for (int p = 0; p < 8; p++) {
            mem[p * 4096] = (uint8_t)(0x50 + p);
        }
        syscall(SYS_LEXELL_TEST_SOFT_TRAP, 2, 0);
        _exit(21);
    }

    int st2 = 0;
    if (waitpid(c2, &st2, 0) != c2) {
        die("waitpid child 2");
    }
    if (!WIFSIGNALED(st2) || WTERMSIG(st2) != SIGABRT) {
        fprintf(stderr, "FAIL: child 2 expected SIGABRT (%d), got wstatus=0x%x\n", SIGABRT, st2);
        return 1;
    }
    printf("[phase14 @ core 0] PASS: child 2 Ring-0 panic(\"test frr\") recovered via FRR (SIGABRT)\n");

    /* 3. Read /proc/ffdc and verify both FFDC records */
    struct stat st_ffdc;
    if (stat("/proc/ffdc", &st_ffdc) != 0) {
        die("stat /proc/ffdc");
    }
    int ffdc_fd = open("/proc/ffdc", O_RDONLY);
    if (ffdc_fd < 0) {
        die("open /proc/ffdc");
    }
    char buf[4096];
    size_t total = 0;
    while (total + 1 < sizeof(buf)) {
        ssize_t r = read(ffdc_fd, buf + total, sizeof(buf) - 1 - total);
        if (r < 0) {
            die("read /proc/ffdc");
        }
        if (r == 0) {
            break;
        }
        total += (size_t)r;
    }
    buf[total] = '\0';
    close(ffdc_fd);

    printf("--- /proc/ffdc (%zu bytes, stat.st_size=%ld) ---\n%s--- end /proc/ffdc ---\n",
           total, (long)st_ffdc.st_size, buf);

    if (strstr(buf, "seq=0 ") == NULL || strstr(buf, "seq=1 ") == NULL) {
        die("/proc/ffdc missing seq=0 or seq=1");
    }
    if (strstr(buf, "trap=3 ") == NULL || strstr(buf, "trap=12 ") == NULL) {
        die("/proc/ffdc missing trap=3 (bounds) or trap=12 (panic)");
    }
    if (strstr(buf, "sys=1459 ") == NULL) {
        die("/proc/ffdc missing sys=1459");
    }
    if (strstr(buf, "qos=2 ") == NULL) {
        die("/proc/ffdc missing qos=2");
    }
    if (strstr(buf, "test frr") == NULL) {
        die("/proc/ffdc missing \"test frr\"");
    }
    if (strstr(buf, "where=sched.lxl:") == NULL) {
        die("/proc/ffdc missing where=sched.lxl:");
    }
    if (strstr(buf, "rip=0x") == NULL || strstr(buf, "rip=0x0000000000000000") != NULL) {
        die("/proc/ffdc missing non-zero rip=0x...");
    }
    printf("[phase14 @ core 0] PASS: /proc/ffdc contains both captured FFDC records\n");

    /* 3b. Read /proc/ffdc_lbr and verify the extended LBR scaffold ring */
    struct stat st_lbr;
    if (stat("/proc/ffdc_lbr", &st_lbr) != 0) {
        die("stat /proc/ffdc_lbr");
    }
    int lbr_fd = open("/proc/ffdc_lbr", O_RDONLY);
    if (lbr_fd < 0) {
        die("open /proc/ffdc_lbr");
    }
    char lbuf[4096];
    size_t ltotal = 0;
    while (ltotal + 1 < sizeof(lbuf)) {
        ssize_t r = read(lbr_fd, lbuf + ltotal, sizeof(lbuf) - 1 - ltotal);
        if (r < 0) {
            die("read /proc/ffdc_lbr");
        }
        if (r == 0) {
            break;
        }
        ltotal += (size_t)r;
    }
    lbuf[ltotal] = '\0';
    close(lbr_fd);
    printf("--- /proc/ffdc_lbr (%zu bytes, stat.st_size=%ld) ---\n%s--- end /proc/ffdc_lbr ---\n",
           ltotal, (long)st_lbr.st_size, lbuf);
    if (strstr(lbuf, "lbrseq=0 ") == NULL || strstr(lbuf, "lbrseq=1 ") == NULL) {
        die("/proc/ffdc_lbr missing lbrseq=0 or lbrseq=1");
    }
    if (strstr(lbuf, "pairs=0") == NULL) {
        die("/proc/ffdc_lbr missing pairs=0 scaffold marker");
    }
    if (strstr(lbuf, "capture=") == NULL || strstr(lbuf, "lbrv2=") == NULL || strstr(lbuf, "stack=") == NULL) {
        die("/proc/ffdc_lbr missing LBR state fields");
    }
    printf("[phase14 @ core 0] PASS: /proc/ffdc_lbr exposes LBR scaffold ring (pairs=0, never reads unverified MSRs)\n");

    /* 4. Spawn a normal post-recovery child to prove core/scheduler/PMM/pipes are healthy */
    int pfd3[2];
    if (pipe(pfd3) != 0) {
        die("pipe 3");
    }
    pid_t c3 = fork();
    if (c3 < 0) {
        die("fork child 3");
    }
    if (c3 == 0) {
        close(pfd3[0]);
        uint64_t sum = 0;
        for (uint64_t i = 1; i <= 100; i++) {
            sum += i;
        }
        char msg[32];
        int mlen = snprintf(msg, sizeof(msg), "POST_FRR_OK:%llu", (unsigned long long)sum);
        if (write(pfd3[1], msg, (size_t)mlen) != mlen) {
            _exit(30);
        }
        close(pfd3[1]);
        _exit(0);
    }
    close(pfd3[1]);
    char c3buf[64];
    ssize_t c3n = read(pfd3[0], c3buf, sizeof(c3buf) - 1);
    if (c3n <= 0) {
        die("read child 3 pipe");
    }
    c3buf[c3n] = '\0';
    close(pfd3[0]);
    int st3 = 0;
    if (waitpid(c3, &st3, 0) != c3) {
        die("waitpid child 3");
    }
    if (!WIFEXITED(st3) || WEXITSTATUS(st3) != 0 || strcmp(c3buf, "POST_FRR_OK:5050") != 0) {
        fprintf(stderr, "FAIL: post-recovery child mismatch: st=0x%x buf=%s\n", st3, c3buf);
        return 1;
    }
    printf("[phase14 @ core 0] PASS: post-recovery child compute + pipe verified (%s)\n", c3buf);

    printf("PHASE_A_GATE15_PASS\n");
    return 0;
}
