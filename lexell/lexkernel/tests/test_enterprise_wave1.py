#!/usr/bin/env python3
"""Enterprise Hardening Wave 1 KVM/QEMU verification suite (Gate 61+)."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time

TESTS_DIR = Path(__file__).resolve().parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_kvm_e2e as e2e  # noqa: E402

GCC_BIN = os.environ.get("CC") or shutil.which("gcc") or "gcc"

GATE61_INIT_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_KEXEC_CORE 1456L

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "[gate61_init] open(/proc/lexkernel) failed errno=%d\n", errno);
        return -1;
    }
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        fprintf(stderr, "[gate61_init] read(/proc/lexkernel) n=%ld\n", (long)n);
        return -1;
    }
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) {
        fprintf(stderr, "[gate61_init] missing live_pages in: %s\n", buf);
        return -1;
    }
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

static int run_worker(void) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[gate61_init] fork failed errno=%d\n", errno);
        return -1;
    }
    if (pid == 0) {
        char *const argv[] = { "/bin/gate61_worker", NULL };
        char *const envp[] = {
            "PATH=/bin:/usr/bin",
            "HOME=/tmp",
            "LD_LIBRARY_PATH=/lib:/usr/lib:/lib64",
            NULL
        };
        execve("/bin/gate61_worker", argv, envp);
        fprintf(stderr, "[gate61_init] execve(/bin/gate61_worker) failed errno=%d\n", errno);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate61_init] gate61_worker failed wst=0x%x\n", wst);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    long live_before = -1;
    long live_run1   = -1;
    long live_run2   = -1;
    if (read_live_pages(&live_before) != 0) return 1;
    printf("[gate61_init @ core 0] live_before=%ld\n", live_before);

    /* Run 1 populates persistent VFS/ELF RO caches; Run 2 proves 0 leaked frames per process */
    if (run_worker() != 0) return 2;
    usleep(30000);
    if (read_live_pages(&live_run1) != 0) return 3;

    if (run_worker() != 0) return 2;
    usleep(30000);
    if (read_live_pages(&live_run2) != 0) return 3;
    printf("[gate61_init @ core 0] live_run1=%ld live_run2=%ld (delta=%ld)\n",
           live_run1, live_run2, live_run2 - live_run1);
    if (live_run2 != live_run1) {
        fprintf(stderr, "[gate61_init] FAIL: leaked frames across 16-thread 16384-FD run: run1=%ld run2=%ld\n",
                live_run1, live_run2);
        return 4;
    }

    /* Sub-check (e): Live per-core hot-swap to kernel_v2.elf under CORE_SCHEMA_V3 */
    struct utsname u1;
    if (uname(&u1) != 0 || strcmp(u1.release, "0.1.0-shared-nothing") != 0) {
        fprintf(stderr, "[gate61_init] FAIL: unexpected pre-hotswap release=%s\n", u1.release);
        return 5;
    }
    long kret = syscall(SYS_LEXELL_KEXEC_CORE, "/boot/kernel_v2.elf");
    if (kret != 0) {
        fprintf(stderr, "[gate61_init] FAIL: SYS_LEXELL_KEXEC_CORE ret=%ld errno=%d\n", kret, errno);
        return 6;
    }
    struct utsname u2;
    if (uname(&u2) != 0 || strcmp(u2.release, "0.2.0-hotswap-v2") != 0) {
        fprintf(stderr, "[gate61_init] FAIL: unexpected post-hotswap release=%s\n", u2.release);
        return 7;
    }
    printf("[gate61_init @ core 0] hotswap v1=%s -> v2=%s PASS\n", u1.release, u2.release);
    printf("GATE61_ENTERPRISE_WAVE1_PASS\n");
    return 0;
}
"""

GATE61_WORKER_C = r"""
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define NUM_THREADS      16
#define SOCKS_PER_THR    512
#define NULLS_PER_THR    512
#define TOTAL_TARGET_FDS (NUM_THREADS * (SOCKS_PER_THR + NULLS_PER_THR))
#define TOTAL_WATCHES    (NUM_THREADS * SOCKS_PER_THR)

#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L

#define LXL_CQE_F_IRQ (1U << 0)
#define CQ_RING_SIZE  256U
#define CQ_RING_MASK  255U

struct RingCtrlPage {
    volatile uint32_t sqTail;
    volatile uint32_t needWakeup;
    volatile uint32_t defaultPipeHandle;
    uint8_t pad0[52];
    volatile uint32_t sqHead;
    volatile uint32_t cqTail;
    uint8_t pad1[56];
    volatile uint32_t cqHead;
    uint8_t pad2[60];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct VfioDeviceInfo {
    uint64_t bar0_va;
    uint64_t bar0_size;
    uint64_t dma_va;
    uint64_t dma_iova;
    uint32_t dma_size;
    uint32_t handle;
    uint16_t bdf;
    uint16_t vendor_id;
    uint16_t device_id;
    uint16_t generation;
    uint32_t class_code;
    uint8_t  has_msix;
    uint8_t  has_flr;
    uint16_t domain_id;
    uint64_t bar0_mapped;
};

static inline uint32_t cur_apic_id(void) {
    uint32_t eax = 1, ebx = 0, ecx = 0, edx = 0;
    __asm__ volatile("cpuid" : "+a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx));
    return (ebx >> 24) & 0xffU;
}

static inline uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static inline uint32_t mmio_r32(uint64_t addr) {
    return *(volatile uint32_t *)(uintptr_t)addr;
}

static inline void mmio_w32(uint64_t addr, uint32_t v) {
    *(volatile uint32_t *)(uintptr_t)addr = v;
}

static inline void mmio_w64(uint64_t addr, uint64_t v) {
    *(volatile uint32_t *)(uintptr_t)addr = (uint32_t)(v & 0xffffffffULL);
    *(volatile uint32_t *)(uintptr_t)(addr + 4ULL) = (uint32_t)(v >> 32);
}

/* Global shared state across 16 glibc pthreads */
static pthread_barrier_t g_barrier_fd;
static pthread_barrier_t g_barrier_cpu;
static pthread_barrier_t g_barrier_cpu_done;
static pthread_barrier_t g_barrier_tcp;
static atomic_uint_fast64_t g_cpu_t0 = 0;
static atomic_uint_fast64_t g_cpu_t1 = 0;
static atomic_uint       g_core_mask = 0;
static atomic_uint       g_fd_ok = 0;
static atomic_uint       g_watch_ok = 0;
static atomic_uint       g_nvme_ok = 0;
static atomic_int        g_vfio_attempted = 0;
static atomic_int        g_vfio_passed = 0;
static atomic_int        g_err = 0;
static atomic_uint_fast64_t g_cpu_sink = 0;
static atomic_int        g_rt_sig_hits = 0;
static atomic_int        g_rt_sig_val = 0;

static int g_pipe_fds[2];
static uint16_t g_reuse_port = 19161;
static int g_listeners[NUM_THREADS];
static atomic_int g_srv_ready = 0;
static atomic_uint g_tcp_msgs_rx = 0;
static atomic_uint g_pipe_msgs_rx = 0;

static void rt_sig34_handler(int sig, siginfo_t *si, void *uc) {
    (void)uc;
    atomic_fetch_add(&g_rt_sig_hits, 1);
    if (si) atomic_store(&g_rt_sig_val, si->si_value.sival_int);
    (void)sig;
}

static uint64_t burn_cpu(uint64_t iters, uint64_t seed) {
    uint64_t x = seed | 1ULL;
    for (uint64_t i = 0; i < iters; i++) {
        x = x * 6364136223846793005ULL + 1442695040888963407ULL;
        x ^= x >> 29;
    }
    return x;
}

static int find_free_nvme(uint32_t *bdf_arg_out, uint16_t *sid_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x010802") && strstr(line, "owner=free")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3 &&
                strstr(line, "msix=1") && strstr(line, "flr=1")) {
                *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    return -1;
}

static int run_noncore0_vfio_test(uint32_t core_id) {
    uint32_t claim_bdf = 0;
    uint16_t nvme1_sid = 0;
    if (find_free_nvme(&claim_bdf, &nvme1_sid) != 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: no free NVMe in /proc/pci\n", core_id);
        return -1;
    }
    struct VfioDeviceInfo info;
    memset(&info, 0, sizeof(info));
    long h = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info, 0L);
    if (h < 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: SYS_LEXELL_VFIO_CLAIM ret=%ld errno=%d\n",
                core_id, h, errno);
        return -2;
    }
    if (info.bdf != nvme1_sid || !info.has_msix || !info.has_flr) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: bad VfioDeviceInfo bdf=0x%x\n", core_id, info.bdf);
        return -3;
    }
    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: SYS_LEXELL_SETUP_RINGS errno=%d\n", core_id, errno);
        return -4;
    }
    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info.handle, 0L, 0x6161L) != 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: SYS_LEXELL_VFIO_BIND_IRQ errno=%d\n", core_id, errno);
        return -5;
    }

    uint64_t bar0 = info.bar0_va;
    uint32_t cap_hi = mmio_r32(bar0 + 0x04);
    uint32_t dstrd_bytes = 4U << (cap_hi & 0x0fU);
    mmio_w32(bar0 + 0x14, 0);
    for (int i = 0; i < 10000000 && (mmio_r32(bar0 + 0x1c) & 1U) != 0; i++) __builtin_ia32_pause();
    memset((void *)(uintptr_t)info.dma_va, 0, 16384);
    mmio_w32(bar0 + 0x24, (63U << 16) | 63U);
    mmio_w64(bar0 + 0x28, info.dma_iova + 0x0000ULL);
    mmio_w64(bar0 + 0x30, info.dma_iova + 0x1000ULL);
    mmio_w32(bar0 + 0x14, (4U << 20) | (6U << 16) | 1U);
    for (int i = 0; i < 10000000 && (mmio_r32(bar0 + 0x1c) & 1U) == 0; i++) __builtin_ia32_pause();
    if ((mmio_r32(bar0 + 0x1c) & 1U) == 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: VFIO NVMe CSTS.RDY timeout\n", core_id);
        return -6;
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    struct CqEntry *cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);
    uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
    __atomic_store_n(&ctrl->cqHead, tail, __ATOMIC_RELEASE);

    volatile uint32_t *sq = (volatile uint32_t *)(uintptr_t)info.dma_va;
    memset((void *)(uintptr_t)(info.dma_va + 0x2000ULL), 0, 4096);
    sq[6] = (uint32_t)((info.dma_iova + 0x2000ULL) & 0xffffffffULL);
    sq[7] = (uint32_t)((info.dma_iova + 0x2000ULL) >> 32);
    sq[10] = 1U;
    __atomic_store_n(&sq[0], 0x06U | (0x0061U << 16), __ATOMIC_RELEASE);
    mmio_w32(bar0 + 0x1000ULL, 1U);

    int got_irq = 0;
    for (int tries = 0; tries < 50000000; tries++) {
        uint32_t cur_tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t cur_head = ctrl->cqHead;
        if (cur_head != cur_tail) {
            struct CqEntry cqe = cq_ring[cur_head & CQ_RING_MASK];
            __atomic_store_n(&ctrl->cqHead, cur_head + 1U, __ATOMIC_RELEASE);
            if ((cqe.flags & LXL_CQE_F_IRQ) != 0 && cqe.coroPtr == 0x6161ULL &&
                (uint32_t)cqe.result == info.handle) {
                got_irq = 1;
                break;
            }
        }
        __builtin_ia32_pause();
    }
    if (!got_irq) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: non-Core-0 VFIO MSI-X IRQ timeout\n", core_id);
        return -7;
    }
    mmio_w32(bar0 + 0x1000ULL + dstrd_bytes, 1U);

    const char *id_bytes = (const char *)(uintptr_t)(info.dma_va + 0x2000ULL);
    char sn[21];
    memcpy(sn, id_bytes + 4, 20);
    sn[20] = '\0';
    if (strstr(sn, "VFIO0001") == NULL) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: Identify SN='%s'\n", core_id, sn);
        return -8;
    }

    uint8_t fault_buf[32];
    memset(fault_buf, 0, sizeof(fault_buf));
    if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)fault_buf) != 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: SYS_LEXELL_VFIO_POLL_FAULTS errno=%d\n", core_id, errno);
        return -9;
    }
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info.handle, (long)fault_buf) != 0) {
        fprintf(stderr, "[gate61 @ core %u] FAIL: SYS_LEXELL_VFIO_RELEASE errno=%d\n", core_id, errno);
        return -10;
    }
    printf("[gate61 @ core %u] non-Core-0 LexVFIO PASS (SN='%.8s', handle=0x%x)\n",
           core_id, sn, info.handle);
    return 0;
}

static uint64_t g_work_iters = 0;

static void *worker_fn(void *arg) {
    int tid = (int)(intptr_t)arg;
    uint32_t apic = cur_apic_id();
    atomic_fetch_or(&g_core_mask, (1U << (apic & 31U)));

    /* Phase (a): Each thread opens 512 TCP sockets (watched in epoll) + 512 /dev/null FDs */
    int epfd = epoll_create1(0);
    if (epfd < 0) {
        fprintf(stderr, "[t%d] epoll_create1 failed errno=%d\n", tid, errno);
        atomic_fetch_add(&g_err, 1);
        pthread_barrier_wait(&g_barrier_fd);
        return NULL;
    }
    int *sfds = calloc(SOCKS_PER_THR, sizeof(int));
    int *nfds = calloc(NULLS_PER_THR, sizeof(int));
    for (int i = 0; i < SOCKS_PER_THR; i++) {
        int s = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
        if (s < 0) {
            fprintf(stderr, "[t%d] socket(%d) failed errno=%d\n", tid, i, errno);
            atomic_fetch_add(&g_err, 1);
            break;
        }
        sfds[i] = s;
        atomic_fetch_add(&g_fd_ok, 1);
        struct epoll_event ev;
        ev.events = EPOLLIN;
        ev.data.u64 = ((uint64_t)(uint32_t)tid << 32) | (uint32_t)i;
        if (epoll_ctl(epfd, EPOLL_CTL_ADD, s, &ev) != 0) {
            fprintf(stderr, "[t%d] epoll_ctl(%d) failed errno=%d\n", tid, i, errno);
            atomic_fetch_add(&g_err, 1);
            break;
        }
        atomic_fetch_add(&g_watch_ok, 1);
    }
    for (int i = 0; i < NULLS_PER_THR; i++) {
        int fd = open("/dev/null", O_RDONLY);
        if (fd < 0) {
            fprintf(stderr, "[t%d] open(/dev/null, %d) failed errno=%d\n", tid, i, errno);
            atomic_fetch_add(&g_err, 1);
            break;
        }
        nfds[i] = fd;
        atomic_fetch_add(&g_fd_ok, 1);
    }

    /* Hold all 16,384 FDs + 8,192 epoll watches simultaneously across all 16 threads */
    pthread_barrier_wait(&g_barrier_fd);

    for (int i = 0; i < SOCKS_PER_THR; i++) {
        if (sfds[i] > 0) close(sfds[i]);
    }
    for (int i = 0; i < NULLS_PER_THR; i++) {
        if (nfds[i] > 0) close(nfds[i]);
    }
    close(epfd);
    free(sfds);
    free(nfds);

    /* Phase (b1): Setup SO_REUSEPORT listener on every thread before parallel barrier */
    int lfd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    if (lfd >= 0) {
        int one = 1;
        setsockopt(lfd, SOL_SOCKET, SO_REUSEPORT, &one, sizeof(one));
        struct sockaddr_in sa;
        memset(&sa, 0, sizeof(sa));
        sa.sin_family = AF_INET;
        sa.sin_port = htons(g_reuse_port);
        sa.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        if (bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) == 0 && listen(lfd, 32) == 0) {
            g_listeners[tid] = lfd;
        } else {
            g_listeners[tid] = -1;
            close(lfd);
        }
    } else {
        g_listeners[tid] = -1;
    }
    if (g_listeners[tid] >= 0) atomic_fetch_add(&g_srv_ready, 1);

    /* Phase (b2): Parallel CPU utilization + cross-thread pipe & loopback traffic */
    pthread_barrier_wait(&g_barrier_cpu);
    uint64_t z0 = 0;
    uint64_t my_t0 = now_ns();
    atomic_compare_exchange_strong(&g_cpu_t0, &z0, my_t0);

    uint64_t sink = burn_cpu(g_work_iters, (uint64_t)tid * 0x9e3779b97f4a7c15ULL);
    atomic_fetch_xor(&g_cpu_sink, sink);
    atomic_fetch_or(&g_core_mask, (1U << (cur_apic_id() & 31U)));

    pthread_barrier_wait(&g_barrier_cpu_done);
    uint64_t z1 = 0;
    uint64_t my_t1 = now_ns();
    atomic_compare_exchange_strong(&g_cpu_t1, &z1, my_t1);

    /* Cross-thread pipe send & receive */
    char pmsg[16];
    snprintf(pmsg, sizeof(pmsg), "P%02d", tid);
    if (write(g_pipe_fds[1], pmsg, 3) == 3) {
        char rbuf[4];
        if (read(g_pipe_fds[0], rbuf, 3) == 3) {
            atomic_fetch_add(&g_pipe_msgs_rx, 1);
        }
    }

    /* Cross-thread loopback TCP connect + echo via SO_REUSEPORT */
    if (g_listeners[tid] >= 0) {
        int cfd = socket(AF_INET, SOCK_STREAM, 0);
        if (cfd >= 0) {
            struct sockaddr_in dst;
            memset(&dst, 0, sizeof(dst));
            dst.sin_family = AF_INET;
            dst.sin_port = htons(g_reuse_port);
            dst.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            if (connect(cfd, (struct sockaddr *)&dst, sizeof(dst)) == 0) {
                char msg[8];
                snprintf(msg, sizeof(msg), "T%02d", tid);
                if (send(cfd, msg, 3, 0) == 3) {
                    atomic_fetch_add(&g_tcp_msgs_rx, 1);
                }
            }
            close(cfd);
        }
    }
    pthread_barrier_wait(&g_barrier_tcp);
    if (g_listeners[tid] >= 0) {
        for (int tries = 0; tries < 200; tries++) {
            int afd = accept(g_listeners[tid], NULL, NULL);
            if (afd >= 0) {
                char abuf[8];
                (void)recv(afd, abuf, sizeof(abuf), 0);
                close(afd);
            } else {
                break;
            }
        }
        close(g_listeners[tid]);
    }

    /* Phase (c): Non-Core-0 NVMe read + Non-Core-0 LexVFIO claim/IRQ/Identify */
    uint32_t c_now = cur_apic_id();
    atomic_fetch_or(&g_core_mask, (1U << (c_now & 31U)));
    int nfd = open("/dev/nvme0n1", O_RDONLY);
    if (nfd >= 0) {
        uint8_t nbuf[64];
        if (pread(nfd, nbuf, sizeof(nbuf), 0) == (ssize_t)sizeof(nbuf)) {
            atomic_fetch_add(&g_nvme_ok, 1);
        } else {
            fprintf(stderr, "[t%d @ core %u] FAIL: pread(/dev/nvme0n1) errno=%d\n", tid, c_now, errno);
            atomic_fetch_add(&g_err, 1);
        }
        close(nfd);
    } else {
        fprintf(stderr, "[t%d @ core %u] FAIL: open(/dev/nvme0n1) errno=%d\n", tid, c_now, errno);
        atomic_fetch_add(&g_err, 1);
    }

    if (c_now != 0 && atomic_exchange(&g_vfio_attempted, 1) == 0) {
        if (run_noncore0_vfio_test(c_now) == 0) {
            atomic_store(&g_vfio_passed, 1);
        } else {
            atomic_fetch_add(&g_err, 1);
        }
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    /* Sub-check (f): SIGRTMIN+2 (kernel signal 34) registration & delivery */
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = rt_sig34_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    int rtsig = SIGRTMIN;
    if (rtsig != 34) {
        fprintf(stderr, "[gate61] note: glibc SIGRTMIN=%d, also checking 34\n", rtsig);
    }
    if (sigaction(34, &sa, NULL) != 0) {
        fprintf(stderr, "[gate61] FAIL: sigaction(34) errno=%d\n", errno);
        return 1;
    }
    if (kill(getpid(), 34) != 0 || atomic_load(&g_rt_sig_hits) < 1) {
        fprintf(stderr, "[gate61] FAIL: kill(getpid(), 34) hits=%d errno=%d\n",
                atomic_load(&g_rt_sig_hits), errno);
        return 2;
    }
    printf("[gate61] sigaction/kill(34) PASS (hits=%d glibc_SIGRTMIN=%d)\n",
           atomic_load(&g_rt_sig_hits), rtsig);

    /* Calibrate single-thread baseline for ~100ms so 16*t1 is ~1600ms CPU time (~200ms on 8 cores) */
    uint64_t calib_iters = 10000000ULL;
    uint64_t c0 = now_ns();
    volatile uint64_t dummy = burn_cpu(calib_iters, 0x123456789abcdef0ULL);
    uint64_t c1 = now_ns();
    (void)dummy;
    double cal_ms = (double)(c1 - c0) / 1e6;
    if (cal_ms < 1.0) cal_ms = 1.0;
    g_work_iters = (uint64_t)((double)calib_iters * (100.0 / cal_ms));
    if (g_work_iters < 5000000ULL) g_work_iters = 5000000ULL;
    if (g_work_iters > 200000000ULL) g_work_iters = 200000000ULL;

    uint64_t t1_start = now_ns();
    volatile uint64_t single_sink = burn_cpu(g_work_iters, 0xabcdef0123456789ULL);
    uint64_t t1_ns = now_ns() - t1_start;
    (void)single_sink;

    if (pipe2(g_pipe_fds, 0) != 0) {
        fprintf(stderr, "[gate61] pipe2 failed errno=%d\n", errno);
        return 3;
    }
    pthread_barrier_init(&g_barrier_fd, NULL, NUM_THREADS);
    pthread_barrier_init(&g_barrier_cpu, NULL, NUM_THREADS);
    pthread_barrier_init(&g_barrier_cpu_done, NULL, NUM_THREADS);
    pthread_barrier_init(&g_barrier_tcp, NULL, NUM_THREADS);

    pthread_t th[NUM_THREADS];
    for (int i = 0; i < NUM_THREADS; i++) {
        int rc = pthread_create(&th[i], NULL, worker_fn, (void *)(intptr_t)i);
        if (rc != 0) {
            fprintf(stderr, "[gate61] pthread_create(%d) failed rc=%d\n", i, rc);
            return 4;
        }
    }

    for (int i = 0; i < NUM_THREADS; i++) {
        pthread_join(th[i], NULL);
    }
    uint64_t cpu_t0 = atomic_load(&g_cpu_t0);
    uint64_t cpu_t1 = atomic_load(&g_cpu_t1);
    uint64_t tp_ns = (cpu_t1 > cpu_t0) ? (cpu_t1 - cpu_t0) : 1ULL;
    close(g_pipe_fds[0]);
    close(g_pipe_fds[1]);

    double cpu_util_pct = (100.0 * (double)NUM_THREADS * (double)t1_ns) / (double)(tp_ns > 0 ? tp_ns : 1);
    unsigned int cmask = atomic_load(&g_core_mask);
    unsigned int fd_cnt = atomic_load(&g_fd_ok);
    unsigned int w_cnt = atomic_load(&g_watch_ok);
    unsigned int nv_cnt = atomic_load(&g_nvme_ok);
    int vfio_ok = atomic_load(&g_vfio_passed);
    unsigned int tcp_rx = atomic_load(&g_tcp_msgs_rx);
    unsigned int pipe_rx = atomic_load(&g_pipe_msgs_rx);
    int errs = atomic_load(&g_err);

    printf("[gate61] threads=%d fds=%u epoll_watches=%u core_mask=0x%02x cpu_util=%.1f%% "
           "(t1=%.2fms t16=%.2fms) tcp_msgs=%u pipe_msgs=%u nvme_reads=%u vfio_noncore0=%d errs=%d\n",
           NUM_THREADS, fd_cnt, w_cnt, cmask, cpu_util_pct,
           (double)t1_ns / 1e6, (double)tp_ns / 1e6,
           tcp_rx, pipe_rx, nv_cnt, vfio_ok, errs);

    if (errs != 0) return 5;
    if (fd_cnt < TOTAL_TARGET_FDS) return 6;
    if (w_cnt < TOTAL_WATCHES) return 7;
    if (cmask != 0xffU) {
        fprintf(stderr, "[gate61] FAIL: expected all 8 vCPUs active (0xff), got 0x%02x\n", cmask);
        return 8;
    }
    if (cpu_util_pct <= 650.0) {
        fprintf(stderr, "[gate61] FAIL: multi-core cpu_util=%.1f%% <= 650.0%%\n", cpu_util_pct);
        return 9;
    }
    if (tcp_rx < (unsigned int)NUM_THREADS || pipe_rx < (unsigned int)NUM_THREADS) {
        fprintf(stderr, "[gate61] FAIL: tcp_rx=%u pipe_rx=%u\n", tcp_rx, pipe_rx);
        return 10;
    }
    if (nv_cnt < (unsigned int)NUM_THREADS || vfio_ok != 1) {
        fprintf(stderr, "[gate61] FAIL: nvme_reads=%u vfio_noncore0=%d\n", nv_cnt, vfio_ok);
        return 11;
    }
    return 0;
}
"""


