/* userspace/lexaudiod.c -- Privilege-separated Ring-3 LexAudio Sound Server.
 *
 * Architecture:
 *   - Listens on /run/user/<uid>/lexaudio.sock (0600, SO_PEERCRED + token auth).
 *   - Discovers and connects to IOMMU-fenced Ring-3 hardware backends under
 *     /run/lexaudio-hw/<dev>.sock (hda_drv, xhci_drv UAC, optional LexLPAR bridge),
 *     plus an always-available Null fallback sink when no hardware is attached.
 *   - Canonical 48 kHz f32le stereo internal mixer with:
 *       * Perceptual cubic/dB volume curve (0..10000 -> 0.0 .. 1.0)
 *       * 3 ms (144-frame) linear de-click ramps on start/stop/mute/hot-swap
 *       * Transparent soft-clipping master limiter above -1 dBFS
 *       * Linear/Hermite adaptive resampler for non-48 kHz client streams
 *       * Role-aware Do Not Disturb (silences NOTIFICATION) & CALL media ducking
 *       * Deny-by-default sandboxed capture policy + global MIC kill-switch
 *       * True tickless idle suspend: halts hardware DMA & timer when quiet (0 wakeups/sec)
 *   - Dual client transport:
 *       * Zero-copy memfd SPSC ring + eventfd passed via SCM_RIGHTS
 *       * Inline AF_UNIX OP_PCM_WRITE / OP_PCM_READ (SMP AP-core fallback & simple clients)
 *
 * Build (static):
 *   musl-gcc -static -O2 -Wall -Wextra -Werror lexaudiod.c -o lexaudiod -lm
 *
 * Host self-test:
 *   ./lexaudiod --selftest
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <sys/timerfd.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "lexaudio_proto.h"

#ifndef SYS_memfd_create
#define SYS_memfd_create 319
#endif
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif
#ifndef SO_PEERCRED
#define SO_PEERCRED 17
#endif

struct lex_ucred {
    int32_t  pid;
    uint32_t uid;
    uint32_t gid;
};

#define MAX_CLIENTS         32
#define MAX_STREAMS         32
#define MAX_HW_DEVS         16
#define DECLICK_FRAMES      144U /* 3.0 ms @ 48 kHz */
#define IDLE_SUSPEND_MS     500ULL
#define MAX_QUANTUM_FRAMES  1024U
#define INLINE_RING_FRAMES  8192U

static volatile sig_atomic_t g_stop = 0;

static void on_signal(int sig) {
    (void)sig;
    g_stop = 1;
}

static uint64_t monotonic_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0;
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void copy_str(char *dst, size_t dst_sz, const char *src) {
    if (dst_sz == 0) return;
    size_t n = strnlen(src, dst_sz - 1);
    memmove(dst, src, n);
    dst[n] = '\0';
}

static int const_time_eq(const uint8_t *a, const uint8_t *b, size_t n) {
    volatile uint8_t d = 0;
    for (size_t i = 0; i < n; i++) d |= (uint8_t)(a[i] ^ b[i]);
    return d == 0;
}

/* Perceptual volume curve: 0..10000 -> [0.0 .. 1.0] (~60 dB smooth cubic taper) */
static float vol_to_gain(uint32_t v) {
    if (v == 0U) return 0.0f;
    if (v >= 10000U) return 1.0f;
    float p = (float)v / 10000.0f;
    return p * p * p;
}

/* Soft-clipping brickwall limiter above -1 dBFS (~0.891) */
static float soft_limit(float x) {
    const float knee = 0.89125f;
    float ax = x < 0.0f ? -x : x;
    if (ax <= knee) return x;
    float over = (ax - knee) / (1.0f - knee);
    /* Smooth rational saturation approaching 0.995 without harsh wrap */
    float shaped = knee + (0.995f - knee) * (over / (1.0f + over));
    return x < 0.0f ? -shaped : shaped;
}

static int16_t float_to_s16(float x) {
    float y = soft_limit(x);
    if (y > 1.0f) y = 1.0f;
    if (y < -1.0f) y = -1.0f;
    int32_t v = (int32_t)(y * 32767.0f);
    if (v > 32767) v = 32767;
    if (v < -32768) v = -32768;
    return (int16_t)v;
}

static float s16_to_float(int16_t s) {
    return (float)s / 32768.0f;
}

/* Query /proc/<pid>/status for WLM QoS class and sandbox mask (Sandbox:\t<mask>) */
static void query_pid_badges(uint32_t pid, uint8_t *out_qos, uint8_t *out_sbx) {
    *out_qos = 2; /* INT */
    *out_sbx = 0; /* UNSBX */
    if (pid == 0) return;
    char path[64];
    snprintf(path, sizeof(path), "/proc/%u/status", pid);
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return;
    char buf[1024];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return;
    buf[n] = '\0';
    if (strstr(buf, "QOS_CRITICAL") || strstr(buf, "qos=0")) *out_qos = 0;
    else if (strstr(buf, "QOS_LATENCY") || strstr(buf, "qos=1")) *out_qos = 1;
    else if (strstr(buf, "QOS_BATCH") || strstr(buf, "qos=3")) *out_qos = 3;
    const char *sb = strstr(buf, "Sandbox:\t");
    if (sb) {
        unsigned long mask = strtoul(sb + 9, NULL, 0);
        if (mask != 0UL) *out_sbx = 1;
    } else if (strstr(buf, "Seccomp:\t2")) {
        *out_sbx = 1;
    }
}

/* =========================================================================
 * Socket helpers (reliable framed I/O + SCM_RIGHTS FD passing)
 * ========================================================================= */
static int send_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t r = send(fd, p + done, len - done, MSG_NOSIGNAL);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return -1;
        done += (size_t)r;
    }
    return 0;
}

static int recv_all(int fd, void *buf, size_t len) {
    uint8_t *p = (uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t r = recv(fd, p + done, len - done, 0);
        if (r < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (r == 0) return -1;
        done += (size_t)r;
    }
    return 0;
}

static int send_msg_fds(int fd, uint16_t op, uint32_t seq, const void *payload, uint32_t len,
                        const int *fds, int nfds) {
    struct lexaudio_msg_hdr hdr;
    hdr.magic   = LEXAUDIO_MAGIC;
    hdr.version = LEXAUDIO_VERSION;
    hdr.op      = op;
    hdr.len     = len;
    hdr.seq     = seq;

    if (nfds <= 0) {
        if (send_all(fd, &hdr, sizeof(hdr)) != 0) return -1;
        if (len > 0 && payload != NULL) {
            if (send_all(fd, payload, len) != 0) return -1;
        }
        return 0;
    }

    struct iovec iov[2];
    iov[0].iov_base = &hdr;
    iov[0].iov_len  = sizeof(hdr);
    iov[1].iov_base = (void *)payload;
    iov[1].iov_len  = len;

    union {
        char buf[CMSG_SPACE(sizeof(int) * 4)];
        struct cmsghdr align;
    } cmsg_u;
    memset(&cmsg_u, 0, sizeof(cmsg_u));

    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov        = iov;
    msg.msg_iovlen     = (len > 0 && payload != NULL) ? 2 : 1;
    msg.msg_control    = cmsg_u.buf;
    msg.msg_controllen = CMSG_SPACE((size_t)nfds * sizeof(int));

    struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
    cm->cmsg_level = SOL_SOCKET;
    cm->cmsg_type  = SCM_RIGHTS;
    cm->cmsg_len   = CMSG_LEN((size_t)nfds * sizeof(int));
    memcpy(CMSG_DATA(cm), fds, (size_t)nfds * sizeof(int));

    ssize_t r;
    do {
        r = sendmsg(fd, &msg, MSG_NOSIGNAL);
    } while (r < 0 && errno == EINTR);
    return (r == (ssize_t)(sizeof(hdr) + len)) ? 0 : -1;
}

static int send_msg_nonblock(int fd, uint16_t op, uint32_t seq, const void *payload, uint32_t len) {
    struct lexaudio_msg_hdr hdr = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, seq };
    struct iovec iov[2] = { { &hdr, sizeof(hdr) }, { (void *)payload, len } };
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov    = iov;
    msg.msg_iovlen = (len > 0 && payload != NULL) ? 2 : 1;
    ssize_t r;
    do {
        r = sendmsg(fd, &msg, MSG_NOSIGNAL | MSG_DONTWAIT);
    } while (r < 0 && errno == EINTR);
    if (r == (ssize_t)(sizeof(hdr) + len)) return 0;
    if (r < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) return 1; /* drop slow subscriber frame */
    return -1;
}

static int recv_msg_fds(int fd, struct lexaudio_msg_hdr *hdr, void *payload, uint32_t max_len,
                        int *out_fds, int max_fds, int *out_nfds) {
    if (out_nfds) *out_nfds = 0;

    struct iovec iov;
    iov.iov_base = hdr;
    iov.iov_len  = sizeof(*hdr);

    union {
        char buf[CMSG_SPACE(sizeof(int) * 8)];
        struct cmsghdr align;
    } cmsg_u;
    memset(&cmsg_u, 0, sizeof(cmsg_u));

    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov        = &iov;
    msg.msg_iovlen     = 1;
    msg.msg_control    = cmsg_u.buf;
    msg.msg_controllen = sizeof(cmsg_u.buf);

    ssize_t r;
    do {
        r = recvmsg(fd, &msg, MSG_CMSG_CLOEXEC);
    } while (r < 0 && errno == EINTR);

    /* Always drain and close any unwanted/excess SCM_RIGHTS FDs to prevent FD-exhaustion DoS */
    int kept = 0;
    if (r > 0) {
        for (struct cmsghdr *cm = CMSG_FIRSTHDR(&msg); cm != NULL; cm = CMSG_NXTHDR(&msg, cm)) {
            if (cm->cmsg_level == SOL_SOCKET && cm->cmsg_type == SCM_RIGHTS &&
                cm->cmsg_len >= CMSG_LEN(0)) {
                int nf = (int)((cm->cmsg_len - CMSG_LEN(0)) / sizeof(int));
                int *arr = (int *)CMSG_DATA(cm);
                for (int i = 0; i < nf; i++) {
                    if (out_fds && out_nfds && kept < max_fds) {
                        out_fds[kept++] = arr[i];
                    } else {
                        close(arr[i]);
                    }
                }
            }
        }
    }
    if (out_nfds) *out_nfds = kept;

    if (r <= 0) goto fail;
    if ((size_t)r < sizeof(*hdr)) {
        if (recv_all(fd, (uint8_t *)hdr + r, sizeof(*hdr) - (size_t)r) != 0) goto fail;
    }
    if (hdr->magic != LEXAUDIO_MAGIC || hdr->version != LEXAUDIO_VERSION) goto fail;
    if (hdr->len > max_len) goto fail;
    if (hdr->len > 0) {
        if (recv_all(fd, payload, hdr->len) != 0) goto fail;
    }
    return 0;

fail:
    if (out_fds) {
        for (int i = 0; i < kept; i++) close(out_fds[i]);
    }
    if (out_nfds) *out_nfds = 0;
    return -1;
}

/* =========================================================================
 * Server Data Structures
 * ========================================================================= */
struct hw_backend {
    bool     used;
    uint32_t dev_id;
    char     sock_path[128];
    int      ctrl_fd;
    struct lexaudio_hw_info info;

    /* Playback hardware ring (server-private validated geometry + cursor) */
    int      pb_memfd;
    int      pb_evfd;
    void    *pb_map;
    size_t   pb_map_len;
    uint32_t pb_cap;
    uint16_t pb_channels;
    uint16_t pb_format;
    uint64_t pb_wr;
    bool     pb_inline;
    bool     pb_running;

    /* Capture hardware ring (server-private validated geometry + cursor) */
    int      cap_memfd;
    int      cap_evfd;
    void    *cap_map;
    size_t   cap_map_len;
    uint32_t cap_cap;
    uint16_t cap_channels;
    uint16_t cap_format;
    uint64_t cap_rd;
    bool     cap_running;

    uint32_t volume; /* 0..10000 */
    bool     muted;
    bool     is_null;
};

struct client_conn {
    bool     used;
    int      fd;
    uint32_t client_id;
    uint32_t pid;
    uint32_t uid;
    uint32_t gid;
    uint8_t  qos_class;
    uint8_t  sandboxed;
    bool     is_admin;
    bool     authed;
    bool     trusted_oss;
    bool     sub_events;
    bool     sub_meters;
    uint32_t role;
    char     app_name[32];
};

