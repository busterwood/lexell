/* userspace/lexaudio_oss.c -- Ring-3 /dev/dsp OSS Compatibility Daemon via LEXFS_MOUNT_F_RESMGR.
 *
 * Mounts /dev/dsp in the POSIX namespace using LexKernel's 32-slot pipelined
 * Ring-3 Resource Manager (SYS_LEXELL_FS_MOUNT=1465, LEXFS_MOUNT_F_RESMGR|V4)
 * with ZERO Ring-0 audio code, bridging open/ioctl/write/poll/close straight
 * into lexaudiod.
 *
 * Build (static):
 *   musl-gcc -static -O2 -Wall -Wextra -Werror lexaudio_oss.c -o lexaudio_oss
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "lexaudio_proto.h"

#define SYS_LEXELL_FS_MOUNT     1465L
#define SYS_LEXELL_FS_POLL      1466L

#define LEXFS_SHM_MAGIC         0x4C584653U
#define LEXFS_SHM_VERSION_V4    4U
#define LEXFS_SHM_V4_PAGES      7U
#define LEXFS_SHM_V4_SIZE       (LEXFS_SHM_V4_PAGES * 4096U)
#define LEXFS_CHAN_SLOTS        32U
#define LEXFS_PATH_SLOT_SPAN    8192U
#define LEXFS_DATA_SLOT_SPAN    65536U
#define LEXFS_MOUNT_F_RESMGR    1UL
#define LEXFS_MOUNT_F_V4        4UL
#define LEXFS_POLL_CURSOR_VALID 0x10000ULL

enum {
    LEXFS_OP_LOOKUP      = 1,
    LEXFS_OP_STAT        = 2,
    LEXFS_OP_OPEN_CREATE = 3,
    LEXFS_OP_READ        = 4,
    LEXFS_OP_WRITE       = 5,
    LEXFS_OP_SHUTDOWN    = 17,
    LEXFS_OP_CLOSE_INODE = 22,
    LEXFS_OP_IOCTL       = 29,
    LEXFS_OP_POLL        = 30,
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
_Static_assert(sizeof(struct lexfs_chan_ctrl) == 832, "lexfs_chan_ctrl size");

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
_Static_assert(sizeof(struct lexfs_shm_hdr) == 640, "lexfs_shm_hdr size");

/* Standard Linux OSS /dev/dsp ioctl numbers */
#define SNDCTL_DSP_RESET        _IO('P', 0)
#define SNDCTL_DSP_SYNC         _IO('P', 1)
#define SNDCTL_DSP_SPEED        _IOWR('P', 2, int)
#define SNDCTL_DSP_STEREO       _IOWR('P', 3, int)
#define SNDCTL_DSP_GETBLKSIZE   _IOWR('P', 4, int)
#define SNDCTL_DSP_SETFMT       _IOWR('P', 5, int)
#define SNDCTL_DSP_CHANNELS     _IOWR('P', 6, int)
#define SNDCTL_DSP_GETFMTS      _IOR('P', 11, int)
#define SNDCTL_DSP_GETOSPACE    _IOR('P', 12, struct oss_audio_buf_info)
#define AFMT_S16_LE             0x00000010

struct oss_audio_buf_info {
    int fragments;
    int fragstotal;
    int fragsize;
    int bytes;
};

#define DEV_DSP_INO   4096U
#define DEV_DSP_MODE  (0020000U | 0666U) /* S_IFCHR | 0666 */

static volatile sig_atomic_t g_stop = 0;
static void on_sig(int s) { (void)s; g_stop = 1; }

static char     g_audio_sock[128] = "/run/user/1000/lexaudio.sock";
static int      g_srv_fd = -1;
static uint32_t g_stream_id = 0;
static int      g_dsp_rate = 48000;
static int      g_dsp_channels = 2;
static int      g_dsp_fmt = AFMT_S16_LE;
static uint32_t g_seq = 1;

static int send_all(int fd, const void *b, size_t n) {
    const uint8_t *p = (const uint8_t *)b;
    size_t d = 0;
    while (d < n) {
        ssize_t r = send(fd, p + d, n - d, MSG_NOSIGNAL);
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        if (r == 0) return -1;
        d += (size_t)r;
    }
    return 0;
}

static int recv_all(int fd, void *b, size_t n) {
    uint8_t *p = (uint8_t *)b;
    size_t d = 0;
    while (d < n) {
        ssize_t r = recv(fd, p + d, n - d, 0);
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        if (r == 0) return -1;
        d += (size_t)r;
    }
    return 0;
}

