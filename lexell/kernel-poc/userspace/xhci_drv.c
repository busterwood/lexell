/* userspace/xhci_drv.c
 * Ring-3 IOMMU-fenced xHCI USB 3.x Host Controller Daemon over LexVFIO.
 *
 * Supports:
 *   - USB 2.0/3.x hubs (nested, multi-port; boot-time enumeration)
 *   - USB HID boot keyboard -> kernel TTY byte injection (SYS_LEXELL_TTY_INJECT)
 *   - USB BOT mass storage -> kernel /dev/sda block device via shared memory
 *     (SYS_LEXELL_USB_BLK_ATTACH / SYS_LEXELL_USB_BLK_KICK)
 *
 * CLI: xhci_drv [ready_wr_fd [stop_rd_fd]]
 */
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      450L
#define SYS_LEXELL_PARK             451L
#define SYS_LEXELL_VFIO_CLAIM       460L
#define SYS_LEXELL_VFIO_BIND_IRQ    461L
#define SYS_LEXELL_VFIO_RELEASE     462L
#define SYS_LEXELL_USB_BLK_ATTACH   476L
#define SYS_LEXELL_USB_BLK_KICK     477L
#define SYS_LEXELL_TTY_INJECT       478L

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
#define XHCI_CMD_INTE               (1U << 2)
#define XHCI_STS_HCH                (1U << 0)
#define XHCI_STS_EINT               (1U << 3)
#define XHCI_STS_CNR                (1U << 11)

#define XHCI_PORTSC_CCS             (1U << 0)
#define XHCI_PORTSC_PED             (1U << 1)
#define XHCI_PORTSC_PR              (1U << 4)
#define XHCI_PORTSC_SPEED_SHIFT     10
#define XHCI_PORTSC_SPEED_MASK      (0xFU << 10)
#define XHCI_PORTSC_PRC             (1U << 21)
#define XHCI_PORTSC_W1C_MASK        0x00FE0000U

#define XHCI_INTR_IMAN              0x00U
#define XHCI_INTR_IMOD              0x04U
#define XHCI_INTR_ERSTSZ            0x08U
#define XHCI_INTR_ERSTBA            0x10U
#define XHCI_INTR_ERDP              0x18U

#define TRB_TYPE_NORMAL             1U
#define TRB_TYPE_SETUP_STAGE        2U
#define TRB_TYPE_DATA_STAGE         3U
#define TRB_TYPE_STATUS_STAGE       4U
#define TRB_TYPE_LINK               6U
#define TRB_TYPE_ENABLE_SLOT        9U
#define TRB_TYPE_ADDRESS_DEVICE     11U
#define TRB_TYPE_CONFIG_EP          12U
#define TRB_TYPE_EVAL_CONTEXT       13U
#define TRB_TYPE_NOOP_CMD           23U
#define TRB_TYPE_TRANSFER_EVENT     32U
#define TRB_TYPE_CMD_COMPLETION     33U

#define TRB_CC_SUCCESS              1U
#define TRB_CC_SHORT_PACKET         13U

/* DMA layout within the 64 KiB LexVFIO DMA arena */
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
#define DMA_OFF_BULK_BUF            0xE000U
#define DMA_BULK_MAX                0x2000U

#define RING_TRB_COUNT              64U
#define MAX_SLOTS_SUPPORTED         12U
#define MAX_TR_RINGS                16U
#define MAX_HUBS                    8
#define MAX_HUB_PORTS               15

#define USB_BLK_SHM_MAGIC           0x4C585542U
#define USB_BLK_SHM_VERSION         1U
#define USB_BLK_SHM_PAGES           17
#define USB_BLK_DATA_MAX            (16U * 4096U)
#define USB_BLK_OP_NONE             0U
#define USB_BLK_OP_READ             1U
#define USB_BLK_OP_WRITE            2U

struct UsbBlkShmHdr {
    uint32_t magic;
    uint32_t version;
    volatile uint32_t reqSeq;
    volatile uint32_t respSeq;
    uint32_t op;
    int32_t  status;
    uint64_t offset;
    uint32_t length;
    uint32_t sectorSize;
    uint64_t capacityBytes;
    uint32_t pad0;
    uint32_t pad1;
};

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
    uint32_t next_tr_ring_idx;
    uint64_t irq_seen;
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
    uint32_t route;
    uint16_t ep0_mps;
    struct xhci_ring ep0_ring;
    int      has_hid_kbd;
    uint8_t  hid_iface;
    int      has_msc;
    uint8_t  bulk_in_dci;
    uint8_t  bulk_out_dci;
    uint16_t bulk_in_mps;
    uint16_t bulk_out_mps;
    uint8_t  bulk_in_burst;
    uint8_t  bulk_out_burst;
    struct xhci_ring bulk_in_ring;
    struct xhci_ring bulk_out_ring;
    uint32_t sector_size;
    uint64_t capacity_bytes;
};

static struct usb_dev_info g_kbd;
static struct usb_dev_info g_msc;
static int g_has_kbd = 0;
static int g_has_msc = 0;
static uint32_t g_scsi_tag = 1U;
static uint8_t g_prev_report[8];

