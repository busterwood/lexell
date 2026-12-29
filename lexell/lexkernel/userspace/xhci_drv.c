/* userspace/xhci_drv.c
 * Ring-3 IOMMU-fenced xHCI USB 3.x Host Controller Daemon over LexVFIO.
 *
 * Supports:
 *   - Nested USB 2.0 hubs with bounded status-driven port reset/power and TT
 *     inheritance; USB 3.x hubs use the SuperSpeed hub descriptor (0x2A),
 *     SET_HUB_DEPTH, and slot-context Hub/ports fields (physical USB3 hub
 *     topologies remain less exercised than the QEMU USB2 gate).
 *   - USB boot keyboard + mouse -> /run/lexinput.sock, or keyboard -> TTY in console mode
 *     using the interrupt-IN endpoint when available (GET_REPORT fallback).
 *   - USB BOT mass storage -> /dev/sda block device via the generic 32-slot
 *     pipelined Ring-3 Resource Manager (SYS_LEXELL_FS_MOUNT with
 *     LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_RESMGR), with READ/WRITE(16),
 *     short-transfer/residue validation, reset recovery, and SYNCHRONIZE CACHE.
 *   - Multi-controller discovery with per-controller candidates; a boot-root
 *     identity in /etc/usb_root_id (GPT partition unique GUID) selects the disk
 *     that matches the booted image, refusing ambiguous/foreign disks.
 *
 * CLI: xhci_drv [ready_wr_fd [stop_rd_fd]]
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <sys/stat.h>
#include "scsi_cdb.h"
#include "lexaudio_proto.h"

static int g_diag_issues = 0;
#define DIAG_WARN(...) do { g_diag_issues++; printf(__VA_ARGS__); } while (0)
#define DIAG_FAIL(...) do { g_diag_issues++; printf(__VA_ARGS__); } while (0)

static void write_boot_diag_status(void) {
    int fd = open("/tmp/xhci_diag", O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return;
    char buf[32];
    if (g_diag_issues == 0) {
        (void)write(fd, "clean\n", 6);
    } else {
        int n = snprintf(buf, sizeof(buf), "issues=%d\n", g_diag_issues);
        if (n > 0) (void)write(fd, buf, (size_t)n);
    }
    close(fd);
}

#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_PARK             1451L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L
#define SYS_LEXELL_FS_MOUNT         1465L
#define SYS_LEXELL_FS_POLL          1466L
#define SYS_LEXELL_TTY_INJECT       1478L
#define LEXINPUT_SOCKET_PATH        "/run/lexinput.sock"

#define LXL_CQE_F_IRQ               (1U << 0)
#define CQ_RING_MASK                255U
#define XHCI_IRQ_COOKIE             0x3030ULL

#define XHCI_OP_USBCMD              0x00U
#define XHCI_OP_USBSTS              0x04U
#define XHCI_OP_DNCTRL              0x14U
#define XHCI_OP_CRCR                0x18U
#define XHCI_OP_DCBAAP              0x30U
#define XHCI_OP_CONFIG              0x38U
#define XHCI_OP_PORTSC(p)           (0x400U + ((uint32_t)((p) - 1U) * 0x10U))

#define XHCI_CMD_RS                 (1U << 0)
#define XHCI_CMD_HCRST              (1U << 1)
#define XHCI_CMD_EIE                (1U << 2)
#define XHCI_CMD_HSEIE              (1U << 3)
#define XHCI_STS_HCH                (1U << 0)
#define XHCI_STS_HSE                (1U << 2)
#define XHCI_STS_EINT               (1U << 3)
#define XHCI_STS_PCD                (1U << 4)
#define XHCI_STS_CNR                (1U << 11)
#define XHCI_STS_RW1C_ERR           (XHCI_STS_HSE | XHCI_STS_EINT | XHCI_STS_PCD)

#define XHCI_PORTSC_CCS             (1U << 0)
#define XHCI_PORTSC_PED             (1U << 1)
#define XHCI_PORTSC_PR              (1U << 4)
#define XHCI_PORTSC_SPEED_SHIFT     10
#define XHCI_PORTSC_SPEED_MASK      (0xFU << 10)
#define XHCI_PORTSC_PRC             (1U << 21)
#define XHCI_PORTSC_W1C_MASK        0x00FE0000U

#define XHCI_INTR_IMAN              0x00U
#define XHCI_INTR_IMAN_IP           (1U << 0)
#define XHCI_INTR_IMAN_IE           (1U << 1)
#define XHCI_INTR_IMOD              0x04U
#define XHCI_INTR_ERSTSZ            0x08U
#define XHCI_INTR_ERSTBA            0x10U
#define XHCI_INTR_ERDP              0x18U

#define TRB_TYPE_NORMAL             1U
#define TRB_TYPE_SETUP_STAGE        2U
#define TRB_TYPE_DATA_STAGE         3U
#define TRB_TYPE_STATUS_STAGE       4U
#define TRB_TYPE_ISOCH              5U
#define TRB_TYPE_LINK               6U
#define TRB_TYPE_ENABLE_SLOT        9U
#define TRB_TYPE_DISABLE_SLOT       10U
#define TRB_TYPE_ADDRESS_DEVICE     11U
#define TRB_TYPE_CONFIG_EP          12U
#define TRB_TYPE_EVAL_CONTEXT       13U
#define TRB_TYPE_RESET_ENDPOINT     14U
#define TRB_TYPE_STOP_ENDPOINT      15U
#define TRB_TYPE_SET_TR_DEQUEUE     16U
#define TRB_TYPE_NOOP_CMD           23U
#define TRB_TYPE_TRANSFER_EVENT     32U
#define TRB_TYPE_CMD_COMPLETION     33U

#define TRB_CC_SUCCESS              1U
#define TRB_CC_SHORT_PACKET         13U
#define TRB_CC_STALL                6U

#define XHCI_LEGACY_CONTROL_OFFSET  0x04U
#define XHCI_LEGACY_DISABLE_SMI     ((0x7U << 1) | (0xffU << 5) | (0x7U << 17))
#define XHCI_LEGACY_SMI_EVENTS      (0x7U << 29)

/* Fixed 64 KiB control layout at the start of the 512 KiB LexVFIO DMA arena */
#define DMA_OFF_DCBAA               0x0000U
#define DMA_OFF_INPUT_CTX           0x1000U
#define DMA_OFF_CMD_RING            0x2000U
#define DMA_OFF_EVENT_RING          0x2400U
#define DMA_OFF_ERST                0x2800U
#define DMA_OFF_DEV_CTX_BASE        0x3000U
#define DMA_DEV_CTX_STRIDE          0x0800U
#define DMA_OFF_TR_RING_BASE        0x9000U
#define DMA_TR_RING_STRIDE          0x0400U
#define DMA_OFF_CTRL_BUF            0xD000U
#define DMA_OFF_CBW_BUF             0xD400U
#define DMA_OFF_CSW_BUF             0xD440U
#define DMA_OFF_HID_BUF             0xD480U
#define DMA_OFF_UAC_BUF             0xD800U
#define DMA_OFF_BULK_BUF            0xE000U
#define DMA_BULK_MAX                0x2000U
#define DMA_OFF_SP_BASE             0x10000U
#define MAX_SP_SUPPORTED            112U

#define RING_TRB_COUNT              64U
#define MAX_SLOTS_SUPPORTED         12U
#define MAX_TR_RINGS                16U
#define MAX_HUBS                    8
#define MAX_HUB_PORTS               15
#define MAX_OWNED_DEVS              8

#define MSC_OP_READ                 1U
#define MSC_OP_WRITE                2U

#define LEXFS_SHM_V4_PAGES          7U
#define LEXFS_SHM_V4_SIZE           (LEXFS_SHM_V4_PAGES * 4096U)
#define LEXFS_CHAN_SLOTS            32U
#define LEXFS_PATH_SLOT_SPAN        8192U
#define LEXFS_DATA_SLOT_SPAN        65536U
#define LEXFS_DATA_MAX              65536U

#define LEXFS_MOUNT_F_RESMGR        1UL
#define LEXFS_MOUNT_F_V4            4UL
#define LEXFS_POLL_CURSOR_VALID     0x10000ULL

#ifndef BLKGETSIZE64
#define BLKGETSIZE64                0x80081272U
#endif
#ifndef BLKSSZGET
#define BLKSSZGET                   0x1268U
#endif

#define DEV_SDA_INO                 1U
#define DEV_SDA_MODE                (S_IFBLK | 0660U)

enum {
    LEXFS_OP_LOOKUP      = 1,
    LEXFS_OP_STAT        = 2,
    LEXFS_OP_OPEN_CREATE = 3,
    LEXFS_OP_READ        = 4,
    LEXFS_OP_WRITE       = 5,
    LEXFS_OP_SYNC        = 16,
    LEXFS_OP_SHUTDOWN    = 17,
    LEXFS_OP_CLOSE_INODE = 22,
    LEXFS_OP_PROC_EXIT   = 23,
    LEXFS_OP_IOCTL       = 29,
    LEXFS_OP_POLL        = 30,
};

#define XFER_TIMEOUT_MS             5000L
#define CTRL_TIMEOUT_MS             2000L
#define HUB_TIMEOUT_MS              1000L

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

struct RingCtrlPage {
    volatile uint32_t sqTail;
    volatile uint32_t needWakeup;
    volatile uint32_t defaultPipeHandle;
    uint8_t  pad0[52];
    volatile uint32_t sqHead;
    volatile uint32_t cqTail;
    uint8_t  pad1[56];
    volatile uint32_t cqHead;
    uint8_t  pad2[60];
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

struct VfioFaultInfo {
    uint64_t fault_count;
    uint64_t last_fault_addr;
    uint64_t irq_count;
    uint32_t flr_count;
    uint16_t last_fault_sid;
    uint8_t  last_fault_reason;
    uint8_t  iommu_enabled;
};

struct xhci_trb {
    uint64_t param;
    uint32_t status;
    uint32_t control;
};

struct xhci_erst_entry {
    uint64_t seg_addr;
    uint32_t seg_size;
    uint32_t rsvd;
};

struct bot_cbw {
    uint32_t dCBWSignature;
    uint32_t dCBWTag;
    uint32_t dCBWDataTransferLength;
    uint8_t  bmCBWFlags;
    uint8_t  bCBWLUN;
    uint8_t  bCBWCBLength;
    uint8_t  CBWCB[16];
} __attribute__((packed));

struct bot_csw {
    uint32_t dCSWSignature;
    uint32_t dCSWTag;
    uint32_t dCSWDataResidue;
    uint8_t  bCSWStatus;
} __attribute__((packed));

struct xhci_ring {
    volatile struct xhci_trb *trbs;
    uint64_t iova;
    uint32_t enq;
    uint32_t pcs;
    int ring_idx;
};

struct xhci_ctrl {
    struct VfioDeviceInfo info;
    struct RingCtrlPage *ring_ctrl;
    struct CqEntry *cq_ring;
    uint64_t cap_base;
    uint64_t op_base;
    uint64_t rts_base;
    uint64_t intr0_base;
    uint64_t db_base;
    uint32_t max_slots;
    uint32_t max_ports;
    uint32_t ctx_stride;
    struct xhci_ring cmd_ring;
    volatile struct xhci_trb *ev_ring;
    uint32_t ev_deq;
    uint32_t ev_ccs;
    uint32_t tr_ring_used;
    uint64_t irq_seen;
    uint64_t eint_seen;
    int fatal;
};

struct usb_dev_info {
    struct xhci_ctrl *ctrl;
    uint8_t  slot_id;
    uint8_t  root_port;      /* root hub port of this device (or its root hub ancestor) */
    uint8_t  parent_slot;    /* 0 for root-attached */
    uint8_t  parent_port;    /* port on parent hub */
    uint8_t  speed;
    uint8_t  tier;           /* number of hubs between root and this hub (0 for root-attached) */
    uint8_t  tt_hub_slot;
    uint8_t  tt_port;
    uint8_t  is_hub;
    uint8_t  hub_ports;
    uint8_t  hub_ss;
    uint8_t  tt_think;
    uint8_t  dev_protocol;
    uint8_t  mtt;
    uint8_t  io_failed;
    uint8_t  pad_dev;
    uint32_t route;
    uint16_t ep0_mps;
    struct xhci_ring ep0_ring;
    int      has_hid_kbd;
    int      has_hid_mouse;
    uint8_t  hid_iface;
    uint8_t  hid_ep_dci;
    uint16_t hid_mps;
    uint8_t  hid_interval;
    uint8_t  hid_ep_configured;
    uint64_t hid_trb_iova;
    struct xhci_ring hid_ring;
    int      has_msc;
    uint8_t  msc_iface;
    uint8_t  bulk_in_dci;
    uint8_t  bulk_out_dci;
    uint16_t bulk_in_mps;
    uint16_t bulk_out_mps;
    uint8_t  bulk_in_burst;
    uint8_t  bulk_out_burst;
    uint8_t  msc_configured;
    struct xhci_ring bulk_in_ring;
    struct xhci_ring bulk_out_ring;
    uint32_t sector_size;
    uint64_t capacity_bytes;
    uint64_t part_lba;
    uint64_t part_sectors;
    int      has_uac;
    uint8_t  uac_iface;
    uint8_t  uac_alt;
    uint8_t  uac_ep_addr;
    uint8_t  uac_ep_dci;
    uint16_t uac_mps;
    uint8_t  uac_interval;
    uint8_t  uac_configured;
    struct xhci_ring uac_ring;
};

static struct usb_dev_info g_dev_pool[MAX_OWNED_DEVS];
static int g_dev_pool_n = 0;
static struct usb_dev_info *g_kbd = NULL;
static struct usb_dev_info *g_msc = NULL;
static int g_has_kbd = 0;
static int g_has_msc = 0;
static int g_require_boot_id = 0;
static uint32_t g_scsi_tag = 1U;
static uint8_t g_prev_report[8];
static int g_stop_requested = 0;
static int g_stop_rd_fd = -1;
static uint8_t g_boot_id[16];
static int g_has_boot_id = 0;
static int g_boot_part = 2;
static int g_ambiguous_msc = 0;
static int g_duplicate_msc = 0;
static int g_msc_match_count = 0;
static struct usb_dev_info *g_mouse = NULL;
static struct usb_dev_info *g_uac = NULL;
static int g_has_uac = 0;
static int g_uac_listen_fd = -1;
static int g_uac_client_fd = -1;
static int g_uac_running = 0;
static uint8_t g_uac_pcm[16384];
static uint32_t g_uac_pcm_rd = 0;
static uint32_t g_uac_pcm_wr = 0;
static uint32_t g_uac_dma_slot = 0;
static uint64_t g_uac_next_ns = 0;
static uint8_t g_mouse_buttons;
static int g_desktop_input;
static uint8_t g_bounce[DMA_BULK_MAX];

static inline void clflush_range(const void *p, size_t len) {
    const uintptr_t start = (uintptr_t)p & ~(uintptr_t)63U;
    const uintptr_t end = (uintptr_t)p + len;
    for (uintptr_t a = start; a < end; a += 64U)
        __builtin_ia32_clflush((const void *)a);
    __sync_synchronize();
}
static inline uint8_t mmio_r8(uint64_t addr) { return *(volatile uint8_t *)(uintptr_t)addr; }
static inline uint32_t mmio_r32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static inline void mmio_w32(uint64_t addr, uint32_t v) { *(volatile uint32_t *)(uintptr_t)addr = v; }
static inline uint64_t mmio_r64(uint64_t addr) {
    /* Match Linux's lo/hi access style for xHCI 64-bit registers; some PCIe
     * root complexes do not preserve semantics for a single 8-byte MMIO TLP. */
    uint32_t lo = mmio_r32(addr);
    uint32_t hi = mmio_r32(addr + 4U);
    return (uint64_t)lo | ((uint64_t)hi << 32);
}
static inline void mmio_w64(uint64_t addr, uint64_t v) {
    mmio_w32(addr, (uint32_t)v);
    mmio_w32(addr + 4U, (uint32_t)(v >> 32));
    __sync_synchronize();
}
static inline uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static int collect_free_xhci(uint32_t *bdfs, uint16_t *sids, int max) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    size_t cap = 65536U;
    size_t used = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) { close(fd); return -1; }
    for (;;) {
        if (used + 1U >= cap) {
            size_t ncap = cap * 2U;
            if (ncap > (4U * 1024U * 1024U)) { free(buf); close(fd); return -1; }
            char *nb = (char *)realloc(buf, ncap);
            if (!nb) { free(buf); close(fd); return -1; }
            buf = nb;
            cap = ncap;
        }
        ssize_t n = read(fd, buf + used, cap - 1U - used);
        if (n < 0) { free(buf); close(fd); return -1; }
        if (n == 0) break;
        used += (size_t)n;
    }
    close(fd);
    buf[used] = '\0';
    int count = 0;
    int overflow = 0;
    int pci_lines = 0;
    int xhci_lines = 0;
    char first_line[160];
    first_line[0] = '\0';
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (*line != '\0') {
            pci_lines++;
            if (first_line[0] == '\0') (void)snprintf(first_line, sizeof(first_line), "%s", line);
        }
        if (strstr(line, "class=0x0c0330")) {
            xhci_lines++;
            if (!strstr(line, "owner=free")) {
                DIAG_WARN("[xhci_drv] WARN: xHCI not free: %s\n", line);
            } else {
                unsigned int bus = 0, dev = 0, func = 0;
                if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                    if (count < max) {
                        bdfs[count] = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                        sids[count] = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                        count++;
                    } else {
                        overflow = 1;
                    }
                } else {
                    DIAG_WARN("[xhci_drv] WARN: malformed xHCI line: %s\n", line);
                }
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    if (count == 0) {
        printf("[xhci_drv] INFO: /proc/pci lines=%d xhci_lines=%d first=%s\n",
               pci_lines, xhci_lines, first_line[0] ? first_line : "(empty)");
    }
    free(buf);
    if (overflow) return -2;
    return count;
}

static void init_ring(struct xhci_ctrl *xc, struct xhci_ring *r, uint32_t dma_off) {
    memset((void *)(uintptr_t)(xc->info.dma_va + dma_off), 0, RING_TRB_COUNT * sizeof(struct xhci_trb));
    r->trbs = (volatile struct xhci_trb *)(uintptr_t)(xc->info.dma_va + dma_off);
    r->iova = xc->info.dma_iova + dma_off;
    r->enq  = 0U;
    r->pcs  = 1U;
    r->trbs[RING_TRB_COUNT - 1U].param   = r->iova;
    r->trbs[RING_TRB_COUNT - 1U].status  = 0U;
    r->trbs[RING_TRB_COUNT - 1U].control = (TRB_TYPE_LINK << 10) | (1U << 1) | 1U;
}