struct audio_stream {
    bool     used;
    uint32_t stream_id;
    int      client_idx;
    uint32_t pid;
    uint32_t uid;
    uint32_t dev_id;
    uint32_t direction;
    uint32_t role;
    uint32_t sample_rate;
    uint16_t channels;
    uint16_t format;
    uint32_t quantum_frames;
    uint32_t flags;
    uint32_t volume; /* 0..10000 */
    bool     muted;
    uint8_t  qos_class;
    uint8_t  sandboxed;
    char     app_name[32];

    /* memfd transport (server-private ring capacity + cursors so untrusted client cannot cause OOB) */
    int      ring_memfd;
    int      wake_evfd;
    void    *ring_map;
    size_t   ring_map_len;
    uint32_t ring_cap;
    uint64_t ring_rd;
    uint64_t ring_wr;

    /* Inline fallback ring (interleaved f32le stereo, power-of-two frames) */
    float   *inline_buf;
    uint64_t inline_wr;
    uint64_t inline_rd;
    uint32_t inline_state;

    /* Mixer DSP state (per-stream de-click ramp + linear resampler phase) */
    float    cur_gain;
    double   resample_pos;
    float    prev_l;
    float    prev_r;
    float    next_l;
    float    next_r;
    bool     resample_primed;
    uint16_t peak_l;
    uint16_t peak_r;
};

struct server_state {
    int      listen_fd;
    int      timer_fd;
    char     sock_path[128];
    char     hw_dir[128];
    uint8_t  auth_token[32];
    bool     have_token;
    uint8_t  admin_token[32];
    bool     have_admin_token;
    uint32_t session_uid;
    bool     enforce_uid;
    bool     allow_sandbox_capture;

    uint32_t next_client_id;
    uint32_t next_stream_id;
    uint32_t next_dev_id;

    uint32_t master_out_vol;
    uint32_t master_in_vol;
    bool     master_out_mute;
    bool     master_in_mute;
    bool     mic_kill;
    bool     dnd;
    uint32_t default_sink_id;
    uint32_t default_source_id;

    bool     hw_active;
    uint64_t mix_epoch_ns;
    uint64_t mix_epoch_frames;
    uint64_t last_active_ns;
    uint64_t last_meter_ns;
    uint64_t last_scan_ns;
    uint64_t mix_cycles;
    uint64_t xruns_total;
    uint16_t master_peak_l;
    uint16_t master_peak_r;

    /* Optional capture-tap buffer for --selftest / WAV verification */
    float   *tap_buf;
    size_t   tap_cap_frames;
    size_t   tap_len_frames;

    /* Explicit capture allowlist by PID */
    uint32_t cap_allow_pids[16];
    int      cap_allow_count;

    struct hw_backend  devs[MAX_HW_DEVS];
    struct client_conn clients[MAX_CLIENTS];
    struct audio_stream streams[MAX_STREAMS];
};

static struct server_state g_srv;

static void broadcast_state_event(void);

static struct hw_backend *find_dev(uint32_t dev_id) {
    for (int i = 0; i < MAX_HW_DEVS; i++) {
        if (g_srv.devs[i].used && g_srv.devs[i].dev_id == dev_id) return &g_srv.devs[i];
    }
    return NULL;
}

static struct hw_backend *find_default_dev(uint32_t dir) {
    uint32_t pref = (dir == LEXAUDIO_DIR_CAPTURE) ? g_srv.default_source_id : g_srv.default_sink_id;
    struct hw_backend *d = find_dev(pref);
    uint32_t bit = (dir == LEXAUDIO_DIR_CAPTURE) ? 2U : 1U;
    if (d && (d->info.directions & bit)) return d;
    /* Prefer non-null hardware backend first */
    for (int i = 0; i < MAX_HW_DEVS; i++) {
        if (g_srv.devs[i].used && !g_srv.devs[i].is_null && (g_srv.devs[i].info.directions & bit)) {
            return &g_srv.devs[i];
        }
    }
    for (int i = 0; i < MAX_HW_DEVS; i++) {
        if (g_srv.devs[i].used && (g_srv.devs[i].info.directions & bit)) return &g_srv.devs[i];
    }
    return NULL;
}

static int dev_sink_priority(const struct hw_backend *d) {
    if (!d || !d->used || !(d->info.directions & 1U)) return -1;
    if (d->is_null) return 0;
    int base = 10;
    if (d->info.kind == LEXAUDIO_DEV_USB_UAC) base = 30;
    else if (d->info.kind == LEXAUDIO_DEV_HDA_HDMI) base = 25;
    else if (d->info.kind == LEXAUDIO_DEV_HDA_ANALOG) base = 20;
    /* Strongly prefer physically plugged-in sinks over unplugged HDMI/DP ports */
    return d->info.plugged ? (base + 100) : base;
}

static void pick_defaults(void) {
    struct hw_backend *sink = find_dev(g_srv.default_sink_id);
    if (!sink || sink->is_null || !sink->info.plugged) {
        struct hw_backend *best = NULL;
        int best_prio = -1;
        for (int i = 0; i < MAX_HW_DEVS; i++) {
            struct hw_backend *d = &g_srv.devs[i];
            int p = dev_sink_priority(d);
            if (p > best_prio) { best_prio = p; best = d; }
        }
        if (best) g_srv.default_sink_id = best->dev_id;
    }
    struct hw_backend *src = find_dev(g_srv.default_source_id);
    if (!src || src->is_null) {
        struct hw_backend *best = NULL;
        for (int i = 0; i < MAX_HW_DEVS; i++) {
            struct hw_backend *d = &g_srv.devs[i];
            if (!d->used || !(d->info.directions & 2U)) continue;
            if (!best || (best->is_null && !d->is_null)) best = d;
        }
        if (best) g_srv.default_source_id = best->dev_id;
    }
}

static void close_hw_backend(struct hw_backend *d) {
    if (!d || !d->used) return;
    if (d->pb_map && d->pb_map != MAP_FAILED) munmap(d->pb_map, d->pb_map_len);
    if (d->pb_memfd >= 0) close(d->pb_memfd);
    if (d->pb_evfd >= 0) close(d->pb_evfd);
    if (d->cap_map && d->cap_map != MAP_FAILED) munmap(d->cap_map, d->cap_map_len);
    if (d->cap_memfd >= 0) close(d->cap_memfd);
    if (d->cap_evfd >= 0) close(d->cap_evfd);
    if (d->ctrl_fd >= 0) close(d->ctrl_fd);
    uint32_t old_id = d->dev_id;
    memset(d, 0, sizeof(*d));
    d->ctrl_fd = d->pb_memfd = d->pb_evfd = d->cap_memfd = d->cap_evfd = -1;
    if (g_srv.default_sink_id == old_id) g_srv.default_sink_id = 0;
    if (g_srv.default_source_id == old_id) g_srv.default_source_id = 0;
    pick_defaults();
    /* Re-route orphaned streams seamlessly to the new default sink/source */
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (!g_srv.streams[i].used) continue;
        if (g_srv.streams[i].dev_id == old_id) {
            g_srv.streams[i].dev_id = (g_srv.streams[i].direction == LEXAUDIO_DIR_CAPTURE)
                                      ? g_srv.default_source_id
                                      : g_srv.default_sink_id;
            g_srv.streams[i].cur_gain = 0.0f; /* 3 ms de-click fade-in on failover */
        }
    }
    broadcast_state_event();
}

static int hw_open_dir(struct hw_backend *d, uint32_t dir) {
    if (d->is_null || d->ctrl_fd < 0) return 0;
    struct lexaudio_hw_open_req req;
    memset(&req, 0, sizeof(req));
    req.direction     = dir;
    req.sample_rate   = d->info.sample_rate ? d->info.sample_rate : LEXAUDIO_CANON_RATE;
    req.channels      = d->info.channels ? d->info.channels : LEXAUDIO_CANON_CHANNELS;
    req.format        = d->info.format ? d->info.format : LEXAUDIO_FMT_S16LE;
    req.period_frames = d->info.period_frames ? d->info.period_frames : LEXAUDIO_DEFAULT_QUANTUM;

    if (send_msg_fds(d->ctrl_fd, LEXAUDIO_HW_OP_OPEN, 1, &req, sizeof(req), NULL, 0) != 0) return -1;

    struct lexaudio_msg_hdr hdr;
    struct lexaudio_stream_ready_rep rep;
    int fds[4] = {-1, -1, -1, -1};
    int nfds = 0;
    if (recv_msg_fds(d->ctrl_fd, &hdr, &rep, sizeof(rep), fds, 4, &nfds) != 0) return -1;
    if (hdr.op != LEXAUDIO_OP_STREAM_READY) {
        for (int i = 0; i < nfds; i++) close(fds[i]);
        return -1;
    }

    size_t sz = rep.ring_bytes;
    void *m = MAP_FAILED;
    if (nfds >= 2 && sz >= LEXAUDIO_RING_DATA_OFF + 4096U) {
        m = mmap(NULL, sz, PROT_READ | PROT_WRITE, MAP_SHARED, fds[0], 0);
    }
    if (m == MAP_FAILED) {
        for (int i = 0; i < nfds; i++) close(fds[i]);
        if (dir == LEXAUDIO_DIR_PLAYBACK) {
            /* Graceful cross-core SMP fallback: stream quanta via LEXAUDIO_HW_OP_PCM */
            d->pb_inline = true;
            return 0;
        }
        return -1;
    }

    for (int i = 2; i < nfds; i++) close(fds[i]);

    const struct lexaudio_ring_hdr *rh = (const struct lexaudio_ring_hdr *)m;
    uint32_t cap = rh->capacity_frames;
    uint16_t ch  = (rh->channels == 1U || rh->channels == 2U) ? rh->channels : 2U;
    uint16_t fmt = (rh->format == LEXAUDIO_FMT_S16LE || rh->format == LEXAUDIO_FMT_F32LE) ? rh->format : LEXAUDIO_FMT_S16LE;
    if (cap == 0U || (cap & (cap - 1U)) != 0U ||
        lexaudio_ring_total_bytes(cap, ch, fmt) > sz) {
        munmap(m, sz);
        close(fds[0]);
        close(fds[1]);
        if (dir == LEXAUDIO_DIR_PLAYBACK) {
            d->pb_inline = true;
            return 0;
        }
        return -1;
    }

    if (dir == LEXAUDIO_DIR_PLAYBACK) {
        d->pb_memfd    = fds[0];
        d->pb_evfd     = fds[1];
        d->pb_map      = m;
        d->pb_map_len  = sz;
        d->pb_cap      = cap;
        d->pb_channels = ch;
        d->pb_format   = fmt;
        d->pb_wr       = 0;
    } else {
        d->cap_memfd    = fds[0];
        d->cap_evfd     = fds[1];
        d->cap_map      = m;
        d->cap_map_len  = sz;
        d->cap_cap      = cap;
        d->cap_channels = ch;
        d->cap_format   = fmt;
        d->cap_rd       = 0;
    }
    return 0;
}

static void hw_set_running(struct hw_backend *d, uint32_t dir, bool run) {
    if (!d || !d->used || d->is_null || d->ctrl_fd < 0) return;
    bool *flag = (dir == LEXAUDIO_DIR_CAPTURE) ? &d->cap_running : &d->pb_running;
    if (*flag == run) return;
    uint32_t payload = dir;
    uint16_t op = run ? LEXAUDIO_HW_OP_START : LEXAUDIO_HW_OP_STOP;
    if (send_msg_fds(d->ctrl_fd, op, 2, &payload, sizeof(payload), NULL, 0) == 0) {
        *flag = run;
    } else {
        close_hw_backend(d);
    }
}

