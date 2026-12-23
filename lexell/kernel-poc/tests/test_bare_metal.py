#!/usr/bin/env python3
"""Gate 60 (Milestone BM1): Live Zero-VirtIO Bare-Metal QEMU q35 Bringing-Up Test.

Verifies all six bare-metal blockers end-to-end with ZERO virtio-blk & ZERO virtio-net:
  1. Full ECAM PCIe enumeration (NVMe on Bus 01 / RP1, e1000e on Bus 02 / RP2) in /proc/pci.
  2. Ring-3 lexfsd auto-probing /dev/nvme0n1 -> mounting real GPT Partition 2 ext4,
     batched per-core NVMe DMA (SYS_LEXELL_BLK_BATCH), and lexring LXL_OP_BLK_READ_4K
     (LXL_KICK_F_WAIT_ONE) + user-space hardware crc32q verification over NVMe.
  3. Ring-3 IOMMU-fenced e1000e_drv --bridge attached via SYS_LEXELL_NETDEV_ATTACH (1475)
     -> live GARP (interface + VIP failover), UDP SNTP, UDP echo, and HTTP/1.1 TCP server
     verified on the raw L2 Ethernet wire with zero virtio-net.
  4. CMOS RTC calendar clock seeding CLOCK_REALTIME without KVM pvclock (-cpu host,-kvmclock)
     + SYS_CLOCK_SETTIME (227) time adjustment from SNTP response.
  5. Production lexinit bare-metal mode (GPT Partition 3 LEXCFG provisioning, /run/secrets tmpfs,
     NIC bridge supervision & clean teardown) + igc_drv.c warning-free native compile.
  6. Clean shutdown with 0 leaked physical frames and host e2fsck -fn exit 0 on NVMe ext4!
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import select
import shutil
import socket
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

PEER_MAC = bytes.fromhex("525400000001")
GUEST_MAC = bytes.fromhex("525400600101")
PEER_IP = socket.inet_aton("10.42.0.1")
GUEST_IP = socket.inet_aton("10.42.0.11")
VIP_IP = socket.inet_aton("10.42.0.99")
NTP_UNIX_EPOCH_DELTA = 2208988800
# 2026-08-20T15:30:00Z
SNTP_SERVER_UNIX_SEC = 1787239800

GATE60_PROBE_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <net/route.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 1450L
#define SYS_LEXELL_PARK        1451L
#define SYS_LEXELL_KICK        1457L
#define SYS_LEXELL_BLK_BATCH   1467L
#define SIOCLEXGARP            0x89F0UL

#define LXL_OP_BLK_READ_4K     1U
#define LXL_KICK_F_WAIT_ONE    1U
#define SQ_MASK                63U
#define CQ_MASK                255U
#define NTP_UNIX_DELTA         2208988800ULL

struct RingCtrlPage {
    uint32_t sqTail;
    uint32_t needWakeup;
    uint32_t defaultPipeHandle;
    uint8_t  pad0[52];
    uint32_t sqHead;
    uint32_t cqTail;
    uint32_t kernelAwake;
    uint8_t  pad1[52];
    uint32_t cqHead;
    uint8_t  pad2[60];
};

struct SqEntry {
    uint32_t opcode;
    uint32_t handleIdx;
    uint32_t arenaOffset;
    uint32_t byteLen;
    uint64_t sectorOrArg;
    uint64_t coroPtr;
    uint8_t  qosClass;
    uint8_t  enclaveFlags;
    uint16_t deadlineTicks;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct blk_batch_req {
    uint64_t byte_off;
    uint64_t buf_va;
    uint32_t is_write;
    uint32_t pad;
};

static uint32_t crc32c_sw(const uint8_t *buf, size_t len) {
    uint32_t crc = 0xFFFFFFFFU;
    for (size_t i = 0; i < len; i++) {
        crc ^= buf[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 1U) ? ((crc >> 1) ^ 0x82F63B78U) : (crc >> 1);
        }
    }
    return crc ^ 0xFFFFFFFFU;
}

static int net_cfg_eth0(const char *ip_s, const char *mask_s, const char *gw_s, const char *vip_s) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return -1;
    struct ifreq ifr;
    memset(&ifr, 0, sizeof(ifr));
    strcpy(ifr.ifr_name, "eth0");
    struct sockaddr_in *sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, ip_s, &sin->sin_addr);
    if (ioctl(fd, SIOCSIFADDR, &ifr) != 0) { close(fd); return -1; }

    inet_pton(AF_INET, mask_s, &sin->sin_addr);
    if (ioctl(fd, SIOCSIFNETMASK, &ifr) != 0) { close(fd); return -1; }

    struct rtentry rt;
    memset(&rt, 0, sizeof(rt));
    ((struct sockaddr_in *)&rt.rt_gateway)->sin_family = AF_INET;
    inet_pton(AF_INET, gw_s, &((struct sockaddr_in *)&rt.rt_gateway)->sin_addr);
    if (ioctl(fd, SIOCADDRT, &rt) != 0) { close(fd); return -1; }

    /* Trigger VIP failover GARP announcement */
    memset(&ifr, 0, sizeof(ifr));
    strcpy(ifr.ifr_name, "eth0");
    sin = (struct sockaddr_in *)&ifr.ifr_addr;
    sin->sin_family = AF_INET;
    inet_pton(AF_INET, vip_s, &sin->sin_addr);
    if (ioctl(fd, SIOCLEXGARP, &ifr) != 0) { close(fd); return -1; }

    close(fd);
    return 0;
}

static uint32_t crc32c_hw(const uint8_t *buf, size_t len) {
    uint64_t acc = 0xffffffffULL;
    const uint64_t *w = (const uint64_t *)buf;
    size_t nw = len / 8U;
    for (size_t i = 0; i < nw; i++) {
        __asm__ volatile("crc32q %1, %0" : "+r"(acc) : "rm"(w[i]));
    }
    uint32_t c = (uint32_t)acc;
    for (size_t i = nw * 8U; i < len; i++) {
        __asm__ volatile("crc32b %1, %0" : "+r"(c) : "rm"(buf[i]));
    }
    return c ^ 0xffffffffU;
}

static int wait_for_cq(volatile struct RingCtrlPage *ctrl, volatile struct CqEntry *cq,
                       uint32_t expected_idx, int32_t *out_res) {
    for (int spin = 0; spin < 500; spin++) {
        uint32_t cqt = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        if ((int32_t)(cqt - expected_idx) > 0) {
            *out_res = cq[expected_idx & CQ_MASK].result;
            __atomic_store_n(&ctrl->cqHead, expected_idx + 1U, __ATOMIC_RELEASE);
            return 0;
        }
        (void)syscall(SYS_LEXELL_KICK, (long)LXL_KICK_F_WAIT_ONE, 0L);
    }
    return -1;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    /* 1. Verify /proc/pci shows NVMe (ring0) & e1000e (vfio) on non-zero secondary PCIe buses */
    int pfd = open("/proc/pci", O_RDONLY);
    if (pfd < 0) { printf("[gate60] FAIL open(/proc/pci) errno=%d\n", errno); return 1; }
    char pbuf[4096];
    ssize_t pn = read(pfd, pbuf, sizeof(pbuf) - 1);
    close(pfd);
    if (pn <= 0) { printf("[gate60] FAIL empty /proc/pci\n"); return 1; }
    pbuf[pn] = '\0';
    printf("[gate60] /proc/pci:\n%s", pbuf);

    int nvme_sec_bus = -1, e1k_sec_bus = -1;
    char *line = pbuf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        unsigned int b = 0, d = 0, f = 0;
        if (sscanf(line, "bdf=%x:%x.%x", &b, &d, &f) == 3) {
            if (strstr(line, "class=0x010802") && strstr(line, "owner=ring0") && b >= 1U) {
                nvme_sec_bus = (int)b;
            }
            if (strstr(line, "vendor=0x8086") && strstr(line, "device=0x10d3") &&
                strstr(line, "owner=vfio") && b >= 1U) {
                e1k_sec_bus = (int)b;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    if (nvme_sec_bus < 1 || e1k_sec_bus < 1) {
        printf("[gate60] FAIL missing secondary-bus NVMe(%d) or e1000e(%d)\n", nvme_sec_bus, e1k_sec_bus);
        return 1;
    }
    printf("[gate60] secondary_pci_ok nvme_bus=%02x e1000e_bus=%02x\n", nvme_sec_bus, e1k_sec_bus);

    /* 2. Verify /dev/vda is absent, /dev/nvme0n1 mounted via lexfsd, and LEXCFG + /run/secrets tmpfs */
    if (access("/dev/vda", F_OK) == 0) {
        printf("[gate60] FAIL unexpected /dev/vda present in zero-virtio VM!\n");
        return 1;
    }
    struct stat st;
    if (stat("/mnt/lost+found", &st) != 0 || stat("/mnt/etc/lexplex.conf", &st) != 0 ||
        stat("/mnt/bin/igc_drv", &st) != 0 || stat("/run/secrets", &st) != 0) {
        printf("[gate60] FAIL missing NVMe ext4 mount, LEXCFG lexplex.conf, igc_drv, or /run/secrets\n");
        return 1;
    }
    int wfd = open("/mnt/bm1_nvme_ok.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (wfd < 0) { printf("[gate60] FAIL create /mnt/bm1_nvme_ok.txt errno=%d\n", errno); return 1; }
    const char *msg = "BM1_NVME_EXT4_BATCH_OK\n";
    if (write(wfd, msg, strlen(msg)) != (ssize_t)strlen(msg) || fsync(wfd) != 0) {
        printf("[gate60] FAIL write/fsync /mnt/bm1_nvme_ok.txt errno=%d\n", errno);
        close(wfd);
        return 1;
    }
    close(wfd);

    char rmsg[64] = {0};
    int rfd = open("/mnt/bm1_nvme_ok.txt", O_RDONLY);
    if (rfd < 0 || read(rfd, rmsg, sizeof(rmsg) - 1) <= 0 || strcmp(rmsg, msg) != 0) {
        printf("[gate60] FAIL readback /mnt/bm1_nvme_ok.txt (%s)\n", rmsg);
        return 1;
    }
    close(rfd);
    printf("[gate60] lexfsd_nvme_ext4_ok=1\n");

    /* 3. Verify direct SYS_LEXELL_BLK_BATCH (1467) & lexring (LXL_OP_BLK_READ_4K + user-space crc32q) on /dev/nvme0n1 */
    int nfd = open("/dev/nvme0n1", O_RDONLY);
    if (nfd < 0) { printf("[gate60] FAIL open(/dev/nvme0n1) errno=%d\n", errno); return 1; }
    uint8_t *batch_buf = (uint8_t *)aligned_alloc(4096, 8192);
    if (!batch_buf) return 1;
    struct blk_batch_req breqs[2] = {
        { 0ULL, (uint64_t)(uintptr_t)batch_buf, 0U, 0U },
        { 4096ULL, (uint64_t)(uintptr_t)(batch_buf + 4096), 0U, 0U }
    };
    long br = syscall(SYS_LEXELL_BLK_BATCH, (long)nfd, breqs, 2L);
    if (br != 2L || memcmp(batch_buf + 512, "EFI PART", 8) != 0) {
        printf("[gate60] FAIL SYS_LEXELL_BLK_BATCH nvme br=%ld\n", br);
        return 1;
    }
    uint32_t expected_crc = crc32c_sw(batch_buf, 4096U);
    close(nfd);

    long ring_base = syscall(SYS_LEXELL_SETUP_RINGS, 0L);
    if (ring_base < 0x1000L) {
        printf("[gate60] FAIL SYS_LEXELL_SETUP_RINGS r=%ld errno=%d\n", ring_base, errno);
        return 1;
    }
    volatile struct RingCtrlPage *ctrl = (volatile struct RingCtrlPage *)(uintptr_t)(ring_base + 0x0000L);
    volatile struct SqEntry *sq = (volatile struct SqEntry *)(uintptr_t)(ring_base + 0x1000L);
    volatile struct CqEntry *cq = (volatile struct CqEntry *)(uintptr_t)(ring_base + 0x2000L);
    uint8_t *arena_mem = (uint8_t *)(uintptr_t)(ring_base + 0x200000UL);

    uint32_t sqt = 0;
    volatile struct SqEntry *e0 = &sq[sqt & SQ_MASK];
    memset((void *)e0, 0, sizeof(*e0));
    e0->opcode = LXL_OP_BLK_READ_4K;
    e0->arenaOffset = 0U;
    e0->byteLen = 4096U;
    e0->sectorOrArg = 0ULL;
    e0->coroPtr = 0xB101ULL;
    sqt++;
    __atomic_store_n(&ctrl->sqTail, sqt, __ATOMIC_RELEASE);

    int32_t res0 = -1;
    if (wait_for_cq(ctrl, cq, 0U, &res0) != 0 || res0 != 4096 ||
        memcmp(arena_mem + 512, "EFI PART", 8) != 0) {
        printf("[gate60] FAIL lexring LXL_OP_BLK_READ_4K res=%d\n", res0);
        return 1;
    }

    uint32_t got_crc = crc32c_hw(arena_mem, 4096U);
    if (got_crc != expected_crc) {
        printf("[gate60] FAIL user-space crc32q mismatch got=0x%08x expected=0x%08x\n", got_crc, expected_crc);
        return 1;
    }
    printf("[gate60] nvme_batch_and_lexring_ok=1 crc=0x%08x\n", got_crc);

    /* 4. Check CMOS RTC seeded CLOCK_REALTIME without pvclock */
    struct timespec ts_boot;
    if (clock_gettime(CLOCK_REALTIME, &ts_boot) != 0) return 1;
    struct tm tm_boot;
    gmtime_r(&ts_boot.tv_sec, &tm_boot);
    int boot_year = tm_boot.tm_year + 1900;
    if (boot_year < 2025) {
        printf("[gate60] FAIL CMOS CLOCK_REALTIME year=%d (< 2025, sec=%lld)\n",
               boot_year, (long long)ts_boot.tv_sec);
        return 1;
    }
    printf("[gate60] cmos_realtime_year=%d sec=%lld\n", boot_year, (long long)ts_boot.tv_sec);

    /* 5. Configure eth0 IP + VIP GARP, run UDP SNTP + SYS_CLOCK_SETTIME, UDP echo & HTTP TCP over e1000e */
    if (net_cfg_eth0("10.42.0.11", "255.255.255.0", "10.42.0.1", "10.42.0.99") != 0) {
        printf("[gate60] FAIL net_cfg_eth0 errno=%d\n", errno);
        return 1;
    }

    int usock = socket(AF_INET, SOCK_DGRAM, 0);
    if (usock < 0) return 1;
    struct timeval tv = { 2, 0 };
    setsockopt(usock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    struct sockaddr_in sntp_dst;
    memset(&sntp_dst, 0, sizeof(sntp_dst));
    sntp_dst.sin_family = AF_INET;
    sntp_dst.sin_port = htons(123);
    inet_pton(AF_INET, "10.42.0.1", &sntp_dst.sin_addr);

    uint8_t sntp_pkt[48];
    uint8_t sntp_rx[64];
    int sntp_ok = 0;
    for (int attempt = 0; attempt < 5 && !sntp_ok; attempt++) {
        memset(sntp_pkt, 0, sizeof(sntp_pkt));
        sntp_pkt[0] = 0x23;
        if (sendto(usock, sntp_pkt, sizeof(sntp_pkt), 0,
                   (struct sockaddr *)&sntp_dst, sizeof(sntp_dst)) == 48) {
            ssize_t rn = recvfrom(usock, sntp_rx, sizeof(sntp_rx), 0, NULL, NULL);
            if (rn >= 48 && (sntp_rx[0] & 0x07U) == 4U) {
                uint64_t tx_sec = ((uint64_t)sntp_rx[40] << 24) | ((uint64_t)sntp_rx[41] << 16) |
                                  ((uint64_t)sntp_rx[42] << 8)  | (uint64_t)sntp_rx[43];
                if (tx_sec > NTP_UNIX_DELTA) {
                    struct timespec ts_set;
                    ts_set.tv_sec = (time_t)(tx_sec - NTP_UNIX_DELTA);
                    ts_set.tv_nsec = 0;
                    if (clock_settime(CLOCK_REALTIME, &ts_set) == 0) {
                        struct timespec ts_now;
                        clock_gettime(CLOCK_REALTIME, &ts_now);
                        if (ts_now.tv_sec >= ts_set.tv_sec && ts_now.tv_sec <= ts_set.tv_sec + 5) {
                            printf("[gate60] sntp_clock_settime_ok=1 sec=%lld\n", (long long)ts_now.tv_sec);
                            sntp_ok = 1;
                        }
                    }
                }
            }
        }
        if (!sntp_ok) usleep(50000);
    }
    if (!sntp_ok) { printf("[gate60] FAIL SNTP / SYS_CLOCK_SETTIME\n"); return 1; }

    /* UDP echo via e1000e bridge */
    struct sockaddr_in echo_dst;
    memset(&echo_dst, 0, sizeof(echo_dst));
    echo_dst.sin_family = AF_INET;
    echo_dst.sin_port = htons(7700);
    inet_pton(AF_INET, "10.42.0.1", &echo_dst.sin_addr);
    const char *ping = "BM1_E1000E_UDP";
    char epong[64] = {0};
    int udp_ok = 0;
    for (int a = 0; a < 4 && !udp_ok; a++) {
        (void)sendto(usock, ping, strlen(ping), 0, (struct sockaddr *)&echo_dst, sizeof(echo_dst));
        ssize_t en = recvfrom(usock, epong, sizeof(epong) - 1, 0, NULL, NULL);
        if (en > 0 && strcmp(epong, "L2_WIRE:BM1_E1000E_UDP") == 0) udp_ok = 1;
    }
    close(usock);
    if (!udp_ok) { printf("[gate60] FAIL UDP echo over e1000e bridge\n"); return 1; }
    printf("[gate60] e1000e_udp_echo_ok=1\n");

    /* TCP HTTP server over Ring-0 CoreNet <-> e1000e_drv --bridge */
    int srv = socket(AF_INET, SOCK_STREAM, 0);
    if (srv < 0) return 1;
    int yes = 1;
    setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in bind_a;
    memset(&bind_a, 0, sizeof(bind_a));
    bind_a.sin_family = AF_INET;
    bind_a.sin_port = htons(8080);
    bind_a.sin_addr.s_addr = INADDR_ANY;
    if (bind(srv, (struct sockaddr *)&bind_a, sizeof(bind_a)) != 0 || listen(srv, 4) != 0) {
        printf("[gate60] FAIL TCP listen(:8080) errno=%d\n", errno);
        return 1;
    }
    printf("[gate60] TCP_HTTP_READY\n");

    int cli = accept(srv, NULL, NULL);
    if (cli < 0) { printf("[gate60] FAIL accept errno=%d\n", errno); return 1; }
    char hreq[512] = {0};
    ssize_t hn = recv(cli, hreq, sizeof(hreq) - 1, 0);
    if (hn <= 0 || !strstr(hreq, "GET /bm1 HTTP/1.1")) {
        printf("[gate60] FAIL invalid HTTP request (%s)\n", hreq);
        close(cli); close(srv);
        return 1;
    }
    const char *hresp =
        "HTTP/1.1 200 OK\r\n"
        "Content-Length: 24\r\n"
        "Connection: close\r\n"
        "\r\n"
        "LEXELL_BM1_E1000E_TCP_OK";
    (void)send(cli, hresp, strlen(hresp), 0);
    usleep(50000);
    close(cli);
    close(srv);

    printf("BM1_GATE60_PASS\n");
    return 0;
}
"""