static int alloc_transfer_ring(struct xhci_ctrl *xc, struct xhci_ring *r) {
    r->ring_idx = -1;
    for (uint32_t i = 0U; i < MAX_TR_RINGS; i++) {
        if ((xc->tr_ring_used & (1U << i)) == 0U) {
            xc->tr_ring_used |= (1U << i);
            uint32_t off = DMA_OFF_TR_RING_BASE + i * DMA_TR_RING_STRIDE;
            init_ring(xc, r, off);
            r->ring_idx = (int)i;
            return 0;
        }
    }
    return -1;
}

static void free_transfer_ring(struct xhci_ctrl *xc, struct xhci_ring *r) {
    if (r->ring_idx >= 0 && r->ring_idx < (int)MAX_TR_RINGS) {
        xc->tr_ring_used &= ~(1U << (uint32_t)r->ring_idx);
    }
    r->ring_idx = -1;
    r->trbs = NULL;
    r->iova = 0;
    r->enq = 0;
    r->pcs = 0;
}

static void free_device_rings(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    free_transfer_ring(xc, &dev->ep0_ring);
    free_transfer_ring(xc, &dev->bulk_in_ring);
    free_transfer_ring(xc, &dev->bulk_out_ring);
    free_transfer_ring(xc, &dev->hid_ring);
}

static uint64_t ring_push_trb(struct xhci_ring *r, uint64_t param, uint32_t status, uint32_t control_no_cycle) {
    uint32_t idx = r->enq;
    uint64_t trb_iova = r->iova + (uint64_t)idx * 16ULL;
    r->trbs[idx].param  = param;
    r->trbs[idx].status = status;
    __atomic_store_n(&r->trbs[idx].control, control_no_cycle | r->pcs, __ATOMIC_RELEASE);

    idx++;
    if (idx >= RING_TRB_COUNT - 1U) {
        r->trbs[RING_TRB_COUNT - 1U].param   = r->iova;
        r->trbs[RING_TRB_COUNT - 1U].status  = 0U;
        __atomic_store_n(&r->trbs[RING_TRB_COUNT - 1U].control,
                         (TRB_TYPE_LINK << 10) | (1U << 1) | r->pcs, __ATOMIC_RELEASE);
        idx = 0U;
        r->pcs ^= 1U;
    }
    r->enq = idx;
    return trb_iova;
}

static void ring_doorbell(struct xhci_ctrl *xc, uint32_t slot_id, uint32_t target) {
    __atomic_thread_fence(__ATOMIC_RELEASE);
    uint64_t db = xc->db_base + (uint64_t)slot_id * 4ULL;
    mmio_w32(db, target);
    (void)mmio_r32(db); /* flush posted doorbell write */
}

static struct xhci_ctrl *g_ctrls = NULL;
static int g_ctrl_count = 0;
static int g_doorbell_log = 1;

static void drain_lexring_cqs(struct xhci_ctrl *xc) {
    (void)xc;
    for (;;) {
        uint32_t tail = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = xc->ring_ctrl->cqHead;
        if (head == tail) break;
        struct CqEntry cqe = xc->cq_ring[head & CQ_RING_MASK];
        __atomic_store_n(&xc->ring_ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 && cqe.coroPtr == XHCI_IRQ_COOKIE && g_ctrls != NULL) {
            for (int i = 0; i < g_ctrl_count; i++) {
                if ((uint32_t)cqe.result == g_ctrls[i].info.handle) {
                    g_ctrls[i].irq_seen++;
                }
            }
        }
    }
}

static uint64_t mono_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000ULL + (uint64_t)ts.tv_nsec / 1000000ULL;
}

static void sleep_us(long usec) {
    struct timespec ts;
    ts.tv_sec = usec / 1000000L;
    ts.tv_nsec = (usec % 1000000L) * 1000L;
    nanosleep(&ts, NULL);
}

static int stop_requested(void) {
    if (g_stop_requested) return 1;
    if (g_stop_rd_fd < 0) return 0;
    char b = 0;
    ssize_t r = read(g_stop_rd_fd, &b, 1);
    if (r == 0 || r > 0) {
        g_stop_requested = 1;
        return 1;
    }
    return 0;
}

static int hid_dispatch_event(struct xhci_ctrl *xc, const struct xhci_trb *ev);
static void poll_hid_events_other(struct xhci_ctrl *skip);

static int wait_xhci_event(struct xhci_ctrl *xc, long timeout_ms, struct xhci_trb *ev_out) {
    uint64_t deadline = mono_ms() + (uint64_t)(timeout_ms > 0 ? timeout_ms : 1);
    for (;;) {
        for (int spin = 0; spin < 4000; spin++) {
            drain_lexring_cqs(xc);
            if (stop_requested()) return -2;
            uint32_t ctrl = __atomic_load_n(&xc->ev_ring[xc->ev_deq].control, __ATOMIC_ACQUIRE);
            if ((ctrl & 1U) == xc->ev_ccs) {
                ev_out->param   = xc->ev_ring[xc->ev_deq].param;
                ev_out->status  = xc->ev_ring[xc->ev_deq].status;
                ev_out->control = ctrl;
                xc->ev_deq++;
                if (xc->ev_deq >= RING_TRB_COUNT) {
                    xc->ev_deq = 0U;
                    xc->ev_ccs ^= 1U;
                }
                uint32_t sts = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
                if ((sts & XHCI_STS_EINT) != 0) {
                    xc->eint_seen++;
                    mmio_w32(xc->op_base + XHCI_OP_USBSTS, XHCI_STS_EINT);
                }
                uint64_t new_erdp = xc->info.dma_iova + DMA_OFF_EVENT_RING + (uint64_t)xc->ev_deq * 16ULL;
                mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, new_erdp | (1ULL << 3));
                uint32_t iman = mmio_r32(xc->intr0_base + XHCI_INTR_IMAN);
                mmio_w32(xc->intr0_base + XHCI_INTR_IMAN,
                         iman | XHCI_INTR_IMAN_IP | XHCI_INTR_IMAN_IE);
                if (hid_dispatch_event(xc, ev_out)) continue;
                return 0;
            }
            if ((spin & 1023) == 0) poll_hid_events_other(xc);
            __builtin_ia32_pause();
        }
        if (mono_ms() >= deadline) return -1;
        sleep_us(200);
    }
}

static int xhci_run_cmd(struct xhci_ctrl *xc, uint64_t param, uint32_t status, uint32_t control,
                        int require_irq_cqe, struct xhci_trb *ev_out) {
    if (xc->fatal) return -1;
    uint64_t cmd_iova = ring_push_trb(&xc->cmd_ring, param, status, control);
    __sync_synchronize();
    clflush_range((const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CMD_RING),
                  RING_TRB_COUNT * sizeof(struct xhci_trb));
    clflush_range((const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_EVENT_RING),
                  RING_TRB_COUNT * sizeof(struct xhci_trb));
    ring_doorbell(xc, 0U, 0U);
    if (g_doorbell_log) {
        g_doorbell_log = 0;
        printf("[xhci_drv] doorbell db_off=%llx sts=%x crcr=%llx\n",
               (unsigned long long)(xc->db_base - xc->cap_base),
               mmio_r32(xc->op_base + XHCI_OP_USBSTS),
               (unsigned long long)mmio_r64(xc->op_base + XHCI_OP_CRCR));
    }
    uint64_t deadline = mono_ms() + (uint64_t)XFER_TIMEOUT_MS;
    for (;;) {
        long remain = (long)(deadline > mono_ms() ? deadline - mono_ms() : 1);
        if (wait_xhci_event(xc, remain, ev_out) != 0) {
            xc->fatal = 1;
            return -1;
        }
        uint32_t ev_type = (ev_out->control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_CMD_COMPLETION) {
            if (ev_out->param != cmd_iova) continue; /* stale/delayed completion */
            uint32_t cc = (ev_out->status >> 24) & 0xffU;
            if (cc != TRB_CC_SUCCESS) return -1;
            if (require_irq_cqe && xc->irq_seen == 0 && xc->eint_seen == 0) return -1;
            return 0;
        }
    }
}

static int disable_slot(struct xhci_ctrl *xc, uint8_t slot_id) {
    if (slot_id == 0U) return 0;
    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U,
                     ((uint32_t)slot_id << 24) | (TRB_TYPE_DISABLE_SLOT << 10),
                     0, &ev) != 0) {
        // Hardware may still own this slot/rings; fail closed and never reuse.
        xc->fatal = 1;
        return -1;
    }
    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    dcbaa[slot_id] = 0ULL;
    return 0;
}

static void release_device_slot(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    int ok = 1;
    if (dev->slot_id != 0U) {
        ok = (disable_slot(xc, dev->slot_id) == 0);
    }
    if (ok) free_device_rings(xc, dev);
    dev->slot_id = 0U;
    dev->ctrl = NULL;
}

/* HCSPARAMS2: Max Scratchpad Buffers Lo is bits 31:27, Hi is 25:21.
 * Bit 26 is Scratchpad Restore, not part of the count. */
static uint32_t scratchpad_count(uint32_t hcs2) {
    return (hcs2 >> 27) | (((hcs2 >> 21) & 31U) << 5);
}

/* Historical decoding used before the HCSPARAMS2 field order was corrected.
 * Keep it only to over-provision the pointer array on unknown firmware. */
static uint32_t scratchpad_count_legacy(uint32_t hcs2) {
    return ((hcs2 >> 21) & 31U) | (((hcs2 >> 27) & 31U) << 5);
}

/* Scratchpad buffers live in the enlarged VFIO DMA arena after the fixed
 * control/ring/context region (64 KiB). The pointer array fits in page 0
 * after the DCBAA. All addresses consumed by the controller are IOVAs. */
#define DMA_OFF_SP_ARRAY 0x800U
#define SP_PAGE_BYTES 4096U
_Static_assert((MAX_SLOTS_SUPPORTED + 1) * sizeof(uint64_t) <= DMA_OFF_SP_ARRAY,
               "DCBAA overlaps scratchpad array");
_Static_assert(DMA_OFF_SP_ARRAY + MAX_SP_SUPPORTED * sizeof(uint64_t) <= DMA_OFF_INPUT_CTX,
               "scratchpad array overlaps input context");
_Static_assert(DMA_OFF_BULK_BUF + DMA_BULK_MAX <= DMA_OFF_SP_BASE,
               "scratchpads overlap fixed DMA buffers");
_Static_assert(DMA_OFF_SP_BASE % SP_PAGE_BYTES == 0, "scratchpad alignment");

static int setup_scratchpads(struct xhci_ctrl *xc, uint32_t count, uint32_t pages) {
    if (!count) return 0;
    const uint32_t capacity = xc->info.dma_size > DMA_OFF_SP_BASE
        ? (xc->info.dma_size - DMA_OFF_SP_BASE) / SP_PAGE_BYTES : 0U;
    if (!(pages & 1U) || count > capacity || count > MAX_SP_SUPPORTED ||
        (xc->info.dma_iova & (SP_PAGE_BYTES - 1U)) ||
        (xc->info.dma_va & (SP_PAGE_BYTES - 1U))) {
        DIAG_WARN("[xhci_drv] WARN: scratchpads=%u capacity=%u PAGESIZE=0x%x dma=%u\n",
               count, capacity, pages, xc->info.dma_size);
        return -1;
    }
    volatile uint64_t *array = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_SP_ARRAY);
    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    for (uint32_t i = 0; i < count; i++)
        array[i] = xc->info.dma_iova + DMA_OFF_SP_BASE + i * SP_PAGE_BYTES;
    dcbaa[0] = xc->info.dma_iova + DMA_OFF_SP_ARRAY;
    printf("[xhci_drv] scratchpads=%u page=4096 slots=%u\n", count, xc->max_slots);
    return 0;
}

static void xhci_legacy_handoff(struct xhci_ctrl *xc, uint32_t hccparams1, uint64_t barMap) {
    uint32_t xecp = (hccparams1 >> 16) & 0xffffU;
    if (xecp == 0U) {
        printf("[xhci_drv] legacy=none\n");
        return;
    }
    uint64_t end = xc->cap_base + barMap;
    uint64_t p = xc->cap_base + (uint64_t)xecp * 4ULL;
    for (int i = 0; i < 64; i++) {
        if (p + 8ULL > end) break;
        uint32_t v = mmio_r32(p);
        uint32_t id = v & 0xffU;
        uint32_t next = (v >> 8) & 0xffU;
        if (id == 0U) break;
        if (id == 1U) {
            uint32_t ctlsts = mmio_r32(p + 4ULL);
            printf("[xhci_drv] legacy usblegsup=%08x ctlsts=%08x\n", v, ctlsts);
            if ((v & (1U << 24)) == 0U) {
                mmio_w32(p, v | (1U << 24));
                uint64_t deadline = mono_ms() + 100ULL;
                while ((mmio_r32(p) & (1U << 16)) != 0U && mono_ms() < deadline) {
                    sleep_us(100);
                }
            }
            uint32_t after = mmio_r32(p);
            uint32_t ctl = mmio_r32(p + XHCI_LEGACY_CONTROL_OFFSET);
            ctl &= XHCI_LEGACY_DISABLE_SMI;
            ctl |= XHCI_LEGACY_SMI_EVENTS;
            mmio_w32(p + XHCI_LEGACY_CONTROL_OFFSET, ctl);
            uint32_t ctl_after = mmio_r32(p + XHCI_LEGACY_CONTROL_OFFSET);
            printf("[xhci_drv] legacy bios=%u os=%u ctlsts=%08x->%08x\n",
                   (after >> 16) & 1U, (after >> 24) & 1U, ctlsts, ctl_after);
            if ((after & (1U << 16)) != 0U) {
                DIAG_WARN("[xhci_drv] WARN: BIOS still owns xHCI usblegsup=%08x\n", after);
            }
            return;
        }
        if (next == 0U) break;
        p += (uint64_t)next * 4ULL;
    }
    printf("[xhci_drv] legacy=none\n");
}

static void print_wrapped(const char *prefix, const char *text) {
    size_t col = 13U + strlen(prefix);
    printf("[xhci_drv] %s", prefix);
    const char *p = text;
    while (p && *p) {
        while (*p == ' ') p++;
        if (*p == '\0') break;
        const char *start = p;
        while (*p && *p != ' ') p++;
        size_t len = (size_t)(p - start);
        if (col + 1U + len > 86U) {
            printf("\n[xhci_drv] %s ", prefix);
            col = 14U + strlen(prefix);
        } else {
            putchar(' ');
            col++;
        }
        fwrite(start, 1U, len, stdout);
        col += len;
    }
    putchar('\n');
}

static void print_pci_state(const char *tag) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return;
    size_t cap = 65536U;
    char *buf = (char *)malloc(cap);
    if (!buf) { close(fd); return; }
    size_t used = 0;
    while (used + 1U < cap) {
        ssize_t n = read(fd, buf + used, cap - 1U - used);
        if (n <= 0) break;
        used += (size_t)n;
    }
    close(fd);
    buf[used] = '\0';
    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x0c0330") && strstr(line, "owner=vfio"))
            print_wrapped(tag, line);
        line = nl ? (nl + 1) : NULL;
    }
    free(buf);
}

static void print_vfio_faults(const char *tag) {
    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi) != 0) {
        printf("[xhci_drv] %s poll_faults rc failed errno=%d\n", tag, errno);
        return;
    }
    printf("[xhci_drv] %s iommu_faults=%llu sid=%04x reason=%u addr=%llx\n", tag,
           (unsigned long long)fi.fault_count, fi.last_fault_sid, fi.last_fault_reason,
           (unsigned long long)fi.last_fault_addr);
}

