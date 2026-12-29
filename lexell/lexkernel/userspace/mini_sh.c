/* userspace/mini_sh.c
 * Minimal POSIX shell (/bin/mini_sh) compiled with:
 *   musl-gcc -static -O2 userspace/mini_sh.c -o mini_sh
 *
 * Supports:
 *   - Builtins: cd, pwd, mkdir, rm, rmdir, echo (with > and >> redirection), uname
 *   - External command execution via fork() + execve() + waitpid()
 *   - Two-stage Unix pipelines via pipe2() + fork() + dup2() + close() + execve() + waitpid()
 *   - `-c "<cmd1>; <cmd2>; ..."` batch mode, or built-in Gate 8 verification script
 */
#define _GNU_SOURCE

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

#define MAX_TOKENS 16
#define MAX_CMD_LEN 512

struct cmd_spec {
    char *argv[MAX_TOKENS + 1];
    int argc;
    const char *redir_path;
    int redir_append; /* 0 = none/trunc, 1 = append */
    int has_redir;
};

static int is_ws(char c) {
    return c == ' ' || c == '\t' || c == '\r' || c == '\n';
}

static char *trim_ws(char *s) {
    while (*s && is_ws(*s)) s++;
    size_t n = strlen(s);
    while (n > 0 && is_ws(s[n - 1])) {
        s[n - 1] = '\0';
        n--;
    }
    return s;
}

static char *next_token(char **pp) {
    char *p = *pp;
    while (*p && is_ws(*p)) p++;
    if (!*p) {
        *pp = p;
        return NULL;
    }
    char *tok = p;
    char *w = p;
    char q = 0;
    while (*p && (q || !is_ws(*p))) {
        if (q) {
            if (*p == q) {
                q = 0;
                p++;
            } else {
                *w++ = *p++;
            }
        } else if (*p == '"' || *p == '\'') {
            q = *p++;
        } else {
            *w++ = *p++;
        }
    }
    if (*p) p++;
    *w = '\0';
    *pp = p;
    return tok;
}

static int parse_cmd(char *text, struct cmd_spec *out) {
    memset(out, 0, sizeof(*out));
    char *p = text;
    while (*p) {
        char *tok = next_token(&p);
        if (!tok) break;

        if (strcmp(tok, ">") == 0 || strcmp(tok, ">>") == 0) {
            int append = (tok[1] == '>');
            char *target = next_token(&p);
            if (!target) {
                fprintf(stderr, "mini_sh: missing redirection target\n");
                return -1;
            }
            out->redir_path = target;
            out->redir_append = append;
            out->has_redir = 1;
            continue;
        }

        if (out->argc >= MAX_TOKENS) {
            fprintf(stderr, "mini_sh: too many arguments\n");
            return -1;
        }
        out->argv[out->argc++] = tok;
    }
    out->argv[out->argc] = NULL;
    return (out->argc > 0) ? 0 : -1;
}

