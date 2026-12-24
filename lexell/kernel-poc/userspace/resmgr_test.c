/* userspace/resmgr_test.c -- Live KVM Gate RESMGR:
 * QNX-style Generic Ring-3 Resource Manager over the 32-slot pipelined LexFS SHM channel.
 *
 * Exercises:
 *   1. Mounting /dev/lexres_test with LEXFS_MOUNT_F_RESMGR | LEXFS_MOUNT_F_V4 (5)
 *      via SYS_LEXELL_FS_MOUNT (1465) with lightweight arenas (bulk_wr/bulk_rd = 0).
 *   2. Standard Linux POSIX open("/dev/lexres_test", O_RDWR) + stat() + fstat() -> S_IFCHR.
 *   3. write() + read() round-trip + O_NONBLOCK read returning -EAGAIN when empty.
 *   4. ioctl():
 *      - _IO('L', 1)                   (_IOC_NONE, scalar arg -> returns arg * 3)
 *      - _IOW('L', 2, struct res_cfg)  (_IOC_WRITE, set device config)
 *      - _IOR('L', 3, struct res_cfg)  (_IOC_READ, get device config)
 *      - _IOWR('L', 4, struct res_xform) (_IOC_READ|_IOC_WRITE, in-place transform)
 *      - unknown cmd -> -ENOTTY
 *   5. poll() blocking until daemon asynchronously pushes LEXFS_WAKE_F_POLL_READY | (POLLIN << 32) | ino
 *      into wake_tokens -> immediate wake -> read() retrieves async message.
 *   6. epoll_create1() + epoll_ctl(EPOLL_CTL_ADD) + epoll_wait() blocking until daemon pushes
 *      LEXFS_WAKE_F_POLL_READY | (POLLIN << 32) | ino -> immediate wake -> read() succeeds.
 *   7. Multi-core AP thread (pthread on AP core 1) performing open, _IOWR ioctl, write/read,
 *      and epoll_wait() transparently against the Core-0 Resource Manager daemon.
 *   8. Clean daemon exit -> mount removed -> client open() returns -ENOENT and open fd read()/ioctl()
 *      returns -EIO (zero hang, zero leaked frames).
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT     1465
#define SYS_LEXELL_FS_POLL      1466

#define LEXFS_SHM_MAGIC         0x4C584653U
#define LEXFS_SHM_VERSION_V4    4U
#define LEXFS_SHM_V4_PAGES      7U
#define LEXFS_SHM_V4_SIZE       (LEXFS_SHM_V4_PAGES * 4096U)
#define LEXFS_CHAN_SLOTS        32U
#define LEXFS_PATH_SLOT_SPAN    8192U
#define LEXFS_DATA_SLOT_SPAN    65536U
#define LEXFS_DATA_MAX          65536U

#define LEXFS_MOUNT_F_RESMGR    1UL
#define LEXFS_MOUNT_F_V4        4UL
#define LEXFS_WAKE_F_POLL_READY (1ULL << 63)
#define LEXFS_POLL_CURSOR_VALID 0x10000ULL

enum {
    OP_LOOKUP      = 1,
    OP_STAT        = 2,
    OP_OPEN_CREATE = 3,
    OP_READ        = 4,
    OP_WRITE       = 5,
    OP_SHUTDOWN    = 17,
    OP_IOCTL       = 29,
    OP_POLL        = 30,
};

struct lexfs_chan_ctrl {
    uint32_t req_head;
    uint32_t req_tail;
    uint32_t resp_head;
    uint32_t resp_tail;
    uint32_t wake_head;
    uint32_t wake_tail;
    uint64_t path_arena_va;
    uint64_t data_arena_va;
    uint64_t bulk_wr_va;
    uint64_t bulk_rd_va;
    uint32_t shutdown_flag;
    uint32_t pad;
    uint32_t req_ring[32];
    uint32_t resp_ring[32];
    uint64_t wake_tokens[64];
};
_Static_assert(sizeof(struct lexfs_chan_ctrl) == 832, "LexFsChanCtrl size mismatch");

struct lexfs_shm_hdr {
    uint32_t magic;
    uint32_t version;
    uint32_t req_seq;
    uint32_t op;
    uint32_t flags;
    uint32_t ino;
    uint64_t offset;
    uint64_t length;
    uint32_t mode;
    uint32_t path_len;
    uint32_t path2_len;
    uint32_t pad0;
    int64_t  resp_status;
    uint32_t resp_ino;
    uint32_t resp_mode;
    uint64_t resp_size;
    uint32_t resp_nlink;
    uint32_t resp_data_len;
    uint64_t resp_next_cursor;
    uint8_t  path[256];
    uint8_t  path2[256];
    uint64_t cache_bytes;
    uint64_t cache_hits;
    uint64_t cache_misses;
    uint64_t pinned_ro_pages;
};
_Static_assert(sizeof(struct lexfs_shm_hdr) == 640, "LexFsShmHdr size mismatch");

/* Custom device ioctl definitions */
struct res_cfg {
    uint32_t gain;
    uint32_t mode_bits;
};