static int xhci_hw_init(struct xhci_ctrl *xc) {
    uint64_t cap = xc->info.bar0_va;
    uint64_t barMap = xc->info.bar0_mapped;
    if (xc->info.dma_size < 0x10000U || barMap < 0x40ULL) {
        DIAG_WARN("[xhci_drv] WARN: controller DMA/BAR window too small (dma=%u bar=%llu)\n",
               xc->info.dma_size, (unsigned long long)barMap);
        return -1;
    }
    uint8_t caplen = mmio_r8(cap + 0x00ULL);
    uint32_t hcsparams1 = mmio_r32(cap + 0x04ULL);
    uint32_t hcsparams2 = mmio_r32(cap + 0x08ULL);
    uint32_t hccparams1 = mmio_r32(cap + 0x10ULL);
    uint32_t dboff = mmio_r32(cap + 0x14ULL) & ~0x3U;
    uint32_t rtsoff = mmio_r32(cap + 0x18ULL) & ~0x1fU;

    uint32_t scratchpads = scratchpad_count(hcsparams2);
    uint32_t scratchpadsLegacy = scratchpad_count_legacy(hcsparams2);
    uint32_t max_slots = hcsparams1 & 0xffU;
    uint32_t max_ports = (hcsparams1 >> 24) & 0xffU;
    if (caplen < 0x1cU || (uint64_t)caplen > barMap || max_slots == 0U || max_ports == 0U) {
        DIAG_WARN("[xhci_drv] WARN: invalid capability header (caplen=%u slots=%u ports=%u)\n",
               caplen, max_slots, max_ports);
        return -1;
    }
    uint64_t opEnd = (uint64_t)caplen + 0x400ULL + (uint64_t)max_ports * 0x10ULL;
    uint32_t dbSlots = max_slots < MAX_SLOTS_SUPPORTED ? max_slots : MAX_SLOTS_SUPPORTED;
    uint64_t dbEnd = (uint64_t)dboff + (uint64_t)(dbSlots + 1U) * 4ULL;
    uint64_t rtEnd = (uint64_t)rtsoff + 0x20ULL + 0x20ULL;
    if (opEnd > barMap || dbEnd > barMap || rtEnd > barMap) {
        DIAG_WARN("[xhci_drv] WARN: controller register offsets exceed mapped BAR (op=%llu db=%llu rt=%llu bar=%llu)\n",
               (unsigned long long)opEnd, (unsigned long long)dbEnd,
               (unsigned long long)rtEnd, (unsigned long long)barMap);
        return -1;
    }

    xc->cap_base   = cap;
    xc->op_base    = cap + caplen;
    xc->db_base    = cap + dboff;
    xc->rts_base   = cap + rtsoff;
    xc->intr0_base = xc->rts_base + 0x20ULL;
    xc->max_slots  = dbSlots;
    xc->max_ports  = max_ports;
    xc->ctx_stride = ((hccparams1 >> 2) & 1U) ? 64U : 32U;
    xc->tr_ring_used = 0U;
    xc->irq_seen = 0ULL;
    xc->eint_seen = 0ULL;

    printf("[xhci_drv] caps caplen=%u slots=%u ports=%u hcs2=%08x sp=%u/%u\n",
           caplen, max_slots, max_ports, hcsparams2, scratchpads, scratchpadsLegacy);
    printf("[xhci_drv] layout bar=%llx dboff=%x rtsoff=%x hcc1=%08x\n",
           (unsigned long long)barMap, dboff, rtsoff, hccparams1);
    xhci_legacy_handoff(xc, hccparams1, barMap);

    uint32_t cmd = mmio_r32(xc->op_base + XHCI_OP_USBCMD);
    mmio_w32(xc->op_base + XHCI_OP_USBCMD, cmd & ~XHCI_CMD_RS);
    uint64_t deadline = mono_ms() + 100ULL;
    int halted = 0;
    while (mono_ms() < deadline) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) { halted = 1; break; }
        __builtin_ia32_pause();
    }
    if (!halted) {
        DIAG_WARN("[xhci_drv] WARN: halt timeout cmd=%08x sts=%08x\n",
               mmio_r32(xc->op_base + XHCI_OP_USBCMD),
               mmio_r32(xc->op_base + XHCI_OP_USBSTS));
        return -1;
    }

    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_HCRST);
    /* Intel PCH xHCI needs a short no-MMIO delay after asserting HCRST. */
    sleep_us(1000);
    deadline = mono_ms() + 1000ULL;
    int ready = 0;
    while (mono_ms() < deadline) {
        uint32_t c = mmio_r32(xc->op_base + XHCI_OP_USBCMD);
        uint32_t s = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
        if ((c & XHCI_CMD_HCRST) == 0U && (s & XHCI_STS_CNR) == 0U) {
            ready = 1;
            break;
        }
        sleep_us(100);
    }
    if (!ready) {
        DIAG_WARN("[xhci_drv] WARN: reset timeout cmd=%08x sts=%08x\n",
               mmio_r32(xc->op_base + XHCI_OP_USBCMD),
               mmio_r32(xc->op_base + XHCI_OP_USBSTS));
        return -1;
    }
    mmio_w32(xc->op_base + XHCI_OP_USBSTS, XHCI_STS_RW1C_ERR);
    printf("[xhci_drv] post_reset cmd=%08x sts=%08x\n",
           mmio_r32(xc->op_base + XHCI_OP_USBCMD),
           mmio_r32(xc->op_base + XHCI_OP_USBSTS));

    uint32_t pagesize = mmio_r32(xc->op_base + 0x08U);
    memset((void *)(uintptr_t)xc->info.dma_va, 0, xc->info.dma_size);
    uint32_t spAlloc = scratchpads > scratchpadsLegacy ? scratchpads : scratchpadsLegacy;
    if (setup_scratchpads(xc, spAlloc, pagesize) != 0) return -1;
    mmio_w32(xc->op_base + XHCI_OP_CONFIG, xc->max_slots);
    mmio_w32(xc->op_base + XHCI_OP_DNCTRL, 0U);
    init_ring(xc, &xc->cmd_ring, DMA_OFF_CMD_RING);
    mmio_w64(xc->op_base + XHCI_OP_CRCR, (xc->info.dma_iova + DMA_OFF_CMD_RING) | 1ULL);
    mmio_w64(xc->op_base + XHCI_OP_DCBAAP, xc->info.dma_iova + DMA_OFF_DCBAA);
    __sync_synchronize();
    uint32_t cfg_rb = mmio_r32(xc->op_base + XHCI_OP_CONFIG);
    uint64_t dcbaa_rb = mmio_r64(xc->op_base + XHCI_OP_DCBAAP);
    uint64_t crcr_rb = mmio_r64(xc->op_base + XHCI_OP_CRCR);

    xc->ev_ring = (volatile struct xhci_trb *)(uintptr_t)(xc->info.dma_va + DMA_OFF_EVENT_RING);
    xc->ev_deq  = 0U;
    xc->ev_ccs  = 1U;
    volatile struct xhci_erst_entry *erst =
        (volatile struct xhci_erst_entry *)(uintptr_t)(xc->info.dma_va + DMA_OFF_ERST);
    erst[0].seg_addr = xc->info.dma_iova + DMA_OFF_EVENT_RING;
    erst[0].seg_size = RING_TRB_COUNT;
    erst[0].rsvd     = 0U;
    __sync_synchronize();

    mmio_w32(xc->intr0_base + XHCI_INTR_IMOD, 0U);
    mmio_w32(xc->intr0_base + XHCI_INTR_ERSTSZ, 1U);
    mmio_w64(xc->intr0_base + XHCI_INTR_ERSTBA, xc->info.dma_iova + DMA_OFF_ERST);
    mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, xc->info.dma_iova + DMA_OFF_EVENT_RING);
    uint32_t iman_init = mmio_r32(xc->intr0_base + XHCI_INTR_IMAN);
    mmio_w32(xc->intr0_base + XHCI_INTR_IMAN, iman_init | XHCI_INTR_IMAN_IE);
    __sync_synchronize();
    clflush_range((const void *)(uintptr_t)xc->info.dma_va, 0x3000U);
    printf("[xhci_drv] rings cfg=%x dcbaap=%llx crcr=%llx\n",
           cfg_rb, (unsigned long long)dcbaa_rb, (unsigned long long)crcr_rb);
    printf("[xhci_drv] regs erstsz=%x sts=%x iman=%x\n",
           mmio_r32(xc->intr0_base + XHCI_INTR_ERSTSZ),
           mmio_r32(xc->op_base + XHCI_OP_USBSTS),
           mmio_r32(xc->intr0_base + XHCI_INTR_IMAN));
    printf("[xhci_drv] intr erstba=%llx erdp=%llx\n",
           (unsigned long long)mmio_r64(xc->intr0_base + XHCI_INTR_ERSTBA),
           (unsigned long long)mmio_r64(xc->intr0_base + XHCI_INTR_ERDP));
    printf("[xhci_drv] erst0=%llx segs=%x\n",
           (unsigned long long)erst[0].seg_addr, erst[0].seg_size);

    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_RS | XHCI_CMD_EIE);
    uint64_t t0 = mono_ms();
    int running = 0;
    int preFail = 0;
    for (;;) {
        uint32_t sts = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
        uint64_t elapsed = mono_ms() - t0;
        if ((sts & XHCI_STS_HSE) != 0U) {
            DIAG_WARN("[xhci_drv] WARN: HSE before doorbell sts=%x ms=%llu\n",
                   sts, (unsigned long long)elapsed);
            print_vfio_faults("pre-doorbell");
            preFail = 1;
            break;
        }
        if ((sts & XHCI_STS_HCH) == 0U) {
            running = 1;
            if (elapsed >= 100ULL) break;
        } else if (running) {
            DIAG_WARN("[xhci_drv] WARN: controller stopped sts=%x ms=%llu\n",
                   sts, (unsigned long long)elapsed);
            print_vfio_faults("stopped");
            preFail = 1;
            break;
        } else if (elapsed >= 1000ULL) {
            break;
        }
        sleep_us(200);
    }
    if (preFail) return -1;
    if (!running) {
        DIAG_WARN("[xhci_drv] WARN: start timeout sts=%x\n", mmio_r32(xc->op_base + XHCI_OP_USBSTS));
        print_vfio_faults("start-timeout");
        return -1;
    }
    printf("[xhci_drv] running sts=%x\n", mmio_r32(xc->op_base + XHCI_OP_USBSTS));

    /* Drain any pending shared-ring CQEs instead of discarding them (another
     * already-initialized controller may own earlier notifications). */
    for (int d = 0; d < 1024; d++) {
        uint32_t tail = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = xc->ring_ctrl->cqHead;
        if (head == tail) break;
        drain_lexring_cqs(xc);
    }

    struct xhci_trb ev = {0};
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_NOOP_CMD << 10),
                     xc->info.has_msix ? 1 : 0, &ev) != 0) {
        DIAG_WARN("[xhci_drv] WARN: NOOP handshake failed\n");
        printf("[xhci_drv] handle=0x%x irq_seen=%llu eint=%llu\n",
               xc->info.handle, (unsigned long long)xc->irq_seen,
               (unsigned long long)xc->eint_seen);
        printf("[xhci_drv] sts=%x crcr=%llx dcbaap=%llx\n",
               mmio_r32(xc->op_base + XHCI_OP_USBSTS),
               (unsigned long long)mmio_r64(xc->op_base + XHCI_OP_CRCR),
               (unsigned long long)mmio_r64(xc->op_base + XHCI_OP_DCBAAP));
        printf("[xhci_drv] event=%x cc=%u cmd_iova=%llx\n",
               ev.control, ev.status >> 24, (unsigned long long)xc->info.dma_iova + DMA_OFF_CMD_RING);
        if (xc->ev_ring != NULL) {
            clflush_range((const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_EVENT_RING),
                          RING_TRB_COUNT * sizeof(struct xhci_trb));
            printf("[xhci_drv] ev0=%llx/%x/%x iman=%x erdp=%llx\n",
                   (unsigned long long)xc->ev_ring[0].param, xc->ev_ring[0].status,
                   xc->ev_ring[0].control, mmio_r32(xc->intr0_base + XHCI_INTR_IMAN),
                   (unsigned long long)mmio_r64(xc->intr0_base + XHCI_INTR_ERDP));
            printf("[xhci_drv] ev1=%llx/%x/%x cmd0=%llx/%x/%x\n",
                   (unsigned long long)xc->ev_ring[1].param, xc->ev_ring[1].status,
                   xc->ev_ring[1].control,
                   (unsigned long long)xc->cmd_ring.trbs[0].param, xc->cmd_ring.trbs[0].status,
                   xc->cmd_ring.trbs[0].control);
        }
        print_pci_state("pci-fail");
        print_vfio_faults("noop");
        return -1;
    }
    return 0;
}

static int xhci_wait_xfer_event(struct xhci_ctrl *xc, uint8_t slot_id, uint8_t ep_dci,
                                uint64_t expected_trb, uint32_t req_len, long timeout_ms,
                                uint32_t *actual_out, uint32_t *cc_out) {
    struct xhci_trb ev;
    uint64_t deadline = mono_ms() + (uint64_t)(timeout_ms > 0 ? timeout_ms : 1);
    for (;;) {
        long remain = (long)(deadline > mono_ms() ? deadline - mono_ms() : 1);
        if (wait_xhci_event(xc, remain, &ev) != 0) return -1;
        uint32_t ev_type = (ev.control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_TRANSFER_EVENT) {
            uint8_t ev_slot = (uint8_t)((ev.control >> 24) & 0xffU);
            uint8_t ev_ep   = (uint8_t)((ev.control >> 16) & 0x1fU);
            uint32_t cc     = (ev.status >> 24) & 0xffU;
            uint32_t resid  = ev.status & 0x00ffffffU;
            if (ev_slot == slot_id && ev_ep == ep_dci && ev.param == expected_trb) {
                if (cc_out) *cc_out = cc;
                if (actual_out) *actual_out = (resid <= req_len) ? (req_len - resid) : 0U;
                return (cc == TRB_CC_SUCCESS || cc == TRB_CC_SHORT_PACKET) ? 0 : -1;
            }
        }
    }
}

/* Wait for a control transfer's final status-stage completion, consuming any
 * data-stage short-packet event first. Returns the IN data byte count in
 * data_actual_out. */
static int xhci_wait_control_complete(struct xhci_ctrl *xc, uint8_t slot_id,
                                      uint64_t expected_status_trb,
                                      uint32_t wLength, uint32_t *data_actual_out) {
    struct xhci_trb ev;
    uint64_t deadline = mono_ms() + (uint64_t)CTRL_TIMEOUT_MS;
    int saw_short = 0;
    uint32_t data_actual = wLength;
    for (;;) {
        long remain = (long)(deadline > mono_ms() ? deadline - mono_ms() : 1);
        if (wait_xhci_event(xc, remain, &ev) != 0) return -1;
        uint32_t ev_type = (ev.control >> 10) & 0x3fU;
        if (ev_type != TRB_TYPE_TRANSFER_EVENT) continue;
        uint8_t ev_slot = (uint8_t)((ev.control >> 24) & 0xffU);
        uint8_t ev_ep   = (uint8_t)((ev.control >> 16) & 0x1fU);
        uint32_t cc     = (ev.status >> 24) & 0xffU;
        uint32_t resid  = ev.status & 0x00ffffffU;
        if (ev_slot != slot_id || ev_ep != 1U) continue;
        if (cc == TRB_CC_SHORT_PACKET) {
            if (saw_short) continue;
            saw_short = 1;
            data_actual = (resid <= wLength) ? (wLength - resid) : 0U;
            continue;
        }
        if (cc == TRB_CC_SUCCESS) {
            if (ev.param != expected_status_trb) continue;
            if (data_actual_out) *data_actual_out = saw_short ? data_actual : wLength;
            return 0;
        }
        return -1;
    }
}

static int usb_control_xfer_ex(struct xhci_ctrl *xc, struct usb_dev_info *dev,
                               uint8_t bmRequestType, uint8_t bRequest,
                               uint16_t wValue, uint16_t wIndex, uint16_t wLength, void *data_buf,
                               uint32_t *actual_out) {
    if (xc->fatal) return -1;
    uint64_t setup_pkt =
        (uint64_t)bmRequestType | ((uint64_t)bRequest << 8) |
        ((uint64_t)wValue << 16) | ((uint64_t)wIndex << 32) | ((uint64_t)wLength << 48);
    int is_in = (bmRequestType & 0x80U) != 0;
    uint32_t trt = (wLength == 0U) ? 0U : (is_in ? 3U : 2U);

    if (wLength > 0U && !is_in && data_buf != NULL) {
        memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), data_buf, wLength);
    }
    if (wLength > 0U && is_in) {
        memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), 0, wLength);
    }

    (void)ring_push_trb(&dev->ep0_ring, setup_pkt, 8U,
                  (TRB_TYPE_SETUP_STAGE << 10) | (1U << 6) | (trt << 16));
    if (wLength > 0U) {
        (void)ring_push_trb(&dev->ep0_ring, xc->info.dma_iova + DMA_OFF_CTRL_BUF, wLength,
                      (TRB_TYPE_DATA_STAGE << 10) | (is_in ? ((1U << 16) | (1U << 2)) : 0U));
    }
    uint32_t status_dir = (wLength > 0U && is_in) ? 0U : (1U << 16);
    uint64_t status_trb = ring_push_trb(&dev->ep0_ring, 0ULL, 0U, (TRB_TYPE_STATUS_STAGE << 10) | (1U << 5) | status_dir);
    ring_doorbell(xc, dev->slot_id, 1U);

    uint32_t actual = 0U;
    if (xhci_wait_control_complete(xc, dev->slot_id, status_trb, wLength, &actual) != 0) return -1;
    if (wLength > 0U && is_in && data_buf != NULL) {
        uint32_t copyLen = actual < wLength ? actual : wLength;
        memcpy(data_buf, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), copyLen);
    }
    if (actual_out) *actual_out = actual;
    return 0;
}

static int usb_control_xfer(struct xhci_ctrl *xc, struct usb_dev_info *dev,
                            uint8_t bmRequestType, uint8_t bRequest,
                            uint16_t wValue, uint16_t wIndex, uint16_t wLength, void *data_buf) {
    return usb_control_xfer_ex(xc, dev, bmRequestType, bRequest, wValue, wIndex, wLength, data_buf, NULL);
}

static inline uint32_t *input_ctx_dw(struct xhci_ctrl *xc, uint32_t ctx_idx) {
    return (uint32_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX + (uint64_t)ctx_idx * xc->ctx_stride);
}

static void write_slot_ctx_ex(uint32_t *dw, const struct usb_dev_info *dev, uint8_t ctx_entries) {
    uint32_t hubBit = dev->is_hub ? (1U << 26) : 0U;
    uint32_t mttBit = (dev->is_hub && dev->mtt) ? (1U << 25) : 0U;
    uint32_t ports = dev->is_hub ? ((uint32_t)(dev->hub_ports & 0xffU) << 24) : 0U;
    uint32_t think = dev->is_hub ? ((uint32_t)(dev->tt_think & 3U) << 16) : 0U;
    dw[0] = ((uint32_t)ctx_entries << 27) | hubBit | mttBit | ((uint32_t)(dev->speed & 0xfU) << 20) |
            (dev->route & 0xfffffU);
    dw[1] = ports | ((uint32_t)(dev->root_port & 0xffU) << 16);
    dw[2] = ((uint32_t)dev->tt_port << 8) | (uint32_t)dev->tt_hub_slot | think;
    dw[3] = 0U;
}

static uint8_t dev_max_dci(const struct usb_dev_info *dev) {
    uint8_t m = 1U;
    if (dev->hid_ep_configured && dev->hid_ep_dci > m) m = dev->hid_ep_dci;
    if (dev->uac_configured && dev->uac_ep_dci > m) m = dev->uac_ep_dci;
    if (dev->msc_configured) {
        if (dev->bulk_in_dci > m) m = dev->bulk_in_dci;
        if (dev->bulk_out_dci > m) m = dev->bulk_out_dci;
    }
    return m;
}

static void write_ep_ctx(uint32_t *dw, uint8_t ep_type, uint16_t mps, uint8_t max_burst,
                         uint64_t tr_ring_iova, uint16_t avg_trb_len) {
    dw[0] = 0U;
    dw[1] = ((uint32_t)mps << 16) | ((uint32_t)max_burst << 8) | ((uint32_t)ep_type << 3) | (3U << 1);
    dw[2] = (uint32_t)(tr_ring_iova | 1ULL);
    dw[3] = (uint32_t)(tr_ring_iova >> 32);
    dw[4] = (uint32_t)avg_trb_len;
}

static int update_slot_context(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = 0x1U; /* add slot context */
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), dev, 1U);
    struct xhci_trb ev;
    return xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                        ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev);
}

static uint32_t make_child_route(const struct usb_dev_info *hub, uint8_t port) {
    /* Route String nibbles: first downstream tier in bits [3:0]; tier is
     * validated 0..4 (five nibbles) by the caller. */
    uint32_t shift = (uint32_t)hub->tier * 4U;
    return hub->route | (((uint32_t)(port & 0xfU)) << shift);
}

static int hub_set_feature(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint16_t feature, uint16_t port) {
    return usb_control_xfer(xc, hub, 0x23U, 0x03U, feature, port, 0U, NULL);
}
static int hub_clear_feature(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint16_t feature, uint16_t port) {
    return usb_control_xfer(xc, hub, 0x23U, 0x01U, feature, port, 0U, NULL);
}
static int hub_port_status(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint16_t port,
                           uint16_t *status_out, uint16_t *change_out) {
    uint8_t buf[4];
    memset(buf, 0, sizeof(buf));
    if (usb_control_xfer(xc, hub, 0xA3U, 0x00U, 0U, port, 4U, buf) != 0) return -1;
    *status_out = (uint16_t)buf[0] | ((uint16_t)buf[1] << 8);
    *change_out = (uint16_t)buf[2] | ((uint16_t)buf[3] << 8);
    return 0;
}

