/* userspace/hda_drv.c -- Ring-3 IOMMU-fenced Intel HDA 1.0a PCIe Audio Driver.
 *
 * Supports PCI class 040300 controllers over LexVFIO (VT-d / AMD-Vi) + PCI MSI:
 *   - QEMU ich9-intel-hda / intel-hda + hda-duplex (live KVM CI gate)
 *   - Intel PCH HDA (analog Realtek/Conexant codecs + Intel Display Audio HDMI/DP)
 *   - AMD FCH Azalia HDA (motherboard analog speakers/headphones/mic)
 *   - AMD Radeon HDMI/DP Audio (PCI function .1, Digital Converter + ELD / UEFI-GOP fallback)
 *
 * Exposes each discovered audio controller to lexaudiod over the uniform
 * Backend Ring Protocol (/run/lexaudio-hw/hda-<bdf>.sock) using memfd + eventfd.
 * When idle (LEXAUDIO_HW_OP_STOP), halts HDA stream DMA -> 0 IRQs/sec.
 *
 * Build (static):
 *   musl-gcc -static -O2 -Wall -Wextra -Werror hda_drv.c -o hda_drv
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
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "lexaudio_proto.h"

#ifndef SYS_memfd_create
#define SYS_memfd_create 319
#endif
#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif

/* LexKernel VFIO + LexRing syscalls */
#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_PARK             1451L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L

#define LXL_CQE_F_IRQ               (1U << 0)
#define CQ_RING_MASK                255U
#define HDA_IRQ_COOKIE              0x48444131ULL

struct vfio_device_info {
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

struct lex_ring_ctrl {
    volatile uint32_t sq_tail;
    volatile uint32_t need_wakeup;
    volatile uint32_t default_pipe_handle;
    uint8_t           pad0[52];
    volatile uint32_t sq_head;
    volatile uint32_t cq_tail;
    uint8_t           pad1[56];
    volatile uint32_t cq_head;
    uint8_t           pad2[60];
};
_Static_assert(sizeof(struct lex_ring_ctrl) == 192, "lex_ring_ctrl size");

static inline void clflush_addr(const void *p) {
    __asm__ volatile("clflush (%0)" :: "r"(p) : "memory");
}

static void clflush_range(const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    for (size_t off = 0; off < len; off += 64U) {
        clflush_addr(p + off);
    }
    __sync_synchronize();
}

struct hda_ucred {
    int32_t  pid;
    uint32_t uid;
    uint32_t gid;
};

/* Reject sandboxed processes from directly touching raw HDA hardware sockets (C2) */
static bool peer_is_authorized_daemon(int fd) {
    struct hda_ucred cred;
    memset(&cred, 0, sizeof(cred));
    socklen_t clen = sizeof(cred);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &clen) != 0 || clen < sizeof(cred)) {
        return false;
    }
    if (cred.uid == 0U) return true;
    if (cred.pid <= 0) return false;
    char path[64];
    snprintf(path, sizeof(path), "/proc/%d/status", (int)cred.pid);
    int sfd = open(path, O_RDONLY | O_CLOEXEC);
    if (sfd < 0) return false;
    char buf[1024];
    ssize_t n = read(sfd, buf, sizeof(buf) - 1);
    close(sfd);
    if (n <= 0) return false;
    buf[n] = '\0';
    const char *sb = strstr(buf, "Sandbox:\t");
    if (sb && strtoul(sb + 9, NULL, 0) != 0UL) return false;
    if (strstr(buf, "Seccomp:\t2")) return false;
    return true;
}

struct lex_cqe {
    uint64_t coro_ptr;
    int32_t  result;
    uint32_t flags;
};

/* Intel HDA 1.0a Controller MMIO Register Offsets */
#define HDA_REG_GCAP        0x00U
#define HDA_REG_VMIN        0x02U
#define HDA_REG_VMAJ        0x03U
#define HDA_REG_GCTL        0x08U
#define HDA_REG_WAKEEN      0x0CU
#define HDA_REG_STATESTS    0x0EU
#define HDA_REG_GSTS        0x10U
#define HDA_REG_INTCTL      0x20U
#define HDA_REG_INTSTS      0x24U
#define HDA_REG_WALCLK      0x30U
#define HDA_REG_CORBLBASE   0x40U
#define HDA_REG_CORBUBASE   0x44U
#define HDA_REG_CORBWP      0x48U
#define HDA_REG_CORBRP      0x4AU
#define HDA_REG_CORBCTL     0x4CU
#define HDA_REG_CORBSTS     0x4DU
#define HDA_REG_CORBSIZE    0x4EU
#define HDA_REG_RIRBLBASE   0x50U
#define HDA_REG_RIRBUBASE   0x54U
#define HDA_REG_RIRBWP      0x58U
#define HDA_REG_RINTCNT     0x5AU
#define HDA_REG_RIRBCTL     0x5CU
#define HDA_REG_RIRBSTS     0x5DU
#define HDA_REG_RIRBSIZE    0x5EU
#define HDA_REG_ICW         0x60U
#define HDA_REG_IRR         0x64U
#define HDA_REG_ICS         0x68U
#define HDA_REG_DPLBASE     0x70U
#define HDA_REG_DPUBASE     0x74U

/* Stream Descriptor Registers (base = 0x80 + idx * 0x20) */
#define SD_CTL              0x00U /* 24-bit */
#define SD_STS              0x03U /* 8-bit W1C */
#define SD_LPIB             0x04U /* 32-bit link position in buffer */
#define SD_CBL              0x08U /* 32-bit cyclic buffer length */
#define SD_LVI              0x0CU /* 16-bit last valid index */
#define SD_FMT              0x12U /* 16-bit stream format */
#define SD_BDLPL            0x18U /* 32-bit BDL phys low */
#define SD_BDLPU            0x1CU /* 32-bit BDL phys high */

#define SD_CTL_SRST         (1U << 0)
#define SD_CTL_RUN          (1U << 1)
#define SD_CTL_IOCE         (1U << 2)
#define SD_CTL_FEIE         (1U << 3)
#define SD_CTL_DEIE         (1U << 4)
#define SD_STS_BCIS         (1U << 2)
#define SD_STS_FIFOE        (1U << 3)
#define SD_STS_DESE         (1U << 4)

/* HDA Format Word: 48 kHz (0), mult x1 (0), div /1 (0), 16-bit (1 << 4), 2ch (1) = 0x0011 */
#define HDA_FMT_48K_S16_2CH 0x0011U

/* DMA Arena Layout inside VFIO 512 KiB DMA arena:
 *   0x0000: CORB (1024 B = 256 x 4 B)
 *   0x0400: RIRB (2048 B = 256 x 8 B)
 *   0x1000..0x15FF: Output BDLs for up to 6 endpoints (each 256 B, 8 x 16 B)
 *   0x1800: Input  BDL (128 B = 8 x 16 B)
 *   0x2000..0xDFFF: Output PCM rings for up to 6 endpoints (each 8192 B = 8 x 256f x 4 B)
 *   0x10000: Input PCM ring (8192 B)
 */
#define MAX_HDA_ENDPOINTS   6U
#define MAX_HDA_CONTROLLERS 8

#define DMA_OFF_CORB        0x0000U
#define DMA_OFF_RIRB        0x0400U
#define DMA_OFF_OUT_BDL_BASE 0x1000U
#define DMA_OUT_BDL_STRIDE   0x0100U
#define DMA_OFF_IN_BDL      0x1800U
#define DMA_OFF_OUT_PCM_BASE 0x2000U
#define DMA_OUT_PCM_STRIDE   0x2000U
#define DMA_OFF_IN_PCM      0x10000U

#define HDA_BDL_PERIODS     8U
#define HDA_PERIOD_FRAMES   256U
#define HDA_FRAME_BYTES     4U /* s16le stereo */
#define HDA_PERIOD_BYTES    (HDA_PERIOD_FRAMES * HDA_FRAME_BYTES) /* 1024 B */
#define HDA_RING_BYTES      (HDA_BDL_PERIODS * HDA_PERIOD_BYTES)  /* 8192 B */

struct hda_bdl_entry {
    uint64_t addr;
    uint32_t len;
    uint32_t ioc;
};

static volatile sig_atomic_t g_stop = 0;

static void on_sig(int s) {
    (void)s;
    g_stop = 1;
}

static void copy_str(char *dst, size_t dst_sz, const char *src) {
    if (dst_sz == 0) return;
    size_t i = 0;
    while (i + 1 < dst_sz && src[i] != '\0') {
        dst[i] = src[i];
        i++;
    }
    dst[i] = '\0';
}

static uint64_t monotonic_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) return 0;
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void sleep_ms(int ms) {
    struct timespec ts = { ms / 1000, (long)(ms % 1000) * 1000000L };
    nanosleep(&ts, NULL);
}

