/* userspace/libasound_lex.c -- Thin Ring-3 libasound.so.2 drop-in shim over lexaudiod.
 *
 * Allows unmodified dynamic Linux binaries linked against libasound.so.2
 * (aplay, SDL2/3, mpv, ffmpeg, PortAudio, OpenAL) to play mixed, hot-swappable
 * audio directly through /run/user/<uid>/lexaudio.sock with ZERO Ring-0 ALSA code.
 *
 * Build (shared library for partition-2 /usr/lib/libasound.so.2):
 *   gcc -shared -fPIC -O2 -Wall -Wextra -Werror -Wl,-soname,libasound.so.2 \
 *       libasound_lex.c -o libasound.so.2
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "lexaudio_proto.h"

/* Minimal ALSA ABI constants matching alsa-lib <alsa/pcm.h> */
typedef unsigned long snd_pcm_uframes_t;
typedef long          snd_pcm_sframes_t;

enum {
    SND_PCM_STREAM_PLAYBACK = 0,
    SND_PCM_STREAM_CAPTURE  = 1,
};

enum {
    SND_PCM_FORMAT_S16_LE     = 2,
    SND_PCM_FORMAT_S32_LE     = 10,
    SND_PCM_FORMAT_FLOAT_LE   = 14,
};

enum {
    SND_PCM_STATE_OPEN     = 0,
    SND_PCM_STATE_SETUP    = 1,
    SND_PCM_STATE_PREPARED = 2,
    SND_PCM_STATE_RUNNING  = 3,
    SND_PCM_STATE_DRAINING = 5,
};

struct _snd_pcm_hw_params {
    uint32_t rate;
    uint16_t channels;
    uint16_t format;
    uint32_t period_frames;
    uint32_t buffer_frames;
};

struct _snd_pcm {
    int      fd;
    uint32_t stream_id;
    uint32_t seq;
    int      stream_dir;
    int      state;
    struct _snd_pcm_hw_params hw;
    uint64_t frames_written;
};

typedef struct _snd_pcm snd_pcm_t;
typedef struct _snd_pcm_hw_params snd_pcm_hw_params_t;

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

static int pcm_rpc(snd_pcm_t *pcm, uint16_t op, const void *pay, uint32_t len,
                   struct lexaudio_msg_hdr *rh, void *rpay, uint32_t rmax) {
    struct lexaudio_msg_hdr h = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, ++pcm->seq };
    if (send_all(pcm->fd, &h, sizeof(h)) != 0) return -EIO;
    if (len > 0 && pay && send_all(pcm->fd, pay, len) != 0) return -EIO;
    if (recv_all(pcm->fd, rh, sizeof(*rh)) != 0) return -EIO;
    if (rh->magic != LEXAUDIO_MAGIC || rh->len > rmax) return -EIO;
    if (rh->len > 0 && recv_all(pcm->fd, rpay, rh->len) != 0) return -EIO;
    return 0;
}