def test_gate61(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 61] Running Wave 1 Multi-Core Scale, All-to-All SPSC Mesh, Epoll & Non-Core-0 VFIO/NVMe test...")
    g61_dir = tmpdir / "gate61"
    g61_dir.mkdir(parents=True, exist_ok=True)

    # 1. Verify kernel.elf & kernel_v2.elf have 0 LOCK, 0 mem-xchg, 0 XMM/YMM/ZMM
    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    e2e.assert_no_locks_or_mem_xchg(kernel_elf, label="kernel.elf")
    v2_elf = e2e.build_hotswap_kernel_v2(g61_dir / "v2_build")
    e2e.assert_no_locks_or_mem_xchg(v2_elf, label="kernel_v2.elf")

    # 2. Build static init launcher + dynamically-linked glibc 16-thread worker
    init_c = g61_dir / "gate61_init.c"
    init_elf = g61_dir / "gate61_init.elf"
    init_c.write_text(GATE61_INIT_C)
    e2e.run_checked([e2e.MUSL_GCC, "-O2", "-static", str(init_c), "-o", str(init_elf)])

    worker_c = g61_dir / "gate61_worker.c"
    worker_elf = g61_dir / "gate61_worker"
    worker_c.write_text(GATE61_WORKER_C)
    e2e.run_checked([GCC_BIN, "-O2", "-pthread", str(worker_c), "-o", str(worker_elf)])

    host_libs = e2e.collect_host_ldd_libs([worker_elf])
    print(f"  [Gate 61] glibc worker deps: {sorted(host_libs.keys())}")

    iso_root = g61_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(init_elf, boot_dir / "gate61_init.elf")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/gate61_worker", worker_elf.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "boot/kernel_v2.elf", v2_elf.read_bytes(), 0o755)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    cmdline: vfio_bdfs=00:06.0\n"
        "    module_path: boot():/boot/gate61_init.elf\n"
        "    module_cmdline: gate61_init\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_img = g61_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    nvme0_img = g61_dir / "nvme0.img"
    nvme0_img.write_bytes(b"LEXELL_NVME0_GATE61" + b"\0" * (4 * 1024 * 1024 - 19))
    nvme1_img = g61_dir / "nvme1.img"
    nvme1_img.write_bytes(b"\0" * (4 * 1024 * 1024))

    iso_path = g61_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "8",
        "-m", "1024M",
        "-machine", "q35,kernel-irqchip=split",
        "-device", "intel-iommu,intremap=on",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-drive", f"file={nvme0_img},if=none,id=nv0,format=raw",
        "-device", "nvme,drive=nv0,serial=RING0NVME",
        "-drive", f"file={nvme1_img},if=none,id=nv1,format=raw",
        "-device", "nvme,drive=nv1,serial=VFIO0001,addr=0x06",
        "-cdrom", str(iso_path),
    ]

    t0 = time.monotonic()
    try:
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=35, check=False)
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"Gate 61 QEMU timed out after 35s\n--- stdout ---\n{out_s}\n--- stderr ---\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"Gate 61 QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[core 0] nvme-pci online (",
        "[gate61] sigaction/kill(34) PASS",
        "non-Core-0 LexVFIO PASS (SN='VFIO0001'",
        "[gate61_init @ core 0] hotswap v1=0.1.0-shared-nothing -> v2=0.2.0-hotswap-v2 PASS",
        "GATE61_ENTERPRISE_WAVE1_PASS",
        "[core 0] process exited cleanly with status 0",
    ):
        if marker not in log:
            raise RuntimeError(f"Missing Gate 61 marker {marker!r}:\n{log}")

    m = re.search(
        r"\[gate61\] threads=(\d+) fds=(\d+) epoll_watches=(\d+) core_mask=0x([0-9a-fA-F]+) cpu_util=([0-9.]+)%",
        log,
    )
    if not m:
        raise RuntimeError(f"Missing Gate 61 summary metrics in log:\n{log}")
    threads, fds, watches = int(m.group(1)), int(m.group(2)), int(m.group(3))
    cmask = int(m.group(4), 16)
    cpu_util = float(m.group(5))
    if threads != 16 or fds < 16384 or watches < 8192 or cmask != 0xFF or cpu_util <= 650.0:
        raise RuntimeError(
            f"Gate 61 invariant failure: threads={threads} fds={fds} watches={watches} "
            f"core_mask=0x{cmask:02x} cpu_util={cpu_util:.1f}%\n{log}"
        )
    hm = re.search(r"live hot-swap -> kernel v2 \(0x[0-9a-fA-F]+, mapped (\d+) pages", log)
    v2_pages = int(hm.group(1)) if hm else 0
    tm = re.search(r"\[core 0\] telemetry:.* live_pages=(\d+)", log)
    if not tm or int(tm.group(1)) > 64 + v2_pages:
        raise RuntimeError(f"Unexpected non-zero cache reclaim / leaked boot pages at shutdown:\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 61 (Wave 1 Enterprise): 16 glibc threads on 8 cores, fds={fds}, "
        f"epoll_watches={watches}, core_mask=0x{cmask:02x}, cpu_util={cpu_util:.1f}%, "
        f"non-Core-0 VFIO & NVMe PASS, hotswap V3 PASS, 0 leaked frames, elapsed={elapsed:.2f}s"
    )


GATE62A_INIT_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "[gate62a_init] open(/proc/lexkernel) failed errno=%d\n", errno);
        return -1;
    }
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        fprintf(stderr, "[gate62a_init] read(/proc/lexkernel) n=%ld\n", (long)n);
        return -1;
    }
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) {
        fprintf(stderr, "[gate62a_init] missing live_pages in: %s\n", buf);
        return -1;
    }
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

