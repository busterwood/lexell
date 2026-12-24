/* userspace/igc_drv.c
 * Ring-3 Intel I225/I226 2.5GbE (igc) Poll-Mode NIC Driver over LexVFIO:
 *   - Supports PCI vendor 0x8086, device IDs 0x15f2 (I225-LM), 0x15f3 (I225-V),
 *     0x125b (I226-LM), 0x125c (I226-V)
 *   - 4 TX / 4 RX descriptor rings + MSI-X vector routing
 *   - Attaches lock-free L2 Ethernet SPSC ring pair to CoreNet via SYS_LEXELL_NETDEV_ATTACH (1475)
 *
 * CLI: igc_drv [bdf_hex_or_auto] [target_core] [--bridge] [--ready-fd <fd>]
 */
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      1450L
#define SYS_LEXELL_PARK             1451L
#define SYS_LEXELL_VFIO_CLAIM       1460L
#define SYS_LEXELL_VFIO_BIND_IRQ    1461L
#define SYS_LEXELL_VFIO_RELEASE     1462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 1463L
#define SYS_LEXELL_NETDEV_ATTACH    1475L

#define LXL_CQE_F_IRQ               (1U << 0)
#define CQ_RING_MASK                255U
#define IRQ_COOKIE_BASE             0x12250ULL

#define IGC_NUM_QUEUES              4U
#define IGC_DESC_COUNT              8U

/* Intel I225/I226 (igc) MMIO Registers */
#define IGC_CTRL                    0x0000U
#define IGC_STATUS                  0x0008U
#define IGC_CTRL_EXT                0x0018U
#define IGC_RCTL                    0x0100U
#define IGC_TCTL                    0x0400U
#define IGC_TIPG                    0x0410U
#define IGC_EICR                    0x1580U
#define IGC_EIMS                    0x1524U
#define IGC_EIMC                    0x1528U
#define IGC_EIAC                    0x152CU
#define IGC_GPIE                    0x1514U
#define IGC_IVAR0                   0x1700U
#define IGC_IVAR_MISC               0x1740U
#define IGC_RXPBSIZE                0x2404U
#define IGC_TXPBSIZE                0x3404U
#define IGC_MTA_BASE                0x5200U
#define IGC_RAL0                    0x5400U
#define IGC_RAH0                    0x5404U

#define IGC_RDBAL(q)                (0xC000U + (uint32_t)(q) * 0x40U)
#define IGC_RDBAH(q)                (0xC004U + (uint32_t)(q) * 0x40U)
#define IGC_RDLEN(q)                (0xC008U + (uint32_t)(q) * 0x40U)
#define IGC_SRRCTL(q)               (0xC00CU + (uint32_t)(q) * 0x40U)
#define IGC_RDH(q)                  (0xC010U + (uint32_t)(q) * 0x40U)
#define IGC_RDT(q)                  (0xC018U + (uint32_t)(q) * 0x40U)
#define IGC_RXDCTL(q)               (0xC028U + (uint32_t)(q) * 0x40U)

#define IGC_TDBAL(q)                (0xE000U + (uint32_t)(q) * 0x40U)
#define IGC_TDBAH(q)                (0xE004U + (uint32_t)(q) * 0x40U)
#define IGC_TDLEN(q)                (0xE008U + (uint32_t)(q) * 0x40U)
#define IGC_TDH(q)                  (0xE010U + (uint32_t)(q) * 0x40U)
#define IGC_TDT(q)                  (0xE018U + (uint32_t)(q) * 0x40U)
#define IGC_TXDCTL(q)               (0xE028U + (uint32_t)(q) * 0x40U)

#define IGC_CTRL_SLU                (1U << 6)
#define IGC_CTRL_RST                (1U << 26)
#define IGC_CTRL_DEV_RST            (1U << 29)
#define IGC_CTRL_EXT_DRV_LOAD       (1U << 28)
#define IGC_GPIE_MSIX_MODE          (1U << 4)
#define IGC_GPIE_EIAME              (1U << 30)
#define IGC_GPIE_PBA_SUP            (1U << 31)
#define IGC_RCTL_EN                 (1U << 1)
#define IGC_RCTL_BAM                (1U << 15)
#define IGC_RCTL_SECRC              (1U << 26)
#define IGC_TCTL_EN                 (1U << 1)
#define IGC_TCTL_PSP                (1U << 3)
#define IGC_RXDCTL_ENABLE           (1U << 25)
#define IGC_TXDCTL_ENABLE           (1U << 25)
#define IGC_SRRCTL_DESCTYPE_ADV     (1U << 25)