static void scan_hw_backends(void) {
    if (g_srv.hw_dir[0] == '\0') return;
    DIR *dir = opendir(g_srv.hw_dir);
    if (!dir) return;
    struct dirent *de;
    while ((de = readdir(dir)) != NULL) {
        if (de->d_name[0] == '.') continue;
        size_t nlen = strlen(de->d_name);
        bool is_sock = (nlen >= 6 && strcmp(de->d_name + nlen - 5, ".sock") == 0);
        bool is_reg  = (nlen >= 5 && strcmp(de->d_name + nlen - 4, ".reg") == 0);
        if (!is_sock && !is_reg) continue;
        char full[128];
        if (is_reg) {
            char regf[128];
            int rn = snprintf(regf, sizeof(regf), "%s/%s", g_srv.hw_dir, de->d_name);
            if (rn <= 0 || (size_t)rn >= sizeof(regf)) continue;
            int rfd = open(regf, O_RDONLY | O_CLOEXEC);
            if (rfd < 0) continue;
            ssize_t got = read(rfd, full, sizeof(full) - 1);
            close(rfd);
            if (got <= 0) continue;
            while (got > 0 && (full[got - 1] == '\n' || full[got - 1] == '\r' || full[got - 1] == ' ')) got--;
            full[got] = '\0';
            if (full[0] == '\0') continue;
        } else {
            int sn = snprintf(full, sizeof(full), "%s/%s", g_srv.hw_dir, de->d_name);
            if (sn <= 0 || (size_t)sn >= sizeof(full)) continue;
        }
        if (strcmp(full, g_srv.sock_path) == 0) continue;

        bool exists = false;
        for (int i = 0; i < MAX_HW_DEVS; i++) {
            if (g_srv.devs[i].used && strcmp(g_srv.devs[i].sock_path, full) == 0) {
                exists = true;
                break;
            }
        }
        if (exists) continue;

        int slot = -1;
        for (int i = 0; i < MAX_HW_DEVS; i++) {
            if (!g_srv.devs[i].used) { slot = i; break; }
        }
        if (slot < 0) break;

        int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (fd < 0) continue;
        struct sockaddr_un sa;
        memset(&sa, 0, sizeof(sa));
        sa.sun_family = AF_UNIX;
        copy_str(sa.sun_path, sizeof(sa.sun_path), full);
        if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
            close(fd);
            continue;
        }

        struct lexaudio_msg_hdr hdr;
        struct lexaudio_hw_info info;
        if (recv_msg_fds(fd, &hdr, &info, sizeof(info), NULL, 0, NULL) != 0 ||
            hdr.op != LEXAUDIO_HW_OP_INFO) {
            close(fd);
            continue;
        }

        struct hw_backend *d = &g_srv.devs[slot];
        memset(d, 0, sizeof(*d));
        d->used       = true;
        d->dev_id     = g_srv.next_dev_id++;
        d->ctrl_fd    = fd;
        d->pb_memfd   = d->pb_evfd = d->cap_memfd = d->cap_evfd = -1;
        d->info       = info;
        d->volume     = 10000U; /* Unity device gain; master_out_vol controls overall loudness */
        d->muted      = false;
        d->is_null    = false;
        copy_str(d->sock_path, sizeof(d->sock_path), full);

        if ((info.directions & 1U) && hw_open_dir(d, LEXAUDIO_DIR_PLAYBACK) != 0) {
            close_hw_backend(d);
            continue;
        }
        if ((info.directions & 2U) && hw_open_dir(d, LEXAUDIO_DIR_CAPTURE) != 0) {
            /* Playback-only still usable */
            d->info.directions &= ~2U;
        }

        printf("[lexaudiod] attached hw dev=%u name='%s' kind=%u rate=%u ch=%u dir=%u\n",
               d->dev_id, d->info.name, d->info.kind, d->info.sample_rate,
               d->info.channels, d->info.directions);
        fflush(stdout);
        pick_defaults();
        /* Move streams currently on Null sink over to newly attached real hardware */
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (!g_srv.streams[i].used) continue;
            struct hw_backend *cur = find_dev(g_srv.streams[i].dev_id);
            if (!cur || cur->is_null) {
                if (g_srv.streams[i].direction == LEXAUDIO_DIR_PLAYBACK && (d->info.directions & 1U)) {
                    g_srv.streams[i].dev_id = d->dev_id;
                    g_srv.streams[i].cur_gain = 0.0f;
                } else if (g_srv.streams[i].direction == LEXAUDIO_DIR_CAPTURE && (d->info.directions & 2U)) {
                    g_srv.streams[i].dev_id = d->dev_id;
                }
            }
        }
        broadcast_state_event();
    }
    closedir(dir);
}

static void register_null_backend(void) {
    struct hw_backend *d = &g_srv.devs[0];
    memset(d, 0, sizeof(*d));
    d->used              = true;
    d->dev_id            = g_srv.next_dev_id++;
    d->ctrl_fd           = d->pb_memfd = d->pb_evfd = d->cap_memfd = d->cap_evfd = -1;
    d->is_null           = true;
    d->volume            = 10000U;
    d->info.kind         = LEXAUDIO_DEV_NULL;
    d->info.directions   = 3U; /* playback + capture loopback */
    d->info.sample_rate  = LEXAUDIO_CANON_RATE;
    d->info.channels     = LEXAUDIO_CANON_CHANNELS;
    d->info.format       = LEXAUDIO_FMT_F32LE;
    d->info.period_frames = LEXAUDIO_DEFAULT_QUANTUM;
    d->info.plugged      = 1;
    strncpy(d->info.name, "Null Output (Software)", sizeof(d->info.name) - 1);
    g_srv.default_sink_id   = d->dev_id;
    g_srv.default_source_id = d->dev_id;
}

/* =========================================================================
 * Stream Lifecycle & Capture Privacy Policy
 * ========================================================================= */
static bool is_capture_allowed(uint32_t pid, uint8_t sandboxed) {
    if (!sandboxed || g_srv.allow_sandbox_capture) return true;
    for (int i = 0; i < g_srv.cap_allow_count; i++) {
        if (g_srv.cap_allow_pids[i] == pid) return true;
    }
    return false;
}

static uint32_t stream_get_state(const struct audio_stream *st) {
    if (st->flags & LEXAUDIO_RING_F_INLINE) return st->inline_state;
    if (!st->ring_map) return LEXAUDIO_STATE_STOPPED;
    const struct lexaudio_ring_hdr *h = (const struct lexaudio_ring_hdr *)st->ring_map;
    return __atomic_load_n(&h->state, __ATOMIC_ACQUIRE);
}

static void stream_set_state(struct audio_stream *st, uint32_t s) {
    if (st->flags & LEXAUDIO_RING_F_INLINE) {
        st->inline_state = s;
        return;
    }
    if (!st->ring_map) return;
    struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)st->ring_map;
    __atomic_store_n(&h->state, s, __ATOMIC_RELEASE);
}

static void close_stream(struct audio_stream *st) {
    if (!st || !st->used) return;
    if (st->ring_map && st->ring_map != MAP_FAILED) munmap(st->ring_map, st->ring_map_len);
    if (st->ring_memfd >= 0) close(st->ring_memfd);
    if (st->wake_evfd >= 0) close(st->wake_evfd);
    if (st->inline_buf) free(st->inline_buf);
    memset(st, 0, sizeof(*st));
    st->ring_memfd = st->wake_evfd = -1;
}

static void close_client_quiet(int ci) {
    struct client_conn *c = &g_srv.clients[ci];
    if (!c->used) return;
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (g_srv.streams[i].used && g_srv.streams[i].client_idx == ci) {
            close_stream(&g_srv.streams[i]);
        }
    }
    if (c->fd >= 0) close(c->fd);
    memset(c, 0, sizeof(*c));
    c->fd = -1;
}

static void close_client(int ci) {
    close_client_quiet(ci);
    broadcast_state_event();
}

static void build_state_snap(struct lexaudio_state_snap *snap) {
    memset(snap, 0, sizeof(*snap));
    snap->master_out_vol    = g_srv.master_out_vol;
    snap->master_in_vol     = g_srv.master_in_vol;
    snap->default_sink_id   = g_srv.default_sink_id;
    snap->default_source_id = g_srv.default_source_id;
    snap->master_out_mute   = g_srv.master_out_mute ? 1 : 0;
    snap->master_in_mute    = g_srv.master_in_mute ? 1 : 0;
    snap->mic_kill          = g_srv.mic_kill ? 1 : 0;
    snap->dnd               = g_srv.dnd ? 1 : 0;
    snap->hw_active         = g_srv.hw_active ? 1 : 0;
    snap->master_peak_l     = g_srv.master_peak_l;
    snap->master_peak_r     = g_srv.master_peak_r;
    snap->mix_cycles        = g_srv.mix_cycles;
    snap->xruns_total       = g_srv.xruns_total;

    uint16_t dc = 0;
    for (int i = 0; i < MAX_HW_DEVS && dc < LEXAUDIO_MAX_SNAP_DEVS; i++) {
        struct hw_backend *d = &g_srv.devs[i];
        if (!d->used) continue;
        struct lexaudio_dev_desc *dd = &snap->devs[dc++];
        dd->dev_id      = d->dev_id;
        dd->kind        = d->info.kind;
        dd->directions  = d->info.directions;
        dd->sample_rate = d->info.sample_rate;
        dd->channels    = d->info.channels;
        dd->format      = d->info.format;
        dd->volume      = d->volume;
        dd->muted       = d->muted ? 1 : 0;
        dd->plugged     = d->info.plugged;
        dd->running     = (d->pb_running || d->cap_running) ? 1 : 0;
        dd->is_default  = (d->dev_id == g_srv.default_sink_id || d->dev_id == g_srv.default_source_id) ? 1 : 0;
        strncpy(dd->name, d->info.name, sizeof(dd->name) - 1);
    }
    snap->dev_count = dc;

    uint16_t sc = 0;
    bool cap_any = false;
    for (int i = 0; i < MAX_STREAMS && sc < LEXAUDIO_MAX_SNAP_STREAMS; i++) {
        struct audio_stream *st = &g_srv.streams[i];
        if (!st->used) continue;
        uint32_t st_state = stream_get_state(st);
        if (st->direction == LEXAUDIO_DIR_CAPTURE && st_state == LEXAUDIO_STATE_RUNNING) {
            cap_any = true;
        }
        struct lexaudio_stream_desc *sd = &snap->streams[sc++];
        sd->stream_id   = st->stream_id;
        sd->pid         = st->pid;
        sd->uid         = st->uid;
        sd->dev_id      = st->dev_id;
        sd->direction   = st->direction;
        sd->role        = st->role;
        sd->sample_rate = st->sample_rate;
        sd->volume      = st->volume;
        sd->peak_l      = st->peak_l;
        sd->peak_r      = st->peak_r;
        sd->muted       = st->muted ? 1 : 0;
        sd->state       = (uint8_t)st_state;
        sd->qos_class   = st->qos_class;
        sd->sandboxed   = st->sandboxed;
        strncpy(sd->app_name, st->app_name, sizeof(sd->app_name) - 1);
    }
    snap->stream_count   = sc;
    snap->capture_active = cap_any ? 1 : 0;
}

static void broadcast_state_event(void) {
    static bool in_broadcast = false;
    if (in_broadcast) return;
    in_broadcast = true;
    struct lexaudio_state_snap snap;
    bool built = false;
    bool dead[MAX_CLIENTS];
    memset(dead, 0, sizeof(dead));
    for (int i = 0; i < MAX_CLIENTS; i++) {
        struct client_conn *c = &g_srv.clients[i];
        if (!c->used || !c->authed || !c->sub_events) continue;
        if (!built) { build_state_snap(&snap); built = true; }
        if (send_msg_nonblock(c->fd, LEXAUDIO_OP_EVT_STATE, 0, &snap, sizeof(snap)) < 0) {
            dead[i] = true;
        }
    }
    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (dead[i]) close_client_quiet(i);
    }
    in_broadcast = false;
}

/* =========================================================================
 * Audio Mixer Quantum Engine + Tickless Idle Timer Discipline
 * ========================================================================= */
static void set_mix_timer(bool armed, uint32_t quantum_frames) {
    if (g_srv.timer_fd < 0) return;
    struct itimerspec its;
    memset(&its, 0, sizeof(its));
    if (armed) {
        /* Wake at 4 ms (< 5.333 ms quantum) so ms-rounded timerfds never slip behind 48 kHz;
         * exact sample cadence is phase-locked to CLOCK_MONOTONIC in the main loop. */
        uint64_t ns = ((uint64_t)quantum_frames * 1000000000ULL) / LEXAUDIO_CANON_RATE;
        if (ns > 4000000ULL) ns = 4000000ULL;
        if (ns < 1000000ULL) ns = 1000000ULL;
        its.it_value.tv_nsec    = (long)(ns % 1000000000ULL);
        its.it_interval.tv_nsec = (long)(ns % 1000000000ULL);
    }
    (void)timerfd_settime(g_srv.timer_fd, 0, &its, NULL);
}