/* Volatile MMIO accessors */
static inline uint8_t mmio_r8(volatile uint8_t *base, uint32_t off) {
    return *(volatile uint8_t *)(base + off);
}
static inline uint16_t mmio_r16(volatile uint8_t *base, uint32_t off) {
    return *(volatile uint16_t *)(base + off);
}
static inline uint32_t mmio_r32(volatile uint8_t *base, uint32_t off) {
    return *(volatile uint32_t *)(base + off);
}
static inline void mmio_w8(volatile uint8_t *base, uint32_t off, uint8_t v) {
    *(volatile uint8_t *)(base + off) = v;
}
static inline void mmio_w16(volatile uint8_t *base, uint32_t off, uint16_t v) {
    *(volatile uint16_t *)(base + off) = v;
}
static inline void mmio_w32(volatile uint8_t *base, uint32_t off, uint32_t v) {
    *(volatile uint32_t *)(base + off) = v;
}

/* =========================================================================
 * Socket helpers
 * ========================================================================= */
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

static int send_msg_fds(int fd, uint16_t op, uint32_t seq, const void *payload, uint32_t len,
                        const int *fds, int nfds) {
    struct lexaudio_msg_hdr h = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, seq };
    if (nfds <= 0) {
        if (send_all(fd, &h, sizeof(h)) != 0) return -1;
        if (len > 0 && payload && send_all(fd, payload, len) != 0) return -1;
        return 0;
    }
    struct iovec iov[2] = { { &h, sizeof(h) }, { (void *)payload, len } };
    union { char buf[CMSG_SPACE(sizeof(int) * 4)]; struct cmsghdr align; } cu;
    memset(&cu, 0, sizeof(cu));
    struct msghdr msg;
    memset(&msg, 0, sizeof(msg));
    msg.msg_iov        = iov;
    msg.msg_iovlen     = (len > 0 && payload) ? 2 : 1;
    msg.msg_control    = cu.buf;
    msg.msg_controllen = CMSG_SPACE((size_t)nfds * sizeof(int));
    struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
    cm->cmsg_level = SOL_SOCKET;
    cm->cmsg_type  = SCM_RIGHTS;
    cm->cmsg_len   = CMSG_LEN((size_t)nfds * sizeof(int));
    memcpy(CMSG_DATA(cm), fds, (size_t)nfds * sizeof(int));
    ssize_t r;
    do { r = sendmsg(fd, &msg, MSG_NOSIGNAL); } while (r < 0 && errno == EINTR);
    return (r == (ssize_t)(sizeof(h) + len)) ? 0 : -1;
}

/* =========================================================================
 * HDA Controller & Per-Endpoint State (supports multiple HDMI/DP monitors!)
 * ========================================================================= */
struct hda_endpoint {
    bool      used;
    uint8_t   cad;
    uint16_t  pin_nid;
    uint16_t  dac_nid;
    uint8_t   hdmi_port_num; /* 1-based HDMI/DP port index for naming */
    uint32_t  sd_idx;        /* 0..oss-1 hardware output DMA engine index */
    uint32_t  out_sd_base;   /* 0x80 + (iss + sd_idx) * 0x20 */
    uint8_t   out_tag;       /* HDA stream tag (1..15) */
    uint32_t  bdl_off;
    uint32_t  pcm_off;
    bool      has_output;
    bool      has_input;
    bool      is_hdmi;
    bool      plugged;
    char      dev_name[48];

    /* Playback running state */
    bool      pb_running;
    bool      cap_running;
    uint32_t  pb_hw_period;
    uint32_t  cap_hw_period;

    /* Backend Ring Protocol socket & shared rings */
    int       lfd;
    int       cfd;
    char      sock_path[128];
    char      reg_path[144];
    int       pb_memfd;
    int       pb_evfd;
    void     *pb_map;
    size_t    pb_map_len;

    uint8_t   inline_pcm[16384];
    uint32_t  inline_rd;
    uint32_t  inline_wr;
    bool      use_inline_pcm;

    int       cap_memfd;
    int       cap_evfd;
    void     *cap_map;
    size_t    cap_map_len;
};

struct hda_ctx {
    struct vfio_device_info vfio;
    volatile uint8_t *mmio;
    uint8_t          *dma_va;
    uint64_t          dma_iova;

    /* LexRing for MSI IRQ notifications */
    void                 *ring_mem;
    struct lex_ring_ctrl *ring_ctrl;
    struct lex_cqe       *cq;
    bool                  irq_bound;

    /* CORB / RIRB */
    volatile uint32_t *corb;
    volatile uint64_t *rirb;
    uint16_t  corb_entries;
    uint16_t  rirb_entries;
    uint16_t  corb_wp;
    uint16_t  rirb_rp;
    bool      use_corb;

    /* Stream geometry */
    uint32_t  iss; /* input stream count */
    uint32_t  oss; /* output stream count */
    uint32_t  in_sd_base;
    uint64_t  irq_count;

    struct hda_endpoint eps[MAX_HDA_ENDPOINTS];
    uint32_t            num_eps;
};

static int hda_send_verb(struct hda_ctx *h, uint8_t cad, uint16_t nid, uint32_t verb_payload, uint32_t *out_resp) {
    uint32_t cmd = ((uint32_t)(cad & 0x0FU) << 28) |
                   ((uint32_t)(nid & 0xFFU) << 20) |
                   (verb_payload & 0x000FFFFFU);

    if (h->use_corb) {
        uint16_t next_wp = (uint16_t)((h->corb_wp + 1U) % h->corb_entries);
        h->corb[next_wp] = cmd;
        clflush_addr((const void *)&h->corb[next_wp]);
        __sync_synchronize();
        h->corb_wp = next_wp;
        mmio_w16(h->mmio, HDA_REG_CORBWP, next_wp);

        for (int tries = 0; tries < 500; tries++) {
            uint16_t rirb_wp = mmio_r16(h->mmio, HDA_REG_RIRBWP) & 0xFFU;
            if (rirb_wp != h->rirb_rp) {
                while (h->rirb_rp != rirb_wp) {
                    h->rirb_rp = (uint16_t)((h->rirb_rp + 1U) % h->rirb_entries);
                    clflush_addr((const void *)&h->rirb[h->rirb_rp]);
                    __sync_synchronize();
                    uint64_t ent = h->rirb[h->rirb_rp];
                    uint32_t ex  = (uint32_t)(ent >> 32);
                    if ((ex & 0x10U) == 0U && (ex & 0x0FU) == (uint32_t)(cad & 0x0FU)) { /* solicited response for cad */
                        if (out_resp) *out_resp = (uint32_t)(ent & 0xFFFFFFFFU);
                        return 0;
                    }
                }
            }
            struct timespec ts = { 0, 50000L };
            nanosleep(&ts, NULL);
        }
        printf("[hda_drv] verb timeout cmd=0x%08x corb_wp=%u corb_rp=0x%04x rirb_wp=0x%04x rirb_rp=%u sts=0x%02x\n",
               cmd, h->corb_wp, mmio_r16(h->mmio, HDA_REG_CORBRP),
               mmio_r16(h->mmio, HDA_REG_RIRBWP), h->rirb_rp, mmio_r8(h->mmio, HDA_REG_RIRBSTS));
        fflush(stdout);
        return -1;
    }

    /* Immediate Command fallback */
    for (int i = 0; i < 1000 && (mmio_r16(h->mmio, HDA_REG_ICS) & 1U); i++) sleep_ms(1);
    mmio_w16(h->mmio, HDA_REG_ICS, 0x02U); /* clear IRV */
    mmio_w32(h->mmio, HDA_REG_ICW, cmd);
    mmio_w16(h->mmio, HDA_REG_ICS, 0x01U); /* ICB */
    for (int i = 0; i < 1000; i++) {
        uint16_t ics = mmio_r16(h->mmio, HDA_REG_ICS);
        if ((ics & 0x02U) && !(ics & 0x01U)) {
            if (out_resp) *out_resp = mmio_r32(h->mmio, HDA_REG_IRR);
            mmio_w16(h->mmio, HDA_REG_ICS, 0x02U);
            return 0;
        }
        struct timespec ts = { 0, 50000L };
        nanosleep(&ts, NULL);
    }
    return -1;
}

static uint32_t hda_get_param(struct hda_ctx *h, uint8_t cad, uint16_t nid, uint8_t param) {
    uint32_t r = 0;
    if (hda_send_verb(h, cad, nid, 0xF0000U | (uint32_t)param, &r) != 0) return 0;
    return r;
}