static bool load_session_token(uint32_t uid, uint8_t out[32]) {
    char p[128];
    const char *env_tok = getenv("LEXAUDIO_TOKEN_FILE");
    if (env_tok && env_tok[0]) {
        snprintf(p, sizeof(p), "%s", env_tok);
    } else {
        snprintf(p, sizeof(p), "/run/user/%u/lexaudio.token", uid);
    }
    int fd = open(p, O_RDONLY | O_CLOEXEC);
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

const char *snd_strerror(int errnum) {
    return strerror(errnum < 0 ? -errnum : errnum);
}

int snd_pcm_open(snd_pcm_t **pcmp, const char *name, int stream, int mode) {
    (void)name; (void)mode;
    if (!pcmp) return -EINVAL;
    snd_pcm_t *pcm = (snd_pcm_t *)calloc(1, sizeof(*pcm));
    if (!pcm) return -ENOMEM;

    char sock[128];
    uint32_t uid = (uint32_t)getuid();
    const char *env = getenv("LEXAUDIO_SOCKET");
    if (env && env[0]) {
        snprintf(sock, sizeof(sock), "%s", env);
    } else {
        snprintf(sock, sizeof(sock), "/run/user/%u/lexaudio.sock", uid);
    }

    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) { free(pcm); return -errno; }
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    size_t slen = strnlen(sock, sizeof(sa.sun_path) - 1);
    memcpy(sa.sun_path, sock, slen);
    if (connect(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0) {
        int e = errno;
        close(fd);
        free(pcm);
        return -e;
    }

    pcm->fd         = fd;
    pcm->stream_dir = stream;
    pcm->state      = SND_PCM_STATE_OPEN;
    pcm->hw.rate    = 48000;
    pcm->hw.channels = 2;
    pcm->hw.format  = LEXAUDIO_FMT_S16LE;
    pcm->hw.period_frames = 256;
    pcm->hw.buffer_frames = 2048;

    struct lexaudio_hello_req hreq;
    memset(&hreq, 0, sizeof(hreq));
    snprintf(hreq.app_name, sizeof(hreq.app_name), "alsa-%d", (int)getpid());
    if (load_session_token(uid, hreq.token)) hreq.flags |= 1U;
    struct lexaudio_msg_hdr rh;
    uint8_t rbuf[256];
    if (pcm_rpc(pcm, LEXAUDIO_OP_HELLO, &hreq, sizeof(hreq), &rh, rbuf, sizeof(rbuf)) != 0 ||
        rh.op != LEXAUDIO_OP_REPLY_OK) {
        close(fd);
        free(pcm);
        return -EACCES;
    }

    *pcmp = pcm;
    return 0;
}

int snd_pcm_hw_params_malloc(snd_pcm_hw_params_t **ptr) {
    if (!ptr) return -EINVAL;
    *ptr = (snd_pcm_hw_params_t *)calloc(1, sizeof(snd_pcm_hw_params_t));
    if (!*ptr) return -ENOMEM;
    (*ptr)->rate = 48000;
    (*ptr)->channels = 2;
    (*ptr)->format = LEXAUDIO_FMT_S16LE;
    (*ptr)->period_frames = 256;
    (*ptr)->buffer_frames = 2048;
    return 0;
}

void snd_pcm_hw_params_free(snd_pcm_hw_params_t *obj) { free(obj); }

int snd_pcm_hw_params_any(snd_pcm_t *pcm, snd_pcm_hw_params_t *params) {
    if (!pcm || !params) return -EINVAL;
    *params = pcm->hw;
    return 0;
}

int snd_pcm_hw_params_set_access(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, int access) {
    (void)pcm; (void)params; (void)access;
    return 0;
}

int snd_pcm_hw_params_set_format(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, int format) {
    (void)pcm;
    if (!params) return -EINVAL;
    if (format == SND_PCM_FORMAT_FLOAT_LE) params->format = LEXAUDIO_FMT_F32LE;
    else if (format == SND_PCM_FORMAT_S32_LE) params->format = LEXAUDIO_FMT_S32LE;
    else params->format = LEXAUDIO_FMT_S16LE;
    return 0;
}

int snd_pcm_hw_params_set_channels(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, unsigned int val) {
    (void)pcm;
    if (!params || val < 1 || val > 2) return -EINVAL;
    params->channels = (uint16_t)val;
    return 0;
}

int snd_pcm_hw_params_set_rate_near(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, unsigned int *val, int *dir) {
    (void)pcm;
    if (!params || !val) return -EINVAL;
    if (*val < 8000) *val = 8000;
    if (*val > 96000) *val = 96000;
    params->rate = *val;
    if (dir) *dir = 0;
    return 0;
}

int snd_pcm_hw_params_set_rate(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, unsigned int val, int dir) {
    return snd_pcm_hw_params_set_rate_near(pcm, params, &val, &dir);
}

int snd_pcm_hw_params_set_period_size_near(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, snd_pcm_uframes_t *val, int *dir) {
    (void)pcm;
    if (params && val) params->period_frames = (uint32_t)*val;
    if (dir) *dir = 0;
    return 0;
}

int snd_pcm_hw_params_set_buffer_size_near(snd_pcm_t *pcm, snd_pcm_hw_params_t *params, snd_pcm_uframes_t *val) {
    (void)pcm;
    if (params && val) params->buffer_frames = (uint32_t)*val;
    return 0;
}

int snd_pcm_hw_params(snd_pcm_t *pcm, snd_pcm_hw_params_t *params) {
    if (!pcm || !params) return -EINVAL;
    if (pcm->stream_id != 0) {
        struct lexaudio_stream_ctl_req cr = { pcm->stream_id, LEXAUDIO_ACT_CLOSE };
        struct lexaudio_msg_hdr rh0; uint8_t b0[64];
        (void)pcm_rpc(pcm, LEXAUDIO_OP_STREAM_CTL, &cr, sizeof(cr), &rh0, b0, sizeof(b0));
        pcm->stream_id = 0;
    }
    pcm->hw = *params;

    struct lexaudio_open_stream_req req;
    memset(&req, 0, sizeof(req));
    req.direction      = (pcm->stream_dir == SND_PCM_STREAM_CAPTURE) ? LEXAUDIO_DIR_CAPTURE : LEXAUDIO_DIR_PLAYBACK;
    req.sample_rate    = pcm->hw.rate;
    req.channels       = pcm->hw.channels;
    req.format         = pcm->hw.format;
    req.quantum_frames = pcm->hw.period_frames ? pcm->hw.period_frames : 256U;
    req.role           = LEXAUDIO_ROLE_MEDIA;
    req.flags          = LEXAUDIO_RING_F_INLINE;
    snprintf(req.stream_name, sizeof(req.stream_name), "alsa-%d", (int)getpid());

    struct lexaudio_msg_hdr rh;
    struct lexaudio_stream_ready_rep rep;
    int rc = pcm_rpc(pcm, LEXAUDIO_OP_OPEN_STREAM, &req, sizeof(req), &rh, &rep, sizeof(rep));
    if (rc != 0 || rh.op != LEXAUDIO_OP_STREAM_READY) return -EIO;

    pcm->stream_id = rep.stream_id;
    pcm->state     = SND_PCM_STATE_PREPARED;
    return 0;
}

int snd_pcm_set_params(snd_pcm_t *pcm, int format, int access, unsigned int channels,
                       unsigned int rate, int soft_resample, unsigned int latency) {
    (void)access; (void)soft_resample; (void)latency;
    snd_pcm_hw_params_t p;
    snd_pcm_hw_params_any(pcm, &p);
    snd_pcm_hw_params_set_format(pcm, &p, format);
    snd_pcm_hw_params_set_channels(pcm, &p, channels);
    snd_pcm_hw_params_set_rate(pcm, &p, rate, 0);
    return snd_pcm_hw_params(pcm, &p);
}

int snd_pcm_prepare(snd_pcm_t *pcm) {
    if (!pcm) return -EINVAL;
    if (pcm->stream_id == 0) {
        int rc = snd_pcm_hw_params(pcm, &pcm->hw);
        if (rc != 0) return rc;
    }
    struct lexaudio_stream_ctl_req cr = { pcm->stream_id, LEXAUDIO_ACT_START };
    struct lexaudio_msg_hdr rh; uint8_t b[64];
    (void)pcm_rpc(pcm, LEXAUDIO_OP_STREAM_CTL, &cr, sizeof(cr), &rh, b, sizeof(b));
    pcm->state = SND_PCM_STATE_RUNNING;
    return 0;
}

snd_pcm_sframes_t snd_pcm_writei(snd_pcm_t *pcm, const void *buffer, snd_pcm_uframes_t size) {
    if (!pcm || !buffer) return -EINVAL;
    if (pcm->state != SND_PCM_STATE_RUNNING) {
        int rc = snd_pcm_prepare(pcm);
        if (rc != 0) return rc;
    }
    uint32_t fb = lexaudio_bytes_per_sample(pcm->hw.format) * pcm->hw.channels;
    if (fb == 0) return -EINVAL;

    uint8_t pkt[sizeof(struct lexaudio_pcm_hdr) + 4096U];
    struct lexaudio_pcm_hdr *ph = (struct lexaudio_pcm_hdr *)pkt;
    const uint8_t *src = (const uint8_t *)buffer;
    snd_pcm_uframes_t done = 0;

    while (done < size) {
        uint32_t max_f = 4096U / fb;
        uint32_t batch = (uint32_t)((size - done) > max_f ? max_f : (size - done));
        ph->stream_id = pcm->stream_id;
        ph->frames    = batch;
        memcpy(pkt + sizeof(*ph), src + done * fb, (size_t)batch * fb);
        struct lexaudio_msg_hdr rh;
        struct lexaudio_pcm_hdr ack;
        if (pcm_rpc(pcm, LEXAUDIO_OP_PCM_WRITE, pkt, (uint32_t)(sizeof(*ph) + batch * fb),
                    &rh, &ack, sizeof(ack)) != 0 || rh.op != LEXAUDIO_OP_REPLY_OK) {
            return done > 0 ? (snd_pcm_sframes_t)done : -EIO;
        }
        if (ack.frames == 0) {
            struct timespec ts = { 0, 5000000L };
            nanosleep(&ts, NULL);
            continue;
        }
        done += ack.frames;
        pcm->frames_written += ack.frames;
    }
    return (snd_pcm_sframes_t)done;
}

int snd_pcm_drain(snd_pcm_t *pcm) {
    if (!pcm || pcm->stream_id == 0) return 0;
    struct lexaudio_stream_ctl_req dr = { pcm->stream_id, LEXAUDIO_ACT_DRAIN };
    struct lexaudio_msg_hdr rh; uint8_t b[64];
    (void)pcm_rpc(pcm, LEXAUDIO_OP_STREAM_CTL, &dr, sizeof(dr), &rh, b, sizeof(b));
    struct timespec ts = { 0, 60000000L };
    nanosleep(&ts, NULL);
    pcm->state = SND_PCM_STATE_PREPARED;
    return 0;
}

int snd_pcm_drop(snd_pcm_t *pcm) {
    if (!pcm || pcm->stream_id == 0) return 0;
    struct lexaudio_stream_ctl_req cr = { pcm->stream_id, LEXAUDIO_ACT_PAUSE };
    struct lexaudio_msg_hdr rh; uint8_t b[64];
    (void)pcm_rpc(pcm, LEXAUDIO_OP_STREAM_CTL, &cr, sizeof(cr), &rh, b, sizeof(b));
    pcm->state = SND_PCM_STATE_PREPARED;
    return 0;
}

int snd_pcm_recover(snd_pcm_t *pcm, int err, int silent) {
    (void)silent;
    if (err == -EINTR) return 0;
    if (err == -EPIPE || err == -ESTRPIPE) return snd_pcm_prepare(pcm);
    return err;
}

int snd_pcm_delay(snd_pcm_t *pcm, snd_pcm_sframes_t *delayp) {
    (void)pcm;
    if (delayp) *delayp = 256;
    return 0;
}

snd_pcm_sframes_t snd_pcm_avail_update(snd_pcm_t *pcm) {
    (void)pcm;
    return 1024;
}

int snd_pcm_state(snd_pcm_t *pcm) {
    return pcm ? pcm->state : SND_PCM_STATE_OPEN;
}

int snd_pcm_close(snd_pcm_t *pcm) {
    if (!pcm) return 0;
    if (pcm->fd >= 0 && pcm->stream_id != 0) {
        struct lexaudio_stream_ctl_req cr = { pcm->stream_id, LEXAUDIO_ACT_CLOSE };
        struct lexaudio_msg_hdr rh; uint8_t b[64];
        (void)pcm_rpc(pcm, LEXAUDIO_OP_STREAM_CTL, &cr, sizeof(cr), &rh, b, sizeof(b));
    }
    if (pcm->fd >= 0) close(pcm->fd);
    free(pcm);
    return 0;
}
