#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

static int fail(const char *msg) {
    printf("[scaling_tcp_test @ core 0] FAIL: %s (errno=%d: %s)\n", msg, errno, strerror(errno));
    fflush(stdout);
    return 1;
}

static uint32_t crc32c_buf(const uint8_t *buf, size_t len) {
    uint32_t crc = 0xffffffffu;
    for (size_t i = 0; i < len; i++) {
        crc ^= buf[i];
        for (int b = 0; b < 8; b++) {
            uint32_t mask = (uint32_t)-(int32_t)(crc & 1u);
            crc = (crc >> 1) ^ (0x82f63b78u & mask);
        }
    }
    return ~crc;
}

static int read_host_port(void) {
    int pfd = open("/etc/host_port", O_RDONLY);
    if (pfd >= 0) {
        char buf[32];
        ssize_t n = read(pfd, buf, sizeof(buf) - 1);
        close(pfd);
        if (n > 0) {
            buf[n] = '\0';
            int p = atoi(buf);
            if (p > 0) {
                return p;
            }
        }
    }
    return -1;
}

static int test_200fds_150epoll(void) {
    int fds[220];
    int fd_count = 0;
    int max_fd = -1;
    int efd = -1;
    int pfd[2] = { -1, -1 };

    // Open /dev/null FDs up to FD 148
    for (int i = 0; i < 160; i++) {
        int fd = open("/dev/null", O_RDWR);
        if (fd < 0) {
            return fail("open(/dev/null) failed before 149");
        }
        fds[fd_count++] = fd;
        if (fd > max_fd) max_fd = fd;
        if (fd >= 148) break;
    }

    // Open eventfd at FD #149
    efd = eventfd(0, EFD_NONBLOCK);
    if (efd < 0) {
        return fail("eventfd() failed");
    }
    if (efd != 149) {
        if (dup2(efd, 149) < 0) {
            close(efd);
            return fail("dup2(efd, 149) failed");
        }
        close(efd);
        efd = 149;
    }
    fds[fd_count++] = efd;
    if (efd > max_fd) max_fd = efd;

    // Open more /dev/null FDs up to FD 194
    while (max_fd < 194) {
        int fd = open("/dev/null", O_RDWR);
        if (fd < 0) {
            return fail("open(/dev/null) failed before 195");
        }
        fds[fd_count++] = fd;
        if (fd > max_fd) max_fd = fd;
    }

    // Create non-blocking pipe with read end at FD #195
    if (pipe2(pfd, O_NONBLOCK) != 0) {
        return fail("pipe2() failed");
    }
    if (pfd[0] != 195) {
        if (dup2(pfd[0], 195) < 0) {
            return fail("dup2(pfd[0], 195) failed");
        }
        close(pfd[0]);
        pfd[0] = 195;
    }
    fds[fd_count++] = pfd[0];
    fds[fd_count++] = pfd[1];
    if (pfd[0] > max_fd) max_fd = pfd[0];
    if (pfd[1] > max_fd) max_fd = pfd[1];

    // Ensure at least 200 open FDs reaching FD >= 199
    while (fd_count < 200 || max_fd < 199) {
        int fd = dup(fds[0]);
        if (fd < 0) {
            return fail("dup() failed reaching 200 FDs");
        }
        fds[fd_count++] = fd;
        if (fd > max_fd) max_fd = fd;
    }

    int epfd = epoll_create1(0);
    if (epfd < 0) {
        return fail("epoll_create1() failed");
    }

    // Add 150 watches to epfd (148 idle watches with events=0 + efd #149 + pfd[0] #195)
    int added = 0;
    for (int i = 0; i < fd_count && added < 148; i++) {
        if (fds[i] == efd || fds[i] == pfd[0] || fds[i] == pfd[1]) continue;
        struct epoll_event ev;
        memset(&ev, 0, sizeof(ev));
        ev.events = 0;
        ev.data.u64 = (uint64_t)fds[i];
        if (epoll_ctl(epfd, EPOLL_CTL_ADD, fds[i], &ev) != 0) {
            return fail("epoll_ctl ADD /dev/null failed");
        }
        added++;
    }

    struct epoll_event ev_efd;
    memset(&ev_efd, 0, sizeof(ev_efd));
    ev_efd.events = EPOLLIN;
    ev_efd.data.u64 = 0x1490000ULL | (uint64_t)efd;
    if (epoll_ctl(epfd, EPOLL_CTL_ADD, efd, &ev_efd) != 0) {
        return fail("epoll_ctl ADD efd #149 failed");
    }
    added++;

    struct epoll_event ev_pipe;
    memset(&ev_pipe, 0, sizeof(ev_pipe));
    ev_pipe.events = EPOLLIN;
    ev_pipe.data.u64 = 0x1950000ULL | (uint64_t)pfd[0];
    if (epoll_ctl(epfd, EPOLL_CTL_ADD, pfd[0], &ev_pipe) != 0) {
        return fail("epoll_ctl ADD pipe #195 failed");
    }
    added++;

    if (added != 150) {
        return fail("did not add exactly 150 epoll watches");
    }

    struct epoll_event out[16];
    int n0 = epoll_wait(epfd, out, 16, 0);
    if (n0 != 0) {
        return fail("epoll_wait before trigger returned non-zero");
    }

    uint64_t inc = 1;
    if (write(efd, &inc, sizeof(inc)) != 8) {
        return fail("write(efd #149) failed");
    }
    if (write(pfd[1], "PIPE195", 7) != 7) {
        return fail("write(pipe #195) failed");
    }

    int n1 = epoll_wait(epfd, out, 16, 1000);
    if (n1 != 2) {
        return fail("epoll_wait after trigger did not return 2");
    }
    int got_efd = 0, got_pipe = 0;
    for (int i = 0; i < n1; i++) {
        if (out[i].data.u64 == ev_efd.data.u64 && (out[i].events & EPOLLIN)) got_efd = 1;
        if (out[i].data.u64 == ev_pipe.data.u64 && (out[i].events & EPOLLIN)) got_pipe = 1;
    }
    if (!got_efd || !got_pipe) {
        return fail("epoll_wait missing expected events for FD #149 or #195");
    }

    uint64_t val = 0;
    char rbuf[16];
    if (read(efd, &val, sizeof(val)) != 8 || val != 1) {
        return fail("read(efd #149) mismatch");
    }
    if (read(pfd[0], rbuf, sizeof(rbuf)) != 7 || memcmp(rbuf, "PIPE195", 7) != 0) {
        return fail("read(pipe #195) mismatch");
    }
    if (epoll_wait(epfd, out, 16, 0) != 0) {
        return fail("epoll_wait after drain not 0");
    }

    close(epfd);
    for (int i = 0; i < fd_count; i++) {
        close(fds[i]);
    }

    printf("[scaling_tcp_test @ core 0] TEST1_200FDS_150EPOLL_PASS (open_fds=%d max_fd=%d watches=%d)\n",
           fd_count, max_fd, added);
    fflush(stdout);
    return 0;
}