static inline uint8_t mmio_r8(uint64_t addr) { return *(volatile uint8_t *)(uintptr_t)addr; }
static inline uint32_t mmio_r32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static inline void mmio_w32(uint64_t addr, uint32_t v) { *(volatile uint32_t *)(uintptr_t)addr = v; }
static inline void mmio_w64(uint64_t addr, uint64_t v) {
    mmio_w32(addr, (uint32_t)(v & 0xffffffffULL));
    mmio_w32(addr + 4ULL, (uint32_t)(v >> 32));
}
static inline uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static int collect_free_xhci(uint32_t *bdfs, uint16_t *sids, int max) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';
    int count = 0;
    char *line = buf;
    while (line && *line && count < max) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x0c0330") && strstr(line, "owner=free") && strstr(line, "msix=1")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                bdfs[count] = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                sids[count] = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                count++;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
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
    if (xc->next_tr_ring_idx >= MAX_TR_RINGS) return -1;
    uint32_t off = DMA_OFF_TR_RING_BASE + xc->next_tr_ring_idx * DMA_TR_RING_STRIDE;
    xc->next_tr_ring_idx++;
    init_ring(xc, r, off);
    return 0;
}

static void ring_push_trb(struct xhci_ring *r, uint64_t param, uint32_t status, uint32_t control_no_cycle) {
    uint32_t idx = r->enq;
    r->trbs[idx].param  = param;
    r->trbs[idx].status = status;
    __atomic_store_n(&r->trbs[idx].control, control_no_cycle | r->pcs, __ATOMIC_RELEASE);

    idx++;
    if (idx >= RING_TRB_COUNT - 1U) {
        r->trbs[RING_TRB_COUNT - 1U].param  = r->iova;
        r->trbs[RING_TRB_COUNT - 1U].status = 0U;
        __atomic_store_n(&r->trbs[RING_TRB_COUNT - 1U].control,
                         (TRB_TYPE_LINK << 10) | (1U << 1) | r->pcs, __ATOMIC_RELEASE);
        idx = 0U;
        r->pcs ^= 1U;
    }
    r->enq = idx;
}

static void ring_doorbell(struct xhci_ctrl *xc, uint32_t slot_id, uint32_t target) {
    __atomic_thread_fence(__ATOMIC_RELEASE);
    mmio_w32(xc->db_base + (uint64_t)slot_id * 4ULL, target);
}

static struct xhci_ctrl *g_ctrls = NULL;
static int g_ctrl_count = 0;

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

static int wait_xhci_event(struct xhci_ctrl *xc, int require_irq_cqe, struct xhci_trb *ev_out) {
    uint64_t irq_before = xc->irq_seen;
    int got_ev = 0;

    for (int outer = 0; outer < 200; outer++) {
        for (int spin = 0; spin < 200000; spin++) {
            drain_lexring_cqs(xc);
            if (!got_ev) {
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
                    uint64_t new_erdp = xc->info.dma_iova + DMA_OFF_EVENT_RING + (uint64_t)xc->ev_deq * 16ULL;
                    mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, new_erdp | (1ULL << 3));
                    mmio_w32(xc->intr0_base + XHCI_INTR_IMAN, 0x3U);
                    uint32_t sts = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
                    if (sts & XHCI_STS_EINT) {
                        mmio_w32(xc->op_base + XHCI_OP_USBSTS, XHCI_STS_EINT);
                    }
                    got_ev = 1;
                }
            }
            if (got_ev && (!require_irq_cqe || xc->irq_seen > irq_before)) {
                return 0;
            }
            __builtin_ia32_pause();
        }
        syscall(SYS_LEXELL_PARK);
    }
    return -1;
}

static int xhci_run_cmd(struct xhci_ctrl *xc, uint64_t param, uint32_t status, uint32_t control,
                        int require_irq_cqe, struct xhci_trb *ev_out) {
    ring_push_trb(&xc->cmd_ring, param, status, control);
    ring_doorbell(xc, 0U, 0U);
    for (;;) {
        if (wait_xhci_event(xc, require_irq_cqe, ev_out) != 0) return -1;
        uint32_t ev_type = (ev_out->control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_CMD_COMPLETION) {
            uint32_t cc = (ev_out->status >> 24) & 0xffU;
            return (cc == TRB_CC_SUCCESS) ? 0 : -1;
        }
    }
}

