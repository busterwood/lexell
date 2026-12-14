/* userspace/busybox_launcher.c -- Gates 36 & 37: BusyBox --list / --install -s / shebang / ext4 suite launcher */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static char *const BB_ENVP[] = {
    "PATH=/bin:/usr/bin",
    "HOME=/tmp",
    "LD_LIBRARY_PATH=/lib:/usr/lib",
    NULL
};

static int run_cmd(const char *tag, char *const argv[], char *out, size_t cap) {
    int pfd[2];
    if (pipe(pfd) != 0) {
        fprintf(stderr, "[busybox_launcher] pipe failed for %s: errno=%d\n", tag, errno);
        return -1;
    }
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[busybox_launcher] fork failed for %s: errno=%d\n", tag, errno);
        close(pfd[0]);
        close(pfd[1]);
        return -1;
    }
    if (pid == 0) {
        close(pfd[0]);
        if (dup2(pfd[1], STDOUT_FILENO) < 0) _exit(126);
        if (dup2(pfd[1], STDERR_FILENO) < 0) _exit(126);
        close(pfd[1]);
        execve(argv[0], argv, BB_ENVP);
        fprintf(stderr, "[busybox_launcher] execve(%s) failed errno=%d\n", argv[0], errno);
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
        fprintf(stderr, "[busybox_launcher] waitpid failed for %s\n", tag);
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[busybox_launcher] %s failed status=0x%x out:\n%s\n", tag, status, out);
        return -1;
    }
    return (int)total;
}

static int count_lines(const char *s, size_t len) {
    int n = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[i] == '\n') n++;
    }
    return n;
}

int main(void) {
    struct stat st;
    int mounted = 0;
    for (int i = 0; i < 400; i++) {
        if (stat("/mnt/lost+found", &st) == 0) {
            mounted = 1;
            break;
        }
        usleep(10000);
    }
    if (!mounted) {
        fprintf(stderr, "[busybox_launcher] timeout waiting for /mnt/lost+found\n");
        return 1;
    }

    char buf[8192];
    char *const list_argv[] = { "/bin/busybox", "--list", NULL };
    int list_len = run_cmd("busybox --list", list_argv, buf, sizeof(buf));
    if (list_len < 0) return 2;
    int applets = count_lines(buf, (size_t)list_len);
    if (applets <= 200) {
        fprintf(stderr, "[busybox_launcher] expected > 200 applets, got %d\n", applets);
        return 2;
    }
    printf("[busybox_launcher @ core 0] applets=%d PASS\n", applets);
    fflush(stdout);

    char *const inst_argv[] = { "/bin/busybox", "--install", "-s", "/bin", NULL };
    if (run_cmd("busybox --install -s /bin", inst_argv, buf, sizeof(buf)) < 0) return 3;

    const char *req_applets[] = {
        "/bin/sh", "/bin/ls", "/bin/cat", "/bin/grep", "/bin/sed", "/bin/awk",
        "/bin/tar", "/bin/gzip", "/bin/diff", "/bin/sha256sum", "/bin/bc", "/bin/find"
    };
    for (size_t i = 0; i < sizeof(req_applets) / sizeof(req_applets[0]); i++) {
        if (lstat(req_applets[i], &st) != 0 || !S_ISLNK(st.st_mode)) {
            fprintf(stderr, "[busybox_launcher] %s is not a symlink (mode=0%o errno=%d)\n",
                    req_applets[i], (unsigned)st.st_mode, errno);
            return 4;
        }
        char tgt[128];
        ssize_t tl = readlink(req_applets[i], tgt, sizeof(tgt) - 1);
        if (tl <= 0) {
            fprintf(stderr, "[busybox_launcher] readlink %s failed errno=%d\n", req_applets[i], errno);
            return 4;
        }
        tgt[tl] = '\0';
        if (strcmp(tgt, "/bin/busybox") != 0) {
            fprintf(stderr, "[busybox_launcher] %s -> %s (expected /bin/busybox)\n", req_applets[i], tgt);
            return 4;
        }
    }
    printf("[busybox_launcher @ core 0] --install -s /bin verified PASS\n");
    fflush(stdout);

    char *const sb_argv[] = { "/shebang_test.sh", "42", NULL };
    int sb_len = run_cmd("shebang_test", sb_argv, buf, sizeof(buf));
    if (sb_len < 0 || strstr(buf, "SHEBANG_OK:42") == NULL) {
        fprintf(stderr, "[busybox_launcher] shebang test failed: %s\n", buf);
        return 5;
    }
    printf("[busybox_launcher @ core 0] #!/bin/sh shebang execve PASS\n");
    fflush(stdout);

    char *const sh_argv[] = { "/bin/sh", "/test_busybox.sh", NULL };
    int sh_len = run_cmd("test_busybox.sh", sh_argv, buf, sizeof(buf));
    if (sh_len < 0) return 6;
    printf("%s", buf);
    if (strstr(buf, "BUSYBOX_SUITE_ALL_PASS") == NULL) {
        fprintf(stderr, "[busybox_launcher] missing BUSYBOX_SUITE_ALL_PASS\n");
        return 6;
    }

    printf("[busybox_launcher @ core 0] GATE_BUSYBOX_PASS\n");
    fflush(stdout);
    return 0;
}