def ip_csum(data: bytes) -> int:
    if len(data) & 1:
        data = data + b"\x00"
    s = 0
    for i in range(0, len(data), 2):
        s += (data[i] << 8) | data[i + 1]
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return (~s) & 0xFFFF


def wrap_ipv4_l2(src_mac: bytes, dst_mac: bytes, src_ip: bytes, dst_ip: bytes,
                 proto: int, payload: bytes, ip_id: int = 1) -> bytes:
    total_len = 20 + len(payload)
    hdr_wo_csum = struct.pack(
        "!BBHHHBBH4s4s",
        0x45, 0x00, total_len, ip_id & 0xFFFF, 0x4000, 64, proto, 0, src_ip, dst_ip,
    )
    cs = ip_csum(hdr_wo_csum)
    hdr = struct.pack(
        "!BBHHHBBH4s4s",
        0x45, 0x00, total_len, ip_id & 0xFFFF, 0x4000, 64, proto, cs, src_ip, dst_ip,
    )
    return dst_mac + src_mac + b"\x08\x00" + hdr + payload


def wrap_udp(src_ip: bytes, dst_ip: bytes, sport: int, dport: int, payload: bytes) -> bytes:
    ulen = 8 + len(payload)
    uhdr = struct.pack("!HHHH", sport, dport, ulen, 0)
    pseudo = src_ip + dst_ip + struct.pack("!BBH", 0, 17, ulen)
    cs = ip_csum(pseudo + uhdr + payload)
    if cs == 0:
        cs = 0xFFFF
    return struct.pack("!HHHH", sport, dport, ulen, cs) + payload