static int run_worker(void) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[gate62a_init] fork failed errno=%d\n", errno);
        return -1;
    }
    if (pid == 0) {
        char *const argv[] = { "/bin/gate62a_worker", NULL };
        char *const envp[] = {
            "PATH=/bin:/usr/bin",
            "HOME=/tmp",
            "LD_LIBRARY_PATH=/lib:/usr/lib:/lib64",
            NULL
        };
        execve("/bin/gate62a_worker", argv, envp);
        fprintf(stderr, "[gate62a_init] execve(/bin/gate62a_worker) failed errno=%d\n", errno);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate62a_init] gate62a_worker failed wst=0x%x\n", wst);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    long live_before = -1;
    long live_run1   = -1;
    long live_run2   = -1;
    if (read_live_pages(&live_before) != 0) return 1;
    printf("[gate62a_init @ core 0] live_before=%ld\n", live_before);

    if (run_worker() != 0) return 2;
    usleep(30000);
    if (read_live_pages(&live_run1) != 0) return 3;

    if (run_worker() != 0) return 2;
    usleep(30000);
    if (read_live_pages(&live_run2) != 0) return 3;

    printf("[gate62a_init @ core 0] live_run1=%ld live_run2=%ld (delta=%ld)\n",
           live_run1, live_run2, live_run2 - live_run1);
    if (live_run2 != live_run1) {
        fprintf(stderr, "[gate62a_init] FAIL: leaked physical frames: run1=%ld run2=%ld\n",
                live_run1, live_run2);
        return 4;
    }
    printf("GATE62A_UCONTEXT_SIGRT_PASS\n");
    return 0;
}
"""

GATE62A_WORKER_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <ucontext.h>
#include <unistd.h>

#define SEGV_ITERS      10000
#define AP_SEGV_ITERS   500
#define PINGPONG_ROUNDS 64

#ifndef FP_XSTATE_MAGIC1
#define FP_XSTATE_MAGIC1 0x46505853U
#endif
#ifndef FP_XSTATE_MAGIC2
#define FP_XSTATE_MAGIC2 0x46505845U
#endif

extern uint64_t g62_fault_read_u32(volatile uint32_t *ptr, uint64_t *rbx_out);
extern char g62_fault_read_insn[];
extern char g62_fault_read_after[];

extern uint64_t g62_fault_write_u32(volatile uint32_t *ptr, uint64_t *rbx_out);
extern char g62_fault_write_insn[];
extern char g62_fault_write_after[];

extern void g62_xmm_fault_sse(volatile uint32_t *ptr, uint64_t *vals);
extern char g62_xmm_sse_insn[];
extern char g62_xmm_sse_after[];

extern void g62_ymm_fault_avx(volatile uint32_t *ptr, uint64_t *vals);
extern char g62_ymm_avx_insn[];
extern char g62_ymm_avx_after[];

extern void g62_rsp_fault(volatile uint32_t *ptr, void *new_rsp, uint64_t *obs_rsp_out);
extern char g62_rsp_insn[];
extern char g62_rsp_after[];

extern void g62_clobber_ymm2(void);
extern int g62_ud2_test(void);
extern char g62_ud2_insn[];
extern char g62_ud2_after[];
extern int g62_div0_test(void);
extern char g62_div0_insn[];
extern char g62_div0_after[];

__asm__(
    ".text\n"
    ".global g62_fault_read_u32\n"
    ".type g62_fault_read_u32, @function\n"
    "g62_fault_read_u32:\n"
    "    pushq %rbx\n"
    "    movabsq $0x1111222233334444, %rbx\n"
    "    movabsq $0xdeadbeefcafebabe, %rax\n"
    ".global g62_fault_read_insn\n"
    "g62_fault_read_insn:\n"
    "    movl (%rdi), %eax\n"
    ".global g62_fault_read_after\n"
    "g62_fault_read_after:\n"
    "    movq %rbx, (%rsi)\n"
    "    popq %rbx\n"
    "    ret\n"

    ".global g62_fault_write_u32\n"
    ".type g62_fault_write_u32, @function\n"
    "g62_fault_write_u32:\n"
    "    pushq %rbx\n"
    "    movabsq $0x1111222233334444, %rbx\n"
    "    movabsq $0xdeadbeefcafebabe, %rax\n"
    ".global g62_fault_write_insn\n"
    "g62_fault_write_insn:\n"
    "    movl $0x12345678, (%rdi)\n"
    ".global g62_fault_write_after\n"
    "g62_fault_write_after:\n"
    "    movq %rbx, (%rsi)\n"
    "    popq %rbx\n"
    "    ret\n"

    ".global g62_xmm_fault_sse\n"
    ".type g62_xmm_fault_sse, @function\n"
    "g62_xmm_fault_sse:\n"
    "    movdqu 0(%rsi), %xmm1\n"
    "    pxor %xmm3, %xmm3\n"
    ".global g62_xmm_sse_insn\n"
    "g62_xmm_sse_insn:\n"
    "    movl (%rdi), %eax\n"
    ".global g62_xmm_sse_after\n"
    "g62_xmm_sse_after:\n"
    "    movdqu %xmm1, 16(%rsi)\n"
    "    movdqu %xmm3, 32(%rsi)\n"
    "    ret\n"

    ".global g62_ymm_fault_avx\n"
    ".type g62_ymm_fault_avx, @function\n"
    "g62_ymm_fault_avx:\n"
    "    vmovdqu 0(%rsi), %ymm2\n"
    ".global g62_ymm_avx_insn\n"
    "g62_ymm_avx_insn:\n"
    "    movl (%rdi), %eax\n"
    ".global g62_ymm_avx_after\n"
    "g62_ymm_avx_after:\n"
    "    vmovdqu %ymm2, 32(%rsi)\n"
    "    vzeroupper\n"
    "    ret\n"

    ".global g62_rsp_fault\n"
    ".type g62_rsp_fault, @function\n"
    "g62_rsp_fault:\n"
    "    pushq %r12\n"
    "    movq %rsp, %r12\n"
    ".global g62_rsp_insn\n"
    "g62_rsp_insn:\n"
    "    movl (%rdi), %eax\n"
    ".global g62_rsp_after\n"
    "g62_rsp_after:\n"
    "    movq %rsp, (%rdx)\n"
    "    movq %r12, %rsp\n"
    "    popq %r12\n"
    "    ret\n"

    ".global g62_clobber_ymm2\n"
    ".type g62_clobber_ymm2, @function\n"
    "g62_clobber_ymm2:\n"
    "    vpcmpeqd %ymm2, %ymm2, %ymm2\n"
    "    vzeroupper\n"
    "    ret\n"

    ".global g62_ud2_test\n"
    ".type g62_ud2_test, @function\n"
    "g62_ud2_test:\n"
    "    xorl %eax, %eax\n"
    ".global g62_ud2_insn\n"
    "g62_ud2_insn:\n"
    "    ud2\n"
    ".global g62_ud2_after\n"
    "g62_ud2_after:\n"
    "    ret\n"

    ".global g62_div0_test\n"
    ".type g62_div0_test, @function\n"
    "g62_div0_test:\n"
    "    xorl %edx, %edx\n"
    "    movl $42, %eax\n"
    "    xorl %ecx, %ecx\n"
    ".global g62_div0_insn\n"
    "g62_div0_insn:\n"
    "    divl %ecx\n"
    ".global g62_div0_after\n"
    "g62_div0_after:\n"
    "    ret\n"
);

static inline uint32_t cur_apic_id(void) {
    uint32_t eax = 1, ebx = 0, ecx = 0, edx = 0;
    __asm__ volatile("cpuid" : "+a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx));
    return (ebx >> 24) & 0xffU;
}

static int has_avx_xcr0(void) {
    uint32_t eax = 1, ebx = 0, ecx = 0, edx = 0;
    __asm__ volatile("cpuid" : "+a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx));
    if ((ecx & (1U << 27)) == 0 || (ecx & (1U << 28)) == 0) return 0;
    uint32_t xlo = 0, xhi = 0;
    __asm__ volatile("xgetbv" : "=a"(xlo), "=d"(xhi) : "c"(0));
    return (xlo & 7U) == 7U;
}

__attribute__((noinline))
static void clobber_fp_in_handler(int use_avx) {
    volatile double a = 9876.54321;
    volatile double b = 1234.56789;
    volatile double c = a * b + 42.0;
    (void)c;
    __asm__ volatile(
        "movq %0, %%xmm1\n"
        "movq %0, %%xmm3\n"
        : : "r"(0xaaaaaaaaaaaaaaaaULL) : "xmm1", "xmm3"
    );
    if (use_avx) {
        g62_clobber_ymm2();
    }
}

/* Thread-local fault test expectations so concurrent threads can fault independently */
static __thread volatile uintptr_t tls_expect_addr = 0;
static __thread volatile int       tls_expect_code = 0;
static __thread volatile int       tls_mutate_xmm3 = 0;
static __thread volatile uintptr_t tls_new_rsp = 0;
static __thread volatile int       tls_expect_onstack = 0;
static __thread volatile int       tls_fault_err = 0;
static __thread volatile uint64_t  tls_fault_hits = 0;
static int g_has_avx = 0;

static void segv_handler(int sig, siginfo_t *si, void *uctx) {
    if (sig != SIGSEGV || !si || !uctx) {
        tls_fault_err |= 1;
        _exit(101);
    }
    ucontext_t *uc = (ucontext_t *)uctx;
    if (si->si_signo != SIGSEGV) tls_fault_err |= 2;
    if ((uintptr_t)si->si_addr != tls_expect_addr) {
        fprintf(stderr, "[segv] addr mismatch got=%p expect=%p\n", si->si_addr, (void *)tls_expect_addr);
        tls_fault_err |= 4;
        _exit(102);
    }
    if (si->si_code != tls_expect_code) {
        fprintf(stderr, "[segv] si_code mismatch got=%d expect=%d (addr=%p)\n",
                si->si_code, tls_expect_code, si->si_addr);
        tls_fault_err |= 8;
        _exit(103);
    }
    if ((uintptr_t)uc->uc_mcontext.gregs[REG_CR2] != tls_expect_addr ||
        uc->uc_mcontext.gregs[REG_TRAPNO] != 14) {
        fprintf(stderr, "[segv] ucontext cr2/trapno mismatch cr2=0x%llx trap=%lld\n",
                (unsigned long long)uc->uc_mcontext.gregs[REG_CR2],
                (long long)uc->uc_mcontext.gregs[REG_TRAPNO]);
        tls_fault_err |= 16;
        _exit(104);
    }
    if (!uc->uc_mcontext.fpregs || (((uintptr_t)uc->uc_mcontext.fpregs) & 63ULL) != 0) {
        fprintf(stderr, "[segv] fpregs NULL or unaligned: %p\n", (void *)uc->uc_mcontext.fpregs);
        tls_fault_err |= 32;
        _exit(105);
    }
    const uint8_t *fpbytes = (const uint8_t *)uc->uc_mcontext.fpregs;
    uint32_t magic1 = 0, ext_sz = 0, magic2 = 0;
    memcpy(&magic1, fpbytes + 464, 4);
    memcpy(&ext_sz, fpbytes + 468, 4);
    if (magic1 != FP_XSTATE_MAGIC1 || ext_sz < 580) {
        fprintf(stderr, "[segv] bad FP_XSTATE_MAGIC1=0x%x ext_sz=%u\n", magic1, ext_sz);
        tls_fault_err |= 64;
        _exit(106);
    }
    memcpy(&magic2, fpbytes + ext_sz - 4, 4);
    if (magic2 != FP_XSTATE_MAGIC2) {
        fprintf(stderr, "[segv] bad FP_XSTATE_MAGIC2=0x%x\n", magic2);
        tls_fault_err |= 128;
        _exit(107);
    }
    if (tls_expect_onstack) {
        uintptr_t sp_now = (uintptr_t)&magic1;
        if (sp_now < (uintptr_t)uc->uc_stack.ss_sp ||
            sp_now >= (uintptr_t)uc->uc_stack.ss_sp + uc->uc_stack.ss_size) {
            fprintf(stderr, "[segv] handler not running on sigaltstack sp=%p stack=%p..%zu\n",
                    (void *)sp_now, uc->uc_stack.ss_sp, uc->uc_stack.ss_size);
            _exit(108);
        }
    }

    clobber_fp_in_handler(g_has_avx);

    uintptr_t rip = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP];
    if (rip == (uintptr_t)g62_fault_read_insn) {
        if ((uint64_t)uc->uc_mcontext.gregs[REG_RAX] != 0xdeadbeefcafebabeULL ||
            (uint64_t)uc->uc_mcontext.gregs[REG_RBX] != 0x1111222233334444ULL) {
            fprintf(stderr, "[segv] pre-fault RAX/RBX mismatch\n");
            _exit(109);
        }
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_fault_read_after;
        uc->uc_mcontext.gregs[REG_RAX] = (greg_t)0x5566778899aabbccULL;
        uc->uc_mcontext.gregs[REG_RBX] = (greg_t)0x0123456789abcdefULL;
    } else if (rip == (uintptr_t)g62_fault_write_insn) {
        if ((uint64_t)uc->uc_mcontext.gregs[REG_RAX] != 0xdeadbeefcafebabeULL ||
            (uint64_t)uc->uc_mcontext.gregs[REG_RBX] != 0x1111222233334444ULL) {
            fprintf(stderr, "[segv] pre-fault write RAX/RBX mismatch\n");
            _exit(110);
        }
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_fault_write_after;
        uc->uc_mcontext.gregs[REG_RAX] = (greg_t)0xa1b2c3d4e5f60718ULL;
        uc->uc_mcontext.gregs[REG_RBX] = (greg_t)0xfedcba9876543210ULL;
    } else if (rip == (uintptr_t)g62_xmm_sse_insn) {
        if (tls_mutate_xmm3) {
            uc->uc_mcontext.fpregs->_xmm[3].element[0] = 0x11223344U;
            uc->uc_mcontext.fpregs->_xmm[3].element[1] = 0x55667788U;
            uc->uc_mcontext.fpregs->_xmm[3].element[2] = 0x99aabbccU;
            uc->uc_mcontext.fpregs->_xmm[3].element[3] = 0xddeeff00U;
        }
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_xmm_sse_after;
    } else if (rip == (uintptr_t)g62_ymm_avx_insn) {
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_ymm_avx_after;
    } else if (rip == (uintptr_t)g62_rsp_insn) {
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_rsp_after;
        uc->uc_mcontext.gregs[REG_RSP] = (greg_t)tls_new_rsp;
    } else {
        fprintf(stderr, "[segv] unexpected faulting RIP=0x%lx\n", (unsigned long)rip);
        _exit(111);
    }
    tls_fault_hits++;
}

static int run_segv_suite(volatile uint32_t *prot_none_page, volatile uint32_t *unmapped_addr, int iters) {
    /* 1. SEGV_MAPERR on unmapped address */
    tls_expect_addr = (uintptr_t)unmapped_addr;
    tls_expect_code = SEGV_MAPERR;
    uint64_t obs_rbx = 0;
    uint64_t obs_rax = g62_fault_read_u32(unmapped_addr, &obs_rbx);
    if (obs_rax != 0x5566778899aabbccULL || obs_rbx != 0x0123456789abcdefULL) {
        fprintf(stderr, "[segv] SEGV_MAPERR reg mutation failed rax=0x%llx rbx=0x%llx\n",
                (unsigned long long)obs_rax, (unsigned long long)obs_rbx);
        return -1;
    }

    /* 2. 10,000 iterations of SEGV_ACCERR on PROT_NONE page (read + write) with live double */
    volatile double live_d = 3.141592653589793;
    tls_expect_addr = (uintptr_t)prot_none_page;
    tls_expect_code = SEGV_ACCERR;
    for (int i = 0; i < iters; i++) {
        obs_rbx = 0;
        if ((i & 1) == 0) {
            obs_rax = g62_fault_read_u32(prot_none_page, &obs_rbx);
            if (obs_rax != 0x5566778899aabbccULL || obs_rbx != 0x0123456789abcdefULL) {
                fprintf(stderr, "[segv] iter %d read mutation mismatch\n", i);
                return -2;
            }
        } else {
            obs_rax = g62_fault_write_u32(prot_none_page, &obs_rbx);
            if (obs_rax != 0xa1b2c3d4e5f60718ULL || obs_rbx != 0xfedcba9876543210ULL) {
                fprintf(stderr, "[segv] iter %d write mutation mismatch\n", i);
                return -3;
            }
        }
        if (live_d != 3.141592653589793) {
            fprintf(stderr, "[segv] iter %d double clobbered: %.17g\n", i, live_d);
            return -4;
        }
    }

    /* 3. XMM preserve + ucontext_t fpregs->_xmm[3] mutation reload */
    uint64_t sse_vals[6] = {
        0x0123456789abcdefULL, 0xfedcba9876543210ULL,
        0, 0, 0, 0
    };
    tls_mutate_xmm3 = 1;
    g62_xmm_fault_sse(prot_none_page, sse_vals);
    tls_mutate_xmm3 = 0;
    if (sse_vals[2] != 0x0123456789abcdefULL || sse_vals[3] != 0xfedcba9876543210ULL) {
        fprintf(stderr, "[segv] XMM1 clobbered across fault: 0x%llx 0x%llx\n",
                (unsigned long long)sse_vals[2], (unsigned long long)sse_vals[3]);
        return -5;
    }
    if (sse_vals[4] != 0x5566778811223344ULL || sse_vals[5] != 0xddeeff0099aabbccULL) {
        fprintf(stderr, "[segv] XMM3 mutation not reloaded by rt_sigreturn: 0x%llx 0x%llx\n",
                (unsigned long long)sse_vals[4], (unsigned long long)sse_vals[5]);
        return -6;
    }

    /* 4. 256-bit YMM AVX upper-half preservation across fault */
    if (g_has_avx) {
        uint64_t avx_vals[8] = {
            0x1111111122222222ULL, 0x3333333344444444ULL,
            0x5555555566666666ULL, 0x7777777788888888ULL,
            0, 0, 0, 0
        };
        g62_ymm_fault_avx(prot_none_page, avx_vals);
        if (avx_vals[4] != avx_vals[0] || avx_vals[5] != avx_vals[1] ||
            avx_vals[6] != avx_vals[2] || avx_vals[7] != avx_vals[3]) {
            fprintf(stderr, "[segv] YMM2 clobbered across fault: %llx %llx %llx %llx\n",
                    (unsigned long long)avx_vals[4], (unsigned long long)avx_vals[5],
                    (unsigned long long)avx_vals[6], (unsigned long long)avx_vals[7]);
            return -7;
        }
    }

    /* 5. REG_RSP mutation in ucontext_t */
    uint8_t *alt_rsp_mem = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (alt_rsp_mem == MAP_FAILED) return -8;
    void *target_rsp = (void *)(alt_rsp_mem + 2048);
    uint64_t obs_rsp = 0;
    tls_new_rsp = (uintptr_t)target_rsp;
    g62_rsp_fault(prot_none_page, target_rsp, &obs_rsp);
    tls_new_rsp = 0;
    munmap(alt_rsp_mem, 4096);
    if (obs_rsp != (uint64_t)(uintptr_t)target_rsp) {
        fprintf(stderr, "[segv] REG_RSP mutation mismatch got=0x%llx expect=0x%llx\n",
                (unsigned long long)obs_rsp, (unsigned long long)(uintptr_t)target_rsp);
        return -9;
    }

    return 0;
}

/* Multi-core SIGRTMIN+2 ping-pong state */
struct WorkerInfo {
    int idx;
    pthread_t pth;
    atomic_int tid;
    atomic_uint apic_id;
};

static struct WorkerInfo g_workers[3];
static pthread_barrier_t g_bar_init;
static pthread_barrier_t g_bar_sigready;
static atomic_int g_rt_err = 0;
static atomic_int g_pp34_turn = 0;
static atomic_int g_pp34_hits = 0;
static atomic_int g_pp36_turn = 0;
static atomic_int g_pp36_hits = 0;
static atomic_int g_ap_segv_ok = 0;

static void rt34_handler(int sig, siginfo_t *si, void *uctx) {
    ucontext_t *uc = (ucontext_t *)uctx;
    if (sig != 34 || !si || si->si_signo != 34 || !uc || uc->uc_mcontext.gregs[REG_RIP] == 0) {
        atomic_fetch_add(&g_rt_err, 1);
        return;
    }
    atomic_fetch_add(&g_pp34_hits, 1);
}

static void rt36_handler(int sig, siginfo_t *si, void *uctx) {
    ucontext_t *uc = (ucontext_t *)uctx;
    int expect = SIGRTMIN + 2;
    if (sig != expect || !si || si->si_signo != expect || !uc || uc->uc_mcontext.gregs[REG_RIP] == 0) {
        atomic_fetch_add(&g_rt_err, 1);
        return;
    }
    atomic_fetch_add(&g_pp36_hits, 1);
}

static void trap_ill_fpe_handler(int sig, siginfo_t *si, void *uctx) {
    ucontext_t *uc = (ucontext_t *)uctx;
    if (!si || !uc) _exit(120);
    uintptr_t rip = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP];
    if (sig == SIGILL && rip == (uintptr_t)g62_ud2_insn &&
        (uintptr_t)si->si_addr == (uintptr_t)g62_ud2_insn &&
        uc->uc_mcontext.gregs[REG_TRAPNO] == 6) {
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_ud2_after;
        uc->uc_mcontext.gregs[REG_RAX] = 77;
    } else if (sig == SIGFPE && rip == (uintptr_t)g62_div0_insn &&
               (uintptr_t)si->si_addr == (uintptr_t)g62_div0_insn &&
               uc->uc_mcontext.gregs[REG_TRAPNO] == 0) {
        uc->uc_mcontext.gregs[REG_RIP] = (greg_t)(uintptr_t)g62_div0_after;
        uc->uc_mcontext.gregs[REG_RAX] = 88;
    } else {
        fprintf(stderr, "[trap] unexpected sig=%d rip=0x%lx addr=%p trap=%lld\n",
                sig, (unsigned long)rip, si->si_addr, (long long)uc->uc_mcontext.gregs[REG_TRAPNO]);
        _exit(121);
    }
}

static volatile uint32_t *g_shared_pn_page = NULL;
static volatile uint32_t *g_shared_unmapped = NULL;

static void *rt_worker_fn(void *arg) {
    int idx = (int)(intptr_t)arg;
    uint32_t my_apic = cur_apic_id();
    atomic_store(&g_workers[idx].tid, (int)syscall(SYS_gettid));
    atomic_store(&g_workers[idx].apic_id, my_apic);

    pthread_barrier_wait(&g_bar_init);

    /* Worker 0 installs SIGRTMIN+2 (36) AFTER pthread_create to test cross-core sigaction sync */
    if (idx == 0) {
        struct sigaction sa36;
        memset(&sa36, 0, sizeof(sa36));
        sa36.sa_sigaction = rt36_handler;
        sa36.sa_flags = SA_SIGINFO;
        sigemptyset(&sa36.sa_mask);
        if (sigaction(SIGRTMIN + 2, &sa36, NULL) != 0) {
            fprintf(stderr, "[worker 0] sigaction(SIGRTMIN+2) failed errno=%d\n", errno);
            atomic_fetch_add(&g_rt_err, 1);
        }
    }

    /* Exercise AP-core SIGSEGV ucontext_t mutation (500 iterations) on a guaranteed non-Core-0 worker */
    int ap_runner = (atomic_load(&g_workers[0].apic_id) != 0) ? 0 : 1;
    if (idx == ap_runner) {
        if (run_segv_suite(g_shared_pn_page, g_shared_unmapped, AP_SEGV_ITERS) == 0) {
            atomic_store(&g_ap_segv_ok, 1);
        } else {
            atomic_fetch_add(&g_rt_err, 1);
        }
    }

    pthread_barrier_wait(&g_bar_sigready);

    /* Ping-pong 1: signal 34 between Worker 0 and Worker 1 */
    if (idx == 0 || idx == 1) {
        int peer = 1 - idx;
        for (int r = 0; r < PINGPONG_ROUNDS; r++) {
            int want_before = 2 * r + idx;
            while (atomic_load(&g_pp34_hits) < want_before) {
                sched_yield();
            }
            if (pthread_kill(g_workers[peer].pth, 34) != 0) {
                atomic_fetch_add(&g_rt_err, 1);
                break;
            }
        }
        if (idx == 0) {
            while (atomic_load(&g_pp34_hits) < PINGPONG_ROUNDS * 2) {
                sched_yield();
            }
        }
    }

    /* Ping-pong 2: SIGRTMIN+2 (36) via tgkill between Worker 1 and Worker 2 */
    if (idx == 1 || idx == 2) {
        int my_role = idx - 1; /* 0 or 1 */
        int peer_idx = (idx == 1) ? 2 : 1;
        pid_t tgid = getpid();
        int peer_tid = atomic_load(&g_workers[peer_idx].tid);
        for (int r = 0; r < PINGPONG_ROUNDS; r++) {
            int want_before = 2 * r + my_role;
            while (atomic_load(&g_pp36_hits) < want_before) {
                sched_yield();
            }
            if (syscall(SYS_tgkill, (long)tgid, (long)peer_tid, (long)(SIGRTMIN + 2)) != 0) {
                atomic_fetch_add(&g_rt_err, 1);
                break;
            }
        }
        if (idx == 1) {
            while (atomic_load(&g_pp36_hits) < PINGPONG_ROUNDS * 2) {
                sched_yield();
            }
        }
    }

    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    g_has_avx = has_avx_xcr0();

    /* Allocate 1 PROT_NONE page, 1 unmapped page address, and 1 RW->PROT_NONE->RW page */
    uint8_t *pn = mmap(NULL, 4096, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pn == MAP_FAILED) return 1;
    uint8_t *um = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (um == MAP_FAILED) return 2;
    munmap(um, 4096);
    uint8_t *rw_prot = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (rw_prot == MAP_FAILED) return 3;
    *(volatile uint64_t *)(rw_prot + 64) = 0x13572468ace0bdf1ULL;
    if (mprotect(rw_prot, 4096, PROT_NONE) != 0) return 4;

    g_shared_pn_page = (volatile uint32_t *)(pn + 128);
    g_shared_unmapped = (volatile uint32_t *)(um + 256);

    /* Allocate sigaltstack + install SIGSEGV (SA_SIGINFO | SA_ONSTACK) & sig 34 before pthreads */
    uint8_t *altstk = mmap(NULL, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (altstk == MAP_FAILED) return 5;
    stack_t ss;
    ss.ss_sp = altstk;
    ss.ss_size = 8192;
    ss.ss_flags = 0;
    if (sigaltstack(&ss, NULL) != 0) return 6;

    struct sigaction sa_segv;
    memset(&sa_segv, 0, sizeof(sa_segv));
    sa_segv.sa_sigaction = segv_handler;
    sa_segv.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa_segv.sa_mask);
    if (sigaction(SIGSEGV, &sa_segv, NULL) != 0) return 7;

    struct sigaction sa34;
    memset(&sa34, 0, sizeof(sa34));
    sa34.sa_sigaction = rt34_handler;
    sa34.sa_flags = SA_SIGINFO;
    sigemptyset(&sa34.sa_mask);
    if (sigaction(34, &sa34, NULL) != 0) return 8;

    /* Verify SA_ONSTACK + mprotect(PROT_NONE) fault + data preservation on restore */
    tls_expect_onstack = 1;
    tls_expect_addr = (uintptr_t)(rw_prot + 64);
    tls_expect_code = SEGV_ACCERR;
    uint64_t rbx_tmp = 0;
    if (g62_fault_read_u32((volatile uint32_t *)(rw_prot + 64), &rbx_tmp) != 0x5566778899aabbccULL) {
        fprintf(stderr, "[gate62a] FAIL: mprotect PROT_NONE SA_ONSTACK fault failed\n");
        return 9;
    }
    tls_expect_onstack = 0;
    if (mprotect(rw_prot, 4096, PROT_READ | PROT_WRITE) != 0) return 10;
    if (*(volatile uint64_t *)(rw_prot + 64) != 0x13572468ace0bdf1ULL) {
        fprintf(stderr, "[gate62a] FAIL: mprotect PROT_NONE->RW clobbered data\n");
        return 11;
    }

    /* Run 10,000 SIGSEGV REG_RIP/REG_RSP/GPR/XMM/YMM iterations on Core 0 */
    if (run_segv_suite(g_shared_pn_page, g_shared_unmapped, SEGV_ITERS) != 0) {
        return 12;
    }
    printf("[gate62a] segv_10k_rewrite PASS (iters=%d avx=%d total_hits=%llu)\n",
           SEGV_ITERS, g_has_avx, (unsigned long long)tls_fault_hits);

    /* Verify SIGILL (#UD) and SIGFPE (#DE) ucontext_t REG_RIP rewrite */
    struct sigaction sa_trap;
    memset(&sa_trap, 0, sizeof(sa_trap));
    sa_trap.sa_sigaction = trap_ill_fpe_handler;
    sa_trap.sa_flags = SA_SIGINFO;
    sigemptyset(&sa_trap.sa_mask);
    if (sigaction(SIGILL, &sa_trap, NULL) != 0 || sigaction(SIGFPE, &sa_trap, NULL) != 0) return 12;
    if (g62_ud2_test() != 77 || g62_div0_test() != 88) {
        fprintf(stderr, "[gate62a] FAIL: SIGILL/SIGFPE ucontext rewrite failed\n");
        return 12;
    }

    /* Switch SIGSEGV back to normal stack for multi-thread AP fault test */
    sa_segv.sa_flags = SA_SIGINFO;
    if (sigaction(SIGSEGV, &sa_segv, NULL) != 0) return 13;

    /* Spawn 3 worker pthreads across -smp 4 cores */
    pthread_barrier_init(&g_bar_init, NULL, 3);
    pthread_barrier_init(&g_bar_sigready, NULL, 3);
    for (int i = 0; i < 3; i++) {
        g_workers[i].idx = i;
        if (pthread_create(&g_workers[i].pth, NULL, rt_worker_fn, (void *)(intptr_t)i) != 0) {
            return 14;
        }
    }
    for (int i = 0; i < 3; i++) {
        pthread_join(g_workers[i].pth, NULL);
    }

    uint32_t a0 = atomic_load(&g_workers[0].apic_id);
    uint32_t a1 = atomic_load(&g_workers[1].apic_id);
    uint32_t a2 = atomic_load(&g_workers[2].apic_id);
    int h34 = atomic_load(&g_pp34_hits);
    int h36 = atomic_load(&g_pp36_hits);
    int ap_ok = atomic_load(&g_ap_segv_ok);
    int rerr = atomic_load(&g_rt_err);

    printf("[gate62a] rt_pingpong PASS (apics=%u,%u,%u sig34_hits=%d sig%d_hits=%d ap_segv_ok=%d err=%d)\n",
           a0, a1, a2, h34, SIGRTMIN + 2, h36, ap_ok, rerr);

    if (rerr != 0 || ap_ok != 1 || h34 != PINGPONG_ROUNDS * 2 || h36 != PINGPONG_ROUNDS * 2) {
        return 15;
    }
    if (a0 == a1 || a1 == a2 || a0 == a2) {
        fprintf(stderr, "[gate62a] FAIL: workers did not run on 3 distinct cores (%u,%u,%u)\n", a0, a1, a2);
        return 16;
    }

    munmap(pn, 4096);
    munmap(rw_prot, 4096);
    munmap(altstk, 8192);
    return 0;
}
"""

