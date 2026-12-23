/* userspace/driver_m4_xhci.c
 * Gate 29 (Driver M4): Ring-3 IOMMU-Fenced xHCI USB 3.x Host Controller +
 * USB HID Boot Keyboard + USB BOT Mass Storage Driver over LexVFIO,
 * with ZERO lines of USB/xHCI code in Ring 0.
 *
 * Flow:
 *   1. Parse /proc/pci for free PCI class 0x0c0330 (qemu-xhci 1b36:000d, msix=1).
 *   2. Claim via SYS_LEXELL_VFIO_CLAIM, SYS_LEXELL_SETUP_RINGS, SYS_LEXELL_VFIO_BIND_IRQ(0, 0x3030).
 *   3. Initialize xHCI controller from Ring 3 using VT-d IOVAs in [0x1000_0000, 0x1001_0000):
 *      - Read CAPLENGTH, HCSPARAMS1, HCCPARAMS1 (CSZ 32B vs 64B), DBOFF, RTSOFF
 *      - Halt & Reset controller, program CONFIG, DCBAAP, CRCR, ERST, ERDP, ERSTBA, IMAN, USBCMD
 *      - Issue No-Op Command TRB (type 23), ring DB 0, receive LXL_CQE_F_IRQ (0x3030) with 0 syscalls
 *   4. Enumerate Root Hub ports 1..MaxPorts:
 *      - Port reset USB2 ports (PED==0), read port speed, Enable Slot (9), Address Device (11)
 *      - GET_DESCRIPTOR(DEVICE, CONFIG), SET_CONFIGURATION
 *   5. Exercise both USB device classes through VT-d DMA:
 *      - HID Keyboard (03/01/01): SET_PROTOCOL(0=Boot), GET_REPORT(Input, 8 bytes)
 *      - BOT Mass Storage (08/06/50): Configure Endpoint (12) Bulk IN/OUT,
 *        SCSI INQUIRY ("QEMU"), SCSI READ(10) LBA 0 (verify host seed),
 *        SCSI WRITE(10) LBA 1 (deterministic 512B pattern), SCSI READ(10) LBA 1 (verify readback)
 *   6. Stop controller, SYS_LEXELL_VFIO_RELEASE, assert faultCount == 0 && irqCount > 0,
 *      print DRIVER_M4_GATE29_PASS.
 */
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_PARK             1451L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L

#define LXL_CQE_F_IRQ               (1U << 0)
#define CQ_RING_MASK                255U
#define XHCI_IRQ_COOKIE             0x3030ULL

/* xHCI Operational Register Offsets */
#define XHCI_OP_USBCMD              0x00U
#define XHCI_OP_USBSTS              0x04U
#define XHCI_OP_DNCTRL              0x14U
#define XHCI_OP_CRCR                0x18U
#define XHCI_OP_DCBAAP              0x30U
#define XHCI_OP_CONFIG              0x38U
#define XHCI_OP_PORTSC(p)           (0x400U + ((uint32_t)((p) - 1U) * 0x10U))

/* USBCMD / USBSTS bits */
#define XHCI_CMD_RS                 (1U << 0)
#define XHCI_CMD_HCRST              (1U << 1)
#define XHCI_CMD_INTE               (1U << 2)
#define XHCI_STS_HCH                (1U << 0)
#define XHCI_STS_EINT               (1U << 3)
#define XHCI_STS_CNR                (1U << 11)

/* PORTSC bits */
#define XHCI_PORTSC_CCS             (1U << 0)
#define XHCI_PORTSC_PED             (1U << 1)
#define XHCI_PORTSC_PR              (1U << 4)
#define XHCI_PORTSC_PP              (1U << 9)
#define XHCI_PORTSC_SPEED_SHIFT     10
#define XHCI_PORTSC_SPEED_MASK      (0xFU << 10)
#define XHCI_PORTSC_PRC             (1U << 21)
#define XHCI_PORTSC_W1C_MASK        0x00FE0000U

/* Interrupter 0 Register Offsets (relative to rts_base + 0x20) */
#define XHCI_INTR_IMAN              0x00U
#define XHCI_INTR_IMOD              0x04U
#define XHCI_INTR_ERSTSZ            0x08U
#define XHCI_INTR_ERSTBA            0x10U
#define XHCI_INTR_ERDP              0x18U

/* TRB Types */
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

/* TRB Completion Codes */
#define TRB_CC_SUCCESS              1U
#define TRB_CC_SHORT_PACKET         13U

/* DMA Arena Layout inside 64 KiB VT-d Arena (IOVA 0x1000_0000..0x1000_FFFF) */
#define DMA_OFF_DCBAA               0x0000U
#define DMA_OFF_CMD_RING            0x1000U
#define DMA_OFF_EVENT_RING          0x2000U
#define DMA_OFF_ERST                0x2800U
#define DMA_OFF_INPUT_CTX           0x3000U
#define DMA_OFF_DEV_CTX_BASE        0x4000U
#define DMA_DEV_CTX_STRIDE          0x0800U /* 2 KiB per slot (max 4 slots: 0x4000..0x5FFF) */
#define DMA_OFF_TR_RING_BASE        0x6000U
#define DMA_TR_RING_STRIDE          0x0400U /* 1 KiB (64 TRBs) per ring (0x6000..0x9FFF) */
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