static int hda_init_corb_rirb(struct hda_ctx *h) {
    /* Stop CORB & RIRB */
    mmio_w8(h->mmio, HDA_REG_CORBCTL, 0);
    mmio_w8(h->mmio, HDA_REG_RIRBCTL, 0);
    for (int i = 0; i < 100; i++) {
        if (!(mmio_r8(h->mmio, HDA_REG_CORBCTL) & 0x02U) &&
            !(mmio_r8(h->mmio, HDA_REG_RIRBCTL) & 0x02U)) break;
        sleep_ms(1);
    }

    uint8_t cs = mmio_r8(h->mmio, HDA_REG_CORBSIZE);
    uint8_t rs = mmio_r8(h->mmio, HDA_REG_RIRBSIZE);
    uint8_t csel = 0, rsel = 0;
    if (cs & 0x40U) { h->corb_entries = 256; csel = 2; }
    else if (cs & 0x20U) { h->corb_entries = 16; csel = 1; }
    else if (cs & 0x10U) { h->corb_entries = 2; csel = 0; }
    else { h->use_corb = false; return 0; }

    if (rs & 0x40U) { h->rirb_entries = 256; rsel = 2; }
    else if (rs & 0x20U) { h->rirb_entries = 16; rsel = 1; }
    else if (rs & 0x10U) { h->rirb_entries = 2; rsel = 0; }
    else { h->use_corb = false; return 0; }

    mmio_w8(h->mmio, HDA_REG_CORBSIZE, csel);
    mmio_w8(h->mmio, HDA_REG_RIRBSIZE, rsel);

    uint64_t corb_iova = h->dma_iova + DMA_OFF_CORB;
    uint64_t rirb_iova = h->dma_iova + DMA_OFF_RIRB;
    h->corb = (volatile uint32_t *)(h->dma_va + DMA_OFF_CORB);
    h->rirb = (volatile uint64_t *)(h->dma_va + DMA_OFF_RIRB);
    memset((void *)(h->dma_va + DMA_OFF_CORB), 0, 1024);
    memset((void *)(h->dma_va + DMA_OFF_RIRB), 0, 2048);

    mmio_w32(h->mmio, HDA_REG_CORBLBASE, (uint32_t)(corb_iova & 0xFFFFFFFFU));
    mmio_w32(h->mmio, HDA_REG_CORBUBASE, (uint32_t)(corb_iova >> 32));
    mmio_w16(h->mmio, HDA_REG_CORBRP, 0x8000U);
    for (int i = 0; i < 100 && !(mmio_r16(h->mmio, HDA_REG_CORBRP) & 0x8000U); i++) sleep_ms(1);
    mmio_w16(h->mmio, HDA_REG_CORBRP, 0x0000U);
    for (int i = 0; i < 100 && (mmio_r16(h->mmio, HDA_REG_CORBRP) & 0x8000U); i++) sleep_ms(1);
    mmio_w16(h->mmio, HDA_REG_CORBWP, 0);
    h->corb_wp = 0;

    mmio_w32(h->mmio, HDA_REG_RIRBLBASE, (uint32_t)(rirb_iova & 0xFFFFFFFFU));
    mmio_w32(h->mmio, HDA_REG_RIRBUBASE, (uint32_t)(rirb_iova >> 32));
    mmio_w16(h->mmio, HDA_REG_RIRBWP, 0x8000U);
    mmio_w16(h->mmio, HDA_REG_RINTCNT, 0x00FFU);
    h->rirb_rp = 0;

    mmio_w8(h->mmio, HDA_REG_CORBCTL, 0x02U);
    mmio_w8(h->mmio, HDA_REG_RIRBCTL, 0x02U);
    h->use_corb = true;
    return 0;
}

static void hda_unmute_widget_out(struct hda_ctx *h, uint8_t cad, uint16_t nid) {
    uint32_t caps = hda_get_param(h, cad, nid, 0x12U); /* Output Amp Caps */
    uint32_t steps = (caps >> 8) & 0x7FU;
    if (steps == 0) steps = 0x3FU;
    /* SET_AMP_GAIN_MUTE (0x3): Set Output (bit 15), L+R (bits 13:12), unmute (bit 7=0), gain=steps */
    uint32_t verb = 0x30000U | 0xB000U | (steps & 0x7FU);
    (void)hda_send_verb(h, cad, nid, verb, NULL);
}

static void hda_unmute_widget_in(struct hda_ctx *h, uint8_t cad, uint16_t nid, uint32_t idx) {
    uint32_t caps = hda_get_param(h, cad, nid, 0x0DU); /* Input Amp Caps */
    uint32_t steps = (caps >> 8) & 0x7FU;
    if (steps > 0x3FU) steps = 0x3FU;
    /* SET_AMP_GAIN_MUTE (0x3): Set Input (bit 14), L+R (bits 13:12), input index (bits 11:8), unmute */
    uint32_t verb = 0x30000U | 0x7000U | ((idx & 0x0FU) << 8) | (steps & 0x7FU);
    (void)hda_send_verb(h, cad, nid, verb, NULL);
}

static uint16_t hda_get_conn_entry(struct hda_ctx *h, uint8_t cad, uint16_t nid, uint32_t idx) {
    uint32_t clen = hda_get_param(h, cad, nid, 0x0EU);
    bool long_form = (clen & 0x80U) != 0;
    uint32_t count = clen & 0x7FU;
    if (idx >= count) return 0;
    uint32_t shift = long_form ? ((idx & 1U) * 16U) : ((idx & 3U) * 8U);
    uint32_t base  = long_form ? (idx & ~1U) : (idx & ~3U);
    uint32_t r = 0;
    if (hda_send_verb(h, cad, nid, 0xF0200U | base, &r) != 0) return 0;
    return long_form ? (uint16_t)((r >> shift) & 0xFFFFU) : (uint16_t)((r >> shift) & 0x7FU);
}

/* Parse HDMI/DP Pin Sense (Presence Detect bit 31, ELDV bit 30) and ELD monitor name */
static bool hda_probe_hdmi_pin(struct hda_ctx *h, uint8_t cad, uint16_t pin_nid,
                               uint8_t port_num, char *out, size_t out_sz) {
    uint32_t sense = 0;
    bool present = false;
    if (hda_send_verb(h, cad, pin_nid, 0xF0900U, &sense) == 0) {
        present = ((sense & (1U << 31)) != 0U) || ((sense & (1U << 30)) != 0U);
        if (sense & (1U << 30)) { /* ELDV bit */
            uint32_t dip = 0;
            /* HDA ECR 001: GET_DIP_SIZE index 0x08 returns ELD buffer size */
            if (hda_send_verb(h, cad, pin_nid, 0xF2E08U, &dip) == 0) {
                uint32_t eld_len = dip & 0xFFU;
                if (eld_len >= 24 && eld_len <= 128) {
                    uint8_t eld[128];
                    bool ok = true;
                    for (uint32_t i = 0; i < eld_len; i++) {
                        uint32_t b = 0;
                        if (hda_send_verb(h, cad, pin_nid, 0xF2F00U | i, &b) != 0) { ok = false; break; }
                        eld[i] = (uint8_t)(b & 0xFFU);
                    }
                    if (ok) {
                        uint32_t mnl = eld[4] & 0x1FU;
                        if (mnl > 0 && 20U + mnl <= eld_len) {
                            char mon[36];
                            if (mnl > 28) mnl = 28;
                            memcpy(mon, eld + 20, mnl);
                            mon[mnl] = '\0';
                            snprintf(out, out_sz, "HDMI %u (%s)", (unsigned)port_num, mon);
                            return true;
                        }
                    }
                }
            }
        }
    }
    if (h->vfio.vendor_id == 0x1002U) {
        snprintf(out, out_sz, "AMD HDMI/DP %u", (unsigned)port_num);
    } else if (h->vfio.vendor_id == 0x8086U) {
        snprintf(out, out_sz, "Intel HDMI/DP %u", (unsigned)port_num);
    } else {
        snprintf(out, out_sz, "HDMI/DP %u", (unsigned)port_num);
    }
    return present;
}

static struct hda_endpoint *hda_alloc_endpoint(struct hda_ctx *h) {
    uint32_t max_eps = h->oss;
    if (max_eps == 0U) max_eps = 1U;
    if (max_eps > MAX_HDA_ENDPOINTS) max_eps = MAX_HDA_ENDPOINTS;
    if (h->num_eps >= max_eps) return NULL;
    uint32_t idx = h->num_eps++;
    struct hda_endpoint *ep = &h->eps[idx];
    memset(ep, 0, sizeof(*ep));
    ep->used        = true;
    ep->sd_idx      = idx;
    ep->out_sd_base = 0x80U + (h->iss + idx) * 0x20U;
    ep->out_tag     = (uint8_t)(idx + 1U); /* HDA stream tags 1..6 */
    ep->bdl_off     = DMA_OFF_OUT_BDL_BASE + idx * DMA_OUT_BDL_STRIDE;
    ep->pcm_off     = DMA_OFF_OUT_PCM_BASE + idx * DMA_OUT_PCM_STRIDE;
    ep->lfd = ep->cfd = ep->pb_memfd = ep->pb_evfd = ep->cap_memfd = ep->cap_evfd = -1;
    return ep;
}

static bool dac_is_used(const uint16_t *used, int n, uint16_t nid) {
    for (int i = 0; i < n; i++) if (used[i] == nid) return true;
    return false;
}