#define IGC_RXD_STAT_DD             0x01U
#define IGC_RXD_STAT_EOP            0x02U
#define IGC_ADVTXD_DTYP_DATA        (0x3U << 20)
#define IGC_ADVTXD_DCMD_EOP         (1U << 24)
#define IGC_ADVTXD_DCMD_IFCS        (1U << 25)
#define IGC_ADVTXD_DCMD_RS          (1U << 27)
#define IGC_ADVTXD_DCMD_DEXT        (1U << 29)
#define IGC_TXD_STAT_DD             0x01U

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

struct LexNetBridgeCtrl {
    volatile uint32_t txHead;
    volatile uint32_t txTail;
    volatile uint32_t rxHead;
    volatile uint32_t rxTail;
    uint32_t ringSlots;
    uint32_t slotStride;
    uint32_t mtu;
    uint32_t flags;
    uint8_t  mac[6];
    uint16_t padM;
    uint64_t txPackets;
    uint64_t rxPackets;
};

struct LexNetdevAttach {
    uint64_t ctrl_va;
    uint64_t tx_ring_va;
    uint64_t rx_ring_va;
    uint32_t ring_slots;
    uint32_t mtu;
    uint8_t  mac[6];
    uint16_t flags;
};

/* 16-byte Advanced RX descriptor (write-back layout) */
struct igc_adv_rx_desc {
    uint64_t pkt_addr;
    uint64_t hdr_addr;
};

struct igc_adv_rx_wb {
    uint32_t rss_info;
    uint32_t pkt_info;
    volatile uint32_t status_error;
    uint16_t length;
    uint16_t vlan;
};

/* 16-byte Advanced TX descriptor */
struct igc_adv_tx_desc {
    uint64_t buffer_addr;
    uint32_t cmd_type_len;
    volatile uint32_t olinfo_status;
};

static volatile sig_atomic_t g_stop = 0;
static void sig_handler(int sig) { (void)sig; g_stop = 1; }

static inline uint32_t mmio_r32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static inline void mmio_w32(uint64_t addr, uint32_t v) { *(volatile uint32_t *)(uintptr_t)addr = v; }

static int is_supported_igc_did(uint16_t did) {
    return did == 0x15f2U || did == 0x15f3U || did == 0x125bU || did == 0x125cU;
}