static int address_usb_device(
    struct xhci_ctrl *xc,
    uint8_t speed,
    uint8_t root_port,
    uint8_t parent_slot,
    uint8_t parent_port,
    uint8_t tier,
    uint32_t route,
    uint8_t tt_hub_slot,
    uint8_t tt_port,
    uint8_t tt_think,
    struct usb_dev_info *out_dev
) {
    uint16_t ep0_mps = (speed == 3U) ? 64U : ((speed >= 4U) ? 512U : 8U);
    memset(out_dev, 0, sizeof(*out_dev));
    out_dev->ep0_ring.ring_idx = -1;
    out_dev->bulk_in_ring.ring_idx = -1;
    out_dev->bulk_out_ring.ring_idx = -1;
    out_dev->hid_ring.ring_idx = -1;
    out_dev->uac_ring.ring_idx = -1;
    out_dev->ctrl = xc;
    out_dev->root_port = root_port;
    out_dev->parent_slot = parent_slot;
    out_dev->parent_port = parent_port;
    out_dev->speed = speed;
    out_dev->tier = tier;
    out_dev->route = route & 0xfffffU;
    out_dev->tt_hub_slot = tt_hub_slot;
    out_dev->tt_port = tt_port;
    out_dev->tt_think = tt_think;
    out_dev->ep0_mps = ep0_mps;
    if (tier > 5U) return -1;

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_ENABLE_SLOT << 10), 0, &ev) != 0) return -1;
    uint8_t slot_id = (uint8_t)((ev.control >> 24) & 0xffU);
    if (slot_id == 0U) return -1;
    if (slot_id > xc->max_slots) {
        disable_slot(xc, slot_id);
        return -1;
    }
    out_dev->slot_id = slot_id;

    if (alloc_transfer_ring(xc, &out_dev->ep0_ring) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }

    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    dcbaa[slot_id] = xc->info.dma_iova + DMA_OFF_DEV_CTX_BASE + (uint64_t)(slot_id - 1U) * DMA_DEV_CTX_STRIDE;

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = 0x3U;
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), out_dev, 1U);
    write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)slot_id << 24) | (TRB_TYPE_ADDRESS_DEVICE << 10), 0, &ev) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }

    uint8_t dev_desc[18];
    memset(dev_desc, 0, sizeof(dev_desc));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 8U, dev_desc) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }
    if (speed == 1U && dev_desc[7] != 0U && dev_desc[7] != ep0_mps) {
        ep0_mps = dev_desc[7];
        out_dev->ep0_mps = ep0_mps;
        memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
        input_ctx_dw(xc, 0U)[1] = 0x2U;
        write_slot_ctx_ex(input_ctx_dw(xc, 1U), out_dev, 1U);
        write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
        if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                         ((uint32_t)slot_id << 24) | (TRB_TYPE_EVAL_CONTEXT << 10), 0, &ev) != 0) {
            release_device_slot(xc, out_dev);
            return -1;
        }
    }
    memset(dev_desc, 0, sizeof(dev_desc));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 18U, dev_desc) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }
    out_dev->dev_protocol = dev_desc[6];
    out_dev->mtt = (speed == 3U && dev_desc[6] == 2U) ? 1U : 0U;

    uint8_t cfg_hdr[9];
    memset(cfg_hdr, 0, sizeof(cfg_hdr));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, 9U, cfg_hdr) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }
    uint16_t total_len = (uint16_t)cfg_hdr[2] | ((uint16_t)cfg_hdr[3] << 8);
    uint8_t cfg_val = cfg_hdr[5];
    if (total_len > 1024U) total_len = 1024U;
    uint8_t cfg_buf[1024];
    memset(cfg_buf, 0, sizeof(cfg_buf));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, total_len, cfg_buf) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }

    if (dev_desc[4] == 0x09U) {
        out_dev->is_hub = 1;
    }

    uint8_t cur_iface = 0, cur_cls = 0, cur_sub = 0, cur_proto = 0, last_ep_is_in = 0;
    uint8_t uac_cur_iface = 0, uac_cur_alt = 0;
    int last_ep_was_bulk = 0;
    for (uint16_t off = 0; off + 2U <= total_len;) {
        uint8_t dlen = cfg_buf[off], dtype = cfg_buf[off + 1U];
        if (dlen < 2U || off + dlen > total_len) break;
        if (dtype == 4U && dlen >= 9U) {
            cur_iface = cfg_buf[off + 2U]; cur_cls = cfg_buf[off + 5U];
            cur_sub = cfg_buf[off + 6U]; cur_proto = cfg_buf[off + 7U];
            uint8_t alt = cfg_buf[off + 3U];
            last_ep_was_bulk = 0;
            if (cur_cls == 0x01U && cur_sub == 0x02U && alt != 0U) {
                uac_cur_iface = cur_iface;
                uac_cur_alt   = alt;
            } else {
                uac_cur_alt = 0U;
            }
            if (alt != 0U) { cur_cls = 0; } /* alternate setting */
            if (cur_cls == 3U && cur_sub == 1U && !out_dev->has_hid_kbd && !out_dev->has_hid_mouse &&
                ((cur_proto == 1U && !g_kbd) || (cur_proto == 2U && g_desktop_input && !g_mouse))) {
                out_dev->has_hid_kbd = cur_proto == 1U;
                out_dev->has_hid_mouse = cur_proto == 2U;
                out_dev->hid_iface = cur_iface;
            } else if (cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U) {
                out_dev->has_msc = 1; out_dev->msc_iface = cur_iface;
            } else if (cur_cls == 0x09U) {
                out_dev->is_hub = 1;
            }
        } else if (dtype == 5U && dlen >= 7U) {
            uint8_t ep_addr = cfg_buf[off + 2U], bm_attr = cfg_buf[off + 3U] & 0x03U;
            uint16_t ep_mps = (uint16_t)cfg_buf[off + 4U] | ((uint16_t)cfg_buf[off + 5U] << 8);
            uint8_t ep_num = ep_addr & 0x0fU;
            last_ep_is_in = (uint8_t)((ep_addr & 0x80U) != 0);
            if (cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U && bm_attr == 2U) {
                last_ep_was_bulk = 1;
                if (last_ep_is_in && out_dev->bulk_in_dci == 0U) {
                    out_dev->bulk_in_dci = (uint8_t)(ep_num * 2U + 1U); out_dev->bulk_in_mps = ep_mps;
                } else if (!last_ep_is_in && out_dev->bulk_out_dci == 0U) {
                    out_dev->bulk_out_dci = (uint8_t)(ep_num * 2U); out_dev->bulk_out_mps = ep_mps;
                }
            } else if (cur_cls == 3U && cur_iface == out_dev->hid_iface &&
                       (out_dev->has_hid_kbd || out_dev->has_hid_mouse) && ep_num &&
                       bm_attr == 3U && last_ep_is_in && out_dev->hid_ep_dci == 0U) {
                out_dev->hid_ep_dci = (uint8_t)(ep_num * 2U + 1U);
                out_dev->hid_mps = ep_mps & 0x7ffU;
                out_dev->hid_interval = cfg_buf[off + 6U];
                last_ep_was_bulk = 0;
            } else if (uac_cur_alt != 0U && ep_num != 0U && bm_attr == 1U &&
                       !last_ep_is_in && !out_dev->has_uac) {
                out_dev->has_uac      = 1;
                out_dev->uac_iface    = uac_cur_iface;
                out_dev->uac_alt      = uac_cur_alt;
                out_dev->uac_ep_addr  = ep_addr;
                out_dev->uac_ep_dci   = (uint8_t)(ep_num * 2U);
                out_dev->uac_mps      = ep_mps & 0x7ffU;
                out_dev->uac_interval = cfg_buf[off + 6U];
                last_ep_was_bulk = 0;
            } else {
                last_ep_was_bulk = 0;
            }
        } else if (dtype == 0x30U && dlen >= 6U && last_ep_was_bulk) {
            if (last_ep_is_in) out_dev->bulk_in_burst = cfg_buf[off + 2U];
            else out_dev->bulk_out_burst = cfg_buf[off + 2U];
            last_ep_was_bulk = 0;
        }
        off += dlen;
    }
    if (usb_control_xfer(xc, out_dev, 0x00U, 0x09U, cfg_val, 0U, 0U, NULL) != 0) {
        release_device_slot(xc, out_dev);
        return -1;
    }
    return 0;
}

static uint8_t hid_interval_to_xhci(uint8_t speed, uint8_t bInterval) {
    uint32_t bi = bInterval ? (uint32_t)bInterval : 1U;
    if (speed >= 3U) {
        if (bi > 16U) bi = 16U;
        return (uint8_t)(bi - 1U); /* xHCI interval is log2(microframes) */
    }
    uint8_t exp = 3U;
    while (bi > 1U) { bi >>= 1; exp++; }
    return exp;
}

/* One boot device of each type. Separate cache lines even on a shared xHC. */
static uint32_t hid_offset(const struct usb_dev_info *dev) {
    return DMA_OFF_HID_BUF + (dev->has_hid_mouse ? 64U : 0U);
}
_Static_assert(DMA_OFF_HID_BUF + 128U <= DMA_OFF_BULK_BUF, "HID overlaps storage");
_Static_assert(DMA_OFF_UAC_BUF + 1024U <= DMA_OFF_BULK_BUF, "UAC overlaps storage");

static int uac_init(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (!dev->has_uac || dev->uac_ep_dci == 0U || dev->uac_mps == 0U) return -1;
    if (alloc_transfer_ring(xc, &dev->uac_ring) != 0) return -1;
    uint8_t max_dci = dev_max_dci(dev);
    if (dev->uac_ep_dci > max_dci) max_dci = dev->uac_ep_dci;
    uint8_t interval = hid_interval_to_xhci(dev->speed, dev->uac_interval);
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = (1U << 0) | (1U << dev->uac_ep_dci);
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), dev, max_dci);
    uint32_t *ep = input_ctx_dw(xc, 1U + dev->uac_ep_dci);
    uint16_t mps = dev->uac_mps;
    if (mps > 256U) mps = 256U;
    /* Isoch OUT: EP Type = 1, CErr = 0 (spec §4.8.2), Interval, Max ESIT Payload */
    ep[0] = ((uint32_t)interval << 16);
    ep[1] = ((uint32_t)mps << 16) | (1U << 3);
    ep[2] = (uint32_t)(dev->uac_ring.iova | 1ULL);
    ep[3] = (uint32_t)(dev->uac_ring.iova >> 32);
    ep[4] = ((uint32_t)mps << 16) | (uint32_t)mps;
    struct xhci_trb ev;
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) {
        return -1;
    }
    /* Keep alt-setting 0 (zero bandwidth) until lexaudiod sends HW_OP_START */
    (void)usb_control_xfer(xc, dev, 0x01U, 0x0BU, 0U, dev->uac_iface, 0U, NULL);
    dev->uac_configured = 1U;
    return 0;
}

static void uac_setup_socket(void) {
    if (!g_has_uac || g_uac_listen_fd >= 0) return;
    (void)mkdir(LEXAUDIO_HW_DIR, 0755);
    char path[108];
    snprintf(path, sizeof(path), "%s/usb-uac.sock", LEXAUDIO_HW_DIR);
    (void)unlink(path);
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    memcpy(sa.sun_path, path, strlen(path) + 1U);
    if (bind(fd, (struct sockaddr *)&sa, sizeof(sa)) != 0 || listen(fd, 2) != 0) {
        close(fd);
        return;
    }
    (void)chmod(path, 0666);
    (void)chmod(LEXAUDIO_HW_DIR, 0755);
    {
        char reg_path[128];
        snprintf(reg_path, sizeof(reg_path), "%s/usb-uac.reg", LEXAUDIO_HW_DIR);
        int rfd = open(reg_path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (rfd >= 0) {
            (void)write(rfd, path, strlen(path));
            close(rfd);
            (void)chmod(reg_path, 0644);
        }
    }
    g_uac_listen_fd = fd;
}

static void uac_send_pkt(int fd, uint16_t op, uint32_t seq, const void *pay, uint32_t len) {
    struct lexaudio_msg_hdr h = { LEXAUDIO_MAGIC, LEXAUDIO_VERSION, op, len, seq };
    (void)send(fd, &h, sizeof(h), MSG_NOSIGNAL);
    if (len > 0 && pay) (void)send(fd, pay, len, MSG_NOSIGNAL);
}

struct uac_ucred {
    int32_t  pid;
    uint32_t uid;
    uint32_t gid;
};

static bool uac_peer_authorized(int fd) {
    struct uac_ucred cred;
    memset(&cred, 0, sizeof(cred));
    socklen_t clen = sizeof(cred);
    if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cred, &clen) != 0 || clen < sizeof(cred)) return false;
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

static uint8_t  g_uac_rx[sizeof(struct lexaudio_msg_hdr) + 4096U];
static uint32_t g_uac_rx_len = 0U;

static void uac_service(void) {
    if (!g_has_uac || !g_uac) return;
    if (g_uac_listen_fd < 0) uac_setup_socket();
    if (g_uac_listen_fd >= 0) {
        int nfd = accept4(g_uac_listen_fd, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
        if (nfd >= 0) {
            if (!uac_peer_authorized(nfd)) {
                close(nfd);
            } else {
                bool replace = true;
                if (g_uac_client_fd >= 0) {
                    struct pollfd cchk = { g_uac_client_fd, POLLHUP | POLLERR, 0 };
                    if (poll(&cchk, 1, 0) <= 0) {
                        close(nfd);
                        replace = false;
                    } else {
                        close(g_uac_client_fd);
                    }
                }
                if (replace) {
                    g_uac_client_fd = nfd;
                    g_uac_rx_len = 0U;
                    struct lexaudio_hw_info info;
                    memset(&info, 0, sizeof(info));
                    info.kind          = LEXAUDIO_DEV_USB_UAC;
                    info.directions    = 1U;
                    info.sample_rate   = LEXAUDIO_CANON_RATE;
                    info.channels      = 2U;
                    info.format        = LEXAUDIO_FMT_S16LE;
                    info.period_frames = 256U;
                    info.plugged       = 1U;
                    snprintf(info.name, sizeof(info.name), "USB Audio (UAC)");
                    uac_send_pkt(g_uac_client_fd, LEXAUDIO_HW_OP_INFO, 0, &info, sizeof(info));
                }
            }
        }
    }
    if (g_uac_client_fd >= 0) {
        for (int tries = 0; tries < 8; tries++) {
            size_t space = sizeof(g_uac_rx) - g_uac_rx_len;
            if (space > 0) {
                ssize_t r = recv(g_uac_client_fd, g_uac_rx + g_uac_rx_len, space, MSG_DONTWAIT);
                if (r == 0 || (r < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)) {
                    close(g_uac_client_fd); g_uac_client_fd = -1; g_uac_rx_len = 0U;
                    if (g_uac_running) {
                        (void)usb_control_xfer(g_uac->ctrl, g_uac, 0x01U, 0x0BU, 0U, g_uac->uac_iface, 0U, NULL);
                        g_uac_running = 0;
                    }
                    break;
                }
                if (r > 0) g_uac_rx_len += (uint32_t)r;
            }
            if (g_uac_rx_len < sizeof(struct lexaudio_msg_hdr)) break;
            struct lexaudio_msg_hdr h;
            memcpy(&h, g_uac_rx, sizeof(h));
            if (h.magic != LEXAUDIO_MAGIC || h.len > 4096U) {
                close(g_uac_client_fd); g_uac_client_fd = -1; g_uac_rx_len = 0U;
                break;
            }
            uint32_t total = (uint32_t)sizeof(h) + h.len;
            if (g_uac_rx_len < total) break;
            const uint8_t *pay = g_uac_rx + sizeof(h);
            if (h.op == LEXAUDIO_HW_OP_OPEN) {
                struct lexaudio_stream_ready_rep rep;
                memset(&rep, 0, sizeof(rep));
                rep.stream_id = 1U; rep.sample_rate = LEXAUDIO_CANON_RATE;
                rep.channels = 2U; rep.format = LEXAUDIO_FMT_S16LE;
                rep.capacity_frames = LEXAUDIO_RING_FRAMES; rep.quantum_frames = 256U;
                uac_send_pkt(g_uac_client_fd, LEXAUDIO_OP_STREAM_READY, h.seq, &rep, sizeof(rep));
            } else if (h.op == LEXAUDIO_HW_OP_START && !g_uac_running) {
                (void)usb_control_xfer(g_uac->ctrl, g_uac, 0x01U, 0x0BU, g_uac->uac_alt, g_uac->uac_iface, 0U, NULL);
                uint8_t rate3[3] = { 0x80U, 0xBBU, 0x00U }; /* 48000 Hz UAC1 SET_CUR */
                (void)usb_control_xfer(g_uac->ctrl, g_uac, 0x22U, 0x01U, 0x0100U, g_uac->uac_ep_addr, 3U, rate3);
                g_uac_running = 1;
                g_uac_next_ns = 0ULL;
            } else if (h.op == LEXAUDIO_HW_OP_STOP && g_uac_running) {
                (void)usb_control_xfer(g_uac->ctrl, g_uac, 0x01U, 0x0BU, 0U, g_uac->uac_iface, 0U, NULL);
                g_uac_running = 0;
                g_uac_pcm_rd = g_uac_pcm_wr = 0U;
            } else if (h.op == LEXAUDIO_HW_OP_PCM) {
                for (uint32_t i = 0; i < h.len; i++) {
                    if ((g_uac_pcm_wr - g_uac_pcm_rd) >= sizeof(g_uac_pcm)) break;
                    g_uac_pcm[g_uac_pcm_wr & (sizeof(g_uac_pcm) - 1U)] = pay[i];
                    g_uac_pcm_wr++;
                }
            }
            if (g_uac_rx_len > total) {
                memmove(g_uac_rx, g_uac_rx + total, g_uac_rx_len - total);
            }
            g_uac_rx_len -= total;
        }
    }
    if (g_uac_running && g_uac->uac_configured) {
        struct timespec ts;
        clock_gettime(CLOCK_MONOTONIC, &ts);
        uint64_t now = (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
        if (g_uac_next_ns == 0ULL || now > g_uac_next_ns + 20000000ULL) g_uac_next_ns = now;
        /* Push 1 ms (48 frames = 192 B @ 48 kHz s16le stereo) Isoch OUT TRBs (no IOC -> no Event Ring stall) */
        int burst = 0;
        while (now >= g_uac_next_ns && (g_uac_pcm_wr - g_uac_pcm_rd) >= 192U && burst++ < 4) {
            uint32_t off = DMA_OFF_UAC_BUF + (g_uac_dma_slot & 3U) * 256U;
            g_uac_dma_slot++;
            uint8_t *dst = (uint8_t *)(uintptr_t)(g_uac->ctrl->info.dma_va + off);
            for (uint32_t i = 0; i < 192U; i++) {
                dst[i] = g_uac_pcm[(g_uac_pcm_rd + i) & (sizeof(g_uac_pcm) - 1U)];
            }
            g_uac_pcm_rd += 192U;
            for (uint32_t co = 0; co < 192U; co += 64U) {
                __asm__ volatile("clflush (%0)" :: "r"(dst + co) : "memory");
            }
            __sync_synchronize();
            /* TRB_TYPE_ISOCH (5), SIA (bit 31 = Start Isoch ASAP), no IOC (C6) */
            (void)ring_push_trb(&g_uac->uac_ring, g_uac->ctrl->info.dma_iova + off, 192U,
                                (1U << 31) | (TRB_TYPE_ISOCH << 10));
            ring_doorbell(g_uac->ctrl, g_uac->slot_id, g_uac->uac_ep_dci);
            g_uac_next_ns += 1000000ULL;
        }
    }
}

static uint32_t hid_length(const struct usb_dev_info *dev) {
    return dev->has_hid_mouse && dev->hid_mps < 8U ? dev->hid_mps : 8U;
}

static void hid_submit(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    dev->hid_trb_iova = ring_push_trb(&dev->hid_ring, xc->info.dma_iova + hid_offset(dev),
                                     hid_length(dev), (TRB_TYPE_NORMAL << 10) | (1U << 5) | (1U << 2));
    ring_doorbell(xc, dev->slot_id, dev->hid_ep_dci);
}

static int hid_boot_init(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->has_hid_mouse && dev->hid_mps < 3U) return -1;
    if (usb_control_xfer(xc, dev, 0x21U, 0x0bU, 0U, dev->hid_iface, 0U, NULL) != 0) return -1;
    if (dev->has_hid_kbd) {
        (void)usb_control_xfer(xc, dev, 0x21U, 0x0aU, 0U, dev->hid_iface, 0U, NULL); /* SET_IDLE */
        memset(g_prev_report, 0, sizeof(g_prev_report));
    }
    if (dev->hid_ep_dci != 0U && dev->hid_mps != 0U) {
        if (alloc_transfer_ring(xc, &dev->hid_ring) != 0) {
            DIAG_WARN("[xhci_drv] WARN: HID interrupt ring exhausted slot=%u\n", dev->slot_id);
            dev->hid_ep_dci = 0U;
        } else {
            uint8_t max_dci = dev_max_dci(dev);
            if (dev->hid_ep_dci > max_dci) max_dci = dev->hid_ep_dci;
            uint8_t interval = hid_interval_to_xhci(dev->speed, dev->hid_interval);
            memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
            input_ctx_dw(xc, 0U)[1] = (1U << 0) | (1U << dev->hid_ep_dci);
            write_slot_ctx_ex(input_ctx_dw(xc, 1U), dev, max_dci);
            write_ep_ctx(input_ctx_dw(xc, 1U + dev->hid_ep_dci), 7U, dev->hid_mps,
                         0U, dev->hid_ring.iova, dev->hid_mps);
            input_ctx_dw(xc, 1U + dev->hid_ep_dci)[0] = ((uint32_t)interval) << 16;
            input_ctx_dw(xc, 1U + dev->hid_ep_dci)[4] = ((uint32_t)dev->hid_mps << 16) | (uint32_t)dev->hid_mps;
            struct xhci_trb ev;
            if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                             ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) {
                DIAG_WARN("[xhci_drv] WARN: HID interrupt endpoint config failed slot=%u\n", dev->slot_id);
                if (!xc->fatal) free_transfer_ring(xc, &dev->hid_ring);
                dev->hid_ep_dci = 0U;
                dev->hid_ep_configured = 0U;
            } else {
                hid_submit(xc, dev);
                dev->hid_ep_configured = 1U;
            }
        }
    }
    /* Never replay relative motion via GET_REPORT. */
    return dev->has_hid_mouse && !dev->hid_ep_configured ? -1 : 0;
}

