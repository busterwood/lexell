/* userspace/lexaudio_ctl.c -- CLI controller & tone/capture verifier for LexAudio.
 *
 * Commands:
 *   lexaudio-ctl [--socket PATH] [--token-file PATH] status
 *   lexaudio-ctl ... devices
 *   lexaudio-ctl ... streams
 *   lexaudio-ctl ... set-volume <0..100> [--device ID | --stream ID | --mic]
 *   lexaudio-ctl ... mute <0|1|toggle> [--device ID | --stream ID | --mic]
 *   lexaudio-ctl ... mic-mute <0|1|toggle>
 *   lexaudio-ctl ... dnd <0|1>
 *   lexaudio-ctl ... set-sink <dev_id>
 *   lexaudio-ctl ... set-source <dev_id>
 *   lexaudio-ctl ... play-tone <hz> <ms> [--role media|notif|call] [--inline|--memfd] [--amp 0.5]
 *   lexaudio-ctl ... record-rms <ms> [--inline|--memfd]
 *
 * Build (static):
 *   musl-gcc -static -O2 -Wall -Wextra -Werror lexaudio_ctl.c -o lexaudio-ctl -lm
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "lexaudio_proto.h"

static void copy_str(char *dst, size_t dst_sz, const char *src) {
    if (dst_sz == 0) return;
    size_t n = strnlen(src, dst_sz - 1);
    memmove(dst, src, n);
    dst[n] = '\0';
}

static int send_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t r = send(fd, p + done, len - done, MSG_NOSIGNAL);
        if (r < 0) { if (errno == EINTR) continue; return -1; }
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
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        if (r == 0) return -1;
        done += (size_t)r;
    }
    return 0;
}

static int send_msg(int fd, uint16_t op, uint32_t seq, const void *payload, uint32_t len) {
    struct lexaudio_msg_hdr h = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, seq };
    if (send_all(fd, &h, sizeof(h)) != 0) return -1;
    if (len > 0 && payload && send_all(fd, payload, len) != 0) return -1;
    return 0;
}

static int recv_msg_fds(int fd, struct lexaudio_msg_hdr *hdr, void *payload, uint32_t max_len,
                        int *fds, int max_fds, int *nfds) {
    if (nfds) *nfds = 0;
    struct iovec iov = { hdr, sizeof(*hdr) };
    union {
        char buf[CMSG_SPACE(sizeof(int) * 4)];
        struct cmsghdr align;
    } cu;
    memset(&cu, 0, sizeof(cu));
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov        = &iov;
    msg.msg_iovlen     = 1;
    msg.msg_control    = cu.buf;
    msg.msg_controllen = sizeof(cu.buf);

    ssize_t r;
    do { r = recvmsg(fd, &msg, 0); } while (r < 0 && errno == EINTR);
    if (r <= 0) return -1;
    if ((size_t)r < sizeof(*hdr)) {
        if (recv_all(fd, (uint8_t *)hdr + r, sizeof(*hdr) - (size_t)r) != 0) return -1;
    }
    if (fds && nfds && max_fds > 0) {
        for (struct cmsghdr *cm = CMSG_FIRSTHDR(&msg); cm; cm = CMSG_NXTHDR(&msg, cm)) {
            if (cm->cmsg_level == SOL_SOCKET && cm->cmsg_type == SCM_RIGHTS) {
                int n = (int)((cm->cmsg_len - CMSG_LEN(0)) / sizeof(int));
                int *a = (int *)CMSG_DATA(cm);
                for (int i = 0; i < n; i++) {
                    if (*nfds < max_fds) fds[(*nfds)++] = a[i];
                    else close(a[i]);
                }
            }
        }
    }
    if (hdr->magic != LEXAUDIO_MAGIC || hdr->version != LEXAUDIO_VERSION || hdr->len > max_len) return -1;
    if (hdr->len > 0 && recv_all(fd, payload, hdr->len) != 0) return -1;
    return 0;
}

static bool load_token(const char *path, uint8_t out[32]) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    uint8_t raw[128];
    ssize_t n = read(fd, raw, sizeof(raw));
    close(fd);
    if (n < 32) return false;
    if (n >= 64) {
        bool hex = true;
        for (int i = 0; i < 64; i++) {
            uint8_t c = raw[i];
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) { hex = false; break; }
        }
        if (hex) {
            for (int i = 0; i < 32; i++) {
                uint8_t hi = raw[i * 2], lo = raw[i * 2 + 1];
                uint8_t a = (hi <= '9') ? (uint8_t)(hi - '0') : (uint8_t)((hi | 32) - 'a' + 10);
                uint8_t b = (lo <= '9') ? (uint8_t)(lo - '0') : (uint8_t)((lo | 32) - 'a' + 10);
                out[i] = (uint8_t)((a << 4) | b);
            }
            return true;
        }
    }
    memcpy(out, raw, 32);
    return true;
}

static int connect_server(const char *sock_path, const char *token_path, const char *app_name) {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    copy_str(sa.sun_path, sizeof(sa.sun_path), sock_path);
    if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        close(fd);
        return -1;
    }
    struct lexaudio_hello_req req;
    memset(&req, 0, sizeof(req));
    copy_str(req.app_name, sizeof(req.app_name), app_name);
    if (token_path && load_token(token_path, req.token)) req.flags |= 1U;
    if (send_msg(fd, LEXAUDIO_OP_HELLO, 1, &req, sizeof(req)) != 0) { close(fd); return -1; }
    struct lexaudio_msg_hdr rh;
    uint8_t buf[256];
    if (recv_msg_fds(fd, &rh, buf, sizeof(buf), NULL, 0, NULL) != 0 || rh.op != LEXAUDIO_OP_REPLY_OK) {
        close(fd);
        return -1;
    }
    return fd;
}

static int fetch_state(int fd, struct lexaudio_state_snap *snap) {
    if (send_msg(fd, LEXAUDIO_OP_GET_STATE, 2, NULL, 0) != 0) return -1;
    struct lexaudio_msg_hdr rh;
    if (recv_msg_fds(fd, &rh, snap, sizeof(*snap), NULL, 0, NULL) != 0 || rh.op != LEXAUDIO_OP_STATE_SNAP) {
        return -1;
    }
    return 0;
}

static const char *kind_name(uint32_t k) {
    switch (k) {
    case LEXAUDIO_DEV_HDA_ANALOG: return "hda-analog";
    case LEXAUDIO_DEV_HDA_HDMI:   return "hda-hdmi";
    case LEXAUDIO_DEV_USB_UAC:    return "usb-uac";
    case LEXAUDIO_DEV_LPAR:       return "lpar";
    default:                      return "null";
    }
}

static int cmd_play_tone(int fd, double hz, int dur_ms, uint32_t role, bool force_inline, double amp) {
    struct lexaudio_open_stream_req req;
    memset(&req, 0, sizeof(req));
    req.direction      = LEXAUDIO_DIR_PLAYBACK;
    req.sample_rate    = LEXAUDIO_CANON_RATE;
    req.channels       = 2;
    req.format         = LEXAUDIO_FMT_F32LE;
    req.quantum_frames = LEXAUDIO_DEFAULT_QUANTUM;
    req.role           = role;
    req.flags          = force_inline ? LEXAUDIO_RING_F_INLINE : 0U;
    snprintf(req.stream_name, sizeof(req.stream_name), "tone-%.0fHz", hz);

    if (send_msg(fd, LEXAUDIO_OP_OPEN_STREAM, 10, &req, sizeof(req)) != 0) return 1;
    struct lexaudio_msg_hdr rh;
    struct lexaudio_stream_ready_rep rep;
    int fds[4] = {-1, -1, -1, -1};
    int nfds = 0;
    if (recv_msg_fds(fd, &rh, &rep, sizeof(rep), fds, 4, &nfds) != 0 || rh.op != LEXAUDIO_OP_STREAM_READY) {
        for (int i = 0; i < nfds; i++) close(fds[i]);
        fprintf(stderr, "lexaudio-ctl: open_stream failed\n");
        return 1;
    }
    for (int i = 2; i < nfds; i++) close(fds[i]);

    void *map = NULL;
    bool use_inline = force_inline;
    if (!use_inline) {
        if (nfds >= 2 && rep.ring_bytes >= LEXAUDIO_RING_DATA_OFF + 4096U) {
            map = mmap(NULL, rep.ring_bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fds[0], 0);
        } else {
            map = MAP_FAILED;
        }
        if (map == MAP_FAILED) {
            /* Graceful SMP fallback if remote-core memfd mmap is unavailable */
            map = NULL;
            for (int i = 0; i < nfds && i < 2; i++) close(fds[i]);
            struct lexaudio_stream_ctl_req cr = { rep.stream_id, LEXAUDIO_ACT_CLOSE };
            (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 11, &cr, sizeof(cr));
            uint8_t tmp[128];
            (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);
            return cmd_play_tone(fd, hz, dur_ms, role, true, amp);
        }
    } else {
        for (int i = 0; i < nfds && i < 2; i++) close(fds[i]);
    }

    uint64_t total_frames = ((uint64_t)LEXAUDIO_CANON_RATE * (uint64_t)dur_ms) / 1000ULL;
    if (total_frames == 0) total_frames = 4800;

    if (!use_inline && map) {
        struct lexaudio_ring_hdr *h = (struct lexaudio_ring_hdr *)map;
        float *samples = (float *)((uint8_t *)map + LEXAUDIO_RING_DATA_OFF);
        uint32_t mask = h->capacity_frames - 1U;
        uint64_t produced = 0;
        bool started = false;
        while (produced < total_frames) {
            uint64_t rd = __atomic_load_n(&h->read_frames, __ATOMIC_ACQUIRE);
            uint64_t wr = h->write_frames;
            uint64_t free_f = (wr - rd < h->capacity_frames) ? (h->capacity_frames - (wr - rd)) : 0;
            if (free_f == 0) {
                struct pollfd pfd = { fds[1], POLLIN, 0 };
                (void)poll(&pfd, 1, 20);
                uint64_t v = 0;
                (void)read(fds[1], &v, sizeof(v));
                continue;
            }
            uint64_t batch = total_frames - produced;
            if (batch > free_f) batch = free_f;
            if (batch > 512) batch = 512;
            for (uint64_t i = 0; i < batch; i++) {
                float s = (float)(amp * sin(2.0 * 3.141592653589793 * hz * (double)(produced + i) / (double)LEXAUDIO_CANON_RATE));
                uint32_t slot = (uint32_t)((wr + i) & mask);
                samples[slot * 2U + 0U] = s;
                samples[slot * 2U + 1U] = s;
            }
            __atomic_store_n(&h->write_frames, wr + batch, __ATOMIC_RELEASE);
            produced += batch;
            if (!started) {
                started = true;
                struct lexaudio_stream_ctl_req cr = { rep.stream_id, LEXAUDIO_ACT_START };
                (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 12, &cr, sizeof(cr));
                uint8_t tmp[128];
                (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);
            }
        }
        struct lexaudio_stream_ctl_req dr = { rep.stream_id, LEXAUDIO_ACT_DRAIN };
        (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 13, &dr, sizeof(dr));
        uint8_t tmp[128];
        (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);
        for (int wait = 0; wait < 200; wait++) {
            if (__atomic_load_n(&h->state, __ATOMIC_ACQUIRE) == LEXAUDIO_STATE_STOPPED) break;
            struct pollfd pfd = { fds[1], POLLIN, 0 };
            (void)poll(&pfd, 1, 10);
            uint64_t v = 0;
            (void)read(fds[1], &v, sizeof(v));
        }
        munmap(map, rep.ring_bytes);
        close(fds[0]);
        close(fds[1]);
    } else {
        struct lexaudio_stream_ctl_req sr = { rep.stream_id, LEXAUDIO_ACT_START };
        (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 12, &sr, sizeof(sr));
        uint8_t tmp[128];
        (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);

        uint8_t pkt[sizeof(struct lexaudio_pcm_hdr) + 512U * 8U];
        struct lexaudio_pcm_hdr *ph = (struct lexaudio_pcm_hdr *)pkt;
        float *samples = (float *)(pkt + sizeof(*ph));
        uint64_t produced = 0;
        while (produced < total_frames) {
            uint32_t batch = (total_frames - produced > 512) ? 512U : (uint32_t)(total_frames - produced);
            ph->stream_id = rep.stream_id;
            ph->frames    = batch;
            for (uint32_t i = 0; i < batch; i++) {
                float s = (float)(amp * sin(2.0 * 3.141592653589793 * hz * (double)(produced + i) / (double)LEXAUDIO_CANON_RATE));
                samples[i * 2U + 0U] = s;
                samples[i * 2U + 1U] = s;
            }
            if (send_msg(fd, LEXAUDIO_OP_PCM_WRITE, 14, pkt, (uint32_t)(sizeof(*ph) + batch * 8U)) != 0) break;
            struct lexaudio_pcm_hdr ack;
            if (recv_msg_fds(fd, &rh, &ack, sizeof(ack), NULL, 0, NULL) != 0 || rh.op != LEXAUDIO_OP_REPLY_OK) break;
            if (ack.frames == 0) {
                struct timespec ts = { 0, 5000000L };
                nanosleep(&ts, NULL);
            } else {
                produced += ack.frames;
            }
        }
        struct lexaudio_stream_ctl_req dr = { rep.stream_id, LEXAUDIO_ACT_DRAIN };
        (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 15, &dr, sizeof(dr));
        (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);
        struct timespec ts = { 0, 80000000L };
        nanosleep(&ts, NULL);
    }

    struct lexaudio_stream_ctl_req cr = { rep.stream_id, LEXAUDIO_ACT_CLOSE };
    (void)send_msg(fd, LEXAUDIO_OP_STREAM_CTL, 16, &cr, sizeof(cr));
    uint8_t tmp[128];
    (void)recv_msg_fds(fd, &rh, tmp, sizeof(tmp), NULL, 0, NULL);
    printf("PLAYED hz=%.1f ms=%d mode=%s frames=%llu\n", hz, dur_ms, use_inline ? "inline" : "memfd",
           (unsigned long long)total_frames);
    return 0;
}

