/* userspace/sysplex_echo_svc.c -- Gate 48: Unmodified POSIX TCP service behind VIP + LexWire + memLimitPages */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <unistd.h>

static int read_exact(int fd, void *buf, size_t n) {
    uint8_t *p = (uint8_t *)buf;
    size_t got = 0;
    while (got < n) {
        ssize_t r = read(fd, p + got, n - got);
        if (r == 0) return -1;
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        got += (size_t)r;
    }
    return 0;
}

static int write_exact(int fd, const void *buf, size_t n) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < n) {
        ssize_t w = write(fd, p + sent, n - sent);
        if (w <= 0) {
            if (w < 0 && errno == EINTR) continue;
            return -1;
        }
        sent += (size_t)w;
    }
    return 0;
}

static int read_self_qos(void) {
    int fd = open("/proc/self/status", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "Qos:");
    if (!p) return -1;
    p += 4;
    while (*p == ' ' || *p == '\t') p++;
    return atoi(p);
}

static int send_reply(int fd, uint32_t status, const void *data, uint32_t len) {
    uint32_t hdr[2];
    hdr[0] = htonl(status);
    hdr[1] = htonl(len);
    if (write_exact(fd, hdr, sizeof(hdr)) != 0) return -1;
    if (len > 0 && write_exact(fd, data, len) != 0) return -1;
    return 0;
}

int main(int argc, char **argv) {
    (void)argc;
    (void)argv;
    setvbuf(stdout, NULL, _IONBF, 0);

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) {
        fprintf(stderr, "[echo_svc] socket failed errno=%d\n", errno);
        return 1;
    }
    int one = 1;
    (void)setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(8080);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        fprintf(stderr, "[echo_svc] bind(:8080) failed errno=%d\n", errno);
        return 2;
    }

    struct sockaddr_in bound;
    socklen_t blen = sizeof(bound);
    if (getsockname(lfd, (struct sockaddr *)&bound, &blen) != 0 || ntohs(bound.sin_port) != 8080) {
        fprintf(stderr, "[echo_svc] getsockname mismatch port=%u errno=%d\n",
                ntohs(bound.sin_port), errno);
        return 3;
    }

    if (listen(lfd, 16) != 0) {
        fprintf(stderr, "[echo_svc] listen failed errno=%d\n", errno);
        return 4;
    }

    int qos = read_self_qos();
    printf("[echo_svc] ready pid=%d logical_port=%u qos=%d\n",
           (int)getpid(), (unsigned)ntohs(bound.sin_port), qos);

    static uint8_t payload[16384];
    for (;;) {
        struct sockaddr_in peer;
        socklen_t plen = sizeof(peer);
        int cfd = accept(lfd, (struct sockaddr *)&peer, &plen);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            break;
        }
        for (;;) {
            uint32_t hdr[2];
            if (read_exact(cfd, hdr, sizeof(hdr)) != 0) break;
            uint32_t op = ntohl(hdr[0]);
            uint32_t rlen = ntohl(hdr[1]);
            if (rlen > sizeof(payload)) {
                (void)send_reply(cfd, 1, "too_large", 9);
                break;
            }
            if (rlen > 0 && read_exact(cfd, payload, rlen) != 0) break;

            if (op == 1) {
                if (send_reply(cfd, 0, payload, rlen) != 0) break;
            } else if (op == 2) {
                char info[256];
                int cur_qos = read_self_qos();
                int ilen = snprintf(info, sizeof(info), "pid=%d qos=%d logical_port=%u",
                                    (int)getpid(), cur_qos, (unsigned)ntohs(bound.sin_port));
                if (send_reply(cfd, 0, info, (uint32_t)ilen) != 0) break;
            } else if (op == 3) {
                void *ptrs[128];
                int count = 0;
                int oom_errno = 0;
                int got_enomem = 0;
                for (int k = 0; k < 128; k++) {
                    void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
                                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
                    if (p == MAP_FAILED) {
                        oom_errno = errno;
                        got_enomem = (oom_errno == ENOMEM) ? 1 : 0;
                        break;
                    }
                    ptrs[count++] = p;
                }
                for (int k = 0; k < count; k++) {
                    (void)munmap(ptrs[k], 4096);
                }
                char oom_msg[128];
                int olen = snprintf(oom_msg, sizeof(oom_msg),
                                    "oom_enomem=%d errno=%d pages=%d",
                                    got_enomem, oom_errno, count);
                if (send_reply(cfd, 0, oom_msg, (uint32_t)olen) != 0) break;
            } else {
                (void)send_reply(cfd, 2, "bad_op", 6);
            }
        }
        close(cfd);
    }
    close(lfd);
    return 0;
}