static bool has_active_streams(bool *any_playback, bool *any_capture) {
    *any_playback = false;
    *any_capture  = false;
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (!g_srv.streams[i].used) continue;
        uint32_t s = stream_get_state(&g_srv.streams[i]);
        if (s == LEXAUDIO_STATE_RUNNING || s == LEXAUDIO_STATE_DRAINING) {
            if (g_srv.streams[i].direction == LEXAUDIO_DIR_CAPTURE) *any_capture = true;
            else *any_playback = true;
        }
    }
    return *any_playback || *any_capture;
}

static void mix_one_quantum(uint32_t qframes);

static void ensure_audio_awake(void) {
    bool any_pb = false, any_cap = false;
    if (!has_active_streams(&any_pb, &any_cap)) return;
    g_srv.last_active_ns = monotonic_ns();
    bool waking = !g_srv.hw_active;
    if (waking) {
        g_srv.hw_active        = true;
        g_srv.mix_epoch_ns     = g_srv.last_active_ns;
        g_srv.mix_epoch_frames = 0ULL;
        set_mix_timer(true, LEXAUDIO_DEFAULT_QUANTUM);
        /* Pre-fill 2 quanta (~10.67 ms jitter headroom) into hardware rings before DMA starts */
        mix_one_quantum(LEXAUDIO_DEFAULT_QUANTUM);
        mix_one_quantum(LEXAUDIO_DEFAULT_QUANTUM);
        g_srv.mix_epoch_frames += (uint64_t)LEXAUDIO_DEFAULT_QUANTUM * 2ULL;
    }
    for (int i = 0; i < MAX_HW_DEVS; i++) {
        struct hw_backend *d = &g_srv.devs[i];
        if (!d->used || d->is_null) continue;
        bool need_pb = false, need_cap = false;
        for (int j = 0; j < MAX_STREAMS; j++) {
            struct audio_stream *st = &g_srv.streams[j];
            if (!st->used || st->dev_id != d->dev_id) continue;
            uint32_t s = stream_get_state(st);
            if (s == LEXAUDIO_STATE_RUNNING || s == LEXAUDIO_STATE_DRAINING) {
                if (st->direction == LEXAUDIO_DIR_CAPTURE) need_cap = true;
                else need_pb = true;
            }
        }
        if (need_pb && !d->pb_running) hw_set_running(d, LEXAUDIO_DIR_PLAYBACK, true);
        if (need_cap && !d->cap_running) hw_set_running(d, LEXAUDIO_DIR_CAPTURE, true);
    }
}

/* Pull one frame (stereo f32) from stream using server-private geometry & cursor (C3) */
static bool stream_pop_native_frame(struct audio_stream *st, float *out_l, float *out_r) {
    if (st->flags & LEXAUDIO_RING_F_INLINE) {
        if (st->inline_rd >= st->inline_wr) return false;
        uint32_t idx = (uint32_t)(st->inline_rd & (INLINE_RING_FRAMES - 1U));
        *out_l = st->inline_buf[idx * 2U + 0U];
        *out_r = st->inline_buf[idx * 2U + 1U];
        st->inline_rd++;
        return true;
    }
    if (!st->ring_map || st->ring_cap == 0U) return false;
    struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)st->ring_map;
    uint64_t wr = __atomic_load_n(&h->write_frames, __ATOMIC_ACQUIRE);
    uint64_t rd = st->ring_rd;
    if (rd >= wr) return false;
    /* Guard against client jumping write_frames backwards or > capacity */
    if ((wr - rd) > (uint64_t)st->ring_cap) rd = wr - (uint64_t)st->ring_cap;

    uint32_t mask = st->ring_cap - 1U;
    uint32_t slot = (uint32_t)(rd & mask);
    const uint8_t *base = (const uint8_t *)st->ring_map + LEXAUDIO_RING_DATA_OFF;
    uint16_t ch = st->channels ? st->channels : 2U;

    if (st->format == LEXAUDIO_FMT_S16LE) {
        const int16_t *p = (const int16_t *)base + (size_t)slot * ch;
        *out_l = s16_to_float(p[0]);
        *out_r = (ch >= 2U) ? s16_to_float(p[1]) : *out_l;
    } else if (st->format == LEXAUDIO_FMT_S32LE) {
        const int32_t *p = (const int32_t *)base + (size_t)slot * ch;
        *out_l = (float)p[0] / 2147483648.0f;
        *out_r = (ch >= 2U) ? ((float)p[1] / 2147483648.0f) : *out_l;
    } else {
        const float *p = (const float *)base + (size_t)slot * ch;
        *out_l = p[0];
        *out_r = (ch >= 2U) ? p[1] : *out_l;
    }
    st->ring_rd = rd + 1ULL;
    return true;
}

static void stream_push_capture_frame(struct audio_stream *st, float l, float r) {
    if (st->flags & LEXAUDIO_RING_F_INLINE) {
        if ((st->inline_wr - st->inline_rd) >= INLINE_RING_FRAMES) return;
        uint32_t idx = (uint32_t)(st->inline_wr & (INLINE_RING_FRAMES - 1U));
        st->inline_buf[idx * 2U + 0U] = l;
        st->inline_buf[idx * 2U + 1U] = r;
        st->inline_wr++;
        return;
    }
    if (!st->ring_map || st->ring_cap == 0U) return;
    struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)st->ring_map;
    uint64_t wr = st->ring_wr;
    uint64_t rd = __atomic_load_n(&h->read_frames, __ATOMIC_ACQUIRE);
    if (wr < rd || (wr - rd) >= st->ring_cap) {
        h->xrun_count++;
        g_srv.xruns_total++;
        return;
    }
    uint32_t slot = (uint32_t)(wr & (st->ring_cap - 1U));
    uint8_t *base = (uint8_t *)st->ring_map + LEXAUDIO_RING_DATA_OFF;
    uint16_t ch = st->channels ? st->channels : 2U;
    if (st->format == LEXAUDIO_FMT_S16LE) {
        int16_t *p = (int16_t *)base + (size_t)slot * ch;
        p[0] = float_to_s16(l);
        if (ch >= 2U) p[1] = float_to_s16(r);
    } else if (st->format == LEXAUDIO_FMT_S32LE) {
        int32_t *p = (int32_t *)base + (size_t)slot * ch;
        float yl = soft_limit(l), yr = soft_limit(r);
        p[0] = (int32_t)(yl * 2147483647.0f);
        if (ch >= 2U) p[1] = (int32_t)(yr * 2147483647.0f);
    } else {
        float *p = (float *)base + (size_t)slot * ch;
        p[0] = l;
        if (ch >= 2U) p[1] = r;
    }
    st->ring_wr = wr + 1ULL;
}

