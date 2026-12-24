/* userspace/phase19_zerodrop_http.c
 * Phase 19 (Gate 24C): Zero-drop live HTTP hot-swap server on Core 0.
 * Compile with:
 *   musl-gcc -static -O2 userspace/phase19_zerodrop_http.c -o build/phase19_zerodrop_http.elf
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_KEXEC_CORE 1456

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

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

static void reply_text(int fd, const char *status, const char *body) {
    char resp[512];
    size_t blen = strlen(body);
    int rlen = snprintf(
        resp, sizeof(resp),
        "HTTP/1.1 %s\r\n"
        "Content-Type: text/plain\r\n"
        "Content-Length: %zu\r\n"
        "Connection: close\r\n"
        "\r\n"
        "%s",
        status, blen, body);
    if (rlen > 0) {
        send_all(fd, resp, (size_t)rlen);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        fprintf(stderr, "FAIL: socket()\n");
        return 1;
    }

    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons(8083);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        fprintf(stderr, "FAIL: bind()\n");
        close(s);
        return 2;
    }
    if (listen(s, 8) < 0) {
        fprintf(stderr, "FAIL: listen()\n");
        close(s);
        return 3;
    }

    printf("[phase19_http @ core 0] listening on 0.0.0.0:8083\n");

    int served = 0;
    int swaps = 0;

    for (;;) {
        struct sockaddr_in peer;
        socklen_t peer_len = sizeof(peer);
        int c = accept(s, (struct sockaddr *)&peer, &peer_len);
        if (c < 0) {
            fprintf(stderr, "FAIL: accept()\n");
            close(s);
            return 4;
        }

        char req[1024];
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

        if (strstr(req, "GET /status") != NULL) {
            struct utsname u;
            if (uname(&u) != 0) {
                reply_text(c, "500 Internal Server Error", "UNAME_ERR\n");
            } else {
                char body[160];
                snprintf(body, sizeof(body), "VERSION=%s\n", u.release);
                reply_text(c, "200 OK", body);
                served++;
            }
            close(c);
        } else if (strstr(req, "GET /hotswap") != NULL) {
            int64_t kret = raw_syscall1(SYS_LEXELL_KEXEC_CORE, (uint64_t)(uintptr_t)"/boot/kernel_v2.elf");
            if (kret != 0) {
                char body[64];
                snprintf(body, sizeof(body), "KEXEC_ERR=%ld\n", (long)kret);
                reply_text(c, "500 Internal Server Error", body);
            } else {
                struct utsname u;
                if (uname(&u) != 0) {
                    reply_text(c, "500 Internal Server Error", "UNAME_ERR\n");
                } else {
                    char body[160];
                    snprintf(body, sizeof(body), "SWAPPED=%s\n", u.release);
                    reply_text(c, "200 OK", body);
                    served++;
                    swaps++;
                }
            }
            close(c);
        } else if (strstr(req, "GET /quit") != NULL) {
            reply_text(c, "200 OK", "BYE\n");
            close(c);
            close(s);
            printf("[phase19_http @ core 0] served_requests=%d hotswaps=%d\n", served, swaps);
            printf("PHASE19_ZERODROP_HTTP_PASS\n");
            struct timespec ts = {0, 20000000L};
            nanosleep(&ts, NULL);
            return 0;
        } else {
            reply_text(c, "404 Not Found", "NOT_FOUND\n");
            close(c);
        }
    }
}