static int xhci_bulk_xfer(struct xhci_ctrl *xc, struct usb_dev_info *dev,
                          struct xhci_ring *ring, uint8_t dci, uint64_t buf_iova, uint32_t len,
                          uint32_t *actual_out, uint32_t *cc_out) {
    if (xc->fatal) return -1;
    uint64_t trb = ring_push_trb(ring, buf_iova, len, (TRB_TYPE_NORMAL << 10) | (1U << 5) | (1U << 2));
    ring_doorbell(xc, dev->slot_id, dci);
    return xhci_wait_xfer_event(xc, dev->slot_id, dci, trb, len, XFER_TIMEOUT_MS, actual_out, cc_out);
}

static int bot_reinit_ring(struct xhci_ctrl *xc, struct xhci_ring *ring, uint8_t slot_id, uint8_t dci) {
    struct xhci_trb ev;
    uint32_t ctl_base = ((uint32_t)slot_id << 24) | ((uint32_t)dci << 16);
    int stopped = (xhci_run_cmd(xc, 0ULL, 0U, ctl_base | (TRB_TYPE_RESET_ENDPOINT << 10), 0, &ev) == 0);
    if (!stopped) {
        if (xc->fatal) return -1;
        if (xhci_run_cmd(xc, 0ULL, 0U, ctl_base | (TRB_TYPE_STOP_ENDPOINT << 10), 0, &ev) != 0) return -1;
    }
    if (xhci_run_cmd(xc, ring->iova | 1ULL, 0U, ctl_base | (TRB_TYPE_SET_TR_DEQUEUE << 10), 0, &ev) != 0) {
        return -1;
    }
    // Controller confirmed the endpoint is stopped and its dequeue pointer is
    // reset; only now is it safe to clear and reinitialize the software ring.
    if (ring->ring_idx >= 0 && ring->iova >= xc->info.dma_iova) {
        uint32_t off = (uint32_t)(ring->iova - xc->info.dma_iova);
        init_ring(xc, ring, off);
    }
    return 0;
}

static void bot_reset_recovery(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->has_msc == 0 || dev->bulk_in_dci == 0U || dev->bulk_out_dci == 0U) {
        dev->io_failed = 1U;
        return;
    }
    if (usb_control_xfer(xc, dev, 0x21U, 0xffU, 0U, dev->msc_iface, 0U, NULL) != 0) {
        dev->io_failed = 1U;
        return;
    }
    sleep_us(10000);
    uint16_t outAddr = (uint16_t)((dev->bulk_out_dci / 2U) & 0x0fU);
    uint16_t inAddr = (uint16_t)(0x80U | ((dev->bulk_in_dci / 2U) & 0x0fU));
    if (usb_control_xfer(xc, dev, 0x02U, 0x01U, 0U, outAddr, 0U, NULL) != 0 ||
        usb_control_xfer(xc, dev, 0x02U, 0x01U, 0U, inAddr, 0U, NULL) != 0) {
        dev->io_failed = 1U;
        return;
    }
    if (bot_reinit_ring(xc, &dev->bulk_out_ring, dev->slot_id, dev->bulk_out_dci) != 0 ||
        bot_reinit_ring(xc, &dev->bulk_in_ring, dev->slot_id, dev->bulk_in_dci) != 0) {
        dev->io_failed = 1U;
    }
}

static int bot_scsi_cmd(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint32_t tag,
                        const uint8_t *cdb, uint8_t cdb_len, uint32_t data_len,
                        int data_in, void *data_buf, uint8_t *csw_status_out) {
    if (dev->io_failed || xc->fatal) return -1;
    struct bot_cbw cbw;
    memset(&cbw, 0, sizeof(cbw));
    cbw.dCBWSignature = 0x43425355U;
    cbw.dCBWTag = tag;
    cbw.dCBWDataTransferLength = data_len;
    cbw.bmCBWFlags = data_in ? 0x80U : 0x00U;
    cbw.bCBWCBLength = cdb_len;
    memcpy(cbw.CBWCB, cdb, cdb_len);

    memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CBW_BUF), &cbw, sizeof(cbw));
    uint32_t actual = 0U, cc = 0U;
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                       xc->info.dma_iova + DMA_OFF_CBW_BUF, (uint32_t)sizeof(cbw),
                       &actual, &cc) != 0 || cc != TRB_CC_SUCCESS || actual != (uint32_t)sizeof(cbw)) {
        bot_reset_recovery(xc, dev);
        return -1;
    }

    if (data_len > 0U) {
        if (data_len > DMA_BULK_MAX) return -1;
        if (data_in) {
            memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), 0, data_len);
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len, &actual, &cc) != 0 ||
                cc != TRB_CC_SUCCESS || actual != data_len) {
                bot_reset_recovery(xc, dev);
                return -1;
            }
            if (data_buf) memcpy(data_buf, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_len);
        } else {
            if (data_buf) memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_buf, data_len);
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len, &actual, &cc) != 0 ||
                cc != TRB_CC_SUCCESS || actual != data_len) {
                bot_reset_recovery(xc, dev);
                return -1;
            }
        }
    }

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), 0, sizeof(struct bot_csw));
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                       xc->info.dma_iova + DMA_OFF_CSW_BUF, (uint32_t)sizeof(struct bot_csw),
                       &actual, &cc) != 0 || cc != TRB_CC_SUCCESS || actual != (uint32_t)sizeof(struct bot_csw)) {
        bot_reset_recovery(xc, dev);
        return -1;
    }
    struct bot_csw csw;
    memcpy(&csw, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), sizeof(csw));
    if (csw.dCSWSignature != 0x53425355U || csw.dCSWTag != tag) {
        bot_reset_recovery(xc, dev);
        return -1;
    }
    if (csw.bCSWStatus == 2U) { /* phase error */
        bot_reset_recovery(xc, dev);
        return -1;
    }
    if (csw.bCSWStatus == 0U && data_len > 0U && csw.dCSWDataResidue != 0U) {
        bot_reset_recovery(xc, dev);
        return -1;
    }
    if (csw_status_out) *csw_status_out = csw.bCSWStatus;
    return 0;
}

static int msc_init(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->bulk_in_dci == 0U || dev->bulk_out_dci == 0U) return -1;
    if (alloc_transfer_ring(xc, &dev->bulk_out_ring) != 0) return -1;
    if (alloc_transfer_ring(xc, &dev->bulk_in_ring) != 0) {
        free_transfer_ring(xc, &dev->bulk_out_ring);
        return -1;
    }

    uint8_t max_dci = dev_max_dci(dev);
    if (dev->bulk_in_dci > max_dci) max_dci = dev->bulk_in_dci;
    if (dev->bulk_out_dci > max_dci) max_dci = dev->bulk_out_dci;
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    uint32_t addFlags = (1U << 0) | (1U << dev->bulk_out_dci) | (1U << dev->bulk_in_dci);
    if (dev->hid_ep_configured && dev->hid_ep_dci != 0U) {
        addFlags |= (1U << dev->hid_ep_dci);
    }
    input_ctx_dw(xc, 0U)[1] = addFlags;
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), dev, max_dci);
    if (dev->hid_ep_configured && dev->hid_ep_dci != 0U) {
        /* Composite HID+MSC device: preserve/re-add the HID interrupt
         * endpoint context in the same Configure Endpoint command. */
        uint8_t interval = hid_interval_to_xhci(dev->speed, dev->hid_interval);
        write_ep_ctx(input_ctx_dw(xc, 1U + dev->hid_ep_dci), 7U, dev->hid_mps,
                     0U, dev->hid_ring.iova, dev->hid_mps);
        input_ctx_dw(xc, 1U + dev->hid_ep_dci)[0] = ((uint32_t)interval) << 16;
        input_ctx_dw(xc, 1U + dev->hid_ep_dci)[4] =
            ((uint32_t)dev->hid_mps << 16) | (uint32_t)dev->hid_mps;
    }
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_out_dci), 2U, dev->bulk_out_mps,
                 dev->bulk_out_burst, dev->bulk_out_ring.iova, 512U);
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_in_dci), 6U, dev->bulk_in_mps,
                 dev->bulk_in_burst, dev->bulk_in_ring.iova, 512U);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) {
        if (!xc->fatal) {
            free_transfer_ring(xc, &dev->bulk_out_ring);
            free_transfer_ring(xc, &dev->bulk_in_ring);
        }
        return -1;
    }
    dev->msc_configured = 1U;

    uint8_t tur_cdb[6] = { 0x00U, 0U, 0U, 0U, 0U, 0U };
    uint8_t csw = 0xffU;
    if (bot_scsi_cmd(xc, dev, g_scsi_tag++, tur_cdb, 6U, 0U, 0, NULL, &csw) != 0) return -1;
    if (csw == 1U) {
        uint8_t sense_cdb[6] = { 0x03U, 0U, 0U, 0U, 18U, 0U };
        uint8_t sense_buf[18];
        if (bot_scsi_cmd(xc, dev, g_scsi_tag++, sense_cdb, 6U, 18U, 1, sense_buf, &csw) != 0) return -1;
        if (bot_scsi_cmd(xc, dev, g_scsi_tag++, tur_cdb, 6U, 0U, 0, NULL, &csw) != 0 || csw != 0U) return -1;
    }

    uint8_t cap_cdb[10] = { 0x25U, 0U, 0U, 0U, 0U, 0U, 0U, 0U, 0U, 0U };
    uint8_t cap_buf[8];
    memset(cap_buf, 0, sizeof(cap_buf));
    if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cap_cdb, 10U, 8U, 1, cap_buf, &csw) != 0 || csw != 0U) return -1;
    uint32_t last_lba = be32(cap_buf);
    uint32_t blk = be32(cap_buf + 4);
    if (last_lba == 0xffffffffU) {
        uint8_t cap16_cdb[16] = { 0x9eU, 0x10U, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 32U, 0, 0 };
        uint8_t cap16[32];
        memset(cap16, 0, sizeof(cap16));
        if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cap16_cdb, 16U, 32U, 1, cap16, &csw) != 0 || csw != 0U) return -1;
        uint64_t lba64 = ((uint64_t)be32(cap16) << 32) | be32(cap16 + 4);
        blk = be32(cap16 + 8);
        if (lba64 == 0ULL) return -1;
        if (blk == 0U || lba64 > (0xffffffffffffffffULL / (uint64_t)blk) - 1ULL) return -1;
        dev->capacity_bytes = (lba64 + 1ULL) * (uint64_t)blk;
    } else {
        dev->capacity_bytes = ((uint64_t)last_lba + 1ULL) * (uint64_t)blk;
    }
    if (blk != 512U && blk != 1024U && blk != 2048U && blk != 4096U) return -1;
    dev->sector_size = blk;
    return 0;
}

static uint32_t crc32_ieee_update(uint32_t crc, const uint8_t *p, size_t n) {
    for (size_t i = 0; i < n; i++) {
        crc ^= (uint32_t)p[i];
        for (int b = 0; b < 8; b++) {
            crc = (crc & 1U) ? ((crc >> 1) ^ 0xEDB88320U) : (crc >> 1);
        }
    }
    return crc;
}
static uint32_t crc32_ieee(const uint8_t *p, size_t n) {
    return crc32_ieee_update(0xffffffffU, p, n) ^ 0xffffffffU;
}

static int msc_do_blocks(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint32_t op,
                         uint64_t lba64, uint32_t blocks, void *buf) {
    if (dev->sector_size == 0U || blocks == 0U) return -22;
    uint64_t bytes = (uint64_t)blocks * (uint64_t)dev->sector_size;
    if (bytes > DMA_BULK_MAX) return -22;
    uint32_t data_in = (op == MSC_OP_WRITE) ? 0U : 1U;
    uint8_t csw = 0xffU;
    uint8_t cdb[16];
    uint8_t cdb_len = scsi_build_rw_cdb((op != MSC_OP_WRITE) ? 1U : 0U, lba64, blocks, dev->sector_size, cdb);
    int rc = bot_scsi_cmd(xc, dev, g_scsi_tag++, cdb, cdb_len, (uint32_t)bytes, (int)data_in, buf, &csw);
    if (rc != 0 || csw != 0U) return -5;
    return 0;
}

static int msc_read_lba(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint64_t lba, uint8_t *buf) {
    if (dev->sector_size == 0U || dev->sector_size > 4096U) return -1;
    if (lba > 0xffffffffULL) {
        uint8_t cdb[16];
        memset(cdb, 0, sizeof(cdb));
        cdb[0] = 0x88U; /* READ(16) */
        for (int b = 0; b < 8; b++) cdb[2 + b] = (uint8_t)((lba >> (56 - b * 8)) & 0xffU);
        cdb[13] = 1U;
        uint8_t csw = 0xffU;
        if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cdb, 16U, dev->sector_size, 1, buf, &csw) != 0) return -1;
        return (csw == 0U) ? 0 : -1;
    }
    uint8_t cdb[10];
    memset(cdb, 0, sizeof(cdb));
    uint32_t l = (uint32_t)lba;
    cdb[0] = 0x28U; /* READ(10) */
    cdb[2] = (uint8_t)((l >> 24) & 0xffU);
    cdb[3] = (uint8_t)((l >> 16) & 0xffU);
    cdb[4] = (uint8_t)((l >> 8) & 0xffU);
    cdb[5] = (uint8_t)(l & 0xffU);
    cdb[8] = 1U;
    uint8_t csw = 0xffU;
    if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cdb, 10U, dev->sector_size, 1, buf, &csw) != 0) return -1;
    return (csw == 0U) ? 0 : -1;
}