static void mix_one_quantum(uint32_t qframes) {
    if (qframes > MAX_QUANTUM_FRAMES) qframes = MAX_QUANTUM_FRAMES;
    uint64_t now = monotonic_ns();
    bool any_pb = false, any_cap = false;
    bool active = has_active_streams(&any_pb, &any_cap);

    if (!active) {
        if (g_srv.hw_active && (now - g_srv.last_active_ns) >= IDLE_SUSPEND_MS * 1000000ULL) {
            /* Tickless idle suspend: stop every hardware DMA engine & disarm timer! */
            for (int i = 0; i < MAX_HW_DEVS; i++) {
                if (g_srv.devs[i].used && !g_srv.devs[i].is_null) {
                    hw_set_running(&g_srv.devs[i], LEXAUDIO_DIR_PLAYBACK, false);
                    hw_set_running(&g_srv.devs[i], LEXAUDIO_DIR_CAPTURE, false);
                }
            }
            g_srv.hw_active     = false;
            g_srv.master_peak_l = 0;
            g_srv.master_peak_r = 0;
            set_mix_timer(false, 0);
            broadcast_state_event();
        }
        return;
    }

    g_srv.last_active_ns = now;
    g_srv.mix_cycles++;

    /* Check if any CALL stream is active (for media ducking) */
    bool call_active = false;
    for (int i = 0; i < MAX_STREAMS; i++) {
        if (g_srv.streams[i].used && g_srv.streams[i].role == LEXAUDIO_ROLE_CALL &&
            stream_get_state(&g_srv.streams[i]) == LEXAUDIO_STATE_RUNNING) {
            call_active = true;
            break;
        }
    }

    float master_gain = g_srv.master_out_mute ? 0.0f : vol_to_gain(g_srv.master_out_vol);
    float peak_ml = 0.0f, peak_mr = 0.0f;

    /* Mix per active output device */
    for (int di = 0; di < MAX_HW_DEVS; di++) {
        struct hw_backend *dev = &g_srv.devs[di];
        if (!dev->used || !(dev->info.directions & 1U)) continue;

        float mix_l[MAX_QUANTUM_FRAMES];
        float mix_r[MAX_QUANTUM_FRAMES];
        memset(mix_l, 0, sizeof(float) * qframes);
        memset(mix_r, 0, sizeof(float) * qframes);
        bool dev_has_pb = false;

        for (int si = 0; si < MAX_STREAMS; si++) {
            struct audio_stream *st = &g_srv.streams[si];
            if (!st->used || st->direction != LEXAUDIO_DIR_PLAYBACK || st->dev_id != dev->dev_id) continue;
            uint32_t s = stream_get_state(st);
            if (s != LEXAUDIO_STATE_RUNNING && s != LEXAUDIO_STATE_DRAINING) continue;
            dev_has_pb = true;

            float target_gain = vol_to_gain(st->volume);
            if (st->muted) target_gain = 0.0f;
            if (g_srv.dnd && st->role == LEXAUDIO_ROLE_NOTIFICATION) target_gain = 0.0f;
            if (call_active && st->role == LEXAUDIO_ROLE_MEDIA) target_gain *= 0.25f; /* -12 dB duck */

            double rate_step = (double)(st->sample_rate ? st->sample_rate : LEXAUDIO_CANON_RATE) /
                               (double)LEXAUDIO_CANON_RATE;
            float sp_l = 0.0f, sp_r = 0.0f;
            bool underran = false;

            for (uint32_t f = 0; f < qframes; f++) {
                float sl = 0.0f, sr = 0.0f;
                if (st->sample_rate == LEXAUDIO_CANON_RATE || st->sample_rate == 0U) {
                    if (!stream_pop_native_frame(st, &sl, &sr)) {
                        underran = true;
                        sl = sr = 0.0f;
                    }
                } else {
                    /* True linear interpolation adaptive resampler */
                    if (!st->resample_primed) {
                        if (stream_pop_native_frame(st, &st->prev_l, &st->prev_r) &&
                            stream_pop_native_frame(st, &st->next_l, &st->next_r)) {
                            st->resample_primed = true;
                        } else {
                            underran = true;
                        }
                    }
                    while (st->resample_pos >= 1.0 && !underran) {
                        st->resample_pos -= 1.0;
                        st->prev_l = st->next_l;
                        st->prev_r = st->next_r;
                        float nl = 0.0f, nr = 0.0f;
                        if (stream_pop_native_frame(st, &nl, &nr)) {
                            st->next_l = nl;
                            st->next_r = nr;
                        } else {
                            underran = true;
                            st->next_l = st->next_r = 0.0f;
                            break;
                        }
                    }
                    float frac = (float)st->resample_pos;
                    sl = st->prev_l + frac * (st->next_l - st->prev_l);
                    sr = st->prev_r + frac * (st->next_r - st->prev_r);
                    st->resample_pos += rate_step;
                }

                /* Smooth 3 ms de-click gain ramp */
                float tgt = underran ? 0.0f : target_gain;
                float step = 1.0f / (float)DECLICK_FRAMES;
                if (st->cur_gain < tgt) {
                    st->cur_gain += step;
                    if (st->cur_gain > tgt) st->cur_gain = tgt;
                } else if (st->cur_gain > tgt) {
                    st->cur_gain -= step;
                    if (st->cur_gain < tgt) st->cur_gain = tgt;
                }

                float gl = sl * st->cur_gain;
                float gr = sr * st->cur_gain;
                mix_l[f] += gl;
                mix_r[f] += gr;

                float al = gl < 0.0f ? -gl : gl;
                float ar = gr < 0.0f ? -gr : gr;
                if (al > sp_l) sp_l = al;
                if (ar > sp_r) sp_r = ar;
            }

            if (underran && s == LEXAUDIO_STATE_DRAINING) {
                stream_set_state(st, LEXAUDIO_STATE_STOPPED);
            } else if (underran && !(st->flags & LEXAUDIO_RING_F_INLINE) && st->ring_map) {
                struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)st->ring_map;
                h->xrun_count++;
                g_srv.xruns_total++;
            }

            st->peak_l = (uint16_t)(soft_limit(sp_l) * 10000.0f);
            st->peak_r = (uint16_t)(soft_limit(sp_r) * 10000.0f);

            /* Publish consumer cursor once per quantum & wake memfd client via eventfd */
            if (!(st->flags & LEXAUDIO_RING_F_INLINE) && st->ring_map) {
                struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)st->ring_map;
                __atomic_store_n(&h->read_frames, st->ring_rd, __ATOMIC_RELEASE);
                __atomic_store_n(&h->hw_clock_ns, now, __ATOMIC_RELEASE);
                if (st->wake_evfd >= 0) {
                    uint64_t one = 1;
                    (void)write(st->wake_evfd, &one, sizeof(one));
                }
            }
        }

        if (!dev_has_pb) continue;

        float dgain = (dev->muted ? 0.0f : vol_to_gain(dev->volume)) * master_gain;
        for (uint32_t f = 0; f < qframes; f++) {
            mix_l[f] = soft_limit(mix_l[f] * dgain);
            mix_r[f] = soft_limit(mix_r[f] * dgain);
            float al = mix_l[f] < 0.0f ? -mix_l[f] : mix_l[f];
            float ar = mix_r[f] < 0.0f ? -mix_r[f] : mix_r[f];
            if (al > peak_ml) peak_ml = al;
            if (ar > peak_mr) peak_mr = ar;
        }

        /* Optional selftest / diagnostic tap */
        if (g_srv.tap_buf && dev->dev_id == g_srv.default_sink_id) {
            for (uint32_t f = 0; f < qframes && g_srv.tap_len_frames < g_srv.tap_cap_frames; f++) {
                size_t p = g_srv.tap_len_frames++;
                g_srv.tap_buf[p * 2U + 0U] = mix_l[f];
                g_srv.tap_buf[p * 2U + 1U] = mix_r[f];
            }
        }

        /* Push mixed audio into hardware backend (zero-copy memfd OR SMP inline fallback) */
        if (!dev->is_null && dev->pb_inline && dev->ctrl_fd >= 0) {
            int16_t s16[MAX_QUANTUM_FRAMES * 2U];
            for (uint32_t f = 0; f < qframes; f++) {
                s16[f * 2U + 0U] = float_to_s16(mix_l[f]);
                s16[f * 2U + 1U] = float_to_s16(mix_r[f]);
            }
            if (send_msg_fds(dev->ctrl_fd, LEXAUDIO_HW_OP_PCM, 0, s16, qframes * 4U, NULL, 0) != 0) {
                close_hw_backend(dev);
            }
        } else if (!dev->is_null && dev->pb_map && dev->pb_cap > 0U) {
            struct lexaudio_ring_hdr *bh = (struct lexaudio_ring_hdr *)dev->pb_map;
            uint64_t wr = dev->pb_wr;
            uint64_t rd = __atomic_load_n(&bh->read_frames, __ATOMIC_ACQUIRE);
            uint32_t mask = dev->pb_cap - 1U;
            uint8_t *base = (uint8_t *)dev->pb_map + LEXAUDIO_RING_DATA_OFF;
            uint16_t ch = dev->pb_channels ? dev->pb_channels : 2U;
            for (uint32_t f = 0; f < qframes; f++) {
                if (wr >= rd && (wr - rd) >= dev->pb_cap) break;
                uint32_t slot = (uint32_t)(wr & mask);
                if (dev->pb_format == LEXAUDIO_FMT_S16LE) {
                    int16_t *p = (int16_t *)base + (size_t)slot * ch;
                    p[0] = float_to_s16(mix_l[f]);
                    if (ch >= 2U) p[1] = float_to_s16(mix_r[f]);
                } else {
                    float *p = (float *)base + (size_t)slot * ch;
                    p[0] = mix_l[f];
                    if (ch >= 2U) p[1] = mix_r[f];
                }
                wr++;
            }
            dev->pb_wr = wr;
            __atomic_store_n(&bh->write_ts_ns, now, __ATOMIC_RELEASE);
            __atomic_store_n(&bh->write_frames, wr, __ATOMIC_RELEASE);
            if (dev->pb_evfd >= 0) {
                uint64_t one = 1;
                (void)write(dev->pb_evfd, &one, sizeof(one));
            }
        }
    }

    /* Capture distribution: pull each hardware capture source ONCE per quantum, then fan out (M3) */
    if (any_cap) {
        float cap_gain = (g_srv.mic_kill || g_srv.master_in_mute) ? 0.0f : vol_to_gain(g_srv.master_in_vol);
        for (int di = 0; di < MAX_HW_DEVS; di++) {
            struct hw_backend *dev = &g_srv.devs[di];
            if (!dev->used) continue;
            bool dev_has_cap = false;
            for (int si = 0; si < MAX_STREAMS; si++) {
                if (g_srv.streams[si].used && g_srv.streams[si].direction == LEXAUDIO_DIR_CAPTURE &&
                    g_srv.streams[si].dev_id == dev->dev_id &&
                    stream_get_state(&g_srv.streams[si]) == LEXAUDIO_STATE_RUNNING) {
                    dev_has_cap = true;
                    break;
                }
            }
            if (!dev_has_cap) continue;

            float src_l[MAX_QUANTUM_FRAMES];
            float src_r[MAX_QUANTUM_FRAMES];
            memset(src_l, 0, sizeof(float) * qframes);
            memset(src_r, 0, sizeof(float) * qframes);

            if (!dev->is_null && dev->cap_map && dev->cap_cap > 0U) {
                struct lexaudio_ring_hdr *ch = (struct lexaudio_ring_hdr *)dev->cap_map;
                uint64_t wr = __atomic_load_n(&ch->write_frames, __ATOMIC_ACQUIRE);
                uint64_t rd = dev->cap_rd;
                const uint8_t *base = (const uint8_t *)dev->cap_map + LEXAUDIO_RING_DATA_OFF;
                uint16_t nch = dev->cap_channels ? dev->cap_channels : 2U;
                for (uint32_t f = 0; f < qframes && rd < wr; f++) {
                    uint32_t slot = (uint32_t)(rd & (dev->cap_cap - 1U));
                    if (dev->cap_format == LEXAUDIO_FMT_S16LE) {
                        const int16_t *p = (const int16_t *)base + (size_t)slot * nch;
                        src_l[f] = s16_to_float(p[0]);
                        src_r[f] = (nch >= 2U) ? s16_to_float(p[1]) : src_l[f];
                    } else {
                        const float *p = (const float *)base + (size_t)slot * nch;
                        src_l[f] = p[0];
                        src_r[f] = (nch >= 2U) ? p[1] : src_l[f];
                    }
                    rd++;
                }
                dev->cap_rd = rd;
                __atomic_store_n(&ch->read_frames, rd, __ATOMIC_RELEASE);
            }

            for (int si = 0; si < MAX_STREAMS; si++) {
                struct audio_stream *st = &g_srv.streams[si];
                if (!st->used || st->direction != LEXAUDIO_DIR_CAPTURE || st->dev_id != dev->dev_id) continue;
                if (stream_get_state(st) != LEXAUDIO_STATE_RUNNING) continue;
                float sg = cap_gain * (st->muted ? 0.0f : vol_to_gain(st->volume));
                float sp_l = 0.0f, sp_r = 0.0f;
                for (uint32_t f = 0; f < qframes; f++) {
                    float cl = src_l[f] * sg;
                    float cr = src_r[f] * sg;
                    stream_push_capture_frame(st, cl, cr);
                    float al = cl < 0.0f ? -cl : cl;
                    float ar = cr < 0.0f ? -cr : cr;
                    if (al > sp_l) sp_l = al;
                    if (ar > sp_r) sp_r = ar;
                }
                st->peak_l = (uint16_t)(soft_limit(sp_l) * 10000.0f);
                st->peak_r = (uint16_t)(soft_limit(sp_r) * 10000.0f);
                if (!(st->flags & LEXAUDIO_RING_F_INLINE) && st->ring_map) {
                    struct lexaudio_ring_hdr *sh = (struct lexaudio_ring_hdr *)st->ring_map;
                    __atomic_store_n(&sh->write_frames, st->ring_wr, __ATOMIC_RELEASE);
                    if (st->wake_evfd >= 0) {
                        uint64_t one = 1;
                        (void)write(st->wake_evfd, &one, sizeof(one));
                    }
                }
            }
        }
    }

    g_srv.master_peak_l = (uint16_t)(peak_ml * 10000.0f);
    g_srv.master_peak_r = (uint16_t)(peak_mr * 10000.0f);

    /* Bounded 20 Hz non-blocking meter push ONLY to UI subscribers requesting meters */
    if ((now - g_srv.last_meter_ns) >= 50000000ULL) {
        g_srv.last_meter_ns = now;
        struct lexaudio_state_snap snap;
        bool built = false;
        bool dead[MAX_CLIENTS];
        memset(dead, 0, sizeof(dead));
        for (int i = 0; i < MAX_CLIENTS; i++) {
            struct client_conn *c = &g_srv.clients[i];
            if (!c->used || !c->authed || !c->sub_meters) continue;
            if (!built) { build_state_snap(&snap); built = true; }
            if (send_msg_nonblock(c->fd, LEXAUDIO_OP_EVT_METERS, 0, &snap, sizeof(snap)) < 0) {
                dead[i] = true;
            }
        }
        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (dead[i]) close_client_quiet(i);
        }
    }
}

/* =========================================================================
 * Client Request Dispatch
 * ========================================================================= */
static void send_err(int fd, uint32_t seq, int32_t err_no, const char *msg) {
    struct lexaudio_err_rep rep;
    memset(&rep, 0, sizeof(rep));
    rep.err_no = err_no;
    strncpy(rep.msg, msg, sizeof(rep.msg) - 1);
    (void)send_msg_fds(fd, LEXAUDIO_OP_REPLY_ERR, seq, &rep, sizeof(rep), NULL, 0);
}