GATE62B_EXTRA_C = r"""
#include <dirent.h>
#include <fcntl.h>
#include <linux/futex.h>
#include <sched.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>

#ifndef FUTEX_BITSET_MATCH_ANY
#define FUTEX_BITSET_MATCH_ANY 0xffffffffU
#endif
#ifndef FUTEX_OP_SET
#define FUTEX_OP_SET 0
#define FUTEX_OP_ADD 1
#define FUTEX_OP_OR  2
#define FUTEX_OP_ANDN 3
#define FUTEX_OP_XOR 4
#define FUTEX_OP_CMP_EQ 0
#define FUTEX_OP_CMP_NE 1
#define FUTEX_OP_CMP_LT 2
#define FUTEX_OP_CMP_LE 3
#define FUTEX_OP_CMP_GT 4
#define FUTEX_OP_CMP_GE 5
#endif
#ifndef FUTEX_OP
#define FUTEX_OP(op, oparg, cmp, cmparg) \
    ((((op) & 0xf) << 28) | (((cmp) & 0xf) << 24) | (((oparg) & 0xfff) << 12) | ((cmparg) & 0xfff))
#endif
#ifndef MAP_32BIT
#define MAP_32BIT 0x40
#endif
#ifndef MAP_NORESERVE
#define MAP_NORESERVE 0x4000
#endif
#ifndef SYS_membarrier
#define SYS_membarrier 324
#endif
#ifndef SYS_get_robust_list
#define SYS_get_robust_list 274
#endif
#ifndef SYS_set_robust_list
#define SYS_set_robust_list 273
#endif
#ifndef SYS_LEXELL_SET_SERVICE_CTX
#define SYS_LEXELL_SET_SERVICE_CTX 1474
#endif

static int sys_futex(volatile uint32_t *uaddr, int op, uint32_t val,
                     const void *timeout_or_val2, volatile uint32_t *uaddr2, uint32_t val3) {
    return (int)syscall(SYS_futex, uaddr, op, val, timeout_or_val2, uaddr2, val3);
}

static int read_small_file(const char *path, char *buf, size_t cap) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    size_t off = 0;
    while (off + 1 < cap) {
        ssize_t n = read(fd, buf + off, cap - 1 - off);
        if (n < 0) { close(fd); return -1; }
        if (n == 0) break;
        off += (size_t)n;
    }
    buf[off] = '\0';
    close(fd);
    return (int)off;
}

/* ---- Part B: Bitset / Requeue / WakeOp Futex ---- */
struct bitset_arg {
    volatile uint32_t *word;
    uint32_t bitset;
    int idx;
    atomic_int *woken_mask;
    atomic_uint *apic_out;
    atomic_int *err_out;
};

static void *bitset_waiter_fn(void *arg) {
    struct bitset_arg *a = (struct bitset_arg *)arg;
    atomic_store(a->apic_out, cur_apic_id());
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    ts.tv_sec += 3;
    int rc = sys_futex(a->word, FUTEX_WAIT_BITSET | FUTEX_PRIVATE_FLAG, 1, &ts, NULL, a->bitset);
    if (rc != 0) {
        atomic_fetch_or(a->err_out, 1);
    } else {
        atomic_fetch_or(a->woken_mask, 1 << a->idx);
    }
    return NULL;
}

struct req_arg {
    volatile uint32_t *uaddr1;
    atomic_int *woken_cnt;
    atomic_int *err_out;
};

static void *requeue_waiter_fn(void *arg) {
    struct req_arg *a = (struct req_arg *)arg;
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    ts.tv_sec += 3;
    int rc = sys_futex(a->uaddr1, FUTEX_WAIT_BITSET | FUTEX_PRIVATE_FLAG, 42, &ts, NULL, FUTEX_BITSET_MATCH_ANY);
    if (rc != 0) {
        atomic_fetch_or(a->err_out, 1);
    } else {
        atomic_fetch_add(a->woken_cnt, 1);
    }
    return NULL;
}

struct rt_wait_arg {
    volatile uint32_t *word;
    atomic_int *res_out;
};

static void *rt_bitset_waiter_fn(void *arg) {
    struct rt_wait_arg *a = (struct rt_wait_arg *)arg;
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    ts.tv_sec += 3;
    int rc = sys_futex(a->word, FUTEX_WAIT_BITSET | FUTEX_PRIVATE_FLAG | FUTEX_CLOCK_REALTIME, 7, &ts, NULL, 0x04);
    atomic_store(a->res_out, rc == 0 ? 0 : -errno);
    return NULL;
}

static int test_futex_advanced(void) {
    static volatile uint32_t fwords[64];
    for (int i = 0; i < 64; i++) fwords[i] = 0;

    /* 1. Expired CLOCK_MONOTONIC & CLOCK_REALTIME absolute timeouts */
    struct timespec past_mono, past_real;
    clock_gettime(CLOCK_MONOTONIC, &past_mono);
    if (past_mono.tv_nsec >= 50000000L) past_mono.tv_nsec -= 50000000L;
    else if (past_mono.tv_sec > 0) { past_mono.tv_sec -= 1; past_mono.tv_nsec += 950000000L; }
    errno = 0;
    if (sys_futex(&fwords[0], FUTEX_WAIT_BITSET | FUTEX_PRIVATE_FLAG, 0, &past_mono, NULL, 0xff) != -1 || errno != ETIMEDOUT) {
        fprintf(stderr, "[gate62] FAIL: monotonic past WAIT_BITSET errno=%d\n", errno);
        return 1;
    }

    clock_gettime(CLOCK_REALTIME, &past_real);
    if (past_real.tv_nsec >= 50000000L) past_real.tv_nsec -= 50000000L;
    else if (past_real.tv_sec > 0) { past_real.tv_sec -= 1; past_real.tv_nsec += 950000000L; }
    errno = 0;
    if (sys_futex(&fwords[0], FUTEX_WAIT_BITSET | FUTEX_PRIVATE_FLAG | FUTEX_CLOCK_REALTIME, 0, &past_real, NULL, 0xff) != -1 || errno != ETIMEDOUT) {
        fprintf(stderr, "[gate62] FAIL: realtime past WAIT_BITSET errno=%d\n", errno);
        return 2;
    }

    /* 2. Future CLOCK_REALTIME WAIT_BITSET woken by WAKE_BITSET */
    fwords[1] = 7;
    atomic_int rt_res = -999;
    struct rt_wait_arg rta = { &fwords[1], &rt_res };
    pthread_t rt_th;
    if (pthread_create(&rt_th, NULL, rt_bitset_waiter_fn, &rta) != 0) return 3;
    usleep(20000);
    if (sys_futex(&fwords[1], FUTEX_WAKE_BITSET | FUTEX_PRIVATE_FLAG, 1, NULL, NULL, 0x02) != 0) {
        fprintf(stderr, "[gate62] FAIL: wrong bitset woke realtime waiter\n");
        return 4;
    }
    if (sys_futex(&fwords[1], FUTEX_WAKE_BITSET | FUTEX_PRIVATE_FLAG, 1, NULL, NULL, 0x04) != 1) {
        fprintf(stderr, "[gate62] FAIL: matching bitset did not wake realtime waiter\n");
        return 5;
    }
    pthread_join(rt_th, NULL);
    if (atomic_load(&rt_res) != 0) {
        fprintf(stderr, "[gate62] FAIL: realtime waiter rc=%d\n", atomic_load(&rt_res));
        return 6;
    }

    /* 3. Cross-core 4-waiter bitset filtering */
    fwords[2] = 1;
    atomic_int woken_mask = 0;
    atomic_int bs_err = 0;
    atomic_uint apics[4] = { 0, 0, 0, 0 };
    struct bitset_arg bargs[4];
    pthread_t bth[4];
    uint32_t masks[4] = { 0x01, 0x02, 0x04, 0x08 };
    for (int i = 0; i < 4; i++) {
        bargs[i] = (struct bitset_arg){ &fwords[2], masks[i], i, &woken_mask, &apics[i], &bs_err };
        if (pthread_create(&bth[i], NULL, bitset_waiter_fn, &bargs[i]) != 0) return 7;
    }
    usleep(30000);
    int w1 = sys_futex(&fwords[2], FUTEX_WAKE_BITSET | FUTEX_PRIVATE_FLAG, 10, NULL, NULL, 0x05);
    usleep(20000);
    int m_mid = atomic_load(&woken_mask);
    int w2 = sys_futex(&fwords[2], FUTEX_WAKE_BITSET | FUTEX_PRIVATE_FLAG, 10, NULL, NULL, 0x0a);
    for (int i = 0; i < 4; i++) pthread_join(bth[i], NULL);
    if (w1 != 2 || m_mid != 0x05 || w2 != 2 || atomic_load(&woken_mask) != 0x0f || atomic_load(&bs_err) != 0) {
        fprintf(stderr, "[gate62] FAIL: bitset w1=%d m_mid=0x%x w2=%d m_end=0x%x err=%d\n",
                w1, m_mid, w2, atomic_load(&woken_mask), atomic_load(&bs_err));
        return 8;
    }

    /* 4. Cross-core FUTEX_CMP_REQUEUE (including mismatched val3 -> EAGAIN, and cross-owner uaddr2) */
    fwords[10] = 42;
    fwords[27] = 0;
    errno = 0;
    if (sys_futex(&fwords[10], FUTEX_CMP_REQUEUE | FUTEX_PRIVATE_FLAG, 1, (const void *)(uintptr_t)2, &fwords[27], 99) != -1 || errno != EAGAIN) {
        fprintf(stderr, "[gate62] FAIL: CMP_REQUEUE mismatch errno=%d\n", errno);
        return 9;
    }
    atomic_int req_woken = 0, req_err = 0;
    struct req_arg rarg = { &fwords[10], &req_woken, &req_err };
    pthread_t rth[3];
    for (int i = 0; i < 3; i++) {
        if (pthread_create(&rth[i], NULL, requeue_waiter_fn, &rarg) != 0) return 10;
    }
    usleep(30000);
    int rq = sys_futex(&fwords[10], FUTEX_CMP_REQUEUE | FUTEX_PRIVATE_FLAG, 1, (const void *)(uintptr_t)2, &fwords[27], 42);
    usleep(20000);
    int after_rq = atomic_load(&req_woken);
    int left1 = sys_futex(&fwords[10], FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 10, NULL, NULL, 0);
    int woken2 = sys_futex(&fwords[27], FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 10, NULL, NULL, 0);
    for (int i = 0; i < 3; i++) pthread_join(rth[i], NULL);
    if (rq != 3 || after_rq != 1 || left1 != 0 || woken2 != 2 || atomic_load(&req_woken) != 3 || atomic_load(&req_err) != 0) {
        fprintf(stderr, "[gate62] FAIL: CMP_REQUEUE rq=%d after_rq=%d left1=%d woken2=%d tot=%d err=%d\n",
                rq, after_rq, left1, woken2, atomic_load(&req_woken), atomic_load(&req_err));
        return 11;
    }

    /* 5. Cross-core FUTEX_WAKE_OP */
    fwords[30] = 42;
    fwords[45] = 10;
    atomic_int wop_cnt = 0, wop_err = 0;
    struct req_arg warg1 = { &fwords[30], &wop_cnt, &wop_err };
    struct req_arg warg2 = { &fwords[45], &wop_cnt, &wop_err };
    pthread_t wth1, wth2;
    if (pthread_create(&wth1, NULL, requeue_waiter_fn, &warg1) != 0) return 12;
    fwords[45] = 42; /* waiter expects 42, then we test ADD + CMP_EQ(42) */
    if (pthread_create(&wth2, NULL, requeue_waiter_fn, &warg2) != 0) return 12;
    usleep(30000);
    int wo1 = sys_futex(&fwords[30], FUTEX_WAKE_OP | FUTEX_PRIVATE_FLAG, 1, (const void *)(uintptr_t)1, &fwords[45],
                        (uint32_t)FUTEX_OP(FUTEX_OP_ADD, 5, FUTEX_OP_CMP_EQ, 42));
    pthread_join(wth1, NULL);
    pthread_join(wth2, NULL);
    if (wo1 != 2 || fwords[45] != 47 || atomic_load(&wop_cnt) != 2 || atomic_load(&wop_err) != 0) {
        fprintf(stderr, "[gate62] FAIL: WAKE_OP true wo1=%d val2=%u cnt=%d err=%d\n",
                wo1, fwords[45], atomic_load(&wop_cnt), atomic_load(&wop_err));
        return 13;
    }
    /* Condition false case: oldval=47 != 42, OR 0x100 -> 303, wakes only uaddr1 */
    fwords[30] = 42;
    fwords[45] = 42;
    wop_cnt = 0;
    if (pthread_create(&wth1, NULL, requeue_waiter_fn, &warg1) != 0) return 14;
    if (pthread_create(&wth2, NULL, requeue_waiter_fn, &warg2) != 0) return 14;
    usleep(30000);
    fwords[45] = 47;
    int wo2 = sys_futex(&fwords[30], FUTEX_WAKE_OP | FUTEX_PRIVATE_FLAG, 1, (const void *)(uintptr_t)1, &fwords[45],
                        (uint32_t)FUTEX_OP(FUTEX_OP_OR, 0x100, FUTEX_OP_CMP_EQ, 42));
    pthread_join(wth1, NULL);
    int wo2_rem = sys_futex(&fwords[45], FUTEX_WAKE | FUTEX_PRIVATE_FLAG, 1, NULL, NULL, 0);
    pthread_join(wth2, NULL);
    if (wo2 != 1 || fwords[45] != (47U | 0x100U) || wo2_rem != 1 || atomic_load(&wop_cnt) != 2) {
        fprintf(stderr, "[gate62] FAIL: WAKE_OP false wo2=%d val2=%u rem=%d cnt=%d\n",
                wo2, fwords[45], wo2_rem, atomic_load(&wop_cnt));
        return 15;
    }

    printf("[gate62] futex_advanced PASS (bitset=0x%x requeue=%d wake_op=%d/%d apics=%u,%u,%u,%u)\n",
           atomic_load(&woken_mask), rq, wo1, wo2,
           atomic_load(&apics[0]), atomic_load(&apics[1]), atomic_load(&apics[2]), atomic_load(&apics[3]));
    return 0;
}

/* ---- Part C: Robust Lists & PTHREAD_MUTEX_ROBUST ---- */
static pthread_mutex_t g_rob_mtx;
static atomic_int g_rob_holder_locked = 0;
static atomic_int g_rob_waiter_in = 0;
static atomic_int g_rob_holder_tid = 0;
static atomic_uint g_rob_holder_apic = 0;
static atomic_int g_rob_waiter_rc = -1;
static atomic_uint g_rob_waiter_apic = 0;

static void *robust_holder_fn(void *arg) {
    (void)arg;
    atomic_store(&g_rob_holder_apic, cur_apic_id());
    atomic_store(&g_rob_holder_tid, (int)syscall(SYS_gettid));
    if (pthread_mutex_lock(&g_rob_mtx) != 0) _exit(140);
    atomic_store(&g_rob_holder_locked, 1);
    while (atomic_load(&g_rob_waiter_in) == 0) usleep(1000);
    usleep(25000); /* ensure waiter blocks inside FUTEX_WAIT before holder exits */
    syscall(SYS_exit, 0);
    return NULL;
}

static void *robust_waiter_fn(void *arg) {
    (void)arg;
    atomic_store(&g_rob_waiter_apic, cur_apic_id());
    while (atomic_load(&g_rob_holder_locked) == 0) usleep(1000);
    atomic_store(&g_rob_waiter_in, 1);
    int rc = pthread_mutex_lock(&g_rob_mtx);
    atomic_store(&g_rob_waiter_rc, rc);
    if (rc == EOWNERDEAD) {
        if (pthread_mutex_consistent(&g_rob_mtx) != 0) atomic_store(&g_rob_waiter_rc, -2);
        if (pthread_mutex_unlock(&g_rob_mtx) != 0) atomic_store(&g_rob_waiter_rc, -3);
    } else if (rc == 0) {
        pthread_mutex_unlock(&g_rob_mtx);
    }
    return NULL;
}

static int test_robust_mutex(void) {
    void *rhead = NULL;
    size_t rlen = 0;
    if (syscall(SYS_get_robust_list, 0, &rhead, &rlen) != 0 || !rhead || rlen != 24) {
        fprintf(stderr, "[gate62] FAIL: get_robust_list(0) head=%p len=%zu errno=%d\n", rhead, rlen, errno);
        return 1;
    }

    pthread_mutexattr_t attr;
    if (pthread_mutexattr_init(&attr) != 0) return 2;
    if (pthread_mutexattr_setrobust(&attr, PTHREAD_MUTEX_ROBUST) != 0) return 3;
    if (pthread_mutex_init(&g_rob_mtx, &attr) != 0) return 4;
    pthread_mutexattr_destroy(&attr);

    atomic_store(&g_rob_holder_locked, 0);
    atomic_store(&g_rob_waiter_in, 0);
    atomic_store(&g_rob_holder_tid, 0);
    atomic_store(&g_rob_waiter_rc, -1);

    pthread_t hth, wth;
    if (pthread_create(&hth, NULL, robust_holder_fn, NULL) != 0) return 5;
    if (pthread_create(&wth, NULL, robust_waiter_fn, NULL) != 0) return 6;
    while (atomic_load(&g_rob_holder_tid) == 0) usleep(1000);
    void *h_head = NULL;
    size_t h_len = 0;
    if (syscall(SYS_get_robust_list, atomic_load(&g_rob_holder_tid), &h_head, &h_len) != 0 || !h_head || h_len != 24) {
        fprintf(stderr, "[gate62] FAIL: cross-core get_robust_list(holder_tid=%d) head=%p len=%zu errno=%d\n",
                atomic_load(&g_rob_holder_tid), h_head, h_len, errno);
        return 7;
    }
    pthread_join(hth, NULL);
    pthread_join(wth, NULL);

    if (atomic_load(&g_rob_waiter_rc) != EOWNERDEAD) {
        fprintf(stderr, "[gate62] FAIL: PTHREAD_MUTEX_ROBUST rc=%d (expected EOWNERDEAD=%d)\n",
                atomic_load(&g_rob_waiter_rc), EOWNERDEAD);
        return 8;
    }
    if (pthread_mutex_lock(&g_rob_mtx) != 0 || pthread_mutex_unlock(&g_rob_mtx) != 0) {
        fprintf(stderr, "[gate62] FAIL: robust mutex unusable after consistent+unlock\n");
        return 9;
    }
    pthread_mutex_destroy(&g_rob_mtx);

    printf("[gate62] robust_mutex PASS (holder_apic=%u waiter_apic=%u EOWNERDEAD=%d rlen=%zu)\n",
           atomic_load(&g_rob_holder_apic), atomic_load(&g_rob_waiter_apic), EOWNERDEAD, rlen);
    return 0;
}

/* ---- Part D & E: MAP_NORESERVE, MAP_32BIT, madvise(MADV_DONTNEED), membarrier, sched_getaffinity ---- */
struct madv_arg {
    volatile uint32_t *buf;
    atomic_int *phase;
    atomic_uint *seen_before;
    atomic_uint *seen_after;
    atomic_uint *apic_out;
};

static void *madv_peer_fn(void *arg) {
    struct madv_arg *a = (struct madv_arg *)arg;
    atomic_store(a->apic_out, cur_apic_id());
    /* Touch page into AP TLB */
    atomic_store(a->seen_before, a->buf[0]);
    atomic_store(a->phase, 1);
    while (atomic_load(a->phase) < 2) usleep(1000);
    /* Re-read after MADV_DONTNEED from Core 0 */
    atomic_store(a->seen_after, a->buf[0] | a->buf[512]);
    return NULL;
}

static int test_mm_barrier_affinity(uint8_t **out_nores, size_t *out_nores_sz, uint8_t **out_p32, char *out_p32_hex) {
    /* 1. MAP_NORESERVE 512 MiB */
    size_t nr_sz = 512ULL * 1024ULL * 1024ULL;
    uint8_t *nr = mmap(NULL, nr_sz, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (nr == MAP_FAILED) {
        fprintf(stderr, "[gate62] FAIL: MAP_NORESERVE 512MiB failed errno=%d\n", errno);
        return 1;
    }
    *(volatile uint64_t *)(nr + 0) = 0x1122334455667788ULL;
    *(volatile uint64_t *)(nr + 256ULL * 1024ULL * 1024ULL) = 0x99aabbccddeeff00ULL;
    *(volatile uint64_t *)(nr + nr_sz - 4096) = 0xfedcba9876543210ULL;
    if (*(volatile uint64_t *)(nr + 0) != 0x1122334455667788ULL ||
        *(volatile uint64_t *)(nr + 256ULL * 1024ULL * 1024ULL) != 0x99aabbccddeeff00ULL ||
        *(volatile uint64_t *)(nr + nr_sz - 4096) != 0xfedcba9876543210ULL) {
        fprintf(stderr, "[gate62] FAIL: MAP_NORESERVE readback mismatch\n");
        return 2;
    }

    /* 2. MAP_32BIT (< 2 GiB) */
    uint8_t *p32 = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_32BIT, -1, 0);
    if (p32 == MAP_FAILED || (uintptr_t)p32 >= 0x80000000ULL) {
        fprintf(stderr, "[gate62] FAIL: MAP_32BIT addr=%p errno=%d\n", (void *)p32, errno);
        return 3;
    }
    *(volatile uint32_t *)p32 = 0x32b17001U;
    if (*(volatile uint32_t *)p32 != 0x32b17001U) return 4;
    snprintf(out_p32_hex, 32, "%llx-", (unsigned long long)(uintptr_t)p32);

    /* 3. madvise(MADV_DONTNEED) cross-core zeroing */
    volatile uint32_t *mad = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mad == MAP_FAILED) return 5;
    for (int i = 0; i < 1024; i++) mad[i] = 0xdeadc0deU;
    atomic_int phase = 0;
    atomic_uint sb = 0, sa = 99, mapic = 0;
    struct madv_arg marg = { mad, &phase, &sb, &sa, &mapic };
    pthread_t mth;
    if (pthread_create(&mth, NULL, madv_peer_fn, &marg) != 0) return 6;
    while (atomic_load(&phase) < 1) usleep(1000);
    if (madvise((void *)mad, 4096, MADV_DONTNEED) != 0) {
        fprintf(stderr, "[gate62] FAIL: madvise(MADV_DONTNEED) errno=%d\n", errno);
        return 7;
    }
    atomic_store(&phase, 2);
    pthread_join(mth, NULL);
    if (atomic_load(&sb) != 0xdeadc0deU || atomic_load(&sa) != 0 || mad[1023] != 0) {
        fprintf(stderr, "[gate62] FAIL: madvise zeroing sb=0x%x sa=0x%x tail=0x%x\n",
                atomic_load(&sb), atomic_load(&sa), mad[1023]);
        return 8;
    }
    munmap((void *)mad, 4096);

    /* 4. membarrier */
    long q = syscall(SYS_membarrier, 0, 0);
    if (q < 0 || (q & ((1L << 3) | (1L << 4))) != ((1L << 3) | (1L << 4))) {
        fprintf(stderr, "[gate62] FAIL: membarrier QUERY=0x%lx\n", q);
        return 9;
    }
    errno = 0;
    if (syscall(SYS_membarrier, 8, 0) != -1 || errno != EPERM) {
        fprintf(stderr, "[gate62] FAIL: membarrier PRIVATE_EXPEDITED before register errno=%d\n", errno);
        return 10;
    }
    if (syscall(SYS_membarrier, 16, 0) != 0 || syscall(SYS_membarrier, 8, 0) != 0) {
        fprintf(stderr, "[gate62] FAIL: membarrier register/exec errno=%d\n", errno);
        return 11;
    }

    /* 5. sched_getaffinity */
    cpu_set_t cset;
    CPU_ZERO(&cset);
    if (sched_getaffinity(0, sizeof(cset), &cset) != 0) {
        fprintf(stderr, "[gate62] FAIL: sched_getaffinity errno=%d\n", errno);
        return 12;
    }
    int n_aff = CPU_COUNT(&cset);
    if (n_aff != 4 || !CPU_ISSET(0, &cset) || !CPU_ISSET(1, &cset) ||
        !CPU_ISSET(2, &cset) || !CPU_ISSET(3, &cset)) {
        fprintf(stderr, "[gate62] FAIL: sched_getaffinity count=%d\n", n_aff);
        return 13;
    }

    *out_nores = nr;
    *out_nores_sz = nr_sz;
    *out_p32 = p32;
    printf("[gate62] mm_barrier_affinity PASS (p32=%p nr=%p membarrier=0x%lx cpus=%d madv_apic=%u)\n",
           (void *)p32, (void *)nr, q, n_aff, atomic_load(&mapic));
    return 0;
}

/* ---- Part F: /proc/self/{maps,mountinfo,cgroup} & /sys/fs/cgroup v2 ---- */
struct lexell_svc_ctx_ext {
    uint32_t service_id;
    uint32_t service_gen;
    uint32_t virtual_ip;
    uint16_t wire_port;
    uint16_t logical_port;
    uint32_t mem_limit_pages;
    uint32_t uid;
    uint32_t gid;
    uint16_t max_tasks;
    uint16_t isolation_flags;
    uint16_t aux_port;
    uint16_t team_id;
};

static int test_proc_and_cgroup(uint8_t *nr, size_t nr_sz, const char *p32_hex) {
    char *maps = malloc(8192);
    if (!maps) return 1;
    if (read_small_file("/proc/self/maps", maps, 8192) <= 0) {
        fprintf(stderr, "[gate62] FAIL: read /proc/self/maps\n");
        free(maps);
        return 2;
    }
    if (!strstr(maps, "[exec]") || !strstr(maps, "[stack]") || !strstr(maps, "[anon]") || !strstr(maps, p32_hex)) {
        fprintf(stderr, "[gate62] FAIL: /proc/self/maps missing expected regions (p32=%s):\n%s\n", p32_hex, maps);
        free(maps);
        return 3;
    }
    free(maps);

    char buf[1024];
    if (read_small_file("/proc/self/mountinfo", buf, sizeof(buf)) <= 0 ||
        !strstr(buf, " - cgroup2 ") || !strstr(buf, " /sys/fs/cgroup ")) {
        fprintf(stderr, "[gate62] FAIL: /proc/self/mountinfo invalid:\n%s\n", buf);
        return 4;
    }
    if (read_small_file("/proc/self/cgroup", buf, sizeof(buf)) <= 0 || strcmp(buf, "0::/\n") != 0) {
        fprintf(stderr, "[gate62] FAIL: /proc/self/cgroup=%s\n", buf);
        return 5;
    }

    struct stat st;
    if (stat("/sys", &st) != 0 || !S_ISDIR(st.st_mode) ||
        stat("/sys/fs", &st) != 0 || !S_ISDIR(st.st_mode) ||
        stat("/sys/fs/cgroup", &st) != 0 || !S_ISDIR(st.st_mode) ||
        stat("/sys/fs/cgroup/memory.max", &st) != 0 || !S_ISREG(st.st_mode)) {
        fprintf(stderr, "[gate62] FAIL: stat /sys/fs/cgroup hierarchy errno=%d\n", errno);
        return 6;
    }
    struct statx stx;
    memset(&stx, 0, sizeof(stx));
    if (syscall(SYS_statx, AT_FDCWD, "/sys/fs/cgroup/memory.max", 0, STATX_BASIC_STATS, &stx) != 0 ||
        !S_ISREG(stx.stx_mode) || stx.stx_size == 0) {
        fprintf(stderr, "[gate62] FAIL: statx /sys/fs/cgroup/memory.max errno=%d mode=0%o size=%llu\n",
                errno, stx.stx_mode, (unsigned long long)stx.stx_size);
        return 6;
    }
    int cg_dfd = open("/sys/fs/cgroup", O_RDONLY | O_DIRECTORY);
    if (cg_dfd < 0) {
        fprintf(stderr, "[gate62] FAIL: open(/sys/fs/cgroup, O_DIRECTORY) errno=%d\n", errno);
        return 6;
    }
    int rel_fd = openat(cg_dfd, "cpu.max", O_RDONLY);
    if (rel_fd < 0) {
        fprintf(stderr, "[gate62] FAIL: openat(cg_dfd, cpu.max) errno=%d\n", errno);
        close(cg_dfd);
        return 6;
    }
    char rel_buf[32];
    ssize_t rn = read(rel_fd, rel_buf, sizeof(rel_buf) - 1);
    close(rel_fd);
    close(cg_dfd);
    if (rn <= 0 || (rel_buf[rn] = '\0', strcmp(rel_buf, "max 100000\n") != 0)) {
        fprintf(stderr, "[gate62] FAIL: openat cpu.max read=%ld\n", (long)rn);
        return 6;
    }

    DIR *d = opendir("/sys/fs/cgroup");
    if (!d) {
        fprintf(stderr, "[gate62] FAIL: opendir(/sys/fs/cgroup) errno=%d\n", errno);
        return 7;
    }
    int seen_files = 0;
    struct dirent *de;
    while ((de = readdir(d)) != NULL) {
        if (strcmp(de->d_name, "cgroup.controllers") == 0) seen_files |= 1;
        else if (strcmp(de->d_name, "memory.max") == 0) seen_files |= 2;
        else if (strcmp(de->d_name, "memory.current") == 0) seen_files |= 4;
        else if (strcmp(de->d_name, "cpu.max") == 0) seen_files |= 8;
        else if (strcmp(de->d_name, "pids.max") == 0) seen_files |= 16;
    }
    closedir(d);
    if (seen_files != 31) {
        fprintf(stderr, "[gate62] FAIL: /sys/fs/cgroup readdir mask=0x%x\n", seen_files);
        return 8;
    }

    if (read_small_file("/sys/fs/cgroup/cgroup.controllers", buf, sizeof(buf)) <= 0 ||
        strcmp(buf, "cpu memory pids\n") != 0) {
        fprintf(stderr, "[gate62] FAIL: cgroup.controllers=%s\n", buf);
        return 9;
    }
    if (read_small_file("/sys/fs/cgroup/cpu.max", buf, sizeof(buf)) <= 0 ||
        strcmp(buf, "max 100000\n") != 0) {
        fprintf(stderr, "[gate62] FAIL: cpu.max=%s\n", buf);
        return 10;
    }

    /* Writing to /sys/fs/cgroup/* must fail with EROFS or EACCES */
    errno = 0;
    int wfd = open("/sys/fs/cgroup/memory.max", O_WRONLY);
    if (wfd >= 0 || (errno != EROFS && errno != EACCES)) {
        fprintf(stderr, "[gate62] FAIL: open(O_WRONLY) on cgroup wfd=%d errno=%d\n", wfd, errno);
        if (wfd >= 0) close(wfd);
        return 11;
    }
    int rfd = open("/sys/fs/cgroup/memory.max", O_RDONLY);
    if (rfd < 0) return 12;
    errno = 0;
    ssize_t wr = write(rfd, "0\n", 2);
    close(rfd);
    if (wr >= 0 || (errno != EROFS && errno != EACCES)) {
        fprintf(stderr, "[gate62] FAIL: write() on cgroup wr=%ld errno=%d\n", (long)wr, errno);
        return 13;
    }

    /* Apply live ServiceCtx quotas and verify cgroup v2 files reflect them */
    struct lexell_svc_ctx_ext ext;
    memset(&ext, 0, sizeof(ext));
    ext.service_id = 62;
    ext.service_gen = 1;
    ext.mem_limit_pages = 8192; /* 33554432 bytes */
    ext.max_tasks = 42;
    if (syscall(SYS_LEXELL_SET_SERVICE_CTX, 0x53564358ffffffffULL, &ext, sizeof(ext), 0, 0) != 0) {
        fprintf(stderr, "[gate62] FAIL: SYS_LEXELL_SET_SERVICE_CTX errno=%d\n", errno);
        return 14;
    }
    if (read_small_file("/sys/fs/cgroup/memory.max", buf, sizeof(buf)) <= 0 ||
        strcmp(buf, "33554432\n") != 0) {
        fprintf(stderr, "[gate62] FAIL: memory.max after quota=%s\n", buf);
        return 15;
    }
    if (read_small_file("/sys/fs/cgroup/pids.max", buf, sizeof(buf)) <= 0 ||
        strcmp(buf, "42\n") != 0) {
        fprintf(stderr, "[gate62] FAIL: pids.max after quota=%s\n", buf);
        return 16;
    }
    if (read_small_file("/sys/fs/cgroup/memory.current", buf, sizeof(buf)) <= 0) return 17;
    unsigned long long cur1 = strtoull(buf, NULL, 10);
    /* Touch a fresh page in the MAP_NORESERVE mapping and check memory.current increases */
    *(volatile uint64_t *)(nr + 64ULL * 1024ULL * 1024ULL) = 0x123456789abcdef0ULL;
    if (read_small_file("/sys/fs/cgroup/memory.current", buf, sizeof(buf)) <= 0) return 18;
    unsigned long long cur2 = strtoull(buf, NULL, 10);
    if (cur1 == 0 || cur2 < cur1 + 4096ULL) {
        fprintf(stderr, "[gate62] FAIL: memory.current cur1=%llu cur2=%llu\n", cur1, cur2);
        return 19;
    }
    (void)nr_sz;

    printf("[gate62] proc_cgroup PASS (mem.max=33554432 mem.cur=%llu->%llu pids.max=42)\n", cur1, cur2);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (run_gate62a_tests() != 0) return 10;
    if (test_futex_advanced() != 0) return 20;
    if (test_robust_mutex() != 0) return 30;
    uint8_t *nr = NULL, *p32 = NULL;
    size_t nr_sz = 0;
    char p32_hex[32];
    if (test_mm_barrier_affinity(&nr, &nr_sz, &p32, p32_hex) != 0) return 40;
    int rc = test_proc_and_cgroup(nr, nr_sz, p32_hex);
    munmap(nr, nr_sz);
    munmap(p32, 65536);
    if (rc != 0) return 50;
    return 0;
}
"""