_Static_assert(sizeof(struct VfioDeviceInfo) == 64, "VfioDeviceInfo size");
_Static_assert(sizeof(struct VfioFaultInfo) == 32, "VfioFaultInfo size");
_Static_assert(sizeof(struct xhci_trb) == 16, "xhci_trb size");
_Static_assert(sizeof(struct xhci_erst_entry) == 16, "xhci_erst_entry size");
_Static_assert(sizeof(struct bot_cbw) == 31, "bot_cbw size");
_Static_assert(sizeof(struct bot_csw) == 13, "bot_csw size");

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
    uint32_t ctx_stride; /* 32 or 64 bytes per context */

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
    uint16_t vid;
    uint16_t pid;
    uint16_t ep0_mps;
    struct xhci_ring ep0_ring;

    /* HID Keyboard */
    int      has_hid_kbd;
    uint8_t  hid_iface;

    /* BOT Mass Storage */
    int      has_msc;
    uint8_t  msc_iface;
    uint8_t  bulk_in_ep;
    uint8_t  bulk_out_ep;
    uint8_t  bulk_in_dci;
    uint8_t  bulk_out_dci;
    uint16_t bulk_in_mps;
    uint16_t bulk_out_mps;
    uint8_t  bulk_in_burst;
    uint8_t  bulk_out_burst;
    struct xhci_ring bulk_in_ring;
    struct xhci_ring bulk_out_ring;
};

static inline uint8_t mmio_r8(uint64_t addr) {
    return *(volatile uint8_t *)(uintptr_t)addr;
}

static inline uint32_t mmio_r32(uint64_t addr) {
    return *(volatile uint32_t *)(uintptr_t)addr;
}

static inline void mmio_w32(uint64_t addr, uint32_t v) {
    *(volatile uint32_t *)(uintptr_t)addr = v;
}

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

static void expected_lba1(uint8_t out[512]) {
    static const char magic[] = "LEXELL_R3_XHCI_WRITTEN_SECTOR_1";
    size_t mlen = sizeof(magic) - 1U;
    memcpy(out, magic, mlen);
    for (size_t i = mlen; i < 512U; i++) {
        out[i] = (uint8_t)((i * 53U + 7U) & 0xffU);
    }
}

static int find_free_xhci(uint32_t *bdf_arg_out, uint16_t *sid_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) {
        printf("[driver_m4_xhci] FAIL: open(/proc/pci) errno=%d\n", errno);
        return -1;
    }
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        printf("[driver_m4_xhci] FAIL: read(/proc/pci) n=%ld\n", (long)n);
        return -1;
    }
    buf[n] = '\0';
    printf("[driver_m4_xhci @ core 0] /proc/pci:\n%s", buf);

    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "class=0x0c0330") && strstr(line, "owner=free")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                if (!strstr(line, "msix=1")) {
                    printf("[driver_m4_xhci] FAIL: xHCI missing msix=1: %s\n", line);
                    return -1;
                }
                *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    printf("[driver_m4_xhci] FAIL: no free xHCI (class=0x0c0330) in /proc/pci\n");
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
    if (xc->next_tr_ring_idx >= MAX_TR_RINGS) {
        return -1;
    }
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

static int drain_lexring_cqs(struct xhci_ctrl *xc) {
    int got = 0;
    for (;;) {
        uint32_t tail = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = xc->ring_ctrl->cqHead;
        if (head == tail) {
            break;
        }
        struct CqEntry cqe = xc->cq_ring[head & CQ_RING_MASK];
        __atomic_store_n(&xc->ring_ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 &&
            cqe.coroPtr == XHCI_IRQ_COOKIE &&
            (uint32_t)cqe.result == xc->info.handle) {
            xc->irq_seen++;
            got++;
        }
    }
    return got;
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
                    mmio_w64(xc->intr0_base + XHCI_INTR_ERDP, new_erdp | (1ULL << 3)); /* set EHB (W1C) */
                    mmio_w32(xc->intr0_base + XHCI_INTR_IMAN, 0x3U); /* clear IP (W1C), keep IE=1 */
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

    printf("[driver_m4_xhci] FAIL: timeout waiting for xHCI event (got_ev=%d irq_seen=%llu)\n",
           got_ev, (unsigned long long)xc->irq_seen);
    return -1;
}

static int xhci_run_cmd(struct xhci_ctrl *xc, uint64_t param, uint32_t status, uint32_t control,
                        int require_irq_cqe, struct xhci_trb *ev_out) {
    ring_push_trb(&xc->cmd_ring, param, status, control);
    ring_doorbell(xc, 0U, 0U);
    for (;;) {
        if (wait_xhci_event(xc, require_irq_cqe, ev_out) != 0) {
            return -1;
        }
        uint32_t ev_type = (ev_out->control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_CMD_COMPLETION) {
            uint32_t cc = (ev_out->status >> 24) & 0xffU;
            if (cc != TRB_CC_SUCCESS) {
                printf("[driver_m4_xhci] FAIL: cmd completion cc=%u (ctrl=0x%08x)\n", cc, control);
                return -1;
            }
            return 0;
        }
        /* Ignore unrelated port status change events while waiting for command completion */
    }
}

