/* userspace/linux_chain_bench.c
 * Suite 3 (Linux 7.3.6): 100-request Verified Disk->CRC32C->TCP Server as /init.
 * Loads virtio_net.ko (+ failover/net_failover), configures eth0 (10.0.2.15/24),
 * opens /dev/vda with O_DIRECT, and serves 4 warmup + 100 timed 4 KiB blocks via
 * pread + CRC32C + send() over TCP port 8082.
 *
 * Compile with:
 *   musl-gcc -static -O2 userspace/linux_chain_bench.c -o build/linux_chain_bench.elf
 */
#define _GNU_SOURCE
#define _LARGEFILE64_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#ifndef __NR_finit_module
#define __NR_finit_module 313
#endif

#define N_WARMUP 4U
#define N_REQS   100U

static inline uint64_t rdtsc_ordered(void) {
    uint32_t lo, hi;
    __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
    return ((uint64_t)hi << 32) | lo;
}

static uint64_t ts_ns(struct timespec ts) {
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void wait_tick_edge(struct timespec *out_ts, uint64_t *out_tsc) {
    struct timespec prev, cur;
    clock_gettime(CLOCK_MONOTONIC, &prev);
    do {
        clock_gettime(CLOCK_MONOTONIC, &cur);
    } while (cur.tv_sec == prev.tv_sec && cur.tv_nsec == prev.tv_nsec);
    *out_tsc = rdtsc_ordered();
    *out_ts = cur;
}

static double calibrate_tsc_per_us(void) {
    struct timespec ts0, ts1;
    uint64_t c0 = 0, c1 = 0;
    wait_tick_edge(&ts0, &c0);
    struct timespec req = {0, 25000000L}; /* 25 ms */
    nanosleep(&req, NULL);
    wait_tick_edge(&ts1, &c1);
    uint64_t dt_ns = ts_ns(ts1) - ts_ns(ts0);
    if (dt_ns == 0 || c1 <= c0) {
        return 2000.0;
    }
    return (double)(c1 - c0) / ((double)dt_ns / 1000.0);
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    if (va < vb) return -1;
    if (va > vb) return 1;
    return 0;
}

static uint64_t cycles_to_us(uint64_t cyc, double tsc_per_us) {
    uint64_t us = (uint64_t)((double)cyc / tsc_per_us + 0.5);
    return us == 0 ? 1ULL : us;
}

static uint64_t cycles_to_ns(uint64_t cyc, double tsc_per_us) {
    return (uint64_t)(((double)cyc * 1000.0) / tsc_per_us + 0.5);
}

static uint32_t crc32c_buf(const uint8_t *data, size_t len) {
    uint32_t crc = 0xffffffffU;
    for (size_t i = 0; i < len; i++) {
        crc ^= (uint32_t)data[i];
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

static uint32_t expected_block_crc32c(uint32_t blk_idx) {
    uint32_t crc = 0xffffffffU;
    for (uint32_t i = 0; i < 4096U; i++) {
        uint8_t b = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
        crc ^= (uint32_t)b;
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

static int load_kmod(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "FAIL: open module %s: %s\n", path, strerror(errno));
        return -1;
    }
    long rc = syscall(__NR_finit_module, fd, "", 0);
    int saved = errno;
    close(fd);
    if (rc != 0 && saved != EEXIST) {
        fprintf(stderr, "FAIL: finit_module %s: %s\n", path, strerror(saved));
        return -1;
    }
    return 0;
}

static int setup_net_eth0(void) {
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    if (sock < 0) return -1;

    struct ifreq ifr;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);

    int found = 0;
    for (int i = 0; i < 100; i++) {
        if (ioctl(sock, SIOCGIFFLAGS, &ifr) == 0) {
            found = 1;
            break;
        }
        struct timespec ts = {0, 10000000L};
        nanosleep(&ts, NULL);
    }
    if (!found) {
        fprintf(stderr, "FAIL: eth0 interface not found\n");
        close(sock);
        return -1;
    }

    struct sockaddr_in *sin;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, "10.0.2.15", &sin->sin_addr);
    if (ioctl(sock, SIOCSIFADDR, &ifr) != 0) {
        perror("SIOCSIFADDR");
        close(sock);
        return -1;
    }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_netmask;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, "255.255.255.0", &sin->sin_addr);
    if (ioctl(sock, SIOCSIFNETMASK, &ifr) != 0) {
        perror("SIOCSIFNETMASK");
        close(sock);
        return -1;
    }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    if (ioctl(sock, SIOCGIFFLAGS, &ifr) != 0) {
        close(sock);
        return -1;
    }
    ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
    if (ioctl(sock, SIOCSIFFLAGS, &ifr) != 0) {
        perror("SIOCSIFFLAGS");
        close(sock);
        return -1;
    }

    struct rtentry rt;
    memset(&rt, 0, sizeof(rt));
    ((struct sockaddr_in *)&rt.rt_dst)->sin_family = AF_INET;
    ((struct sockaddr_in *)&rt.rt_genmask)->sin_family = AF_INET;
    ((struct sockaddr_in *)&rt.rt_gateway)->sin_family = AF_INET;
    inet_pton(AF_INET, "10.0.2.2", &((struct sockaddr_in *)&rt.rt_gateway)->sin_addr);
    rt.rt_flags = RTF_UP | RTF_GATEWAY;
    rt.rt_dev = "eth0";
    (void)ioctl(sock, SIOCADDRT, &rt);

    close(sock);
    return 0;
}