static int parse_bdf_arg(const char *arg, uint32_t *bdf_arg_out, uint16_t *sid_out) {
    if (strcmp(arg, "auto") != 0) {
        unsigned int bus = 0, dev = 0, func = 0;
        if (sscanf(arg, "%x:%x.%x", &bus, &dev, &func) == 3) {
            *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
            *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
            return 0;
        }
        unsigned long raw = strtoul(arg, NULL, 16);
        *bdf_arg_out = (uint32_t)raw;
        *sid_out     = (uint16_t)((((raw >> 16) & 0xffUL) << 8) | (((raw >> 8) & 0x1fUL) << 3) | (raw & 0x07UL));
        return 0;
    }

    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) return -1;
    char buf[3072];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return -1;
    buf[n] = '\0';

    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "vendor=0x8086") && strstr(line, "class=0x020000") &&
            strstr(line, "owner=free") && strstr(line, "msix=1") &&
            (strstr(line, "device=0x15f2") || strstr(line, "device=0x15f3") ||
             strstr(line, "device=0x125b") || strstr(line, "device=0x125c"))) {
            unsigned int b = 0, d = 0, f = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &b, &d, &f) == 3) {
                *bdf_arg_out = ((b & 0xffU) << 16) | ((d & 0xffU) << 8) | (f & 0xffU);
                *sid_out     = (uint16_t)(((b & 0xffU) << 8) | ((d & 0x1fU) << 3) | (f & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    return -1;
}

/*
 * DMA arena layout (64 KiB = 16 * 4 KiB pages):
 *   0x0000..0x0FFF : 4x RX descriptor rings (4 * 8 * 16 B = 512 B, 128 B/queue)
 *   0x1000..0x1FFF : 4x TX descriptor rings (4 * 8 * 16 B = 512 B, 128 B/queue)
 *   0x2000..0x5FFF : RX buffers (4 queues * 2 slots * 2048 B = 16 KiB)
 *   0x6000..0x7FFF : TX buffers (4 queues * 1 slot * 2048 B = 8 KiB)
 *   0x8000..0x8FFF : LexNetBridgeCtrl (4 KiB)
 *   0x9000..0xAFFF : L2 TX SPSC ring (4 slots * 2048 B = 8 KiB)
 *   0xB000..0xCFFF : L2 RX SPSC ring (4 slots * 2048 B = 8 KiB)
 */
static int igc_hw_init(const struct VfioDeviceInfo *info, uint8_t mac_out[6]) {
    uint64_t bar0 = info->bar0_va;

    mmio_w32(bar0 + IGC_EIMC, 0xffffffffU);
    mmio_w32(bar0 + IGC_CTRL, mmio_r32(bar0 + IGC_CTRL) | IGC_CTRL_DEV_RST);
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(bar0 + IGC_CTRL) & (IGC_CTRL_RST | IGC_CTRL_DEV_RST)) == 0) break;
        __builtin_ia32_pause();
    }
    if ((mmio_r32(bar0 + IGC_CTRL) & IGC_CTRL_RST) != 0) return -1;

    mmio_w32(bar0 + IGC_EIMC, 0xffffffffU);
    (void)mmio_r32(bar0 + IGC_EICR);
    mmio_w32(bar0 + IGC_CTRL, mmio_r32(bar0 + IGC_CTRL) | IGC_CTRL_SLU);
    mmio_w32(bar0 + IGC_CTRL_EXT, mmio_r32(bar0 + IGC_CTRL_EXT) | IGC_CTRL_EXT_DRV_LOAD);

    uint32_t ral = mmio_r32(bar0 + IGC_RAL0);
    uint32_t rah = mmio_r32(bar0 + IGC_RAH0);
    mac_out[0] = (uint8_t)(ral & 0xffU);       mac_out[1] = (uint8_t)((ral >> 8) & 0xffU);
    mac_out[2] = (uint8_t)((ral >> 16) & 0xffU); mac_out[3] = (uint8_t)((ral >> 24) & 0xffU);
    mac_out[4] = (uint8_t)(rah & 0xffU);       mac_out[5] = (uint8_t)((rah >> 8) & 0xffU);
    mmio_w32(bar0 + IGC_RAH0, rah | 0x80000000U);

    for (uint32_t i = 0; i < 128U; i++) mmio_w32(bar0 + IGC_MTA_BASE + i * 4U, 0U);
    mmio_w32(bar0 + IGC_RXPBSIZE, 34U);
    mmio_w32(bar0 + IGC_TXPBSIZE, 20U);

    memset((void *)(uintptr_t)info->dma_va, 0, info->dma_size);

    for (uint32_t q = 0; q < IGC_NUM_QUEUES; q++) {
        uint64_t rring_off = (uint64_t)q * 128ULL;
        volatile struct igc_adv_rx_desc *rx =
            (volatile struct igc_adv_rx_desc *)(uintptr_t)(info->dma_va + rring_off);
        for (uint32_t i = 0; i < IGC_DESC_COUNT; i++) {
            uint64_t buf_off = 0x2000ULL + (uint64_t)q * 0x1000ULL + (uint64_t)(i & 1U) * 2048ULL;
            rx[i].pkt_addr = info->dma_iova + buf_off;
            rx[i].hdr_addr = 0ULL;
        }
        mmio_w32(bar0 + IGC_RXDCTL(q), 0U);
        mmio_w32(bar0 + IGC_SRRCTL(q), IGC_SRRCTL_DESCTYPE_ADV | 2U); /* 2 KiB buffer */
        mmio_w32(bar0 + IGC_RDBAL(q), (uint32_t)(info->dma_iova + rring_off));
        mmio_w32(bar0 + IGC_RDBAH(q), (uint32_t)((info->dma_iova + rring_off) >> 32));
        mmio_w32(bar0 + IGC_RDLEN(q), IGC_DESC_COUNT * 16U);
        mmio_w32(bar0 + IGC_RDH(q), 0U);
        mmio_w32(bar0 + IGC_RDT(q), 2U);
        mmio_w32(bar0 + IGC_RXDCTL(q), IGC_RXDCTL_ENABLE);

        uint64_t tring_off = 0x1000ULL + (uint64_t)q * 128ULL;
        mmio_w32(bar0 + IGC_TXDCTL(q), 0U);
        mmio_w32(bar0 + IGC_TDBAL(q), (uint32_t)(info->dma_iova + tring_off));
        mmio_w32(bar0 + IGC_TDBAH(q), (uint32_t)((info->dma_iova + tring_off) >> 32));
        mmio_w32(bar0 + IGC_TDLEN(q), IGC_DESC_COUNT * 16U);
        mmio_w32(bar0 + IGC_TDH(q), 0U);
        mmio_w32(bar0 + IGC_TDT(q), 0U);
        mmio_w32(bar0 + IGC_TXDCTL(q), IGC_TXDCTL_ENABLE);
    }

    mmio_w32(bar0 + IGC_RCTL, IGC_RCTL_EN | IGC_RCTL_BAM | IGC_RCTL_SECRC);
    mmio_w32(bar0 + IGC_TCTL, IGC_TCTL_EN | IGC_TCTL_PSP | (0x10U << 4) | (0x40U << 12));
    mmio_w32(bar0 + IGC_TIPG, 0x0060200AU);

    /* Route 4 RX/TX queues to MSI-X entries 0..3 */
    mmio_w32(bar0 + IGC_GPIE, IGC_GPIE_MSIX_MODE | IGC_GPIE_EIAME | IGC_GPIE_PBA_SUP);
    mmio_w32(bar0 + IGC_IVAR0, 0x80808080U | 0x03020100U);
    mmio_w32(bar0 + IGC_IVAR0 + 4U, 0x80808080U | 0x03020100U);
    mmio_w32(bar0 + IGC_IVAR_MISC, 0x00008000U);
    mmio_w32(bar0 + IGC_EIAC, 0x0000000fU);
    mmio_w32(bar0 + IGC_EIMS, 0x8000000fU);
    (void)mmio_r32(bar0 + IGC_EICR);
    return 0;
}

