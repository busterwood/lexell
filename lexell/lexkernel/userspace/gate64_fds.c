/* userspace/gate64_fds.c -- the service of the descriptors section of
 * tests/test_lexplex_recovery.py. It says in its log what it was started with.
 *   app <port>          a server: says it, then GET /exit ends it with status 3
 *   app <port> talk     a service whose log has a numbered line every 100 ms
 *   app peek <file>...  what `lexctl exec` sees of these files of the node
 *   app one             what a `lexctl exec` program was started with
 *   app die             ends by a signal */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define MAX_FD 65536

static void say(const char *what, long v) { printf("R %s=%ld\n", what, v); fflush(stdout); }

static void count(const char *open_name, const char *max_name) {
    int n = 0, max = -1;
    for (int fd = 0; fd < MAX_FD; fd++)
        if (fcntl(fd, F_GETFD) >= 0) { n++; max = fd; }
    say(open_name, n);
    say(max_name, max);
}

static void tried(const char *what, const char *path, int flags) {
    int fd = open(path, flags);
    say(what, fd < 0 ? errno : 0);
    if (fd >= 0) close(fd);
}

/* The operator types on the console, and the node's image store holds every team's images. */
static void node_things(void) {
    tried("tty_r", "/dev/tty", O_RDONLY);
    tried("tty_w", "/dev/tty", O_WRONLY);
    tried("con_r", "/dev/console", O_RDONLY);
    tried("con_w", "/dev/console", O_WRONLY);
    tried("ls_chunks", "/mnt/var/lexcas/chunks", O_RDONLY | O_DIRECTORY);
    tried("ls_manifests", "/mnt/var/lexcas/manifests", O_RDONLY | O_DIRECTORY);
    tried("ls_files", "/mnt/var/lexcas/files", O_RDONLY | O_DIRECTORY);
    tried("ls_bin", "/mnt/var/lexcas/bin", O_RDONLY | O_DIRECTORY);
    tried("ls_r", "/mnt/var/lexcas/r", O_RDONLY | O_DIRECTORY);
}

static void report(void) {
    char c;
    count("fds", "fdmax");
    /* /dev/null is at its end at once; the console has nothing to read yet. */
    fcntl(0, F_SETFL, fcntl(0, F_GETFL) | O_NONBLOCK);
    say("null0", read(0, &c, 1) == 0);
    /* The daemon's database, for a program that sees the daemon's root. */
    int db = open("/mnt/lexplex.db/data.lxdb", O_RDONLY);
    say("db", db < 0 ? errno : 0);
    if (db >= 0) close(db);
    node_things();
}

/* close_range in a child, with descriptors past the small table; the parent keeps its own. */
static void high(void) {
    if (dup2(1, 100) != 100 || dup2(1, 5000) != 5000) { say("high", errno); return; }
    pid_t p = fork();
    if (!p) {
        if (syscall(SYS_close_range, 3, ~0U, 0)) say("close_range", errno);
        count("closed", "closedmax");
        _exit(0);
    }
    waitpid(p, NULL, 0);
    say("kept", fcntl(100, F_GETFD) >= 0 && fcntl(5000, F_GETFD) >= 0);
    close(100);
    close(5000);
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "die")) raise(SIGKILL);
    if (argc > 1 && !strcmp(argv[1], "peek")) {
        for (int i = 2; i < argc; i++) {
            char name[16];
            snprintf(name, sizeof(name), "peek%d", i - 2);
            tried(name, argv[i], O_RDONLY);
        }
        say("done", 1);
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "one")) {
        report();
        return 0;
    }
    if (argc > 2 && !strcmp(argv[2], "talk")) {
        for (long i = 0;; i++) { say("line", i); usleep(100000); }
    }
    report();               /* before the sockets */
    high();
    say("done", 1);
    int port = argc > 1 ? atoi(argv[1]) : 8080, one = 1;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) || listen(srv, 16)) return 91;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char q[512], body[64], r[256];
        ssize_t got = read(c, q, sizeof(q) - 1);
        if (got <= 0) { close(c); continue; }
        q[got] = 0;
        if (!strncmp(q, "GET /exit", 9)) return 3;
        int n = snprintf(body, sizeof(body), "ok port %d pid %d\n", port, (int)getpid());
        int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
        if (write(c, r, (size_t)m) != m) perror("write");
        close(c);
    }
}
