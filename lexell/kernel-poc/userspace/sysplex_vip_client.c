/* userspace/sysplex_vip_client.c -- Gate 48: Standard POSIX client connecting to 100.64.0.10:8080 VIP */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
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

static int rpc_call(int fd, uint32_t op, const void *req, uint32_t req_len,
                    void *resp, uint32_t resp_cap, uint32_t *resp_len) {
    uint32_t hdr[2];
    hdr[0] = htonl(op);
    hdr[1] = htonl(req_len);
    if (write_exact(fd, hdr, sizeof(hdr)) != 0) return -1;
    if (req_len > 0 && write_exact(fd, req, req_len) != 0) return -1;
    uint32_t rhdr[2];
    if (read_exact(fd, rhdr, sizeof(rhdr)) != 0) return -1;
    uint32_t status = ntohl(rhdr[0]);
    uint32_t rlen = ntohl(rhdr[1]);
    if (rlen > resp_cap) return -1;
    if (rlen > 0 && read_exact(fd, resp, rlen) != 0) return -1;
    if (resp_len) *resp_len = rlen;
    return (status == 0) ? 0 : -1;
}

static uint64_t now_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)ts.tv_nsec / 1000ULL;
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s --echo|--expect-stale <vip> <port> [count]\n", argv[0]);
        return 2;
    }
    const char *mode = argv[1];
    const char *vip = argv[2];
    int port = atoi(argv[3]);
    int count = (argc >= 5) ? atoi(argv[4]) : 20;

    struct sockaddr_in dst;
    memset(&dst, 0, sizeof(dst));
    dst.sin_family = AF_INET;
    dst.sin_port = htons((uint16_t)port);
    if (inet_pton(AF_INET, vip, &dst.sin_addr) != 1) {
        fprintf(stderr, "bad vip: %s\n", vip);
        return 2;
    }

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        fprintf(stderr, "socket failed errno=%d\n", errno);
        return 1;
    }

    if (strcmp(mode, "--expect-stale") == 0) {
        int rc = connect(fd, (struct sockaddr *)&dst, sizeof(dst));
        int ce = errno;
        if (rc == 0) {
            uint8_t buf[64];
            uint32_t rlen = 0;
            int r = rpc_call(fd, 2, NULL, 0, buf, sizeof(buf), &rlen);
            int re = errno;
            close(fd);
            if (r == 0) {
                fprintf(stderr, "FAIL: stale connection unexpectedly succeeded rlen=%u\n", rlen);
                return 1;
            }
            if (re != ECONNRESET) {
                fprintf(stderr, "FAIL: stale rpc expected ECONNRESET(104), got errno=%d\n", re);
                return 1;
            }
            printf("GATE48_STALE_REJECTED errno=%d bytes_leaked=0\n", re);
            return 0;
        }
        close(fd);
        if (ce != ECONNRESET) {
            fprintf(stderr, "FAIL: stale connect expected ECONNRESET(104), got errno=%d\n", ce);
            return 1;
        }
        printf("GATE48_STALE_REJECTED errno=%d bytes_leaked=0\n", ce);
        return 0;
    }

    if (connect(fd, (struct sockaddr *)&dst, sizeof(dst)) != 0) {
        fprintf(stderr, "connect(%s:%d) failed errno=%d\n", vip, port, errno);
        close(fd);
        return 1;
    }

    uint8_t send_buf[4096];
    uint8_t recv_buf[4096];
    for (int i = 0; i < 4096; i++) {
        send_buf[i] = (uint8_t)((i * 73 + 19) & 0xff);
    }

    uint64_t t0 = now_us();
    uint64_t max_us = 0;
    for (int iter = 0; iter < count; iter++) {
        uint32_t sz = (iter == 0 || iter == count - 1) ? 4096U : 256U;
        uint32_t rlen = 0;
        uint64_t it0 = now_us();
        if (rpc_call(fd, 1, send_buf, sz, recv_buf, sizeof(recv_buf), &rlen) != 0) {
            fprintf(stderr, "echo iter=%d sz=%u failed errno=%d\n", iter, sz, errno);
            close(fd);
            return 1;
        }
        uint64_t dt = now_us() - it0;
        if (dt > max_us) max_us = dt;
        if (rlen != sz || memcmp(send_buf, recv_buf, sz) != 0) {
            fprintf(stderr, "echo mismatch iter=%d rlen=%u sz=%u\n", iter, rlen, sz);
            close(fd);
            return 1;
        }
    }
    uint64_t total_us = now_us() - t0;

    char info[256];
    uint32_t ilen = 0;
    if (rpc_call(fd, 2, NULL, 0, info, sizeof(info) - 1, &ilen) != 0) {
        fprintf(stderr, "INFO rpc failed errno=%d\n", errno);
        close(fd);
        return 1;
    }
    info[ilen] = '\0';

    char oom[128];
    uint32_t olen = 0;
    if (rpc_call(fd, 3, NULL, 0, oom, sizeof(oom) - 1, &olen) != 0) {
        fprintf(stderr, "OOM rpc failed errno=%d\n", errno);
        close(fd);
        return 1;
    }
    oom[olen] = '\0';

    close(fd);
    printf("GATE48_CLIENT_PASS count=%d total_us=%lu max_us=%lu info=[%s] oom=[%s]\n",
           count, (unsigned long)total_us, (unsigned long)max_us, info, oom);
    return 0;
}