def wrap_tcp(src_ip: bytes, dst_ip: bytes, sport: int, dport: int,
             seq: int, ack: int, flags: int, payload: bytes = b"", window: int = 32768) -> bytes:
    thdr_wo = struct.pack("!HHIIHHHH", sport, dport, seq & 0xFFFFFFFF, ack & 0xFFFFFFFF,
                          (5 << 12) | flags, window, 0, 0)
    pseudo = src_ip + dst_ip + struct.pack("!BBH", 0, 6, len(thdr_wo) + len(payload))
    cs = ip_csum(pseudo + thdr_wo + payload)
    thdr = struct.pack("!HHIIHHHH", sport, dport, seq & 0xFFFFFFFF, ack & 0xFFFFFFFF,
                       (5 << 12) | flags, window, cs, 0)
    return thdr + payload


class BareMetalL2Peer:
    """Raw L2 Ethernet peer over QEMU -netdev socket (ARP/GARP, SNTP, UDP, HTTP TCP)."""

    def __init__(self) -> None:
        self.srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen(4)
        self.srv.setblocking(False)
        self.port: int = self.srv.getsockname()[1]

        self._stop = threading.Event()
        self._lock = threading.Lock()
        self._cli: socket.socket | None = None
        self._rxbuf = bytearray()
        self._ip_id = 100

        self.total_rx_frames = 0
        self.garp_ips: set[str] = set()
        self.sntp_replies = 0
        self.udp_echoes = 0
        self._tcp_events: list[tuple[int, int, int, bytes]] = []
        self._tcp_ev = threading.Event()

        self._thr = threading.Thread(target=self._run, daemon=True)
        self._thr.start()

    def _send_frame(self, frame: bytes) -> None:
        cli = self._cli
        if cli is None:
            return
        wire = struct.pack("!I", len(frame)) + frame
        try:
            cli.sendall(wire)
        except OSError:
            pass

    def _next_id(self) -> int:
        self._ip_id += 1
        return self._ip_id

    def _handle_frame(self, frame: bytes) -> None:
        if len(frame) < 14:
            return
        self.total_rx_frames += 1
        src_mac = frame[6:12]
        ethertype = struct.unpack("!H", frame[12:14])[0]
        if ethertype == 0x0806 and len(frame) >= 42:
            oper = struct.unpack("!H", frame[20:22])[0]
            sha, spa, tha, tpa = frame[22:28], frame[28:32], frame[32:38], frame[38:42]
            if spa == tpa and spa != b"\x00\x00\x00\x00":
                self.garp_ips.add(socket.inet_ntoa(spa))
            elif oper == 1 and tpa == PEER_IP:
                arp_rep = (
                    sha + PEER_MAC + b"\x08\x06"
                    + struct.pack("!HHBBH", 1, 0x0800, 6, 4, 2)
                    + PEER_MAC + PEER_IP + sha + spa
                )
                self._send_frame(arp_rep)
        elif ethertype == 0x0800 and len(frame) >= 34:
            ihl = (frame[14] & 0x0F) * 4
            tot = struct.unpack("!H", frame[16:18])[0]
            proto = frame[23]
            src_ip = frame[26:30]
            dst_ip = frame[30:34]
            if dst_ip != PEER_IP or len(frame) < 14 + ihl:
                return
            l4 = frame[14 + ihl : 14 + tot]
            if proto == 17 and len(l4) >= 8:
                sport, dport, ulen, _ = struct.unpack("!HHHH", l4[:8])
                upay = l4[8:ulen]
                if dport == 123 and len(upay) >= 48:
                    # RFC 4330 SNTP Server Reply
                    ntp_sec = SNTP_SERVER_UNIX_SEC + NTP_UNIX_EPOCH_DELTA
                    rep = bytearray(48)
                    rep[0] = 0x24  # LI=0, VN=4, Mode=4 (Server)
                    rep[1] = 1     # Stratum 1
                    rep[2] = upay[2]
                    rep[3] = 0xFA
                    rep[12:16] = b"LEXL"
                    rep[24:32] = upay[40:48]  # Originate timestamp
                    struct.pack_into("!II", rep, 32, ntp_sec, 0)
                    struct.pack_into("!II", rep, 40, ntp_sec, 0)
                    udp_seg = wrap_udp(PEER_IP, src_ip, 123, sport, bytes(rep))
                    self._send_frame(wrap_ipv4_l2(PEER_MAC, src_mac, PEER_IP, src_ip, 17, udp_seg, self._next_id()))
                    self.sntp_replies += 1
                elif dport == 7700:
                    udp_seg = wrap_udp(PEER_IP, src_ip, 7700, sport, b"L2_WIRE:" + upay)
                    self._send_frame(wrap_ipv4_l2(PEER_MAC, src_mac, PEER_IP, src_ip, 17, udp_seg, self._next_id()))
                    self.udp_echoes += 1
            elif proto == 6 and len(l4) >= 20:
                sport, dport, seq, ack, doff_flags = struct.unpack("!HHIIH", l4[:14])
                doff = ((doff_flags >> 12) & 0xF) * 4
                tflags = doff_flags & 0x3F
                tpay = l4[doff:]
                with self._lock:
                    self._tcp_events.append((sport, seq, tflags, tpay))
                    self._tcp_ev.set()

    def _run(self) -> None:
        while not self._stop.is_set():
            socks = [self.srv]
            if self._cli is not None:
                socks.append(self._cli)
            rlist, _, _ = select.select(socks, [], [], 0.02)
            for s in rlist:
                if s is self.srv:
                    c, _ = self.srv.accept()
                    c.setblocking(False)
                    self._cli = c
                else:
                    try:
                        chunk = s.recv(65536)
                    except BlockingIOError:
                        continue
                    if not chunk:
                        self._cli = None
                        continue
                    self._rxbuf.extend(chunk)
                    while len(self._rxbuf) >= 4:
                        flen = struct.unpack("!I", self._rxbuf[:4])[0]
                        if len(self._rxbuf) < 4 + flen:
                            break
                        frame = bytes(self._rxbuf[4 : 4 + flen])
                        del self._rxbuf[: 4 + flen]
                        self._handle_frame(frame)

    def http_get_bm1(self, dport: int = 8080, timeout: float = 5.0) -> bytes:
        sport = 49152
        my_seq = 0x10000
        syn = wrap_tcp(PEER_IP, GUEST_IP, sport, dport, my_seq, 0, 0x02)  # SYN
        self._send_frame(wrap_ipv4_l2(PEER_MAC, GUEST_MAC, PEER_IP, GUEST_IP, 6, syn, self._next_id()))
        my_seq += 1

        deadline = time.monotonic() + timeout
        guest_next_seq = None
        resp = bytearray()
        req_sent = False

        while time.monotonic() < deadline:
            ev_list: list[tuple[int, int, int, bytes]] = []
            with self._lock:
                if self._tcp_events:
                    ev_list = self._tcp_events[:]
                    self._tcp_events.clear()
                    self._tcp_ev.clear()
            for sp, seq, fl, pay in ev_list:
                if sp != dport:
                    continue
                if guest_next_seq is None and (fl & 0x12) == 0x12:  # SYN+ACK
                    guest_next_seq = seq + 1
                    ack_seg = wrap_tcp(PEER_IP, GUEST_IP, sport, dport, my_seq, guest_next_seq, 0x10)
                    self._send_frame(wrap_ipv4_l2(PEER_MAC, GUEST_MAC, PEER_IP, GUEST_IP, 6, ack_seg, self._next_id()))
                    req = b"GET /bm1 HTTP/1.1\r\nHost: 10.42.0.11\r\nConnection: close\r\n\r\n"
                    psh = wrap_tcp(PEER_IP, GUEST_IP, sport, dport, my_seq, guest_next_seq, 0x18, req)
                    self._send_frame(wrap_ipv4_l2(PEER_MAC, GUEST_MAC, PEER_IP, GUEST_IP, 6, psh, self._next_id()))
                    my_seq += len(req)
                    req_sent = True
                elif req_sent and guest_next_seq is not None:
                    if pay and seq == guest_next_seq:
                        resp.extend(pay)
                        guest_next_seq += len(pay)
                        ack_seg = wrap_tcp(PEER_IP, GUEST_IP, sport, dport, my_seq, guest_next_seq, 0x10)
                        self._send_frame(wrap_ipv4_l2(PEER_MAC, GUEST_MAC, PEER_IP, GUEST_IP, 6, ack_seg, self._next_id()))
                    if fl & 0x01:  # FIN
                        guest_next_seq += 1
                        fin_ack = wrap_tcp(PEER_IP, GUEST_IP, sport, dport, my_seq, guest_next_seq, 0x11)
                        self._send_frame(wrap_ipv4_l2(PEER_MAC, GUEST_MAC, PEER_IP, GUEST_IP, 6, fin_ack, self._next_id()))
                        return bytes(resp)
                    if b"LEXELL_BM1_E1000E_TCP_OK" in resp:
                        return bytes(resp)
            self._tcp_ev.wait(0.05)
        return bytes(resp)

    def close(self) -> None:
        self._stop.set()
        self._thr.join(timeout=2.0)
        if self._cli is not None:
            self._cli.close()
        self.srv.close()