static int xhci_hw_init(struct xhci_ctrl *xc) {
    uint64_t cap = xc->info.bar0_va;
    uint8_t caplen = mmio_r8(cap + 0x00ULL);
    uint32_t hcsparams1 = mmio_r32(cap + 0x04ULL);
    uint32_t hccparams1 = mmio_r32(cap + 0x10ULL);
    uint32_t dboff = mmio_r32(cap + 0x14ULL) & ~0x3U;
    uint32_t rtsoff = mmio_r32(cap + 0x18ULL) & ~0x1fU;

    xc->cap_base   = cap;
    xc->op_base    = cap + caplen;
    xc->db_base    = cap + dboff;
    xc->rts_base   = cap + rtsoff;
    xc->intr0_base = xc->rts_base + 0x20ULL;
    xc->max_slots  = hcsparams1 & 0xffU;
    xc->max_ports  = (hcsparams1 >> 24) & 0xffU;
    xc->ctx_stride = ((hccparams1 >> 2) & 1U) ? 64U : 32U;

    uint32_t cmd = mmio_r32(xc->op_base + XHCI_OP_USBCMD);
    mmio_w32(xc->op_base + XHCI_OP_USBCMD, cmd & ~XHCI_CMD_RS);
    int halted = 0;
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) { halted = 1; break; }
        __builtin_ia32_pause();
    }
    if (!halted) return -1;

    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_HCRST);
    int ready = 0;
    for (int i = 0; i < 5000000; i++) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBCMD) & XHCI_CMD_HCRST) == 0 &&
            (mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_CNR) == 0) {
            ready = 1;
            break;
        }
        __builtin_ia32_pause();
    }
    if (!ready) return -1;

    memset((void *)(uintptr_t)xc->info.dma_va, 0, xc->info.dma_size);
    uint32_t slots_en = (xc->max_slots < MAX_SLOTS_SUPPORTED) ? xc->max_slots : MAX_SLOTS_SUPPORTED;
    mmio_w32(xc->op_base + XHCI_OP_CONFIG, slots_en);
    mmio_w32(xc->op_base + XHCI_OP_DNCTRL, 0U);
    mmio_w64(xc->op_base + XHCI_OP_DCBAAP, xc->info.dma_iova + DMA_OFF_DCBAA);

    init_ring(xc, &xc->cmd_ring, DMA_OFF_CMD_RING);
    mmio_w64(xc->op_base + XHCI_OP_CRCR, (xc->info.dma_iova + DMA_OFF_CMD_RING) | 1ULL);

    xc->ev_ring = (volatile struct xhci_trb *)(uintptr_t)(xc->info.dma_va + DMA_OFF_EVENT_RING);
    xc->ev_deq  = 0U;
    xc->ev_ccs  = 1U;
    volatile struct xhci_erst_entry *erst =
        (volatile struct xhci_erst_entry *)(uintptr_t)(xc->info.dma_va + DMA_OFF_ERST);
    erst[0].seg_addr = xc->info.dma_iova + DMA_OFF_EVENT_RING;
    erst[0].seg_size = RING_TRB_COUNT;
    erst[0].rsvd     = 0U;

    mmio_w32(xc->intr0_base + XHCI_INTR_IMOD, 0U);
    mmio_w32(xc->intr0_base + XHCI_INTR_ERSTSZ, 1U);
    mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, xc->info.dma_iova + DMA_OFF_EVENT_RING);
    mmio_w64(xc->intr0_base + XHCI_INTR_ERSTBA, xc->info.dma_iova + DMA_OFF_ERST);
    mmio_w32(xc->intr0_base + XHCI_INTR_IMAN, 0x3U);

    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_RS | XHCI_CMD_INTE);
    int running = 0;
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) == 0) { running = 1; break; }
        __builtin_ia32_pause();
    }
    if (!running) return -1;

    uint32_t t = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
    __atomic_store_n(&xc->ring_ctrl->cqHead, t, __ATOMIC_RELEASE);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_NOOP_CMD << 10), 1, &ev) != 0) return -1;
    return 0;
}

static int xhci_wait_xfer_event(struct xhci_ctrl *xc, uint8_t slot_id, uint8_t ep_dci) {
    struct xhci_trb ev;
    for (;;) {
        if (wait_xhci_event(xc, 0, &ev) != 0) return -1;
        uint32_t ev_type = (ev.control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_TRANSFER_EVENT) {
            uint8_t ev_slot = (uint8_t)((ev.control >> 24) & 0xffU);
            uint8_t ev_ep   = (uint8_t)((ev.control >> 16) & 0x1fU);
            uint32_t cc     = (ev.status >> 24) & 0xffU;
            if (ev_slot == slot_id && ev_ep == ep_dci) {
                return (cc == TRB_CC_SUCCESS || cc == TRB_CC_SHORT_PACKET) ? 0 : -1;
            }
        }
    }
}

static int usb_control_xfer(struct xhci_ctrl *xc, struct usb_dev_info *dev,
                            uint8_t bmRequestType, uint8_t bRequest,
                            uint16_t wValue, uint16_t wIndex, uint16_t wLength, void *data_buf) {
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

    ring_push_trb(&dev->ep0_ring, setup_pkt, 8U,
                  (TRB_TYPE_SETUP_STAGE << 10) | (1U << 6) | (trt << 16));
    if (wLength > 0U) {
        ring_push_trb(&dev->ep0_ring, xc->info.dma_iova + DMA_OFF_CTRL_BUF, wLength,
                      (TRB_TYPE_DATA_STAGE << 10) | (is_in ? ((1U << 16) | (1U << 2)) : 0U));
    }
    uint32_t status_dir = (wLength > 0U && is_in) ? 0U : (1U << 16);
    ring_push_trb(&dev->ep0_ring, 0ULL, 0U, (TRB_TYPE_STATUS_STAGE << 10) | (1U << 5) | status_dir);
    ring_doorbell(xc, dev->slot_id, 1U);

    if (xhci_wait_xfer_event(xc, dev->slot_id, 1U) != 0) return -1;
    if (wLength > 0U && is_in && data_buf != NULL) {
        memcpy(data_buf, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), wLength);
    }
    return 0;
}

static inline uint32_t *input_ctx_dw(struct xhci_ctrl *xc, uint32_t ctx_idx) {
    return (uint32_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX + (uint64_t)ctx_idx * xc->ctx_stride);
}

static void write_slot_ctx_ex(uint32_t *dw, const struct usb_dev_info *dev, uint8_t ctx_entries) {
    dw[0] = ((uint32_t)ctx_entries << 27) | ((uint32_t)(dev->speed & 0xfU) << 20) | (dev->route & 0xfffffU);
    dw[1] = ((uint32_t)dev->root_port << 16);
    dw[2] = ((uint32_t)dev->tt_port << 8) | (uint32_t)dev->tt_hub_slot;
    dw[3] = 0U;
}

static void write_ep_ctx(uint32_t *dw, uint8_t ep_type, uint16_t mps, uint8_t max_burst,
                         uint64_t tr_ring_iova, uint16_t avg_trb_len) {
    dw[0] = 0U;
    dw[1] = ((uint32_t)mps << 16) | ((uint32_t)max_burst << 8) | ((uint32_t)ep_type << 3) | (3U << 1);
    dw[2] = (uint32_t)(tr_ring_iova | 1ULL);
    dw[3] = (uint32_t)(tr_ring_iova >> 32);
    dw[4] = (uint32_t)avg_trb_len;
}

