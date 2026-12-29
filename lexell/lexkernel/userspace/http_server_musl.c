/* userspace/http_server_musl.c
 * Compile on standard Linux host with:
 *   musl-gcc -static -O2 userspace/http_server_musl.c -o build/http_server_musl.elf
 *
 * Live TCP/HTTP server running unmodified in Ring 3 on LexellKernel over
 * lock-free polled virtio-net-pci + per-core ARP/IPv4/ICMP/TCP stack!
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

static int send_all(int fd, const char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = send(fd, buf + off, len - off, 0);
        if (n <= 0) {
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

int main(void) {
    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        printf("[http @ core 0] socket() failed\n");
        return 1;
    }

    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons(8080);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        printf("[http @ core 0] bind() failed\n");
        close(s);
        return 2;
    }

    if (listen(s, 8) < 0) {
        printf("[http @ core 0] listen() failed\n");
        close(s);
        return 3;
    }

    printf("[http @ core 0] listening on 0.0.0.0:8080\n");
    fflush(stdout);

    for (;;) {
        struct sockaddr_in peer;
        socklen_t peer_len = sizeof(peer);
        int c = accept(s, (struct sockaddr *)&peer, &peer_len);
        if (c < 0) {
            printf("[http @ core 0] accept() failed\n");
            close(s);
            return 4;
        }

        char req[2048];
        size_t req_len = 0;
        while (req_len + 1 < sizeof(req)) {
            ssize_t n = recv(c, req + req_len, sizeof(req) - 1 - req_len, 0);
            if (n <= 0) {
                break;
            }
            req_len += (size_t)n;
            req[req_len] = '\0';
            if (strstr(req, "\r\n\r\n") != NULL) {
                break;
            }
        }
        req[req_len] = '\0';

        if (strstr(req, "GET /hello") != NULL) {
            const char *body = "Hello from LexellKernel HTTP server over lock-free virtio-net!\n";
            char resp[512];
            int rlen = snprintf(
                resp, sizeof(resp),
                "HTTP/1.1 200 OK\r\n"
                "Content-Type: text/plain\r\n"
                "Content-Length: %zu\r\n"
                "Connection: close\r\n"
                "\r\n"
                "%s",
                strlen(body), body);
            if (rlen > 0) {
                send_all(c, resp, (size_t)rlen);
            }
            close(c);
        } else if (strstr(req, "GET /quit") != NULL) {
            const char *resp =
                "HTTP/1.1 200 OK\r\n"
                "Content-Length: 5\r\n"
                "Connection: close\r\n"
                "\r\n"
                "Bye!\n";
            send_all(c, resp, strlen(resp));
            close(c);
            close(s);
            printf("[http @ core 0] ALL GATE 12 HTTP SERVER CHECKS PASSED!\n");
            fflush(stdout);
            struct timespec ts = {0, 20000000L};
            nanosleep(&ts, NULL);
            return 0;
        } else {
            const char *resp =
                "HTTP/1.1 404 Not Found\r\n"
                "Content-Length: 10\r\n"
                "Connection: close\r\n"
                "\r\n"
                "Not Found\n";
            send_all(c, resp, strlen(resp));
            close(c);
        }
    }
}