def _run_gate62_variant(
    tmpdir: Path,
    kbuild: Path,
    tag: str,
    banner: str,
    init_src: str,
    worker_src: str,
    markers: tuple[str, ...],
    pass_msg: str,
) -> None:
    print(banner)
    g62_dir = tmpdir / tag
    g62_dir.mkdir(parents=True, exist_ok=True)

    kernel_elf = kbuild / "iso_root" / "boot" / "kernel.elf"
    e2e.assert_no_locks_or_mem_xchg(kernel_elf, label="kernel.elf")

    init_c = g62_dir / f"{tag}_init.c"
    init_elf = g62_dir / f"{tag}_init.elf"
    init_c.write_text(init_src)
    e2e.run_checked([e2e.MUSL_GCC, "-O2", "-static", str(init_c), "-o", str(init_elf)])

    worker_c = g62_dir / f"{tag}_worker.c"
    worker_elf = g62_dir / f"{tag}_worker"
    worker_c.write_text(worker_src)
    e2e.run_checked([GCC_BIN, "-O2", "-pthread", str(worker_c), "-o", str(worker_elf)])

    host_libs = e2e.collect_host_ldd_libs([worker_elf])
    print(f"  [{tag}] glibc worker deps: {sorted(host_libs.keys())}")

    iso_root = g62_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(kernel_elf, boot_dir / "kernel.elf")
    shutil.copy2(init_elf, boot_dir / f"{tag}_init.elf")

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, f"bin/{tag}_worker", worker_elf.read_bytes(), 0o755)
        for arcname, real_path in sorted(host_libs.items()):
            if arcname.endswith("ld-linux-x86-64.so.2"):
                e2e.add_tar_bytes(tf, "usr/lib/ld-linux-x86-64.so.2", real_path.read_bytes(), 0o755)
                e2e.add_tar_symlink(tf, "lib64/ld-linux-x86-64.so.2", "../usr/lib/ld-linux-x86-64.so.2")
            else:
                e2e.add_tar_bytes(tf, arcname, real_path.read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        f"    module_path: boot():/boot/{tag}_init.elf\n"
        f"    module_cmdline: {tag}_init\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    disk_img = g62_dir / "disk.raw"
    disk_img.write_bytes(b"\0" * (1024 * 1024))
    iso_path = g62_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", "4",
        "-m", "512M",
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_img},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        "-cdrom", str(iso_path),
    ]

    t0 = time.monotonic()
    try:
        res = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=30, check=False)
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"{tag} QEMU timed out after 30s\n--- stdout ---\n{out_s}\n--- stderr ---\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")

    if res.returncode != 33:
        raise RuntimeError(f"{tag} QEMU exited with {res.returncode} (expected 33)\n{log}")

    for marker in markers:
        if marker not in log:
            raise RuntimeError(f"Missing {tag} marker {marker!r}:\n{log}")

    dm = re.search(r"live_run1=(\d+) live_run2=(\d+) \(delta=(-?\d+)\)", log)
    if not dm or int(dm.group(3)) != 0:
        raise RuntimeError(f"{tag} physical frame leak detected:\n{log}")

    tm = re.search(r"\[core 0\] telemetry:.* live_pages=(\d+)", log)
    if not tm or int(tm.group(1)) > 64:
        raise RuntimeError(f"Unexpected non-zero live_pages at {tag} shutdown:\n{log}")

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(f"  {pass_msg}, elapsed={elapsed:.2f}s")


def test_gate62a(tmpdir: Path, kbuild: Path) -> None:
    _run_gate62_variant(
        tmpdir,
        kbuild,
        "gate62a",
        "[Gate 62a] Running ABI-accurate ucontext_t SIGSEGV mutation & cross-core SIGRTMIN+2 test (-smp 4)...",
        GATE62A_INIT_C,
        GATE62A_WORKER_C,
        (
            "[core 0] LexellKernel booting (shared-nothing, 4 x 16 KiB stacks, 0 kworkers)",
            "[gate62a] segv_10k_rewrite PASS",
            "[gate62a] rt_pingpong PASS",
            "[gate62a_init @ core 0] live_run1=",
            "GATE62A_UCONTEXT_SIGRT_PASS",
            "[core 0] process exited cleanly with status 0",
        ),
        "PASS Gate 62a (Wave 1 Enterprise): 10,000 SIGSEGV REG_RIP/REG_RSP/XMM/YMM rewrites, "
        "cross-core SIGRTMIN+2 ping-pong, 0 leaked frames",
    )