static uint64_t le64at(const uint8_t *p) {
    return (uint64_t)p[0] | ((uint64_t)p[1] << 8) | ((uint64_t)p[2] << 16) | ((uint64_t)p[3] << 24) |
           ((uint64_t)p[4] << 32) | ((uint64_t)p[5] << 40) | ((uint64_t)p[6] << 48) | ((uint64_t)p[7] << 56);
}
static uint32_t le32at(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// Validate the GPT header + entry-array CRC and require the configured boot
// identity to name exactly the configured partition entry on this disk.
// Returns 1 for an exact unique match, 0 for no match, -1 for invalid/ambiguous.
static int msc_match_boot_identity(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (!g_has_boot_id) return 1;
    uint32_t ss = dev->sector_size;
    if (ss < 512U || ss > 4096U) return -1;
    uint8_t sec[4096];
    memset(sec, 0, sizeof(sec));
    if (msc_read_lba(xc, dev, 1ULL, sec) != 0) return -1;
    if (memcmp(sec, "EFI PART", 8) != 0) return 0;
    uint32_t hsz = le32at(sec + 12);
    if (hsz < 92U || hsz > 512U || hsz > ss) return -1;
    if (le32at(sec + 8) != 0x00010000U) return -1;
    if (le64at(sec + 24) != 1ULL) return -1;
    uint32_t hdrCrcStored = le32at(sec + 16);
    uint8_t hdr[512];
    memcpy(hdr, sec, hsz);
    hdr[16] = hdr[17] = hdr[18] = hdr[19] = 0;
    if (crc32_ieee(hdr, hsz) != hdrCrcStored) return -1;
    uint64_t firstUsable = le64at(sec + 40);
    uint64_t lastUsable  = le64at(sec + 48);
    uint64_t entryLba    = le64at(sec + 72);
    uint32_t numEntries  = le32at(sec + 80);
    uint32_t entrySize   = le32at(sec + 84);
    uint32_t entryCrc    = le32at(sec + 88);
    if (firstUsable > lastUsable || entryLba == 0ULL || numEntries == 0U ||
        numEntries > 128U || entrySize < 128U || entrySize > 512U || (entrySize & 7U) != 0U) {
        return -1;
    }
    uint64_t entryBytes = (uint64_t)numEntries * (uint64_t)entrySize;
    if (entryLba > dev->capacity_bytes / (uint64_t)ss) return -1;
    uint64_t entryStart = entryLba * (uint64_t)ss;
    if (entryStart > dev->capacity_bytes || entryBytes > dev->capacity_bytes - entryStart) return -1;

    uint32_t crc = 0xffffffffU;
    uint64_t cachedLba = ~0ULL;
    for (uint64_t off = 0; off < entryBytes;) {
        uint64_t lba = entryLba + off / (uint64_t)ss;
        uint32_t soff = (uint32_t)(off % (uint64_t)ss);
        if (lba != cachedLba) {
            if (msc_read_lba(xc, dev, lba, sec) != 0) return -1;
            cachedLba = lba;
        }
        uint32_t take = (uint32_t)(entryBytes - off);
        if (take > (uint32_t)(ss - soff)) take = (uint32_t)(ss - soff);
        crc = crc32_ieee_update(crc, sec + soff, take);
        off += take;
    }
    if ((crc ^ 0xffffffffU) != entryCrc) return -1;

    cachedLba = ~0ULL;
    int matches = 0;
    uint64_t matchedLba = 0, matchedLast = 0;
    uint8_t zeroGuid[16];
    memset(zeroGuid, 0, sizeof(zeroGuid));
    for (uint32_t i = 0U; i < numEntries; i++) {
        uint8_t ent[512];
        uint64_t off = (uint64_t)i * (uint64_t)entrySize;
        uint32_t copied = 0U;
        while (copied < entrySize) {
            uint64_t lba = entryLba + (off + copied) / (uint64_t)ss;
            uint32_t soff = (uint32_t)((off + copied) % (uint64_t)ss);
            if (lba != cachedLba) {
                if (msc_read_lba(xc, dev, lba, sec) != 0) return -1;
                cachedLba = lba;
            }
            uint32_t take = entrySize - copied;
            if (take > (uint32_t)(ss - soff)) take = (uint32_t)(ss - soff);
            memcpy(ent + copied, sec + soff, take);
            copied += take;
        }
        int guidMatch = (memcmp(ent + 16, g_boot_id, 16) == 0);
        int isExpected = ((int)(i + 1U) == g_boot_part);
        if (guidMatch && !isExpected) return -1; /* identity bound to another entry */
        if (isExpected && guidMatch) {
            if (memcmp(ent, zeroGuid, 16) == 0) return -1; /* unused entry */
            uint64_t firstLba = le64at(ent + 32);
            uint64_t lastLba  = le64at(ent + 40);
            if (firstLba < firstUsable || lastLba > lastUsable || lastLba < firstLba) return -1;
            matchedLba = firstLba;
            matchedLast = lastLba;
            matches++;
        }
    }
    if (matches != 1) return (matches == 0) ? 0 : -1;
    dev->part_lba = matchedLba;
    dev->part_sectors = matchedLast - matchedLba + 1ULL;
    return 1;
}

// Generic byte-granular block service: the Ring-3 backend owns alignment and
// read-modify-write policy for partial-sector writes.
static int msc_rw(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint32_t op,
                  uint64_t offset, uint32_t len, uint8_t *shm_data) {
    uint32_t ss = dev->sector_size;
    if (ss == 0U || len == 0U || len > LEXFS_DATA_MAX) return -22;
    if (offset >= dev->capacity_bytes || (uint64_t)len > (dev->capacity_bytes - offset)) return -22;
    if (op != MSC_OP_READ && op != MSC_OP_WRITE) return -22;
    uint32_t max_blocks = DMA_BULK_MAX / ss;
    if (max_blocks == 0U) return -22;
    uint64_t reqStart = offset;
    uint64_t reqEnd = offset + (uint64_t)len;
    if (reqEnd < reqStart) return -22;
    uint64_t aStart = reqStart - (reqStart % (uint64_t)ss);
    uint64_t aEnd = ((reqEnd + (uint64_t)ss - 1ULL) / (uint64_t)ss) * (uint64_t)ss;
    if (aEnd < reqEnd || aEnd > dev->capacity_bytes + (uint64_t)ss) return -22;
    if (aEnd > dev->capacity_bytes) aEnd = ((dev->capacity_bytes + ss - 1ULL) / ss) * ss;
    uint64_t cur = aStart;
    while (cur < aEnd) {
        uint64_t blocks = (aEnd - cur) / (uint64_t)ss;
        if (blocks > (uint64_t)max_blocks) blocks = max_blocks;
        if (blocks == 0U) return -5;
        uint64_t chunkStart = cur;
        uint64_t chunkEnd = cur + blocks * (uint64_t)ss;
        uint64_t lba = cur / (uint64_t)ss;
        int full = (chunkStart >= reqStart && chunkEnd <= reqEnd);
        if (op == MSC_OP_READ) {
            if (msc_do_blocks(xc, dev, MSC_OP_READ, lba, (uint32_t)blocks, g_bounce) != 0) return -5;
            uint64_t cs = (reqStart > chunkStart) ? reqStart : chunkStart;
            uint64_t ce = (reqEnd < chunkEnd) ? reqEnd : chunkEnd;
            if (ce > cs) {
                memcpy(shm_data + (size_t)(cs - reqStart), g_bounce + (size_t)(cs - chunkStart), (size_t)(ce - cs));
            }
        } else if (full) {
            uint8_t *wptr = shm_data + (size_t)(chunkStart - reqStart);
            if (msc_do_blocks(xc, dev, MSC_OP_WRITE, lba, (uint32_t)blocks, wptr) != 0) return -5;
        } else {
            if (msc_do_blocks(xc, dev, MSC_OP_READ, lba, (uint32_t)blocks, g_bounce) != 0) return -5;
            uint64_t cs = (reqStart > chunkStart) ? reqStart : chunkStart;
            uint64_t ce = (reqEnd < chunkEnd) ? reqEnd : chunkEnd;
            if (ce > cs) {
                memcpy(g_bounce + (size_t)(cs - chunkStart), shm_data + (size_t)(cs - reqStart), (size_t)(ce - cs));
            }
            if (msc_do_blocks(xc, dev, MSC_OP_WRITE, lba, (uint32_t)blocks, g_bounce) != 0) return -5;
        }
        cur = chunkEnd;
    }
    return 0;
}

static int msc_flush(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->sector_size == 0U || dev->io_failed || xc->fatal) return -22;
    uint8_t cdb[10];
    memset(cdb, 0, sizeof(cdb));
    cdb[0] = 0x35U; /* SYNCHRONIZE CACHE(10) */
    uint8_t csw = 0xffU;
    if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cdb, 10U, 0U, 0, NULL, &csw) != 0) return -5;
    return (csw == 0U) ? 0 : -5;
}

static uint8_t hid_usage_to_ascii(uint8_t code, int shift) {
    if (code >= 0x04U && code <= 0x1dU) {
        char c = (char)('a' + (code - 0x04U));
        if (shift) c = (char)(c - 'a' + 'A');
        return (uint8_t)c;
    }
    if (code >= 0x1eU && code <= 0x27U) {
        static const char normal[] = "1234567890";
        static const char sh[] = "!@#$%^&*()";
        return (uint8_t)(shift ? sh[code - 0x1eU] : normal[code - 0x1eU]);
    }
    switch (code) {
        case 0x28U: return (uint8_t)'\n';   /* Enter */
        case 0x29U: return 0x1bU;           /* Escape */
        case 0x2aU: return 0x7fU;           /* Backspace */
        case 0x2bU: return (uint8_t)'\t';
        case 0x2cU: return (uint8_t)' ';
        case 0x2dU: return (uint8_t)(shift ? '_' : '-');
        case 0x2eU: return (uint8_t)(shift ? '+' : '=');
        case 0x2fU: return (uint8_t)(shift ? '{' : '[');
        case 0x30U: return (uint8_t)(shift ? '}' : ']');
        case 0x31U: return (uint8_t)(shift ? '|' : '\\');
        case 0x32U: return (uint8_t)(shift ? '~' : '#');
        case 0x33U: return (uint8_t)(shift ? ':' : ';');
        case 0x34U: return (uint8_t)(shift ? '"' : '\'');
        case 0x35U: return (uint8_t)(shift ? '~' : '`');
        case 0x36U: return (uint8_t)(shift ? '<' : ',');
        case 0x37U: return (uint8_t)(shift ? '>' : '.');
        case 0x38U: return (uint8_t)(shift ? '?' : '/');
        default: return 0;
    }
}

/* Ring-3 LexDesk 16-byte LexInputEvent wire format (evdev key codes). */
struct input_event {
    uint8_t kind, mods;
    uint16_t code;
    int32_t x, y;
    uint32_t msec;
};
_Static_assert(sizeof(struct input_event) == 16, "input ABI");
enum { KEY_DOWN = 1, KEY_UP = 2, MOUSE_REL = 3, MOUSE_BTN = 5, WHEEL = 6 };

static int g_input_sock = -1;

static int input_sock_connect(void) {
    if (g_input_sock >= 0) return g_input_sock;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    struct sockaddr_un sa;
    memset(&sa, 0, sizeof(sa));
    sa.sun_family = AF_UNIX;
    strcpy(sa.sun_path, LEXINPUT_SOCKET_PATH);
    socklen_t salen = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + strlen(sa.sun_path) + 1);
    if (connect(fd, (struct sockaddr *)&sa, salen) < 0) {
        close(fd);
        return -1;
    }
    g_input_sock = fd;
    return fd;
}

static uint8_t hid_mods(uint8_t raw) {
    return ((raw & 0x22) ? 1 : 0) | ((raw & 0x11) ? 2 : 0) |
           ((raw & 0x44) ? 4 : 0) | ((raw & 0x88) ? 8 : 0);
}

static void input_push(struct input_event *events, size_t n) {
    if (!n) return;
    uint32_t now = (uint32_t)mono_ms();
    for (size_t i = 0; i < n; i++) events[i].msec = now;
#ifdef XHCI_HID_TEST_HOOK
    XHCI_HID_TEST_HOOK(events, n);
    return;
#endif
    size_t bytes = n * sizeof(*events);
    for (int attempt = 0; attempt < 2; attempt++) {
        int fd = input_sock_connect();
        if (fd < 0) return;
        ssize_t wr = send(fd, events, bytes, MSG_NOSIGNAL | MSG_DONTWAIT);
        if (wr >= 0) return;
        if (errno == EAGAIN || errno == EWOULDBLOCK) return;
        close(g_input_sock);
        g_input_sock = -1;
    }
}

static void hid_mouse_report(const uint8_t *r, unsigned len) {
    if (len < 3) return;
    uint8_t mods = hid_mods(g_prev_report[0]), buttons = r[0] & 7U;
    struct input_event events[3];
    size_t n = 0;
    if (r[1] || r[2]) events[n++] = (struct input_event){MOUSE_REL, mods, 0, (int8_t)r[1], (int8_t)r[2], 0};
    if (buttons != g_mouse_buttons) {
        events[n++] = (struct input_event){MOUSE_BTN, mods, buttons, 0, 0, 0};
        g_mouse_buttons = buttons;
    }
    /* Some boot mice append a wheel byte. Positive HID wheel is scroll up. */
    if (len == 4 && r[3]) events[n++] = (struct input_event){WHEEL, mods, 0, 0, -(int8_t)r[3], 0};
    input_push(events, n);
}

static void hid_desktop_keys(const uint8_t *report) {
    static const uint8_t keys[0x82] = {
        [0x04] = 30,48,46,32,18,33,34,35,23,36,37,38,50,49,24,25,16,19,31,20,22,47,17,45,21,44,
        [0x1e] = 2,3,4,5,6,7,8,9,10,11,
        [0x28] = 28,1,14,15,57,12,13,26,27,43,43,39,40,41,51,52,53,58,
        [0x3a] = 59,60,61,62,63,64,65,66,67,68,87,88,
        [0x46] = 99,70,119,110,102,104,111,107,109,106,105,108,103,
        [0x53] = 69,98,55,74,78,96,79,80,81,75,76,77,71,72,73,82,83,86,127,116,117,
        [0x7f] = 113,115,114 /* USB HID Mute (0x7F), Volume Up (0x80), Volume Down (0x81) */
    };
    static const uint8_t modifiers[] = {29,42,56,125,97,54,100,126};
    uint8_t mods = hid_mods(report[0]);
    struct input_event events[8 + 6 + 6];
    size_t n = 0;
    for (unsigned i = 0; i < 8; i++) {
        unsigned mask = 1U << i;
        if ((report[0] ^ g_prev_report[0]) & mask)
            events[n++] = (struct input_event){report[0] & mask ? KEY_DOWN : KEY_UP, mods, modifiers[i], 0, 0, 0};
    }
    /* Six-key arrays are unordered. Emit releases before new presses. */
    for (int down = 0; down <= 1; down++) {
        const uint8_t *src = down ? report : g_prev_report;
        const uint8_t *other = down ? g_prev_report : report;
        for (int i = 2; i < 8; i++) {
            uint8_t u = src[i];
            if (u >= sizeof(keys) || !keys[u] || memchr(other + 2, u, 6) || memchr(src + 2, u, i - 2)) continue;
            events[n++] = (struct input_event){down ? KEY_DOWN : KEY_UP, mods, keys[u], 0, 0, 0};
        }
    }
    input_push(events, n);
}

static void hid_process_report(const uint8_t *report, int len) {
    if (len < 8) return; /* short report cannot prove key releases */
    int n = 8;
    /* ErrorRollOver / POSTFail / ErrorUndefined make the whole report invalid;
     * do not replace the last valid key state (avoids duplicate keypresses
     * when a held key reappears after rollover). */
    for (int i = 2; i < n; i++) {
        if (report[i] >= 0x01U && report[i] <= 0x03U) return;
    }
    if (g_desktop_input) {
        hid_desktop_keys(report);
        memcpy(g_prev_report, report, 8);
        return;
    }
    int shift = ((report[0] & 0x22U) != 0);
    int ctrl  = ((report[0] & 0x11U) != 0);
    for (int i = 2; i < 8; i++) {
        uint8_t code = (i < n) ? report[i] : 0U;
        if (code <= 0x03U) continue;
        int seen = 0;
        for (int j = 2; j < 8; j++) {
            if (g_prev_report[j] == code) { seen = 1; break; }
        }
        if (seen) continue;
        uint8_t ch = hid_usage_to_ascii(code, shift);
        if (ch == 0U) continue;
        if (ctrl) {
            if (ch >= (uint8_t)'a' && ch <= (uint8_t)'z') ch = (uint8_t)(ch - (uint8_t)'a' + 1U);
            else if (ch >= (uint8_t)'A' && ch <= (uint8_t)'Z') ch = (uint8_t)(ch - (uint8_t)'A' + 1U);
        }
        (void)syscall(SYS_LEXELL_TTY_INJECT, (long)ch, 0L, 0L);
    }
    memset(g_prev_report, 0, sizeof(g_prev_report));
    memcpy(g_prev_report, report, (size_t)n);
}

static void hid_poll_and_inject(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->hid_ep_configured) return;
    uint8_t report[8];
    uint32_t actual = 0U;
    memset(report, 0, sizeof(report));
    if (usb_control_xfer_ex(xc, dev, 0xa1U, 0x01U, 0x0100U, dev->hid_iface, 8U, report, &actual) != 0) return;
    if (actual != 8U) return;
    hid_process_report(report, 8);
}

static int hid_dispatch_event(struct xhci_ctrl *xc, const struct xhci_trb *ev) {
    if (((ev->control >> 10) & 0x3fU) != TRB_TYPE_TRANSFER_EVENT) return 0;
    uint8_t slot = ev->control >> 24;
    uint8_t ep_dci = (uint8_t)((ev->control >> 16) & 31U);
    /* Consume any USB Audio Isoch Transfer Events so the Event Ring never stalls (C6) */
    if (g_uac && g_uac->ctrl == xc && g_uac->uac_configured &&
        slot == g_uac->slot_id && ep_dci == g_uac->uac_ep_dci) {
        return 1;
    }
    struct usb_dev_info *dev = g_kbd && g_kbd->ctrl == xc && g_kbd->slot_id == slot ? g_kbd : g_mouse;
    if (!dev || !dev->hid_ep_configured || dev->ctrl != xc || dev->slot_id != slot ||
        ep_dci != dev->hid_ep_dci || ev->param != dev->hid_trb_iova) return 0;
    uint32_t cc = ev->status >> 24, resid = ev->status & 0xffffffU;
    if (cc == TRB_CC_SUCCESS || cc == TRB_CC_SHORT_PACKET) {
        uint32_t len = hid_length(dev);
        const uint8_t *report = (const uint8_t *)(uintptr_t)(xc->info.dma_va + hid_offset(dev));
        if (resid <= len) {
            if (dev->has_hid_mouse) hid_mouse_report(report, len - resid);
            else hid_process_report(report, len - resid);
        }
        hid_submit(xc, dev);
    } else {
        DIAG_WARN("[xhci_drv] WARN: HID interrupt transfer error slot=%u cc=%u\n", slot, cc);
        dev->hid_ep_configured = 0U;
    }
    return 1;
}

static void poll_hid_events_other(struct xhci_ctrl *skip) {
    if (g_ctrls == NULL) return;
    for (int i = 0; i < g_ctrl_count; i++) {
        struct xhci_ctrl *xc = &g_ctrls[i];
        if (xc == skip) continue;
        if (!(g_kbd && g_kbd->ctrl == xc && g_kbd->hid_ep_configured) &&
            !(g_mouse && g_mouse->ctrl == xc && g_mouse->hid_ep_configured) &&
            !(g_uac && g_uac->ctrl == xc && g_uac->uac_configured)) continue;
        if (xc->ev_ring == NULL) continue;
        for (;;) {
        uint32_t ctrl = __atomic_load_n(&xc->ev_ring[xc->ev_deq].control, __ATOMIC_ACQUIRE);
        if ((ctrl & 1U) != xc->ev_ccs) break;
        struct xhci_trb ev;
        ev.param = xc->ev_ring[xc->ev_deq].param;
        ev.status = xc->ev_ring[xc->ev_deq].status;
        ev.control = ctrl;
        if (!hid_dispatch_event(xc, &ev) && ((ctrl >> 10) & 63U) != 34U) break;
        xc->ev_deq++;
        if (xc->ev_deq >= RING_TRB_COUNT) { xc->ev_deq = 0U; xc->ev_ccs ^= 1U; }
        uint32_t sts = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
        if ((sts & XHCI_STS_EINT) != 0) {
            xc->eint_seen++;
            mmio_w32(xc->op_base + XHCI_OP_USBSTS, XHCI_STS_EINT);
        }
        uint64_t new_erdp = xc->info.dma_iova + DMA_OFF_EVENT_RING + (uint64_t)xc->ev_deq * 16ULL;
        mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, new_erdp | (1ULL << 3));
        uint32_t iman = mmio_r32(xc->intr0_base + XHCI_INTR_IMAN);
        mmio_w32(xc->intr0_base + XHCI_INTR_IMAN,
                 iman | XHCI_INTR_IMAN_IP | XHCI_INTR_IMAN_IE);
        }
    }
}