static int xhci_hw_init(struct xhci_ctrl *xc) {
    uint64_t cap = xc->info.bar0_va;
    uint8_t caplen = mmio_r8(cap + 0x00ULL);
    uint32_t hcsparams1 = mmio_r32(cap + 0x04ULL);
    uint32_t hcsparams2 = mmio_r32(cap + 0x08ULL);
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

    uint32_t scratch = (((hcsparams2 >> 21) & 0x1fU) << 5) | ((hcsparams2 >> 27) & 0x1fU);
    printf("[driver_m4_xhci @ core 0] xHCI caplen=0x%x max_slots=%u max_ports=%u csz=%uB scratch=%u\n",
           caplen, xc->max_slots, xc->max_ports, xc->ctx_stride, scratch);

    /* Halt controller */
    uint32_t cmd = mmio_r32(xc->op_base + XHCI_OP_USBCMD);
    mmio_w32(xc->op_base + XHCI_OP_USBCMD, cmd & ~XHCI_CMD_RS);
    int halted = 0;
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) {
            halted = 1;
            break;
        }
        __builtin_ia32_pause();
    }
    if (!halted) {
        printf("[driver_m4_xhci] FAIL: xHCI failed to halt\n");
        return -1;
    }

    /* Reset controller */
    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_HCRST);
    int ready = 0;
    for (int i = 0; i < 5000000; i++) {
        uint32_t c = mmio_r32(xc->op_base + XHCI_OP_USBCMD);
        uint32_t s = mmio_r32(xc->op_base + XHCI_OP_USBSTS);
        if ((c & XHCI_CMD_HCRST) == 0 && (s & XHCI_STS_CNR) == 0) {
            ready = 1;
            break;
        }
        __builtin_ia32_pause();
    }
    if (!ready) {
        printf("[driver_m4_xhci] FAIL: xHCI HCRST/CNR timeout\n");
        return -1;
    }

    /* Zero entire 64 KiB DMA arena */
    memset((void *)(uintptr_t)xc->info.dma_va, 0, xc->info.dma_size);

    uint32_t slots_en = (xc->max_slots < MAX_SLOTS_SUPPORTED) ? xc->max_slots : MAX_SLOTS_SUPPORTED;
    mmio_w32(xc->op_base + XHCI_OP_CONFIG, slots_en);
    mmio_w32(xc->op_base + XHCI_OP_DNCTRL, 0U);
    mmio_w64(xc->op_base + XHCI_OP_DCBAAP, xc->info.dma_iova + DMA_OFF_DCBAA);

    /* Initialize Command Ring at 0x1000_1000 */
    init_ring(xc, &xc->cmd_ring, DMA_OFF_CMD_RING);
    mmio_w64(xc->op_base + XHCI_OP_CRCR, (xc->info.dma_iova + DMA_OFF_CMD_RING) | 1ULL);

    /* Initialize Event Ring (0x1000_2000) and ERST (0x1000_2800) */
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

    /* Start controller */
    mmio_w32(xc->op_base + XHCI_OP_USBCMD, XHCI_CMD_RS | XHCI_CMD_INTE);
    int running = 0;
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(xc->op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) == 0) {
            running = 1;
            break;
        }
        __builtin_ia32_pause();
    }
    if (!running) {
        printf("[driver_m4_xhci] FAIL: xHCI failed to start (HCH still 1)\n");
        return -1;
    }

    /* Drain any stale CQEs before No-Op IRQ test */
    uint32_t t = __atomic_load_n(&xc->ring_ctrl->cqTail, __ATOMIC_ACQUIRE);
    __atomic_store_n(&xc->ring_ctrl->cqHead, t, __ATOMIC_RELEASE);

    /* Issue No-Op Command TRB (type=23) and verify hardware MSI-X LXL_CQE_F_IRQ with 0 syscalls */
    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_NOOP_CMD << 10), 1, &ev) != 0) {
        printf("[driver_m4_xhci] FAIL: No-Op command failed\n");
        return -1;
    }
    printf("[driver_m4_xhci @ core 0] No-Op Command TRB completed via MSI-X LXL_CQE_F_IRQ (irq_seen=%llu)\n",
           (unsigned long long)xc->irq_seen);
    return 0;
}

static int xhci_wait_xfer_event(struct xhci_ctrl *xc, uint8_t slot_id, uint8_t ep_dci, uint32_t *cc_out) {
    struct xhci_trb ev;
    for (;;) {
        if (wait_xhci_event(xc, 0, &ev) != 0) {
            return -1;
        }
        uint32_t ev_type = (ev.control >> 10) & 0x3fU;
        if (ev_type == TRB_TYPE_TRANSFER_EVENT) {
            uint8_t ev_slot = (uint8_t)((ev.control >> 24) & 0xffU);
            uint8_t ev_ep   = (uint8_t)((ev.control >> 16) & 0x1fU);
            uint32_t cc     = (ev.status >> 24) & 0xffU;
            if (ev_slot == slot_id && ev_ep == ep_dci) {
                if (cc_out) {
                    *cc_out = cc;
                }
                if (cc != TRB_CC_SUCCESS && cc != TRB_CC_SHORT_PACKET) {
                    printf("[driver_m4_xhci] FAIL: Transfer Event slot=%u ep=%u cc=%u\n",
                           ev_slot, ev_ep, cc);
                    return -1;
                }
                return 0;
            }
        }
    }
}

