/* userspace/xhci_drv.c
 * Standalone Ring-3 IOMMU-fenced xHCI USB 3.x Host Controller Daemon over LexVFIO.
 * Probes USB HID Boot Keyboard + USB BOT Mass Storage (INQUIRY + LBA 0 magic sector),
 * prints `[xhci_drv] READY hid=1 storage=1`, and either exits cleanly (standalone)
 * or holds the xHCI VFIO claim until signaled via stop pipe (under `lexinit`).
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
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      450L
#define SYS_LEXELL_PARK             451L
#define SYS_LEXELL_VFIO_CLAIM       460L
#define SYS_LEXELL_VFIO_BIND_IRQ    461L
#define SYS_LEXELL_VFIO_RELEASE     462L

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

#define DMA_OFF_DCBAA               0x0000U
#define DMA_OFF_CMD_RING            0x1000U
#define DMA_OFF_EVENT_RING          0x2000U
#define DMA_OFF_ERST                0x2800U
#define DMA_OFF_INPUT_CTX           0x3000U
#define DMA_OFF_DEV_CTX_BASE        0x4000U
#define DMA_DEV_CTX_STRIDE          0x0800U
#define DMA_OFF_TR_RING_BASE        0x6000U
#define DMA_TR_RING_STRIDE          0x0400U
#define DMA_OFF_CTRL_BUF            0xA000U
#define DMA_OFF_CBW_BUF             0xB000U
#define DMA_OFF_CSW_BUF             0xB200U
#define DMA_OFF_BULK_BUF            0xC000U

#define RING_TRB_COUNT              64U
#define MAX_SLOTS_SUPPORTED         4U
#define MAX_TR_RINGS                16U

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
    uint8_t  slot_id;
    uint8_t  port_num;
    uint8_t  speed;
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
};

static inline uint8_t mmio_r8(uint64_t addr) { return *(volatile uint8_t *)(uintptr_t)addr; }
static inline uint32_t mmio_r32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static inline void mmio_w32(uint64_t addr, uint32_t v) { *(volatile uint32_t *)(uintptr_t)addr = v; }
static inline void mmio_w64(uint64_t addr, uint64_t v) {
    mmio_w32(addr, (uint32_t)(v & 0xffffffffULL));
    mmio_w32(addr + 4ULL, (uint32_t)(v >> 32));
}

static void expected_lba0(uint8_t out[512]) {
    static const char magic[] = "LEXELL_USB_XHCI_M4_MAGIC_SECTOR_0";
    size_t mlen = sizeof(magic) - 1U;
    memcpy(out, magic, mlen);
    for (size_t i = mlen; i < 512U; i++) {
        out[i] = (uint8_t)((i * 37U + 13U) & 0xffU);
    }
}

static int find_free_xhci(uint32_t *bdf_arg_out, uint16_t *sid_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';

    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x0c0330") && strstr(line, "owner=free") && strstr(line, "msix=1")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    return -1;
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

static void drain_lexring_cqs(struct xhci_ctrl *xc) {
    for (;;) {
        uint32_t tail = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = xc->ring_ctrl->cqHead;
        if (head == tail) break;
        struct CqEntry cqe = xc->cq_ring[head & CQ_RING_MASK];
        __atomic_store_n(&xc->ring_ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 &&
            cqe.coroPtr == XHCI_IRQ_COOKIE &&
            (uint32_t)cqe.result == xc->info.handle) {
            xc->irq_seen++;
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

static void write_slot_ctx(uint32_t *dw, uint8_t port_num, uint8_t speed, uint8_t ctx_entries) {
    dw[0] = ((uint32_t)ctx_entries << 27) | ((uint32_t)(speed & 0xfU) << 20);
    dw[1] = ((uint32_t)port_num << 16);
    dw[2] = 0U;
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

static int setup_and_enumerate_port(struct xhci_ctrl *xc, uint8_t port_num, struct usb_dev_info *out_dev) {
    uint32_t portsc_reg = XHCI_OP_PORTSC(port_num);
    uint32_t portsc = mmio_r32(xc->op_base + portsc_reg);
    if ((portsc & XHCI_PORTSC_CCS) == 0) return 1;

    if ((portsc & XHCI_PORTSC_PED) == 0) {
        uint32_t val = (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PR;
        mmio_w32(xc->op_base + portsc_reg, val);
        int enabled = 0;
        for (int i = 0; i < 2000000; i++) {
            portsc = mmio_r32(xc->op_base + portsc_reg);
            if ((portsc & XHCI_PORTSC_PR) == 0 && (portsc & XHCI_PORTSC_PED) != 0) { enabled = 1; break; }
            __builtin_ia32_pause();
        }
        if (!enabled) return -1;
        mmio_w32(xc->op_base + portsc_reg,
                 (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PRC);
    }

    portsc = mmio_r32(xc->op_base + portsc_reg);
    uint8_t speed = (uint8_t)((portsc & XHCI_PORTSC_SPEED_MASK) >> XHCI_PORTSC_SPEED_SHIFT);
    uint16_t ep0_mps = (speed == 3U) ? 64U : ((speed >= 4U) ? 512U : 8U);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_ENABLE_SLOT << 10), 0, &ev) != 0) return -1;
    uint8_t slot_id = (uint8_t)((ev.control >> 24) & 0xffU);
    if (slot_id == 0U || slot_id > MAX_SLOTS_SUPPORTED) return -1;

    memset(out_dev, 0, sizeof(*out_dev));
    out_dev->slot_id  = slot_id;
    out_dev->port_num = port_num;
    out_dev->speed    = speed;
    out_dev->ep0_mps  = ep0_mps;
    if (alloc_transfer_ring(xc, &out_dev->ep0_ring) != 0) return -1;

    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    dcbaa[slot_id] = xc->info.dma_iova + DMA_OFF_DEV_CTX_BASE + (uint64_t)(slot_id - 1U) * DMA_DEV_CTX_STRIDE;

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = 0x3U;
    write_slot_ctx(input_ctx_dw(xc, 1U), port_num, speed, 1U);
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
        write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
        if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                         ((uint32_t)slot_id << 24) | (TRB_TYPE_EVAL_CONTEXT << 10), 0, &ev) != 0) return -1;
    }

    uint8_t cfg_hdr[9];
    memset(cfg_hdr, 0, sizeof(cfg_hdr));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, 9U, cfg_hdr) != 0) return -1;
    uint16_t total_len = (uint16_t)cfg_hdr[2] | ((uint16_t)cfg_hdr[3] << 8);
    uint8_t cfg_val = cfg_hdr[5];
    if (total_len > 1024U) total_len = 1024U;
    uint8_t cfg_buf[1024];
    memset(cfg_buf, 0, sizeof(cfg_buf));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, total_len, cfg_buf) != 0) return -1;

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
    return usb_control_xfer(xc, out_dev, 0x00U, 0x09U, cfg_val, 0U, 0U, NULL);
}

static int exercise_hid_kbd(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (usb_control_xfer(xc, dev, 0x21U, 0x0bU, 0U, dev->hid_iface, 0U, NULL) != 0) return -1;
    uint8_t report[8];
    memset(report, 0xff, sizeof(report));
    if (usb_control_xfer(xc, dev, 0xa1U, 0x01U, 0x0100U, dev->hid_iface, 8U, report) != 0) return -1;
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

static int exercise_bot_msc(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->bulk_in_dci == 0U || dev->bulk_out_dci == 0U) return -1;
    if (alloc_transfer_ring(xc, &dev->bulk_out_ring) != 0 ||
        alloc_transfer_ring(xc, &dev->bulk_in_ring) != 0) return -1;

    uint8_t max_dci = (dev->bulk_in_dci > dev->bulk_out_dci) ? dev->bulk_in_dci : dev->bulk_out_dci;
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    input_ctx_dw(xc, 0U)[1] = (1U << 0) | (1U << dev->bulk_out_dci) | (1U << dev->bulk_in_dci);
    write_slot_ctx(input_ctx_dw(xc, 1U), dev->port_num, dev->speed, max_dci);
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_out_dci), 2U, dev->bulk_out_mps,
                 dev->bulk_out_burst, dev->bulk_out_ring.iova, 512U);
    write_ep_ctx(input_ctx_dw(xc, 1U + dev->bulk_in_dci), 6U, dev->bulk_in_mps,
                 dev->bulk_in_burst, dev->bulk_in_ring.iova, 512U);

    struct xhci_trb ev;
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) return -1;

    uint32_t tag = 1U;
    uint8_t csw_st = 0xffU;

    uint8_t inq_cdb[6] = { 0x12U, 0U, 0U, 0U, 36U, 0U };
    uint8_t inq_data[36];
    memset(inq_data, 0, sizeof(inq_data));
    if (bot_scsi_cmd(xc, dev, tag++, inq_cdb, 6U, 36U, 1, inq_data, &csw_st) != 0 || csw_st != 0U) return -1;
    char vendor[9];
    memcpy(vendor, inq_data + 8, 8);
    vendor[8] = '\0';
    if (strstr(vendor, "QEMU") == NULL) return -1;

    uint8_t tur_cdb[6] = { 0x00U, 0U, 0U, 0U, 0U, 0U };
    if (bot_scsi_cmd(xc, dev, tag++, tur_cdb, 6U, 0U, 0, NULL, &csw_st) != 0) return -1;
    if (csw_st == 1U) {
        uint8_t sense_cdb[6] = { 0x03U, 0U, 0U, 0U, 18U, 0U };
        uint8_t sense_buf[18];
        if (bot_scsi_cmd(xc, dev, tag++, sense_cdb, 6U, 18U, 1, sense_buf, &csw_st) != 0) return -1;
        if (bot_scsi_cmd(xc, dev, tag++, tur_cdb, 6U, 0U, 0, NULL, &csw_st) != 0 || csw_st != 0U) return -1;
    }

    uint8_t rd0_cdb[10] = { 0x28U, 0U, 0U, 0U, 0U, 0U, 0U, 0U, 1U, 0U };
    uint8_t sec0_actual[512], sec0_expect[512];
    expected_lba0(sec0_expect);
    if (bot_scsi_cmd(xc, dev, tag++, rd0_cdb, 10U, 512U, 1, sec0_actual, &csw_st) != 0 || csw_st != 0U) return -1;
    if (memcmp(sec0_actual, sec0_expect, 512U) != 0) return -1;
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int ready_wr_fd = (argc >= 2) ? atoi(argv[1]) : -1;
    int stop_rd_fd  = (argc >= 3) ? atoi(argv[2]) : -1;

    uint32_t claim_bdf = 0;
    uint16_t xhci_sid  = 0;
    if (find_free_xhci(&claim_bdf, &xhci_sid) != 0) {
        printf("[xhci_drv] FAIL: no free xHCI in /proc/pci\n");
        return 1;
    }

    struct xhci_ctrl xc;
    memset(&xc, 0, sizeof(xc));
    if (syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&xc.info, 0L) < 0 ||
        xc.info.bdf != xhci_sid || xc.info.class_code != 0x0c0330U || xc.info.has_msix != 1) {
        printf("[xhci_drv] FAIL: VFIO claim failed errno=%d\n", errno);
        return 1;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) return 1;
    xc.ring_ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    xc.cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);

    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)xc.info.handle, 0L, (long)XHCI_IRQ_COOKIE) != 0) return 1;
    if (xhci_hw_init(&xc) != 0) {
        printf("[xhci_drv] FAIL: xhci_hw_init failed\n");
        return 1;
    }

    int kbd_done = 0, msc_done = 0;
    for (uint8_t p = 1U; p <= xc.max_ports; p++) {
        struct usb_dev_info dev;
        int rc = setup_and_enumerate_port(&xc, p, &dev);
        if (rc < 0) { printf("[xhci_drv] FAIL: port %u enum failed\n", p); return 1; }
        if (rc > 0) continue;
        if (dev.has_hid_kbd && !kbd_done) {
            if (exercise_hid_kbd(&xc, &dev) != 0) { printf("[xhci_drv] FAIL: HID failed\n"); return 1; }
            kbd_done = 1;
        }
        if (dev.has_msc && !msc_done) {
            if (exercise_bot_msc(&xc, &dev) != 0) { printf("[xhci_drv] FAIL: BOT MSC failed\n"); return 1; }
            msc_done = 1;
        }
    }
    if (!kbd_done || !msc_done) {
        printf("[xhci_drv] FAIL: missing device (kbd=%d msc=%d)\n", kbd_done, msc_done);
        return 1;
    }

    printf("[xhci_drv] READY hid=1 storage=1\n");
    if (ready_wr_fd >= 0) {
        (void)write(ready_wr_fd, "READY\n", 6);
        close(ready_wr_fd);
    }
    if (stop_rd_fd >= 0) {
        mmio_w32(xc.intr0_base + XHCI_INTR_IMAN, 0U);
        char b = 0;
        while (read(stop_rd_fd, &b, 1) > 0) {}
        close(stop_rd_fd);
    }

    mmio_w32(xc.op_base + XHCI_OP_USBCMD, 0U);
    for (int i = 0; i < 100000; i++) {
        if ((mmio_r32(xc.op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) break;
        __builtin_ia32_pause();
    }

    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)xc.info.handle, (long)&fi) != 0 ||
        fi.fault_count != 0 || fi.irq_count == 0 || xc.irq_seen == 0) {
        printf("[xhci_drv] FAIL: release faults=%llu irq=%llu seen=%llu\n",
               (unsigned long long)fi.fault_count, (unsigned long long)fi.irq_count,
               (unsigned long long)xc.irq_seen);
        return 1;
    }
    return 0;
}