static int is_builtin(const char *cmd) {
    return strcmp(cmd, "cd") == 0 ||
           strcmp(cmd, "pwd") == 0 ||
           strcmp(cmd, "ls") == 0 ||
           strcmp(cmd, "mkdir") == 0 ||
           strcmp(cmd, "rm") == 0 ||
           strcmp(cmd, "rmdir") == 0 ||
           strcmp(cmd, "echo") == 0 ||
           strcmp(cmd, "uname") == 0 ||
           strcmp(cmd, "help") == 0 ||
           strcmp(cmd, "exit") == 0;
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

static int open_redir_fd(const struct cmd_spec *cmd) {
    int flags = O_WRONLY | O_CREAT | (cmd->redir_append ? O_APPEND : O_TRUNC);
    int fd = open(cmd->redir_path, flags, 0644);
    if (fd < 0) {
        perror("mini_sh: open redirect");
    }
    return fd;
}

static int run_builtin(const struct cmd_spec *cmd, int out_fd) {
    const char *name = cmd->argv[0];

    if (strcmp(name, "cd") == 0) {
        const char *dir = (cmd->argc > 1) ? cmd->argv[1] : "/";
        if (chdir(dir) != 0) {
            perror("cd");
            return 1;
        }
        return 0;
    }

    if (strcmp(name, "pwd") == 0) {
        char cwd[256];
        if (!getcwd(cwd, sizeof(cwd))) {
            perror("pwd");
            return 1;
        }
        size_t len = strlen(cwd);
        cwd[len] = '\n';
        return (write_all(out_fd, cwd, len + 1) < 0) ? 1 : 0;
    }

    if (strcmp(name, "ls") == 0) {
        const char *path = (cmd->argc > 1) ? cmd->argv[1] : ".";
        DIR *dir = opendir(path);
        if (!dir) {
            perror("ls");
            return 1;
        }
        struct dirent *ent;
        while ((ent = readdir(dir)) != NULL) {
            if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
                continue;
            }
            size_t nlen = strlen(ent->d_name);
            if (write_all(out_fd, ent->d_name, nlen) < 0 ||
                write_all(out_fd, "\n", 1) < 0) {
                closedir(dir);
                return 1;
            }
        }
        closedir(dir);
        return 0;
    }

    if (strcmp(name, "help") == 0) {
        const char *msg =
            "Builtins: cd pwd ls mkdir rm rmdir echo uname help exit\n"
            "Supports: /bin commands, pipelines (a | b), redirects (> and >>)\n";
        return (write_all(out_fd, msg, strlen(msg)) < 0) ? 1 : 0;
    }

    if (strcmp(name, "exit") == 0) {
        return 0;
    }

    if (strcmp(name, "mkdir") == 0) {
        if (cmd->argc < 2) {
            fprintf(stderr, "mkdir: missing operand\n");
            return 1;
        }
        if (mkdir(cmd->argv[1], 0755) != 0) {
            perror("mkdir");
            return 1;
        }
        return 0;
    }

    if (strcmp(name, "rm") == 0) {
        if (cmd->argc < 2) {
            fprintf(stderr, "rm: missing operand\n");
            return 1;
        }
        if (unlink(cmd->argv[1]) != 0) {
            perror("rm");
            return 1;
        }
        return 0;
    }

    if (strcmp(name, "rmdir") == 0) {
        if (cmd->argc < 2) {
            fprintf(stderr, "rmdir: missing operand\n");
            return 1;
        }
        if (rmdir(cmd->argv[1]) != 0) {
            perror("rmdir");
            return 1;
        }
        return 0;
    }

    if (strcmp(name, "uname") == 0) {
        struct utsname u;
        if (uname(&u) != 0) {
            perror("uname");
            return 1;
        }
        char line[320];
        int n = snprintf(line, sizeof(line), "%s %s %s %s\n",
                         u.sysname, u.nodename, u.release, u.machine);
        if (n < 0) return 1;
        return (write_all(out_fd, line, (size_t)n) < 0) ? 1 : 0;
    }

    if (strcmp(name, "echo") == 0) {
        char line[MAX_CMD_LEN];
        size_t pos = 0;
        for (int i = 1; i < cmd->argc; i++) {
            if (i > 1 && pos + 1 < sizeof(line)) {
                line[pos++] = ' ';
            }
            size_t tlen = strlen(cmd->argv[i]);
            if (pos + tlen >= sizeof(line) - 1) {
                tlen = sizeof(line) - 1 - pos;
            }
            memcpy(line + pos, cmd->argv[i], tlen);
            pos += tlen;
        }
        line[pos++] = '\n';
        return (write_all(out_fd, line, pos) < 0) ? 1 : 0;
    }

    return 1;
}

static int read_capture_pipe(int fd, char *cap, size_t cap_sz) {
    size_t total = 0;
    char tmp[512];
    for (;;) {
        ssize_t n = read(fd, tmp, sizeof(tmp));
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (n == 0) break;
        write_all(STDOUT_FILENO, tmp, (size_t)n);
        if (cap && total + 1 < cap_sz) {
            size_t take = (size_t)n;
            if (total + take >= cap_sz) take = cap_sz - 1 - total;
            memcpy(cap + total, tmp, take);
            total += take;
        }
    }
    if (cap && cap_sz > 0) {
        cap[total] = '\0';
    }
    return 0;
}