static uint32_t make_child_route(const struct usb_dev_info *hub, uint8_t port) {
    /* Route String nibbles: first downstream tier in bits [3:0]. */
    uint32_t shift = (uint32_t)(hub->tier & 3U) * 4U;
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

static void sleep_us(long usec) {
    struct timespec ts;
    ts.tv_sec = usec / 1000000L;
    ts.tv_nsec = (usec % 1000000L) * 1000L;
    nanosleep(&ts, NULL);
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
    struct usb_dev_info *out_dev
) {
    uint16_t ep0_mps = (speed == 3U) ? 64U : ((speed >= 4U) ? 512U : 8U);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_ENABLE_SLOT << 10), 0, &ev) != 0) return -1;
    uint8_t slot_id = (uint8_t)((ev.control >> 24) & 0xffU);
    if (slot_id == 0U || slot_id > MAX_SLOTS_SUPPORTED) return -1;

    memset(out_dev, 0, sizeof(*out_dev));
    out_dev->ctrl       = xc;
    out_dev->slot_id    = slot_id;
    out_dev->root_port  = root_port;
    out_dev->parent_slot = parent_slot;
    out_dev->parent_port = parent_port;
    out_dev->speed      = speed;
    out_dev->tier       = tier;
    out_dev->route      = route;
    out_dev->tt_hub_slot = tt_hub_slot;
    out_dev->tt_port    = tt_port;
    out_dev->ep0_mps    = ep0_mps;
    if (alloc_transfer_ring(xc, &out_dev->ep0_ring) != 0) return -1;

    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    dcbaa[slot_id] = xc->info.dma_iova + DMA_OFF_DEV_CTX_BASE + (uint64_t)(slot_id - 1U) * DMA_DEV_CTX_STRIDE;

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = 0x3U;
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), out_dev, 1U);
    write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)slot_id << 24) | (TRB_TYPE_ADDRESS_DEVICE << 10), 0, &ev) != 0) return -1;

    uint8_t dev_desc[18];
    memset(dev_desc, 0, sizeof(dev_desc));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 8U, dev_desc) != 0) return -1;
    if (speed == 1U && dev_desc[7] != 0U && dev_desc[7] != ep0_mps) {
        ep0_mps = dev_desc[7];
        out_dev->ep0_mps = ep0_mps;
        memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
        input_ctx_dw(xc, 0U)[1] = 0x2U;
        write_slot_ctx_ex(input_ctx_dw(xc, 1U), out_dev, 1U);
        write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
        if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                         ((uint32_t)slot_id << 24) | (TRB_TYPE_EVAL_CONTEXT << 10), 0, &ev) != 0) return -1;
    }
    memset(dev_desc, 0, sizeof(dev_desc));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 18U, dev_desc) != 0) return -1;

    uint8_t cfg_hdr[9];
    memset(cfg_hdr, 0, sizeof(cfg_hdr));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, 9U, cfg_hdr) != 0) return -1;
    uint16_t total_len = (uint16_t)cfg_hdr[2] | ((uint16_t)cfg_hdr[3] << 8);
    uint8_t cfg_val = cfg_hdr[5];
    if (total_len > 1024U) total_len = 1024U;
    uint8_t cfg_buf[1024];
    memset(cfg_buf, 0, sizeof(cfg_buf));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, total_len, cfg_buf) != 0) return -1;

    if (dev_desc[4] == 0x09U) {
        out_dev->is_hub = 1;
    }

    uint8_t cur_iface = 0, cur_cls = 0, cur_sub = 0, cur_proto = 0, last_ep_is_in = 0;
    int last_ep_was_bulk = 0;
    for (uint16_t off = 0; off + 2U <= total_len;) {
        uint8_t dlen = cfg_buf[off], dtype = cfg_buf[off + 1U];
        if (dlen < 2U || off + dlen > total_len) break;
        if (dtype == 4U && dlen >= 9U) {
            cur_iface = cfg_buf[off + 2U]; cur_cls = cfg_buf[off + 5U];
            cur_sub = cfg_buf[off + 6U]; cur_proto = cfg_buf[off + 7U];
            last_ep_was_bulk = 0;
            if (cur_cls == 0x03U && cur_sub == 0x01U && cur_proto == 0x01U) {
                out_dev->has_hid_kbd = 1; out_dev->hid_iface = cur_iface;
            } else if (cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U) {
                out_dev->has_msc = 1;
            } else if (cur_cls == 0x09U) {
                out_dev->is_hub = 1;
            }
        } else if (dtype == 5U && dlen >= 7U && cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U) {
            uint8_t ep_addr = cfg_buf[off + 2U], bm_attr = cfg_buf[off + 3U] & 0x03U;
            uint16_t ep_mps = (uint16_t)cfg_buf[off + 4U] | ((uint16_t)cfg_buf[off + 5U] << 8);
            if (bm_attr == 2U) {
                uint8_t ep_num = ep_addr & 0x0fU;
                last_ep_is_in = (uint8_t)((ep_addr & 0x80U) != 0);
                last_ep_was_bulk = 1;
                if (last_ep_is_in && out_dev->bulk_in_dci == 0U) {
                    out_dev->bulk_in_dci = (uint8_t)(ep_num * 2U + 1U); out_dev->bulk_in_mps = ep_mps;
                } else if (!last_ep_is_in && out_dev->bulk_out_dci == 0U) {
                    out_dev->bulk_out_dci = (uint8_t)(ep_num * 2U); out_dev->bulk_out_mps = ep_mps;
                }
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
    if (usb_control_xfer(xc, out_dev, 0x00U, 0x09U, cfg_val, 0U, 0U, NULL) != 0) return -1;
    return 0;
}

static int hid_kbd_init(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (usb_control_xfer(xc, dev, 0x21U, 0x0bU, 0U, dev->hid_iface, 0U, NULL) != 0) return -1;
    uint8_t report[8];
    memset(report, 0, sizeof(report));
    if (usb_control_xfer(xc, dev, 0xa1U, 0x01U, 0x0100U, dev->hid_iface, 8U, report) != 0) return -1;
    memset(g_prev_report, 0, sizeof(g_prev_report));
    return 0;
}

static int xhci_bulk_xfer(struct xhci_ctrl *xc, struct usb_dev_info *dev,
                          struct xhci_ring *ring, uint8_t dci, uint64_t buf_iova, uint32_t len) {
    ring_push_trb(ring, buf_iova, len, (TRB_TYPE_NORMAL << 10) | (1U << 5) | (1U << 2));
    ring_doorbell(xc, dev->slot_id, dci);
    return xhci_wait_xfer_event(xc, dev->slot_id, dci);
}

static int bot_scsi_cmd(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint32_t tag,
                        const uint8_t *cdb, uint8_t cdb_len, uint32_t data_len,
                        int data_in, void *data_buf, uint8_t *csw_status_out) {
    struct bot_cbw cbw;
    memset(&cbw, 0, sizeof(cbw));
    cbw.dCBWSignature = 0x43425355U;
    cbw.dCBWTag = tag;
    cbw.dCBWDataTransferLength = data_len;
    cbw.bmCBWFlags = data_in ? 0x80U : 0x00U;
    cbw.bCBWCBLength = cdb_len;
    memcpy(cbw.CBWCB, cdb, cdb_len);

    memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CBW_BUF), &cbw, sizeof(cbw));
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                       xc->info.dma_iova + DMA_OFF_CBW_BUF, (uint32_t)sizeof(cbw)) != 0) return -1;

    if (data_len > 0U) {
        if (data_len > DMA_BULK_MAX) return -1;
        if (data_in) {
            memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), 0, data_len);
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len) != 0) return -1;
            if (data_buf) memcpy(data_buf, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_len);
        } else {
            if (data_buf) memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_buf, data_len);
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len) != 0) return -1;
        }
    }

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), 0, sizeof(struct bot_csw));
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                       xc->info.dma_iova + DMA_OFF_CSW_BUF, (uint32_t)sizeof(struct bot_csw)) != 0) return -1;
    struct bot_csw csw;
    memcpy(&csw, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), sizeof(csw));
    if (csw.dCSWSignature != 0x53425355U || csw.dCSWTag != tag) return -1;
    if (csw_status_out) *csw_status_out = csw.bCSWStatus;
    return 0;
}

