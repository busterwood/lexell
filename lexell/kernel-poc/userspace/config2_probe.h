/* userspace/config2_probe.h -- Zero-Python OpenStack config-2 ISO9660 reader */
#ifndef LEXELL_CONFIG2_PROBE_H
#define LEXELL_CONFIG2_PROBE_H

#include <arpa/inet.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

struct config2_result {
    char hostname[64];
    char uuid[64];
    char random_seed[128];
    char ip[32];
    char netmask[32];
    char gateway[32];
    long provision_us;
};

static uint32_t cfg2_u32le(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static int cfg2_name_eq(const char *iso_name, int iso_len, const char *target) {
    int n = iso_len;
    for (int i = 0; i < iso_len; i++) {
        if (iso_name[i] == ';') {
            n = i;
            break;
        }
    }
    if (n > 0 && iso_name[n - 1] == '.') n--;
    size_t tlen = strlen(target);
    if ((size_t)n != tlen) return 0;
    for (int i = 0; i < n; i++) {
        if (tolower((unsigned char)iso_name[i]) != tolower((unsigned char)target[i])) {
            return 0;
        }
    }
    return 1;
}

static int cfg2_iso_find(int fd, uint32_t dir_lba, uint32_t dir_len,
                         const char *name, uint32_t *out_lba, uint32_t *out_len) {
    uint8_t sec[2048];
    uint32_t off = 0;
    while (off < dir_len) {
        if (pread(fd, sec, sizeof(sec), (off_t)(dir_lba + off / 2048) * 2048) != (ssize_t)sizeof(sec)) {
            return -1;
        }
        uint32_t pos = 0;
        while (pos < 2048 && off + pos < dir_len) {
            uint8_t rec_len = sec[pos];
            if (rec_len == 0) break;
            if (pos + rec_len > 2048) break;
            uint8_t nlen = sec[pos + 32];
            if (33 + nlen <= rec_len) {
                int matched = cfg2_name_eq((const char *)(sec + pos + 33), (int)nlen, name);
                uint32_t su = 33u + (uint32_t)nlen + (((nlen & 1u) == 0u) ? 1u : 0u);
                while (!matched && su + 4 <= rec_len) {
                    uint8_t slen = sec[pos + su + 2];
                    if (slen < 4 || su + slen > rec_len) break;
                    if (sec[pos + su] == 'N' && sec[pos + su + 1] == 'M' && slen > 5) {
                        matched = cfg2_name_eq((const char *)(sec + pos + su + 5), (int)slen - 5, name);
                    }
                    su += slen;
                }
                if (matched) {
                    *out_lba = cfg2_u32le(sec + pos + 2);
                    *out_len = cfg2_u32le(sec + pos + 10);
                    return 0;
                }
            }
            pos += rec_len;
        }
        off += 2048;
    }
    return -1;
}

static int cfg2_json_str(const char *json, const char *key, char *out, size_t cap) {
    char pat[64];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return -1;
    p += strlen(pat);
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n' || *p == ':') p++;
    if (*p != '"') return -1;
    p++;
    size_t i = 0;
    while (*p && *p != '"' && i + 1 < cap) {
        if (*p == '\\' && p[1]) p++;
        out[i++] = *p++;
    }
    out[i] = '\0';
    return (i > 0) ? 0 : -1;
}

static int cfg2_configure_net(const struct config2_result *res) {
    if (!res || !res->ip[0]) return 0;
    int sock = socket(AF_INET, SOCK_DGRAM, 0);
    if (sock < 0) return -1;

    struct ifreq ifr;
    struct sockaddr_in *sin;
    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    if (inet_pton(AF_INET, res->ip, &sin->sin_addr) != 1 ||
        ioctl(sock, SIOCSIFADDR, &ifr) != 0) {
        close(sock);
        return -1;
    }

    if (res->netmask[0]) {
        memset(&ifr, 0, sizeof(ifr));
        strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
        sin = (struct sockaddr_in *)&ifr.ifr_netmask;
        sin->sin_family = AF_INET;
        if (inet_pton(AF_INET, res->netmask, &sin->sin_addr) != 1 ||
            ioctl(sock, SIOCSIFNETMASK, &ifr) != 0) {
            close(sock);
            return -1;
        }
    }

    memset(&ifr, 0, sizeof(ifr));
    strncpy(ifr.ifr_name, "eth0", IFNAMSIZ - 1);
    if (ioctl(sock, SIOCGIFFLAGS, &ifr) == 0) {
        ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
        (void)ioctl(sock, SIOCSIFFLAGS, &ifr);
    }

    if (res->gateway[0]) {
        struct rtentry rt;
        memset(&rt, 0, sizeof(rt));
        ((struct sockaddr_in *)&rt.rt_dst)->sin_family = AF_INET;
        ((struct sockaddr_in *)&rt.rt_genmask)->sin_family = AF_INET;
        ((struct sockaddr_in *)&rt.rt_gateway)->sin_family = AF_INET;
        if (inet_pton(AF_INET, res->gateway, &((struct sockaddr_in *)&rt.rt_gateway)->sin_addr) == 1) {
            rt.rt_flags = RTF_UP | RTF_GATEWAY;
            rt.rt_dev = "eth0";
            (void)ioctl(sock, SIOCADDRT, &rt);
        }
    }
    close(sock);
    return 0;
}

static int cfg2_apply(const char *blk_path, const char *out_path, struct config2_result *res) {
    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    memset(res, 0, sizeof(*res));

    int fd = open(blk_path, O_RDONLY);
    if (fd < 0) return -1;

    uint8_t pvd[2048];
    if (pread(fd, pvd, sizeof(pvd), 16 * 2048) != (ssize_t)sizeof(pvd) ||
        pvd[0] != 1 || memcmp(pvd + 1, "CD001", 5) != 0) {
        close(fd);
        return -1;
    }

    uint32_t root_lba = cfg2_u32le(pvd + 156 + 2);
    uint32_t root_len = cfg2_u32le(pvd + 156 + 10);
    uint32_t os_lba = 0, os_len = 0, lat_lba = 0, lat_len = 0;
    uint32_t md_lba = 0, md_len = 0, nd_lba = 0, nd_len = 0;

    if (cfg2_iso_find(fd, root_lba, root_len, "openstack", &os_lba, &os_len) != 0 ||
        cfg2_iso_find(fd, os_lba, os_len, "latest", &lat_lba, &lat_len) != 0 ||
        cfg2_iso_find(fd, lat_lba, lat_len, "meta_data.json", &md_lba, &md_len) != 0 ||
        cfg2_iso_find(fd, lat_lba, lat_len, "network_data.json", &nd_lba, &nd_len) != 0) {
        close(fd);
        return -1;
    }

    char md_buf[4096], nd_buf[4096];
    if (md_len >= sizeof(md_buf)) md_len = sizeof(md_buf) - 1;
    if (nd_len >= sizeof(nd_buf)) nd_len = sizeof(nd_buf) - 1;
    if (pread(fd, md_buf, md_len, (off_t)md_lba * 2048) != (ssize_t)md_len ||
        pread(fd, nd_buf, nd_len, (off_t)nd_lba * 2048) != (ssize_t)nd_len) {
        close(fd);
        return -1;
    }
    md_buf[md_len] = '\0';
    nd_buf[nd_len] = '\0';
    close(fd);

    if (cfg2_json_str(md_buf, "hostname", res->hostname, sizeof(res->hostname)) != 0) return -1;
    (void)cfg2_json_str(md_buf, "uuid", res->uuid, sizeof(res->uuid));
    (void)cfg2_json_str(md_buf, "random_seed", res->random_seed, sizeof(res->random_seed));
    (void)cfg2_json_str(nd_buf, "ip_address", res->ip, sizeof(res->ip));
    (void)cfg2_json_str(nd_buf, "netmask", res->netmask, sizeof(res->netmask));
    (void)cfg2_json_str(nd_buf, "gateway", res->gateway, sizeof(res->gateway));

    if (syscall(SYS_sethostname, res->hostname, strlen(res->hostname)) != 0) return -1;
    if (res->ip[0] && cfg2_configure_net(res) != 0) return -1;

    int rfd = open("/dev/urandom", O_WRONLY);
    if (rfd >= 0) {
        const char *seed = res->random_seed[0] ? res->random_seed : res->uuid;
        (void)write(rfd, seed, strlen(seed));
        close(rfd);
    }

    if (out_path) {
        (void)mkdir("/mnt/etc", 0755);
        int ofd = open(out_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (ofd < 0) return -1;
        char txt[512];
        clock_gettime(CLOCK_MONOTONIC, &t1);
        res->provision_us = (long)((t1.tv_sec - t0.tv_sec) * 1000000L +
                                   (t1.tv_nsec - t0.tv_nsec) / 1000L);
        int n = snprintf(txt, sizeof(txt),
                         "hostname=%s\nuuid=%s\nip=%s\nnetmask=%s\ngateway=%s\nprovision_us=%ld\n",
                         res->hostname, res->uuid, res->ip, res->netmask, res->gateway, res->provision_us);
        if (write(ofd, txt, (size_t)n) != n || fsync(ofd) != 0) {
            close(ofd);
            return -1;
        }
        close(ofd);
        return 0;
    }

    clock_gettime(CLOCK_MONOTONIC, &t1);
    res->provision_us = (long)((t1.tv_sec - t0.tv_sec) * 1000000L +
                               (t1.tv_nsec - t0.tv_nsec) / 1000L);
    return 0;
}

#endif