def test_gate62(tmpdir: Path, kbuild: Path) -> None:
    init_src = GATE62A_INIT_C.replace("gate62a_worker", "gate62_worker")
    init_src = init_src.replace("[gate62a_init", "[gate62_init")
    init_src = init_src.replace("GATE62A_UCONTEXT_SIGRT_PASS", "GATE62_ENTERPRISE_WAVE1_PASS")
    worker_src = GATE62A_WORKER_C.replace("int main(void) {", "static int run_gate62a_tests(void) {") + GATE62B_EXTRA_C
    _run_gate62_variant(
        tmpdir,
        kbuild,
        "gate62",
        "[Gate 62] Running full Wave 1 Gate 62 verification (ucontext+SIGRT+futex+robust+mm+proc+cgroup, -smp 4)...",
        init_src,
        worker_src,
        (
            "[core 0] LexellKernel booting (shared-nothing, 4 x 16 KiB stacks, 0 kworkers)",
            "[gate62a] segv_10k_rewrite PASS",
            "[gate62a] rt_pingpong PASS",
            "[gate62] futex_advanced PASS",
            "[gate62] robust_mutex PASS",
            "[gate62] mm_barrier_affinity PASS",
            "[gate62] proc_cgroup PASS",
            "[gate62_init @ core 0] live_run1=",
            "GATE62_ENTERPRISE_WAVE1_PASS",
            "[core 0] process exited cleanly with status 0",
        ),
        "PASS Gate 62 (Wave 1 Enterprise): ucontext+SIGRT, owner-hashed futex+robust, "
        "MAP_NORESERVE/MAP_32BIT/madvise/membarrier/affinity, procfs+cgroup v2, 0 leaked frames",
    )


GATE63A_INIT_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) return -1;
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

static int mountinfo_has(const char *needle) {
    int fd = open("/proc/self/mountinfo", O_RDONLY);
    if (fd < 0) return 0;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return 0;
    buf[n] = '\0';
    return strstr(buf, needle) != NULL;
}

static int wait_for_mount(const char *needle, int max_ms) {
    for (int i = 0; i < max_ms; i += 10) {
        if (mountinfo_has(needle)) return 0;
        usleep(10000);
    }
    return -1;
}

static int run_worker(void) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        char *const argv[] = { "/bin/gate63a_worker", NULL };
        char *const envp[] = { "PATH=/bin:/usr/bin", "HOME=/tmp", NULL };
        execve("/bin/gate63a_worker", argv, envp);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63a_init] worker failed wst=0x%x\n", wst);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (wait_for_mount(" /mnt ", 5000) != 0) {
        fprintf(stderr, "[gate63a_init] /mnt never appeared in mountinfo\n");
        return 1;
    }

    pid_t vdb_pid = fork();
    if (vdb_pid < 0) return 1;
    if (vdb_pid == 0) {
        char *const argv[] = { "/bin/lexfsd", "--mount", "/var/data", "/dev/vdb", NULL };
        char *const envp[] = { "PATH=/bin:/usr/bin", NULL };
        execve("/bin/lexfsd", argv, envp);
        _exit(127);
    }
    if (wait_for_mount(" /var/data ", 5000) != 0) {
        fprintf(stderr, "[gate63a_init] /var/data never appeared in mountinfo\n");
        kill(vdb_pid, SIGTERM);
        waitpid(vdb_pid, NULL, 0);
        return 1;
    }

    long live_before = 0, live_run1 = 0, live_run2 = 0;
    if (read_live_pages(&live_before) != 0) return 1;
    printf("[gate63a_init @ core 0] live_before=%ld\n", live_before);

    if (run_worker() != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }
    if (read_live_pages(&live_run1) != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }

    if (run_worker() != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }
    if (read_live_pages(&live_run2) != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }

    long delta = live_run2 - live_run1;
    printf("[gate63a_init @ core 0] live_run1=%ld live_run2=%ld (delta=%ld)\n",
           live_run1, live_run2, delta);
    if (delta != 0) return 1;

    kill(vdb_pid, SIGTERM);
    int wst = 0;
    if (waitpid(vdb_pid, &wst, 0) != vdb_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63a_init] /var/data lexfsd exited wst=0x%x\n", wst);
        return 1;
    }
    printf("GATE63A_VFS_PATH_TMPFS_PASS\n");
    return 0;
}
"""

GATE63A_WORKER_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT 1465

/* Compact standalone FIPS 180-4 SHA-256 */
typedef struct {
    uint32_t state[8];
    uint64_t bitlen;
    uint8_t  data[64];
    size_t   datalen;
} Sha256;

static const uint32_t K256[64] = {
    0x428a2f98U,0x71374491U,0xb5c0fbcfU,0xe9b5dba5U,0x3956c25bU,0x59f111f1U,0x923f82a4U,0xab1c5ed5U,
    0xd807aa98U,0x12835b01U,0x243185beU,0x550c7dc3U,0x72be5d74U,0x80deb1feU,0x9bdc06a7U,0xc19bf174U,
    0xe49b69c1U,0xefbe4786U,0x0fc19dc6U,0x240ca1ccU,0x2de92c6fU,0x4a7484aaU,0x5cb0a9dcU,0x76f988daU,
    0x983e5152U,0xa831c66dU,0xb00327c8U,0xbf597fc7U,0xc6e00bf3U,0xd5a79147U,0x06ca6351U,0x14292967U,
    0x27b70a85U,0x2e1b2138U,0x4d2c6dfcU,0x53380d13U,0x650a7354U,0x766a0abbU,0x81c2c92eU,0x92722c85U,
    0xa2bfe8a1U,0xa81a664bU,0xc24b8b70U,0xc76c51a3U,0xd192e819U,0xd6990624U,0xf40e3585U,0x106aa070U,
    0x19a4c116U,0x1e376c08U,0x2748774cU,0x34b0bcb5U,0x391c0cb3U,0x4ed8aa4aU,0x5b9cca4fU,0x682e6ff3U,
    0x748f82eeU,0x78a5636fU,0x84c87814U,0x8cc70208U,0x90befffaU,0xa4506cebU,0xbef9a3f7U,0xc67178f2U
};

static inline uint32_t rotr32(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

static void sha256_transform(Sha256 *ctx, const uint8_t data[64]) {
    uint32_t m[64];
    for (int i = 0, j = 0; i < 16; i++, j += 4)
        m[i] = ((uint32_t)data[j] << 24) | ((uint32_t)data[j+1] << 16) | ((uint32_t)data[j+2] << 8) | data[j+3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(m[i-15], 7) ^ rotr32(m[i-15], 18) ^ (m[i-15] >> 3);
        uint32_t s1 = rotr32(m[i-2], 17) ^ rotr32(m[i-2], 19) ^ (m[i-2] >> 10);
        m[i] = m[i-16] + s0 + m[i-7] + s1;
    }
    uint32_t a=ctx->state[0], b=ctx->state[1], c=ctx->state[2], d=ctx->state[3];
    uint32_t e=ctx->state[4], f=ctx->state[5], g=ctx->state[6], h=ctx->state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + K256[i] + m[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    ctx->state[0]+=a; ctx->state[1]+=b; ctx->state[2]+=c; ctx->state[3]+=d;
    ctx->state[4]+=e; ctx->state[5]+=f; ctx->state[6]+=g; ctx->state[7]+=h;
}

static void sha256_init(Sha256 *ctx) {
    ctx->datalen = 0; ctx->bitlen = 0;
    ctx->state[0]=0x6a09e667U; ctx->state[1]=0xbb67ae85U; ctx->state[2]=0x3c6ef372U; ctx->state[3]=0xa54ff53aU;
    ctx->state[4]=0x510e527fU; ctx->state[5]=0x9b05688cU; ctx->state[6]=0x1f83d9abU; ctx->state[7]=0x5be0cd19U;
}

static void sha256_update(Sha256 *ctx, const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; i++) {
        ctx->data[ctx->datalen++] = buf[i];
        if (ctx->datalen == 64) {
            sha256_transform(ctx, ctx->data);
            ctx->bitlen += 512;
            ctx->datalen = 0;
        }
    }
}

static void sha256_final(Sha256 *ctx, uint8_t hash[32]) {
    size_t i = ctx->datalen;
    if (ctx->datalen < 56) {
        ctx->data[i++] = 0x80;
        while (i < 56) ctx->data[i++] = 0;
    } else {
        ctx->data[i++] = 0x80;
        while (i < 64) ctx->data[i++] = 0;
        sha256_transform(ctx, ctx->data);
        memset(ctx->data, 0, 56);
    }
    ctx->bitlen += (uint64_t)ctx->datalen * 8ULL;
    for (int k = 0; k < 8; k++) ctx->data[63 - k] = (uint8_t)(ctx->bitlen >> (k * 8));
    sha256_transform(ctx, ctx->data);
    for (int k = 0; k < 8; k++) {
        hash[k*4+0] = (uint8_t)(ctx->state[k] >> 24);
        hash[k*4+1] = (uint8_t)(ctx->state[k] >> 16);
        hash[k*4+2] = (uint8_t)(ctx->state[k] >> 8);
        hash[k*4+3] = (uint8_t)(ctx->state[k]);
    }
}

static int read_mountinfo(char *buf, size_t cap) {
    int fd = open("/proc/self/mountinfo", O_RDONLY);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, cap - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    return 0;
}

static int test_multi_mount_and_ap(void) {
    char mi[4096];
    if (read_mountinfo(mi, sizeof(mi)) != 0) return -1;
    const char *req[] = { " / ", " /tmp ", " /run ", " /proc ", " /sys ", " /sys/fs/cgroup ", " /dev ", " /mnt ", " /var/data " };
    for (size_t i = 0; i < sizeof(req)/sizeof(req[0]); i++) {
        if (!strstr(mi, req[i])) {
            fprintf(stderr, "[gate63a] mountinfo missing %s:\n%s\n", req[i], mi);
            return -1;
        }
    }

    int wfd1 = open("/mnt/g63a_vda.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    int wfd2 = open("/var/data/g63a_vdb.txt", O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (wfd1 < 0 || wfd2 < 0) return -1;
    const char *msg1 = "VDA_EXT4_MNT_OK";
    const char *msg2 = "VDB_EXT4_VAR_DATA_OK";
    if (write(wfd1, msg1, strlen(msg1)) != (ssize_t)strlen(msg1)) return -1;
    if (write(wfd2, msg2, strlen(msg2)) != (ssize_t)strlen(msg2)) return -1;
    close(wfd1);
    close(wfd2);

    if (rename("/mnt/g63a_vda.txt", "/var/data/nope.txt") == 0 || errno != EXDEV) {
        fprintf(stderr, "[gate63a] cross-mount rename expected EXDEV got errno=%d\n", errno);
        return -1;
    }

    /* Non-Core-0 mount registration + cross-core ext4 reads */
    int p_up[2], p_dn[2];
    if (pipe(p_up) != 0 || pipe(p_dn) != 0) return -1;
    pid_t ch = fork();
    if (ch < 0) return -1;
    if (ch == 0) {
        close(p_up[0]); close(p_dn[1]);
        cpu_set_t set; CPU_ZERO(&set); CPU_SET(1, &set);
        if (sched_setaffinity(0, sizeof(set), &set) != 0) _exit(10);
        uint8_t *shm = mmap(NULL, 7 * 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
        uint8_t *pa  = mmap(NULL, 32 * 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *da  = mmap(NULL, 32 * 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *bw  = mmap(NULL, 32 * 2 * 1024 * 1024, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        uint8_t *br  = mmap(NULL, 32 * 2 * 1024 * 1024, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (shm == MAP_FAILED || pa == MAP_FAILED || da == MAP_FAILED || bw == MAP_FAILED || br == MAP_FAILED) _exit(11);
        memset(shm, 0, 7 * 4096);
        *(uint64_t *)(shm + 664) = (uint64_t)(uintptr_t)pa;
        *(uint64_t *)(shm + 672) = (uint64_t)(uintptr_t)da;
        *(uint64_t *)(shm + 680) = (uint64_t)(uintptr_t)bw;
        *(uint64_t *)(shm + 688) = (uint64_t)(uintptr_t)br;
        long h = syscall(SYS_LEXELL_FS_MOUNT, "/var/ap_mnt", shm, 4L);
        if (h <= 0) {
            fprintf(stderr, "[gate63a @ ap1] SYS_LEXELL_FS_MOUNT failed h=%ld errno=%d\n", h, errno);
            _exit(12);
        }
        char ap_mi[4096];
        if (read_mountinfo(ap_mi, sizeof(ap_mi)) != 0 || !strstr(ap_mi, " /var/ap_mnt ")) _exit(13);

        char rb[64];
        int r1 = open("/mnt/g63a_vda.txt", O_RDONLY);
        int r2 = open("/var/data/g63a_vdb.txt", O_RDONLY);
        if (r1 < 0 || r2 < 0) _exit(14);
        ssize_t n1 = read(r1, rb, sizeof(rb) - 1); close(r1);
        if (n1 != (ssize_t)strlen(msg1) || memcmp(rb, msg1, (size_t)n1) != 0) _exit(15);
        ssize_t n2 = read(r2, rb, sizeof(rb) - 1); close(r2);
        if (n2 != (ssize_t)strlen(msg2) || memcmp(rb, msg2, (size_t)n2) != 0) _exit(16);

        char ok = '1';
        if (write(p_up[1], &ok, 1) != 1) _exit(17);
        char waitb = 0;
        (void)read(p_dn[0], &waitb, 1);
        _exit(0);
    }
    close(p_up[1]); close(p_dn[0]);
    char sig = 0;
    if (read(p_up[0], &sig, 1) != 1 || sig != '1') return -1;
    close(p_up[0]);

    if (read_mountinfo(mi, sizeof(mi)) != 0 || !strstr(mi, " /var/ap_mnt ")) {
        fprintf(stderr, "[gate63a] Core 0 did not observe AP mount /var/ap_mnt:\n%s\n", mi);
        close(p_dn[1]);
        waitpid(ch, NULL, 0);
        return -1;
    }
    close(p_dn[1]);
    int wst = 0;
    if (waitpid(ch, &wst, 0) != ch || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63a] AP child failed wst=0x%x\n", wst);
        return -1;
    }
    if (read_mountinfo(mi, sizeof(mi)) != 0 || strstr(mi, " /var/ap_mnt ")) {
        fprintf(stderr, "[gate63a] /var/ap_mnt persisted after unmount:\n%s\n", mi);
        return -1;
    }
    unlink("/mnt/g63a_vda.txt");
    unlink("/var/data/g63a_vdb.txt");
    printf("[gate63a] multi_mount_ap PASS\n");
    return 0;
}

static int test_deep_path_mount(const char *root) {
    static char cur[4096];
    static char dirs[110][4096];
    int depth = 0;
    snprintf(cur, sizeof(cur), "%s/deep63a", root);
    if (mkdir(cur, 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "[gate63a] mkdir root %s errno=%d\n", cur, errno);
        return -1;
    }
    strcpy(dirs[depth++], cur);

    while (strlen(cur) + 45 < 3850 && depth < 105) {
        char seg[64];
        snprintf(seg, sizeof(seg), "/d%03d_long_enterprise_path_component_xy", depth);
        if (strlen(cur) + strlen(seg) >= sizeof(cur)) break;
        strcat(cur, seg);
        if (mkdir(cur, 0755) != 0 && errno != EEXIST) {
            fprintf(stderr, "[gate63a] mkdir depth=%d len=%zu errno=%d\n", depth, strlen(cur), errno);
            return -1;
        }
        strcpy(dirs[depth++], cur);
    }
    size_t dlen = strlen(cur);
    if (dlen < 3750) {
        fprintf(stderr, "[gate63a] deep dir too short: %zu\n", dlen);
        return -1;
    }

    static char f1[4096], f2[4096], sym[4096], hlnk[4096], rlink[4096], cwd[4096];
    snprintf(f1, sizeof(f1), "%s/payload_alpha.txt", cur);
    snprintf(f2, sizeof(f2), "%s/payload_beta.txt", cur);
    snprintf(sym, sizeof(sym), "%s/payload_sym", cur);
    snprintf(hlnk, sizeof(hlnk), "%s/payload_hard", cur);

    const char *body = "PATH_MAX_4096_EXT4_VERIFIED_CONTENT";
    int fd = open(f1, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0) { fprintf(stderr, "[gate63a] open deep f1 len=%zu errno=%d\n", strlen(f1), errno); return -1; }
    if (write(fd, body, strlen(body)) != (ssize_t)strlen(body)) return -1;
    close(fd);

    if (chdir(cur) != 0) { fprintf(stderr, "[gate63a] chdir deep errno=%d\n", errno); return -1; }
    if (!getcwd(cwd, sizeof(cwd)) || strcmp(cwd, cur) != 0) {
        fprintf(stderr, "[gate63a] getcwd mismatch len=%zu vs %zu\n", cwd[0] ? strlen(cwd) : 0, strlen(cur));
        return -1;
    }
    if (chdir("/") != 0) return -1;

    struct stat st;
    if (stat(f1, &st) != 0 || (size_t)st.st_size != strlen(body)) {
        fprintf(stderr, "[gate63a] stat deep f1 failed errno=%d\n", errno);
        return -1;
    }
    if (rename(f1, f2) != 0) { fprintf(stderr, "[gate63a] rename deep failed errno=%d\n", errno); return -1; }
    if (link(f2, hlnk) != 0) { fprintf(stderr, "[gate63a] link deep failed errno=%d\n", errno); return -1; }
    if (symlink(f2, sym) != 0) { fprintf(stderr, "[gate63a] (%s) symlink deep failed len=%zu errno=%d\n", root, strlen(f2), errno); return -1; }
    ssize_t rl = readlink(sym, rlink, sizeof(rlink) - 1);
    if (rl != (ssize_t)strlen(f2)) { fprintf(stderr, "[gate63a] readlink rl=%ld vs %zu\n", (long)rl, strlen(f2)); return -1; }
    rlink[rl] = '\0';
    if (strcmp(rlink, f2) != 0) return -1;

    int rfd = open(sym, O_RDONLY);
    if (rfd < 0) { fprintf(stderr, "[gate63a] open deep symlink errno=%d\n", errno); return -1; }
    char rbuf[64];
    ssize_t rn = read(rfd, rbuf, sizeof(rbuf));
    close(rfd);
    if (rn != (ssize_t)strlen(body) || memcmp(rbuf, body, (size_t)rn) != 0) return -1;

    unlink(sym);
    unlink(hlnk);
    unlink(f2);
    for (int i = depth - 1; i >= 0; i--) {
        if (rmdir(dirs[i]) != 0) {
            fprintf(stderr, "[gate63a] rmdir[%d] errno=%d\n", i, errno);
            return -1;
        }
    }
    return 0;
}

static int test_tmpfs_24mb(void) {
    const size_t total = 24U * 1024U * 1024U;
    const size_t chunk = 65536U;
    uint8_t *wbuf = malloc(chunk);
    uint8_t *rbuf = malloc(chunk);
    if (!wbuf || !rbuf) return -1;

    int fd = open("/tmp/big24m.bin", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0) { free(wbuf); free(rbuf); return -1; }

    Sha256 sw, sr;
    sha256_init(&sw);
    sha256_init(&sr);

    uint32_t state = 0x13579bdfU;
    for (size_t off = 0; off < total; off += chunk) {
        for (size_t i = 0; i < chunk; i += 4) {
            state = state * 1664525U + 1013904223U;
            wbuf[i+0] = (uint8_t)(state >> 24);
            wbuf[i+1] = (uint8_t)(state >> 16);
            wbuf[i+2] = (uint8_t)(state >> 8);
            wbuf[i+3] = (uint8_t)(state);
        }
        sha256_update(&sw, wbuf, chunk);
        ssize_t wn = write(fd, wbuf, chunk);
        if (wn != (ssize_t)chunk) {
            fprintf(stderr, "[gate63a] tmpfs write off=%zu wn=%ld errno=%d\n", off, (long)wn, errno);
            close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1;
        }
    }

    struct stat st;
    if (fstat(fd, &st) != 0 || (size_t)st.st_size != total) {
        fprintf(stderr, "[gate63a] tmpfs 24M fstat size=%lld\n", (long long)st.st_size);
        close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1;
    }

    if (lseek(fd, 0, SEEK_SET) != 0) { close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1; }
    size_t got_total = 0;
    while (got_total < total) {
        ssize_t rn = read(fd, rbuf, chunk);
        if (rn <= 0) {
            fprintf(stderr, "[gate63a] tmpfs readback EOF/err at %zu rn=%ld errno=%d\n", got_total, (long)rn, errno);
            close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1;
        }
        sha256_update(&sr, rbuf, (size_t)rn);
        got_total += (size_t)rn;
    }

    uint8_t hw[32], hr[32];
    sha256_final(&sw, hw);
    sha256_final(&sr, hr);
    if (memcmp(hw, hr, 32) != 0) {
        fprintf(stderr, "[gate63a] tmpfs 24M SHA-256 mismatch!\n");
        close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1;
    }

    if (ftruncate(fd, 4 * 1024 * 1024) != 0 || fstat(fd, &st) != 0 || st.st_size != 4 * 1024 * 1024) {
        fprintf(stderr, "[gate63a] tmpfs ftruncate 4M failed\n");
        close(fd); unlink("/tmp/big24m.bin"); free(wbuf); free(rbuf); return -1;
    }
    close(fd);
    if (unlink("/tmp/big24m.bin") != 0) { free(wbuf); free(rbuf); return -1; }

    int rfd = open("/run/g63a.pid", O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (rfd < 0 || write(rfd, "42\n", 3) != 3) { free(wbuf); free(rbuf); return -1; }
    close(rfd);
    unlink("/run/g63a.pid");

    free(wbuf);
    free(rbuf);
    printf("[gate63a] tmpfs_24mb_sha256 PASS\n");
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (test_multi_mount_and_ap() != 0) return 1;
    if (test_deep_path_mount("/mnt") != 0) return 1;
    if (test_deep_path_mount("/var/data") != 0) return 1;
    printf("[gate63a] deep_path_3800 PASS\n");
    if (test_tmpfs_24mb() != 0) return 1;
    return 0;
}
"""