struct res_xform {
    uint32_t a;
    uint32_t b;
    uint32_t sum;
    uint32_t prod;
};

#define RES_IOCTL_SCALAR      _IO('L', 1)
#define RES_IOCTL_SET_CFG     _IOW('L', 2, struct res_cfg)
#define RES_IOCTL_GET_CFG     _IOR('L', 3, struct res_cfg)
#define RES_IOCTL_XFORM       _IOWR('L', 4, struct res_xform)
#define RES_IOCTL_ARM_ASYNC   _IO('L', 5)
#define RES_IOCTL_QUIT_DAEMON _IO('L', 6)
#define RES_IOCTL_UNKNOWN     _IO('L', 99)

#define DEV_PATH "/dev/lexres_test"
#define DEV_INO  77U

static struct lexfs_shm_hdr *slot_hdr(uint8_t *shm, uint32_t cslot) {
    uint32_t page_idx = 1U + (cslot / 6U);
    uint32_t off = (cslot % 6U) * 640U;
    return (struct lexfs_shm_hdr *)(shm + page_idx * 4096U + off);
}

static void push_wake_ready(struct lexfs_chan_ctrl *ctrl, uint32_t ino, uint16_t revents) {
    uint32_t t = ctrl->wake_tail;
    ctrl->wake_tokens[t & 63U] = LEXFS_WAKE_F_POLL_READY | ((uint64_t)revents << 32) | (uint64_t)ino;
    __atomic_store_n(&ctrl->wake_tail, t + 1U, __ATOMIC_RELEASE);
}

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

