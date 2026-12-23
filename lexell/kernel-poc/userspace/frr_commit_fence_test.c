#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_TEST_SOFT_TRAP 1459

static void die(const char *msg) {
    fprintf(stderr, "FAIL: %s (errno=%d)\n", msg, errno);
    exit(1);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("[gate33 @ core 0] starting FRR commit-fence test...\n");

    /* Part A: Pre-commit recoverable bounds trap (inCommitSection == 0) */
    pid_t child = fork();
    if (child < 0) {
        die("fork");
    }
    if (child == 0) {
        volatile uint8_t *mem = mmap(
            NULL, 4 * 4096, PROT_READ | PROT_WRITE,
            MAP_PRIVATE | MAP_ANONYMOUS, -1, 0
        );
        if (mem != MAP_FAILED) {
            mem[0] = 0x42;
        }
        syscall(SYS_LEXELL_TEST_SOFT_TRAP, 1, 9);
        _exit(12);
    }

    int st = 0;
    if (waitpid(child, &st, 0) != child) {
        die("waitpid");
    }
    if (!WIFSIGNALED(st) || WTERMSIG(st) != SIGABRT) {
        fprintf(stderr, "FAIL: expected SIGABRT (%d), got wstatus=0x%x\n", SIGABRT, st);
        return 1;
    }

    int fd = open("/proc/ffdc", O_RDONLY);
    if (fd < 0) {
        die("open /proc/ffdc");
    }
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        die("read /proc/ffdc");
    }
    buf[n] = '\0';
    if (strstr(buf, "seq=0 ") == NULL || strstr(buf, "sys=1459 ") == NULL) {
        fprintf(stderr, "FAIL: /proc/ffdc missing expected seq=0/sys=1459:\n%s\n", buf);
        return 1;
    }
    printf("PRE_COMMIT_RECOVERED_OK\n");

    /* Part B: Mid-commit tainted core fence (inCommitSection == 1) */
    printf("TRIGGERING_MID_COMMIT_TRAP\n");
    fflush(stdout);
    syscall(SYS_LEXELL_TEST_SOFT_TRAP, 3, 0);

    /* Must NEVER reach here; core must be fenced */
    printf("FAIL_TAINTED_CONTINUED\n");
    fflush(stdout);
    return 1;
}