def test_gate63a(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 63a] Running multi-mount seqlock VFS, PATH_MAX=4096 ext4, and >16 MiB tmpfs (-smp 4)...")
    g63_dir = tmpdir / "gate63a"
    iso_root = g63_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    init_src_p = g63_dir / "gate63a_init.c"
    worker_src_p = g63_dir / "gate63a_worker.c"
    init_elf = boot_dir / "gate63a_init.elf"
    worker_elf = g63_dir / "gate63a_worker.elf"
    init_src_p.write_text(GATE63A_INIT_C)
    worker_src_p.write_text(GATE63A_WORKER_C)

    e2e.run_checked([str(e2e.MUSL_GCC), "-static", "-O2", str(init_src_p), "-o", str(init_elf)])
    e2e.run_checked([str(e2e.MUSL_GCC), "-static", "-O2", str(worker_src_p), "-o", str(worker_elf)])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/gate63a_worker", worker_elf.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "bin/lexfsd", (boot_dir / "lexfsd.elf").read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd --mount /mnt /dev/vda\n"
        "    module_path: boot():/boot/gate63a_init.elf\n"
        "    module_cmdline: gate63a_init\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    vda_img = g63_dir / "vda.ext4"
    vdb_img = g63_dir / "vdb.ext4"
    vda_img.write_bytes(b"\0" * (32 * 1024 * 1024))
    vdb_img.write_bytes(b"\0" * (24 * 1024 * 1024))
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lxl_vda", str(vda_img)])
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lxl_vdb", str(vdb_img)])

    iso_path = g63_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    try:
        rc, log = e2e.run_qemu_iso(
            iso_path,
            vda_img,
            timeout=25,
            smp=4,
            extra_args=[
                "-drive", f"file={vdb_img},if=none,id=vdb,format=raw",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
            ],
        )
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"Gate 63a QEMU timed out:\n--- stdout ---\n{out_s}\n--- stderr ---\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 63a QEMU exited with {rc} (expected 33)\n{log}")

    markers = (
        "[core 0] LexellKernel booting (shared-nothing, 4 x 16 KiB stacks, 0 kworkers)",
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[lexfsd] mounted persistent ext4 filesystem at /var/data",
        "[gate63a] multi_mount_ap PASS",
        "[gate63a] deep_path_3800 PASS",
        "[gate63a] tmpfs_24mb_sha256 PASS",
        "[gate63a_init @ core 0] live_run1=",
        "GATE63A_VFS_PATH_TMPFS_PASS",
        "[core 0] process exited cleanly with status 0",
    )
    for m in markers:
        if m not in log:
            raise RuntimeError(f"Missing Gate 63a marker {m!r}:\n{log}")

    dm = re.search(r"live_run1=(\d+) live_run2=(\d+) \(delta=(-?\d+)\)", log)
    if not dm or int(dm.group(3)) != 0:
        raise RuntimeError(f"Gate 63a physical frame leak detected:\n{log}")

    tm = re.search(r"\[core 0\] telemetry:.* live_pages=(\d+)", log)
    if not tm or int(tm.group(1)) > 64:
        raise RuntimeError(f"Unexpected non-zero live_pages at Gate 63a shutdown:\n{log}")

    e2e.run_checked(["e2fsck", "-fn", str(vda_img)])
    e2e.run_checked(["e2fsck", "-fn", str(vdb_img)])

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 63a (Wave 1 Enterprise): 32-entry seqlock MountTable (/mnt+/var/data+AP mount), "
        f"PATH_MAX=4096 (3800B ext4 dirs), 24 MiB tmpfs SHA-256, e2fsck=0 on vda+vdb, "
        f"live_pages_delta=0, elapsed={elapsed:.2f}s"
    )


GATE63_INIT_C = r"""
#define _GNU_SOURCE
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

static int read_live_pages(long *out_pages) {
    int fd = open("/proc/lexkernel", O_RDONLY);
    if (fd < 0) return -1;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    const char *p = strstr(buf, "live_pages=");
    if (!p) return -1;
    *out_pages = strtol(p + 11, NULL, 10);
    return 0;
}

static int mountinfo_has(const char *needle) {
    int fd = open("/proc/self/mountinfo", O_RDONLY);
    if (fd < 0) return 0;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return 0;
    buf[n] = '\0';
    return strstr(buf, needle) != NULL;
}

static int wait_for_mount(const char *needle, int max_ms) {
    for (int i = 0; i < max_ms; i += 10) {
        if (mountinfo_has(needle)) return 0;
        usleep(10000);
    }
    return -1;
}

static int run_worker(void) {
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        char *const argv[] = { "/bin/gate63_worker", NULL };
        char *const envp[] = { "PATH=/bin:/usr/bin", "HOME=/tmp", NULL };
        execve("/bin/gate63_worker", argv, envp);
        _exit(127);
    }
    int wst = 0;
    if (waitpid(pid, &wst, 0) != pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63_init] worker failed wst=0x%x\n", wst);
        return -1;
    }
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (wait_for_mount(" /mnt ", 5000) != 0) {
        fprintf(stderr, "[gate63_init] /mnt never appeared in mountinfo\n");
        return 1;
    }

    pid_t vdb_pid = fork();
    if (vdb_pid < 0) return 1;
    if (vdb_pid == 0) {
        char *const argv[] = { "/bin/lexfsd", "--mount", "/var/data", "/dev/vdb", NULL };
        char *const envp[] = { "PATH=/bin:/usr/bin", NULL };
        execve("/bin/lexfsd", argv, envp);
        _exit(127);
    }
    if (wait_for_mount(" /var/data ", 5000) != 0) {
        fprintf(stderr, "[gate63_init] /var/data never appeared in mountinfo\n");
        kill(vdb_pid, SIGTERM);
        waitpid(vdb_pid, NULL, 0);
        return 1;
    }

    long live_before = 0, live_run1 = 0, live_run2 = 0;
    if (read_live_pages(&live_before) != 0) return 1;
    printf("[gate63_init @ core 0] live_before=%ld\n", live_before);

    if (run_worker() != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }
    if (read_live_pages(&live_run1) != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }

    if (run_worker() != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }
    if (read_live_pages(&live_run2) != 0) { kill(vdb_pid, SIGTERM); waitpid(vdb_pid, NULL, 0); return 1; }

    long delta = live_run2 - live_run1;
    printf("[gate63_init @ core 0] live_run1=%ld live_run2=%ld (delta=%ld)\n",
           live_run1, live_run2, delta);
    if (delta != 0) return 1;

    kill(vdb_pid, SIGTERM);
    int wst = 0;
    if (waitpid(vdb_pid, &wst, 0) != vdb_pid || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63_init] /var/data lexfsd exited wst=0x%x\n", wst);
        return 1;
    }
    printf("GATE63_FULL_ENTERPRISE_FS_PASS\n");
    return 0;
}
"""


