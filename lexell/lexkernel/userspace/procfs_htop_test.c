/* userspace/procfs_htop_test.c -- Gate 38: Live /proc + native Lexell htop --once + busybox ps/free/uptime */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const TEST_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "TERM=xterm-256color",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    NULL
};

static int read_proc_text(const char *path, char *out, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "[procfs_htop_test] open(%s) failed errno=%d\n", path, errno);
        return -1;
    }
    size_t tot = 0;
    while (tot + 1 < cap) {
        ssize_t n = read(fd, out + tot, cap - 1 - tot);
        if (n < 0) {
            if (errno == EINTR) continue;
            close(fd);
            return -1;
        }
        if (n == 0) break;
        tot += (size_t)n;
    }
    out[tot] = '\0';
    close(fd);
    return (int)tot;
}

static int run_cmd(const char *tag, char *const argv[], char *out, size_t cap) {
    int pfd[2];
    if (pipe(pfd) != 0) {
        fprintf(stderr, "[procfs_htop_test] pipe failed for %s: errno=%d\n", tag, errno);
        return -1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[procfs_htop_test] fork failed for %s: errno=%d\n", tag, errno);
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        if (dup2(pfd[1], STDOUT_FILENO) < 0) _exit(126);
        if (dup2(pfd[1], STDERR_FILENO) < 0) _exit(126);
        close(pfd[1]);
        execve(argv[0], argv, TEST_ENVP);
        fprintf(stderr, "[procfs_htop_test] execve(%s) failed errno=%d\n", argv[0], errno);
        _exit(127);
    }
    close(pfd[1]);
    size_t total = 0;
    char drain[256];
    for (;;) {
        ssize_t n;
        if (total + 1 < cap) {
            n = read(pfd[0], out + total, cap - 1 - total);
        } else {
            n = read(pfd[0], drain, sizeof(drain));
        }
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        if (total + 1 < cap) total += (size_t)n;
    }
    out[total] = '\0';
    close(pfd[0]);

    int status = 0;
    if (waitpid(pid, &status, 0) != pid) {
        fprintf(stderr, "[procfs_htop_test] waitpid failed for %s\n", tag);
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[procfs_htop_test] %s failed status=0x%x out:\n%s\n", tag, status, out);
        return -1;
    }
    return (int)total;
}

int main(void) {
    char buf[16384];
    pid_t self_pid = getpid();

    char self_link[32];
    ssize_t rl = readlink("/proc/self", self_link, sizeof(self_link) - 1);
    if (rl <= 0) {
        fprintf(stderr, "[procfs_htop_test] readlink(/proc/self) failed errno=%d\n", errno);
        return 1;
    }
    self_link[rl] = '\0';
    if (atoi(self_link) != (int)self_pid) {
        fprintf(stderr, "[procfs_htop_test] /proc/self=%s != getpid()=%d\n", self_link, (int)self_pid);
        return 1;
    }

    const char *proc_files[] = {
        "/proc/stat", "/proc/meminfo", "/proc/loadavg",
        "/proc/uptime", "/proc/lexkernel", "/proc/self/status"
    };
    for (size_t i = 0; i < sizeof(proc_files) / sizeof(proc_files[0]); i++) {
        if (read_proc_text(proc_files[i], buf, sizeof(buf)) <= 0) {
            fprintf(stderr, "[procfs_htop_test] failed reading %s\n", proc_files[i]);
            return 2;
        }
        printf("=== %s ===\n%s", proc_files[i], buf);
    }
    fflush(stdout);

    char *const ps_argv[] = { "/bin/busybox", "ps", NULL };
    int plen = run_cmd("busybox ps", ps_argv, buf, sizeof(buf));
    if (plen <= 0) return 5;
    printf("=== /bin/busybox ps ===\n%s", buf);
    if (!strstr(buf, "PID") || !strstr(buf, "USER") || !strstr(buf, "COMMAND") ||
        !strstr(buf, "/bin/busybox")) {
        fprintf(stderr, "[procfs_htop_test] busybox ps output invalid!\n");
        return 5;
    }

    char *const free_argv[] = { "/bin/busybox", "free", NULL };
    int flen = run_cmd("busybox free", free_argv, buf, sizeof(buf));
    if (flen <= 0) return 6;
    printf("=== /bin/busybox free ===\n%s", buf);
    if (!strstr(buf, "total") || !strstr(buf, "Mem:") || !strstr(buf, "Swap:")) {
        fprintf(stderr, "[procfs_htop_test] busybox free output invalid!\n");
        return 6;
    }

    char *const up_argv[] = { "/bin/busybox", "uptime", NULL };
    int ulen = run_cmd("busybox uptime", up_argv, buf, sizeof(buf));
    if (ulen <= 0) return 7;
    printf("=== /bin/busybox uptime ===\n%s", buf);
    if (!strstr(buf, " up ") || !strstr(buf, "load average:")) {
        fprintf(stderr, "[procfs_htop_test] busybox uptime output invalid!\n");
        return 7;
    }

    char *const htop_argv[] = { "/bin/htop", "--once", NULL };
    int hlen = run_cmd("htop --once", htop_argv, buf, sizeof(buf));
    if (hlen <= 0) return 3;
    printf("=== /bin/htop --once ===\n%s\n", buf);
    fflush(stdout);

    if (!strstr(buf, "0 [") || !strstr(buf, "1 [") || !strstr(buf, "Mem[") ||
        !strstr(buf, "Tasks:") || !strstr(buf, "Load average:") || !strstr(buf, "Uptime:") ||
        !strstr(buf, "PID") || !strstr(buf, "VIRT") || !strstr(buf, "Command") ||
        !strstr(buf, "/bin/htop")) {
        fprintf(stderr, "[procfs_htop_test] htop --once missing expected sections!\n");
        return 4;
    }

    printf("[procfs_htop_test @ core 0] ALL GATE 38 PROCFS + HTOP + BUSYBOX CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}