static int usb_control_xfer(
    struct xhci_ctrl *xc,
    struct usb_dev_info *dev,
    uint8_t bmRequestType,
    uint8_t bRequest,
    uint16_t wValue,
    uint16_t wIndex,
    uint16_t wLength,
    void *data_buf
) {
    uint64_t setup_pkt =
        (uint64_t)bmRequestType |
        ((uint64_t)bRequest << 8) |
        ((uint64_t)wValue << 16) |
        ((uint64_t)wIndex << 32) |
        ((uint64_t)wLength << 48);

    int is_in = (bmRequestType & 0x80U) != 0;
    uint32_t trt = (wLength == 0U) ? 0U : (is_in ? 3U : 2U);

    if (wLength > 0U && !is_in && data_buf != NULL) {
        memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), data_buf, wLength);
    }
    if (wLength > 0U && is_in) {
        memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CTRL_BUF), 0, wLength);
    }

    /* Setup Stage (IDT=1) */
    ring_push_trb(&dev->ep0_ring, setup_pkt, 8U,
                  (TRB_TYPE_SETUP_STAGE << 10) | (1U << 6) | (trt << 16));

    /* Data Stage (if wLength > 0) */
    if (wLength > 0U) {
        uint32_t dir_bit = is_in ? (1U << 16) : 0U;
        uint32_t isp_bit = is_in ? (1U << 2) : 0U;
        ring_push_trb(&dev->ep0_ring, xc->info.dma_iova + DMA_OFF_CTRL_BUF, wLength,
                      (TRB_TYPE_DATA_STAGE << 10) | dir_bit | isp_bit);
    }

    /* Status Stage (IOC=1; DIR=0 if Data-IN, DIR=1 if No-Data or Data-OUT) */
    uint32_t status_dir = (wLength > 0U && is_in) ? 0U : (1U << 16);
    ring_push_trb(&dev->ep0_ring, 0ULL, 0U,
                  (TRB_TYPE_STATUS_STAGE << 10) | (1U << 5) | status_dir);

    ring_doorbell(xc, dev->slot_id, 1U);

    uint32_t cc = 0;
    if (xhci_wait_xfer_event(xc, dev->slot_id, 1U, &cc) != 0) {
        return -1;
    }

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
    if ((portsc & XHCI_PORTSC_CCS) == 0) {
        return 1; /* Empty port */
    }

    if ((portsc & XHCI_PORTSC_PED) == 0) {
        /* USB2 port needs Port Reset (preserve PP, never write 1 to PED or W1C bits) */
        uint32_t val = (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PR;
        mmio_w32(xc->op_base + portsc_reg, val);
        int enabled = 0;
        for (int i = 0; i < 2000000; i++) {
            portsc = mmio_r32(xc->op_base + portsc_reg);
            if ((portsc & XHCI_PORTSC_PR) == 0 && (portsc & XHCI_PORTSC_PED) != 0) {
                enabled = 1;
                break;
            }
            __builtin_ia32_pause();
        }
        if (!enabled) {
            printf("[driver_m4_xhci] FAIL: port %u reset timeout (portsc=0x%08x)\n", port_num, portsc);
            return -1;
        }
        /* Clear W1C PRC bit */
        mmio_w32(xc->op_base + portsc_reg,
                 (portsc & ~(XHCI_PORTSC_PED | XHCI_PORTSC_W1C_MASK)) | XHCI_PORTSC_PRC);
    }

    portsc = mmio_r32(xc->op_base + portsc_reg);
    uint8_t speed = (uint8_t)((portsc & XHCI_PORTSC_SPEED_MASK) >> XHCI_PORTSC_SPEED_SHIFT);
    uint16_t ep0_mps = 8U;
    if (speed == 3U) {
        ep0_mps = 64U;
    } else if (speed >= 4U) {
        ep0_mps = 512U;
    }

    /* Issue Enable Slot (type=9) */
    struct xhci_trb ev;
    if (xhci_run_cmd(xc, 0ULL, 0U, (TRB_TYPE_ENABLE_SLOT << 10), 0, &ev) != 0) {
        return -1;
    }
    uint8_t slot_id = (uint8_t)((ev.control >> 24) & 0xffU);
    if (slot_id == 0U || slot_id > MAX_SLOTS_SUPPORTED) {
        printf("[driver_m4_xhci] FAIL: invalid slot_id=%u\n", slot_id);
        return -1;
    }

    memset(out_dev, 0, sizeof(*out_dev));
    out_dev->slot_id  = slot_id;
    out_dev->port_num = port_num;
    out_dev->speed    = speed;
    out_dev->ep0_mps  = ep0_mps;

    if (alloc_transfer_ring(xc, &out_dev->ep0_ring) != 0) {
        return -1;
    }

    /* DCBAA[slot_id] = Device Context IOVA */
    uint64_t dev_ctx_iova = xc->info.dma_iova + DMA_OFF_DEV_CTX_BASE + (uint64_t)(slot_id - 1U) * DMA_DEV_CTX_STRIDE;
    volatile uint64_t *dcbaa = (volatile uint64_t *)(uintptr_t)(xc->info.dma_va + DMA_OFF_DCBAA);
    dcbaa[slot_id] = dev_ctx_iova;

    /* Prepare Input Context (Add = 0x3: Slot + EP0) */
    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
    uint32_t *icc = input_ctx_dw(xc, 0U);
    icc[1] = 0x3U;
    write_slot_ctx(input_ctx_dw(xc, 1U), port_num, speed, 1U);
    write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);

    /* Address Device (type=11) */
    if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                     ((uint32_t)slot_id << 24) | (TRB_TYPE_ADDRESS_DEVICE << 10), 0, &ev) != 0) {
        return -1;
    }

    /* GET_DESCRIPTOR(DEVICE, 8) first to check bMaxPacketSize0 on Full-Speed devices */
    uint8_t dev_desc[18];
    memset(dev_desc, 0, sizeof(dev_desc));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 8U, dev_desc) != 0) {
        return -1;
    }
    if (speed == 1U && dev_desc[7] != 0U && dev_desc[7] != ep0_mps) {
        ep0_mps = dev_desc[7];
        out_dev->ep0_mps = ep0_mps;
        memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_INPUT_CTX), 0, 33U * xc->ctx_stride);
        input_ctx_dw(xc, 0U)[1] = 0x2U; /* Evaluate EP0 */
        write_ep_ctx(input_ctx_dw(xc, 2U), 4U, ep0_mps, 0U, out_dev->ep0_ring.iova, 8U);
        if (xhci_run_cmd(xc, xc->info.dma_iova + DMA_OFF_INPUT_CTX, 0U,
                         ((uint32_t)slot_id << 24) | (TRB_TYPE_EVAL_CONTEXT << 10), 0, &ev) != 0) {
            return -1;
        }
    }

    /* GET_DESCRIPTOR(DEVICE, 18) */
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0100U, 0U, 18U, dev_desc) != 0) {
        return -1;
    }
    out_dev->vid = (uint16_t)dev_desc[8] | ((uint16_t)dev_desc[9] << 8);
    out_dev->pid = (uint16_t)dev_desc[10] | ((uint16_t)dev_desc[11] << 8);
    printf("[driver_m4_xhci @ core 0] port %u slot %u speed=%u vid:pid=%04x:%04x ep0_mps=%u\n",
           port_num, slot_id, speed, out_dev->vid, out_dev->pid, ep0_mps);

    /* GET_DESCRIPTOR(CONFIG, 9) -> full wTotalLength */
    uint8_t cfg_hdr[9];
    memset(cfg_hdr, 0, sizeof(cfg_hdr));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, 9U, cfg_hdr) != 0) {
        return -1;
    }
    uint16_t total_len = (uint16_t)cfg_hdr[2] | ((uint16_t)cfg_hdr[3] << 8);
    uint8_t cfg_val = cfg_hdr[5];
    if (total_len > 1024U) {
        total_len = 1024U;
    }
    uint8_t cfg_buf[1024];
    memset(cfg_buf, 0, sizeof(cfg_buf));
    if (usb_control_xfer(xc, out_dev, 0x80U, 0x06U, 0x0200U, 0U, total_len, cfg_buf) != 0) {
        return -1;
    }

    /* Walk configuration descriptors */
    uint8_t cur_iface = 0;
    uint8_t cur_cls = 0, cur_sub = 0, cur_proto = 0;
    uint8_t last_ep_is_in = 0;
    int last_ep_was_bulk = 0;
    for (uint16_t off = 0; off + 2U <= total_len;) {
        uint8_t dlen  = cfg_buf[off];
        uint8_t dtype = cfg_buf[off + 1U];
        if (dlen < 2U || off + dlen > total_len) {
            break;
        }
        if (dtype == 4U && dlen >= 9U) {
            cur_iface = cfg_buf[off + 2U];
            cur_cls   = cfg_buf[off + 5U];
            cur_sub   = cfg_buf[off + 6U];
            cur_proto = cfg_buf[off + 7U];
            last_ep_was_bulk = 0;
            if (cur_cls == 0x03U && cur_sub == 0x01U && cur_proto == 0x01U) {
                out_dev->has_hid_kbd = 1;
                out_dev->hid_iface = cur_iface;
            } else if (cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U) {
                out_dev->has_msc = 1;
                out_dev->msc_iface = cur_iface;
            }
        } else if (dtype == 5U && dlen >= 7U && cur_cls == 0x08U && cur_sub == 0x06U && cur_proto == 0x50U) {
            uint8_t ep_addr = cfg_buf[off + 2U];
            uint8_t bm_attr = cfg_buf[off + 3U] & 0x03U;
            uint16_t ep_mps = (uint16_t)cfg_buf[off + 4U] | ((uint16_t)cfg_buf[off + 5U] << 8);
            if (bm_attr == 2U) { /* Bulk */
                uint8_t ep_num = ep_addr & 0x0fU;
                int is_in = (ep_addr & 0x80U) != 0;
                last_ep_is_in = (uint8_t)is_in;
                last_ep_was_bulk = 1;
                if (is_in && out_dev->bulk_in_ep == 0U) {
                    out_dev->bulk_in_ep  = ep_addr;
                    out_dev->bulk_in_dci = (uint8_t)(ep_num * 2U + 1U);
                    out_dev->bulk_in_mps = ep_mps;
                } else if (!is_in && out_dev->bulk_out_ep == 0U) {
                    out_dev->bulk_out_ep  = ep_addr;
                    out_dev->bulk_out_dci = (uint8_t)(ep_num * 2U);
                    out_dev->bulk_out_mps = ep_mps;
                }
            } else {
                last_ep_was_bulk = 0;
            }
        } else if (dtype == 0x30U && dlen >= 6U && last_ep_was_bulk) {
            /* SuperSpeed Endpoint Companion Descriptor */
            uint8_t max_burst = cfg_buf[off + 2U];
            if (last_ep_is_in) {
                out_dev->bulk_in_burst = max_burst;
            } else {
                out_dev->bulk_out_burst = max_burst;
            }
            last_ep_was_bulk = 0;
        }
        off += dlen;
    }

    /* SET_CONFIGURATION */
    if (usb_control_xfer(xc, out_dev, 0x00U, 0x09U, cfg_val, 0U, 0U, NULL) != 0) {
        return -1;
    }
    return 0;
}

