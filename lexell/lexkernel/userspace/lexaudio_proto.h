/* userspace/lexaudio_proto.h -- Shared wire & memfd ring ABI for LexAudio.
 *
 * Used by:
 *   - lexaudiod (Ring-3 session sound server)
 *   - hda_drv (Ring-3 LexVFIO Intel/AMD/HDMI HDA backend)
 *   - xhci_drv (Ring-3 USB UAC1/UAC2 backend)
 *   - lexaudio_oss (Ring-3 /dev/dsp RESMGR compatibility daemon)
 *   - libasound_lex (Ring-3 libasound.so.2 drop-in shim)
 *   - lexaudio-ctl / LexDesk client integration
 */
#ifndef LEXAUDIO_PROTO_H
#define LEXAUDIO_PROTO_H

#include <stddef.h>
#include <stdint.h>

#define LEXAUDIO_MAGIC          0x5541584CU /* "LXAU" */
#define LEXAUDIO_VERSION        1U

#define LEXAUDIO_CANON_RATE     48000U
#define LEXAUDIO_CANON_CHANNELS 2U
#define LEXAUDIO_DEFAULT_QUANTUM 256U
#define LEXAUDIO_RING_FRAMES    4096U /* power of two (~85.3 ms @ 48 kHz) */

#define LEXAUDIO_HW_DIR         "/run/lexaudio-hw"

/* Sample formats */
enum lexaudio_format {
    LEXAUDIO_FMT_F32LE = 1,
    LEXAUDIO_FMT_S16LE = 2,
    LEXAUDIO_FMT_S32LE = 3,
};

/* Stream / device directions */
enum lexaudio_dir {
    LEXAUDIO_DIR_PLAYBACK = 1,
    LEXAUDIO_DIR_CAPTURE  = 2,
};

/* Stream roles (for DND & ducking) */
enum lexaudio_role {
    LEXAUDIO_ROLE_MEDIA        = 0,
    LEXAUDIO_ROLE_CALL         = 1,
    LEXAUDIO_ROLE_NOTIFICATION = 2,
    LEXAUDIO_ROLE_GAME         = 3,
    LEXAUDIO_ROLE_PRO          = 4,
    LEXAUDIO_ROLE_SYSTEM       = 5,
};

/* Device transport kinds */
enum lexaudio_dev_kind {
    LEXAUDIO_DEV_NULL       = 0,
    LEXAUDIO_DEV_HDA_ANALOG = 1,
    LEXAUDIO_DEV_HDA_HDMI   = 2,
    LEXAUDIO_DEV_USB_UAC    = 3,
    LEXAUDIO_DEV_LPAR       = 4,
};

/* Ring flags */
#define LEXAUDIO_RING_F_CALLBACK  (1U << 0)
#define LEXAUDIO_RING_F_MUTED     (1U << 1)
#define LEXAUDIO_RING_F_XRUN      (1U << 2)
#define LEXAUDIO_RING_F_INLINE    (1U << 3) /* inline PCM over AF_UNIX (SMP fallback / simple clients) */

/* Ring states */
enum lexaudio_ring_state {
    LEXAUDIO_STATE_STOPPED  = 0,
    LEXAUDIO_STATE_RUNNING  = 1,
    LEXAUDIO_STATE_PAUSED   = 2,
    LEXAUDIO_STATE_DRAINING = 3,
};

/* Page 0 of ring_memfd (4096 bytes); PCM samples begin at byte offset 4096. */
struct lexaudio_ring_hdr {
    /* Cache line 0: immutable stream geometry */
    uint32_t magic;            /* +0  LEXAUDIO_MAGIC */
    uint32_t version;          /* +4  LEXAUDIO_VERSION */
    uint32_t sample_rate;      /* +8  Hz (e.g. 48000) */
    uint16_t channels;         /* +12 1..8 */
    uint16_t format;           /* +14 enum lexaudio_format */
    uint32_t capacity_frames;  /* +16 power of two */
    uint32_t quantum_frames;   /* +20 frames per wakeup */
    uint32_t flags;            /* +24 LEXAUDIO_RING_F_* */
    uint32_t direction;        /* +28 enum lexaudio_dir */
    uint8_t  _pad_cl0[32];     /* +32..63 */

    /* Cache line 1: Producer owned (app for playback, server/driver for capture) */
    uint64_t write_frames;     /* +64 monotonic frame count */
    uint64_t write_ts_ns;      /* +72 CLOCK_MONOTONIC */
    uint8_t  _pad_cl1[48];     /* +80..127 */

    /* Cache line 2: Consumer owned (server/driver for playback, app for capture) */
    uint64_t read_frames;      /* +128 monotonic frame count */
    uint64_t hw_clock_ns;      /* +136 hardware clock CLOCK_MONOTONIC */
    uint32_t xrun_count;       /* +144 */
    uint32_t state;            /* +148 enum lexaudio_ring_state */
    uint8_t  _pad_cl2[40];     /* +152..191 */
};

_Static_assert(sizeof(struct lexaudio_ring_hdr) == 192, "lexaudio_ring_hdr size");

