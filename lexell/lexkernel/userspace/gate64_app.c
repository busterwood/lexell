/* userspace/gate64_app.c -- the service of tests/test_lexplex_recovery.py: an HTTP
 * responder that can be told how to end.
 *   GET /            "ok port <port> pid <pid> uid <uid> ver <the file /version> tag <argv[2]>"
 *   GET /bulk/<n>    <n> bytes
 *   GET /pull/<name>/<port>/<n>  fetches /bulk/<n> of another service: "pulled <bytes> ms <ms>
 *                    gap <ms>", the gap being the longest wait between two reads
 *   GET /start/<name>/<port>/<n> the same in a child, for longer than the ingress waits
 *   GET /result      what the last of those said; "pulling" until then
 *   GET /listen/<ip>/<port> "errno=<n>" of a bind and listen there, closed again
 *   GET /hold/<ip>/<port>   the same, but it goes on listening
 *   GET /dial/<host>/<port> "errno=<n>" of a connect there
 * argv[3], "<port>,<port>...": also listens on these from the start, on every address.
 *   GET /exit/<n>    exit with status n
 *   GET /crash       die of SIGSEGV
 *   GET /break       exit with status 1, and again at every start on this port */
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static char chunk[65536];

static void bulk(int c, long n) {
    char h[128];
    int m = snprintf(h, sizeof(h), "HTTP/1.1 200 OK\r\nContent-Length: %ld\r\nConnection: close\r\n\r\n", n);
    if (write(c, h, (size_t)m) != m) return;
    while (n > 0) {
        long w = write(c, chunk, n < (long)sizeof(chunk) ? (size_t)n : sizeof(chunk));
        if (w <= 0) return;
        n -= w;
    }
}

static void pull(const char *name, const char *port, long n, char *body, size_t cap) {
    struct addrinfo hint = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM }, *ai;
    if (getaddrinfo(name, port, &hint, &ai)) { snprintf(body, cap, "no address for %s\n", name); return; }
    int s = socket(AF_INET, SOCK_STREAM, 0);
    struct timeval tv = { .tv_sec = 4 };
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    char q[64];
    int m = snprintf(q, sizeof(q), "GET /bulk/%ld HTTP/1.1\r\n\r\n", n);
    if (connect(s, ai->ai_addr, ai->ai_addrlen) || write(s, q, (size_t)m) != m) {
        snprintf(body, cap, "cannot reach %s\n", name);
    } else {
        struct timespec a, b, last;
        long got = 0, r, gap = 0;
        clock_gettime(CLOCK_MONOTONIC, &a);
        last = a;
        while ((r = read(s, chunk, sizeof(chunk))) > 0) {
            got += r;
            clock_gettime(CLOCK_MONOTONIC, &b);
            long waited = (b.tv_sec - last.tv_sec) * 1000 + (b.tv_nsec - last.tv_nsec) / 1000000;
            if (waited > gap) gap = waited;
            last = b;
        }
        clock_gettime(CLOCK_MONOTONIC, &b);
        snprintf(body, cap, "pulled %ld ms %ld gap %ld\n", got, (b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000, gap);
    }
    close(s);
    freeaddrinfo(ai);
}

/* what = 'l' listen and close, 'h' listen and keep, 'd' dial. `host` is an address or a name. */
static int try_at(char what, const char *host, int port) {
    struct addrinfo hint = { .ai_family = AF_INET, .ai_socktype = SOCK_STREAM }, *ai;
    char at[12];
    snprintf(at, sizeof(at), "%d", port);
    if (getaddrinfo(host, at, &hint, &ai)) return ENOENT;
    int s = socket(AF_INET, SOCK_STREAM, 0), one = 1, rc;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (what == 'd') rc = connect(s, ai->ai_addr, ai->ai_addrlen) ? errno : 0;
    else rc = bind(s, ai->ai_addr, ai->ai_addrlen) || listen(s, 128) ? errno : 0;
    freeaddrinfo(ai);
    if (what != 'h' || rc) close(s);
    return rc;
}