static int exercise_hid_kbd(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    /* SET_PROTOCOL(0 = Boot Protocol) */
    if (usb_control_xfer(xc, dev, 0x21U, 0x0bU, 0U, dev->hid_iface, 0U, NULL) != 0) {
        printf("[driver_m4_xhci] FAIL: HID SET_PROTOCOL failed\n");
        return -1;
    }
    /* GET_REPORT(Input, ID 0, 8 bytes) */
    uint8_t report[8];
    memset(report, 0xff, sizeof(report));
    if (usb_control_xfer(xc, dev, 0xa1U, 0x01U, 0x0100U, dev->hid_iface, 8U, report) != 0) {
        printf("[driver_m4_xhci] FAIL: HID GET_REPORT failed\n");
        return -1;
    }
    printf("[driver_m4_xhci @ core 0] HID Keyboard verified (slot=%u iface=%u report=%02x %02x %02x %02x %02x %02x %02x %02x)\n",
           dev->slot_id, dev->hid_iface,
           report[0], report[1], report[2], report[3],
           report[4], report[5], report[6], report[7]);
    return 0;
}

static int xhci_bulk_xfer(
    struct xhci_ctrl *xc,
    struct usb_dev_info *dev,
    struct xhci_ring *ring,
    uint8_t dci,
    uint64_t buf_iova,
    uint32_t len
) {
    ring_push_trb(ring, buf_iova, len,
                  (TRB_TYPE_NORMAL << 10) | (1U << 5) | (1U << 2));
    ring_doorbell(xc, dev->slot_id, dci);
    uint32_t cc = 0;
    return xhci_wait_xfer_event(xc, dev->slot_id, dci, &cc);
}

