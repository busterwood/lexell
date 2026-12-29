/* userspace/gate63_agent.c -- started by gate47_init on each node of Gate 63. Port 7000
 * echoes: what a service of another node reaches by this node's address. A line on port
 * 7001 is the test's: "kill" kills the process that seals traffic between nodes. */
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int listener(int port) {
    int one = 1, fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    if (bind(fd, (void *)&a, sizeof a) || listen(fd, 64)) exit(2);
    return fd;
}

static void *echo(void *arg) {
    int c = (int)(long)arg;
    char b[4096];
    ssize_t len;
    while ((len = recv(c, b, sizeof b, 0)) > 0) {
        ssize_t done = 0;
        while (done < len) {
            ssize_t w = send(c, b + done, (size_t)(len - done), MSG_NOSIGNAL);
            if (w <= 0) break;
            done += w;
        }
    }
    close(c);
    return NULL;
}

static ssize_t slurp(const char *path, char *b, size_t n) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;
    ssize_t got = read(fd, b, n - 1);
    close(fd);
    b[got > 0 ? got : 0] = 0;
    return got > 0 ? got : 0;
}

/* The parent of a process (not of a thread) that runs /bin/lexplex, or 0. */
static int lexplex_parent(int pid) {
    char path[64], b[1024];
    snprintf(path, sizeof path, "/proc/%d/cmdline", pid);
    if (!slurp(path, b, sizeof b) || strcmp(b, "/bin/lexplex")) return 0;
    snprintf(path, sizeof path, "/proc/%d/status", pid);
    if (!slurp(path, b, sizeof b)) return 0;
    const char *t = strstr(b, "Tgid:\t"), *pp = strstr(b, "PPid:\t");
    if (!t || !pp || atoi(t + 6) != pid) return 0;
    return atoi(pp + 6);
}

/* The sealing process is the lexplex that lexplex started (this kernel's cmdline has no
 * arguments), or 0. */
static int mesh_pid(void) {
    for (int pid = 2; pid < 4000; pid++) {
        int parent = lexplex_parent(pid);
        if (parent > 1 && lexplex_parent(parent) > 0) return pid;
    }
    return 0;
}

static void *commands(void *arg) {
    int srv = (int)(long)arg;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        char q[64] = {0}, r[64];
        if (recv(c, q, sizeof q - 1, 0) > 0) {
            int pid = mesh_pid(), n;
            if (!strncmp(q, "kill", 4) && pid) kill(pid, SIGKILL);
            n = snprintf(r, sizeof r, "%d\n", pid);
            send(c, r, (size_t)n, MSG_NOSIGNAL);
        }
        close(c);
    }
    return NULL;
}

int main(void) {
    int echoes = listener(7000), ctl = listener(7001);
    pthread_t t;
    pthread_create(&t, NULL, commands, (void *)(long)ctl);
    for (;;) {
        int c = accept(echoes, NULL, NULL);
        if (c < 0) continue;
        if (pthread_create(&t, NULL, echo, (void *)(long)c)) close(c);
        else pthread_detach(t);
    }
}
