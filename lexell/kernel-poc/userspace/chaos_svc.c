/* userspace/chaos_svc.c -- Supervised Ring-3 services for live 4-core KVM Chaos Gate.
 *
 * Subcommands (invoked by pure-Lexell lexinit via /etc/chaos_lexos.yaml):
 *   chaos_svc resmgr  -- Ring-3 Resource Manager mounting /dev/lexres_chaos
 *   chaos_svc watched -- Heartbeat-watched daemon; SIGUSR2 freezes & ignores SIGTERM
 *   chaos_svc http    -- Foreground TCP/HTTP server on 127.0.0.1:18080
 */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_FS_MOUNT     1465
#define SYS_LEXELL_FS_POLL      1466

#define LEXFS_SHM_V4_PAGES      7U
#define LEXFS_SHM_V4_SIZE       (LEXFS_SHM_V4_PAGES * 4096U)
#define LEXFS_CHAN_SLOTS        32U
#define LEXFS_PATH_SLOT_SPAN    8192U
#define LEXFS_DATA_SLOT_SPAN    65536U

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

struct chaos_res_info {
    uint32_t pid;
    uint32_t instance_id;
    uint32_t ops_served;
    uint32_t reserved;
};

struct chaos_res_xform {
    uint32_t a;
    uint32_t b;
    uint32_t sum;
    uint32_t xor_val;
};

#define CHAOS_RES_IOCTL_PING     _IOR('C', 1, struct chaos_res_info)
#define CHAOS_RES_IOCTL_ECHO     _IOWR('C', 2, struct chaos_res_xform)
#define CHAOS_RES_IOCTL_ARM_POLL _IO('C', 3)

#define CHAOS_DEV_PATH           "/dev/lexres_chaos"
#define CHAOS_DEV_INO            91U
#define CHAOS_RESTARTS_PATH      "/mnt/resmgr_restarts"
#define CHAOS_HTTP_PORT          18080

static volatile sig_atomic_t g_term = 0;
static volatile sig_atomic_t g_frozen = 0;

static void on_term_normal(int sig) {
    (void)sig;
    g_term = 1;
}

static void on_term_watched(int sig) {
    (void)sig;
    if (!g_frozen) {
        g_term = 1;
    }
    /* When frozen, intentionally ignore SIGTERM so lexinit must escalate to SIGKILL. */
}

static void on_freeze_watched(int sig) {
    (void)sig;
    g_frozen = 1;
}

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&ts, NULL);
}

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

static uint32_t bump_restart_counter(const char *path) {
    int fd = open(path, O_RDWR | O_CREAT, 0644);
    if (fd < 0) {
        return 1;
    }
    char buf[32];
    memset(buf, 0, sizeof(buf));
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    uint32_t cur = 0;
    if (n > 0) {
        cur = (uint32_t)strtoul(buf, NULL, 10);
    }
    cur += 1U;
    char out[32];
    int olen = snprintf(out, sizeof(out), "%u\n", cur);
    if (olen > 0) {
        if (lseek(fd, 0, SEEK_SET) == 0) {
            (void)ftruncate(fd, 0);
            (void)write(fd, out, (size_t)olen);
            (void)fsync(fd);
        }
    }
    close(fd);
    return cur;
}