#define LEXAUDIO_RING_DATA_OFF  4096U

static inline uint32_t lexaudio_bytes_per_sample(uint16_t fmt) {
    if (fmt == LEXAUDIO_FMT_S16LE) return 2U;
    return 4U; /* F32LE and S32LE */
}

static inline size_t lexaudio_ring_total_bytes(uint32_t cap_frames, uint16_t channels, uint16_t fmt) {
    return (size_t)LEXAUDIO_RING_DATA_OFF +
           (size_t)cap_frames * (size_t)channels * (size_t)lexaudio_bytes_per_sample(fmt);
}

/* =========================================================================
 * Framed Control Protocol Header (client <-> lexaudiod AND lexaudiod <-> hw)
 * ========================================================================= */
struct lexaudio_msg_hdr {
    uint32_t magic;   /* LEXAUDIO_MAGIC */
    uint16_t version; /* LEXAUDIO_VERSION */
    uint16_t op;      /* enum lexaudio_op */
    uint32_t len;     /* payload byte length following header */
    uint32_t seq;     /* caller sequence number echoed in replies */
};

_Static_assert(sizeof(struct lexaudio_msg_hdr) == 16, "lexaudio_msg_hdr size");

enum lexaudio_op {
    /* Client -> Server */
    LEXAUDIO_OP_HELLO            = 1,
    LEXAUDIO_OP_OPEN_STREAM      = 2,
    LEXAUDIO_OP_STREAM_CTL       = 3, /* start/pause/drain/close */
    LEXAUDIO_OP_GET_STATE        = 4, /* snapshot devices, streams, master, dnd, mic_kill */
    LEXAUDIO_OP_SET_VOLUME       = 5, /* target: master/device/stream */
    LEXAUDIO_OP_SET_MUTE         = 6, /* target: master/device/stream/mic_kill */
    LEXAUDIO_OP_SET_DEFAULT_DEV  = 7, /* default sink or source */
    LEXAUDIO_OP_MOVE_STREAM      = 8, /* move stream to another sink */
    LEXAUDIO_OP_SET_DND          = 9, /* silence notification streams */
    LEXAUDIO_OP_SUBSCRIBE        = 10, /* toggle events + meter rate */
    LEXAUDIO_OP_ALLOW_CAPTURE    = 11, /* policy grant/revoke for pid */
    LEXAUDIO_OP_PCM_WRITE        = 12, /* inline PCM playback write (stream_id + samples) */
    LEXAUDIO_OP_PCM_READ         = 13, /* inline PCM capture read request (stream_id + max_frames) */

    /* Server -> Client Replies */
    LEXAUDIO_OP_REPLY_OK         = 0x8001,
    LEXAUDIO_OP_REPLY_ERR        = 0x8002,
    LEXAUDIO_OP_STREAM_READY     = 0x8003, /* + SCM_RIGHTS [ring_memfd, wake_eventfd] (unless INLINE) */
    LEXAUDIO_OP_STATE_SNAP       = 0x8004,
    LEXAUDIO_OP_PCM_DATA         = 0x8005, /* inline PCM capture reply (stream_id + frames + samples) */

    /* Server -> Subscriber Async Events */
    LEXAUDIO_OP_EVT_STATE        = 0x9001,
    LEXAUDIO_OP_EVT_METERS       = 0x9002,

    /* Hardware Backend Protocol (lexaudiod <-> hda_drv / xhci_drv) */
    LEXAUDIO_HW_OP_INFO          = 0xA001, /* backend sends hw_dev_info */
    LEXAUDIO_HW_OP_OPEN          = 0xA002, /* server opens playback/capture ring -> SCM_RIGHTS [memfd, eventfd] */
    LEXAUDIO_HW_OP_START         = 0xA003, /* start DMA */
    LEXAUDIO_HW_OP_STOP          = 0xA004, /* stop DMA (tickless idle!) */
    LEXAUDIO_HW_OP_SET_GAIN      = 0xA005, /* optional hardware gain */
    LEXAUDIO_HW_OP_PCM           = 0xA006, /* SMP-safe inline s16le/f32le quantum push */
};

/* Target kinds for SET_VOLUME / SET_MUTE */
enum lexaudio_ctl_target {
    LEXAUDIO_TGT_MASTER_OUT = 0,
    LEXAUDIO_TGT_MASTER_IN  = 1,
    LEXAUDIO_TGT_DEVICE     = 2,
    LEXAUDIO_TGT_STREAM     = 3,
    LEXAUDIO_TGT_MIC_KILL   = 4,
};

/* Stream control actions */
enum lexaudio_stream_action {
    LEXAUDIO_ACT_START = 1,
    LEXAUDIO_ACT_PAUSE = 2,
    LEXAUDIO_ACT_DRAIN = 3,
    LEXAUDIO_ACT_CLOSE = 4,
};

/* Payloads */
struct lexaudio_hello_req {
    uint8_t  token[32];
    char     app_name[32];
    uint32_t role;
    uint32_t flags; /* bit 0 = token_present, bit 1 = trusted_oss_bridge */
};