static int bot_scsi_cmd(
    struct xhci_ctrl *xc,
    struct usb_dev_info *dev,
    uint32_t tag,
    const uint8_t *cdb,
    uint8_t cdb_len,
    uint32_t data_len,
    int data_in,
    void *data_buf,
    uint8_t *csw_status_out
) {
    struct bot_cbw cbw;
    memset(&cbw, 0, sizeof(cbw));
    cbw.dCBWSignature          = 0x43425355U;
    cbw.dCBWTag                = tag;
    cbw.dCBWDataTransferLength = data_len;
    cbw.bmCBWFlags             = data_in ? 0x80U : 0x00U;
    cbw.bCBWLUN                = 0U;
    cbw.bCBWCBLength           = cdb_len;
    memcpy(cbw.CBWCB, cdb, cdb_len);

    memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CBW_BUF), &cbw, sizeof(cbw));
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                       xc->info.dma_iova + DMA_OFF_CBW_BUF, (uint32_t)sizeof(cbw)) != 0) {
        return -1;
    }

    if (data_len > 0U) {
        if (data_in) {
            memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), 0, data_len);
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len) != 0) {
                return -1;
            }
            if (data_buf) {
                memcpy(data_buf, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_len);
            }
        } else {
            if (data_buf) {
                memcpy((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_BULK_BUF), data_buf, data_len);
            }
            if (xhci_bulk_xfer(xc, dev, &dev->bulk_out_ring, dev->bulk_out_dci,
                               xc->info.dma_iova + DMA_OFF_BULK_BUF, data_len) != 0) {
                return -1;
            }
        }
    }

    memset((void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), 0, sizeof(struct bot_csw));
    if (xhci_bulk_xfer(xc, dev, &dev->bulk_in_ring, dev->bulk_in_dci,
                       xc->info.dma_iova + DMA_OFF_CSW_BUF, (uint32_t)sizeof(struct bot_csw)) != 0) {
        return -1;
    }
    struct bot_csw csw;
    memcpy(&csw, (const void *)(uintptr_t)(xc->info.dma_va + DMA_OFF_CSW_BUF), sizeof(csw));
    if (csw.dCSWSignature != 0x53425355U || csw.dCSWTag != tag) {
        printf("[driver_m4_xhci] FAIL: invalid CSW sig=0x%08x tag=0x%08x (exp 0x%08x)\n",
               csw.dCSWSignature, csw.dCSWTag, tag);
        return -1;
    }
    if (csw_status_out) {
        *csw_status_out = csw.bCSWStatus;
    }
    return 0;
}