static int run_resmgr_svc(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_term_normal;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);

    uint32_t instance_id = bump_restart_counter(CHAOS_RESTARTS_PATH);
    uint32_t my_pid = (uint32_t)getpid();

    uint8_t *shm = mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE,
                        MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED) {
        fprintf(stderr, "[resmgr_svc] mmap shm failed errno=%d\n", errno);
        return 10;
    }
    memset(shm, 0, LEXFS_SHM_V4_SIZE);

    uint8_t *path_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data_arena = mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN,
                               PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (path_arena == MAP_FAILED || data_arena == MAP_FAILED) {
        fprintf(stderr, "[resmgr_svc] mmap arenas failed\n");
        return 11;
    }

    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + 640);
    ctrl->path_arena_va = (uint64_t)(uintptr_t)path_arena;
    ctrl->data_arena_va = (uint64_t)(uintptr_t)data_arena;
    ctrl->bulk_wr_va = 0;
    ctrl->bulk_rd_va = 0;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, CHAOS_DEV_PATH, shm,
                          LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_RESMGR);
    if (handle <= 0) {
        fprintf(stderr, "[resmgr_svc] SYS_LEXELL_FS_MOUNT(%s) failed rc=%ld errno=%d\n",
                CHAOS_DEV_PATH, handle, errno);
        return 12;
    }
    printf("[resmgr_svc] mounted %s pid=%u instance=%u handle=0x%lx\n",
           CHAOS_DEV_PATH, my_pid, instance_id, (unsigned long)handle);
    fflush(stdout);

    uint8_t dev_buf[1024];
    size_t dev_len = 0;
    uint32_t ops_served = 0;
    int async_armed = 0;
    int quit_req = 0;

    while (!quit_req && !g_term) {
        long prc;
        if (async_armed) {
            prc = syscall(SYS_LEXELL_FS_POLL, handle, 2L);
            if (prc < 0) {
                if (errno == EINTR && g_term) break;
                break;
            }
            if (ctrl->req_head == ctrl->req_tail) {
                sleep_ms(15);
                if (g_term) break;
                dev_len = (size_t)snprintf((char *)dev_buf, sizeof(dev_buf),
                                           "chaos-poll-ok-%u", instance_id);
                async_armed = 0;
                push_wake_ready(ctrl, CHAOS_DEV_INO, (uint16_t)(POLLIN | POLLOUT));
                prc = syscall(SYS_LEXELL_FS_POLL, handle, 2L);
                if (prc < 0) break;
                continue;
            }
        } else {
            prc = syscall(SYS_LEXELL_FS_POLL, handle, 1L);
            if (prc < 0) {
                if (errno == EINTR && g_term) break;
                break;
            }
        }

        while (ctrl->req_head != ctrl->req_tail) {
            uint32_t cslot = ctrl->req_ring[ctrl->req_head & 31U];
            ctrl->req_head++;
            struct lexfs_shm_hdr *hdr = slot_hdr(shm, cslot);
            uint8_t *dbuf = data_arena + (size_t)cslot * LEXFS_DATA_SLOT_SPAN;

            hdr->resp_status = 0;
            hdr->resp_ino = CHAOS_DEV_INO;
            hdr->resp_mode = S_IFCHR | 0666U;
            hdr->resp_size = (uint64_t)dev_len;
            hdr->resp_nlink = 1;
            hdr->resp_data_len = 0;
            hdr->resp_next_cursor = 0;
            ops_served++;

            switch (hdr->op) {
            case OP_LOOKUP:
            case OP_STAT:
                if (hdr->path_len != 0 && hdr->ino == 0) {
                    hdr->resp_status = -ENOENT;
                } else {
                    hdr->resp_status = 0;
                }
                break;

            case OP_OPEN_CREATE:
                if (hdr->path_len != 0) {
                    hdr->resp_status = -ENOENT;
                } else {
                    uint16_t rev = (uint16_t)(POLLOUT | (dev_len > 0 ? POLLIN : 0));
                    hdr->resp_status = 0;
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
                push_wake_ready(ctrl, CHAOS_DEV_INO, (uint16_t)(POLLIN | POLLOUT));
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
                uint32_t cmd = (uint32_t)hdr->offset;
                if (cmd == (uint32_t)CHAOS_RES_IOCTL_PING) {
                    if (hdr->length < sizeof(struct chaos_res_info)) {
                        hdr->resp_status = -EINVAL;
                    } else {
                        struct chaos_res_info info = {
                            .pid = my_pid,
                            .instance_id = instance_id,
                            .ops_served = ops_served,
                            .reserved = 0,
                        };
                        memcpy(dbuf, &info, sizeof(info));
                        hdr->resp_data_len = (uint32_t)sizeof(info);
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)CHAOS_RES_IOCTL_ECHO) {
                    if (hdr->length < sizeof(struct chaos_res_xform)) {
                        hdr->resp_status = -EINVAL;
                    } else {
                        struct chaos_res_xform xf;
                        memcpy(&xf, dbuf, sizeof(xf));
                        xf.sum = xf.a + xf.b;
                        xf.xor_val = xf.a ^ xf.b;
                        memcpy(dbuf, &xf, sizeof(xf));
                        hdr->resp_data_len = (uint32_t)sizeof(xf);
                        hdr->resp_status = 0;
                    }
                } else if (cmd == (uint32_t)CHAOS_RES_IOCTL_ARM_POLL) {
                    dev_len = 0;
                    async_armed = 1;
                    hdr->resp_status = 0;
                    hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)POLLOUT;
                } else {
                    hdr->resp_status = -ENOTTY;
                }
                break;
            }

            case OP_POLL: {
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

        if (quit_req || g_term) {
            (void)syscall(SYS_LEXELL_FS_POLL, handle, 2L);
            break;
        }
    }

    printf("[resmgr_svc] clean shutdown pid=%u instance=%u ops=%u\n", my_pid, instance_id, ops_served);
    fflush(stdout);
    return 0;
}

static int run_watched_svc(void) {
    const char *hb_path = getenv("LEXINIT_WATCHDOG_PATH");
    if (!hb_path || hb_path[0] == '\0') {
        fprintf(stderr, "[watched_worker] missing LEXINIT_WATCHDOG_PATH\n");
        return 20;
    }

    struct sigaction sa_term;
    memset(&sa_term, 0, sizeof(sa_term));
    sa_term.sa_handler = on_term_watched;
    sigaction(SIGTERM, &sa_term, NULL);
    sigaction(SIGINT, &sa_term, NULL);

    struct sigaction sa_usr2;
    memset(&sa_usr2, 0, sizeof(sa_usr2));
    sa_usr2.sa_handler = on_freeze_watched;
    sigaction(SIGUSR2, &sa_usr2, NULL);
    signal(SIGPIPE, SIG_IGN);

    printf("[watched_worker] started pid=%d hb=%s\n", (int)getpid(), hb_path);
    fflush(stdout);

    uint64_t seq = 1;
    int logged_freeze = 0;
    while (!g_term) {
        if (!g_frozen) {
            char line[32];
            int n = snprintf(line, sizeof(line), "%llu\n", (unsigned long long)seq++);
            int fd = open(hb_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
            if (fd >= 0) {
                (void)write(fd, line, (size_t)n);
                close(fd);
            }
            sleep_ms(80);
        } else {
            if (!logged_freeze) {
                logged_freeze = 1;
                printf("[watched_worker] pid=%d received SIGUSR2: frozen (ignoring SIGTERM, stopping heartbeats)\n",
                       (int)getpid());
                fflush(stdout);
            }
            sleep_ms(200);
        }
    }
    printf("[watched_worker] clean shutdown pid=%d\n", (int)getpid());
    fflush(stdout);
    return 0;
}

static int send_all(int fd, const char *buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = send(fd, buf + off, len - off, 0);
        if (n <= 0) {
            if (n < 0 && errno == EINTR && !g_term) continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int run_http_svc(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_term_normal;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);

    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        fprintf(stderr, "[http_svc] socket() failed errno=%d\n", errno);
        return 30;
    }
    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons(CHAOS_HTTP_PORT);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);

    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        fprintf(stderr, "[http_svc] bind(127.0.0.1:%d) failed errno=%d\n", CHAOS_HTTP_PORT, errno);
        close(s);
        return 31;
    }
    if (listen(s, 32) < 0) {
        fprintf(stderr, "[http_svc] listen() failed errno=%d\n", errno);
        close(s);
        return 32;
    }

    pid_t my_pid = getpid();
    printf("[http_svc] listening on 127.0.0.1:%d pid=%d\n", CHAOS_HTTP_PORT, (int)my_pid);
    fflush(stdout);

    uint64_t served = 0;
    while (!g_term) {
        struct pollfd pfd;
        pfd.fd = s;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 50);
        if (pr <= 0) {
            continue;
        }
        if (!(pfd.revents & POLLIN)) {
            continue;
        }
        struct sockaddr_in peer;
        socklen_t peer_len = sizeof(peer);
        int c = accept(s, (struct sockaddr *)&peer, &peer_len);
        if (c < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            break;
        }

        char req[512];
        size_t req_len = 0;
        while (req_len + 1 < sizeof(req)) {
            ssize_t n = recv(c, req + req_len, sizeof(req) - 1 - req_len, 0);
            if (n <= 0) break;
            req_len += (size_t)n;
            req[req_len] = '\0';
            if (strstr(req, "\r\n\r\n") != NULL) break;
        }

        served++;
        char body[96];
        int blen = snprintf(body, sizeof(body), "PONG pid=%d seq=%llu\n",
                            (int)my_pid, (unsigned long long)served);
        char resp[320];
        int rlen = snprintf(resp, sizeof(resp),
                            "HTTP/1.1 200 OK\r\n"
                            "Content-Type: text/plain\r\n"
                            "Content-Length: %d\r\n"
                            "Connection: close\r\n"
                            "\r\n"
                            "%s",
                            blen, body);
        if (rlen > 0) {
            (void)send_all(c, resp, (size_t)rlen);
        }
        close(c);
    }

    close(s);
    printf("[http_svc] clean shutdown pid=%d served=%llu\n", (int)my_pid, (unsigned long long)served);
    fflush(stdout);
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (argc < 2) {
        fprintf(stderr, "usage: chaos_svc <resmgr|watched|http>\n");
        return 2;
    }
    if (strcmp(argv[1], "resmgr") == 0) return run_resmgr_svc();
    if (strcmp(argv[1], "watched") == 0) return run_watched_svc();
    if (strcmp(argv[1], "http") == 0) return run_http_svc();
    fprintf(stderr, "unknown chaos_svc mode: %s\n", argv[1]);
    return 2;
}