static void exec_cmd_in_child(struct cmd_spec *cmd) {
    char *const envp[] = { NULL };
    if (cmd->has_redir) {
        int rfd = open_redir_fd(cmd);
        if (rfd < 0) _exit(1);
        dup2(rfd, STDOUT_FILENO);
        close(rfd);
    }
    if (is_builtin(cmd->argv[0])) {
        _exit(run_builtin(cmd, STDOUT_FILENO));
    }
    (void)envp;
    execve(cmd->argv[0], cmd->argv, environ);
    if (!strchr(cmd->argv[0], '/')) {
        static const char *dirs[] = {"/mnt/usr/bin", "/mnt/bin", "/usr/bin", "/bin"};
        char bin_path[256];
        for (size_t di = 0; di < sizeof(dirs) / sizeof(dirs[0]); di++) {
            snprintf(bin_path, sizeof(bin_path), "%s/%s", dirs[di], cmd->argv[0]);
            execve(bin_path, cmd->argv, environ);
        }
    }
    perror("mini_sh: execve");
    _exit(127);
}

static int run_single(struct cmd_spec *cmd, char *cap, size_t cap_sz) {
    if (strcmp(cmd->argv[0], "exit") == 0 && !cap) {
        int code = (cmd->argc > 1) ? atoi(cmd->argv[1]) : 0;
        fflush(stdout);
        exit(code);
    }
    if (is_builtin(cmd->argv[0]) && !cap) {
        int out_fd = STDOUT_FILENO;
        if (cmd->has_redir) {
            out_fd = open_redir_fd(cmd);
            if (out_fd < 0) return 1;
        }
        int rc = run_builtin(cmd, out_fd);
        if (cmd->has_redir) close(out_fd);
        return rc;
    }

    int cap_pfd[2] = { -1, -1 };
    if (cap) {
        if (pipe2(cap_pfd, 0) != 0) {
            perror("mini_sh: pipe2");
            return 1;
        }
    }

    fflush(stdout);
    pid_t pid = fork();
    if (pid < 0) {
        perror("mini_sh: fork");
        if (cap) {
            close(cap_pfd[0]);
            close(cap_pfd[1]);
        }
        return 1;
    }
    if (pid == 0) {
        if (cap) {
            close(cap_pfd[0]);
            dup2(cap_pfd[1], STDOUT_FILENO);
            close(cap_pfd[1]);
        }
        exec_cmd_in_child(cmd);
    }

    if (cap) {
        close(cap_pfd[1]);
        read_capture_pipe(cap_pfd[0], cap, cap_sz);
        close(cap_pfd[0]);
    }

    int st = 0;
    if (waitpid(pid, &st, 0) != pid) {
        perror("mini_sh: waitpid");
        return 1;
    }
    return WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
}