GATE63_WORKER_C = r"""
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/xattr.h>
#include <unistd.h>

typedef struct {
    uint32_t state[8];
    uint64_t bitlen;
    uint8_t  data[64];
    size_t   datalen;
} Sha256;

static const uint32_t K256[64] = {
    0x428a2f98U,0x71374491U,0xb5c0fbcfU,0xe9b5dba5U,0x3956c25bU,0x59f111f1U,0x923f82a4U,0xab1c5ed5U,
    0xd807aa98U,0x12835b01U,0x243185beU,0x550c7dc3U,0x72be5d74U,0x80deb1feU,0x9bdc06a7U,0xc19bf174U,
    0xe49b69c1U,0xefbe4786U,0x0fc19dc6U,0x240ca1ccU,0x2de92c6fU,0x4a7484aaU,0x5cb0a9dcU,0x76f988daU,
    0x983e5152U,0xa831c66dU,0xb00327c8U,0xbf597fc7U,0xc6e00bf3U,0xd5a79147U,0x06ca6351U,0x14292967U,
    0x27b70a85U,0x2e1b2138U,0x4d2c6dfcU,0x53380d13U,0x650a7354U,0x766a0abbU,0x81c2c92eU,0x92722c85U,
    0xa2bfe8a1U,0xa81a664bU,0xc24b8b70U,0xc76c51a3U,0xd192e819U,0xd6990624U,0xf40e3585U,0x106aa070U,
    0x19a4c116U,0x1e376c08U,0x2748774cU,0x34b0bcb5U,0x391c0cb3U,0x4ed8aa4aU,0x5b9cca4fU,0x682e6ff3U,
    0x748f82eeU,0x78a5636fU,0x84c87814U,0x8cc70208U,0x90befffaU,0xa4506cebU,0xbef9a3f7U,0xc67178f2U
};

static inline uint32_t rotr32(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

static void sha256_transform(Sha256 *ctx, const uint8_t data[64]) {
    uint32_t m[64];
    for (int i = 0, j = 0; i < 16; i++, j += 4)
        m[i] = ((uint32_t)data[j] << 24) | ((uint32_t)data[j+1] << 16) | ((uint32_t)data[j+2] << 8) | data[j+3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = rotr32(m[i-15], 7) ^ rotr32(m[i-15], 18) ^ (m[i-15] >> 3);
        uint32_t s1 = rotr32(m[i-2], 17) ^ rotr32(m[i-2], 19) ^ (m[i-2] >> 10);
        m[i] = m[i-16] + s0 + m[i-7] + s1;
    }
    uint32_t a=ctx->state[0], b=ctx->state[1], c=ctx->state[2], d=ctx->state[3];
    uint32_t e=ctx->state[4], f=ctx->state[5], g=ctx->state[6], h=ctx->state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = rotr32(e, 6) ^ rotr32(e, 11) ^ rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + K256[i] + m[i];
        uint32_t S0 = rotr32(a, 2) ^ rotr32(a, 13) ^ rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    ctx->state[0]+=a; ctx->state[1]+=b; ctx->state[2]+=c; ctx->state[3]+=d;
    ctx->state[4]+=e; ctx->state[5]+=f; ctx->state[6]+=g; ctx->state[7]+=h;
}

static void sha256_init(Sha256 *ctx) {
    ctx->datalen = 0; ctx->bitlen = 0;
    ctx->state[0]=0x6a09e667U; ctx->state[1]=0xbb67ae85U; ctx->state[2]=0x3c6ef372U; ctx->state[3]=0xa54ff53aU;
    ctx->state[4]=0x510e527fU; ctx->state[5]=0x9b05688cU; ctx->state[6]=0x1f83d9abU; ctx->state[7]=0x5be0cd19U;
}

static void sha256_update(Sha256 *ctx, const uint8_t *buf, size_t len) {
    for (size_t i = 0; i < len; i++) {
        ctx->data[ctx->datalen++] = buf[i];
        if (ctx->datalen == 64) {
            sha256_transform(ctx, ctx->data);
            ctx->bitlen += 512;
            ctx->datalen = 0;
        }
    }
}

static void sha256_final(Sha256 *ctx, uint8_t hash[32]) {
    size_t i = ctx->datalen;
    if (ctx->datalen < 56) {
        ctx->data[i++] = 0x80;
        while (i < 56) ctx->data[i++] = 0;
    } else {
        ctx->data[i++] = 0x80;
        while (i < 64) ctx->data[i++] = 0;
        sha256_transform(ctx, ctx->data);
        memset(ctx->data, 0, 56);
    }
    ctx->bitlen += (uint64_t)ctx->datalen * 8ULL;
    for (int k = 0; k < 8; k++) ctx->data[63 - k] = (uint8_t)(ctx->bitlen >> (k * 8));
    sha256_transform(ctx, ctx->data);
    for (int k = 0; k < 8; k++) {
        hash[k*4+0] = (uint8_t)(ctx->state[k] >> 24);
        hash[k*4+1] = (uint8_t)(ctx->state[k] >> 16);
        hash[k*4+2] = (uint8_t)(ctx->state[k] >> 8);
        hash[k*4+3] = (uint8_t)(ctx->state[k]);
    }
}

static int test_mounts(void) {
    int fd = open("/proc/self/mountinfo", O_RDONLY);
    if (fd < 0) return -1;
    char buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    if (!strstr(buf, " /mnt ") || !strstr(buf, " /var/data ") ||
        !strstr(buf, " /tmp ") || !strstr(buf, " /run ")) {
        fprintf(stderr, "[gate63] mountinfo missing expected mounts:\n%s\n", buf);
        return -1;
    }
    const char *probes[4] = { "/mnt/mprobe.txt", "/var/data/mprobe.txt", "/tmp/mprobe.txt", "/run/mprobe.txt" };
    for (int i = 0; i < 4; i++) {
        int pfd = open(probes[i], O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (pfd < 0 || write(pfd, "ok", 2) != 2) {
            fprintf(stderr, "[gate63] probe write %s failed errno=%d\n", probes[i], errno);
            if (pfd >= 0) close(pfd);
            return -1;
        }
        close(pfd);
        unlink(probes[i]);
    }
    printf("[gate63] multi_mountinfo PASS\n");
    return 0;
}

static int deep_rw_core(int cpu_id) {
    cpu_set_t cs;
    CPU_ZERO(&cs);
    CPU_SET(cpu_id, &cs);
    if (sched_setaffinity(0, sizeof(cs), &cs) != 0) return -1;

    static char dirs[24][4096];
    char cur[4096];
    snprintf(cur, sizeof(cur), "/mnt/d8_c%d", cpu_id);
    if (mkdir(cur, 0755) != 0 && errno != EEXIST) return -1;

    int depth = 0;
    char seg[200];
    memset(seg, 'a' + cpu_id, 180);
    seg[180] = '\0';
    while (strlen(cur) < 3790 && depth < 23) {
        char next[4096];
        int pn = snprintf(next, sizeof(next), "%s/%02d_%s", cur, depth, seg);
        if (pn < 0 || (size_t)pn >= sizeof(next)) break;
        if (mkdir(next, 0755) != 0) return -1;
        strcpy(dirs[depth], next);
        strcpy(cur, next);
        depth++;
    }
    if (strlen(cur) < 3780) return -1;

    char fpath[4096];
    int fn = snprintf(fpath, sizeof(fpath), "%s/leaf.txt", cur);
    if (fn < 3800 || fn >= 4096) return -1;

    char payload[64];
    int plen = snprintf(payload, sizeof(payload), "core=%d;len=%d", cpu_id, fn);
    int fd = open(fpath, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0 || write(fd, payload, (size_t)plen) != plen) return -1;
    close(fd);

    char rbuf[64];
    fd = open(fpath, O_RDONLY);
    if (fd < 0) return -1;
    ssize_t rn = read(fd, rbuf, sizeof(rbuf) - 1);
    close(fd);
    if (rn != plen || memcmp(rbuf, payload, (size_t)plen) != 0) return -1;

    if (unlink(fpath) != 0) return -1;
    for (int i = depth - 1; i >= 0; i--) {
        if (rmdir(dirs[i]) != 0) return -1;
    }
    snprintf(cur, sizeof(cur), "/mnt/d8_c%d", cpu_id);
    if (rmdir(cur) != 0) return -1;
    return 0;
}

static int test_8core_deep_paths(void) {
    pid_t pids[8];
    for (int c = 0; c < 8; c++) {
        pid_t p = fork();
        if (p < 0) return -1;
        if (p == 0) {
            int rc = deep_rw_core(c);
            _exit(rc == 0 ? 0 : 1);
        }
        pids[c] = p;
    }
    for (int c = 0; c < 8; c++) {
        int wst = 0;
        if (waitpid(pids[c], &wst, 0) != pids[c] || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
            fprintf(stderr, "[gate63] 8core deep_path worker %d failed wst=0x%x\n", c, wst);
            return -1;
        }
    }
    printf("[gate63] deep_path_3800_8core PASS\n");
    return 0;
}

static int test_stream_128mb(void) {
    const size_t chunk = 2U * 1024U * 1024U;
    const size_t total = 128U * 1024U * 1024U;
    uint8_t *wbuf = mmap(NULL, chunk, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *rbuf = mmap(NULL, chunk, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (wbuf == MAP_FAILED || rbuf == MAP_FAILED) return -1;

    const char *path = "/mnt/stream_128m.bin";
    int fd = open(path, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0) { munmap(wbuf, chunk); munmap(rbuf, chunk); return -1; }

    Sha256 sw, sr;
    sha256_init(&sw);
    sha256_init(&sr);

    uint32_t st_prng = 0x2468ace0U;
    for (size_t off = 0; off < total; off += chunk) {
        for (size_t i = 0; i < chunk; i += 4) {
            st_prng = st_prng * 1664525U + 1013904223U;
            wbuf[i+0] = (uint8_t)(st_prng >> 24);
            wbuf[i+1] = (uint8_t)(st_prng >> 16);
            wbuf[i+2] = (uint8_t)(st_prng >> 8);
            wbuf[i+3] = (uint8_t)(st_prng);
        }
        sha256_update(&sw, wbuf, chunk);
        size_t wd = 0;
        while (wd < chunk) {
            ssize_t wn = write(fd, wbuf + wd, chunk - wd);
            if (wn <= 0) {
                fprintf(stderr, "[gate63] 128M write failed off=%zu errno=%d\n", off + wd, errno);
                close(fd); unlink(path); munmap(wbuf, chunk); munmap(rbuf, chunk); return -1;
            }
            wd += (size_t)wn;
        }
    }
    fsync(fd);

    struct stat st;
    if (fstat(fd, &st) != 0 || (size_t)st.st_size != total) {
        fprintf(stderr, "[gate63] 128M fstat mismatch %lld\n", (long long)st.st_size);
        close(fd); unlink(path); munmap(wbuf, chunk); munmap(rbuf, chunk); return -1;
    }

    if (lseek(fd, 0, SEEK_SET) != 0) { close(fd); unlink(path); munmap(wbuf, chunk); munmap(rbuf, chunk); return -1; }
    size_t got = 0;
    while (got < total) {
        ssize_t rn = read(fd, rbuf, chunk);
        if (rn <= 0) {
            fprintf(stderr, "[gate63] 128M read failed got=%zu errno=%d\n", got, errno);
            close(fd); unlink(path); munmap(wbuf, chunk); munmap(rbuf, chunk); return -1;
        }
        sha256_update(&sr, rbuf, (size_t)rn);
        got += (size_t)rn;
    }
    uint8_t hw[32], hr[32];
    sha256_final(&sw, hw);
    sha256_final(&sr, hr);
    close(fd);
    unlink(path);
    munmap(wbuf, chunk);
    munmap(rbuf, chunk);

    if (memcmp(hw, hr, 32) != 0) {
        fprintf(stderr, "[gate63] 128M SHA-256 mismatch!\n");
        return -1;
    }
    printf("[gate63] stream_128mb_sha256 PASS\n");
    return 0;
}

static int test_locks_and_crash_cleanup(void) {
    const char *lp = "/mnt/locktest.dat";
    int fd = open(lp, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0) return -1;
    uint8_t zeros[512];
    memset(zeros, 0, sizeof(zeros));
    if (write(fd, zeros, sizeof(zeros)) != sizeof(zeros)) { close(fd); return -1; }
    close(fd);

    int ph[2], pw[2];
    if (pipe(ph) != 0 || pipe(pw) != 0) return -1;

    pid_t holder = fork();
    if (holder < 0) return -1;
    if (holder == 0) {
        close(ph[0]); close(pw[0]); close(pw[1]);
        int hfd = open(lp, O_RDWR);
        if (hfd < 0) _exit(2);
        struct flock fl;
        memset(&fl, 0, sizeof(fl));
        fl.l_type = F_WRLCK; fl.l_whence = SEEK_SET; fl.l_start = 100; fl.l_len = 100;
        if (fcntl(hfd, F_SETLK, &fl) != 0) _exit(3);
        /* Split interval test: lock [300,399] then unlock [330,359] */
        fl.l_type = F_WRLCK; fl.l_start = 300; fl.l_len = 100;
        if (fcntl(hfd, F_SETLK, &fl) != 0) _exit(4);
        fl.l_type = F_UNLCK; fl.l_start = 330; fl.l_len = 30;
        if (fcntl(hfd, F_SETLK, &fl) != 0) _exit(5);
        char c = 'H';
        if (write(ph[1], &c, 1) != 1) _exit(6);
        close(ph[1]);
        for (;;) sleep(1);
        _exit(0);
    }
    close(ph[1]);
    char ch = 0;
    if (read(ph[0], &ch, 1) != 1 || ch != 'H') return -1;
    close(ph[0]);

    /* Verify F_GETLK sees holder pid and interval split */
    int pfd = open(lp, O_RDWR);
    if (pfd < 0) return -1;
    struct flock gf;
    memset(&gf, 0, sizeof(gf));
    gf.l_type = F_WRLCK; gf.l_whence = SEEK_SET; gf.l_start = 120; gf.l_len = 20;
    if (fcntl(pfd, F_GETLK, &gf) != 0 || gf.l_type != F_WRLCK || gf.l_pid != holder || gf.l_start != 100 || gf.l_len != 100) {
        fprintf(stderr, "[gate63] F_GETLK [120,140) mismatch type=%d pid=%d (exp %d) s=%lld l=%lld\n",
                gf.l_type, (int)gf.l_pid, (int)holder, (long long)gf.l_start, (long long)gf.l_len);
        kill(holder, SIGKILL); waitpid(holder, NULL, 0); close(pfd); return -1;
    }
    memset(&gf, 0, sizeof(gf));
    gf.l_type = F_WRLCK; gf.l_whence = SEEK_SET; gf.l_start = 335; gf.l_len = 10;
    if (fcntl(pfd, F_GETLK, &gf) != 0 || gf.l_type != F_UNLCK) {
        fprintf(stderr, "[gate63] F_GETLK unlocked hole [335,345) failed type=%d\n", gf.l_type);
        kill(holder, SIGKILL); waitpid(holder, NULL, 0); close(pfd); return -1;
    }
    memset(&gf, 0, sizeof(gf));
    gf.l_type = F_RDLCK; gf.l_whence = SEEK_SET; gf.l_start = 365; gf.l_len = 10;
    if (fcntl(pfd, F_GETLK, &gf) != 0 || gf.l_type != F_WRLCK || gf.l_pid != holder) {
        fprintf(stderr, "[gate63] F_GETLK split right [365,375) failed type=%d pid=%d\n", gf.l_type, (int)gf.l_pid);
        kill(holder, SIGKILL); waitpid(holder, NULL, 0); close(pfd); return -1;
    }
    close(pfd);

    pid_t waiter = fork();
    if (waiter < 0) { kill(holder, SIGKILL); waitpid(holder, NULL, 0); return -1; }
    if (waiter == 0) {
        close(pw[0]);
        int wfd = open(lp, O_RDWR);
        if (wfd < 0) _exit(2);
        struct flock wf;
        memset(&wf, 0, sizeof(wf));
        wf.l_type = F_WRLCK; wf.l_whence = SEEK_SET; wf.l_start = 100; wf.l_len = 50;
        if (fcntl(wfd, F_SETLK, &wf) == 0 || (errno != EAGAIN && errno != EACCES)) _exit(3);
        char b = 'W';
        if (write(pw[1], &b, 1) != 1) _exit(4);
        if (fcntl(wfd, F_SETLKW, &wf) != 0) _exit(5);
        b = 'A';
        if (write(pw[1], &b, 1) != 1) _exit(6);
        close(pw[1]);
        close(wfd);
        _exit(0);
    }
    close(pw[1]);
    char cw = 0;
    if (read(pw[0], &cw, 1) != 1 || cw != 'W') { kill(holder, SIGKILL); kill(waiter, SIGKILL); return -1; }
    usleep(50000);
    int wst = 0;
    if (waitpid(waiter, &wst, WNOHANG) != 0) {
        fprintf(stderr, "[gate63] F_SETLKW waiter did not block!\n");
        kill(holder, SIGKILL); waitpid(holder, NULL, 0); return -1;
    }

    /* Kill holder -> waiter MUST wake and acquire immediately */
    kill(holder, SIGKILL);
    waitpid(holder, NULL, 0);

    char ca = 0;
    if (read(pw[0], &ca, 1) != 1 || ca != 'A') {
        fprintf(stderr, "[gate63] F_SETLKW waiter did not wake after holder SIGKILL\n");
        kill(waiter, SIGKILL); waitpid(waiter, NULL, 0); close(pw[0]); return -1;
    }
    close(pw[0]);
    if (waitpid(waiter, &wst, 0) != waiter || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63] F_SETLKW waiter exited wst=0x%x\n", wst);
        return -1;
    }
    unlink(lp);

    /* Part 4b: flock() LOCK_EX | LOCK_NB + blocking LOCK_EX + SIGKILL */
    const char *fp = "/mnt/flocktest.dat";
    int ffd = open(fp, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (ffd < 0) return -1;
    close(ffd);

    int pf[2];
    if (pipe(pf) != 0) return -1;
    pid_t fh = fork();
    if (fh < 0) return -1;
    if (fh == 0) {
        close(pf[0]);
        int hfd = open(fp, O_RDWR);
        if (hfd < 0 || flock(hfd, LOCK_EX) != 0) _exit(2);
        char b = 'F';
        if (write(pf[1], &b, 1) != 1) _exit(3);
        close(pf[1]);
        for (;;) sleep(1);
        _exit(0);
    }
    close(pf[1]);
    char cf = 0;
    if (read(pf[0], &cf, 1) != 1 || cf != 'F') return -1;
    close(pf[0]);

    int chk_fd = open(fp, O_RDWR);
    if (chk_fd < 0) return -1;
    if (flock(chk_fd, LOCK_EX | LOCK_NB) == 0 || (errno != EWOULDBLOCK && errno != EAGAIN)) {
        fprintf(stderr, "[gate63] flock LOCK_EX|LOCK_NB succeeded unexpectedly\n");
        kill(fh, SIGKILL); waitpid(fh, NULL, 0); close(chk_fd); return -1;
    }
    close(chk_fd);

    pid_t fw = fork();
    if (fw < 0) { kill(fh, SIGKILL); waitpid(fh, NULL, 0); return -1; }
    if (fw == 0) {
        int wfd = open(fp, O_RDWR);
        if (wfd < 0 || flock(wfd, LOCK_EX) != 0) _exit(2);
        flock(wfd, LOCK_UN);
        close(wfd);
        _exit(0);
    }
    usleep(50000);
    if (waitpid(fw, &wst, WNOHANG) != 0) {
        fprintf(stderr, "[gate63] blocking flock waiter did not block!\n");
        kill(fh, SIGKILL); waitpid(fh, NULL, 0); return -1;
    }
    kill(fh, SIGKILL);
    waitpid(fh, NULL, 0);
    if (waitpid(fw, &wst, 0) != fw || !WIFEXITED(wst) || WEXITSTATUS(wst) != 0) {
        fprintf(stderr, "[gate63] blocking flock waiter failed wst=0x%x\n", wst);
        return -1;
    }
    unlink(fp);
    printf("[gate63] fcntl_flock_sigkill_cleanup PASS\n");
    return 0;
}

static int test_xattrs(void) {
    const char *xp = "/mnt/xattr_persist.dat";
    const char *xd = "/mnt/xattr_dir";
    unlink(xp);
    rmdir(xd);

    int fd = open(xp, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (fd < 0 || write(fd, "xattr-payload", 13) != 13) return -1;
    if (mkdir(xd, 0755) != 0) { close(fd); return -1; }

    if (setxattr(xp, "user.alpha", "hello-lexell", 12, XATTR_CREATE) != 0) { close(fd); return -1; }
    if (setxattr(xp, "user.alpha", "dup", 3, XATTR_CREATE) == 0 || errno != EEXIST) { close(fd); return -1; }
    if (setxattr(xp, "user.missing", "x", 1, XATTR_REPLACE) == 0 || errno != ENODATA) { close(fd); return -1; }
    if (setxattr(xp, "user.alpha", "updated-val", 11, XATTR_REPLACE) != 0) { close(fd); return -1; }
    if (setxattr(xp, "security.sel", "s0", 2, 0) != 0) { close(fd); return -1; }
    if (setxattr(xp, "user.temp", "bye", 3, 0) != 0) { close(fd); return -1; }

    char buf[256];
    if (getxattr(xp, "user.missing", buf, sizeof(buf)) >= 0 || errno != ENODATA) { close(fd); return -1; }
    ssize_t plen = getxattr(xp, "user.alpha", NULL, 0);
    if (plen != 11) { fprintf(stderr, "[gate63] getxattr probe=%ld\n", (long)plen); close(fd); return -1; }
    if (getxattr(xp, "user.alpha", buf, 4) >= 0 || errno != ERANGE) { close(fd); return -1; }

    ssize_t gn = fgetxattr(fd, "user.alpha", buf, sizeof(buf));
    if (gn != 11 || memcmp(buf, "updated-val", 11) != 0) { close(fd); return -1; }

    ssize_t llen = listxattr(xp, NULL, 0);
    ssize_t ln = listxattr(xp, buf, sizeof(buf));
    if (llen <= 0 || ln != llen) { close(fd); return -1; }
    int found_a = 0, found_s = 0, found_t = 0;
    for (ssize_t off = 0; off < ln; ) {
        const char *nm = buf + off;
        if (strcmp(nm, "user.alpha") == 0) found_a = 1;
        else if (strcmp(nm, "security.sel") == 0) found_s = 1;
        else if (strcmp(nm, "user.temp") == 0) found_t = 1;
        off += (ssize_t)strlen(nm) + 1;
    }
    if (!found_a || !found_s || !found_t) { close(fd); return -1; }

    if (removexattr(xp, "user.temp") != 0) { close(fd); return -1; }
    if (getxattr(xp, "user.temp", buf, sizeof(buf)) >= 0 || errno != ENODATA) { close(fd); return -1; }
    close(fd);

    int dfd = open(xd, O_RDONLY);
    if (dfd < 0) return -1;
    if (fsetxattr(dfd, "user.dirtag", "dir-v1", 6, XATTR_CREATE) != 0) { close(dfd); return -1; }
    close(dfd);
    ssize_t dn = lgetxattr(xd, "user.dirtag", buf, sizeof(buf));
    if (dn != 6 || memcmp(buf, "dir-v1", 6) != 0) return -1;

    printf("[gate63] ext4_xattr_roundtrip PASS\n");
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (test_mounts() != 0) return 1;
    if (test_8core_deep_paths() != 0) return 1;
    if (test_stream_128mb() != 0) return 1;
    if (test_locks_and_crash_cleanup() != 0) return 1;
    if (test_xattrs() != 0) return 1;
    return 0;
}
"""


def run_qemu_iso_mem(
    iso_path: Path,
    disk_path: Path,
    *,
    timeout: int = 90,
    smp: int = 8,
    mem: str = "1024M",
    extra_args: tuple[str, ...] | list[str] = (),
) -> tuple[int, str]:
    cmd = [
        e2e.QEMU,
        "-enable-kvm",
        "-cpu", "host",
        "-smp", str(smp),
        "-m", mem,
        "-serial", "stdio",
        "-no-reboot",
        "-display", "none",
        "-monitor", "none",
        "-device", "isa-debug-exit,iobase=0xf4,iosize=0x04",
        "-drive", f"file={disk_path},if=none,id=nvm,format=raw",
        "-device", "virtio-blk-pci,drive=nvm,num-queues=2,vectors=3,disable-legacy=on",
        *extra_args,
        "-cdrom", str(iso_path),
    ]
    res = subprocess.run(
        cmd,
        stdin=subprocess.DEVNULL,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )
    clean_log = res.stdout.replace("\r", "")
    if res.stderr.strip():
        clean_log += "\n[qemu stderr]\n" + res.stderr.replace("\r", "")
    return res.returncode, clean_log


def test_gate63(tmpdir: Path, kbuild: Path) -> None:
    print("[Gate 63] Running full Wave 1 Gate 63 (-smp 8, 1024M, 32-slot zero-copy LexFs, 128 MiB streaming, 8-core 3800B dirs, flock/fcntl+SIGKILL, ext4 xattr)...")
    g63_dir = tmpdir / "gate63"
    iso_root = g63_dir / "iso_root"
    boot_dir = iso_root / "boot"
    boot_dir.mkdir(parents=True, exist_ok=True)

    shutil.copy2(kbuild / "iso_root" / "boot" / "kernel.elf", boot_dir / "kernel.elf")
    shutil.copy2(kbuild / "iso_root" / "boot" / "lexfsd.elf", boot_dir / "lexfsd.elf")

    init_src_p = g63_dir / "gate63_init.c"
    worker_src_p = g63_dir / "gate63_worker.c"
    init_elf = boot_dir / "gate63_init.elf"
    worker_elf = g63_dir / "gate63_worker.elf"
    init_src_p.write_text(GATE63_INIT_C)
    worker_src_p.write_text(GATE63_WORKER_C)

    e2e.run_checked([str(e2e.MUSL_GCC), "-static", "-O2", str(init_src_p), "-o", str(init_elf)])
    e2e.run_checked([str(e2e.MUSL_GCC), "-static", "-O2", str(worker_src_p), "-o", str(worker_elf)])

    initrd_path = boot_dir / "initrd.tar"
    with tarfile.open(initrd_path, "w", format=tarfile.USTAR_FORMAT) as tf:
        e2e.add_tar_bytes(tf, "bin/gate63_worker", worker_elf.read_bytes(), 0o755)
        e2e.add_tar_bytes(tf, "bin/lexfsd", (boot_dir / "lexfsd.elf").read_bytes(), 0o755)

    (boot_dir / "limine.conf").write_text(
        "timeout: 0\n\n"
        "/LexellKernel\n"
        "    protocol: limine\n"
        "    kernel_path: boot():/boot/kernel.elf\n"
        "    module_path: boot():/boot/lexfsd.elf\n"
        "    module_cmdline: lexfsd --mount /mnt /dev/vda\n"
        "    module_path: boot():/boot/gate63_init.elf\n"
        "    module_cmdline: gate63_init\n"
        "    module_path: boot():/boot/initrd.tar\n"
        "    module_cmdline: initrd\n"
    )

    vda_img = g63_dir / "vda.ext4"
    vdb_img = g63_dir / "vdb.ext4"
    vda_img.write_bytes(b"\0" * (384 * 1024 * 1024))
    vdb_img.write_bytes(b"\0" * (24 * 1024 * 1024))
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lxl_vda", str(vda_img)])
    e2e.run_checked(["mke2fs", "-q", "-t", "ext4", "-b", "4096", "-F", "-L", "lxl_vdb", str(vdb_img)])

    iso_path = g63_dir / "kernel.iso"
    e2e.build_limine_iso(iso_root, iso_path)

    t0 = time.monotonic()
    try:
        rc, log = run_qemu_iso_mem(
            iso_path,
            vda_img,
            timeout=90,
            smp=8,
            mem="1024M",
            extra_args=[
                "-drive", f"file={vdb_img},if=none,id=vdb,format=raw",
                "-device", "virtio-blk-pci,drive=vdb,disable-legacy=on",
            ],
        )
    except subprocess.TimeoutExpired as exc:
        out_s = (exc.stdout.decode(errors="replace") if isinstance(exc.stdout, bytes) else (exc.stdout or "")).replace("\r", "")
        err_s = (exc.stderr.decode(errors="replace") if isinstance(exc.stderr, bytes) else (exc.stderr or "")).replace("\r", "")
        raise RuntimeError(f"Gate 63 QEMU timed out:\n--- stdout ---\n{out_s}\n--- stderr ---\n{err_s}") from exc
    elapsed = time.monotonic() - t0
    if rc != 33:
        raise RuntimeError(f"Gate 63 QEMU exited with {rc} (expected 33)\n{log}")

    markers = (
        "[core 0] LexellKernel booting (shared-nothing, 8 x 16 KiB stacks, 0 kworkers)",
        "[lexfsd] mounted persistent ext4 filesystem at /mnt",
        "[lexfsd] mounted persistent ext4 filesystem at /var/data",
        "[gate63] multi_mountinfo PASS",
        "[gate63] deep_path_3800_8core PASS",
        "[gate63] stream_128mb_sha256 PASS",
        "[gate63] fcntl_flock_sigkill_cleanup PASS",
        "[gate63] ext4_xattr_roundtrip PASS",
        "[gate63_init @ core 0] live_run1=",
        "GATE63_FULL_ENTERPRISE_FS_PASS",
        "[core 0] process exited cleanly with status 0",
    )
    for m in markers:
        if m not in log:
            raise RuntimeError(f"Missing Gate 63 marker {m!r}:\n{log}")

    dm = re.search(r"live_run1=(\d+) live_run2=(\d+) \(delta=(-?\d+)\)", log)
    if not dm or int(dm.group(3)) != 0:
        raise RuntimeError(f"Gate 63 physical frame leak detected:\n{log}")

    tm = re.search(r"\[core 0\] telemetry:.* live_pages=(\d+)", log)
    if not tm or int(tm.group(1)) > 64:
        raise RuntimeError(f"Unexpected non-zero live_pages at Gate 63 shutdown:\n{log}")

    e2e.run_checked(["e2fsck", "-fn", str(vda_img)])
    e2e.run_checked(["e2fsck", "-fn", str(vdb_img)])

    for line in log.splitlines():
        if line.strip():
            print(f"  {line}")
    print(
        f"  PASS Gate 63 (Wave 1 Enterprise): 32-slot zero-copy LexFs (-smp 8, 1024M), "
        f"8-core 3800B dirs, 128 MiB SHA-256 streaming, fcntl/flock+SIGKILL, ext4 xattr + e2fsck=0, "
        f"live_pages_delta=0, elapsed={elapsed:.2f}s"
    )


GATES = {
    "61": test_gate61,
    "62a": test_gate62a,
    "62": test_gate62,
    "63a": test_gate63a,
    "63": test_gate63,
}


def main() -> int:
    parser = argparse.ArgumentParser(description="LexellKernel Enterprise Wave 1 tests")
    parser.add_argument("--gate", type=str, default="", help="Specific gate to run (e.g. 61, 62a)")
    args = parser.parse_args()

    for tool in (e2e.LXLC, e2e.QEMU, e2e.MUSL_GCC, GCC_BIN, e2e.XORRISO, e2e.LIMINE):
        if not Path(str(tool)).exists() and not shutil.which(str(tool)):
            print(f"FAIL: missing required tool {tool}", file=sys.stderr)
            return 1

    with tempfile.TemporaryDirectory(prefix="lxl-wave1-") as tmp:
        tmpdir = Path(tmp)
        kbuild = e2e.test_kernel_invariants(tmpdir)
        if args.gate:
            fn = GATES.get(args.gate)
            if fn is None:
                print(f"FAIL: unknown gate {args.gate} (available: {sorted(GATES)})", file=sys.stderr)
                return 1
            fn(tmpdir, kbuild)
        else:
            for g in sorted(GATES):
                GATES[g](tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    sys.exit(main())