def add_tar_bytes(tf: tarfile.TarFile, arcname: str, data: bytes, mode: int) -> None:
    ti = tarfile.TarInfo(arcname)
    ti.size = len(data)
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    import io
    tf.addfile(ti, io.BytesIO(data))


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="lexell-bm1-") as tmp:
        tmpdir = Path(tmp)
        kbuild = e2e.test_kernel_invariants(tmpdir)
        kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
        e2e.assert_no_locks_or_mem_xchg(kernel_elf, label="bare_metal/kernel.elf")

        # 1. Verify igc_drv.c compiles cleanly with both host gcc and musl-gcc
        e2e.run_checked([
            e2e.CC, "-O2", "-Wall", "-Wextra", "-Werror",
            str(e2e.KERNEL_POC / "userspace" / "igc_drv.c"),
            "-o", str(tmpdir / "igc_gcc.o"),
        ])
        e2e.run_checked([
            e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
            str(e2e.KERNEL_POC / "userspace" / "igc_drv.c"),
            "-o", str(tmpdir / "igc_musl.elf"),
        ])
        print("PASS BM1 Compile: userspace/igc_drv.c built cleanly with -Wall -Wextra -Werror (gcc & musl)")

        # 2. Build UEFI GPT ext4 + LEXCFG NVMe disk image using build_uefi_disk.sh
        lexcfg = tmpdir / "lexplex.conf"
        lexcfg.write_text(
            "node_id=0\nnode_role=voter\nip=10.42.0.11\nnetmask=255.255.255.0\n"
            "gateway=10.42.0.1\nbcast=10.42.0.255\ndb_dir=/mnt/lexplex.db\n"
        )
        nvme_img = tmpdir / "nvme_bm1.img"
        e2e.run_checked(
            ["bash", str(e2e.KERNEL_POC / "scripts" / "build_uefi_disk.sh"), str(nvme_img)],
            env={
                "KERNEL_ELF": str(kernel_elf),
                "DISK_MB": "96",
                "PART2_FSTYPE": "ext4",
                "LEXCFG_CONF": str(lexcfg),
            },
        )
        # Partition 2 starts at LBA 71680, size = (96 - 36 - 4)*2048 = 114688 sectors
        part2_off = 71680 * 512
        part2_len = 56 * 1024 * 1024

        # 3. Compile Ring-3 userspace for zero-virtio ISO + initrd
        bin_dir = tmpdir / "bins"
        bin_dir.mkdir(parents=True, exist_ok=True)
        for name, src in (
            ("e1000e_drv", "e1000e_drv.c"),
            ("lexinit", "lexinit.c"),
            ("lexfsd", "lexfsd.c"),
        ):
            e2e.run_checked([
                e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra", "-Werror",
                str(e2e.KERNEL_POC / "userspace" / src),
                "-o", str(bin_dir / name),
            ])
        gate60_c = tmpdir / "gate60_probe.c"
        gate60_c.write_text(GATE60_PROBE_C)
        e2e.run_checked([
            e2e.MUSL_GCC, "-static", "-O2", "-Wall", "-Wextra",
            str(gate60_c), "-o", str(bin_dir / "gate60_probe"),
        ])

        iso_root = tmpdir / "iso_root"
        boot_dir = iso_root / "boot"
        boot_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
        shutil.copy2(bin_dir / "lexfsd", boot_dir / "lexfsd.elf")
        shutil.copy2(bin_dir / "lexinit", boot_dir / "lexinit.elf")

        initrd_path = boot_dir / "initrd.tar"
        with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
            add_tar_bytes(tf, "bin/e1000e_drv", (bin_dir / "e1000e_drv").read_bytes(), 0o755)
            add_tar_bytes(tf, "bin/gate60_probe", (bin_dir / "gate60_probe").read_bytes(), 0o755)
            add_tar_bytes(tf, "etc/lexinit.baremetal", b"/bin/gate60_probe\n", 0o644)

        (boot_dir / "limine.conf").write_text(
            "timeout: 0\nserial: yes\n\n"
            "/LexellKernel BareMetal\n"
            "    protocol: limine\n"
            "    kernel_path: boot():/boot/kernel.elf\n"
            "    module_path: boot():/boot/lexfsd.elf\n"
            "    module_cmdline: lexfsd\n"
            "    module_path: boot():/boot/lexinit.elf\n"
            "    module_cmdline: lexinit\n"
            "    module_path: boot():/boot/initrd.tar\n"
            "    module_cmdline: initrd\n"
        )
        iso_path = tmpdir / "bm1.iso"
        e2e.build_limine_iso(iso_root, iso_path)

        # 4. Boot ZERO-VIRTIO QEMU q35 with secondary-bus NVMe (RP1) + IOMMU-fenced e1000e (RP2)
        peer = BareMetalL2Peer()
        cmd = [
            e2e.QEMU,
            "-enable-kvm",
            "-cpu", "host,-kvmclock",
            "-smp", "2",
            "-m", "512M",
            "-rtc", "base=2026-06-15T12:00:00",
            "-machine", "q35,kernel-irqchip=split",
            "-device", "intel-iommu,intremap=on",
            "-serial", "stdio",
            "-no-reboot",
            "-display", "none",
            "-monitor", "none",
            "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
            "-device", "pcie-root-port,id=rp1,slot=1,chassis=1,bus=pcie.0,addr=0x10",
            "-drive", f"file={nvme_img},if=none,id=nv0,format=raw",
            "-device", "nvme,drive=nv0,serial=LEXELLBM1,bus=rp1",
            "-device", "pcie-root-port,id=rp2,slot=2,chassis=2,bus=pcie.0,addr=0x11",
            "-netdev", f"socket,id=e1knet,connect=127.0.0.1:{peer.port}",
            "-device", "e1000e,netdev=e1knet,mac=52:54:00:60:01:01,bus=rp2",
            "-drive", f"file={iso_path},if=none,id=cd0,media=cdrom,readonly=on",
            "-device", "ide-cd,drive=cd0,bootindex=1",
        ]

        t0 = time.monotonic()
        proc = subprocess.Popen(
            cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, bufsize=1,
        )
        log_lines: list[str] = []
        http_ready_ev = threading.Event()

        def reader() -> None:
            assert proc.stdout is not None
            for ln in proc.stdout:
                cl = ln.replace("\r", "")
                log_lines.append(cl)
                if "[gate60] TCP_HTTP_READY" in cl:
                    http_ready_ev.set()

        rthr = threading.Thread(target=reader, daemon=True)
        rthr.start()

        try:
            wait_deadline = time.monotonic() + 30.0
            while not http_ready_ev.wait(timeout=0.2):
                if proc.poll() is not None or time.monotonic() >= wait_deadline:
                    break
            if not http_ready_ev.is_set():
                raise RuntimeError(f"Timed out waiting for [gate60] TCP_HTTP_READY (poll={proc.poll()}):\n" + "".join(log_lines))
            http_resp = peer.http_get_bm1(dport=8080, timeout=5.0)
            if b"HTTP/1.1 200 OK" not in http_resp or b"LEXELL_BM1_E1000E_TCP_OK" not in http_resp:
                raise RuntimeError(f"Invalid HTTP over e1000e bridge: {http_resp!r}\n" + "".join(log_lines))

            rc = proc.wait(timeout=20)
            rthr.join(timeout=5)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            peer.close()

        elapsed = time.monotonic() - t0
        log = "".join(log_lines)
        if rc != 33:
            raise RuntimeError(f"Gate 60 QEMU exited with rc={rc} (expected 33)\n{log}")

        for marker in (
            "[core 0] acpi: madt=1 ",
            " mcfg=1 ecam_mapped=1 dmar=1",
            "[core 0] iommu: vt-d enabled",
            "[core 0] nvme-pci online (",
            "queues=2, msix=1)",
            "[lexinit] provision source=gpt-LEXCFG -> /mnt/etc/lexplex.conf",
            "[lexinit] attached L2 bridge /bin/e1000e_drv (",
            "[gate60] secondary_pci_ok ",
            "[gate60] lexfsd_nvme_ext4_ok=1",
            "[gate60] nvme_batch_and_lexring_ok=1",
            "[gate60] cmos_realtime_year=2026",
            "[gate60] sntp_clock_settime_ok=1",
            "[gate60] e1000e_udp_echo_ok=1",
            "BM1_GATE60_PASS",
            "[core 0] process exited cleanly with status 0",
        ):
            if marker not in log:
                raise RuntimeError(f"Missing marker {marker!r} in Gate 60 log:\n{log}")

        for vln in log.splitlines():
            if ("virtio-blk-pci" in vln.lower() and "not found" not in vln.lower()) or "virtio-net-pci" in vln.lower():
                raise RuntimeError(f"Unexpected VirtIO device in zero-virtio Gate 60: {vln}\n{log}")

        # Verify real L2 Ethernet frames observed on raw socket wire (GARP + SNTP + UDP + TCP)
        if "10.42.0.11" not in peer.garp_ips or "10.42.0.99" not in peer.garp_ips:
            raise RuntimeError(f"Missing GARP IP announcements on L2 wire: {peer.garp_ips}")
        if peer.sntp_replies < 1 or peer.udp_echoes < 1:
            raise RuntimeError(f"Missing wire SNTP ({peer.sntp_replies}) or UDP ({peer.udp_echoes})")

        # Verify 0 leaked physical frames across baseline + NVMe + IOMMU/MMIO tables
        tel_m = re.search(
            r"^\[core 0\] telemetry:\s+ticks=(\d+)\s+syscalls=(\d+)\s+preempts=(\d+)\s+virtio_irqs=(\d+)\s+live_pages=(\d+)\b",
            log,
            re.MULTILINE,
        )
        if not tel_m:
            raise RuntimeError(f"Missing telemetry line in Gate 60 log:\n{log}")
        ticks, syscalls, preempts, virqs, live_pages = (int(x) for x in tel_m.groups())
        if virqs != 0:
            raise RuntimeError(f"Expected virtio_irqs==0 in zero-virtio VM, got {virqs}\n{log}")
        if live_pages < 28 or live_pages > 40:
            raise RuntimeError(f"Unexpected live_pages={live_pages} (frame leak check failed)\n{log}")

        # Extract NVMe ext4 Partition 2 and verify clean host e2fsck -fn exit 0
        part2_img = tmpdir / "part2_verify.ext4"
        with nvme_img.open("rb") as f:
            f.seek(part2_off)
            part2_img.write_bytes(f.read(part2_len))
        e2e.run_checked(["e2fsck", "-fn", str(part2_img)])

        print(
            f"  PASS Gate 60 (Zero-VirtIO Bare-Metal q35 + intel-iommu): "
            f"NVMe(ext4+batch+lexring) + e1000e(--bridge L2 frames={peer.total_rx_frames}, "
            f"garp={sorted(peer.garp_ips)}, sntp={peer.sntp_replies}, udp={peer.udp_echoes}, tcp_http=200 OK) + "
            f"CMOS(2026) + live_pages={live_pages} + e2fsck=0, elapsed={elapsed:.2f}s"
        )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        sys.exit(1)