static void hda_configure_codecs(struct hda_ctx *h) {
    uint16_t statests = mmio_r16(h->mmio, HDA_REG_STATESTS) & 0x7FFFU;
    printf("[hda_drv] STATESTS=0x%04x vendor=0x%04x dev=0x%04x\n",
           statests, h->vfio.vendor_id, h->vfio.device_id);

    uint8_t in_tag = (uint8_t)(MAX_HDA_ENDPOINTS + 2U); /* tag 8 for capture ADC */
    uint8_t hdmi_port_seq = 0;
    struct hda_endpoint *analog_ep = NULL;

    for (uint8_t cad = 0; cad < 15; cad++) {
        if (!(statests & (1U << cad))) continue;
        uint32_t vid = hda_get_param(h, cad, 0, 0x00U);
        uint32_t sub = hda_get_param(h, cad, 0, 0x04U);
        uint16_t start_fg = (uint16_t)((sub >> 16) & 0xFFU);
        uint16_t num_fg   = (uint16_t)(sub & 0xFFU);
        printf("[hda_drv] codec=%u vid=0x%08x fgs=%u..%u\n", cad, vid, start_fg, start_fg + num_fg);

        for (uint16_t fg = start_fg; fg < start_fg + num_fg; fg++) {
            uint32_t fgtype = hda_get_param(h, cad, fg, 0x05U) & 0xFFU;
            if (fgtype != 0x01U) continue; /* Audio Function Group */

            /* Power AFG up to D0 */
            (void)hda_send_verb(h, cad, fg, 0x70500U, NULL);
            sleep_ms(2);

            uint32_t wsub = hda_get_param(h, cad, fg, 0x04U);
            uint16_t w_start = (uint16_t)((wsub >> 16) & 0xFFU);
            uint16_t w_count = (uint16_t)(wsub & 0xFFU);

            uint16_t dacs[32]; int ndacs = 0;
            uint16_t used_dacs[32]; int n_used_dacs = 0;
            uint16_t adcs[32]; int nadcs = 0;
            uint16_t out_pins[32]; uint32_t out_pin_cfg[32]; bool out_pin_hdmi[32]; int n_out_pins = 0;
            uint16_t in_pins[32]; int n_in_pins = 0;

            for (uint16_t nid = w_start; nid < w_start + w_count; nid++) {
                uint32_t wc = hda_get_param(h, cad, nid, 0x09U);
                uint32_t wtype = (wc >> 20) & 0x0FU;
                /* Power widget to D0 */
                (void)hda_send_verb(h, cad, nid, 0x70500U, NULL);
                if (wtype == 0x0U && ndacs < 32) {
                    dacs[ndacs++] = nid;
                } else if (wtype == 0x1U && nadcs < 32) {
                    adcs[nadcs++] = nid;
                } else if (wtype == 0x4U) { /* Pin Complex */
                    uint32_t pcfg = 0;
                    (void)hda_send_verb(h, cad, nid, 0xF1C00U, &pcfg);
                    uint32_t conn = (pcfg >> 30) & 3U;
                    uint32_t ddev = (pcfg >> 20) & 0x0FU;
                    bool digital = ((wc & (1U << 9)) != 0U) || (ddev == 4U || ddev == 5U);
                    if (conn == 1U) continue; /* not physically connected */
                    if ((ddev == 0U || ddev == 1U || ddev == 2U || digital) && n_out_pins < 32) {
                        out_pins[n_out_pins]     = nid;
                        out_pin_cfg[n_out_pins]  = pcfg;
                        out_pin_hdmi[n_out_pins] = digital;
                        n_out_pins++;
                    } else if ((ddev == 8U || ddev == 10U) && n_in_pins < 32) {
                        in_pins[n_in_pins++] = nid;
                    }
                }
            }

            /* Wire each output pin:
             *  - Each HDMI/DP pin gets its OWN dedicated endpoint + unique DAC + unique OSS DMA engine
             *    so multi-monitor GPU setups appear as independent selectable outputs!
             *  - Analog pins (Speakers + Headphone + Line-Out) share one Analog endpoint. */
            for (int p = 0; p < n_out_pins && ndacs > 0; p++) {
                uint16_t pin = out_pins[p];
                struct hda_endpoint *ep = NULL;
                if (out_pin_hdmi[p]) {
                    ep = hda_alloc_endpoint(h);
                    if (!ep) continue; /* exhausted hardware OSS stream descriptors */
                    hdmi_port_seq++;
                    ep->cad           = cad;
                    ep->pin_nid       = pin;
                    ep->is_hdmi       = true;
                    ep->hdmi_port_num = hdmi_port_seq;
                    ep->plugged       = hda_probe_hdmi_pin(h, cad, pin, hdmi_port_seq,
                                                           ep->dev_name, sizeof(ep->dev_name));
                } else {
                    if (!analog_ep) {
                        analog_ep = hda_alloc_endpoint(h);
                        if (!analog_ep) continue;
                        analog_ep->cad     = cad;
                        analog_ep->pin_nid = pin;
                        analog_ep->is_hdmi = false;
                        analog_ep->plugged = true;
                        if (h->vfio.vendor_id == 0x8086U) copy_str(analog_ep->dev_name, sizeof(analog_ep->dev_name), "Intel HDA Analog");
                        else if (h->vfio.vendor_id == 0x1022U) copy_str(analog_ep->dev_name, sizeof(analog_ep->dev_name), "AMD FCH HDA Analog");
                        else copy_str(analog_ep->dev_name, sizeof(analog_ep->dev_name), "HDA Analog Audio");
                    }
                    ep = analog_ep;
                }

                /* Choose a connected DAC (for HDMI, prefer an unused DAC so monitors stay independent!) */
                uint16_t target_dac = 0;
                uint16_t fallback_dac = 0;
                uint32_t clen = hda_get_param(h, cad, pin, 0x0EU) & 0x7FU;
                for (uint32_t ci = 0; ci < clen && target_dac == 0; ci++) {
                    uint16_t src = hda_get_conn_entry(h, cad, pin, ci);
                    uint32_t swc = hda_get_param(h, cad, src, 0x09U);
                    uint32_t stype = (swc >> 20) & 0x0FU;
                    if (stype == 0x0U) {
                        if (!out_pin_hdmi[p] || !dac_is_used(used_dacs, n_used_dacs, src)) {
                            target_dac = src;
                            (void)hda_send_verb(h, cad, pin, 0x70100U | (ci & 0xFFU), NULL);
                        } else if (fallback_dac == 0) {
                            fallback_dac = src;
                        }
                    } else if (stype == 0x2U || stype == 0x3U) { /* Mixer / Selector */
                        uint32_t mlen = hda_get_param(h, cad, src, 0x0EU) & 0x7FU;
                        for (uint32_t mi = 0; mi < mlen; mi++) {
                            uint16_t msrc = hda_get_conn_entry(h, cad, src, mi);
                            uint32_t mwc = hda_get_param(h, cad, msrc, 0x09U);
                            if (((mwc >> 20) & 0x0FU) == 0x0U) {
                                target_dac = msrc;
                                (void)hda_send_verb(h, cad, pin, 0x70100U | (ci & 0xFFU), NULL);
                                (void)hda_send_verb(h, cad, src, 0x70100U | (mi & 0xFFU), NULL);
                                hda_unmute_widget_out(h, cad, src);
                                hda_unmute_widget_in(h, cad, src, mi);
                                break;
                            }
                        }
                    }
                }
                if (target_dac == 0 && fallback_dac != 0) target_dac = fallback_dac;
                if (target_dac == 0) target_dac = dacs[0];
                if (n_used_dacs < 32 && !dac_is_used(used_dacs, n_used_dacs, target_dac)) {
                    used_dacs[n_used_dacs++] = target_dac;
                }
                ep->dac_nid = target_dac;

                /* Configure DAC stream tag + format + unmute */
                (void)hda_send_verb(h, cad, target_dac, 0x70600U | ((uint32_t)ep->out_tag << 4), NULL);
                (void)hda_send_verb(h, cad, target_dac, 0x20000U | HDA_FMT_48K_S16_2CH, NULL);
                hda_unmute_widget_out(h, cad, target_dac);

                /* Enable Pin output + HP amp + EAPD (laptop speakers!) + unmute */
                uint32_t ddev = (out_pin_cfg[p] >> 20) & 0x0FU;
                uint32_t pctl = (ddev == 2U || ddev == 1U) ? 0xC0U : 0x40U;
                (void)hda_send_verb(h, cad, pin, 0x70700U | pctl, NULL);
                (void)hda_send_verb(h, cad, pin, 0x70C02U, NULL); /* EAPD enable */
                hda_unmute_widget_out(h, cad, pin);

                if (out_pin_hdmi[p]) {
                    /* HDMI / DisplayPort Digital Converter Enable (DIGEN) + 2-channel converter count */
                    (void)hda_send_verb(h, cad, target_dac, 0x70D01U, NULL);
                    (void)hda_send_verb(h, cad, target_dac, 0x72D01U, NULL);
                }
                ep->has_output = true;
                printf("[hda_drv] wired OUT ep=%u pin=0x%02x -> dac=0x%02x (hdmi=%d plugged=%d tag=%u name='%s')\n",
                       ep->sd_idx, pin, target_dac, ep->is_hdmi ? 1 : 0, ep->plugged ? 1 : 0,
                       ep->out_tag, ep->dev_name);
            }

            /* Wire capture pin -> ADC on analog endpoint when present */
            if (n_in_pins > 0 && nadcs > 0 && h->iss > 0) {
                if (!analog_ep) {
                    analog_ep = hda_alloc_endpoint(h);
                    if (analog_ep) {
                        analog_ep->plugged = true;
                        copy_str(analog_ep->dev_name, sizeof(analog_ep->dev_name), "HDA Capture Audio");
                    }
                }
                if (analog_ep) {
                    uint16_t adc = adcs[0];
                    uint16_t ipin = in_pins[0];
                    (void)hda_send_verb(h, cad, ipin, 0x70724U, NULL); /* In Enable + VREF50 mic bias */
                    uint32_t aclen = hda_get_param(h, cad, adc, 0x0EU) & 0x7FU;
                    uint32_t adc_idx = 0;
                    for (uint32_t ai = 0; ai < aclen; ai++) {
                        if (hda_get_conn_entry(h, cad, adc, ai) == ipin) { adc_idx = ai; break; }
                    }
                    (void)hda_send_verb(h, cad, adc, 0x70100U | (adc_idx & 0xFFU), NULL);
                    hda_unmute_widget_in(h, cad, adc, adc_idx);
                    (void)hda_send_verb(h, cad, adc, 0x70600U | ((uint32_t)in_tag << 4), NULL);
                    (void)hda_send_verb(h, cad, adc, 0x20000U | HDA_FMT_48K_S16_2CH, NULL);
                    analog_ep->has_input = true;
                    printf("[hda_drv] wired IN  ep=%u pin=0x%02x -> adc=0x%02x (idx=%u tag=%u)\n",
                           analog_ep->sd_idx, ipin, adc, adc_idx, in_tag);
                }
            }
        }
    }

    /* UEFI GOP fallback: if an AMD Radeon HDMI controller had no plugged bit set on any pin,
     * mark HDMI port 1 plugged so UEFI-initialized displays remain selectable immediately. */
    bool any_hdmi_plugged = false;
    int first_hdmi = -1;
    for (uint32_t i = 0; i < h->num_eps; i++) {
        if (h->eps[i].is_hdmi) {
            if (first_hdmi < 0) first_hdmi = (int)i;
            if (h->eps[i].plugged) any_hdmi_plugged = true;
        }
    }
    if (first_hdmi >= 0 && !any_hdmi_plugged) {
        h->eps[first_hdmi].plugged = true;
    }

    if (h->num_eps == 0U) {
        struct hda_endpoint *ep = hda_alloc_endpoint(h);
        if (ep) {
            ep->has_output = true;
            ep->plugged    = true;
            ep->is_hdmi    = (h->vfio.vendor_id == 0x1002U);
            copy_str(ep->dev_name, sizeof(ep->dev_name),
                     ep->is_hdmi ? "AMD Radeon HDMI Audio" : "Intel HDA Audio");
        }
    }
    fflush(stdout);
}

