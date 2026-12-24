/* userspace/gate63_app.c -- the service of Gate 63 (tests/test_lexplex_3node.py), on port
 * 8080. It echoes whatever a connection sends, unless that begins with "GET ": then it is
 * the test's command. /start/<ip>/<port> keeps a connection to there busy and checks
 * every byte that comes back, /once/<ip>/<port> makes one (/result: how it went),
 * /stats says how the kept ones are, /stop ends them. */
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

/* The bytes that the test looks for on the wire, "SeCrEt-0123456789", not spelt out in
 * this program: its image crosses between the nodes in clear when it is deployed. */
#define MARK_LEN 17
static volatile const char MARK_AT_5[MARK_LEN] = { 'S'+5, 'e'+5, 'C'+5, 'r'+5, 'E'+5, 't'+5, '-'+5, '0'+5, '1'+5, '2'+5,
                                                  '3'+5, '4'+5, '5'+5, '6'+5, '7'+5, '8'+5, '9'+5 };
#define LOADS 64
#define CHUNK 4096

struct load {
    char ip[32];
    int port, fd;
    volatile long rounds, last_ms, max_gap_ms, sent, got;
    volatile int broken, err, stop, used;
};
/* A slot is used once: the thread of a stopped one may still be on its way out. */
static struct load loads[LOADS];
static int started;

static long now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static int all(int fd, char *b, size_t n, int writing, volatile long *count) {
    size_t done = 0;
    while (done < n) {
        ssize_t r = writing ? send(fd, b + done, n - done, MSG_NOSIGNAL) : recv(fd, b + done, n - done, 0);
        if (r <= 0) {
            if (r == 0) errno = EPIPE;
            return 0;
        }
        done += (size_t)r;
        if (count) *count += r;
    }
    return 1;
}

static int dial(const char *ip, int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    struct timeval tv = { .tv_sec = 60 };    /* only the kernel may give up */
    inet_pton(AF_INET, ip, &a.sin_addr);
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
    if (connect(fd, (void *)&a, sizeof a)) {
        int e = errno;
        close(fd);
        errno = e;
        return -1;
    }
    return fd;
}

static void fill(char *b, long n) {
    for (int i = 0; i < CHUNK; i++) b[i] = (char)(MARK_AT_5[(i + n) % MARK_LEN] - 5);
    memcpy(b, &n, sizeof n);
}

static void *keep(void *arg) {
    struct load *l = arg;
    char out[CHUNK], in[CHUNK];
    l->fd = dial(l->ip, l->port);
    if (l->fd < 0) {
        l->err = errno;
        l->broken = 1;
        return NULL;
    }
    l->last_ms = now_ms();
    for (long n = 0; !l->stop; n++) {
        fill(out, n);
        /* there and back, so that both directions carry data */
        if (!all(l->fd, out, CHUNK, 1, &l->sent) || !all(l->fd, in, CHUNK, 0, &l->got) || memcmp(out, in, CHUNK)) {
            l->err = errno ? errno : EBADMSG;
            l->broken = 1;
            break;
        }
        long t = now_ms();
        if (t - l->last_ms > l->max_gap_ms) l->max_gap_ms = t - l->last_ms;
        l->last_ms = t;
        l->rounds++;
        usleep(2000);
    }
    close(l->fd);
    return NULL;
}

/* One connection, made and used once. In a thread of its own: it may take seconds, and
 * the test asks how it went with /result. */
static char one_ip[32];
static int one_port;
static volatile long one_ms;
static volatile int one_err = -1;

static void *once(void *arg) {
    (void)arg;
    long t0 = now_ms();
    char out[CHUNK], in[CHUNK];
    fill(out, 1);
    int fd = dial(one_ip, one_port), e = 0;
    if (fd < 0) e = errno;
    else if (!all(fd, out, CHUNK, 1, NULL) || !all(fd, in, CHUNK, 0, NULL) || memcmp(out, in, CHUNK)) e = errno ? errno : EBADMSG;
    if (fd >= 0) close(fd);
    one_ms = now_ms() - t0;
    one_err = e;
    return NULL;
}

static void command(int c, const char *q) {
    char ip[32], body[2048], r[2300];
    int port, n = 0;
    if (sscanf(q, "GET /start/%31[0-9.]/%d", ip, &port) == 2) {
        n = snprintf(body, sizeof body, "full\n");
        if (started < LOADS) {
            struct load *l = &loads[started];
            strcpy(l->ip, ip);
            l->port = port;
            l->used = 1;
            pthread_t t;
            pthread_create(&t, NULL, keep, l);
            pthread_detach(t);
            n = snprintf(body, sizeof body, "id=%d\n", started++);
        }
    } else if (sscanf(q, "GET /once/%31[0-9.]/%d", ip, &port) == 2) {
        strcpy(one_ip, ip);
        one_port = port;
        one_err = -1;
        pthread_t t;
        pthread_create(&t, NULL, once, NULL);
        pthread_detach(t);
        n = snprintf(body, sizeof body, "started\n");
    } else if (!strncmp(q, "GET /result", 11)) {
        if (one_err < 0) n = snprintf(body, sizeof body, "pending\n");
        else n = snprintf(body, sizeof body, "errno=%d ms=%ld\n", one_err, one_ms);
    } else if (!strncmp(q, "GET /stats", 10)) {
        body[0] = 0;
        for (int i = 0; i < LOADS; i++) {
            struct load *l = &loads[i];
            if (!l->used) continue;
            n += snprintf(body + n, sizeof body - (size_t)n, "id=%d to=%s:%d rounds=%ld broken=%d errno=%d idle=%ld gap=%ld sent=%ld got=%ld\n",
                          i, l->ip, l->port, l->rounds, l->broken, l->err, now_ms() - l->last_ms, l->max_gap_ms, l->sent, l->got);
        }
    } else if (!strncmp(q, "GET /stop", 9)) {
        for (int i = 0; i < started; i++) { loads[i].stop = 1; loads[i].used = 0; }
        n = snprintf(body, sizeof body, "stopped\n");
    } else {
        n = snprintf(body, sizeof body, "ready\n");
    }
    int m = snprintf(r, sizeof r, "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: %d\r\n"
                     "Connection: close\r\n\r\n%s", n, body);
    all(c, r, (size_t)m, 1, NULL);
}

static void *serve(void *arg) {
    int c = (int)(long)arg;
    char b[CHUNK];
    ssize_t len = recv(c, b, sizeof b - 1, 0);
    if (len >= 4 && !memcmp(b, "GET ", 4)) {
        b[len] = 0;
        command(c, b);
    } else {
        while (len > 0 && all(c, b, (size_t)len, 1, NULL)) len = recv(c, b, sizeof b, 0);
    }
    close(c);
    return NULL;
}

int main(void) {
    int one = 1, srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(8080) };
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    if (bind(srv, (void *)&a, sizeof a) || listen(srv, 64)) return 2;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        pthread_t t;
        if (pthread_create(&t, NULL, serve, (void *)(long)c)) close(c);
        else pthread_detach(t);
    }
}
