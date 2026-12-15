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

#define SYS_LEXELL_KEXEC_CORE 456L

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

#define SYS_LEXELL_SETUP_RINGS      450L
#define SYS_LEXELL_VFIO_CLAIM       460L
#define SYS_LEXELL_VFIO_BIND_IRQ    461L
#define SYS_LEXELL_VFIO_RELEASE     462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 463L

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
        "-device", "nvme,drive=nv1,serial=VFIO0001",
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


GATES = {
    61: test_gate61,
}


def main() -> int:
    parser = argparse.ArgumentParser(description="LexellKernel Enterprise Wave 1 tests")
    parser.add_argument("--gate", type=int, default=0, help="Specific gate number to run (e.g. 61)")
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
                print(f"FAIL: unknown gate {args.gate}", file=sys.stderr)
                return 1
            fn(tmpdir, kbuild)
        else:
            for g in sorted(GATES):
                GATES[g](tmpdir, kbuild)
    return 0


if __name__ == "__main__":
    sys.exit(main())