static void igc_tx_frame(const struct VfioDeviceInfo *info, uint32_t q, uint32_t *tx_idx,
                         const uint8_t *frame, uint16_t len) {
    uint32_t idx = *tx_idx;
    uint64_t buf_off  = 0x6000ULL + (uint64_t)q * 2048ULL;
    memcpy((void *)(uintptr_t)(info->dma_va + buf_off), frame, len);

    volatile struct igc_adv_tx_desc *tx =
        (volatile struct igc_adv_tx_desc *)(uintptr_t)(info->dma_va + 0x1000ULL + (uint64_t)q * 128ULL);
    tx[idx].buffer_addr   = info->dma_iova + buf_off;
    tx[idx].cmd_type_len  = IGC_ADVTXD_DTYP_DATA | IGC_ADVTXD_DCMD_DEXT |
                            IGC_ADVTXD_DCMD_EOP | IGC_ADVTXD_DCMD_IFCS | IGC_ADVTXD_DCMD_RS |
                            (uint32_t)len;
    tx[idx].olinfo_status = ((uint32_t)len << 14);
    __atomic_thread_fence(__ATOMIC_RELEASE);

    uint32_t next_idx = (idx + 1U) & (IGC_DESC_COUNT - 1U);
    *tx_idx = next_idx;
    mmio_w32(info->bar0_va + IGC_TDT(q), next_idx);

    for (int i = 0; i < 10000000; i++) {
        if ((__atomic_load_n(&tx[idx].olinfo_status, __ATOMIC_ACQUIRE) & IGC_TXD_STAT_DD) != 0U) return;
        __builtin_ia32_pause();
    }
}