static int run_daemon(int ready_wr_fd) {
    uint8_t *shm = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE,
                        MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED) {
        fprintf(stderr, "[resmgrd] mmap shm failed errno=%d\n", errno);
        return 10;
    }
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    uint8_t *path_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (path_arena == MAP_FAILED || data_arena == MAP_FAILED) {
        fprintf(stderr, "[resmgrd] mmap arenas failed\n");
        return 11;
    }

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + 640);
    ctrl->path_arena_va = (uint64_t)(uintptr_t)path_arena;
    ctrl->data_arena_va = (uint64_t)(uintptr_t)data_arena;
    ctrl->bulk_wr_va = 0; /* lightweight RESMGR without 128 MiB bulk arenas */
    ctrl->bulk_rd_va = 0;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, DEV_PATH, shm,
                          LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_RESMGR);
    if (handle <= 0) {
        fprintf(stderr, "[resmgrd] SYS_LEXELL_FS_MOUNT(%s) failed rc=%ld errno=%d\n",
                DEV_PATH, handle, errno);
        return 12;
    }
    printf("[resmgrd] mounted %s handle=0x%lx (RESMGR|V4)\n", DEV_PATH, (unsigned long)handle);

    char ok = 'R';
    if (write(ready_wr_fd, &ok, 1) != 1) return 13;
    close(ready_wr_fd);

    uint8_t dev_buf[1024];
    size_t dev_len = 0;
    struct res_cfg cfg = { .gain = 1, .mode_bits = 0 };
    int async_armed = 0;
    int async_seq = 0;
    int quit_req = 0;
    int poll_ops_seen = 0;
    int ioctl_ops_seen = 0;

    while (!quit_req) {
        long prc;
        if (async_armed) {
            /* Non-blocking drain (mode=2), wait 20ms, then push async data + readiness token */
            prc = syscall(SYS_LEXELL_FS_POLL, handle, 2L);
            if (prc < 0) break;
            if (ctrl->req_head == ctrl->req_tail) {
                sleep_ms(20);
                async_seq++;
                dev_len = (size_t)snprintf((char *)dev_buf, sizeof(dev_buf),
                                           "async-event-%d", async_seq);
                async_armed = 0;
                push_wake_ready(ctrl, DEV_INO, (uint16_t)(POLLIN | POLLOUT));
                /* Flush readiness token immediately so blocked poll()/epoll_wait() wakes now */
                prc = syscall(SYS_LEXELL_FS_POLL, handle, 2L);
                if (prc < 0) break;
                continue;
            }
        } else {
            prc = syscall(SYS_LEXELL_FS_POLL, handle, 1L);
            if (prc < 0) break;
        }

        while (ctrl->req_head != ctrl->req_tail) {
            uint32_t cslot = ctrl->req_ring[ctrl->req_head & 31U];
            ctrl->req_head++;
            struct lexfs_shm_hdr *hdr = slot_hdr(shm, cslot);
            uint8_t *dbuf = data_arena + (size_t)cslot * LEXFS_DATA_SLOT_SPAN;

            hdr->resp_status = 0;
            hdr->resp_ino = DEV_INO;
            hdr->resp_mode = S_IFCHR | 0666U;
            hdr->resp_size = (uint64_t)dev_len;
            hdr->resp_nlink = 1;
            hdr->resp_data_len = 0;
            hdr->resp_next_cursor = 0;

            switch (hdr->op) {
            case OP_LOOKUP:
            case OP_STAT:
                if (hdr->path_len != 0 && hdr->ino == 0) {
                    hdr->resp_status = -ENOENT;
                } else {
                    hdr->resp_status = 0;
                    hdr->resp_ino = DEV_INO;
                    hdr->resp_mode = S_IFCHR | 0666U;
                    hdr->resp_size = (uint64_t)dev_len;
                    hdr->resp_nlink = 1;
                }
                break;

            case OP_OPEN_CREATE:
                if (hdr->path_len != 0) {
                    hdr->resp_status = -ENOENT;
                } else {
                    uint16_t rev = (uint16_t)(POLLOUT | (dev_len > 0 ? POLLIN : 0));
                    hdr->resp_status = 0;
                    hdr->resp_ino = DEV_INO;
                    hdr->resp_mode = S_IFCHR | 0666U;
                    hdr->resp_size = (uint64_t)dev_len;
                    hdr->resp_nlink = 1;
                    hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)rev;
                }
                break;

            case OP_WRITE: {
                size_t n = (size_t)hdr->length;
                if (n > sizeof(dev_buf)) n = sizeof(dev_buf);
                memcpy(dev_buf, dbuf, n);
                dev_len = n;
                hdr->resp_status = (int64_t)n;
                hdr->resp_next_cursor = (uint64_t)n;
                push_wake_ready(ctrl, DEV_INO, (uint16_t)(POLLIN | POLLOUT));
                break;
            }

            case OP_READ: {
                if (dev_len == 0) {
                    if (hdr->flags & O_NONBLOCK) {
                        hdr->resp_status = -EAGAIN;
                    } else {
                        hdr->resp_status = 0;
                        hdr->resp_data_len = 0;
                    }
                    hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)POLLOUT;
                } else {
                    size_t take = (size_t)hdr->length;
                    if (take > dev_len) take = dev_len;
                    memcpy(dbuf, dev_buf, take);
                    if (take < dev_len) {
                        memmove(dev_buf, dev_buf + take, dev_len - take);
                        dev_len -= take;
                    } else {
                        dev_len = 0;
                    }
                    hdr->resp_status = (int64_t)take;
                    hdr->resp_data_len = (uint32_t)take;
                    uint16_t rev = (uint16_t)(POLLOUT | (dev_len > 0 ? POLLIN : 0));
                    hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)rev;
                }
                break;
            }

            case OP_IOCTL: {
                ioctl_ops_seen++;
                uint32_t cmd = (uint32_t)hdr->offset;
                if (cmd == (uint32_t)RES_IOCTL_SCALAR) {
                    hdr->resp_status = (int64_t)(hdr->length * 3ULL);
                } else if (cmd == (uint32_t)RES_IOCTL_SET_CFG) {
                    if (hdr->length < sizeof(struct res_cfg)) {
                        hdr->resp_status = -EINVAL;
                    } else {
                        memcpy(&cfg, dbuf, sizeof(struct res_cfg));
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)RES_IOCTL_GET_CFG) {
                    if (hdr->length < sizeof(struct res_cfg)) {
                        hdr->resp_status = -EINVAL;
                    } else {
                        memcpy(dbuf, &cfg, sizeof(struct res_cfg));
                        hdr->resp_data_len = (uint32_t)sizeof(struct res_cfg);
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)RES_IOCTL_XFORM) {
                    if (hdr->length < sizeof(struct res_xform)) {
                        hdr->resp_status = -EINVAL;
                    } else {
                        struct res_xform xf;
                        memcpy(&xf, dbuf, sizeof(xf));
                        xf.sum = (xf.a + xf.b) * cfg.gain;
                        xf.prod = xf.a * xf.b;
                        memcpy(dbuf, &xf, sizeof(xf));
                        hdr->resp_data_len = (uint32_t)sizeof(xf);
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)RES_IOCTL_ARM_ASYNC) {
                    dev_len = 0;
                    async_armed = 1;
                    hdr->resp_status = 0;
                    hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)POLLOUT;
                } else if (cmd == (uint32_t)RES_IOCTL_QUIT_DAEMON) {
                    quit_req = 1;
                    hdr->resp_status = 0;
                } else {
                    hdr->resp_status = -ENOTTY;
                }
                break;
            }

            case OP_POLL: {
                poll_ops_seen++;
                uint16_t rev = (uint16_t)(POLLOUT | (dev_len > 0 ? POLLIN : 0));
                hdr->resp_status = (int64_t)rev;
                break;
            }

            case OP_SHUTDOWN:
                quit_req = 1;
                hdr->resp_status = 0;
                break;

            default:
                hdr->resp_status = -ENOSYS;
                break;
            }

            ctrl->resp_ring[ctrl->resp_tail & 31U] = cslot;
            __atomic_store_n(&ctrl->resp_tail, ctrl->resp_tail + 1U, __ATOMIC_RELEASE);
        }

        if (quit_req) {
            /* Flush final response before exiting cleanly */
            (void)syscall(SYS_LEXELL_FS_POLL, handle, 2L);
            break;
        }
    }

    printf("[resmgrd] clean shutdown (ioctls=%d op_polls=%d)\n", ioctl_ops_seen, poll_ops_seen);
    return 0;
}