static int read_hub_descriptor(struct xhci_ctrl *xc, struct usb_dev_info *hub,
                               uint8_t *ports_out, uint8_t *pwr_out,
                               uint8_t *tt_think_out, uint8_t *ss_out) {
    uint8_t hd[64];
    memset(hd, 0, sizeof(hd));
    uint8_t ports = 0U;
    uint16_t chars = 0U;
    uint8_t pwr_good = 0U;
    int ss = (hub->speed >= 4U);
    if (ss) {
        /* USB 3.x SuperSpeed hub descriptor (type 0x2A), fixed 12 bytes. */
        if (usb_control_xfer(xc, hub, 0xA0U, 0x06U, 0x2A00U, 0U, 12U, hd) != 0) return -1;
        if (hd[1] != 0x2AU || hd[2] == 0U) return -1;
        ports = hd[2];
        chars = (uint16_t)hd[3] | ((uint16_t)hd[4] << 8);
        pwr_good = hd[5];
    } else {
        if (usb_control_xfer(xc, hub, 0xA0U, 0x06U, 0x2900U, 0U, 7U, hd) != 0) return -1;
        if (hd[1] != 0x29U || hd[2] == 0U) return -1;
        ports = hd[2];
        chars = (uint16_t)hd[3] | ((uint16_t)hd[4] << 8);
        pwr_good = hd[5];
        /* USB 2 hub descriptor: DeviceRemovable and PortPwrCtrlMask are
         * bitmaps (one bit per port), not one byte per port. */
        uint16_t len = (uint16_t)(7U + 2U * (((uint16_t)ports + 8U) / 8U));
        if (len > sizeof(hd)) len = (uint16_t)sizeof(hd);
        memset(hd, 0, sizeof(hd));
        if (usb_control_xfer(xc, hub, 0xA0U, 0x06U, 0x2900U, 0U, len, hd) != 0) return -1;
        if (hd[1] != 0x29U) return -1;
    }
    if (ports == 0U) return -1;
    if (ports > MAX_HUB_PORTS) ports = MAX_HUB_PORTS;
    *ports_out = ports;
    *pwr_out = pwr_good;
    *tt_think_out = (uint8_t)((chars >> 5) & 3U);
    *ss_out = ss ? 1U : 0U;
    return 0;
}

static int hub_wait_connected(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint8_t p,
                              uint64_t timeout_ms, uint16_t *st_out, uint16_t *chg_out) {
    uint16_t st = 0, chg = 0;
    uint64_t deadline = mono_ms() + timeout_ms;
    if (hub_port_status(xc, hub, p, &st, &chg) != 0) return -1;
    if ((st & 0x0001U) == 0U) {
        sleep_us(100000); /* debounce before declaring an empty port */
        if (hub_port_status(xc, hub, p, &st, &chg) != 0) return -1;
        if ((st & 0x0001U) == 0U) return -1;
    }
    uint64_t stableSince = mono_ms();
    for (;;) {
        if (hub_port_status(xc, hub, p, &st, &chg) != 0) return -1;
        if ((st & 0x0001U) == 0U) {
            stableSince = 0;
        } else if (stableSince == 0) {
            stableSince = mono_ms();
        } else if (mono_ms() - stableSince >= 100ULL) {
            *st_out = st; *chg_out = chg;
            return 0;
        }
        if (mono_ms() >= deadline) return -1;
        sleep_us(10000);
    }
}

static int hub_reset_port(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint8_t p,
                          uint16_t *st_out) {
    if (hub_set_feature(xc, hub, 4U, p) != 0) return -1; /* PORT_RESET */
    uint64_t deadline = mono_ms() + (uint64_t)HUB_TIMEOUT_MS * 2ULL;
    for (;;) {
        uint16_t st = 0, chg = 0;
        if (hub_port_status(xc, hub, p, &st, &chg) != 0) return -1;
        uint32_t enabled = (st & 0x0001U) != 0U && (st & 0x0002U) != 0U && (st & 0x0010U) == 0U;
        uint32_t resetChange = (chg & 0x0010U) != 0U;
        if (enabled && resetChange) {
            if (hub_clear_feature(xc, hub, 20U, p) != 0) return -1; /* C_PORT_RESET */
            sleep_us(10000);
            if (hub_port_status(xc, hub, p, &st, &chg) != 0) return -1;
            if ((st & 0x0001U) != 0U && (st & 0x0002U) != 0U) {
                *st_out = st;
                return 0;
            }
            return -1;
        }
        if (mono_ms() >= deadline) return -1;
        sleep_us(5000);
    }
}

static struct usb_dev_info *store_adopted(struct usb_dev_info *dev) {
    if (g_dev_pool_n >= MAX_OWNED_DEVS) return NULL;
    g_dev_pool[g_dev_pool_n] = *dev;
    return &g_dev_pool[g_dev_pool_n++];
}

static void adopt_child_device(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    int keep = dev->is_hub ? 1 : 0;
    int hid_ok = 0, msc_ok = 0, uac_ok = 0;
    if (dev->has_uac && !g_uac) {
        if (uac_init(xc, dev) == 0) {
            uac_ok = 1;
        } else {
            DIAG_WARN("[xhci_drv] WARN: UAC audio init failed slot=%u\n", dev->slot_id);
        }
    }
    if ((dev->has_hid_kbd && !g_kbd) || (dev->has_hid_mouse && !g_mouse)) {
        if (hid_boot_init(xc, dev) == 0) {
            hid_ok = 1;
        } else {
            DIAG_WARN("[xhci_drv] WARN: HID init failed slot=%u\n", dev->slot_id);
        }
    }
    if (dev->has_msc) {
        if (msc_init(xc, dev) == 0) {
            if (g_has_boot_id) {
                int match = msc_match_boot_identity(xc, dev);
                if (match == 1) {
                    g_msc_match_count++;
                    if (g_msc_match_count == 1) {
                        msc_ok = 1;
                        printf("[xhci_drv] BOT mass storage slot=%u rootport=%u route=0x%x sectors=%u bytes=%llu part=%llu\n",
                               dev->slot_id, dev->root_port, dev->route, dev->sector_size,
                               (unsigned long long)dev->capacity_bytes, (unsigned long long)dev->part_lba);
                    } else {
                        g_duplicate_msc = 1;
                        DIAG_WARN("[xhci_drv] WARN: duplicate USB boot identity slot=%u\n", dev->slot_id);
                    }
                } else if (match < 0) {
                    DIAG_WARN("[xhci_drv] WARN: ignoring USB disk slot=%u: invalid/ambiguous GPT identity\n", dev->slot_id);
                } else {
                    DIAG_WARN("[xhci_drv] WARN: ignoring USB disk slot=%u: boot identity mismatch\n", dev->slot_id);
                }
            } else {
                if (g_has_msc || msc_ok) {
                    g_ambiguous_msc = 1;
                } else {
                    msc_ok = 1;
                    printf("[xhci_drv] BOT mass storage slot=%u rootport=%u route=0x%x sectors=%u bytes=%llu\n",
                           dev->slot_id, dev->root_port, dev->route, dev->sector_size,
                           (unsigned long long)dev->capacity_bytes);
                }
            }
        } else {
            DIAG_WARN("[xhci_drv] WARN: BOT MSC init failed slot=%u\n", dev->slot_id);
        }
    }
    if (hid_ok || msc_ok || uac_ok) {
        struct usb_dev_info *canon = store_adopted(dev);
        if (canon == NULL) {
            DIAG_WARN("[xhci_drv] WARN: device table full; dropping slot=%u\n", dev->slot_id);
            release_device_slot(xc, dev);
            return;
        }
        if (uac_ok) {
            g_uac = canon;
            g_has_uac = 1;
            keep = 1;
            printf("[xhci_drv] USB Audio (UAC) slot=%u iface=%u alt=%u ep_dci=%u mps=%u\n",
                   canon->slot_id, canon->uac_iface, canon->uac_alt, canon->uac_ep_dci, canon->uac_mps);
        }
        if (hid_ok) {
            if (canon->has_hid_mouse) g_mouse = canon;
            else { g_kbd = canon; g_has_kbd = 1; }
            keep = 1;
            printf("[xhci_drv] HID %s slot=%u rootport=%u route=0x%x irq_ep=%u\n",
                   canon->has_hid_mouse ? "mouse" : "keyboard",
                   canon->slot_id, canon->root_port, canon->route, canon->hid_ep_configured);
        }
        if (msc_ok) {
            g_msc = canon;
            g_has_msc = 1;
            keep = 1;
        }
    }
    if (!keep) {
        release_device_slot(xc, dev);
    }
}

static int enumerate_hub_children(struct xhci_ctrl *xc, struct usb_dev_info *hub) {
    if (hub->tier > 4U) {
        DIAG_WARN("[xhci_drv] WARN: hub slot=%u at route-depth limit tier=%u\n", hub->slot_id, hub->tier);
        return -1;
    }
    uint8_t ports = 0U, pwr_good = 0U, desc_tt = 0U, is_ss = 0U;
    if (read_hub_descriptor(xc, hub, &ports, &pwr_good, &desc_tt, &is_ss) != 0) {
        DIAG_WARN("[xhci_drv] WARN: hub descriptor failed slot=%u\n", hub->slot_id);
        return -1;
    }
    hub->is_hub = 1U;
    hub->hub_ports = ports;
    hub->hub_ss = is_ss;
    if (hub->speed == 3U) hub->tt_think = desc_tt;
    if (update_slot_context(xc, hub) != 0) {
        DIAG_WARN("[xhci_drv] WARN: hub slot context update failed slot=%u\n", hub->slot_id);
        return -1;
    }
    if (hub->speed >= 4U) {
        if (usb_control_xfer(xc, hub, 0x20U, 0x0CU, (uint16_t)hub->tier, 0U, 0U, NULL) != 0) {
            DIAG_WARN("[xhci_drv] WARN: SET_HUB_DEPTH failed slot=%u\n", hub->slot_id);
            return -1;
        }
    }
    uint8_t pwr_fail[MAX_HUB_PORTS + 1];
    memset(pwr_fail, 0, sizeof(pwr_fail));
    for (uint8_t p = 1U; p <= ports; p++) {
        if (hub_set_feature(xc, hub, 8U, p) != 0) pwr_fail[p] = 1U; /* PORT_POWER */
    }
    uint64_t pwr_ms = (uint64_t)pwr_good * 2ULL;
    if (pwr_ms < 20ULL) pwr_ms = 20ULL;
    if (pwr_ms > 1000ULL) pwr_ms = 1000ULL;
    sleep_us((long)pwr_ms * 1000L);

    for (uint8_t p = 1U; p <= ports; p++) {
        if (pwr_fail[p]) continue;
        uint16_t st = 0, chg = 0;
        if (hub_wait_connected(xc, hub, p, 1000ULL, &st, &chg) != 0) continue;
        if (hub_clear_feature(xc, hub, 16U, p) != 0) { /* C_PORT_CONNECTION */
            DIAG_WARN("[xhci_drv] WARN: hub slot=%u port=%u clear connection failed\n", hub->slot_id, p);
            continue;
        }
        if (hub_reset_port(xc, hub, p, &st) != 0) {
            DIAG_WARN("[xhci_drv] WARN: hub slot=%u port=%u reset timeout\n", hub->slot_id, p);
            continue;
        }
        uint8_t child_speed = 1U;
        if (hub->speed >= 4U) {
            child_speed = 4U; /* SuperSpeed */
        } else if ((st & 0x0400U) != 0U) {
            child_speed = 3U; /* high speed */
        } else if ((st & 0x0200U) != 0U) {
            child_speed = 2U; /* low speed */
        } else {
            child_speed = 1U; /* full speed */
        }
        uint8_t child_tier = (uint8_t)(hub->tier + 1U);
        if (child_tier > 5U) continue;
        uint8_t tt_slot = 0U, tt_port = 0U;
        if (child_speed < 3U) {
            if (hub->speed == 3U) {
                tt_slot = hub->slot_id;
                tt_port = p;
            } else if (hub->tt_hub_slot != 0U) {
                tt_slot = hub->tt_hub_slot;
                tt_port = hub->tt_port;
            }
        }
        uint32_t route = make_child_route(hub, p);
        struct usb_dev_info child;
        if (address_usb_device(xc, child_speed, hub->root_port, hub->slot_id, p,
                               child_tier, route, tt_slot, tt_port, 0U, &child) != 0 ||
            child.slot_id == 0U) {
            release_device_slot(xc, &child);
            DIAG_WARN("[xhci_drv] WARN: hub slot=%u port=%u enum failed speed=%u route=0x%x\n",
                   hub->slot_id, p, child_speed, route);
            continue;
        }
        printf("[xhci_drv] hub slot=%u port=%u -> slot=%u speed=%u route=0x%x hub=%d kbd=%d msc=%d\n",
               hub->slot_id, p, child.slot_id, child.speed, child.route,
               child.is_hub, child.has_hid_kbd, child.has_msc);
        adopt_child_device(xc, &child);
        if (child.is_hub && child.slot_id != 0U) {
            if (child.tier < 5U) {
                if (enumerate_hub_children(xc, &child) != 0) {
                    DIAG_WARN("[xhci_drv] WARN: nested hub enumerate failed slot=%u\n", child.slot_id);
                    release_device_slot(xc, &child);
                }
            } else {
                DIAG_WARN("[xhci_drv] WARN: hub slot=%u beyond five-nibble route limit\n", child.slot_id);
                release_device_slot(xc, &child);
            }
        }
        if (xc->fatal) break;
    }
    return xc->fatal ? -1 : 0;
}

static void scan_controller_devices(struct xhci_ctrl *xc) {
    for (uint8_t p = 1U; p <= xc->max_ports; p++) {
        if (xc->fatal) break;
        uint32_t portsc_reg = XHCI_OP_PORTSC(p);
        uint32_t portsc = mmio_r32(xc->op_base + portsc_reg);
        if ((portsc & XHCI_PORTSC_CCS) == 0U) continue;
        if ((portsc & XHCI_PORTSC_PED) == 0U) {
            uint32_t val = (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PR;
            mmio_w32(xc->op_base + portsc_reg, val);
            int enabled = 0;
            uint64_t deadline = mono_ms() + (uint64_t)HUB_TIMEOUT_MS;
            while (mono_ms() < deadline) {
                portsc = mmio_r32(xc->op_base + portsc_reg);
                if ((portsc & XHCI_PORTSC_PR) == 0 && (portsc & XHCI_PORTSC_PED) != 0) { enabled = 1; break; }
                __builtin_ia32_pause();
            }
            if (!enabled) { DIAG_WARN("[xhci_drv] WARN: root port %u reset timeout\n", p); continue; }
            mmio_w32(xc->op_base + portsc_reg,
                     (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PRC);
        }
        portsc = mmio_r32(xc->op_base + portsc_reg);
        uint8_t speed = (uint8_t)((portsc & XHCI_PORTSC_SPEED_MASK) >> XHCI_PORTSC_SPEED_SHIFT);
        struct usb_dev_info dev;
        if (address_usb_device(xc, speed, p, 0U, 0U, 0U, 0U, 0U, 0U, 0U, &dev) != 0 || dev.slot_id == 0U) {
            release_device_slot(xc, &dev);
            DIAG_WARN("[xhci_drv] WARN: root port %u enum failed speed=%u\n", p, speed);
            continue;
        }
        printf("[xhci_drv] root port %u -> slot=%u speed=%u hub=%d kbd=%d msc=%d\n",
               p, dev.slot_id, dev.speed, dev.is_hub, dev.has_hid_kbd, dev.has_msc);
        adopt_child_device(xc, &dev);
        if (dev.is_hub && dev.slot_id != 0U) {
            if (enumerate_hub_children(xc, &dev) != 0) {
                DIAG_WARN("[xhci_drv] WARN: hub enumerate failed slot=%u\n", dev.slot_id);
                release_device_slot(xc, &dev);
            }
        }
    }
}

static void reset_device_globals(void) {
    g_dev_pool_n = 0;
    memset(g_dev_pool, 0, sizeof(g_dev_pool));
    g_kbd = NULL;
    g_msc = NULL;
    g_mouse = NULL;
    g_mouse_buttons = 0;
    memset(g_prev_report, 0, sizeof(g_prev_report));
    g_has_kbd = 0;
    g_has_msc = 0;
    g_ambiguous_msc = 0;
    g_duplicate_msc = 0;
    g_msc_match_count = 0;
}

static int release_controller(struct xhci_ctrl *xc) {
    if (xc->info.handle == 0U) return 1;
    int ok = 1;
    if (xc->op_base != 0ULL) {
        mmio_w32(xc->op_base + XHCI_OP_USBCMD, 0U);
        int halted = 0;
        for (int i = 0; i < 500000; i++) {
            if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) { halted = 1; break; }
            __builtin_ia32_pause();
        }
        if (!halted) {
            DIAG_WARN("[xhci_drv] WARN: controller halt timeout handle=0x%x\n", xc->info.handle);
            ok = 0;
        }
    }
    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)xc->info.handle, (long)&fi) != 0) {
        DIAG_WARN("[xhci_drv] WARN: VFIO release failed handle=0x%x errno=%d\n", xc->info.handle, errno);
        ok = 0;
    }
    if (fi.fault_count != 0) {
        printf("[xhci_drv] IOMMU total=%llu last_sid=%04x reason=%u addr=%llx\n",
               (unsigned long long)fi.fault_count, fi.last_fault_sid, fi.last_fault_reason,
               (unsigned long long)fi.last_fault_addr);
        ok = 0;
    }
    xc->info.handle = 0U;
    return ok;
}

static int init_controller(
    struct xhci_ctrl *xc, uint32_t bdf, uint16_t sid, long ring_va
) {
    memset(xc, 0, sizeof(*xc));
    long claim_rc = syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdf, (long)&xc->info, 0L);
    if (claim_rc < 0) {
        DIAG_WARN("[xhci_drv] WARN: claim failed bdf=%04x rc=%ld errno=%d\n", sid, claim_rc, errno);
        return -1;
    }
    if (xc->info.bdf != sid || xc->info.class_code != 0x0c0330U) {
        DIAG_WARN("[xhci_drv] WARN: claim metadata mismatch bdf=%04x info.bdf=%04x cls=%x msix=%u\n",
               sid, xc->info.bdf, xc->info.class_code, xc->info.has_msix);
        (void)release_controller(xc);
        return -1;
    }
    print_pci_state("pci-claimed");
    xc->ring_ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    xc->cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);
    if (xc->info.has_msix) {
        long bind_rc = syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)xc->info.handle, 0L, (long)XHCI_IRQ_COOKIE);
        if (bind_rc != 0) {
            DIAG_WARN("[xhci_drv] WARN: bind irq failed bdf=%04x rc=%ld errno=%d\n", sid, bind_rc, errno);
            (void)release_controller(xc);
            return -1;
        }
    } else {
        printf("[xhci_drv] INFO: controller %04x has no MSI-X; using event-ring polling\n", sid);
    }
    if (xhci_hw_init(xc) != 0) {
        DIAG_WARN("[xhci_drv] WARN: hw init failed bdf=%04x handle=0x%x\n", sid, xc->info.handle);
        (void)release_controller(xc);
        return -1;
    }
    printf("[xhci_drv] controller %04x handle=0x%x ready\n", sid, xc->info.handle);
    scan_controller_devices(xc);
    if (xc->fatal) {
        DIAG_WARN("[xhci_drv] WARN: controller %04x entered fatal state during enumeration\n", sid);
        (void)release_controller(xc);
        return -1;
    }
    return 0;
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