static int run_pipeline(struct cmd_spec *left, struct cmd_spec *right, char *cap, size_t cap_sz) {
    int pfd[2];
    if (pipe2(pfd, 0) != 0) {
        perror("mini_sh: pipe2");
        return 1;
    }

    int cap_pfd[2] = { -1, -1 };
    if (cap) {
        if (pipe2(cap_pfd, 0) != 0) {
            perror("mini_sh: pipe2 capture");
            close(pfd[0]);
            close(pfd[1]);
            return 1;
        }
    }

    fflush(stdout);
    pid_t pid1 = fork();
    if (pid1 < 0) {
        perror("mini_sh: fork left");
        close(pfd[0]);
        close(pfd[1]);
        if (cap) {
            close(cap_pfd[0]);
            close(cap_pfd[1]);
        }
        return 1;
    }
    if (pid1 == 0) {
        if (cap) {
            close(cap_pfd[0]);
            close(cap_pfd[1]);
        }
        close(pfd[0]);
        dup2(pfd[1], STDOUT_FILENO);
        close(pfd[1]);
        exec_cmd_in_child(left);
    }

    pid_t pid2 = fork();
    if (pid2 < 0) {
        perror("mini_sh: fork right");
        close(pfd[0]);
        close(pfd[1]);
        if (cap) {
            close(cap_pfd[0]);
            close(cap_pfd[1]);
        }
        waitpid(pid1, NULL, 0);
        return 1;
    }
    if (pid2 == 0) {
        close(pfd[1]);
        dup2(pfd[0], STDIN_FILENO);
        close(pfd[0]);
        if (cap) {
            close(cap_pfd[0]);
            dup2(cap_pfd[1], STDOUT_FILENO);
            close(cap_pfd[1]);
        }
        exec_cmd_in_child(right);
    }

    close(pfd[0]);
    close(pfd[1]);
    if (cap) {
        close(cap_pfd[1]);
        read_capture_pipe(cap_pfd[0], cap, cap_sz);
        close(cap_pfd[0]);
    }

    int st1 = 0, st2 = 0;
    if (waitpid(pid1, &st1, 0) != pid1 || waitpid(pid2, &st2, 0) != pid2) {
        perror("mini_sh: waitpid");
        return 1;
    }
    int rc1 = WIFEXITED(st1) ? WEXITSTATUS(st1) : 128 + WTERMSIG(st1);
    int rc2 = WIFEXITED(st2) ? WEXITSTATUS(st2) : 128 + WTERMSIG(st2);
    return (rc1 != 0) ? rc1 : rc2;
}

static int eval_line(const char *line, char *cap, size_t cap_sz) {
    char buf[MAX_CMD_LEN];
    size_t len = strlen(line);
    if (len >= sizeof(buf)) {
        fprintf(stderr, "mini_sh: line too long\n");
        return 1;
    }
    memcpy(buf, line, len + 1);

    char *trimmed = trim_ws(buf);
    if (*trimmed == '\0' || *trimmed == '#') {
        return 0;
    }

    char *bar = strchr(trimmed, '|');
    if (bar) {
        *bar = '\0';
        char *left_str = trim_ws(trimmed);
        char *right_str = trim_ws(bar + 1);
        struct cmd_spec left, right;
        if (parse_cmd(left_str, &left) != 0 || parse_cmd(right_str, &right) != 0) {
            return 1;
        }
        return run_pipeline(&left, &right, cap, cap_sz);
    }

    struct cmd_spec cmd;
    if (parse_cmd(trimmed, &cmd) != 0) {
        return 1;
    }
    return run_single(&cmd, cap, cap_sz);
}

static int run_c_script(const char *script) {
    char buf[2048];
    size_t len = strlen(script);
    if (len >= sizeof(buf)) {
        fprintf(stderr, "mini_sh: script too long\n");
        return 1;
    }
    memcpy(buf, script, len + 1);

    int rc = 0;
    char *p = buf;
    while (p && *p) {
        char *sep = strpbrk(p, ";\n");
        if (sep) *sep = '\0';
        char *cmd = trim_ws(p);
        if (*cmd) {
            rc = eval_line(cmd, NULL, 0);
            if (rc != 0) return rc;
        }
        p = sep ? (sep + 1) : NULL;
    }
    return rc;
}

static int fail(const char *msg) {
    fprintf(stderr, "[mini_sh @ core 0] FAIL: %s (errno=%d)\n", msg, errno);
    fflush(stderr);
    return 1;
}