static int srv_rpc(uint16_t op, const void *pay, uint32_t len, struct lexaudio_msg_hdr *rh, void *rpay, uint32_t rmax) {
    if (g_srv_fd < 0) return -1;
    struct lexaudio_msg_hdr h = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, g_seq++ };
    if (send_all(g_srv_fd, &h, sizeof(h)) != 0) return -1;
    if (len > 0 && pay && send_all(g_srv_fd, pay, len) != 0) return -1;
    if (recv_all(g_srv_fd, rh, sizeof(*rh)) != 0) return -1;
    if (rh->magic != LEXAUDIO_MAGIC || rh->len > rmax) return -1;
    if (rh->len > 0 && recv_all(g_srv_fd, rpay, rh->len) != 0) return -1;
    return 0;
}

static void oss_close_stream(void) {
    if (g_srv_fd >= 0 && g_stream_id != 0) {
        struct lexaudio_stream_ctl_req cr = { g_stream_id, LEXAUDIO_ACT_CLOSE };
        struct lexaudio_msg_hdr rh; uint8_t b[64];
        (void)srv_rpc(LEXAUDIO_OP_STREAM_CTL, &cr, sizeof(cr), &rh, b, sizeof(b));
    }
    if (g_srv_fd >= 0) { close(g_srv_fd); g_srv_fd = -1; }
    g_stream_id = 0;
}

static int oss_ensure_stream(void) {
    if (g_srv_fd >= 0 && g_stream_id != 0) return 0;
    oss_close_stream();

    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    size_t slen = strnlen(g_audio_sock, sizeof(sa.sun_path) - 1);
    memcpy(sa.sun_path, g_audio_sock, slen);
    if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        close(fd);
        return -1;
    }
    g_srv_fd = fd;

    struct lexaudio_hello_req hreq;
    memset(&hreq, 0, sizeof(hreq));
    snprintf(hreq.app_name, sizeof(hreq.app_name), "oss-dev-dsp");
    hreq.flags = 2U; /* trusted_oss_bridge (uid=0) */
    struct lexaudio_msg_hdr rh;
    uint8_t buf[256];
    if (srv_rpc(LEXAUDIO_OP_HELLO, &hreq, sizeof(hreq), &rh, buf, sizeof(buf)) != 0 ||
        rh.op != LEXAUDIO_OP_REPLY_OK) {
        oss_close_stream();
        return -1;
    }

    struct lexaudio_open_stream_req oreq;
    memset(&oreq, 0, sizeof(oreq));
    oreq.direction      = LEXAUDIO_DIR_PLAYBACK;
    oreq.sample_rate    = (uint32_t)g_dsp_rate;
    oreq.channels       = (uint16_t)g_dsp_channels;
    oreq.format         = LEXAUDIO_FMT_S16LE;
    oreq.quantum_frames = LEXAUDIO_DEFAULT_QUANTUM;
    oreq.role           = LEXAUDIO_ROLE_MEDIA;
    oreq.flags          = LEXAUDIO_RING_F_INLINE;
    snprintf(oreq.stream_name, sizeof(oreq.stream_name), "/dev/dsp");

    struct lexaudio_stream_ready_rep orep;
    if (srv_rpc(LEXAUDIO_OP_OPEN_STREAM, &oreq, sizeof(oreq), &rh, &orep, sizeof(orep)) != 0 ||
        rh.op != LEXAUDIO_OP_STREAM_READY) {
        oss_close_stream();
        return -1;
    }
    g_stream_id = orep.stream_id;

    struct lexaudio_stream_ctl_req sreq = { g_stream_id, LEXAUDIO_ACT_START };
    (void)srv_rpc(LEXAUDIO_OP_STREAM_CTL, &sreq, sizeof(sreq), &rh, buf, sizeof(buf));
    return 0;
}

static struct lexfs_shm_hdr *slot_hdr(uint8_t *shm, uint32_t cslot) {
    uint32_t page_idx = 1U + (cslot / 6U);
    uint32_t off      = (cslot % 6U) * 640U;
    return (struct lexfs_shm_hdr *)(shm + page_idx * 4096U + off);
}