static void reply(int c, const char *body) {
    char r[288];
    int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                     "Content-Length: %zu\r\nConnection: close\r\n\r\n%s", strlen(body), body);
    if (write(c, r, (size_t)m) != m) perror("write");
    close(c);
}

int main(int argc, char **argv) {
    int port = argc > 1 ? atoi(argv[1]) : 8080, one = 1;
    char broken[64], ver[16] = "-";
    const char *tag = argc > 2 && argv[2][0] ? argv[2] : "-";
    FILE *v = fopen("/version", "r");
    if (v) {
        if (fscanf(v, "%15s", ver) != 1) ver[0] = 0;
        fclose(v);
    }
    snprintf(broken, sizeof(broken), "/tmp/broken-%d", port);
    if (access(broken, F_OK) == 0) return 1;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    if (srv < 0) return 90;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) || listen(srv, 64)) return 91;
    for (const char *p = argc > 3 ? argv[3] : ""; atoi(p) > 0; p += strcspn(p, ","), p += *p == ',') {
        int rc = try_at('h', "0.0.0.0", atoi(p));
        if (rc) printf("cannot listen on %d: errno %d\n", atoi(p), rc);
    }
    printf("listening on %d pid %d\n", port, (int)getpid());
    fflush(stdout);
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        struct timeval tv = { .tv_sec = 2 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        char q[1024], body[128], r[288];
        ssize_t len = read(c, q, sizeof(q) - 1);
        if (len <= 0) { close(c); continue; }
        q[len] = 0;
        long want;
        char name[32], at[8];
        while (waitpid(-1, NULL, WNOHANG) > 0) {}
        if (sscanf(q, "GET /bulk/%ld", &want) == 1) { bulk(c, want); close(c); continue; }
        if (sscanf(q, "GET /start/%31[^/]/%7[0-9]/%ld", name, at, &want) == 3) {
            unlink("/tmp/result");
            pid_t p = fork();
            if (p == 0) {
                close(srv);
                close(c);
                pull(name, at, want, body, sizeof(body));
                FILE *f = fopen("/tmp/result.new", "w");
                if (f) { fputs(body, f); fclose(f); rename("/tmp/result.new", "/tmp/result"); }
                _exit(0);
            }
            reply(c, p > 0 ? "started\n" : "cannot fork\n");
            continue;
        }
        const char *way = !strncmp(q, "GET /listen/", 12) ? "GET /listen/%31[^/]/%7[0-9]" :
                          !strncmp(q, "GET /hold/", 10) ? "GET /hold/%31[^/]/%7[0-9]" :
                          !strncmp(q, "GET /dial/", 10) ? "GET /dial/%31[^/]/%7[0-9]" : NULL;
        if (way && sscanf(q, way, name, at) == 2) {
            snprintf(body, sizeof(body), "errno=%d\n", try_at(q[5], name, atoi(at)));
            reply(c, body);
            continue;
        }
        if (!strncmp(q, "GET /result", 11)) {
            FILE *f = fopen("/tmp/result", "r");
            if (!f || !fgets(body, sizeof(body), f)) snprintf(body, sizeof(body), "pulling\n");
            if (f) fclose(f);
            reply(c, body);
            continue;
        }
        if (sscanf(q, "GET /pull/%31[^/]/%7[0-9]/%ld", name, at, &want) == 3) {
            pull(name, at, want, body, sizeof(body));
            reply(c, body);
            continue;
        }
        int n = snprintf(body, sizeof(body), "ok port %d pid %d uid %d ver %s tag %.20s\n",
                         port, (int)getpid(), (int)getuid(), ver, tag);
        int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                         "Content-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
        if (write(c, r, (size_t)m) != m) perror("write");
        close(c);
        int status;
        if (sscanf(q, "GET /exit/%d", &status) == 1) return status;
        if (!strncmp(q, "GET /crash", 10)) *(volatile int *)0 = 1;
        if (!strncmp(q, "GET /break", 10)) {
            FILE *f = fopen(broken, "w");
            if (f) fclose(f);
            return 1;
        }
    }
}