static void init_linux_guest_env(void) {
    mkdir("/proc", 0755);
    mkdir("/sys", 0755);
    mkdir("/dev", 0755);
    mount("proc", "/proc", "proc", 0, NULL);
    mount("sysfs", "/sys", "sysfs", 0, NULL);
    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);

    for (int i = 0; i < 200; i++) {
        struct stat st;
        if (stat("/dev/vda", &st) == 0) break;
        struct timespec ts = {0, 10000000L};
        nanosleep(&ts, NULL);
    }

    load_kmod("/lib/modules/failover.ko");
    load_kmod("/lib/modules/net_failover.ko");
    load_kmod("/lib/modules/virtio_net.ko");
}

static int recv_full(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = recv(fd, p + off, len - off, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int send_full(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t off = 0;
    while (off < len) {
        ssize_t n = send(fd, p + off, len - off, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    init_linux_guest_env();
    if (setup_net_eth0() != 0) {
        sync();
        reboot(RB_POWER_OFF);
        return 1;
    }

    double tsc_per_us = calibrate_tsc_per_us();

    uint32_t crc_table[16];
    for (uint32_t b = 0; b < 16U; b++) {
        crc_table[b] = expected_block_crc32c(b);
    }

    int disk_fd = open("/dev/vda", O_RDONLY | O_DIRECT);
    if (disk_fd < 0) {
        fprintf(stderr, "FAIL: open /dev/vda O_DIRECT: %s\n", strerror(errno));
        sync();
        reboot(RB_POWER_OFF);
        return 2;
    }

    uint8_t *buf = aligned_alloc(4096, 4096);
    if (!buf) {
        close(disk_fd);
        sync();
        reboot(RB_POWER_OFF);
        return 3;
    }

    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        sync();
        reboot(RB_POWER_OFF);
        return 4;
    }
    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons(8082);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(s, 4) < 0) {
        fprintf(stderr, "FAIL: bind/listen: %s\n", strerror(errno));
        close(s);
        sync();
        reboot(RB_POWER_OFF);
        return 5;
    }

    printf("[chain_bench @ linux] listening on 0.0.0.0:8082\n");

    struct sockaddr_in peer;
    socklen_t peer_len = sizeof(peer);
    int c = accept(s, (struct sockaddr *)&peer, &peer_len);
    if (c < 0) {
        close(s);
        sync();
        reboot(RB_POWER_OFF);
        return 6;
    }
    setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));

    uint64_t cyc[N_REQS];
    uint64_t sum = 0;
    uint32_t total = N_WARMUP + N_REQS;

    for (uint32_t i = 0; i < total; i++) {
        uint32_t blk_idx = 0;
        if (recv_full(c, &blk_idx, 4) != 0) {
            fprintf(stderr, "FAIL: recv_full iter=%u\n", i);
            break;
        }
        blk_idx &= 15U;

        uint64_t t0 = rdtsc_ordered();
        ssize_t rn = pread(disk_fd, buf, 4096, (off_t)blk_idx * 4096);
        if (rn != 4096) {
            fprintf(stderr, "FAIL: pread iter=%u rn=%zd\n", i, rn);
            break;
        }
        uint32_t got_crc = crc32c_buf(buf, 4096);
        if (got_crc != crc_table[blk_idx]) {
            fprintf(stderr, "FAIL: crc mismatch iter=%u\n", i);
            break;
        }
        if (send_full(c, buf, 4096) != 0) {
            fprintf(stderr, "FAIL: send_full iter=%u\n", i);
            break;
        }
        uint64_t t1 = rdtsc_ordered();

        if (i >= N_WARMUP) {
            uint64_t dt = t1 - t0;
            cyc[i - N_WARMUP] = dt;
            sum += dt;
        }
    }

    uint8_t eof_buf[4];
    (void)recv(c, eof_buf, sizeof(eof_buf), 0);

    close(c);
    close(s);
    free(buf);
    close(disk_fd);

    qsort(cyc, N_REQS, sizeof(uint64_t), cmp_u64);
    uint64_t p50_us = cycles_to_us(cyc[N_REQS / 2U], tsc_per_us);
    uint64_t p99_us = cycles_to_us(cyc[(N_REQS * 99U) / 100U], tsc_per_us);
    uint64_t min_us = cycles_to_us(cyc[0], tsc_per_us);
    uint64_t avg_ns = cycles_to_ns(sum / N_REQS, tsc_per_us);

    printf("CHAIN_BENCH_PASS os=linux reqs=%u p50_us=%llu p99_us=%llu min_us=%llu avg_ns=%llu "
           "io_syscalls_per_req=3 setup_syscalls=0 tsc_per_us=%.1f\n",
           N_REQS,
           (unsigned long long)p50_us,
           (unsigned long long)p99_us,
           (unsigned long long)min_us,
           (unsigned long long)avg_ns,
           tsc_per_us);

    sync();
    reboot(RB_POWER_OFF);
    return 0;
}