static void handle_req(uint8_t *shm, uint8_t *data_arena, uint32_t cslot) {
    struct lexfs_shm_hdr *h = slot_hdr(shm, cslot);
    uint8_t *dbuf = data_arena + (size_t)cslot * LEXFS_DATA_SLOT_SPAN;

    h->resp_status   = 0;
    h->resp_ino      = DEV_DSP_INO;
    h->resp_mode     = DEV_DSP_MODE;
    h->resp_size     = 0;
    h->resp_nlink    = 1;
    h->resp_data_len = 0;

    switch (h->op) {
    case LEXFS_OP_LOOKUP:
    case LEXFS_OP_STAT:
        if (h->path_len != 0 && h->ino == 0) h->resp_status = -ENOENT;
        break;
    case LEXFS_OP_OPEN_CREATE:
        if (h->path_len != 0) h->resp_status = -ENOENT;
        else h->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)(POLLOUT | POLLWRNORM);
        break;

    case LEXFS_OP_CLOSE_INODE:
        if (g_srv_fd >= 0 && g_stream_id != 0) {
            struct lexaudio_stream_ctl_req dr = { g_stream_id, LEXAUDIO_ACT_DRAIN };
            struct lexaudio_msg_hdr rh; uint8_t b[64];
            (void)srv_rpc(LEXAUDIO_OP_STREAM_CTL, &dr, sizeof(dr), &rh, b, sizeof(b));
            oss_close_stream();
        }
        break;

    case LEXFS_OP_POLL:
        h->resp_status = POLLOUT | POLLWRNORM;
        h->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)(POLLOUT | POLLWRNORM);
        break;

    case LEXFS_OP_IOCTL: {
        uint32_t cmd = (uint32_t)h->offset;
        if (cmd == (uint32_t)SNDCTL_DSP_RESET) {
            oss_close_stream();
        } else if (cmd == (uint32_t)SNDCTL_DSP_SYNC) {
            if (g_srv_fd >= 0 && g_stream_id != 0) {
                struct lexaudio_stream_ctl_req dr = { g_stream_id, LEXAUDIO_ACT_DRAIN };
                struct lexaudio_msg_hdr rh; uint8_t b[64];
                (void)srv_rpc(LEXAUDIO_OP_STREAM_CTL, &dr, sizeof(dr), &rh, b, sizeof(b));
            }
        } else if (cmd == (uint32_t)SNDCTL_DSP_SPEED) {
            int val = 48000;
            if (h->length >= 4) memcpy(&val, dbuf, 4);
            if (val < 8000) val = 8000;
            if (val > 96000) val = 96000;
            if (val != g_dsp_rate) { g_dsp_rate = val; oss_close_stream(); }
            memcpy(dbuf, &g_dsp_rate, 4);
            h->resp_data_len = 4;
        } else if (cmd == (uint32_t)SNDCTL_DSP_STEREO) {
            int val = 1;
            if (h->length >= 4) memcpy(&val, dbuf, 4);
            int ch = val ? 2 : 1;
            if (ch != g_dsp_channels) { g_dsp_channels = ch; oss_close_stream(); }
            val = (g_dsp_channels == 2) ? 1 : 0;
            memcpy(dbuf, &val, 4);
            h->resp_data_len = 4;
        } else if (cmd == (uint32_t)SNDCTL_DSP_CHANNELS) {
            int val = 2;
            if (h->length >= 4) memcpy(&val, dbuf, 4);
            if (val != 1 && val != 2) val = 2;
            if (val != g_dsp_channels) { g_dsp_channels = val; oss_close_stream(); }
            memcpy(dbuf, &g_dsp_channels, 4);
            h->resp_data_len = 4;
        } else if (cmd == (uint32_t)SNDCTL_DSP_SETFMT || cmd == (uint32_t)SNDCTL_DSP_GETFMTS) {
            g_dsp_fmt = AFMT_S16_LE;
            memcpy(dbuf, &g_dsp_fmt, 4);
            h->resp_data_len = 4;
        } else if (cmd == (uint32_t)SNDCTL_DSP_GETBLKSIZE) {
            int bs = 4096;
            memcpy(dbuf, &bs, 4);
            h->resp_data_len = 4;
        } else if (cmd == (uint32_t)SNDCTL_DSP_GETOSPACE) {
            struct oss_audio_buf_info bi = { 8, 8, 2048, 16384 };
            memcpy(dbuf, &bi, sizeof(bi));
            h->resp_data_len = (uint32_t)sizeof(bi);
        } else {
            h->resp_status = -ENOTTY;
        }
        break;
    }

    case LEXFS_OP_WRITE: {
        if (oss_ensure_stream() != 0) {
            h->resp_status = -EIO;
            break;
        }
        uint64_t len64 = h->length;
        if (len64 > (uint64_t)LEXFS_DATA_SLOT_SPAN) len64 = (uint64_t)LEXFS_DATA_SLOT_SPAN;
        uint32_t total = (uint32_t)len64;
        uint32_t frame_bytes = (uint32_t)g_dsp_channels * 2U;
        uint32_t pos = 0;
        int retries = 0;
        static uint8_t pkt[sizeof(struct lexaudio_pcm_hdr) + 4096U];
        struct lexaudio_pcm_hdr *ph = (struct lexaudio_pcm_hdr *)pkt;
        while (pos + frame_bytes <= total) {
            uint32_t chunk = total - pos;
            if (chunk > 4096U) chunk = 4096U;
            chunk -= (chunk % frame_bytes);
            ph->stream_id = g_stream_id;
            ph->frames    = chunk / frame_bytes;
            memcpy(pkt + sizeof(*ph), dbuf + pos, chunk);
            struct lexaudio_msg_hdr rh;
            struct lexaudio_pcm_hdr ack;
            if (srv_rpc(LEXAUDIO_OP_PCM_WRITE, pkt, (uint32_t)(sizeof(*ph) + chunk),
                        &rh, &ack, sizeof(ack)) != 0 || rh.op != LEXAUDIO_OP_REPLY_OK) {
                oss_close_stream();
                h->resp_status = pos > 0 ? (int64_t)pos : -EIO;
                return;
            }
            if (ack.frames == 0) {
                if (++retries > 8) break;
                struct timespec ts = { 0, 5000000L };
                nanosleep(&ts, NULL);
                continue;
            }
            retries = 0;
            pos += ack.frames * frame_bytes;
        }
        h->resp_status = (int64_t)pos;
        break;
    }

    case LEXFS_OP_READ:
        h->resp_status = 0;
        break;

    case LEXFS_OP_SHUTDOWN:
        g_stop = 1;
        break;

    default:
        h->resp_status = -ENOSYS;
        break;
    }
}

