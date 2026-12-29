/* userspace/dev_web.c -- the demo service of scripts/lexplex-dev: a small web server.
 * GET /tcp/<ip>/<port> and /udp/<ip>/<port> say whether it can connect or send there. */
#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

static int try_out(const char *q, int *err) {
    char kind[4], ip[32];
    int port;
    if (sscanf(q, "GET /%3[a-z]/%31[0-9.]/%d", kind, ip, &port) != 3) return 0;
    int udp = !strcmp(kind, "udp"), s = socket(AF_INET, udp ? SOCK_DGRAM : SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    struct timeval tv = { .tv_sec = 2 };
    inet_pton(AF_INET, ip, &a.sin_addr);
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    long rc = udp ? sendto(s, "x", 1, 0, (struct sockaddr *)&a, sizeof(a)) : connect(s, (struct sockaddr *)&a, sizeof(a));
    *err = rc < 0 ? errno : 0;
    close(s);
    return 1;
}

int main(int argc, char **argv) {
    int port = argc > 1 ? atoi(argv[1]) : 8080, one = 1, hits = 0;
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons((uint16_t)port) };
    if (srv < 0) return 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (bind(srv, (struct sockaddr *)&a, sizeof(a)) || listen(srv, 64)) return 2;
    for (;;) {
        int c = accept(srv, NULL, NULL);
        if (c < 0) continue;
        struct timeval tv = { .tv_sec = 2 };
        setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        char q[2048], body[96], r[256];
        ssize_t len = read(c, q, sizeof(q) - 1);
        if (len > 0) {
            int err;
            q[len] = 0;
            int n = try_out(q, &err) ? snprintf(body, sizeof(body), "errno=%d\n", err) : snprintf(body, sizeof(body), "hello from LexPlex, port %d, request %d\n", port, ++hits);
            int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                             "Content-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
            if (write(c, r, (size_t)m) != m) hits--;
        }
        close(c);
    }
}