static int msc_init(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->bulk_in_dci == 0U || dev->bulk_out_dci == 0U) return -1;
    if (alloc_transfer_ring(xc, &dev->bulk_out_ring) != 0 ||
        alloc_transfer_ring(xc, &dev->bulk_in_ring) != 0) return -1;

    uint8_t max_dci = (dev->bulk_in_dci > dev->bulk_out_dci) ? dev->bulk_in_dci : dev->bulk_out_dci;
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = (1U << 0) | (1U << dev->bulk_out_dci) | (1U << dev->bulk_in_dci);
    write_slot_ctx_ex(input_ctx_dw(xc, 1U), dev, max_dci);
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_out_dci), 2U, dev->bulk_out_mps,
                 dev->bulk_out_burst, dev->bulk_out_ring.iova, 512U);
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_in_dci), 6U, dev->bulk_in_mps,
                 dev->bulk_in_burst, dev->bulk_in_ring.iova, 512U);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) return -1;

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
        dev->capacity_bytes = (lba64 + 1ULL) * (uint64_t)blk;
    } else {
        dev->capacity_bytes = ((uint64_t)last_lba + 1ULL) * (uint64_t)blk;
    }
    if (blk != 512U && blk != 1024U && blk != 2048U && blk != 4096U) return -1;
    dev->sector_size = blk;
    return 0;
}