static void hda_setup_bdl(struct hda_ctx *h, uint32_t bdl_off, uint32_t pcm_off) {
    struct hda_bdl_entry *bdl = (struct hda_bdl_entry *)(h->dma_va + bdl_off);
    for (uint32_t i = 0; i < HDA_BDL_PERIODS; i++) {
        bdl[i].addr = h->dma_iova + pcm_off + (uint64_t)i * HDA_PERIOD_BYTES;
        bdl[i].len  = HDA_PERIOD_BYTES;
        bdl[i].ioc  = 1U;
    }
    memset(h->dma_va + pcm_off, 0, HDA_RING_BYTES);
    clflush_range(bdl, sizeof(struct hda_bdl_entry) * HDA_BDL_PERIODS);
    clflush_range(h->dma_va + pcm_off, HDA_RING_BYTES);
}

static void hda_stream_reset(struct hda_ctx *h, uint32_t sd_base) {
    uint32_t ctl = mmio_r32(h->mmio, sd_base + SD_CTL) & 0x00FFFFFFU;
    mmio_w32(h->mmio, sd_base + SD_CTL, ctl & ~SD_CTL_RUN);
    for (int i = 0; i < 100 && (mmio_r32(h->mmio, sd_base + SD_CTL) & SD_CTL_RUN); i++) sleep_ms(1);
    mmio_w8(h->mmio, sd_base + SD_CTL, SD_CTL_SRST);
    for (int i = 0; i < 100 && !(mmio_r8(h->mmio, sd_base + SD_CTL) & SD_CTL_SRST); i++) sleep_ms(1);
    mmio_w8(h->mmio, sd_base + SD_CTL, 0);
    for (int i = 0; i < 100 && (mmio_r8(h->mmio, sd_base + SD_CTL) & SD_CTL_SRST); i++) sleep_ms(1);
    mmio_w8(h->mmio, sd_base + SD_STS, SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE);
}

static void hda_update_intctl(struct hda_ctx *h) {
    uint32_t mask = 0U;
    for (uint32_t i = 0; i < h->num_eps; i++) {
        if (h->eps[i].pb_running)  mask |= (1U << (h->iss + h->eps[i].sd_idx));
        if (h->eps[i].cap_running) mask |= 1U; /* input stream descriptor 0 */
    }
    if (mask != 0U) mask |= (1U << 31) | (1U << 30);
    mmio_w32(h->mmio, HDA_REG_INTCTL, mask);
}

static void hda_fill_out_period(struct hda_ctx *h, struct hda_endpoint *ep, uint32_t period_idx) {
    uint8_t *dst = h->dma_va + ep->pcm_off + (size_t)period_idx * HDA_PERIOD_BYTES;
    if (ep->use_inline_pcm) {
        uint32_t avail = ep->inline_wr - ep->inline_rd;
        uint32_t take = avail < HDA_PERIOD_BYTES ? avail : HDA_PERIOD_BYTES;
        for (uint32_t i = 0; i < take; i++) {
            dst[i] = ep->inline_pcm[(ep->inline_rd + i) & (sizeof(ep->inline_pcm) - 1U)];
        }
        ep->inline_rd += take;
        if (take < HDA_PERIOD_BYTES) memset(dst + take, 0, HDA_PERIOD_BYTES - take);
        clflush_range(dst, HDA_PERIOD_BYTES);
        return;
    }
    if (!ep->pb_map) {
        memset(dst, 0, HDA_PERIOD_BYTES);
        clflush_range(dst, HDA_PERIOD_BYTES);
        return;
    }
    struct lexaudio_ring_hdr *rh = (struct lexaudio_ring_hdr *)ep->pb_map;
    uint64_t wr = __atomic_load_n(&rh->write_frames, __ATOMIC_ACQUIRE);
    uint64_t rd = rh->read_frames;
    uint32_t mask = rh->capacity_frames - 1U;
    const uint8_t *base = (const uint8_t *)ep->pb_map + LEXAUDIO_RING_DATA_OFF;
    int16_t *out = (int16_t *)dst;

    uint32_t avail = (wr > rd) ? (uint32_t)(wr - rd) : 0U;
    uint32_t copy_f = avail < HDA_PERIOD_FRAMES ? avail : HDA_PERIOD_FRAMES;
    for (uint32_t f = 0; f < copy_f; f++) {
        uint32_t slot = (uint32_t)((rd + f) & mask);
        const int16_t *src = (const int16_t *)base + (size_t)slot * 2U;
        out[f * 2U + 0U] = src[0];
        out[f * 2U + 1U] = src[1];
    }
    if (copy_f < HDA_PERIOD_FRAMES) {
        memset(out + copy_f * 2U, 0, (HDA_PERIOD_FRAMES - copy_f) * HDA_FRAME_BYTES);
    }
    clflush_range(dst, HDA_PERIOD_BYTES);
    __atomic_store_n(&rh->read_frames, rd + copy_f, __ATOMIC_RELEASE);
    __atomic_store_n(&rh->hw_clock_ns, monotonic_ns(), __ATOMIC_RELEASE);
}

static void hda_start_capture(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->has_input || ep->cap_running || h->iss == 0U) return;
    hda_stream_reset(h, h->in_sd_base);
    hda_setup_bdl(h, DMA_OFF_IN_BDL, DMA_OFF_IN_PCM);
    ep->cap_hw_period = 0U;

    uint64_t bdl_iova = h->dma_iova + DMA_OFF_IN_BDL;
    mmio_w32(h->mmio, h->in_sd_base + SD_CBL, HDA_RING_BYTES);
    mmio_w16(h->mmio, h->in_sd_base + SD_LVI, HDA_BDL_PERIODS - 1U);
    mmio_w16(h->mmio, h->in_sd_base + SD_FMT, HDA_FMT_48K_S16_2CH);
    mmio_w32(h->mmio, h->in_sd_base + SD_BDLPL, (uint32_t)(bdl_iova & 0xFFFFFFFFU));
    mmio_w32(h->mmio, h->in_sd_base + SD_BDLPU, (uint32_t)(bdl_iova >> 32));

    ep->cap_running = true;
    hda_update_intctl(h);

    uint32_t in_tag = (uint32_t)(MAX_HDA_ENDPOINTS + 2U);
    uint32_t ctl = (in_tag << 20) | SD_CTL_RUN | SD_CTL_IOCE | SD_CTL_FEIE | SD_CTL_DEIE;
    mmio_w32(h->mmio, h->in_sd_base + SD_CTL, ctl);
}

static void hda_stop_capture(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->cap_running) return;
    mmio_w32(h->mmio, h->in_sd_base + SD_CTL, 0);
    mmio_w8(h->mmio, h->in_sd_base + SD_STS, SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE);
    ep->cap_running = false;
    hda_update_intctl(h);
}