static void *ap_client_worker(void *arg) {
    (void)arg;
    int fd = open(DEV_PATH, O_RDWR);
    if (fd < 0) {
        fprintf(stderr, "[resmgr_ap] open failed errno=%d\n", errno);
        return (void *)1L;
    }
    struct res_xform xf = { .a = 7, .b = 9, .sum = 0, .prod = 0 };
    if (ioctl(fd, RES_IOCTL_XFORM, &xf) != 0) {
        fprintf(stderr, "[resmgr_ap] ioctl XFORM failed errno=%d\n", errno);
        close(fd);
        return (void *)2L;
    }
    if (xf.sum != (7U + 9U) * 5U || xf.prod != 63U) {
        fprintf(stderr, "[resmgr_ap] bad XFORM sum=%u prod=%u\n", xf.sum, xf.prod);
        close(fd);
        return (void *)3L;
    }
    /* Test cross-core epoll_wait with async wakeup */
    if (ioctl(fd, RES_IOCTL_ARM_ASYNC, 0) != 0) {
        fprintf(stderr, "[resmgr_ap] ARM_ASYNC failed errno=%d\n", errno);
        close(fd);
        return (void *)4L;
    }
    int ep = epoll_create1(0);
    if (ep < 0) { close(fd); return (void *)5L; }
    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.u64 = 0xCAFEBABEULL;
    if (epoll_ctl(ep, EPOLL_CTL_ADD, fd, &ev) != 0) {
        fprintf(stderr, "[resmgr_ap] epoll_ctl failed errno=%d\n", errno);
        close(ep); close(fd);
        return (void *)6L;
    }
    struct epoll_event out;
    int n = epoll_wait(ep, &out, 1, 2000);
    if (n != 1 || !(out.events & EPOLLIN) || out.data.u64 != 0xCAFEBABEULL) {
        fprintf(stderr, "[resmgr_ap] epoll_wait failed n=%d ev=0x%x data=0x%llx\n",
                n, out.events, (unsigned long long)out.data.u64);
        close(ep); close(fd);
        return (void *)7L;
    }
    char rbuf[64];
    ssize_t nr = read(fd, rbuf, sizeof(rbuf) - 1);
    if (nr <= 0) {
        fprintf(stderr, "[resmgr_ap] read failed nr=%zd errno=%d\n", nr, errno);
        close(ep); close(fd);
        return (void *)8L;
    }
    rbuf[nr] = '\0';
    if (strncmp(rbuf, "async-event-", 12) != 0) {
        fprintf(stderr, "[resmgr_ap] unexpected async payload '%s'\n", rbuf);
        close(ep); close(fd);
        return (void *)9L;
    }
    close(ep);
    close(fd);
    printf("[resmgr_ap] PASS cross-core ioctl+epoll+read (%s)\n", rbuf);
    return (void *)0L;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    int pfd[2];
    if (pipe(pfd) != 0) {
        fprintf(stderr, "FAIL: pipe errno=%d\n", errno);
        return 1;
    }

    pid_t dpid = fork();
    if (dpid < 0) {
        fprintf(stderr, "FAIL: fork errno=%d\n", errno);
        return 2;
    }
    if (dpid == 0) {
        close(pfd[0]);
        _exit(run_daemon(pfd[1]));
    }
    close(pfd[1]);

    char rdy = 0;
    if (read(pfd[0], &rdy, 1) != 1 || rdy != 'R') {
        fprintf(stderr, "FAIL: daemon ready handshake failed\n");
        return 3;
    }
    close(pfd[0]);

    /* 1. stat + open + fstat (S_IFCHR) */
    struct stat st;
    memset(&st, 0, sizeof(st));
    if (stat(DEV_PATH, &st) != 0 || !S_ISCHR(st.st_mode)) {
        fprintf(stderr, "FAIL: stat(%s) mode=0%o errno=%d\n", DEV_PATH, st.st_mode, errno);
        return 4;
    }
    int fd = open(DEV_PATH, O_RDWR | O_NONBLOCK);
    if (fd < 0) {
        fprintf(stderr, "FAIL: open(%s) errno=%d\n", DEV_PATH, errno);
        return 5;
    }
    memset(&st, 0, sizeof(st));
    if (fstat(fd, &st) != 0 || !S_ISCHR(st.st_mode) || st.st_ino != DEV_INO) {
        fprintf(stderr, "FAIL: fstat mode=0%o ino=%llu errno=%d\n",
                st.st_mode, (unsigned long long)st.st_ino, errno);
        return 6;
    }

    /* 2. O_NONBLOCK empty read -> -EAGAIN, then write/read round-trip */
    char buf[128];
    errno = 0;
    ssize_t nr = read(fd, buf, sizeof(buf));
    if (nr != -1 || errno != EAGAIN) {
        fprintf(stderr, "FAIL: empty O_NONBLOCK read expected -EAGAIN got nr=%zd errno=%d\n", nr, errno);
        return 7;
    }
    const char *msg = "hello-qnx-resmgr";
    ssize_t nw = write(fd, msg, strlen(msg));
    if (nw != (ssize_t)strlen(msg)) {
        fprintf(stderr, "FAIL: write got %zd errno=%d\n", nw, errno);
        return 8;
    }
    nr = read(fd, buf, sizeof(buf) - 1);
    if (nr != (ssize_t)strlen(msg)) {
        fprintf(stderr, "FAIL: read got %zd errno=%d\n", nr, errno);
        return 9;
    }
    buf[nr] = '\0';
    if (strcmp(buf, msg) != 0) {
        fprintf(stderr, "FAIL: read mismatch '%s'\n", buf);
        return 10;
    }
    printf("[resmgr_client] PASS open+fstat(S_IFCHR)+O_NONBLOCK(-EAGAIN)+write/read\n");

    /* 3. ioctl: _IOC_NONE, _IOC_WRITE, _IOC_READ, _IOC_READ|_IOC_WRITE, unknown (-ENOTTY) */
    int sc = ioctl(fd, RES_IOCTL_SCALAR, 14UL);
    if (sc != 42) {
        fprintf(stderr, "FAIL: RES_IOCTL_SCALAR expected 42 got %d errno=%d\n", sc, errno);
        return 11;
    }
    struct res_cfg wcfg = { .gain = 5, .mode_bits = 0xA55A };
    if (ioctl(fd, RES_IOCTL_SET_CFG, &wcfg) != 0) {
        fprintf(stderr, "FAIL: RES_IOCTL_SET_CFG errno=%d\n", errno);
        return 12;
    }
    struct res_cfg rcfg = { 0, 0 };
    if (ioctl(fd, RES_IOCTL_GET_CFG, &rcfg) != 0 || rcfg.gain != 5 || rcfg.mode_bits != 0xA55A) {
        fprintf(stderr, "FAIL: RES_IOCTL_GET_CFG gain=%u bits=0x%x errno=%d\n",
                rcfg.gain, rcfg.mode_bits, errno);
        return 13;
    }
    struct res_xform xf = { .a = 6, .b = 7, .sum = 0, .prod = 0 };
    if (ioctl(fd, RES_IOCTL_XFORM, &xf) != 0 || xf.sum != 65 || xf.prod != 42) {
        fprintf(stderr, "FAIL: RES_IOCTL_XFORM sum=%u prod=%u errno=%d\n", xf.sum, xf.prod, errno);
        return 14;
    }
    errno = 0;
    if (ioctl(fd, RES_IOCTL_UNKNOWN, 0) != -1 || errno != ENOTTY) {
        fprintf(stderr, "FAIL: RES_IOCTL_UNKNOWN expected -ENOTTY got errno=%d\n", errno);
        return 15;
    }
    printf("[resmgr_client] PASS ioctl(_IOC_NONE=42, _IOW/_IOR, _IOWR=65/42, -ENOTTY)\n");

    /* 4. poll() blocking until daemon pushes LEXFS_WAKE_F_POLL_READY with POLLIN */
    if (ioctl(fd, RES_IOCTL_ARM_ASYNC, 0) != 0) {
        fprintf(stderr, "FAIL: ARM_ASYNC (poll) errno=%d\n", errno);
        return 16;
    }
    struct pollfd pfd_ev = { .fd = fd, .events = POLLIN, .revents = 0 };
    int pr = poll(&pfd_ev, 1, 2000);
    if (pr != 1 || !(pfd_ev.revents & POLLIN)) {
        fprintf(stderr, "FAIL: poll pr=%d revents=0x%x errno=%d\n", pr, pfd_ev.revents, errno);
        return 17;
    }
    nr = read(fd, buf, sizeof(buf) - 1);
    if (nr <= 0) {
        fprintf(stderr, "FAIL: read after poll nr=%zd errno=%d\n", nr, errno);
        return 18;
    }
    buf[nr] = '\0';
    if (strcmp(buf, "async-event-1") != 0) {
        fprintf(stderr, "FAIL: poll async payload '%s'\n", buf);
        return 19;
    }
    printf("[resmgr_client] PASS poll() async wakeup (%s)\n", buf);

    /* 5. epoll_wait() blocking until daemon pushes LEXFS_WAKE_F_POLL_READY with POLLIN */
    if (ioctl(fd, RES_IOCTL_ARM_ASYNC, 0) != 0) {
        fprintf(stderr, "FAIL: ARM_ASYNC (epoll) errno=%d\n", errno);
        return 20;
    }
    int ep = epoll_create1(0);
    if (ep < 0) {
        fprintf(stderr, "FAIL: epoll_create1 errno=%d\n", errno);
        return 21;
    }
    struct epoll_event eev;
    memset(&eev, 0, sizeof(eev));
    eev.events = EPOLLIN;
    eev.data.u64 = 0x12345678ULL;
    if (epoll_ctl(ep, EPOLL_CTL_ADD, fd, &eev) != 0) {
        fprintf(stderr, "FAIL: epoll_ctl ADD errno=%d\n", errno);
        return 22;
    }
    struct epoll_event eout;
    int er = epoll_wait(ep, &eout, 1, 2000);
    if (er != 1 || !(eout.events & EPOLLIN) || eout.data.u64 != 0x12345678ULL) {
        fprintf(stderr, "FAIL: epoll_wait er=%d ev=0x%x data=0x%llx errno=%d\n",
                er, eout.events, (unsigned long long)eout.data.u64, errno);
        return 23;
    }
    nr = read(fd, buf, sizeof(buf) - 1);
    if (nr <= 0) {
        fprintf(stderr, "FAIL: read after epoll nr=%zd errno=%d\n", nr, errno);
        return 24;
    }
    buf[nr] = '\0';
    if (strcmp(buf, "async-event-2") != 0) {
        fprintf(stderr, "FAIL: epoll async payload '%s'\n", buf);
        return 25;
    }
    close(ep);
    printf("[resmgr_client] PASS epoll_wait() async wakeup (%s)\n", buf);

    /* 6. Cross-core AP pthread exercising open + ioctl + epoll_wait + read */
    pthread_t th;
    if (pthread_create(&th, NULL, ap_client_worker, NULL) != 0) {
        fprintf(stderr, "FAIL: pthread_create errno=%d\n", errno);
        return 26;
    }
    void *tret = NULL;
    pthread_join(th, &tret);
    if ((long)tret != 0) {
        fprintf(stderr, "FAIL: ap_client_worker returned %ld\n", (long)tret);
        return 27;
    }

    /* 7. Clean daemon shutdown -> mount cleaned up -> client gets error (no hang!) */
    if (ioctl(fd, RES_IOCTL_QUIT_DAEMON, 0) != 0) {
        fprintf(stderr, "FAIL: RES_IOCTL_QUIT_DAEMON errno=%d\n", errno);
        return 28;
    }
    int status = 0;
    if (waitpid(dpid, &status, 0) != dpid || !WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "FAIL: daemon exit status=0x%x\n", status);
        return 29;
    }

    /* Open fd must now return -EIO immediately (no hang), and open() must return -ENOENT */
    errno = 0;
    if (ioctl(fd, RES_IOCTL_SCALAR, 1UL) != -1 || errno != EIO) {
        fprintf(stderr, "FAIL: post-exit ioctl expected -EIO got errno=%d\n", errno);
        return 30;
    }
    errno = 0;
    if (read(fd, buf, 16) != -1 || errno != EIO) {
        fprintf(stderr, "FAIL: post-exit read expected -EIO got errno=%d\n", errno);
        return 31;
    }
    close(fd);

    errno = 0;
    int fd2 = open(DEV_PATH, O_RDWR);
    if (fd2 != -1 || errno != ENOENT) {
        fprintf(stderr, "FAIL: post-exit open expected -ENOENT got fd=%d errno=%d\n", fd2, errno);
        return 32;
    }

    printf("GATE RESMGR PASS: /dev/lexres_test open+fstat+rw+ioctl+poll+epoll+ap+cleanup OK\n");
    return 0;
}