static int run_gate8_verification(void) {
    char cap[1024];

    printf("[mini_sh @ core 0] starting Gate 8 shell + pipeline + native Lexell verification\n");
    fflush(stdout);

    /* 1. uname */
    if (eval_line("uname", NULL, 0) != 0) {
        return fail("uname failed");
    }

    /* 2. /bin/cat /etc/motd */
    if (eval_line("/bin/cat /etc/motd", cap, sizeof(cap)) != 0) {
        return fail("/bin/cat /etc/motd failed");
    }
    if (!strstr(cap, "Welcome to LexellKernel 0.1.0")) {
        return fail("/etc/motd missing expected banner");
    }

    /* 3. /bin/ls /bin */
    if (eval_line("/bin/ls /bin", cap, sizeof(cap)) != 0) {
        return fail("/bin/ls /bin failed");
    }
    if (!strstr(cap, "cat\n") || !strstr(cap, "hello_lexell\n") ||
        !strstr(cap, "ls\n") || !strstr(cap, "wc\n")) {
        return fail("/bin/ls /bin missing expected binaries");
    }

    /* 4. mkdir /tmp/demo, cd /tmp/demo, pwd (assert /tmp/demo) */
    if (eval_line("mkdir /tmp/demo", NULL, 0) != 0) {
        return fail("mkdir /tmp/demo failed");
    }
    if (eval_line("cd /tmp/demo", NULL, 0) != 0) {
        return fail("cd /tmp/demo failed");
    }
    if (eval_line("pwd", cap, sizeof(cap)) != 0) {
        return fail("pwd failed");
    }
    if (strcmp(trim_ws(cap), "/tmp/demo") != 0) {
        return fail("pwd did not return /tmp/demo");
    }

    /* 5. echo redirection > and >> */
    if (eval_line("echo line one > /tmp/demo/data.txt", NULL, 0) != 0 ||
        eval_line("echo line two >> /tmp/demo/data.txt", NULL, 0) != 0 ||
        eval_line("echo line three >> /tmp/demo/data.txt", NULL, 0) != 0) {
        return fail("echo redirection to /tmp/demo/data.txt failed");
    }

    /* 6. /bin/cat /tmp/demo/data.txt | /bin/wc -l (verifies stdout == "3") */
    if (eval_line("/bin/cat /tmp/demo/data.txt | /bin/wc -l", cap, sizeof(cap)) != 0) {
        return fail("pipeline cat | wc -l failed");
    }
    if (strcmp(trim_ws(cap), "3") != 0) {
        fprintf(stderr, "[mini_sh @ core 0] expected '3', got '%s'\n", trim_ws(cap));
        return fail("pipeline cat /tmp/demo/data.txt | wc -l mismatch");
    }

    /* 7. /bin/ls /bin | /bin/wc -l (verifies 4 binaries) */
    if (eval_line("/bin/ls /bin | /bin/wc -l", cap, sizeof(cap)) != 0) {
        return fail("pipeline ls /bin | wc -l failed");
    }
    if (strcmp(trim_ws(cap), "4") != 0) {
        fprintf(stderr, "[mini_sh @ core 0] expected '4', got '%s'\n", trim_ws(cap));
        return fail("pipeline ls /bin | wc -l mismatch");
    }

    /* 8. /bin/hello_lexell (real native Lexell ELF64 running in Ring 3) */
    if (eval_line("/bin/hello_lexell", NULL, 0) != 0) {
        return fail("/bin/hello_lexell failed");
    }

    /* 9. Clean cleanup so live_pages returns to baseline */
    if (eval_line("cd /", NULL, 0) != 0 ||
        eval_line("rm /tmp/demo/data.txt", NULL, 0) != 0 ||
        eval_line("rmdir /tmp/demo", NULL, 0) != 0) {
        return fail("cleanup failed");
    }

    /* 10. Final Gate 8 banner */
    printf("[mini_sh @ core 0] ALL GATE 8 SHELL + PIPELINE + NATIVE LEXELL CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}

static int run_interactive_repl(void) {
    char line[MAX_CMD_LEN];
    printf("LexellKernel interactive shell (type 'help' for commands, 'exit' to quit)\n");
    fflush(stdout);
    for (;;) {
        if (write_all(STDOUT_FILENO, "lexell# ", 8) < 0) {
            break;
        }
        if (!fgets(line, sizeof(line), stdin)) {
            printf("\n");
            break;
        }
        char *trimmed = trim_ws(line);
        if (*trimmed == '\0' || *trimmed == '#') {
            continue;
        }
        run_c_script(trimmed);
    }
    return 0;
}

int main(int argc, char **argv) {
    if (argc >= 3 && strcmp(argv[1], "-c") == 0) {
        return run_c_script(argv[2]);
    }
    if (isatty(STDIN_FILENO)) {
        return run_interactive_repl();
    }
    return run_gate8_verification();
}