static void drain_cq_irqs(const struct VfioDeviceInfo *info, struct RingCtrlPage *ctrl,
                          struct CqEntry *cq_ring, uint64_t *irq_seen_out) {
    for (;;) {
        uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = ctrl->cqHead;
        if (head == tail) break;
        struct CqEntry cqe = cq_ring[head & CQ_RING_MASK];
        __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 &&
            (cqe.coroPtr >= IRQ_COOKIE_BASE && cqe.coroPtr < IRQ_COOKIE_BASE + IGC_NUM_QUEUES) &&
            (uint32_t)cqe.result == info->handle) {
            (*irq_seen_out)++;
            uint32_t eicr = mmio_r32(info->bar0_va + IGC_EICR);
            if (eicr != 0U) mmio_w32(info->bar0_va + IGC_EICR, eicr);
        }
    }
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int ready_fd = -1;
    const char *bdf_arg = "auto";
    uint32_t target_core = 0U;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bridge") == 0) continue;
        else if (strcmp(argv[i], "--ready-fd") == 0 && (i + 1) < argc) ready_fd = atoi(argv[++i]);
        else if (strcmp(bdf_arg, "auto") == 0 && i == 1) bdf_arg = argv[i];
        else if (i == 2) target_core = (uint32_t)atoi(argv[i]);
    }

    uint32_t claim_bdf = 0;
    uint16_t sid = 0;
    if (parse_bdf_arg(bdf_arg, &claim_bdf, &sid) != 0) {
        printf("[igc_drv] FAIL: no free Intel I225/I226 (igc) NIC found (%s)\n", bdf_arg);
        return 1;
    }

    struct VfioDeviceInfo info;
    memset(&info, 0, sizeof(info));
    if (syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info, 0L) < 0 ||
        info.bdf != sid || info.vendor_id != 0x8086U || !is_supported_igc_did(info.device_id)) {
        printf("[igc_drv] FAIL: SYS_LEXELL_VFIO_CLAIM errno=%d\n", errno);
        return 1;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) return 1;
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);

    for (uint32_t q = 0; q < IGC_NUM_QUEUES; q++) {
        uint64_t msix_arg = ((uint64_t)(target_core & 0xffU) << 16) | (uint64_t)q;
        if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info.handle, (long)msix_arg,
                    (long)(IRQ_COOKIE_BASE + q)) != 0) {
            break;
        }
    }

    uint8_t mac[6];
    if (igc_hw_init(&info, mac) != 0) {
        printf("[igc_drv] FAIL: igc_hw_init failed\n");
        return 1;
    }

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = sig_handler;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    uint64_t ctrl_va = info.dma_va + 0x8000ULL;
    uint64_t tx_va   = info.dma_va + 0x9000ULL;
    uint64_t rx_va   = info.dma_va + 0xB000ULL;
    struct LexNetBridgeCtrl *bctrl = (struct LexNetBridgeCtrl *)(uintptr_t)ctrl_va;

    struct LexNetdevAttach att;
    memset(&att, 0, sizeof(att));
    att.ctrl_va    = ctrl_va;
    att.tx_ring_va = tx_va;
    att.rx_ring_va = rx_va;
    att.ring_slots = 4U;
    att.mtu        = 1500U;
    memcpy(att.mac, mac, 6);
    att.flags      = 0U;
    if (syscall(SYS_LEXELL_NETDEV_ATTACH, (long)&att) != 0) {
        printf("[igc_drv] FAIL: SYS_LEXELL_NETDEV_ATTACH errno=%d\n", errno);
        return 1;
    }
    if (ready_fd >= 0) {
        (void)write(ready_fd, "READY\n", 6);
        close(ready_fd);
    }

    uint32_t rx_idx[IGC_NUM_QUEUES] = { 0, 0, 0, 0 };
    uint32_t tx_idx[IGC_NUM_QUEUES] = { 0, 0, 0, 0 };
    uint32_t next_txq = 0U;
    uint64_t irq_seen = 0ULL;
    uint32_t idle_spins = 0U;
    struct LexNetdevAttach kick_req;
    memset(&kick_req, 0, sizeof(kick_req));
    kick_req.flags = 2U;

    while (!g_stop) {
        int did_work = 0;
        drain_cq_irqs(&info, ctrl, cq, &irq_seen);

        int rx_pushed = 0;
        for (uint32_t q = 0; q < IGC_NUM_QUEUES; q++) {
            uint64_t rring_off = (uint64_t)q * 128ULL;
            volatile struct igc_adv_rx_desc *rx =
                (volatile struct igc_adv_rx_desc *)(uintptr_t)(info.dma_va + rring_off);
            volatile struct igc_adv_rx_wb *wb =
                (volatile struct igc_adv_rx_wb *)(uintptr_t)(info.dma_va + rring_off);
            while ((__atomic_load_n(&wb[rx_idx[q]].status_error, __ATOMIC_ACQUIRE) & IGC_RXD_STAT_DD) != 0U) {
                uint32_t rxH = __atomic_load_n(&bctrl->rxHead, __ATOMIC_ACQUIRE);
                uint32_t rxT = bctrl->rxTail;
                if ((rxT - rxH) >= 4U) break;

                uint32_t idx = rx_idx[q];
                uint16_t plen = wb[idx].length;
                uint64_t pkt_off = 0x2000ULL + (uint64_t)q * 0x1000ULL + (uint64_t)(idx & 1U) * 2048ULL;
                if (plen >= 14U && plen <= 1514U) {
                    uint32_t slot = rxT & 3U;
                    uint64_t slot_va = rx_va + (uint64_t)slot * 2048ULL;
                    memcpy((void *)(uintptr_t)(slot_va + 16ULL),
                           (const void *)(uintptr_t)(info.dma_va + pkt_off), plen);
                    __atomic_store_n((uint32_t *)(uintptr_t)slot_va, (uint32_t)plen, __ATOMIC_RELEASE);
                    __atomic_store_n(&bctrl->rxTail, rxT + 1U, __ATOMIC_RELEASE);
                    rx_pushed++;
                }

                uint32_t refill_idx = (idx + 2U) & (IGC_DESC_COUNT - 1U);
                uint64_t refill_off = 0x2000ULL + (uint64_t)q * 0x1000ULL + (uint64_t)(refill_idx & 1U) * 2048ULL;
                rx[refill_idx].pkt_addr = info.dma_iova + refill_off;
                rx[refill_idx].hdr_addr = 0ULL;
                __atomic_thread_fence(__ATOMIC_RELEASE);
                mmio_w32(info.bar0_va + IGC_RDT(q), (idx + 3U) & (IGC_DESC_COUNT - 1U));
                rx_idx[q] = (idx + 1U) & (IGC_DESC_COUNT - 1U);
                did_work = 1;
            }
        }
        if (rx_pushed > 0) (void)syscall(SYS_LEXELL_NETDEV_ATTACH, (long)&kick_req);

        for (;;) {
            uint32_t txH = bctrl->txHead;
            uint32_t txT = __atomic_load_n(&bctrl->txTail, __ATOMIC_ACQUIRE);
            if (txH == txT) break;
            uint32_t slot = txH & 3U;
            uint64_t slot_va = tx_va + (uint64_t)slot * 2048ULL;
            uint32_t plen = __atomic_load_n((uint32_t *)(uintptr_t)slot_va, __ATOMIC_ACQUIRE);
            if (plen >= 14U && plen <= 1514U) {
                uint32_t q = next_txq & (IGC_NUM_QUEUES - 1U);
                igc_tx_frame(&info, q, &tx_idx[q], (const uint8_t *)(uintptr_t)(slot_va + 16ULL), (uint16_t)plen);
                next_txq++;
            }
            __atomic_store_n(&bctrl->txHead, txH + 1U, __ATOMIC_RELEASE);
            did_work = 1;
        }

        if (!did_work) {
            idle_spins++;
            if (idle_spins >= 32U) {
                struct timespec ts = { 0, 100000L };
                nanosleep(&ts, NULL);
                idle_spins = 0U;
            } else {
                __builtin_ia32_pause();
            }
        } else {
            idle_spins = 0U;
        }
    }

    att.flags = 1U;
    (void)syscall(SYS_LEXELL_NETDEV_ATTACH, (long)&att);
    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    (void)syscall(SYS_LEXELL_VFIO_RELEASE, (long)info.handle, (long)&fi);
    return 0;
}