static void hda_service_capture(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->cap_running || !ep->cap_map) return;
    uint8_t sts = mmio_r8(h->mmio, h->in_sd_base + SD_STS);
    if (sts & (SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE)) {
        mmio_w8(h->mmio, h->in_sd_base + SD_STS, sts & (SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE));
    }
    uint32_t lpib = mmio_r32(h->mmio, h->in_sd_base + SD_LPIB);
    uint32_t hw_cur = (lpib / HDA_PERIOD_BYTES) % HDA_BDL_PERIODS;
    struct lexaudio_ring_hdr *rh = (struct lexaudio_ring_hdr *)ep->cap_map;
    uint64_t wr = rh->write_frames;
    uint64_t rd = __atomic_load_n(&rh->read_frames, __ATOMIC_ACQUIRE);
    uint32_t mask = rh->capacity_frames - 1U;
    uint8_t *base = (uint8_t *)ep->cap_map + LEXAUDIO_RING_DATA_OFF;

    int guard = 0;
    while (ep->cap_hw_period != hw_cur && guard++ < (int)HDA_BDL_PERIODS) {
        const uint8_t *src_bytes = h->dma_va + DMA_OFF_IN_PCM + (size_t)ep->cap_hw_period * HDA_PERIOD_BYTES;
        clflush_range(src_bytes, HDA_PERIOD_BYTES);
        const int16_t *src = (const int16_t *)src_bytes;
        for (uint32_t f = 0; f < HDA_PERIOD_FRAMES; f++) {
            if ((wr - rd) >= rh->capacity_frames) break;
            uint32_t slot = (uint32_t)(wr & mask);
            int16_t *dst = (int16_t *)base + (size_t)slot * 2U;
            dst[0] = src[f * 2U + 0U];
            dst[1] = src[f * 2U + 1U];
            wr++;
        }
        ep->cap_hw_period = (ep->cap_hw_period + 1U) % HDA_BDL_PERIODS;
    }
    __atomic_store_n(&rh->write_frames, wr, __ATOMIC_RELEASE);
    __atomic_store_n(&rh->hw_clock_ns, monotonic_ns(), __ATOMIC_RELEASE);
}

static void hda_start_playback(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->has_output || ep->pb_running) return;
    hda_stream_reset(h, ep->out_sd_base);
    hda_setup_bdl(h, ep->bdl_off, ep->pcm_off);
    /* Pre-fill first 2 periods so DMA starts cleanly without startup silence glitch */
    hda_fill_out_period(h, ep, 0);
    hda_fill_out_period(h, ep, 1);
    ep->pb_hw_period = 2U;

    uint64_t bdl_iova = h->dma_iova + ep->bdl_off;
    mmio_w32(h->mmio, ep->out_sd_base + SD_CBL, HDA_RING_BYTES);
    mmio_w16(h->mmio, ep->out_sd_base + SD_LVI, HDA_BDL_PERIODS - 1U);
    mmio_w16(h->mmio, ep->out_sd_base + SD_FMT, HDA_FMT_48K_S16_2CH);
    mmio_w32(h->mmio, ep->out_sd_base + SD_BDLPL, (uint32_t)(bdl_iova & 0xFFFFFFFFU));
    mmio_w32(h->mmio, ep->out_sd_base + SD_BDLPU, (uint32_t)(bdl_iova >> 32));

    ep->pb_running = true;
    hda_update_intctl(h);

    uint32_t ctl = ((uint32_t)ep->out_tag << 20) | SD_CTL_RUN | SD_CTL_IOCE | SD_CTL_FEIE | SD_CTL_DEIE;
    mmio_w32(h->mmio, ep->out_sd_base + SD_CTL, ctl);
}

static void hda_stop_playback(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->pb_running) return;
    mmio_w32(h->mmio, ep->out_sd_base + SD_CTL, 0);
    mmio_w8(h->mmio, ep->out_sd_base + SD_STS, SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE);
    ep->pb_running = false;
    hda_update_intctl(h);
}

static uint32_t hda_avail_bytes(const struct hda_endpoint *ep) {
    if (ep->use_inline_pcm) return ep->inline_wr - ep->inline_rd;
    if (!ep->pb_map) return 0U;
    const struct lexaudio_ring_hdr *rh = (const struct lexaudio_ring_hdr *)ep->pb_map;
    uint64_t wr = __atomic_load_n(&rh->write_frames, __ATOMIC_ACQUIRE);
    uint64_t rd = rh->read_frames;
    return (wr > rd) ? (uint32_t)((wr - rd) * HDA_FRAME_BYTES) : 0U;
}

static void hda_service_dma(struct hda_ctx *h, struct hda_endpoint *ep) {
    if (!ep->pb_running) return;
    uint8_t sts = mmio_r8(h->mmio, ep->out_sd_base + SD_STS);
    if (sts & (SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE)) {
        mmio_w8(h->mmio, ep->out_sd_base + SD_STS, sts & (SD_STS_BCIS | SD_STS_FIFOE | SD_STS_DESE));
    }
    uint32_t lpib = mmio_r32(h->mmio, ep->out_sd_base + SD_LPIB);
    uint32_t hw_cur = (lpib / HDA_PERIOD_BYTES) % HDA_BDL_PERIODS;
    uint32_t ahead = (ep->pb_hw_period + HDA_BDL_PERIODS - hw_cur) % HDA_BDL_PERIODS;
    if (ahead == 0U || ahead >= 6U) {
        ep->pb_hw_period = (hw_cur + 1U) % HDA_BDL_PERIODS;
        ahead = 1U;
    }
    /* Maintain 2..4 periods of lookahead: fill up to 4 when PCM is ready, or 2 (silence-padded) to prevent loop */
    while (ahead < 4U) {
        if (ahead >= 2U && hda_avail_bytes(ep) < HDA_PERIOD_BYTES) break;
        hda_fill_out_period(h, ep, ep->pb_hw_period);
        ep->pb_hw_period = (ep->pb_hw_period + 1U) % HDA_BDL_PERIODS;
        ahead++;
    }
}

static void hda_send_ep_info(struct hda_endpoint *ep) {
    if (ep->cfd < 0) return;
    struct lexaudio_hw_info info;
    memset(&info, 0, sizeof(info));
    info.kind          = ep->is_hdmi ? LEXAUDIO_DEV_HDA_HDMI : LEXAUDIO_DEV_HDA_ANALOG;
    info.directions    = (ep->has_output ? 1U : 0U) | (ep->has_input ? 2U : 0U);
    info.sample_rate   = LEXAUDIO_CANON_RATE;
    info.channels      = 2;
    info.format        = LEXAUDIO_FMT_S16LE;
    info.period_frames = HDA_PERIOD_FRAMES;
    info.plugged       = ep->plugged ? 1U : 0U;
    copy_str(info.name, sizeof(info.name), ep->dev_name);
    if (send_msg_fds(ep->cfd, LEXAUDIO_HW_OP_INFO, 0, &info, sizeof(info), NULL, 0) != 0) {
        close(ep->cfd);
        ep->cfd = -1;
    }
}

static void hda_refresh_hdmi_hotplug(struct hda_ctx *h) {
    for (uint32_t i = 0; i < h->num_eps; i++) {
        struct hda_endpoint *ep = &h->eps[i];
        if (!ep->used || !ep->is_hdmi || ep->pin_nid == 0U) continue;
        char new_name[48];
        copy_str(new_name, sizeof(new_name), ep->dev_name);
        bool now_plugged = hda_probe_hdmi_pin(h, ep->cad, ep->pin_nid, ep->hdmi_port_num,
                                              new_name, sizeof(new_name));
        if (now_plugged != ep->plugged || strcmp(new_name, ep->dev_name) != 0) {
            ep->plugged = now_plugged;
            copy_str(ep->dev_name, sizeof(ep->dev_name), new_name);
            printf("[hda_drv] HDMI hotplug ep=%u pin=0x%02x plugged=%d name='%s'\n",
                   ep->sd_idx, ep->pin_nid, ep->plugged ? 1 : 0, ep->dev_name);
            fflush(stdout);
            hda_send_ep_info(ep);
        }
    }
}

static void hda_drain_irqs(struct hda_ctx *h) {
    if (!h->irq_bound || !h->ring_ctrl) return;
    uint32_t head = h->ring_ctrl->cq_head;
    uint32_t tail = __atomic_load_n(&h->ring_ctrl->cq_tail, __ATOMIC_ACQUIRE);
    while (head != tail) {
        struct lex_cqe *c = &h->cq[head & CQ_RING_MASK];
        if ((c->flags & LXL_CQE_F_IRQ) && c->coro_ptr == HDA_IRQ_COOKIE) {
            h->irq_count++;
        }
        head++;
    }
    __atomic_store_n(&h->ring_ctrl->cq_head, head, __ATOMIC_RELEASE);
}

/* Discover all unclaimed PCI class 0403xx (Intel HDA / AMD FCH / Radeon HDMI) controllers */
static int find_all_hda_pci_bdfs(uint32_t *out_bdfs, int max_bdfs) {
    FILE *f = fopen("/proc/pci", "r");
    if (!f) return 0;
    char line[256];
    int count = 0;
    while (fgets(line, sizeof(line), f) && count < max_bdfs) {
        if (!strstr(line, "class=0x0403")) continue;
        if (strstr(line, "owner=ring0") || strstr(line, "owner=vfio")) continue;
        unsigned bus = 0, dev = 0, fn = 0;
        if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &fn) == 3) {
            out_bdfs[count++] = ((bus & 0xFFU) << 16) | ((dev & 0x1FU) << 8) | (fn & 0x07U);
        }
    }
    fclose(f);
    return count;
}