int main(int argc, char **argv) {
    const char *mount_path = "/dev/dsp";
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
            size_t n = strnlen(argv[i + 1], sizeof(g_audio_sock) - 1);
            memcpy(g_audio_sock, argv[i + 1], n);
            g_audio_sock[n] = '\0';
            i++;
        } else if (strcmp(argv[i], "--mount") == 0 && i + 1 < argc) {
            mount_path = argv[++i];
        }
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_sig;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);
    signal(SIGPIPE, SIG_IGN);

    uint8_t *shm = (uint8_t *)mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE,
                                   MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    uint8_t *path_arena = (uint8_t *)mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN,
                                          PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint8_t *data_arena = (uint8_t *)mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN,
                                          PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (shm == MAP_FAILED || path_arena == MAP_FAILED || data_arena == MAP_FAILED) {
        perror("lexaudio_oss: mmap");
        return 1;
    }
    memset(shm, 0, LEXFS_SHM_V4_SIZE);
    /* Pre-fault every page of path_arena and data_arena so kernel shmpin succeeds */
    for (size_t off = 0; off < (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN; off += 4096U) {
        path_arena[off] = 0;
    }
    for (size_t off = 0; off < (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN; off += 4096U) {
        data_arena[off] = 0;
    }
    struct lexfs_shm_hdr *hdr0 = (struct lexfs_shm_hdr *)shm;
    hdr0->magic   = LEXFS_SHM_MAGIC;
    hdr0->version = LEXFS_SHM_VERSION_V4;
    struct lexfs_chan_ctrl *ctrl = (struct lexfs_chan_ctrl *)(shm + 640U);
    ctrl->path_arena_va = (uint64_t)(uintptr_t)path_arena;
    ctrl->data_arena_va = (uint64_t)(uintptr_t)data_arena;
    ctrl->bulk_wr_va    = 0;
    ctrl->bulk_rd_va    = 0;

    long handle = syscall(SYS_LEXELL_FS_MOUNT, (long)mount_path, (long)shm,
                          (long)(LEXFS_MOUNT_F_RESMGR | LEXFS_MOUNT_F_V4), 0, 0, 0);
    if (handle <= 0) {
        fprintf(stderr, "[lexaudio_oss] FS_MOUNT %s failed: rc=%ld errno=%d\n", mount_path, handle, errno);
        return 1;
    }
    printf("[lexaudio_oss] OSS_READY path=%s target=%s\n", mount_path, g_audio_sock);
    fflush(stdout);

    while (!g_stop && !ctrl->shutdown_flag) {
        uint32_t head = __atomic_load_n(&ctrl->req_head, __ATOMIC_ACQUIRE);
        uint32_t tail = __atomic_load_n(&ctrl->req_tail, __ATOMIC_ACQUIRE);
        if (head == tail) {
            (void)syscall(SYS_LEXELL_FS_POLL, handle, 1L, 0, 0, 0, 0);
            continue;
        }
        while (head != tail) {
            uint32_t cslot = ctrl->req_ring[head & 31U];
            head++;
            __atomic_store_n(&ctrl->req_head, head, __ATOMIC_RELEASE);
            if (cslot < LEXFS_CHAN_SLOTS) {
                handle_req(shm, data_arena, cslot);
                ctrl->resp_ring[ctrl->resp_tail & 31U] = cslot;
                __atomic_store_n(&ctrl->resp_tail, ctrl->resp_tail + 1U, __ATOMIC_RELEASE);
            }
            tail = __atomic_load_n(&ctrl->req_tail, __ATOMIC_ACQUIRE);
        }
        (void)syscall(SYS_LEXELL_FS_POLL, handle, 2L, 0, 0, 0, 0);
    }

    oss_close_stream();
    return 0;
}