static int test_24socks_256k_tcp(int host_port) {
    int socks[24];
    for (int i = 0; i < 24; i++) {
        int kind = (i < 12) ? SOCK_DGRAM : SOCK_STREAM;
        socks[i] = socket(AF_INET, kind, 0);
        if (socks[i] < 0) {
            for (int j = 0; j < i; j++) close(socks[j]);
            return fail("socket() failed opening 24 concurrent sockets");
        }
    }

    int fd = socks[23];
    struct sockaddr_in dst;
    memset(&dst, 0, sizeof(dst));
    dst.sin_family = AF_INET;
    dst.sin_port = htons((uint16_t)host_port);
    if (inet_pton(AF_INET, "10.0.2.2", &dst.sin_addr) != 1) {
        for (int i = 0; i < 24; i++) close(socks[i]);
        return fail("inet_pton failed");
    }
    if (connect(fd, (struct sockaddr *)&dst, sizeof(dst)) != 0) {
        for (int i = 0; i < 24; i++) close(socks[i]);
        return fail("connect(10.0.2.2) failed on socket #23");
    }

    int fl = fcntl(fd, F_GETFL, 0);
    if (fl < 0 || fcntl(fd, F_SETFL, fl | O_NONBLOCK) != 0) {
        for (int i = 0; i < 24; i++) close(socks[i]);
        return fail("fcntl(O_NONBLOCK) failed");
    }

    const size_t total = 256u * 1024u;
    uint8_t *tx_buf = (uint8_t *)malloc(total);
    uint8_t *rx_buf = (uint8_t *)malloc(total);
    if (!tx_buf || !rx_buf) {
        free(tx_buf);
        free(rx_buf);
        for (int i = 0; i < 24; i++) close(socks[i]);
        return fail("malloc(256 KiB) failed");
    }

    uint32_t rng = 0x13572468u;
    for (size_t i = 0; i < total; i++) {
        rng ^= rng << 13;
        rng ^= rng >> 17;
        rng ^= rng << 5;
        tx_buf[i] = (uint8_t)(rng & 0xffu);
    }
    memset(rx_buf, 0, total);
    uint32_t crc_tx = crc32c_buf(tx_buf, total);

    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);

    size_t tx_off = 0;
    size_t rx_off = 0;
    while (tx_off < total || rx_off < total) {
        int progressed = 0;
        if (tx_off < total) {
            ssize_t wn = send(fd, tx_buf + tx_off, total - tx_off, 0);
            if (wn > 0) {
                tx_off += (size_t)wn;
                progressed = 1;
            } else if (wn < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
                free(tx_buf); free(rx_buf);
                for (int i = 0; i < 24; i++) close(socks[i]);
                return fail("send() error during 256 KiB TCP transfer");
            }
        }
        if (rx_off < total) {
            ssize_t rn = recv(fd, rx_buf + rx_off, total - rx_off, 0);
            if (rn > 0) {
                rx_off += (size_t)rn;
                progressed = 1;
            } else if (rn == 0) {
                free(tx_buf); free(rx_buf);
                for (int i = 0; i < 24; i++) close(socks[i]);
                return fail("unexpected EOF during 256 KiB TCP transfer");
            } else if (errno != EAGAIN && errno != EWOULDBLOCK) {
                free(tx_buf); free(rx_buf);
                for (int i = 0; i < 24; i++) close(socks[i]);
                return fail("recv() error during 256 KiB TCP transfer");
            }
        }
        if (!progressed) {
            struct pollfd pfd;
            pfd.fd = fd;
            pfd.events = (short)(((tx_off < total) ? POLLOUT : 0) | ((rx_off < total) ? POLLIN : 0));
            pfd.revents = 0;
            int pr = poll(&pfd, 1, 5000);
            if (pr < 0) {
                free(tx_buf); free(rx_buf);
                for (int i = 0; i < 24; i++) close(socks[i]);
                return fail("poll() failed during 256 KiB TCP transfer");
            }
            if (pr == 0) {
                free(tx_buf); free(rx_buf);
                for (int i = 0; i < 24; i++) close(socks[i]);
                return fail("poll() timed out during 256 KiB TCP transfer");
            }
        }
    }

    clock_gettime(CLOCK_MONOTONIC, &t1);
    long elapsed_ms = (long)((t1.tv_sec - t0.tv_sec) * 1000L + (t1.tv_nsec - t0.tv_nsec) / 1000000L);
    if (elapsed_ms < 0) elapsed_ms = 0;

    uint32_t crc_rx = crc32c_buf(rx_buf, total);
    if (crc_rx != crc_tx || memcmp(tx_buf, rx_buf, total) != 0) {
        free(tx_buf); free(rx_buf);
        for (int i = 0; i < 24; i++) close(socks[i]);
        return fail("256 KiB TCP CRC32C / byte-for-byte mismatch");
    }

    free(tx_buf);
    free(rx_buf);
    for (int i = 0; i < 24; i++) {
        close(socks[i]);
    }

    printf("[scaling_tcp_test @ core 0] TEST2_24SOCKS_256K_TCP_PASS crc32c=0x%08x elapsed_ms=%ld\n",
           crc_tx, elapsed_ms);
    fflush(stdout);
    return 0;
}

int main(void) {
    int host_port = read_host_port();
    if (host_port <= 0) {
        return fail("missing /etc/host_port");
    }
    if (test_200fds_150epoll() != 0) {
        return 1;
    }
    if (test_24socks_256k_tcp(host_port) != 0) {
        return 1;
    }
    printf("[scaling_tcp_test @ core 0] ALL GATE 43 CHECKS PASSED!\n");
    fflush(stdout);
    return 0;
}