// /etc/usb_root_id format:
//   part=<1-based GPT entry index>
//   guid=<32 hex digits of the on-disk partition unique GUID>
// Returns 1 valid, 0 absent, -1 malformed.
static int read_boot_identity(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return (errno == ENOENT) ? 0 : -1;
    char buf[256];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    int gotPart = 0, gotGuid = 0, part = 0;
    char *p = buf;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
        if (!*p) break;
        if (strncmp(p, "part=", 5) == 0) {
            p += 5;
            if (*p < '0' || *p > '9') return -1;
            part = 0;
            int digits = 0;
            while (*p >= '0' && *p <= '9') {
                part = part * 10 + (*p - '0');
                if (++digits > 4) return -1;
                p++;
            }
            if (part < 1 || part > 128) return -1;
            gotPart = 1;
        } else if (strncmp(p, "guid=", 5) == 0) {
            p += 5;
            for (int i = 0; i < 16; i++) {
                int hi = hex_nibble(p[0]);
                int lo = hex_nibble(p[1]);
                if (hi < 0 || lo < 0) return -1;
                g_boot_id[i] = (uint8_t)((hi << 4) | lo);
                p += 2;
            }
            if (*p != '\0' && *p != '\r' && *p != '\n' && *p != ' ' && *p != '\t') return -1;
            gotGuid = 1;
        } else {
            return -1;
        }
        while (*p && *p != '\n') p++;
    }
    if (!gotPart || !gotGuid) return -1;
    g_boot_part = part;
    g_has_boot_id = 1;
    return 1;
}

static struct lexfs_shm_hdr *resmgr_slot_hdr(uint8_t *shm, uint32_t cslot) {
    uint32_t page_idx = 1U + (cslot / 6U);
    uint32_t off = (cslot % 6U) * 640U;
    return (struct lexfs_shm_hdr *)(shm + page_idx * 4096U + off);
}

static int resmgr_is_root_path(const struct lexfs_shm_hdr *hdr) {
    if (hdr->path_len == 0U) return 1;
    if (hdr->path_len == 1U && hdr->path[0] == (uint8_t)'/') return 1;
    return 0;
}

static void handle_resmgr_req(uint8_t *res_shm, uint8_t *data_arena, uint32_t cslot, int *stop_now) {
    struct lexfs_shm_hdr *hdr = resmgr_slot_hdr(res_shm, cslot);
    uint8_t *dbuf = data_arena + (size_t)cslot * LEXFS_DATA_SLOT_SPAN;

    hdr->resp_status = 0;
    hdr->resp_ino = DEV_SDA_INO;
    hdr->resp_mode = DEV_SDA_MODE;
    hdr->resp_size = g_msc->capacity_bytes;
    hdr->resp_nlink = 1U;
    hdr->resp_data_len = 0U;
    hdr->resp_next_cursor = 0ULL;

    switch (hdr->op) {
    case LEXFS_OP_LOOKUP:
    case LEXFS_OP_STAT:
        if (!resmgr_is_root_path(hdr) && hdr->ino == 0U) {
            hdr->resp_status = -ENOENT;
        } else {
            hdr->resp_status = 0;
            hdr->resp_ino = DEV_SDA_INO;
            hdr->resp_mode = DEV_SDA_MODE;
            hdr->resp_size = g_msc->capacity_bytes;
            hdr->resp_nlink = 1U;
        }
        break;

    case LEXFS_OP_OPEN_CREATE:
        if (!resmgr_is_root_path(hdr)) {
            hdr->resp_status = -ENOENT;
        } else if ((hdr->flags & (uint32_t)O_DIRECTORY) != 0U) {
            hdr->resp_status = -ENOTDIR;
        } else {
            hdr->resp_status = 0;
            hdr->resp_ino = DEV_SDA_INO;
            hdr->resp_mode = DEV_SDA_MODE;
            hdr->resp_size = g_msc->capacity_bytes;
            hdr->resp_nlink = 1U;
            hdr->resp_next_cursor = LEXFS_POLL_CURSOR_VALID | (uint64_t)(POLLIN | POLLOUT);
        }
        break;

    case LEXFS_OP_READ:
        if (g_msc->io_failed) {
            hdr->resp_status = -EIO;
        } else if (hdr->length == 0ULL || hdr->offset >= g_msc->capacity_bytes) {
            hdr->resp_status = 0;
            hdr->resp_data_len = 0U;
        } else {
            uint64_t avail = g_msc->capacity_bytes - hdr->offset;
            uint64_t take = hdr->length;
            if (take > avail) take = avail;
            if (take > (uint64_t)LEXFS_DATA_MAX) take = (uint64_t)LEXFS_DATA_MAX;
            int rc = msc_rw(g_msc->ctrl, g_msc, MSC_OP_READ, hdr->offset, (uint32_t)take, dbuf);
            if (rc < 0) {
                hdr->resp_status = rc;
                hdr->resp_data_len = 0U;
            } else {
                hdr->resp_status = (int64_t)take;
                hdr->resp_data_len = (uint32_t)take;
            }
        }
        break;

    case LEXFS_OP_WRITE:
        if (g_msc->io_failed) {
            hdr->resp_status = -EIO;
        } else if (hdr->length == 0ULL) {
            hdr->resp_status = 0;
            hdr->resp_next_cursor = hdr->offset;
        } else if (hdr->offset >= g_msc->capacity_bytes) {
            hdr->resp_status = -ENOSPC;
        } else {
            uint64_t avail = g_msc->capacity_bytes - hdr->offset;
            uint64_t take = hdr->length;
            if (take > avail) take = avail;
            if (take > (uint64_t)LEXFS_DATA_MAX) take = (uint64_t)LEXFS_DATA_MAX;
            int rc = msc_rw(g_msc->ctrl, g_msc, MSC_OP_WRITE, hdr->offset, (uint32_t)take, dbuf);
            if (rc < 0) {
                hdr->resp_status = rc;
            } else {
                hdr->resp_status = (int64_t)take;
                hdr->resp_next_cursor = hdr->offset + take;
            }
        }
        break;

    case LEXFS_OP_SYNC:
        if (g_msc->io_failed) {
            hdr->resp_status = -EIO;
        } else {
            hdr->resp_status = msc_flush(g_msc->ctrl, g_msc);
        }
        break;

    case LEXFS_OP_IOCTL: {
        uint32_t cmd = (uint32_t)hdr->offset;
        if (cmd == (uint32_t)BLKGETSIZE64) {
            if (hdr->length < sizeof(uint64_t)) {
                hdr->resp_status = -EINVAL;
            } else {
                uint64_t cap = g_msc->capacity_bytes;
                memcpy(dbuf, &cap, sizeof(cap));
                hdr->resp_data_len = (uint32_t)sizeof(cap);
                hdr->resp_status = 0;
            }
        } else if (cmd == (uint32_t)BLKSSZGET) {
            if (hdr->length < sizeof(uint32_t)) {
                hdr->resp_status = -EINVAL;
            } else {
                uint32_t ss = g_msc->sector_size;
                memcpy(dbuf, &ss, sizeof(ss));
                hdr->resp_data_len = (uint32_t)sizeof(ss);
                hdr->resp_status = 0;
            }
        } else {
            hdr->resp_status = -ENOTTY;
        }
        break;
    }

    case LEXFS_OP_POLL:
        hdr->resp_status = (int64_t)(POLLIN | POLLOUT);
        break;

    case LEXFS_OP_CLOSE_INODE:
    case LEXFS_OP_PROC_EXIT:
        hdr->resp_status = 0;
        break;

    case LEXFS_OP_SHUTDOWN:
        hdr->resp_status = 0;
        *stop_now = 1;
        break;

    default:
        hdr->resp_status = -ENOSYS;
        break;
    }
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int ready_wr_fd = -1, stop_rd_fd = -1, numArgs = 0;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--require-boot-id") == 0) {
            g_require_boot_id = 1;
        } else if (strcmp(argv[i], "--desktop-input") == 0) {
            g_desktop_input = 1;
        } else if (argv[i][0] >= '0' && argv[i][0] <= '9' && numArgs < 2) {
            if (numArgs == 0) ready_wr_fd = atoi(argv[i]);
            else stop_rd_fd = atoi(argv[i]);
            numArgs++;
        }
    }
    g_stop_rd_fd = stop_rd_fd;
    if (stop_rd_fd >= 0) {
        (void)fcntl(stop_rd_fd, F_SETFL, fcntl(stop_rd_fd, F_GETFL, 0) | O_NONBLOCK);
    }
    int idres = read_boot_identity("/etc/usb_root_id");
    if (g_require_boot_id) {
        if (idres != 1) {
            DIAG_FAIL("[xhci_drv] FAIL: missing or malformed boot identity (/etc/usb_root_id)\n");
            return 1;
        }
    } else if (idres < 0) {
        DIAG_FAIL("[xhci_drv] FAIL: malformed boot identity (/etc/usb_root_id)\n");
        return 1;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        DIAG_FAIL("[xhci_drv] FAIL: SETUP_RINGS errno=%d\n", errno);
        return 1;
    }
    uint32_t bdfs[16];
    uint16_t sids[16];
    int n_ctrl = collect_free_xhci(bdfs, sids, 16);
    if (n_ctrl == -2) {
        DIAG_FAIL("[xhci_drv] FAIL: /proc/pci listing exceeded controller cap\n");
        return 1;
    }
    if (n_ctrl < 0) {
        DIAG_FAIL("[xhci_drv] FAIL: /proc/pci read error errno=%d\n", errno);
        return 1;
    }
    if (n_ctrl == 0) {
        DIAG_FAIL("[xhci_drv] FAIL: no free xHCI in /proc/pci\n");
        return 1;
    }

    struct xhci_ctrl ctrls[16];
    int kept = 0;
    g_ctrls = ctrls;
    g_ctrl_count = 0;
    reset_device_globals();
    for (int i = 0; i < n_ctrl && kept < 16; i++) {
        int before_mouse = (g_mouse != NULL);
        int before_kbd = (g_kbd != NULL);
        int before_msc = (g_msc != NULL);
        struct xhci_ctrl *slot = &ctrls[kept];
        g_ctrl_count = kept + 1;
        if (init_controller(slot, bdfs[i], sids[i], ring_va) != 0) {
            DIAG_WARN("[xhci_drv] WARN: controller %02x:%02x.%x init failed\n",
                   (bdfs[i] >> 16) & 0xff, (bdfs[i] >> 8) & 0xff, bdfs[i] & 0xff);
            g_ctrl_count = kept;
            continue;
        }
        int gained = ((!before_mouse && g_mouse) || (!before_kbd && g_kbd != NULL) || (!before_msc && g_msc != NULL));
        if (!gained) {
            if (!release_controller(slot)) {
                DIAG_WARN("[xhci_drv] WARN: rejected controller release incomplete\n");
            }
            g_ctrl_count = kept;
            continue;
        }
        kept++;
    }
    g_ctrl_count = kept;
    if (g_duplicate_msc) {
        DIAG_FAIL("[xhci_drv] FAIL: duplicate USB boot identity on multiple disks\n");
        return 1;
    }
    if (g_ambiguous_msc) {
        DIAG_FAIL("[xhci_drv] FAIL: ambiguous USB disks without boot identity (/etc/usb_root_id)\n");
        return 1;
    }
    if (g_require_boot_id && !g_has_msc) {
        DIAG_FAIL("[xhci_drv] FAIL: required boot storage not found (kbd=%d msc=%d)\n", g_has_kbd, g_has_msc);
        return 1;
    }
    if (!g_has_kbd && !g_mouse && !g_has_msc && !g_has_uac) {
        DIAG_FAIL("[xhci_drv] FAIL: missing device (kbd=%d msc=%d uac=%d)\n", g_has_kbd, g_has_msc, g_has_uac);
        return 1;
    }

    uint8_t *res_shm = NULL;
    uint8_t *res_path_arena = NULL;
    uint8_t *res_data_arena = NULL;
    struct lexfs_chan_ctrl *res_ctrl = NULL;
    long fs_handle = -1;
    if (g_has_msc) {
        res_shm = (uint8_t *)mmap(NULL, LEXFS_SHM_V4_SIZE, PROT_READ | PROT_WRITE,
                                  MAP_SHARED | MAP_ANONYMOUS, -1, 0);
        if (res_shm == MAP_FAILED) {
            DIAG_FAIL("[xhci_drv] FAIL: resmgr shm mmap errno=%d\n", errno);
            return 1;
        }
        memset(res_shm, 0, LEXFS_SHM_V4_SIZE);
        res_path_arena = (uint8_t *)mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_PATH_SLOT_SPAN,
                                         PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        res_data_arena = (uint8_t *)mmap(NULL, (size_t)LEXFS_CHAN_SLOTS * LEXFS_DATA_SLOT_SPAN,
                                         PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (res_path_arena == MAP_FAILED || res_data_arena == MAP_FAILED) {
            DIAG_FAIL("[xhci_drv] FAIL: resmgr arena mmap errno=%d\n", errno);
            return 1;
        }
        res_ctrl = (struct lexfs_chan_ctrl *)(res_shm + 640);
        res_ctrl->path_arena_va = (uint64_t)(uintptr_t)res_path_arena;
        res_ctrl->data_arena_va = (uint64_t)(uintptr_t)res_data_arena;
        res_ctrl->bulk_wr_va = 0ULL;
        res_ctrl->bulk_rd_va = 0ULL;
        fs_handle = syscall(SYS_LEXELL_FS_MOUNT, "/dev/sda", res_shm,
                            (long)(LEXFS_MOUNT_F_V4 | LEXFS_MOUNT_F_RESMGR));
        if (fs_handle <= 0) {
            DIAG_FAIL("[xhci_drv] FAIL: FS_MOUNT(/dev/sda) rc=%ld errno=%d\n", fs_handle, errno);
            return 1;
        }
    }

    write_boot_diag_status();
    if (g_has_uac) uac_setup_socket();
    printf("[xhci_drv] READY hid=%d storage=%d uac=%d\n", g_has_kbd ? 1 : 0, g_has_msc ? 1 : 0, g_has_uac ? 1 : 0);
    if (ready_wr_fd >= 0) {
        (void)write(ready_wr_fd, "READY\n", 6);
        close(ready_wr_fd);
    }

    uint64_t next_kbd_ns = 0ULL;
    struct timespec now_ts;
    clock_gettime(CLOCK_MONOTONIC, &now_ts);
    next_kbd_ns = (uint64_t)now_ts.tv_sec * 1000000000ULL + (uint64_t)now_ts.tv_nsec;
    int stop_now = 0;
    int storage_failed = 0;
    while (!stop_now) {
        int did_work = 0;
        if (stop_requested()) { stop_now = 1; break; }
        for (int ci = 0; ci < g_ctrl_count; ci++) {
            if (g_ctrls[ci].ring_ctrl != NULL) drain_lexring_cqs(&g_ctrls[ci]);
        }
        poll_hid_events_other(NULL);
        if (g_has_uac) uac_service();
        if (res_ctrl != NULL && fs_handle > 0) {
            uint32_t head = __atomic_load_n(&res_ctrl->req_head, __ATOMIC_ACQUIRE);
            uint32_t tail = __atomic_load_n(&res_ctrl->req_tail, __ATOMIC_ACQUIRE);
            int handled = 0;
            while (head != tail) {
                uint32_t cslot = res_ctrl->req_ring[head & 31U];
                head++;
                __atomic_store_n(&res_ctrl->req_head, head, __ATOMIC_RELEASE);
                if (cslot < LEXFS_CHAN_SLOTS) {
                    handle_resmgr_req(res_shm, res_data_arena, cslot, &stop_now);
                    res_ctrl->resp_ring[res_ctrl->resp_tail & 31U] = cslot;
                    __atomic_store_n(&res_ctrl->resp_tail, res_ctrl->resp_tail + 1U, __ATOMIC_RELEASE);
                    handled = 1;
                }
                if (g_msc->io_failed) {
                    DIAG_FAIL("[xhci_drv] FAIL: storage recovery failed; detaching block backend\n");
                    storage_failed = 1;
                    stop_now = 1;
                    break;
                }
                tail = __atomic_load_n(&res_ctrl->req_tail, __ATOMIC_ACQUIRE);
            }
            if (handled) {
                (void)syscall(SYS_LEXELL_FS_POLL, fs_handle, 2L);
                did_work = 1;
            }
        }
        if (g_has_kbd && !g_kbd->hid_ep_configured) {
            clock_gettime(CLOCK_MONOTONIC, &now_ts);
            uint64_t now_ns = (uint64_t)now_ts.tv_sec * 1000000000ULL + (uint64_t)now_ts.tv_nsec;
            if (now_ns >= next_kbd_ns) {
                hid_poll_and_inject(g_kbd->ctrl, g_kbd);
                next_kbd_ns = now_ns + 10000000ULL; /* 10 ms fallback poll */
                did_work = 1;
            }
        }
        if (!did_work) {
            sleep_us(500);
        }
    }

    if (stop_rd_fd >= 0) close(stop_rd_fd);

    int release_ok = 1;
    for (int c = 0; c < kept; c++) {
        struct xhci_ctrl *cx = &ctrls[c];
        int halted = 0;
        mmio_w32(cx->op_base + XHCI_OP_USBCMD, 0U);
        for (int i = 0; i < 500000; i++) {
            if ((mmio_r32(cx->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) { halted = 1; break; }
            __builtin_ia32_pause();
        }
        struct VfioFaultInfo fi;
        memset(&fi, 0, sizeof(fi));
        int need_irq = cx->info.has_msix != 0U;
        int seen_ok = (cx->irq_seen > 0ULL || cx->eint_seen > 0ULL);
        if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)cx->info.handle, (long)&fi) != 0 ||
            fi.fault_count != 0 || (need_irq && (fi.irq_count == 0 || !seen_ok)) || !halted) {
            DIAG_FAIL("[xhci_drv] FAIL: release ci=%d halt=%d faults=%llu irq=%llu seen=%llu eint=%llu\n", c,
                   halted, (unsigned long long)fi.fault_count, (unsigned long long)fi.irq_count,
                   (unsigned long long)cx->irq_seen, (unsigned long long)cx->eint_seen);
            release_ok = 0;
        }
    }
    if (!release_ok || storage_failed) return 1;
    printf("[xhci_drv] release ok controllers=%d\n", kept);
    return 0;
}