struct lexaudio_hello_rep {
    uint32_t client_id;
    uint32_t default_sink_id;
    uint32_t default_source_id;
    uint32_t master_vol; /* 0..10000 (0.00% .. 100.00%) */
    uint8_t  master_mute;
    uint8_t  mic_kill;
    uint8_t  dnd;
    uint8_t  capture_active;
};

struct lexaudio_open_stream_req {
    uint32_t direction;      /* LEXAUDIO_DIR_PLAYBACK / CAPTURE */
    uint32_t sample_rate;    /* e.g. 48000 */
    uint16_t channels;       /* 1..2 */
    uint16_t format;         /* LEXAUDIO_FMT_F32LE / S16LE */
    uint32_t quantum_frames; /* 0 -> default 256 */
    uint32_t role;           /* enum lexaudio_role */
    uint32_t flags;          /* LEXAUDIO_RING_F_CALLBACK */
    uint32_t target_dev_id;  /* 0 -> default */
    char     stream_name[32];
};

struct lexaudio_stream_ready_rep {
    uint32_t stream_id;
    uint32_t sample_rate;
    uint16_t channels;
    uint16_t format;
    uint32_t capacity_frames;
    uint32_t quantum_frames;
    uint32_t dev_id;
    uint32_t ring_bytes;
};

struct lexaudio_stream_ctl_req {
    uint32_t stream_id;
    uint32_t action; /* enum lexaudio_stream_action */
};

struct lexaudio_vol_req {
    uint32_t target_kind; /* enum lexaudio_ctl_target */
    uint32_t target_id;   /* dev_id or stream_id */
    uint32_t value;       /* 0..10000 for vol, 0/1 for mute */
};

struct lexaudio_move_req {
    uint32_t stream_id;
    uint32_t dev_id;
};

struct lexaudio_subscribe_req {
    uint8_t  want_events;
    uint8_t  want_meters;
    uint16_t pad;
};

struct lexaudio_err_rep {
    int32_t  err_no;
    char     msg[60];
};

#define LEXAUDIO_MAX_SNAP_DEVS    16
#define LEXAUDIO_MAX_SNAP_STREAMS 32

struct lexaudio_dev_desc {
    uint32_t dev_id;
    uint32_t kind;        /* enum lexaudio_dev_kind */
    uint32_t directions;  /* bit 0 = playback, bit 1 = capture */
    uint32_t sample_rate;
    uint16_t channels;
    uint16_t format;
    uint32_t volume;      /* 0..10000 */
    uint8_t  muted;
    uint8_t  plugged;
    uint8_t  running;
    uint8_t  is_default;
    char     name[48];
};

struct lexaudio_stream_desc {
    uint32_t stream_id;
    uint32_t pid;
    uint32_t uid;
    uint32_t dev_id;
    uint32_t direction;
    uint32_t role;
    uint32_t sample_rate;
    uint32_t volume;      /* 0..10000 */
    uint16_t peak_l;      /* 0..10000 */
    uint16_t peak_r;      /* 0..10000 */
    uint8_t  muted;
    uint8_t  state;
    uint8_t  qos_class;   /* 0=SYS, 1=SLA, 2=INT, 3=BG */
    uint8_t  sandboxed;   /* 0=UNSBX, 1=SBX, 2=PRIV */
    char     app_name[32];
};

struct lexaudio_state_snap {
    uint32_t master_out_vol;
    uint32_t master_in_vol;
    uint32_t default_sink_id;
    uint32_t default_source_id;
    uint8_t  master_out_mute;
    uint8_t  master_in_mute;
    uint8_t  mic_kill;
    uint8_t  dnd;
    uint8_t  capture_active;
    uint8_t  hw_active;
    uint16_t master_peak_l;
    uint16_t master_peak_r;
    uint16_t dev_count;
    uint16_t stream_count;
    uint16_t pad0;
    uint64_t mix_cycles;
    uint64_t xruns_total;
    struct lexaudio_dev_desc    devs[LEXAUDIO_MAX_SNAP_DEVS];
    struct lexaudio_stream_desc streams[LEXAUDIO_MAX_SNAP_STREAMS];
};

/* Hardware backend descriptor (sent by hda_drv / xhci_drv on connect) */
struct lexaudio_hw_info {
    uint32_t kind;        /* enum lexaudio_dev_kind */
    uint32_t directions;  /* bit 0 = playback, bit 1 = capture */
    uint32_t sample_rate; /* native rate e.g. 48000 */
    uint16_t channels;    /* e.g. 2 */
    uint16_t format;      /* LEXAUDIO_FMT_S16LE or F32LE */
    uint32_t period_frames; /* e.g. 256 */
    uint8_t  plugged;
    uint8_t  pad[3];
    char     name[48];
};

struct lexaudio_pcm_hdr {
    uint32_t stream_id;
    uint32_t frames;
};

struct lexaudio_hw_open_req {
    uint32_t direction;
    uint32_t sample_rate;
    uint16_t channels;
    uint16_t format;
    uint32_t period_frames;
};

#endif /* LEXAUDIO_PROTO_H */
