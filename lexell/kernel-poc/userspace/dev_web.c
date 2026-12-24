/* userspace/dev_web.c -- the demo service of scripts/lexplex-dev: a small web server */
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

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
        if (read(c, q, sizeof(q)) > 0) {
            int n = snprintf(body, sizeof(body), "hello from LexPlex, port %d, request %d\n", port, ++hits);
            int m = snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                             "Content-Length: %d\r\nConnection: close\r\n\r\n%s", n, body);
            if (write(c, r, (size_t)m) != m) hits--;
        }
        close(c);
    }
}