static int msc_rw(struct xhci_ctrl *xc, struct usb_dev_info *dev, uint32_t op,
                  uint64_t offset, uint32_t len, uint8_t *shm_data) {
    if (dev->sector_size == 0U || len == 0U || len > USB_BLK_DATA_MAX) return -22;
    if ((offset % dev->sector_size) != 0 || (len % dev->sector_size) != 0) return -22;
    if (offset >= dev->capacity_bytes || (dev->capacity_bytes - offset) < (uint64_t)len) return -22;
    uint32_t max_bytes = (DMA_BULK_MAX / dev->sector_size) * dev->sector_size;
    if (max_bytes == 0U) return -22;
    uint32_t done = 0U;
    while (done < len) {
        uint32_t step = len - done;
        if (step > max_bytes) step = max_bytes;
        uint64_t lba64 = (offset + (uint64_t)done) / (uint64_t)dev->sector_size;
        if (lba64 > 0xffffffffULL) return -5;
        uint32_t lba = (uint32_t)lba64;
        uint32_t blocks = step / dev->sector_size;
        if (blocks == 0U || blocks > 0xffffU) return -5;
        uint8_t cdb[10];
        memset(cdb, 0, sizeof(cdb));
        cdb[0] = (op == USB_BLK_OP_WRITE) ? 0x2aU : 0x28U;
        cdb[2] = (uint8_t)((lba >> 24) & 0xffU);
        cdb[3] = (uint8_t)((lba >> 16) & 0xffU);
        cdb[4] = (uint8_t)((lba >> 8) & 0xffU);
        cdb[5] = (uint8_t)(lba & 0xffU);
        cdb[7] = (uint8_t)((blocks >> 8) & 0xffU);
        cdb[8] = (uint8_t)(blocks & 0xffU);
        uint8_t csw = 0xffU;
        int data_in = (op == USB_BLK_OP_WRITE) ? 0 : 1;
        if (bot_scsi_cmd(xc, dev, g_scsi_tag++, cdb, 10U, step, data_in, shm_data + done, &csw) != 0) return -5;
        if (csw != 0U) return -5;
        done += step;
    }
    return 0;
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

static void hid_poll_and_inject(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    uint8_t report[8];
    memset(report, 0, sizeof(report));
    if (usb_control_xfer(xc, dev, 0xa1U, 0x01U, 0x0100U, dev->hid_iface, 8U, report) != 0) return;
    int shift = ((report[0] & 0x22U) != 0);
    int ctrl  = ((report[0] & 0x11U) != 0);
    for (int i = 2; i < 8; i++) {
        uint8_t code = report[i];
        if (code == 0U || code == 0x01U) continue;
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
    memcpy(g_prev_report, report, sizeof(g_prev_report));
}

static void classify_device(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->has_hid_kbd) {
        if (hid_kbd_init(xc, dev) == 0) {
            g_kbd = *dev;
            g_has_kbd = 1;
            printf("[xhci_drv] HID keyboard slot=%u rootport=%u route=0x%x\n",
                   dev->slot_id, dev->root_port, dev->route);
        } else {
            printf("[xhci_drv] WARN: HID init failed slot=%u\n", dev->slot_id);
        }
    }
    if (dev->has_msc) {
        if (msc_init(xc, dev) == 0) {
            g_msc = *dev;
            g_has_msc = 1;
            printf("[xhci_drv] BOT mass storage slot=%u rootport=%u route=0x%x sectors=%u bytes=%llu\n",
                   dev->slot_id, dev->root_port, dev->route, dev->sector_size,
                   (unsigned long long)dev->capacity_bytes);
        } else {
            printf("[xhci_drv] WARN: BOT MSC init failed slot=%u\n", dev->slot_id);
        }
    }
}

static int read_hub_descriptor(struct xhci_ctrl *xc, struct usb_dev_info *hub, uint8_t *ports_out) {
    uint8_t hd[64];
    memset(hd, 0, sizeof(hd));
    if (usb_control_xfer(xc, hub, 0xA0U, 0x06U, 0x2900U, 0U, 7U, hd) != 0) return -1;
    uint8_t ports = hd[2];
    if (ports == 0U) return -1;
    if (ports > MAX_HUB_PORTS) ports = MAX_HUB_PORTS;
    uint16_t len = (uint16_t)(7U + 2U * ports);
    if (len > sizeof(hd)) len = (uint16_t)sizeof(hd);
    memset(hd, 0, sizeof(hd));
    if (usb_control_xfer(xc, hub, 0xA0U, 0x06U, 0x2900U, 0U, len, hd) != 0) return -1;
    *ports_out = ports;
    return 0;
}

static int enumerate_hub_children(struct xhci_ctrl *xc, struct usb_dev_info *hub) {
    uint8_t ports = 0;
    if (read_hub_descriptor(xc, hub, &ports) != 0) {
        printf("[xhci_drv] WARN: hub descriptor failed slot=%u\n", hub->slot_id);
        return -1;
    }
    hub->hub_ports = ports;
    for (uint8_t p = 1U; p <= ports; p++) {
        if (hub_set_feature(xc, hub, 8U, p) != 0) continue; /* PORT_POWER */
    }
    sleep_us(20000);
    for (uint8_t p = 1U; p <= ports; p++) {
        uint16_t st = 0, chg = 0;
        if (hub_port_status(xc, hub, p, &st, &chg) != 0) continue;
        if ((st & 0x0001U) == 0U) continue; /* no connection */
        (void)hub_clear_feature(xc, hub, 16U, p); /* C_PORT_CONNECTION */
        if (hub_set_feature(xc, hub, 4U, p) != 0) continue; /* PORT_RESET */
        sleep_us(20000);
        (void)hub_clear_feature(xc, hub, 20U, p); /* C_PORT_RESET */
        sleep_us(2000);
        if (hub_port_status(xc, hub, p, &st, &chg) != 0) continue;
        if ((st & 0x0001U) == 0U) continue;
        uint8_t child_speed = 1U;
        if (hub->speed >= 4U) {
            child_speed = 4U;
        } else if ((st & 0x0400U) != 0U) {
            child_speed = 3U; /* high speed */
        } else if ((st & 0x0200U) != 0U) {
            child_speed = 2U; /* low speed */
        } else {
            child_speed = 1U; /* full speed */
        }
        uint8_t tt_slot = 0U, tt_port = 0U;
        if (hub->speed == 3U && child_speed < 3U) {
            tt_slot = hub->slot_id;
            tt_port = p;
        }
        uint32_t route = make_child_route(hub, p);
        struct usb_dev_info child;
        if (address_usb_device(xc, child_speed, hub->root_port, hub->slot_id, p,
                               (uint8_t)(hub->tier + 1U), route, tt_slot, tt_port, &child) != 0) {
            printf("[xhci_drv] WARN: hub slot=%u port=%u enum failed speed=%u route=0x%x\n",
                   hub->slot_id, p, child_speed, route);
            continue;
        }
        printf("[xhci_drv] hub slot=%u port=%u -> slot=%u speed=%u route=0x%x hub=%d kbd=%d msc=%d\n",
               hub->slot_id, p, child.slot_id, child.speed, child.route,
               child.is_hub, child.has_hid_kbd, child.has_msc);
        classify_device(xc, &child);
        if (child.is_hub && child.tier < 4U) {
            if (enumerate_hub_children(xc, &child) != 0) {
                printf("[xhci_drv] WARN: nested hub enumerate failed slot=%u\n", child.slot_id);
            }
        }
    }
    return 0;
}

static void scan_controller_devices(struct xhci_ctrl *xc) {
    for (uint8_t p = 1U; p <= xc->max_ports; p++) {
        uint32_t portsc_reg = XHCI_OP_PORTSC(p);
        uint32_t portsc = mmio_r32(xc->op_base + portsc_reg);
        if ((portsc & XHCI_PORTSC_CCS) == 0U) continue;
        if ((portsc & XHCI_PORTSC_PED) == 0U) {
            uint32_t val = (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PR;
            mmio_w32(xc->op_base + portsc_reg, val);
            int enabled = 0;
            for (int i = 0; i < 2000000; i++) {
                portsc = mmio_r32(xc->op_base + portsc_reg);
                if ((portsc & XHCI_PORTSC_PR) == 0 && (portsc & XHCI_PORTSC_PED) != 0) { enabled = 1; break; }
                __builtin_ia32_pause();
            }
            if (!enabled) { printf("[xhci_drv] WARN: root port %u reset timeout\n", p); continue; }
            mmio_w32(xc->op_base + portsc_reg,
                     (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PRC);
        }
        portsc = mmio_r32(xc->op_base + portsc_reg);
        uint8_t speed = (uint8_t)((portsc & XHCI_PORTSC_SPEED_MASK) >> XHCI_PORTSC_SPEED_SHIFT);
        struct usb_dev_info dev;
        if (address_usb_device(xc, speed, p, 0U, 0U, 0U, 0U, 0U, 0U, &dev) != 0) {
            printf("[xhci_drv] WARN: root port %u enum failed speed=%u\n", p, speed);
            continue;
        }
        printf("[xhci_drv] root port %u -> slot=%u speed=%u hub=%d kbd=%d msc=%d\n",
               p, dev.slot_id, dev.speed, dev.is_hub, dev.has_hid_kbd, dev.has_msc);
        classify_device(xc, &dev);
        if (dev.is_hub) {
            if (enumerate_hub_children(xc, &dev) != 0) {
                printf("[xhci_drv] WARN: hub enumerate failed slot=%u\n", dev.slot_id);
            }
        }
    }
}

static void reset_device_globals(void) {
    memset(&g_kbd, 0, sizeof(g_kbd));
    memset(&g_msc, 0, sizeof(g_msc));
    memset(g_prev_report, 0, sizeof(g_prev_report));
    g_has_kbd = 0;
    g_has_msc = 0;
}

static void release_controller(struct xhci_ctrl *xc) {
    if (xc->info.handle == 0U) return;
    if (xc->op_base != 0ULL) {
        mmio_w32(xc->op_base + XHCI_OP_USBCMD, 0U);
        for (int i = 0; i < 100000; i++) {
            if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) break;
            __builtin_ia32_pause();
        }
    }
    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    (void)syscall(SYS_LEXELL_VFIO_RELEASE, (long)xc->info.handle, (long)&fi);
    xc->info.handle = 0U;
}

static int init_controller(struct xhci_ctrl *xc, uint32_t bdf, uint16_t sid, long ring_va) {
    memset(xc, 0, sizeof(*xc));
    if (syscall(SYS_LEXELL_VFIO_CLAIM, (long)bdf, (long)&xc->info, 0L) < 0 ||
        xc->info.bdf != sid || xc->info.class_code != 0x0c0330U || xc->info.has_msix != 1) {
        return -1;
    }
    xc->ring_ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    xc->cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);
    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)xc->info.handle, 0L, (long)XHCI_IRQ_COOKIE) != 0) {
        release_controller(xc);
        return -1;
    }
    if (xhci_hw_init(xc) != 0) {
        release_controller(xc);
        return -1;
    }
    scan_controller_devices(xc);
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int ready_wr_fd = (argc >= 2) ? atoi(argv[1]) : -1;
    int stop_rd_fd  = (argc >= 3) ? atoi(argv[2]) : -1;

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[xhci_drv] FAIL: SETUP_RINGS errno=%d\n", errno);
        return 1;
    }
    uint32_t bdfs[8];
    uint16_t sids[8];
    int n_ctrl = collect_free_xhci(bdfs, sids, 8);
    if (n_ctrl <= 0) {
        printf("[xhci_drv] FAIL: no free xHCI in /proc/pci\n");
        return 1;
    }

    struct xhci_ctrl ctrls[4];
    int kept = 0;
    g_ctrls = ctrls;
    g_ctrl_count = 0;
    reset_device_globals();
    for (int i = 0; i < n_ctrl && kept < 4; i++) {
        int had_kbd = g_has_kbd, had_msc = g_has_msc;
        struct xhci_ctrl *slot = &ctrls[kept];
        g_ctrl_count = kept + 1;
        if (init_controller(slot, bdfs[i], sids[i], ring_va) != 0) {
            printf("[xhci_drv] WARN: controller %02x:%02x.%x init failed\n",
                   (bdfs[i] >> 16) & 0xff, (bdfs[i] >> 8) & 0xff, bdfs[i] & 0xff);
            g_ctrl_count = kept;
            continue;
        }
        int gained = ((!had_kbd && g_has_kbd) || (!had_msc && g_has_msc));
        if (!gained) {
            release_controller(slot);
            g_ctrl_count = kept;
            continue;
        }
        kept++;
        if (g_has_kbd && g_has_msc) break;
    }
    if (!g_has_kbd && !g_has_msc) {
        printf("[xhci_drv] FAIL: missing device (kbd=%d msc=%d)\n", g_has_kbd, g_has_msc);
        return 1;
    }

    void *blk_shm = NULL;
    struct UsbBlkShmHdr *blk_hdr = NULL;
    if (g_has_msc) {
        blk_shm = mmap(NULL, (size_t)USB_BLK_SHM_PAGES * 4096U, PROT_READ | PROT_WRITE,
                       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (blk_shm == MAP_FAILED) {
            printf("[xhci_drv] FAIL: block shm mmap errno=%d\n", errno);
            return 1;
        }
        memset(blk_shm, 0, (size_t)USB_BLK_SHM_PAGES * 4096U);
        blk_hdr = (struct UsbBlkShmHdr *)blk_shm;
        blk_hdr->magic = USB_BLK_SHM_MAGIC;
        blk_hdr->version = USB_BLK_SHM_VERSION;
        blk_hdr->op = USB_BLK_OP_NONE;
        blk_hdr->sectorSize = g_msc.sector_size;
        blk_hdr->capacityBytes = g_msc.capacity_bytes;
        if (syscall(SYS_LEXELL_USB_BLK_ATTACH, (long)blk_shm, 0L) != 0) {
            printf("[xhci_drv] FAIL: USB_BLK_ATTACH errno=%d\n", errno);
            blk_shm = NULL;
            return 1;
        }
    }

    printf("[xhci_drv] READY hid=%d storage=%d\n", g_has_kbd ? 1 : 0, g_has_msc ? 1 : 0);
    if (ready_wr_fd >= 0) {
        (void)write(ready_wr_fd, "READY\n", 6);
        close(ready_wr_fd);
    }

    if (stop_rd_fd >= 0) {
        (void)fcntl(stop_rd_fd, F_SETFL, fcntl(stop_rd_fd, F_GETFL, 0) | O_NONBLOCK);
    }

    uint32_t last_req = 0U;
    uint64_t next_kbd_ns = 0ULL;
    struct timespec now_ts;
    clock_gettime(CLOCK_MONOTONIC, &now_ts);
    next_kbd_ns = (uint64_t)now_ts.tv_sec * 1000000000ULL + (uint64_t)now_ts.tv_nsec;
    int stop_now = 0;
    while (!stop_now) {
        int did_work = 0;
        if (stop_rd_fd >= 0) {
            char b = 0;
            ssize_t r = read(stop_rd_fd, &b, 1);
            if (r == 0) { stop_now = 1; break; }
            if (r > 0) { stop_now = 1; break; }
        }
        if (blk_hdr != NULL) {
            uint32_t seq = __atomic_load_n(&blk_hdr->reqSeq, __ATOMIC_ACQUIRE);
            if (seq != last_req) {
                uint32_t op = blk_hdr->op;
                uint64_t off = blk_hdr->offset;
                uint32_t len = blk_hdr->length;
                int32_t status = 0;
                if (op == USB_BLK_OP_READ || op == USB_BLK_OP_WRITE) {
                    status = msc_rw(g_msc.ctrl, &g_msc, op, off, len, (uint8_t *)blk_shm + 4096U);
                } else if (op != USB_BLK_OP_NONE) {
                    status = -22;
                }
                blk_hdr->status = status;
                last_req = seq;
                __atomic_store_n(&blk_hdr->respSeq, seq, __ATOMIC_RELEASE);
                (void)syscall(SYS_LEXELL_USB_BLK_KICK);
                did_work = 1;
            }
        }
        if (g_has_kbd) {
            clock_gettime(CLOCK_MONOTONIC, &now_ts);
            uint64_t now_ns = (uint64_t)now_ts.tv_sec * 1000000000ULL + (uint64_t)now_ts.tv_nsec;
            if (now_ns >= next_kbd_ns) {
                hid_poll_and_inject(g_kbd.ctrl, &g_kbd);
                next_kbd_ns = now_ns + 10000000ULL; /* 10 ms */
                did_work = 1;
            }
        }
        if (!did_work) {
            sleep_us(500);
        }
    }

    if (blk_hdr != NULL) {
        (void)syscall(SYS_LEXELL_USB_BLK_ATTACH, (long)blk_shm, 1L);
        blk_hdr = NULL;
    }
    if (stop_rd_fd >= 0) close(stop_rd_fd);

    for (int c = 0; c < kept; c++) {
        struct xhci_ctrl *cx = &ctrls[c];
        mmio_w32(cx->op_base + XHCI_OP_USBCMD, 0U);
        for (int i = 0; i < 100000; i++) {
            if ((mmio_r32(cx->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) break;
            __builtin_ia32_pause();
        }
        struct VfioFaultInfo fi;
        memset(&fi, 0, sizeof(fi));
        if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)cx->info.handle, (long)&fi) != 0 ||
            fi.fault_count != 0 || fi.irq_count == 0 || cx->irq_seen == 0) {
            printf("[xhci_drv] FAIL: release ci=%d faults=%llu irq=%llu seen=%llu\n", c,
                   (unsigned long long)fi.fault_count, (unsigned long long)fi.irq_count,
                   (unsigned long long)cx->irq_seen);
            return 1;
        }
    }
    return 0;
}