static int exercise_bot_msc(struct xhci_ctrl *xc, struct usb_dev_info *dev) {
    if (dev->bulk_in_dci == 0U || dev->bulk_out_dci == 0U) {
        printf("[driver_m4_xhci] FAIL: missing Bulk endpoints on MSC device\n");
        return -1;
    }
    if (alloc_transfer_ring(xc, &dev->bulk_out_ring) != 0 ||
        alloc_transfer_ring(xc, &dev->bulk_in_ring) != 0) {
        return -1;
    }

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
                     ((uint32_t)dev->slot_id << 24) | (TRB_TYPE_CONFIG_EP << 10), 0, &ev) != 0) {
        printf("[driver_m4_xhci] FAIL: Configure Endpoint failed\n");
        return -1;
    }

    uint32_t tag = 1U;
    uint8_t csw_st = 0xffU;

    /* 1. SCSI INQUIRY (0x12) */
    uint8_t inq_cdb[6] = { 0x12U, 0U, 0U, 0U, 36U, 0U };
    uint8_t inq_data[36];
    memset(inq_data, 0, sizeof(inq_data));
    if (bot_scsi_cmd(xc, dev, tag++, inq_cdb, 6U, 36U, 1, inq_data, &csw_st) != 0 || csw_st != 0U) {
        printf("[driver_m4_xhci] FAIL: SCSI INQUIRY failed (csw=%u)\n", csw_st);
        return -1;
    }
    char vendor[9];
    memcpy(vendor, inq_data + 8, 8);
    vendor[8] = '\0';
    if (strstr(vendor, "QEMU") == NULL) {
        printf("[driver_m4_xhci] FAIL: SCSI INQUIRY vendor='%s' (expected 'QEMU')\n", vendor);
        return -1;
    }
    printf("[driver_m4_xhci @ core 0] SCSI INQUIRY verified vendor='%.8s' product='%.16s'\n",
           (const char *)(inq_data + 8), (const char *)(inq_data + 16));

    /* Clear any initial Unit Attention via TEST UNIT READY + REQUEST SENSE */
    uint8_t tur_cdb[6] = { 0x00U, 0U, 0U, 0U, 0U, 0U };
    if (bot_scsi_cmd(xc, dev, tag++, tur_cdb, 6U, 0U, 0, NULL, &csw_st) != 0) {
        return -1;
    }
    if (csw_st == 1U) {
        uint8_t sense_cdb[6] = { 0x03U, 0U, 0U, 0U, 18U, 0U };
        uint8_t sense_buf[18];
        if (bot_scsi_cmd(xc, dev, tag++, sense_cdb, 6U, 18U, 1, sense_buf, &csw_st) != 0) {
            return -1;
        }
        if (bot_scsi_cmd(xc, dev, tag++, tur_cdb, 6U, 0U, 0, NULL, &csw_st) != 0 || csw_st != 0U) {
            printf("[driver_m4_xhci] FAIL: TEST UNIT READY failed after REQUEST SENSE (csw=%u)\n", csw_st);
            return -1;
        }
    }

    /* 2. SCSI READ(10) LBA 0 (1 sector = 512 B) */
    uint8_t rd0_cdb[10] = { 0x28U, 0U, 0U, 0U, 0U, 0U, 0U, 0U, 1U, 0U };
    uint8_t sec0_actual[512];
    uint8_t sec0_expect[512];
    expected_lba0(sec0_expect);
    if (bot_scsi_cmd(xc, dev, tag++, rd0_cdb, 10U, 512U, 1, sec0_actual, &csw_st) != 0 || csw_st != 0U) {
        printf("[driver_m4_xhci] FAIL: SCSI READ(10) LBA 0 failed (csw=%u)\n", csw_st);
        return -1;
    }
    if (memcmp(sec0_actual, sec0_expect, 512U) != 0) {
        printf("[driver_m4_xhci] FAIL: LBA 0 data mismatch (got '%.33s')\n", (const char *)sec0_actual);
        return -1;
    }
    printf("[driver_m4_xhci @ core 0] SCSI READ(10) LBA 0 verified 512 bytes ('%.33s')\n",
           (const char *)sec0_actual);

    /* 3. SCSI WRITE(10) LBA 1 (1 sector = 512 B) */
    uint8_t wr1_cdb[10] = { 0x2AU, 0U, 0U, 0U, 0U, 1U, 0U, 0U, 1U, 0U };
    uint8_t sec1_write[512];
    expected_lba1(sec1_write);
    if (bot_scsi_cmd(xc, dev, tag++, wr1_cdb, 10U, 512U, 0, sec1_write, &csw_st) != 0 || csw_st != 0U) {
        printf("[driver_m4_xhci] FAIL: SCSI WRITE(10) LBA 1 failed (csw=%u)\n", csw_st);
        return -1;
    }

    /* 4. SCSI READ(10) LBA 1 readback verification */
    uint8_t rd1_cdb[10] = { 0x28U, 0U, 0U, 0U, 0U, 1U, 0U, 0U, 1U, 0U };
    uint8_t sec1_readback[512];
    memset(sec1_readback, 0, sizeof(sec1_readback));
    if (bot_scsi_cmd(xc, dev, tag++, rd1_cdb, 10U, 512U, 1, sec1_readback, &csw_st) != 0 || csw_st != 0U) {
        printf("[driver_m4_xhci] FAIL: SCSI READ(10) LBA 1 failed (csw=%u)\n", csw_st);
        return -1;
    }
    if (memcmp(sec1_readback, sec1_write, 512U) != 0) {
        printf("[driver_m4_xhci] FAIL: LBA 1 readback mismatch\n");
        return -1;
    }
    printf("[driver_m4_xhci @ core 0] SCSI WRITE(10)+READ(10) LBA 1 verified 512 bytes ('%.31s')\n",
           (const char *)sec1_readback);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    uint32_t claim_bdf = 0;
    uint16_t xhci_sid  = 0;
    if (find_free_xhci(&claim_bdf, &xhci_sid) != 0) {
        return 1;
    }

    struct xhci_ctrl xc;
    memset(&xc, 0, sizeof(xc));

    long h = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&xc.info, 0L);
    if (h < 0) {
        printf("[driver_m4_xhci] FAIL: SYS_LEXELL_VFIO_CLAIM errno=%d\n", errno);
        return 1;
    }
    if (xc.info.bdf != xhci_sid || xc.info.class_code != 0x0c0330U ||
        xc.info.bar0_va != 0x630000000000ULL || xc.info.dma_va != 0x620000000000ULL ||
        xc.info.dma_iova != 0x10000000ULL || xc.info.dma_size < 65536U ||
        xc.info.has_msix != 1) {
        printf("[driver_m4_xhci] FAIL: unexpected VfioDeviceInfo (class=0x%06x dma=%u msix=%u)\n",
               xc.info.class_code, xc.info.dma_size, xc.info.has_msix);
        return 1;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[driver_m4_xhci] FAIL: SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return 1;
    }
    xc.ring_ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    xc.cq_ring   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);

    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)xc.info.handle, 0L, (long)XHCI_IRQ_COOKIE) != 0) {
        printf("[driver_m4_xhci] FAIL: SYS_LEXELL_VFIO_BIND_IRQ errno=%d\n", errno);
        return 1;
    }

    if (xhci_hw_init(&xc) != 0) {
        return 1;
    }

    int kbd_done = 0;
    int msc_done = 0;
    for (uint8_t p = 1U; p <= xc.max_ports; p++) {
        struct usb_dev_info dev;
        int rc = setup_and_enumerate_port(&xc, p, &dev);
        if (rc < 0) {
            return 1;
        }
        if (rc > 0) {
            continue;
        }
        if (dev.has_hid_kbd && !kbd_done) {
            if (exercise_hid_kbd(&xc, &dev) != 0) {
                return 1;
            }
            kbd_done = 1;
        }
        if (dev.has_msc && !msc_done) {
            if (exercise_bot_msc(&xc, &dev) != 0) {
                return 1;
            }
            msc_done = 1;
        }
    }

    if (!kbd_done || !msc_done) {
        printf("[driver_m4_xhci] FAIL: missing USB class (kbd_done=%d msc_done=%d)\n",
               kbd_done, msc_done);
        return 1;
    }

    /* Stop xHCI cleanly before VFIO release */
    mmio_w32(xc.op_base + XHCI_OP_USBCMD, 0U);
    for (int i = 0; i < 100000; i++) {
        if ((mmio_r32(xc.op_base + XHCI_OP_USBSTS) & XHCI_STS_HCH) != 0) {
            break;
        }
        __builtin_ia32_pause();
    }

    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)xc.info.handle, (long)&fi) != 0) {
        printf("[driver_m4_xhci] FAIL: SYS_LEXELL_VFIO_RELEASE errno=%d\n", errno);
        return 1;
    }
    if (fi.fault_count != 0 || fi.irq_count == 0 || xc.irq_seen == 0) {
        printf("[driver_m4_xhci] FAIL: faults=%llu irq_count=%llu irq_seen=%llu\n",
               (unsigned long long)fi.fault_count,
               (unsigned long long)fi.irq_count,
               (unsigned long long)xc.irq_seen);
        return 1;
    }

    printf("[driver_m4_xhci @ core 0] released cleanly: irq_count=%llu irq_seen=%llu faults=%llu\n",
           (unsigned long long)fi.irq_count, (unsigned long long)xc.irq_seen,
           (unsigned long long)fi.fault_count);
    printf("DRIVER_M4_GATE29_PASS\n");
    return 0;
}