static int parse_bdf_str(const char *s, uint32_t *out_bdf) {
    unsigned bus = 0, dev = 0, fn = 0;
    if (sscanf(s, "%x:%x.%x", &bus, &dev, &fn) == 3) {
        *out_bdf = ((bus & 0xFFU) << 16) | ((dev & 0x1FU) << 8) | (fn & 0x07U);
        return 0;
    }
    return -1;
}

static int hda_create_ring(int *out_mfd, int *out_efd, void **out_map, size_t *out_len, uint32_t dir) {
    size_t total = lexaudio_ring_total_bytes(LEXAUDIO_RING_FRAMES, 2U, LEXAUDIO_FMT_S16LE);
    total = (total + 4095U) & ~(size_t)4095U;
    int mfd = (int)syscall(SYS_memfd_create, "hda-ring", MFD_CLOEXEC);
    if (mfd < 0 || ftruncate(mfd, (off_t)total) != 0) {
        if (mfd >= 0) close(mfd);
        return -1;
    }
    void *m = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_SHARED, mfd, 0);
    if (m == MAP_FAILED) { close(mfd); return -1; }
    int efd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    if (efd < 0) { munmap(m, total); close(mfd); return -1; }
    memset(m, 0, total);
    struct lexaudio_ring_hdr *rh = (struct lexaudio_ring_hdr *)m;
    rh->magic           = LEXAUDIO_MAGIC;
    rh->version         = LEXAUDIO_VERSION;
    rh->sample_rate     = LEXAUDIO_CANON_RATE;
    rh->channels        = 2;
    rh->format          = LEXAUDIO_FMT_S16LE;
    rh->capacity_frames = LEXAUDIO_RING_FRAMES;
    rh->quantum_frames  = HDA_PERIOD_FRAMES;
    rh->direction       = dir;
    *out_mfd = mfd;
    *out_efd = efd;
    *out_map = m;
    *out_len = total;
    return 0;
}