int main(int argc, char **argv) {
    char sock_path[128];
    char tok_path[128];
    uint32_t uid = (uint32_t)getuid();
    snprintf(sock_path, sizeof(sock_path), "/run/user/%u/lexaudio.sock", uid);
    snprintf(tok_path, sizeof(tok_path), "/run/user/%u/lexaudio.token", uid);
    const char *env_sock = getenv("LEXAUDIO_SOCKET");
    if (env_sock && env_sock[0]) copy_str(sock_path, sizeof(sock_path), env_sock);

    int argi = 1;
    const char *out_path = NULL;
    while (argi < argc && strncmp(argv[argi], "--", 2) == 0) {
        if (strcmp(argv[argi], "--socket") == 0 && argi + 1 < argc) {
            copy_str(sock_path, sizeof(sock_path), argv[argi + 1]);
            argi += 2;
        } else if (strcmp(argv[argi], "--token-file") == 0 && argi + 1 < argc) {
            copy_str(tok_path, sizeof(tok_path), argv[argi + 1]);
            argi += 2;
        } else if (strcmp(argv[argi], "--out") == 0 && argi + 1 < argc) {
            out_path = argv[argi + 1];
            argi += 2;
        } else {
            break;
        }
    }
    if (out_path && !freopen(out_path, "w", stdout)) {
        perror("lexaudio-ctl: --out");
        return 1;
    }
    if (argi >= argc) {
        fprintf(stderr, "usage: lexaudio-ctl [--socket PATH] <status|devices|streams|set-volume|mute|mic-mute|dnd|set-sink|set-source|play-tone>\n");
        return 2;
    }

    const char *cmd = argv[argi++];
    int fd = connect_server(sock_path, tok_path, "lexaudio-ctl");
    if (fd < 0) {
        fprintf(stderr, "lexaudio-ctl: cannot connect to %s\n", sock_path);
        return 1;
    }

    if (strcmp(cmd, "status") == 0) {
        struct lexaudio_state_snap s;
        if (fetch_state(fd, &s) != 0) { close(fd); return 1; }
        printf("master_vol=%u%% mute=%u mic_vol=%u%% mic_kill=%u dnd=%u capture_active=%u hw_active=%u default_sink=%u default_source=%u devs=%u streams=%u mix_cycles=%llu xruns=%llu\n",
               s.master_out_vol / 100U, s.master_out_mute, s.master_in_vol / 100U, s.mic_kill,
               s.dnd, s.capture_active, s.hw_active, s.default_sink_id, s.default_source_id,
               s.dev_count, s.stream_count, (unsigned long long)s.mix_cycles, (unsigned long long)s.xruns_total);
    } else if (strcmp(cmd, "devices") == 0) {
        struct lexaudio_state_snap s;
        if (fetch_state(fd, &s) != 0) { close(fd); return 1; }
        uint16_t dc = s.dev_count <= LEXAUDIO_MAX_SNAP_DEVS ? s.dev_count : LEXAUDIO_MAX_SNAP_DEVS;
        for (uint16_t i = 0; i < dc; i++) {
            const struct lexaudio_dev_desc *d = &s.devs[i];
            printf("dev=%u kind=%s dir=%u rate=%u ch=%u vol=%u%% mute=%u run=%u def=%u name=\"%s\"\n",
                   d->dev_id, kind_name(d->kind), d->directions, d->sample_rate, d->channels,
                   d->volume / 100U, d->muted, d->running, d->is_default, d->name);
        }
    } else if (strcmp(cmd, "streams") == 0) {
        struct lexaudio_state_snap s;
        if (fetch_state(fd, &s) != 0) { close(fd); return 1; }
        uint16_t sc = s.stream_count <= LEXAUDIO_MAX_SNAP_STREAMS ? s.stream_count : LEXAUDIO_MAX_SNAP_STREAMS;
        for (uint16_t i = 0; i < sc; i++) {
            const struct lexaudio_stream_desc *st = &s.streams[i];
            printf("stream=%u pid=%u dev=%u dir=%u role=%u vol=%u%% mute=%u state=%u qos=%u sbx=%u app=\"%s\"\n",
                   st->stream_id, st->pid, st->dev_id, st->direction, st->role,
                   st->volume / 100U, st->muted, st->state, st->qos_class, st->sandboxed, st->app_name);
        }
    } else if (strcmp(cmd, "set-volume") == 0 && argi < argc) {
        int pct = atoi(argv[argi++]);
        if (pct < 0) pct = 0;
        if (pct > 100) pct = 100;
        struct lexaudio_vol_req req = { LEXAUDIO_TGT_MASTER_OUT, 0, (uint32_t)pct * 100U };
        while (argi < argc) {
            if (strcmp(argv[argi], "--mic") == 0) { req.target_kind = LEXAUDIO_TGT_MASTER_IN; argi++; }
            else if (strcmp(argv[argi], "--device") == 0 && argi + 1 < argc) { req.target_kind = LEXAUDIO_TGT_DEVICE; req.target_id = (uint32_t)atoi(argv[argi + 1]); argi += 2; }
            else if (strcmp(argv[argi], "--stream") == 0 && argi + 1 < argc) { req.target_kind = LEXAUDIO_TGT_STREAM; req.target_id = (uint32_t)atoi(argv[argi + 1]); argi += 2; }
            else argi++;
        }
        (void)send_msg(fd, LEXAUDIO_OP_SET_VOLUME, 3, &req, sizeof(req));
        struct lexaudio_msg_hdr rh; uint8_t b[128];
        (void)recv_msg_fds(fd, &rh, b, sizeof(b), NULL, 0, NULL);
        printf("OK volume=%d%%\n", pct);
    } else if ((strcmp(cmd, "mute") == 0 || strcmp(cmd, "mic-mute") == 0) && argi < argc) {
        const char *val = argv[argi++];
        struct lexaudio_state_snap s;
        (void)fetch_state(fd, &s);
        bool is_mic = (strcmp(cmd, "mic-mute") == 0);
        uint32_t cur = is_mic ? s.mic_kill : s.master_out_mute;
        uint32_t nv = (strcmp(val, "toggle") == 0) ? (cur ? 0U : 1U) : (atoi(val) ? 1U : 0U);
        struct lexaudio_vol_req req = { is_mic ? LEXAUDIO_TGT_MIC_KILL : LEXAUDIO_TGT_MASTER_OUT, 0, nv };
        (void)send_msg(fd, LEXAUDIO_OP_SET_MUTE, 4, &req, sizeof(req));
        struct lexaudio_msg_hdr rh; uint8_t b[128];
        (void)recv_msg_fds(fd, &rh, b, sizeof(b), NULL, 0, NULL);
        printf("OK %s=%u\n", is_mic ? "mic_kill" : "mute", nv);
    } else if (strcmp(cmd, "dnd") == 0 && argi < argc) {
        uint32_t v = atoi(argv[argi++]) ? 1U : 0U;
        (void)send_msg(fd, LEXAUDIO_OP_SET_DND, 5, &v, sizeof(v));
        struct lexaudio_msg_hdr rh; uint8_t b[128];
        (void)recv_msg_fds(fd, &rh, b, sizeof(b), NULL, 0, NULL);
        printf("OK dnd=%u\n", v);
    } else if ((strcmp(cmd, "set-sink") == 0 || strcmp(cmd, "set-source") == 0) && argi < argc) {
        uint32_t id = (uint32_t)atoi(argv[argi++]);
        struct lexaudio_vol_req req = {
            (strcmp(cmd, "set-source") == 0) ? LEXAUDIO_TGT_MASTER_IN : LEXAUDIO_TGT_MASTER_OUT,
            id, 0
        };
        (void)send_msg(fd, LEXAUDIO_OP_SET_DEFAULT_DEV, 6, &req, sizeof(req));
        struct lexaudio_msg_hdr rh; uint8_t b[128];
        (void)recv_msg_fds(fd, &rh, b, sizeof(b), NULL, 0, NULL);
        printf("OK %s=%u\n", cmd, id);
    } else if (strcmp(cmd, "play-tone") == 0 && argi + 1 < argc) {
        double hz = atof(argv[argi++]);
        int ms    = atoi(argv[argi++]);
        uint32_t role = LEXAUDIO_ROLE_MEDIA;
        bool force_inline = false;
        double amp = 0.5;
        while (argi < argc) {
            if (strcmp(argv[argi], "--inline") == 0) { force_inline = true; argi++; }
            else if (strcmp(argv[argi], "--memfd") == 0) { force_inline = false; argi++; }
            else if (strcmp(argv[argi], "--role") == 0 && argi + 1 < argc) {
                const char *r = argv[argi + 1];
                if (strcmp(r, "notif") == 0 || strcmp(r, "notification") == 0) role = LEXAUDIO_ROLE_NOTIFICATION;
                else if (strcmp(r, "call") == 0) role = LEXAUDIO_ROLE_CALL;
                argi += 2;
            } else if (strcmp(argv[argi], "--amp") == 0 && argi + 1 < argc) {
                amp = atof(argv[argi + 1]); argi += 2;
            } else argi++;
        }
        int rc = cmd_play_tone(fd, hz, ms, role, force_inline, amp);
        close(fd);
        return rc;
    } else {
        fprintf(stderr, "lexaudio-ctl: unknown or incomplete command '%s'\n", cmd);
        close(fd);
        return 2;
    }

    close(fd);
    return 0;
}