static void handle_client_msg(int ci) {
    struct client_conn *c = &g_srv.clients[ci];
    struct lexaudio_msg_hdr hdr;
    static uint8_t payload[65536];
    if (recv_msg_fds(c->fd, &hdr, payload, sizeof(payload), NULL, 0, NULL) != 0) {
        close_client(ci);
        return;
    }

    if (hdr.op == LEXAUDIO_OP_HELLO) {
        if (hdr.len < sizeof(struct lexaudio_hello_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad hello");
            return;
        }
        const struct lexaudio_hello_req *req = (const struct lexaudio_hello_req *)payload;
        bool admin_ok = (g_srv.have_admin_token && (req->flags & 1U) &&
                         const_time_eq(req->token, g_srv.admin_token, 32));
        if (g_srv.have_token && !c->trusted_oss && !admin_ok) {
            if (!(req->flags & 1U) || !const_time_eq(req->token, g_srv.auth_token, 32)) {
                send_err(c->fd, hdr.seq, EACCES, "bad auth token");
                close_client(ci);
                return;
            }
        }
        c->authed   = true;
        c->is_admin = admin_ok || c->trusted_oss || (!g_srv.have_admin_token && !c->sandboxed);
        c->role   = req->role;
        memcpy(c->app_name, req->app_name, sizeof(c->app_name));
        c->app_name[sizeof(c->app_name) - 1] = '\0';
        if (c->app_name[0] == '\0') snprintf(c->app_name, sizeof(c->app_name), "pid-%u", c->pid);

        struct lexaudio_hello_rep rep;
        memset(&rep, 0, sizeof(rep));
        rep.client_id         = c->client_id;
        rep.default_sink_id   = g_srv.default_sink_id;
        rep.default_source_id = g_srv.default_source_id;
        rep.master_vol        = g_srv.master_out_vol;
        rep.master_mute       = g_srv.master_out_mute ? 1 : 0;
        rep.mic_kill          = g_srv.mic_kill ? 1 : 0;
        rep.dnd               = g_srv.dnd ? 1 : 0;
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, &rep, sizeof(rep), NULL, 0);
        return;
    }

    if (!c->authed) {
        send_err(c->fd, hdr.seq, EACCES, "not authenticated");
        close_client(ci);
        return;
    }

    switch (hdr.op) {
    case LEXAUDIO_OP_OPEN_STREAM: {
        if (hdr.len < sizeof(struct lexaudio_open_stream_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad open_stream");
            return;
        }
        const struct lexaudio_open_stream_req *req = (const struct lexaudio_open_stream_req *)payload;
        uint8_t qos = 2, sbx = 0;
        query_pid_badges(c->pid, &qos, &sbx);
        if (req->direction == LEXAUDIO_DIR_CAPTURE && !is_capture_allowed(c->pid, sbx)) {
            send_err(c->fd, hdr.seq, EPERM, "capture denied by sandbox policy");
            return;
        }

        int slot = -1;
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (!g_srv.streams[i].used) { slot = i; break; }
        }
        if (slot < 0) {
            send_err(c->fd, hdr.seq, ENOSPC, "max streams reached");
            return;
        }

        struct hw_backend *dev = req->target_dev_id ? find_dev(req->target_dev_id)
                                                    : find_default_dev(req->direction);
        if (!dev) dev = find_default_dev(req->direction);
        if (!dev) {
            send_err(c->fd, hdr.seq, ENODEV, "no audio device");
            return;
        }

        uint32_t rate = req->sample_rate ? req->sample_rate : LEXAUDIO_CANON_RATE;
        if (rate < 8000U || rate > 192000U) {
            send_err(c->fd, hdr.seq, EINVAL, "sample_rate out of range (8000..192000)");
            return;
        }
        uint16_t ch   = (req->channels == 1U || req->channels == 2U) ? req->channels : 2U;
        uint16_t fmt  = (req->format >= LEXAUDIO_FMT_F32LE && req->format <= LEXAUDIO_FMT_S32LE)
                        ? req->format : LEXAUDIO_FMT_F32LE;
        uint32_t qf   = (req->quantum_frames >= 64U && req->quantum_frames <= MAX_QUANTUM_FRAMES)
                        ? req->quantum_frames : LEXAUDIO_DEFAULT_QUANTUM;

        struct audio_stream *st = &g_srv.streams[slot];
        memset(st, 0, sizeof(*st));
        st->used           = true;
        st->stream_id      = g_srv.next_stream_id++;
        st->client_idx     = ci;
        st->pid            = c->pid;
        st->uid            = c->uid;
        st->dev_id         = dev->dev_id;
        st->direction      = req->direction == LEXAUDIO_DIR_CAPTURE ? LEXAUDIO_DIR_CAPTURE : LEXAUDIO_DIR_PLAYBACK;
        st->role           = req->role;
        st->sample_rate    = rate;
        st->channels       = ch;
        st->format         = fmt;
        st->quantum_frames = qf;
        st->flags          = req->flags;
        st->volume         = 10000U;
        st->qos_class      = qos;
        st->sandboxed      = sbx;
        st->ring_memfd     = -1;
        st->wake_evfd      = -1;
        if (req->stream_name[0]) {
            copy_str(st->app_name, sizeof(st->app_name), req->stream_name);
        } else {
            copy_str(st->app_name, sizeof(st->app_name), c->app_name);
        }

        struct lexaudio_stream_ready_rep rep;
        memset(&rep, 0, sizeof(rep));
        rep.stream_id       = st->stream_id;
        rep.sample_rate     = rate;
        rep.channels        = ch;
        rep.format          = fmt;
        rep.capacity_frames = (req->flags & LEXAUDIO_RING_F_INLINE) ? INLINE_RING_FRAMES : LEXAUDIO_RING_FRAMES;
        rep.quantum_frames  = qf;
        rep.dev_id          = dev->dev_id;

        if (req->flags & LEXAUDIO_RING_F_INLINE) {
            st->inline_buf = (float *)calloc((size_t)INLINE_RING_FRAMES * 2U, sizeof(float));
            if (!st->inline_buf) {
                close_stream(st);
                send_err(c->fd, hdr.seq, ENOMEM, "oom");
                return;
            }
            st->inline_state = LEXAUDIO_STATE_STOPPED;
            rep.ring_bytes   = 0;
            (void)send_msg_fds(c->fd, LEXAUDIO_OP_STREAM_READY, hdr.seq, &rep, sizeof(rep), NULL, 0);
        } else {
            size_t total = lexaudio_ring_total_bytes(LEXAUDIO_RING_FRAMES, ch, fmt);
            total = (total + 4095U) & ~(size_t)4095U;
            int mfd = (int)syscall(SYS_memfd_create, "lexaudio-ring", MFD_CLOEXEC);
            if (mfd < 0 || ftruncate(mfd, (off_t)total) != 0) {
                if (mfd >= 0) close(mfd);
                close_stream(st);
                send_err(c->fd, hdr.seq, ENOMEM, "memfd_create failed");
                return;
            }
            void *map = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
            if (map == MAP_FAILED) {
                close(mfd);
                close_stream(st);
                send_err(c->fd, hdr.seq, ENOMEM, "mmap failed");
                return;
            }
            int efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
            if (efd < 0) {
                munmap(map, total);
                close(mfd);
                close_stream(st);
                send_err(c->fd, hdr.seq, ENOMEM, "eventfd failed");
                return;
            }
            memset(map, 0, total);
            struct lexaudio_ring_hdr *rh = (struct lexaudio_ring_hdr *)map;
            rh->magic           = LEXAUDIO_MAGIC;
            rh->version         = LEXAUDIO_VERSION;
            rh->sample_rate     = rate;
            rh->channels        = ch;
            rh->format          = fmt;
            rh->capacity_frames = LEXAUDIO_RING_FRAMES;
            rh->quantum_frames  = qf;
            rh->flags           = req->flags;
            rh->direction       = st->direction;
            rh->state           = LEXAUDIO_STATE_STOPPED;

            st->ring_memfd   = mfd;
            st->wake_evfd    = efd;
            st->ring_map     = map;
            st->ring_map_len = total;
            st->ring_cap     = LEXAUDIO_RING_FRAMES;
            st->ring_rd      = 0;
            st->ring_wr      = 0;
            rep.ring_bytes   = (uint32_t)total;

            int pass_fds[2] = {mfd, efd};
            if (send_msg_fds(c->fd, LEXAUDIO_OP_STREAM_READY, hdr.seq, &rep, sizeof(rep), pass_fds, 2) != 0) {
                close_stream(st);
                return;
            }
        }
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_STREAM_CTL: {
        if (hdr.len < sizeof(struct lexaudio_stream_ctl_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad stream_ctl");
            return;
        }
        const struct lexaudio_stream_ctl_req *req = (const struct lexaudio_stream_ctl_req *)payload;
        struct audio_stream *st = NULL;
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (g_srv.streams[i].used && g_srv.streams[i].stream_id == req->stream_id &&
                g_srv.streams[i].client_idx == ci) {
                st = &g_srv.streams[i];
                break;
            }
        }
        if (!st) {
            send_err(c->fd, hdr.seq, ENOENT, "unknown stream");
            return;
        }
        if (req->action == LEXAUDIO_ACT_START) {
            st->cur_gain = 0.0f;
            stream_set_state(st, LEXAUDIO_STATE_RUNNING);
            ensure_audio_awake();
        } else if (req->action == LEXAUDIO_ACT_PAUSE) {
            stream_set_state(st, LEXAUDIO_STATE_PAUSED);
        } else if (req->action == LEXAUDIO_ACT_DRAIN) {
            stream_set_state(st, LEXAUDIO_STATE_DRAINING);
            ensure_audio_awake();
        } else if (req->action == LEXAUDIO_ACT_CLOSE) {
            close_stream(st);
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_PCM_WRITE: {
        if (hdr.len < sizeof(struct lexaudio_pcm_hdr)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad pcm_write");
            return;
        }
        const struct lexaudio_pcm_hdr *ph = (const struct lexaudio_pcm_hdr *)payload;
        struct audio_stream *st = NULL;
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (g_srv.streams[i].used && g_srv.streams[i].stream_id == ph->stream_id &&
                g_srv.streams[i].client_idx == ci) {
                st = &g_srv.streams[i];
                break;
            }
        }
        if (!st || !(st->flags & LEXAUDIO_RING_F_INLINE) || !st->inline_buf) {
            send_err(c->fd, hdr.seq, EINVAL, "not inline stream");
            return;
        }
        const uint8_t *samples = payload + sizeof(*ph);
        size_t sbytes = hdr.len - sizeof(*ph);
        uint32_t bps = lexaudio_bytes_per_sample(st->format) * st->channels;
        uint32_t frames = ph->frames;
        if (bps == 0 || (size_t)frames * bps > sbytes) frames = (uint32_t)(sbytes / (bps ? bps : 1U));
        uint32_t written = 0;
        for (uint32_t f = 0; f < frames; f++) {
            if ((st->inline_wr - st->inline_rd) >= INLINE_RING_FRAMES) break;
            float l = 0.0f, r = 0.0f;
            if (st->format == LEXAUDIO_FMT_S16LE) {
                const int16_t *p = (const int16_t *)samples + (size_t)f * st->channels;
                l = s16_to_float(p[0]);
                r = (st->channels >= 2U) ? s16_to_float(p[1]) : l;
            } else if (st->format == LEXAUDIO_FMT_S32LE) {
                const int32_t *p = (const int32_t *)samples + (size_t)f * st->channels;
                l = (float)p[0] / 2147483648.0f;
                r = (st->channels >= 2U) ? ((float)p[1] / 2147483648.0f) : l;
            } else {
                const float *p = (const float *)samples + (size_t)f * st->channels;
                l = p[0];
                r = (st->channels >= 2U) ? p[1] : l;
            }
            uint32_t idx = (uint32_t)(st->inline_wr & (INLINE_RING_FRAMES - 1U));
            st->inline_buf[idx * 2U + 0U] = l;
            st->inline_buf[idx * 2U + 1U] = r;
            st->inline_wr++;
            written++;
        }
        if (st->inline_state == LEXAUDIO_STATE_STOPPED && written > 0) {
            st->inline_state = LEXAUDIO_STATE_RUNNING;
            ensure_audio_awake();
        }
        struct lexaudio_pcm_hdr rep = { st->stream_id, written };
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, &rep, sizeof(rep), NULL, 0);
        break;
    }

    case LEXAUDIO_OP_PCM_READ: {
        if (hdr.len < sizeof(struct lexaudio_pcm_hdr)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad pcm_read");
            return;
        }
        const struct lexaudio_pcm_hdr *ph = (const struct lexaudio_pcm_hdr *)payload;
        struct audio_stream *st = NULL;
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (g_srv.streams[i].used && g_srv.streams[i].stream_id == ph->stream_id &&
                g_srv.streams[i].client_idx == ci) {
                st = &g_srv.streams[i];
                break;
            }
        }
        if (!st || !(st->flags & LEXAUDIO_RING_F_INLINE) || !st->inline_buf) {
            send_err(c->fd, hdr.seq, EINVAL, "not inline capture stream");
            return;
        }
        uint32_t want = ph->frames;
        if (want > 1024U) want = 1024U;
        uint8_t out_buf[sizeof(struct lexaudio_pcm_hdr) + 1024U * 8U];
        struct lexaudio_pcm_hdr *oh = (struct lexaudio_pcm_hdr *)out_buf;
        float *dst = (float *)(out_buf + sizeof(*oh));
        uint32_t got = 0;
        while (got < want && st->inline_rd < st->inline_wr) {
            uint32_t idx = (uint32_t)(st->inline_rd & (INLINE_RING_FRAMES - 1U));
            dst[got * 2U + 0U] = st->inline_buf[idx * 2U + 0U];
            dst[got * 2U + 1U] = st->inline_buf[idx * 2U + 1U];
            st->inline_rd++;
            got++;
        }
        oh->stream_id = st->stream_id;
        oh->frames    = got;
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_PCM_DATA, hdr.seq, out_buf,
                           (uint32_t)(sizeof(*oh) + got * 8U), NULL, 0);
        break;
    }

    case LEXAUDIO_OP_GET_STATE: {
        struct lexaudio_state_snap snap;
        build_state_snap(&snap);
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_STATE_SNAP, hdr.seq, &snap, sizeof(snap), NULL, 0);
        break;
    }

    case LEXAUDIO_OP_SET_VOLUME: {
        if (hdr.len < sizeof(struct lexaudio_vol_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad set_volume");
            return;
        }
        const struct lexaudio_vol_req *req = (const struct lexaudio_vol_req *)payload;
        uint32_t v = req->value > 10000U ? 10000U : req->value;
        if (req->target_kind == LEXAUDIO_TGT_MASTER_OUT) {
            g_srv.master_out_vol = v;
        } else if (req->target_kind == LEXAUDIO_TGT_MASTER_IN) {
            g_srv.master_in_vol = v;
        } else if (req->target_kind == LEXAUDIO_TGT_DEVICE) {
            struct hw_backend *d = find_dev(req->target_id);
            if (d) d->volume = v;
        } else if (req->target_kind == LEXAUDIO_TGT_STREAM) {
            for (int i = 0; i < MAX_STREAMS; i++) {
                if (g_srv.streams[i].used && g_srv.streams[i].stream_id == req->target_id) {
                    if (!c->is_admin && g_srv.streams[i].client_idx != ci) {
                        send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot modify other stream");
                        return;
                    }
                    g_srv.streams[i].volume = v;
                }
            }
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_SET_MUTE: {
        if (hdr.len < sizeof(struct lexaudio_vol_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad set_mute");
            return;
        }
        const struct lexaudio_vol_req *req = (const struct lexaudio_vol_req *)payload;
        bool m = req->value != 0U;
        if (req->target_kind == LEXAUDIO_TGT_MASTER_OUT) g_srv.master_out_mute = m;
        else if (req->target_kind == LEXAUDIO_TGT_MASTER_IN) g_srv.master_in_mute = m;
        else if (req->target_kind == LEXAUDIO_TGT_MIC_KILL) {
            if (!c->is_admin) {
                send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot toggle mic kill-switch");
                return;
            }
            g_srv.mic_kill = m;
        } else if (req->target_kind == LEXAUDIO_TGT_DEVICE) {
            struct hw_backend *d = find_dev(req->target_id);
            if (d) d->muted = m;
        } else if (req->target_kind == LEXAUDIO_TGT_STREAM) {
            for (int i = 0; i < MAX_STREAMS; i++) {
                if (g_srv.streams[i].used && g_srv.streams[i].stream_id == req->target_id) {
                    if (!c->is_admin && g_srv.streams[i].client_idx != ci) {
                        send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot mute other stream");
                        return;
                    }
                    g_srv.streams[i].muted = m;
                }
            }
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_SET_DEFAULT_DEV: {
        if (hdr.len < sizeof(struct lexaudio_vol_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad set_default");
            return;
        }
        const struct lexaudio_vol_req *req = (const struct lexaudio_vol_req *)payload;
        struct hw_backend *d = find_dev(req->target_id);
        if (!d) {
            send_err(c->fd, hdr.seq, ENOENT, "unknown device");
            return;
        }
        if (req->target_kind == LEXAUDIO_TGT_MASTER_IN && (d->info.directions & 2U)) {
            g_srv.default_source_id = d->dev_id;
        } else if (d->info.directions & 1U) {
            uint32_t old = g_srv.default_sink_id;
            g_srv.default_sink_id = d->dev_id;
            /* Live hot-swap all streams following the previous default sink */
            for (int i = 0; i < MAX_STREAMS; i++) {
                if (g_srv.streams[i].used && g_srv.streams[i].direction == LEXAUDIO_DIR_PLAYBACK &&
                    g_srv.streams[i].dev_id == old) {
                    g_srv.streams[i].dev_id   = d->dev_id;
                    g_srv.streams[i].cur_gain = 0.0f; /* 3 ms de-click ramp */
                }
            }
            ensure_audio_awake();
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_MOVE_STREAM: {
        if (hdr.len < sizeof(struct lexaudio_move_req)) {
            send_err(c->fd, hdr.seq, EINVAL, "bad move_stream");
            return;
        }
        const struct lexaudio_move_req *req = (const struct lexaudio_move_req *)payload;
        if (!find_dev(req->dev_id)) {
            send_err(c->fd, hdr.seq, ENOENT, "unknown device");
            return;
        }
        for (int i = 0; i < MAX_STREAMS; i++) {
            if (g_srv.streams[i].used && g_srv.streams[i].stream_id == req->stream_id) {
                if (!c->is_admin && g_srv.streams[i].client_idx != ci) {
                    send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot move other stream");
                    return;
                }
                g_srv.streams[i].dev_id   = req->dev_id;
                g_srv.streams[i].cur_gain = 0.0f;
            }
        }
        ensure_audio_awake();
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_SET_DND: {
        if (!c->is_admin) {
            send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot toggle DND");
            return;
        }
        if (hdr.len >= 4) {
            uint32_t v = 0;
            memcpy(&v, payload, 4);
            g_srv.dnd = (v != 0U);
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        broadcast_state_event();
        break;
    }

    case LEXAUDIO_OP_SUBSCRIBE: {
        if (hdr.len >= sizeof(struct lexaudio_subscribe_req)) {
            const struct lexaudio_subscribe_req *req = (const struct lexaudio_subscribe_req *)payload;
            c->sub_events = req->want_events != 0;
            c->sub_meters = req->want_meters != 0;
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        break;
    }

    case LEXAUDIO_OP_ALLOW_CAPTURE: {
        if (!c->is_admin) {
            send_err(c->fd, hdr.seq, EPERM, "unprivileged peer cannot grant capture policy");
            return;
        }
        if (hdr.len >= 8) {
            uint32_t pid = 0, allow = 0;
            memcpy(&pid, payload, 4);
            memcpy(&allow, payload + 4, 4);
            if (allow && g_srv.cap_allow_count < 16) {
                g_srv.cap_allow_pids[g_srv.cap_allow_count++] = pid;
            } else if (!allow) {
                for (int i = 0; i < g_srv.cap_allow_count; i++) {
                    if (g_srv.cap_allow_pids[i] == pid) {
                        g_srv.cap_allow_pids[i] = g_srv.cap_allow_pids[--g_srv.cap_allow_count];
                        break;
                    }
                }
            }
        }
        (void)send_msg_fds(c->fd, LEXAUDIO_OP_REPLY_OK, hdr.seq, NULL, 0, NULL, 0);
        break;
    }

    default:
        send_err(c->fd, hdr.seq, ENOSYS, "unknown op");
        break;
    }
}

static void accept_client(void) {
    int fd = accept4(g_srv.listen_fd, NULL, NULL, SOCK_CLOEXEC);
    if (fd < 0) return;

    struct lex_ucred cred;
    memset(&cred, 0, sizeof(cred));
    socklen_t clen = sizeof(cred);
    bool cred_ok = (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &clen) == 0 && clen >= sizeof(cred));
    if (g_srv.enforce_uid) {
        if (!cred_ok || (cred.uid != g_srv.session_uid && cred.uid != 0U)) {
            close(fd);
            return;
        }
    }

    /* Bound blocking client I/O so a malicious or stalled peer cannot freeze lexaudiod (C8) */
    struct timeval tv = { 0, 200000 }; /* 200 ms */
    (void)setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    (void)setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    int slot = -1;
    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (!g_srv.clients[i].used) { slot = i; break; }
    }
    if (slot < 0) { close(fd); return; }

    struct client_conn *c = &g_srv.clients[slot];
    memset(c, 0, sizeof(*c));
    c->used        = true;
    c->fd          = fd;
    c->client_id   = g_srv.next_client_id++;
    c->pid         = (cred_ok && cred.pid > 0) ? (uint32_t)cred.pid : 0U;
    c->uid         = cred_ok ? cred.uid : 0xFFFFFFFFU;
    c->gid         = cred_ok ? cred.gid : 0xFFFFFFFFU;
    c->trusted_oss = (cred_ok && cred.uid == 0U);
    query_pid_badges(c->pid, &c->qos_class, &c->sandboxed);
}

static int load_token_file(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return -1;
    uint8_t raw[128];
    ssize_t n = read(fd, raw, sizeof(raw));
    close(fd);
    if (n < 32) return -1;
    /* Support either raw 32 bytes or 64 hex chars */
    if (n >= 64) {
        bool all_hex = true;
        for (int i = 0; i < 64; i++) {
            uint8_t ch = raw[i];
            if (!((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F'))) {
                all_hex = false;
                break;
            }
        }
        if (all_hex) {
            for (int i = 0; i < 32; i++) {
                uint8_t hi = raw[i * 2], lo = raw[i * 2 + 1];
                uint8_t a = (hi <= '9') ? (uint8_t)(hi - '0') : (uint8_t)((hi | 32) - 'a' + 10);
                uint8_t b = (lo <= '9') ? (uint8_t)(lo - '0') : (uint8_t)((lo | 32) - 'a' + 10);
                g_srv.auth_token[i] = (uint8_t)((a << 4) | b);
            }
            g_srv.have_token = true;
            return 0;
        }
    }
    memcpy(g_srv.auth_token, raw, 32);
    g_srv.have_token = true;
    return 0;
}

static void load_admin_token_env(void) {
    const char *env = getenv("LEXAUDIO_ADMIN_TOKEN");
    if (!env || strlen(env) < 64) return;
    for (int i = 0; i < 64; i++) {
        uint8_t ch = (uint8_t)env[i];
        if (!((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f') || (ch >= 'A' && ch <= 'F'))) return;
    }
    for (int i = 0; i < 32; i++) {
        uint8_t hi = (uint8_t)env[i * 2], lo = (uint8_t)env[i * 2 + 1];
        uint8_t a = (hi <= '9') ? (uint8_t)(hi - '0') : (uint8_t)((hi | 32) - 'a' + 10);
        uint8_t b = (lo <= '9') ? (uint8_t)(lo - '0') : (uint8_t)((lo | 32) - 'a' + 10);
        g_srv.admin_token[i] = (uint8_t)((a << 4) | b);
    }
    g_srv.have_admin_token = true;
}

/* =========================================================================
 * Built-in Host Self-Test (--selftest)
 * ========================================================================= */
static int run_selftest(void) {
    printf("[lexaudiod] running --selftest...\n");
    memset(&g_srv, 0, sizeof(g_srv));
    g_srv.listen_fd       = -1;
    g_srv.timer_fd        = -1;
    g_srv.next_client_id  = 1;
    g_srv.next_stream_id  = 1;
    g_srv.next_dev_id     = 1;
    g_srv.master_out_vol  = 10000U;
    g_srv.master_in_vol   = 10000U;
    register_null_backend();
    g_srv.devs[0].volume  = 10000U;

    /* 1. Perceptual volume curve + soft-limiter checks */
    if (vol_to_gain(0) != 0.0f || fabsf(vol_to_gain(5000) - 0.125f) > 0.001f ||
        fabsf(vol_to_gain(10000) - 1.0f) > 0.0001f) {
        fprintf(stderr, "FAIL: perceptual volume curve\n");
        return 1;
    }
    if (soft_limit(2.5f) >= 1.0f || soft_limit(-2.5f) <= -1.0f || soft_limit(0.5f) != 0.5f) {
        fprintf(stderr, "FAIL: soft limiter bounds\n");
        return 1;
    }

    /* 2. Mix 2 streams (440 Hz media + 880 Hz notification), verify DND mutes notification */
    float tap[4096 * 2];
    memset(tap, 0, sizeof(tap));
    g_srv.tap_buf        = tap;
    g_srv.tap_cap_frames = 4096;
    g_srv.tap_len_frames = 0;

    struct audio_stream *s1 = &g_srv.streams[0];
    struct audio_stream *s2 = &g_srv.streams[1];
    s1->used = true; s1->stream_id = 1; s1->dev_id = g_srv.default_sink_id;
    s1->direction = LEXAUDIO_DIR_PLAYBACK; s1->role = LEXAUDIO_ROLE_MEDIA;
    s1->sample_rate = 48000; s1->channels = 2; s1->format = LEXAUDIO_FMT_F32LE;
    s1->volume = 10000; s1->flags = LEXAUDIO_RING_F_INLINE;
    s1->inline_buf = (float *)calloc(INLINE_RING_FRAMES * 2U, sizeof(float));
    s1->inline_state = LEXAUDIO_STATE_RUNNING;

    s2->used = true; s2->stream_id = 2; s2->dev_id = g_srv.default_sink_id;
    s2->direction = LEXAUDIO_DIR_PLAYBACK; s2->role = LEXAUDIO_ROLE_NOTIFICATION;
    s2->sample_rate = 48000; s2->channels = 2; s2->format = LEXAUDIO_FMT_F32LE;
    s2->volume = 10000; s2->flags = LEXAUDIO_RING_F_INLINE;
    s2->inline_buf = (float *)calloc(INLINE_RING_FRAMES * 2U, sizeof(float));
    s2->inline_state = LEXAUDIO_STATE_RUNNING;

    for (uint32_t i = 0; i < 2048; i++) {
        float v1 = 0.6f * sinf(2.0f * 3.14159265f * 440.0f * (float)i / 48000.0f);
        float v2 = 0.6f * sinf(2.0f * 3.14159265f * 880.0f * (float)i / 48000.0f);
        s1->inline_buf[i * 2U] = s1->inline_buf[i * 2U + 1U] = v1;
        s2->inline_buf[i * 2U] = s2->inline_buf[i * 2U + 1U] = v2;
    }
    s1->inline_wr = s2->inline_wr = 2048;

    g_srv.hw_active = true;
    for (int q = 0; q < 4; q++) mix_one_quantum(256); /* 1024 frames mixed (sum peaks > 1.0 -> soft limited) */
    float max_mixed = 0.0f;
    for (size_t i = 256; i < 1024; i++) {
        float a = fabsf(tap[i * 2U]);
        if (a > max_mixed) max_mixed = a;
    }
    if (max_mixed < 0.85f || max_mixed >= 1.0f) {
        fprintf(stderr, "FAIL: mixed limiter peak=%f\n", max_mixed);
        return 1;
    }

    /* Enable DND -> notification stream ramps to 0 while 440 Hz media stays <= 0.601 */
    g_srv.dnd = true;
    for (int q = 0; q < 4; q++) mix_one_quantum(256);
    float max_dnd = 0.0f;
    for (size_t i = 1536; i < 2048; i++) {
        float a = fabsf(tap[i * 2U]);
        if (a > max_dnd) max_dnd = a;
    }
    if (max_dnd < 0.50f || max_dnd > 0.62f) {
        fprintf(stderr, "FAIL: DND did not mute notification stream (peak=%f)\n", max_dnd);
        return 1;
    }

    /* 3. Tickless idle suspend check */
    s1->inline_state = LEXAUDIO_STATE_STOPPED;
    s2->inline_state = LEXAUDIO_STATE_STOPPED;
    g_srv.last_active_ns = monotonic_ns() - (IDLE_SUSPEND_MS + 100ULL) * 1000000ULL;
    mix_one_quantum(256);
    if (g_srv.hw_active) {
        fprintf(stderr, "FAIL: did not enter tickless idle suspend\n");
        return 1;
    }

    close_stream(s1);
    close_stream(s2);
    printf("PASS: lexaudiod --selftest (volume, soft-limiter, 2-stream mix, DND, tickless idle)\n");
    return 0;
}

int main(int argc, char **argv) {
    memset(&g_srv, 0, sizeof(g_srv));
    g_srv.listen_fd       = -1;
    g_srv.timer_fd        = -1;
    g_srv.next_client_id  = 1;
    g_srv.next_stream_id  = 1;
    g_srv.next_dev_id     = 1;
    g_srv.master_out_vol  = 8000U;
    g_srv.master_in_vol   = 8000U;
    g_srv.session_uid     = (uint32_t)getuid();
    g_srv.enforce_uid     = true;
    snprintf(g_srv.sock_path, sizeof(g_srv.sock_path), "/run/user/%u/lexaudio.sock", g_srv.session_uid);
    strncpy(g_srv.hw_dir, LEXAUDIO_HW_DIR, sizeof(g_srv.hw_dir) - 1);

    const char *token_path = NULL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--selftest") == 0) return run_selftest();
        else if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
            strncpy(g_srv.sock_path, argv[++i], sizeof(g_srv.sock_path) - 1);
        } else if (strcmp(argv[i], "--hw-dir") == 0 && i + 1 < argc) {
            strncpy(g_srv.hw_dir, argv[++i], sizeof(g_srv.hw_dir) - 1);
        } else if (strcmp(argv[i], "--token-file") == 0 && i + 1 < argc) {
            token_path = argv[++i];
        } else if (strcmp(argv[i], "--no-uid-check") == 0) {
            g_srv.enforce_uid = false;
        } else if (strcmp(argv[i], "--allow-sandbox-capture") == 0) {
            g_srv.allow_sandbox_capture = true;
        }
    }

    if (token_path) (void)load_token_file(token_path);
    load_admin_token_env();

    struct sigaction sa_sig;
    memset(&sa_sig, 0, sizeof(sa_sig));
    sa_sig.sa_handler = on_signal;
    sigaction(SIGTERM, &sa_sig, NULL);
    sigaction(SIGINT, &sa_sig, NULL);
    signal(SIGPIPE, SIG_IGN);

    for (int i = 0; i < MAX_CLIENTS; i++) g_srv.clients[i].fd = -1;
    for (int i = 0; i < MAX_STREAMS; i++) g_srv.streams[i].ring_memfd = g_srv.streams[i].wake_evfd = -1;

    register_null_backend();

    /* Ensure parent dir exists for socket */
    char dir_copy[128];
    strncpy(dir_copy, g_srv.sock_path, sizeof(dir_copy) - 1);
    dir_copy[sizeof(dir_copy) - 1] = '\0';
    char *slash = strrchr(dir_copy, '/');
    if (slash && slash != dir_copy) {
        *slash = '\0';
        (void)mkdir(dir_copy, 0700);
    }
    (void)unlink(g_srv.sock_path);

    g_srv.listen_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (g_srv.listen_fd < 0) {
        perror("lexaudiod: socket");
        return 1;
    }
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    copy_str(sa.sun_path, sizeof(sa.sun_path), g_srv.sock_path);
    mode_t old_um = umask(0077);
    int brc = bind(g_srv.listen_fd, (struct sockaddr *)&sa, sizeof(sa));
    (void)umask(old_um);
    if (brc != 0 || listen(g_srv.listen_fd, 16) != 0) {
        perror("lexaudiod: bind/listen");
        return 1;
    }
    (void)chmod(g_srv.sock_path, 0600);

    g_srv.timer_fd = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
    if (g_srv.timer_fd < 0) {
        perror("lexaudiod: timerfd_create");
        return 1;
    }

    scan_hw_backends();
    printf("[lexaudiod] LEXAUDIO_READY sock=%s devs=%d\n", g_srv.sock_path, g_srv.devs[1].used ? 2 : 1);
    fflush(stdout);

    while (!g_stop) {
        struct pollfd pfds[2 + MAX_CLIENTS + MAX_HW_DEVS];
        int pmap_kind[2 + MAX_CLIENTS + MAX_HW_DEVS];
        int pmap_idx[2 + MAX_CLIENTS + MAX_HW_DEVS];
        int nfds = 0;

        pfds[nfds].fd = g_srv.listen_fd; pfds[nfds].events = POLLIN;
        pmap_kind[nfds] = 0; pmap_idx[nfds] = 0; nfds++;

        pfds[nfds].fd = g_srv.timer_fd; pfds[nfds].events = POLLIN;
        pmap_kind[nfds] = 1; pmap_idx[nfds] = 0; nfds++;

        for (int i = 0; i < MAX_CLIENTS; i++) {
            if (!g_srv.clients[i].used) continue;
            pfds[nfds].fd = g_srv.clients[i].fd; pfds[nfds].events = POLLIN;
            pmap_kind[nfds] = 2; pmap_idx[nfds] = i; nfds++;
        }
        for (int i = 0; i < MAX_HW_DEVS; i++) {
            if (!g_srv.devs[i].used || g_srv.devs[i].is_null || g_srv.devs[i].ctrl_fd < 0) continue;
            pfds[nfds].fd = g_srv.devs[i].ctrl_fd; pfds[nfds].events = POLLIN | POLLHUP | POLLERR;
            pmap_kind[nfds] = 3; pmap_idx[nfds] = i; nfds++;
        }

        /* When idle (hw_active == false), sleep up to 1000 ms for hotplug scan; 4 ms when active */
        int timeout_ms = g_srv.hw_active ? 4 : 1000;
        int pr = poll(pfds, (nfds_t)nfds, timeout_ms);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }

        for (int i = 0; i < nfds && pr > 0; i++) {
            if (!pfds[i].revents) continue;
            pr--;
            if (pmap_kind[i] == 0) {
                accept_client();
            } else if (pmap_kind[i] == 1) {
                uint64_t exp = 0;
                (void)read(g_srv.timer_fd, &exp, sizeof(exp));
            } else if (pmap_kind[i] == 2) {
                if (pfds[i].revents & (POLLHUP | POLLERR)) close_client(pmap_idx[i]);
                else handle_client_msg(pmap_idx[i]);
            } else if (pmap_kind[i] == 3) {
                struct hw_backend *d = &g_srv.devs[pmap_idx[i]];
                bool dead = (pfds[i].revents & (POLLHUP | POLLERR)) != 0;
                if (!dead && (pfds[i].revents & POLLIN)) {
                    /* Accept live hotplug/ELD info updates (e.g. HDMI monitor plugged/unplugged) */
                    struct lexaudio_msg_hdr hmh;
                    struct lexaudio_hw_info hi;
                    if (recv_msg_fds(d->ctrl_fd, &hmh, &hi, sizeof(hi), NULL, 0, NULL) == 0 &&
                        hmh.op == LEXAUDIO_HW_OP_INFO) {
                        uint8_t was_plugged = d->info.plugged;
                        d->info.plugged = hi.plugged;
                        if (hi.name[0]) copy_str(d->info.name, sizeof(d->info.name), hi.name);
                        if (was_plugged != d->info.plugged) {
                            printf("[lexaudiod] hotplug dev=%u ('%s') plugged=%u\n",
                                   d->dev_id, d->info.name, d->info.plugged);
                            fflush(stdout);
                            pick_defaults();
                        }
                        broadcast_state_event();
                    } else {
                        dead = true;
                    }
                }
                if (dead) {
                    /* Hardware backend disconnected/crashed -> seamless failover & re-scan */
                    printf("[lexaudiod] hw backend disconnected dev=%u ('%s') -> failing over\n",
                           d->dev_id, d->info.name);
                    fflush(stdout);
                    close_hw_backend(d);
                }
            }
        }

        uint64_t now = monotonic_ns();
        if (g_srv.hw_active) {
            uint64_t elapsed_ns = (now > g_srv.mix_epoch_ns) ? (now - g_srv.mix_epoch_ns) : 0ULL;
            uint64_t target_frames = (elapsed_ns * (uint64_t)LEXAUDIO_CANON_RATE) / 1000000000ULL
                                     + (uint64_t)LEXAUDIO_DEFAULT_QUANTUM * 2ULL;
            /* Bound catch-up if VM stalled briefly */
            if (target_frames > g_srv.mix_epoch_frames + (uint64_t)LEXAUDIO_DEFAULT_QUANTUM * 8ULL) {
                g_srv.mix_epoch_frames = target_frames - (uint64_t)LEXAUDIO_DEFAULT_QUANTUM * 4ULL;
            }
            int budget = 4;
            while (g_srv.hw_active && g_srv.mix_epoch_frames < target_frames && budget-- > 0) {
                mix_one_quantum(LEXAUDIO_DEFAULT_QUANTUM);
                g_srv.mix_epoch_frames += LEXAUDIO_DEFAULT_QUANTUM;
            }
        }
        if ((now - g_srv.last_scan_ns) >= 500000000ULL) {
            g_srv.last_scan_ns = now;
            scan_hw_backends();
        }
    }

    for (int i = 0; i < MAX_CLIENTS; i++) close_client(i);
    for (int i = 0; i < MAX_HW_DEVS; i++) close_hw_backend(&g_srv.devs[i]);
    if (g_srv.timer_fd >= 0) close(g_srv.timer_fd);
    if (g_srv.listen_fd >= 0) close(g_srv.listen_fd);
    (void)unlink(g_srv.sock_path);
    return 0;
}
