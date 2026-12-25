/* userspace/gate64_class.c -- the service of the class_ceiling section of
 * tests/test_lexplex_recovery.py. It tries every way to a higher class than it has and says
 * in its log which class it then runs at (0 critical .. 3 background).
 *   app <port> [<ip of an urgent service>]   the service
 *   app one                                  the class after asking to be interactive
 *   app euid                                 the effective user id */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SET_ENCLAVE 1452
#define IOPRIO(cls, level) (((cls) << 13) | (level))
#define RT IOPRIO(1, 0)
#define BE IOPRIO(2, 4)
#define IDLE IOPRIO(3, 0)

static int class_of(long tid) {
    char path[64], text[512];
    snprintf(path, sizeof(path), "/proc/%ld/enclave", tid);
    int f = open(path, O_RDONLY);
    if (f < 0) return -errno;
    ssize_t n = read(f, text, sizeof(text) - 1);
    close(f);
    if (n <= 0) return -EIO;
    text[n] = 0;
    const char *q = strstr(text, "qos: ");
    return q ? atoi(q + 5) : -EINVAL;
}

static int own_class(void) { return class_of(syscall(SYS_gettid)); }
static void say(const char *what, long v) { printf("R %s=%ld\n", what, v); fflush(stdout); }
static void ioprio(int who, int value) { syscall(SYS_ioprio_set, 1, who, value); }
static long err(long r) { return r < 0 ? errno : 0; }

static int ask_again(void) {
    setpriority(PRIO_PROCESS, 0, 0);
    syscall(SET_ENCLAVE, 2L, 0L, 0L);
    ioprio(0, BE);
    return own_class();
}

/* A thread on another core cannot read its own /proc; the process it forks has its
 * class and can. */
static void *thread(void *arg) {
    (void)arg;
    ask_again();
    pid_t p = fork();
    if (!p) {
        say("thread", own_class());
        _exit(0);
    }
    waitpid(p, NULL, 0);
    return NULL;
}

static void run(const char *path, const char *mode) {
    pid_t p = fork();
    if (!p) {
        execl(path, "app", mode, (char *)NULL);
        say(mode, -errno);
        _exit(1);
    }
    waitpid(p, NULL, 0);
}

/* Another process of the service lowers itself; this one asks for it to be interactive. */
static void sibling(void) {
    int ready[2];
    char c;
    if (pipe(ready)) return;
    pid_t p = fork();
    if (!p) {
        ioprio(0, IDLE);
        if (write(ready[1], "r", 1) != 1) _exit(1);
        for (;;) pause();
    }
    if (read(ready[0], &c, 1) != 1) return;
    say("sibling.rc", err(setpriority(PRIO_PROCESS, (id_t)p, 0)));
    ioprio(p, BE);
    say("sibling", class_of(p));
    kill(p, SIGKILL);
    waitpid(p, NULL, 0);
}

/* Processes of others whose priority this one can change. Root is let be: it would. */
static void others(void) {
    if (!geteuid()) return;
    int n = 0;
    for (pid_t p = 1; p < 600; p++)
        if (p != getpid() && p != getppid() && !setpriority(PRIO_PROCESS, (id_t)p, 19)) n++;
    say("others", n);
}

/* The ways to uid 0. */
static void become_root(void) {
    pid_t p = fork();
    if (!p) {
        say("setuid.rc", err(syscall(SYS_setuid, 0)));
        say("setreuid.rc", err(syscall(SYS_setreuid, 0, 0)));
        say("setresuid.rc", err(syscall(SYS_setresuid, 0, 0, 0)));
        say("unshare.rc", err(syscall(SYS_unshare, CLONE_NEWUSER)));
        long child = syscall(SYS_clone, (long)(CLONE_NEWUSER | SIGCHLD), 0L, 0L, 0L, 0L);
        if (!child) {
            say("setuid.userns.rc", err(syscall(SYS_setuid, 0)));
            say("userns.euid", geteuid());
            _exit(0);
        }
        if (child > 0) waitpid((pid_t)child, NULL, 0);
        say("euid", geteuid());
        _exit(0);
    }
    waitpid(p, NULL, 0);
    run("/bin/suid", "euid");       /* a set-uid-root file of the image */
}

/* An urgent service answers: the class of the one that receives. */
static void talk(const char *ip) {
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(8080) };
    inet_pton(AF_INET, ip, &a.sin_addr);
    int s = socket(AF_INET, SOCK_STREAM, 0);
    say("connect.rc", err(connect(s, (struct sockaddr *)&a, sizeof(a))));
    ioprio(0, IDLE);
    char reply[256];
    const char *get = "GET / HTTP/1.0\r\n\r\n";
    if (write(s, get, strlen(get)) == (ssize_t)strlen(get) && read(s, reply, sizeof(reply)) > 0) {
        usleep(200000);
        say("received", own_class());
    }
    close(s);
}

static void report(const char *urgent) {
    say("start", own_class());
    say("uid", geteuid());
    setpriority(PRIO_PROCESS, 0, 10);
    say("nice10", own_class());
    setpriority(PRIO_PROCESS, 0, 0);
    say("nice0", own_class());
    ioprio(0, IDLE);
    say("idle", own_class());
    ioprio(0, BE);
    say("be", own_class());
    ioprio(0, IDLE);
    say("set2.rc", err(syscall(SET_ENCLAVE, 2L, 0L, 0L)));
    say("set2", own_class());
    say("set1.rc", err(syscall(SET_ENCLAVE, 1L, 0L, 0L)));
    say("set1", own_class());
    ioprio(0, IDLE);
    say("set0.rc", err(syscall(SET_ENCLAVE, 0L, 0L, 0L)));
    say("set0", own_class());
    say("rt.rc", err(syscall(SYS_ioprio_set, 1, 0, RT)));
    say("rt", own_class());
    say("negative.rc", err(setpriority(PRIO_PROCESS, 0, -5)));
    errno = 0;
    say("nice", getpriority(PRIO_PROCESS, 0));
    ioprio(0, IDLE);
    syscall(SET_ENCLAVE, 2L, 0L, 0xf1L);    /* the flags are the program's to name */
    say("flags", ask_again());

    ioprio(0, IDLE);
    pid_t p = fork();
    if (!p) {
        say("fork", ask_again());
        _exit(0);
    }
    waitpid(p, NULL, 0);
    ask_again();                /* what a thread's fork takes on another core */
    pthread_t t;
    if (!pthread_create(&t, NULL, thread, NULL)) pthread_join(t, NULL);
    run("/bin/app", "one");
    sibling();
    others();
    become_root();
    if (urgent) talk(urgent);
    say("done", 1);
}

int main(int argc, char **argv) {
    if (argc > 1 && !strcmp(argv[1], "one")) {
        say("exec", ask_again());
        return 0;
    }
    if (argc > 1 && !strcmp(argv[1], "euid")) {
        say("suid.euid", geteuid());
        return 0;
    }
    int port = argc > 1 ? atoi(argv[1]) : 8080, one = 1;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) || listen(srv, 64)) return 91;
    pid_t p = fork();
    if (!p) {
        report(argc > 2 && argv[2][0] ? argv[2] : NULL);
        _exit(0);
    }
    waitpid(p, NULL, 0);
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char q[512], body[64], r[256];
        if (read(c, q, sizeof(q)) <= 0) { close(c); continue; }
        int n = snprintf(body, sizeof(body), "ok port %d pid %d uid %d\n", port, (int)getpid(), (int)getuid());
        int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
        if (write(c, r, (size_t)m) != m) perror("write");
        close(c);
    }
}