static int run_single_controller(uint32_t bdf, const char *hw_dir) {
    struct hda_ctx h;
    memset(&h, 0, sizeof(h));

    long rc = syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdf, (long)&h.vfio, 0, 0, 0, 0);
    if (rc < 0) {
        fprintf(stderr, "[hda_drv] VFIO_CLAIM bdf=0x%06x failed: rc=%ld errno=%d\n", bdf, rc, errno);
        return 1;
    }
    h.mmio     = (volatile uint8_t *)(uintptr_t)h.vfio.bar0_va;
    h.dma_va   = (uint8_t *)(uintptr_t)h.vfio.dma_va;
    h.dma_iova = h.vfio.dma_iova;

    /* Set up LexRing (kernel allocates & maps ring_va) and bind PCI MSI (or MSI-X) */
    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va > 0) {
        h.ring_mem  = (void *)(uintptr_t)ring_va;
        h.ring_ctrl = (struct lex_ring_ctrl *)(uintptr_t)ring_va;
        h.cq        = (struct lex_cqe *)(uintptr_t)(ring_va + 0x2000L);
        if (h.vfio.has_msix) {
            long brc = syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)h.vfio.handle, 0L, (long)HDA_IRQ_COOKIE);
            if (brc == 0) h.irq_bound = true;
            else printf("[hda_drv] BIND_IRQ failed rc=%ld errno=%d\n", brc, errno);
        }
    }

    /* HDA Global Controller Reset (GCTL.CRST 0 -> 1) */
    uint16_t gcap = mmio_r16(h.mmio, HDA_REG_GCAP);
    h.iss = (gcap >> 8) & 0x0FU;
    h.oss = (gcap >> 12) & 0x0FU;
    h.in_sd_base = 0x80U;

    mmio_w32(h.mmio, HDA_REG_GCTL, 0);
    for (int i = 0; i < 100 && (mmio_r32(h.mmio, HDA_REG_GCTL) & 1U); i++) sleep_ms(1);
    mmio_w32(h.mmio, HDA_REG_GCTL, 1U);
    for (int i = 0; i < 100 && !(mmio_r32(h.mmio, HDA_REG_GCTL) & 1U); i++) sleep_ms(1);
    sleep_ms(5); /* allow codecs to assert STATESTS */

    (void)hda_init_corb_rirb(&h);
    hda_configure_codecs(&h);

    unsigned bus = (bdf >> 16) & 0xFFU, dev = (bdf >> 8) & 0x1FU, fn = bdf & 7U;
    printf("[hda_drv] HDA_READY bdf=%02x:%02x.%x name='%s' eps=%u oss=%u iss=%u irq=%d\n",
           bus, dev, fn, h.num_eps > 0 ? h.eps[0].dev_name : "none", h.num_eps, h.oss, h.iss,
           h.irq_bound ? 1 : 0);
    fflush(stdout);

    /* Publish one Backend Ring Protocol Unix socket + .reg per endpoint under /run/lexaudio-hw/ */
    (void)mkdir(hw_dir, 0755);
    (void)chmod(hw_dir, 0755);
    for (uint32_t i = 0; i < h.num_eps; i++) {
        struct hda_endpoint *ep = &h.eps[i];
        if (h.num_eps == 1U) {
            snprintf(ep->sock_path, sizeof(ep->sock_path), "%s/hda-%02x%02x%x.sock", hw_dir, bus, dev, fn);
            snprintf(ep->reg_path,  sizeof(ep->reg_path),  "%s/hda-%02x%02x%x.reg",  hw_dir, bus, dev, fn);
        } else {
            snprintf(ep->sock_path, sizeof(ep->sock_path), "%s/hda-%02x%02x%x-ep%u.sock", hw_dir, bus, dev, fn, i);
            snprintf(ep->reg_path,  sizeof(ep->reg_path),  "%s/hda-%02x%02x%x-ep%u.reg",  hw_dir, bus, dev, fn, i);
        }
        (void)unlink(ep->sock_path);
        int lfd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        if (lfd < 0) { perror("hda_drv: socket"); continue; }
        struct sockaddr_un sa;
        memset(&sa, 0, sizeof(sa));
        sa.sun_family = AF_UNIX;
        copy_str(sa.sun_path, sizeof(sa.sun_path), ep->sock_path);
        if (bind(lfd, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(lfd, 4) != 0) {
            perror("hda_drv: bind/listen");
            close(lfd);
            continue;
        }
        (void)chmod(ep->sock_path, 0666);
        ep->lfd = lfd;
        int rfd = open(ep->reg_path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (rfd >= 0) {
            (void)write(rfd, ep->sock_path, strlen(ep->sock_path));
            close(rfd);
            (void)chmod(ep->reg_path, 0644);
        }
    }

    uint64_t last_hotplug_ns = monotonic_ns();
    while (!g_stop) {
        hda_drain_irqs(&h);
        bool any_running = false;
        for (uint32_t i = 0; i < h.num_eps; i++) {
            if (h.eps[i].pb_running) {
                hda_service_dma(&h, &h.eps[i]);
                any_running = true;
            }
            if (h.eps[i].cap_running) {
                hda_service_capture(&h, &h.eps[i]);
                any_running = true;
            }
        }

        struct pollfd pfds[MAX_HDA_ENDPOINTS * 3U];
        uint32_t p_ep[MAX_HDA_ENDPOINTS * 3U];
        uint8_t  p_kind[MAX_HDA_ENDPOINTS * 3U]; /* 0=lfd, 1=cfd, 2=pb_evfd */
        int nfds = 0;
        for (uint32_t i = 0; i < h.num_eps; i++) {
            struct hda_endpoint *ep = &h.eps[i];
            if (ep->lfd >= 0) {
                pfds[nfds].fd = ep->lfd; pfds[nfds].events = POLLIN;
                p_ep[nfds] = i; p_kind[nfds] = 0; nfds++;
            }
            if (ep->cfd >= 0) {
                pfds[nfds].fd = ep->cfd; pfds[nfds].events = POLLIN | POLLHUP | POLLERR;
                p_ep[nfds] = i; p_kind[nfds] = 1; nfds++;
            }
            if (ep->pb_evfd >= 0 && ep->pb_running) {
                pfds[nfds].fd = ep->pb_evfd; pfds[nfds].events = POLLIN;
                p_ep[nfds] = i; p_kind[nfds] = 2; nfds++;
            }
        }

        /* Tickless when all endpoints stopped; 2 ms pacing while any DMA engine runs */
        int timeout_ms = any_running ? 2 : 500;
        int pr = poll(pfds, (nfds_t)nfds, timeout_ms);
        if (pr < 0) {
            if (errno == EINTR) continue;
            break;
        }

        for (int idx = 0; idx < nfds && pr > 0; idx++) {
            if (!pfds[idx].revents) continue;
            pr--;
            struct hda_endpoint *ep = &h.eps[p_ep[idx]];
            if (p_kind[idx] == 0 && (pfds[idx].revents & POLLIN)) {
                int nfd = accept4(ep->lfd, NULL, NULL, SOCK_CLOEXEC);
                if (nfd >= 0) {
                    if (!peer_is_authorized_daemon(nfd)) {
                        close(nfd);
                    } else {
                        /* Never evict a still-live authorized lexaudiod connection (C2) */
                        if (ep->cfd >= 0) {
                            struct pollfd cchk = { ep->cfd, POLLHUP | POLLERR, 0 };
                            if (poll(&cchk, 1, 0) <= 0) {
                                close(nfd);
                                continue;
                            }
                            hda_stop_playback(&h, ep);
                            hda_stop_capture(&h, ep);
                            close(ep->cfd);
                        }
                        ep->cfd = nfd;
                        hda_send_ep_info(ep);
                    }
                }
            } else if (p_kind[idx] == 1) {
                if (pfds[idx].revents & (POLLHUP | POLLERR)) {
                    hda_stop_playback(&h, ep);
                    hda_stop_capture(&h, ep);
                    close(ep->cfd); ep->cfd = -1;
                } else if (pfds[idx].revents & POLLIN) {
                    struct lexaudio_msg_hdr mh;
                    static uint8_t pay[8192];
                    if (recv_all(ep->cfd, &mh, sizeof(mh)) != 0 || mh.magic != LEXAUDIO_MAGIC || mh.len > sizeof(pay) ||
                        (mh.len > 0 && recv_all(ep->cfd, pay, mh.len) != 0)) {
                        hda_stop_playback(&h, ep);
                        hda_stop_capture(&h, ep);
                        close(ep->cfd); ep->cfd = -1;
                    } else if (mh.op == LEXAUDIO_HW_OP_PCM) {
                        ep->use_inline_pcm = true;
                        for (uint32_t j = 0; j < mh.len; j++) {
                            if ((ep->inline_wr - ep->inline_rd) >= sizeof(ep->inline_pcm)) break;
                            ep->inline_pcm[ep->inline_wr & (sizeof(ep->inline_pcm) - 1U)] = pay[j];
                            ep->inline_wr++;
                        }
                        if (ep->pb_running) hda_service_dma(&h, ep);
                    } else if (mh.op == LEXAUDIO_HW_OP_OPEN) {
                        if (mh.len < sizeof(struct lexaudio_hw_open_req)) {
                            hda_stop_playback(&h, ep);
                            hda_stop_capture(&h, ep);
                            close(ep->cfd); ep->cfd = -1;
                            continue;
                        }
                        const struct lexaudio_hw_open_req *orq = (const struct lexaudio_hw_open_req *)pay;
                        uint32_t dir = orq->direction == LEXAUDIO_DIR_CAPTURE ? LEXAUDIO_DIR_CAPTURE : LEXAUDIO_DIR_PLAYBACK;
                        int *mfd = (dir == LEXAUDIO_DIR_CAPTURE) ? &ep->cap_memfd : &ep->pb_memfd;
                        int *efd = (dir == LEXAUDIO_DIR_CAPTURE) ? &ep->cap_evfd  : &ep->pb_evfd;
                        void **mp = (dir == LEXAUDIO_DIR_CAPTURE) ? &ep->cap_map  : &ep->pb_map;
                        size_t *ml = (dir == LEXAUDIO_DIR_CAPTURE) ? &ep->cap_map_len : &ep->pb_map_len;
                        if (*mfd < 0 && hda_create_ring(mfd, efd, mp, ml, dir) != 0) {
                            close(ep->cfd); ep->cfd = -1;
                        } else {
                            struct lexaudio_stream_ready_rep rep;
                            memset(&rep, 0, sizeof(rep));
                            rep.stream_id       = dir;
                            rep.sample_rate     = LEXAUDIO_CANON_RATE;
                            rep.channels        = 2;
                            rep.format          = LEXAUDIO_FMT_S16LE;
                            rep.capacity_frames = LEXAUDIO_RING_FRAMES;
                            rep.quantum_frames  = HDA_PERIOD_FRAMES;
                            rep.ring_bytes      = (uint32_t)(*ml);
                            int pf[2] = { *mfd, *efd };
                            (void)send_msg_fds(ep->cfd, LEXAUDIO_OP_STREAM_READY, mh.seq, &rep, sizeof(rep), pf, 2);
                        }
                    } else if (mh.op == LEXAUDIO_HW_OP_START) {
                        uint32_t dir = LEXAUDIO_DIR_PLAYBACK;
                        if (mh.len >= 4) memcpy(&dir, pay, 4);
                        if (dir == LEXAUDIO_DIR_CAPTURE) hda_start_capture(&h, ep);
                        else hda_start_playback(&h, ep);
                    } else if (mh.op == LEXAUDIO_HW_OP_STOP) {
                        uint32_t dir = LEXAUDIO_DIR_PLAYBACK;
                        if (mh.len >= 4) memcpy(&dir, pay, 4);
                        if (dir == LEXAUDIO_DIR_CAPTURE) hda_stop_capture(&h, ep);
                        else hda_stop_playback(&h, ep);
                    }
                }
            } else if (p_kind[idx] == 2 && (pfds[idx].revents & POLLIN)) {
                uint64_t v = 0;
                (void)read(ep->pb_evfd, &v, sizeof(v));
                hda_service_dma(&h, ep);
            }
        }

        uint64_t now = monotonic_ns();
        if ((now - last_hotplug_ns) >= 1000000000ULL) {
            last_hotplug_ns = now;
            hda_refresh_hdmi_hotplug(&h);
        }
    }

    for (uint32_t i = 0; i < h.num_eps; i++) {
        struct hda_endpoint *ep = &h.eps[i];
        hda_stop_playback(&h, ep);
        hda_stop_capture(&h, ep);
        if (ep->cfd >= 0) close(ep->cfd);
        if (ep->lfd >= 0) close(ep->lfd);
        if (ep->pb_map && ep->pb_map != MAP_FAILED) munmap(ep->pb_map, ep->pb_map_len);
        if (ep->pb_memfd >= 0) close(ep->pb_memfd);
        if (ep->pb_evfd >= 0) close(ep->pb_evfd);
        if (ep->cap_map && ep->cap_map != MAP_FAILED) munmap(ep->cap_map, ep->cap_map_len);
        if (ep->cap_memfd >= 0) close(ep->cap_memfd);
        if (ep->cap_evfd >= 0) close(ep->cap_evfd);
        if (ep->sock_path[0]) (void)unlink(ep->sock_path);
        if (ep->reg_path[0])  (void)unlink(ep->reg_path);
    }
    /* Quiesce CORB/RIRB DMA and put HDA controller into reset before VFIO release (M7) */
    mmio_w8(h.mmio, HDA_REG_CORBCTL, 0);
    mmio_w8(h.mmio, HDA_REG_RIRBCTL, 0);
    mmio_w32(h.mmio, HDA_REG_INTCTL, 0);
    mmio_w32(h.mmio, HDA_REG_GCTL, 0);
    (void)syscall(SYS_LEXELL_VFIO_RELEASE, (long)h.vfio.handle, 0, 0, 0, 0, 0);
    return 0;
}

int main(int argc, char **argv) {
    const char *req_bdf = NULL;
    const char *hw_dir  = LEXAUDIO_HW_DIR;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bdf") == 0 && i + 1 < argc) req_bdf = argv[++i];
        else if (strcmp(argv[i], "--hw-dir") == 0 && i + 1 < argc) hw_dir = argv[++i];
    }

    struct sigaction sa_sig;
    memset(&sa_sig, 0, sizeof(sa_sig));
    sa_sig.sa_handler = on_sig;
    sigaction(SIGTERM, &sa_sig, NULL);
    sigaction(SIGINT, &sa_sig, NULL);
    signal(SIGPIPE, SIG_IGN);

    if (req_bdf && req_bdf[0]) {
        uint32_t bdf = 0;
        if (parse_bdf_str(req_bdf, &bdf) != 0) {
            fprintf(stderr, "[hda_drv] invalid --bdf '%s'\n", req_bdf);
            return 2;
        }
        return run_single_controller(bdf, hw_dir);
    }

    uint32_t bdfs[MAX_HDA_CONTROLLERS];
    int count = find_all_hda_pci_bdfs(bdfs, MAX_HDA_CONTROLLERS);
    if (count <= 0) {
        printf("[hda_drv] no unclaimed PCI class 0x0403 HDA controller found; exiting cleanly\n");
        return 0;
    }
    if (count == 1) {
        return run_single_controller(bdfs[0], hw_dir);
    }

    /* Multi-controller machine (e.g. AMD FCH analog HDA + Radeon .1 HDMI/DP HDA):
     * fork an isolated VFIO worker per controller so each gets its own IOMMU domain. */
    printf("[hda_drv] discovered %d PCI HDA controllers; spawning isolated workers\n", count);
    fflush(stdout);
    pid_t pids[MAX_HDA_CONTROLLERS];
    int spawned = 0;
    for (int i = 0; i < count; i++) {
        pid_t pid = fork();
        if (pid == 0) {
            _exit(run_single_controller(bdfs[i], hw_dir));
        } else if (pid > 0) {
            pids[spawned++] = pid;
        }
    }
    while (!g_stop) {
        int status = 0;
        pid_t w = waitpid(-1, &status, WNOHANG);
        if (w < 0 && errno == ECHILD) break;
        sleep_ms(100);
    }
    for (int i = 0; i < spawned; i++) (void)kill(pids[i], SIGTERM);
    for (int i = 0; i < spawned; i++) {
        int status = 0;
        (void)waitpid(pids[i], &status, 0);
    }
    return 0;
}
