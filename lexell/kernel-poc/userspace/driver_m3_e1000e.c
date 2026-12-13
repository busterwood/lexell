/* userspace/driver_m3_e1000e.c
 * Gate 28 (Driver M3): First Ring-3 IOMMU-Fenced Bare-Metal Intel 82574L (e1000e)
 * PCIe NIC Driver over LexVFIO, with ZERO Intel NIC code in Ring 0.
 *
 * Flow:
 *   1. Supervisor discovers free 8086:10d3 (e1000e) in /proc/pci, spawns Child 1.
 *   2. Child 1 claims e1000e via SYS_LEXELL_VFIO_CLAIM, sets up lexring, binds MSI-X 0 -> 0xE100,
 *      initializes 82574L RX/TX descriptor rings with VT-d IOVAs, prints READY.
 *   3. Echoes Batch 1 (3 host UDP packets) via LXL_CQE_F_IRQ + zero-copy LXL_OP_GRANT_PAGES
 *      (SQE_F_GRANT_VFIO_DMA SHARE_RO -> Core 1 driver_m3_app -> GRANT_MODE_MOVE reply -> TX).
 *   4. Supervisor kills Child 1 (SIGKILL) -> Ring-0 vfio.releaseAllForTcb revokes VT-d SLPT,
 *      disables Bus Master, performs PCIe FLR, bumps generation gen1 -> gen2.
 *   5. Supervisor respawns Child 2 -> claims gen2 == gen1+1, re-inits 82574L, prints RESPAWNED,
 *      echoes Batch 2 (3 more host UDP packets), verifies faultCount == 0 & irqCount > 0,
 *      shuts down Core 1 worker cleanly, releases VFIO, prints DRIVER_M3_GATE28_PASS.
 */
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <signal.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS      450L
#define SYS_LEXELL_PARK             451L
#define SYS_LEXELL_RECV_GRANT       453L
#define SYS_LEXELL_RELEASE_GRANT    454L
#define SYS_LEXELL_VFIO_CLAIM       460L
#define SYS_LEXELL_VFIO_BIND_IRQ    461L
#define SYS_LEXELL_VFIO_RELEASE     462L
#define SYS_LEXELL_VFIO_POLL_FAULTS 463L

#define LXL_OP_GRANT_PAGES          6U
#define GRANT_MODE_SHARE_RO         0U
#define GRANT_MODE_MOVE             1U
#define LXL_CQE_F_IRQ               (1U << 0)
#define SQE_F_GRANT_VFIO_DMA        (1U << 2)

#define SQ_RING_MASK                63U
#define CQ_RING_MASK                255U
#define IRQ_COOKIE                  0xE100ULL
#define UDP_LISTEN_PORT             7777U

/* Intel 82574L (e1000e) BAR0 MMIO Registers */
#define E1000_CTRL                  0x0000U
#define E1000_STATUS                0x0008U
#define E1000_ICR                   0x00C0U
#define E1000_ITR                   0x00C4U
#define E1000_IMS                   0x00D0U
#define E1000_IMC                   0x00D8U
#define E1000_EIAC                  0x00DCU
#define E1000_IAM                   0x00E0U
#define E1000_IVAR                  0x00E4U
#define E1000_RCTL                  0x0100U
#define E1000_TCTL                  0x0400U
#define E1000_TIPG                  0x0410U
#define E1000_RDBAL0                0x2800U
#define E1000_RDBAH0                0x2804U
#define E1000_RDLEN0                0x2808U
#define E1000_RDH0                  0x2810U
#define E1000_RDT0                  0x2818U
#define E1000_RDTR                  0x2820U
#define E1000_RXDCTL                0x2828U
#define E1000_RADV                  0x282CU
#define E1000_TDBAL0                0x3800U
#define E1000_TDBAH0                0x3804U
#define E1000_TDLEN0                0x3808U
#define E1000_TDH0                  0x3810U
#define E1000_TDT0                  0x3818U
#define E1000_TIDV                  0x3820U
#define E1000_TXDCTL                0x3828U
#define E1000_TADV                  0x382CU
#define E1000_RXCSUM                0x5000U
#define E1000_RFCTL                 0x5008U
#define E1000_MTA                   0x5200U
#define E1000_RAL0                  0x5400U
#define E1000_RAH0                  0x5404U

#define CTRL_LRST                   (1U << 3)
#define CTRL_SLU                    (1U << 6)
#define CTRL_RST                    (1U << 26)

#define RCTL_EN                     (1U << 1)
#define RCTL_BAM                    (1U << 15)
#define RCTL_SECRC                  (1U << 26)

#define TCTL_EN                     (1U << 1)
#define TCTL_PSP                    (1U << 3)
#define TCTL_CT_SHIFT               4
#define TCTL_COLD_SHIFT             12

#define RXD_STAT_DD                 0x01U
#define TXD_CMD_EOP                 0x01U
#define TXD_CMD_IFCS                0x02U
#define TXD_CMD_RS                  0x08U
#define TXD_STAT_DD                 0x01U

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

struct SqEntry {
    uint32_t opcode;
    uint32_t handleIdx;
    uint32_t arenaOffset;
    uint32_t byteLen;
    uint64_t sectorOrArg;
    uint64_t coroPtr;
    uint8_t  qosClass;
    uint8_t  enclaveFlags;
    uint16_t deadlineTicks;
    uint32_t flags;
    uint8_t  pad[24];
};

struct CqEntry {
    uint64_t coroPtr;
    int32_t  result;
    uint32_t flags;
};

struct GrantInfo {
    uint64_t userVaddr;
    uint32_t byteLen;
    uint32_t mode;
    uint32_t grantSeq;
    uint32_t pageCount;
    uint64_t reserved;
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

struct e1000_rx_desc {
    uint64_t buffer_addr;
    uint16_t length;
    uint16_t checksum;
    volatile uint8_t status;
    uint8_t  errors;
    uint16_t special;
};

struct e1000_tx_desc {
    uint64_t buffer_addr;
    uint16_t length;
    uint8_t  cso;
    uint8_t  cmd;
    volatile uint8_t status;
    uint8_t  css;
    uint16_t special;
};

_Static_assert(sizeof(struct e1000_rx_desc) == 16, "rx_desc size");
_Static_assert(sizeof(struct e1000_tx_desc) == 16, "tx_desc size");

static inline uint32_t mmio_r32(uint64_t addr) {
    return *(volatile uint32_t *)(uintptr_t)addr;
}

static inline void mmio_w32(uint64_t addr, uint32_t v) {
    *(volatile uint32_t *)(uintptr_t)addr = v;
}

static inline uint16_t be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static inline void put_be16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xffU);
}

static uint16_t ip_checksum(const uint8_t *buf, uint32_t len) {
    uint32_t sum = 0;
    for (uint32_t i = 0; i + 1 < len; i += 2) {
        sum += (uint32_t)be16(buf + i);
    }
    if (len & 1U) {
        sum += (uint32_t)buf[len - 1] << 8;
    }
    while (sum >> 16) {
        sum = (sum & 0xffffU) + (sum >> 16);
    }
    return (uint16_t)(~sum & 0xffffU);
}

static uint16_t udp_checksum(const uint8_t *src_ip, const uint8_t *dst_ip,
                             const uint8_t *udp_hdr, uint16_t udp_len) {
    uint32_t sum = 0;
    sum += be16(src_ip) + be16(src_ip + 2);
    sum += be16(dst_ip) + be16(dst_ip + 2);
    sum += 17U; /* IPPROTO_UDP */
    sum += udp_len;
    for (uint32_t i = 0; i + 1 < udp_len; i += 2) {
        if (i == 6U) continue; /* skip checksum field */
        sum += (uint32_t)be16(udp_hdr + i);
    }
    if (udp_len & 1U) {
        sum += (uint32_t)udp_hdr[udp_len - 1] << 8;
    }
    while (sum >> 16) {
        sum = (sum & 0xffffU) + (sum >> 16);
    }
    uint16_t csum = (uint16_t)(~sum & 0xffffU);
    return (csum == 0) ? 0xffffU : csum;
}

static void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64U) {
            sq[tail & SQ_RING_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1U, __ATOMIC_RELEASE);
            return;
        }
        __builtin_ia32_pause();
    }
}

static int find_free_e1000e(uint32_t *bdf_arg_out, uint16_t *sid_out) {
    int fd = open("/proc/pci", O_RDONLY);
    if (fd < 0) {
        printf("[driver_m3_e1000e] FAIL: open(/proc/pci) errno=%d\n", errno);
        return -1;
    }
    char buf[2048];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) {
        printf("[driver_m3_e1000e] FAIL: read(/proc/pci) n=%ld\n", (long)n);
        return -1;
    }
    buf[n] = '\0';
    printf("[driver_m3_e1000e @ core 0] /proc/pci:\n%s", buf);

    char *line = buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl) *nl = '\0';
        if (strstr(line, "vendor=0x8086") && strstr(line, "device=0x10d3") &&
            strstr(line, "class=0x020000") && strstr(line, "owner=free")) {
            unsigned int bus = 0, dev = 0, func = 0;
            if (sscanf(line, "bdf=%x:%x.%x", &bus, &dev, &func) == 3) {
                if (!strstr(line, "msix=1")) {
                    printf("[driver_m3_e1000e] FAIL: e1000e missing msix=1: %s\n", line);
                    return -1;
                }
                *bdf_arg_out = ((bus & 0xffU) << 16) | ((dev & 0xffU) << 8) | (func & 0xffU);
                *sid_out     = (uint16_t)(((bus & 0xffU) << 8) | ((dev & 0x1fU) << 3) | (func & 0x07U));
                return 0;
            }
        }
        line = nl ? (nl + 1) : NULL;
    }
    printf("[driver_m3_e1000e] FAIL: no free e1000e (8086:10d3) in /proc/pci\n");
    return -1;
}

static int e1000e_hw_init(const struct VfioDeviceInfo *info, uint8_t mac_out[6]) {
    uint64_t bar0 = info->bar0_va;

    mmio_w32(bar0 + E1000_IMC, 0xffffffffU);
    mmio_w32(bar0 + E1000_CTRL, mmio_r32(bar0 + E1000_CTRL) | CTRL_RST);
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(bar0 + E1000_CTRL) & CTRL_RST) == 0) {
            break;
        }
        __builtin_ia32_pause();
    }
    for (int i = 0; i < 10000; i++) {
        __builtin_ia32_pause();
    }
    if ((mmio_r32(bar0 + E1000_CTRL) & CTRL_RST) != 0) {
        return -1;
    }

    mmio_w32(bar0 + E1000_IMC, 0xffffffffU);
    (void)mmio_r32(bar0 + E1000_ICR);

    uint32_t ctrl = mmio_r32(bar0 + E1000_CTRL);
    ctrl = (ctrl | CTRL_SLU) & ~CTRL_LRST;
    mmio_w32(bar0 + E1000_CTRL, ctrl);

    uint32_t ral = mmio_r32(bar0 + E1000_RAL0);
    uint32_t rah = mmio_r32(bar0 + E1000_RAH0);
    mac_out[0] = (uint8_t)(ral & 0xffU);
    mac_out[1] = (uint8_t)((ral >> 8) & 0xffU);
    mac_out[2] = (uint8_t)((ral >> 16) & 0xffU);
    mac_out[3] = (uint8_t)((ral >> 24) & 0xffU);
    mac_out[4] = (uint8_t)(rah & 0xffU);
    mac_out[5] = (uint8_t)((rah >> 8) & 0xffU);
    mmio_w32(bar0 + E1000_RAH0, rah | 0x80000000U);

    for (uint32_t i = 0; i < 128U; i++) {
        mmio_w32(bar0 + E1000_MTA + i * 4U, 0U);
    }

    /* Layout VT-d DMA arena:
     *   0x0000..0x0FFF: RX descriptor ring (8 legacy 16B descs at IOVA 0x1000_0000)
     *   0x1000..0x1FFF: TX descriptor ring (8 legacy 16B descs at IOVA 0x1000_1000)
     *   0x2000..0x5FFF: 4 x 4 KiB RX packet buffers (IOVA 0x1000_2000..0x1000_5000)
     *   0x6000..0x7FFF: 2 x 4 KiB TX packet buffers (IOVA 0x1000_6000..0x1000_7000)
     */
    memset((void *)(uintptr_t)info->dma_va, 0, 32768);
    volatile struct e1000_rx_desc *rx = (volatile struct e1000_rx_desc *)(uintptr_t)(info->dma_va + 0x0000ULL);
    for (uint32_t i = 0; i < 8U; i++) {
        rx[i].buffer_addr = info->dma_iova + 0x2000ULL + (uint64_t)(i & 3U) * 0x1000ULL;
        rx[i].status = 0;
    }

    mmio_w32(bar0 + E1000_RXCSUM, 0U);
    mmio_w32(bar0 + E1000_RFCTL, 0U);
    mmio_w32(bar0 + E1000_RDTR, 0U);
    mmio_w32(bar0 + E1000_RADV, 0U);
    mmio_w32(bar0 + E1000_RDBAL0, (uint32_t)(info->dma_iova + 0x0000ULL));
    mmio_w32(bar0 + E1000_RDBAH0, (uint32_t)((info->dma_iova + 0x0000ULL) >> 32));
    mmio_w32(bar0 + E1000_RDLEN0, 8U * 16U);
    mmio_w32(bar0 + E1000_RDH0, 0U);
    mmio_w32(bar0 + E1000_RDT0, 4U); /* Hardware owns descriptors 0..3 -> 4 distinct RX pages */
    mmio_w32(bar0 + E1000_RXDCTL, mmio_r32(bar0 + E1000_RXDCTL) | (1U << 25));

    mmio_w32(bar0 + E1000_TIDV, 0U);
    mmio_w32(bar0 + E1000_TADV, 0U);
    mmio_w32(bar0 + E1000_TDBAL0, (uint32_t)(info->dma_iova + 0x1000ULL));
    mmio_w32(bar0 + E1000_TDBAH0, (uint32_t)((info->dma_iova + 0x1000ULL) >> 32));
    mmio_w32(bar0 + E1000_TDLEN0, 8U * 16U);
    mmio_w32(bar0 + E1000_TDH0, 0U);
    mmio_w32(bar0 + E1000_TDT0, 0U);
    mmio_w32(bar0 + E1000_TXDCTL, mmio_r32(bar0 + E1000_TXDCTL) | (1U << 25));

    mmio_w32(bar0 + E1000_RCTL, RCTL_EN | RCTL_BAM | RCTL_SECRC);
    mmio_w32(bar0 + E1000_TCTL, TCTL_EN | TCTL_PSP | (0x10U << TCTL_CT_SHIFT) | (0x40U << TCTL_COLD_SHIFT));
    mmio_w32(bar0 + E1000_TIPG, 0x0060200AU);

    /* Configure MSI-X vector 0 routing for RxQ0 & TxQ0 via IVAR */
    mmio_w32(bar0 + E1000_ITR, 0U);
    mmio_w32(bar0 + E1000_EIAC, 0U);
    mmio_w32(bar0 + E1000_IAM, 0U);
    mmio_w32(bar0 + E1000_IVAR, 0x80000000U | 0x00000808U);
    mmio_w32(bar0 + E1000_IMS, (1U << 20) | (1U << 22) | (1U << 7) | (1U << 0) | (1U << 1) | (1U << 4) | (1U << 6));
    (void)mmio_r32(bar0 + E1000_ICR);
    return 0;
}

static void e1000e_tx_frame(
    const struct VfioDeviceInfo *info,
    uint32_t *tx_idx,
    const uint8_t *frame,
    uint16_t len
) {
    uint32_t idx = *tx_idx;
    uint32_t buf_slot = idx & 1U;
    uint64_t buf_va = info->dma_va + 0x6000ULL + (uint64_t)buf_slot * 0x1000ULL;
    uint64_t buf_iova = info->dma_iova + 0x6000ULL + (uint64_t)buf_slot * 0x1000ULL;
    memcpy((void *)(uintptr_t)buf_va, frame, len);

    volatile struct e1000_tx_desc *tx = (volatile struct e1000_tx_desc *)(uintptr_t)(info->dma_va + 0x1000ULL);
    tx[idx].buffer_addr = buf_iova;
    tx[idx].length      = len;
    tx[idx].cso         = 0;
    tx[idx].cmd         = TXD_CMD_EOP | TXD_CMD_IFCS | TXD_CMD_RS;
    tx[idx].status      = 0;
    tx[idx].css         = 0;
    tx[idx].special     = 0;
    __atomic_thread_fence(__ATOMIC_RELEASE);

    uint32_t next_idx = (idx + 1U) & 7U;
    *tx_idx = next_idx;
    mmio_w32(info->bar0_va + E1000_TDT0, next_idx);

    for (int i = 0; i < 10000000; i++) {
        if ((__atomic_load_n(&tx[idx].status, __ATOMIC_ACQUIRE) & TXD_STAT_DD) != 0) {
            return;
        }
        __builtin_ia32_pause();
    }
}

static void handle_arp_packet(
    const struct VfioDeviceInfo *info,
    uint32_t *tx_idx,
    const uint8_t my_mac[6],
    const uint8_t *pkt,
    uint16_t len
) {
    if (len < 42U) return;
    uint16_t htype = be16(pkt + 14);
    uint16_t ptype = be16(pkt + 16);
    uint8_t  hlen  = pkt[18];
    uint8_t  plen  = pkt[19];
    uint16_t oper  = be16(pkt + 20);
    if (htype != 1U || ptype != 0x0800U || hlen != 6U || plen != 4U || oper != 1U) {
        return;
    }
    /* Target IP == 10.0.2.15 */
    if (pkt[38] != 10U || pkt[39] != 0U || pkt[40] != 2U || pkt[41] != 15U) {
        return;
    }
    uint8_t reply[42];
    memcpy(reply + 0, pkt + 6, 6);    /* eth dst = requester src mac */
    memcpy(reply + 6, my_mac, 6);     /* eth src = my mac */
    put_be16(reply + 12, 0x0806U);    /* ARP */
    put_be16(reply + 14, 1U);         /* Ethernet */
    put_be16(reply + 16, 0x0800U);    /* IPv4 */
    reply[18] = 6U;
    reply[19] = 4U;
    put_be16(reply + 20, 2U);         /* ARP Reply */
    memcpy(reply + 22, my_mac, 6);    /* SHA */
    reply[28] = 10U; reply[29] = 0U; reply[30] = 2U; reply[31] = 15U; /* SPA */
    memcpy(reply + 32, pkt + 22, 6);  /* THA */
    memcpy(reply + 38, pkt + 28, 4);  /* TPA */
    e1000e_tx_frame(info, tx_idx, reply, sizeof(reply));
}

static void drain_cq_irqs(
    const struct VfioDeviceInfo *info,
    struct RingCtrlPage *ctrl,
    struct CqEntry *cq_ring,
    uint64_t *irq_seen_out,
    uint64_t wait_cookie,
    int *got_cookie_out
) {
    for (;;) {
        uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = ctrl->cqHead;
        if (head == tail) {
            break;
        }
        struct CqEntry cqe = cq_ring[head & CQ_RING_MASK];
        __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 && cqe.coroPtr == IRQ_COOKIE &&
            (uint32_t)cqe.result == info->handle) {
            (*irq_seen_out)++;
            uint32_t icr = mmio_r32(info->bar0_va + E1000_ICR);
            if (icr != 0) {
                mmio_w32(info->bar0_va + E1000_ICR, icr);
            }
        } else if (wait_cookie != 0 && cqe.coroPtr == wait_cookie) {
            if (got_cookie_out) {
                *got_cookie_out = (cqe.result == 4096) ? 1 : -1;
            }
        }
    }
}

static int run_udp_echo_batch(
    const struct VfioDeviceInfo *info,
    struct RingCtrlPage *ctrl,
    struct SqEntry *sq_ring,
    struct CqEntry *cq_ring,
    const uint8_t my_mac[6],
    uint32_t seq_base,
    uint32_t count,
    uint64_t *irq_seen_out
) {
    volatile struct e1000_rx_desc *rx = (volatile struct e1000_rx_desc *)(uintptr_t)(info->dma_va + 0x0000ULL);
    uint32_t rx_idx = 0;
    uint32_t tx_idx = 0;
    uint32_t echoed = 0;

    while (echoed < count) {
        drain_cq_irqs(info, ctrl, cq_ring, irq_seen_out, 0, NULL);

        if ((__atomic_load_n(&rx[rx_idx].status, __ATOMIC_ACQUIRE) & RXD_STAT_DD) == 0) {
            /* Spin briefly with 0 syscalls, then park until MSI-X LXL_CQE_F_IRQ wakes us */
            int woke = 0;
            for (int spin = 0; spin < 4000; spin++) {
                if (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) != ctrl->cqHead ||
                    (__atomic_load_n(&rx[rx_idx].status, __ATOMIC_ACQUIRE) & RXD_STAT_DD) != 0) {
                    woke = 1;
                    break;
                }
                __builtin_ia32_pause();
            }
            if (!woke) {
                syscall(SYS_LEXELL_PARK);
            }
            continue;
        }

        uint32_t buf_slot = rx_idx & 3U;
        uint32_t rx_dma_off = 0x2000U + buf_slot * 0x1000U;
        const uint8_t *pkt = (const uint8_t *)(uintptr_t)(info->dma_va + rx_dma_off);
        uint16_t pkt_len = rx[rx_idx].length;
        uint16_t ethertype = (pkt_len >= 14U) ? be16(pkt + 12) : 0U;

        if (ethertype == 0x0806U) {
            handle_arp_packet(info, &tx_idx, my_mac, pkt, pkt_len);
        } else if (ethertype == 0x0800U && pkt_len >= 42U) {
            uint32_t ihl = (uint32_t)(pkt[14] & 0x0fU) * 4U;
            uint8_t  proto = pkt[23];
            if (ihl >= 20U && proto == 17U && pkt_len >= 14U + ihl + 8U) {
                uint16_t dport = be16(pkt + 14U + ihl + 2U);
                if (dport == UDP_LISTEN_PORT) {
                    uint8_t  peer_mac[6];
                    uint8_t  peer_ip[4];
                    uint8_t  local_ip[4];
                    uint16_t peer_port = be16(pkt + 14U + ihl);
                    memcpy(peer_mac, pkt + 6, 6);
                    memcpy(peer_ip, pkt + 26, 4);
                    memcpy(local_ip, pkt + 30, 4);

                    uint32_t seq = seq_base + echoed;
                    uint64_t grant_cookie = 0xA000ULL + seq;
                    struct SqEntry ge = {
                        .opcode      = LXL_OP_GRANT_PAGES,
                        .handleIdx   = 0,
                        .arenaOffset = rx_dma_off,
                        .byteLen     = 4096U,
                        .sectorOrArg = ((uint64_t)GRANT_MODE_SHARE_RO << 32) | (uint64_t)seq,
                        .coroPtr     = grant_cookie,
                        .qosClass    = 1,
                        .flags       = SQE_F_GRANT_VFIO_DMA
                    };
                    sq_push(ctrl, sq_ring, ge);

                    int got_grant = 0;
                    for (int tries = 0; tries < 20000000; tries++) {
                        drain_cq_irqs(info, ctrl, cq_ring, irq_seen_out, grant_cookie, &got_grant);
                        if (got_grant != 0) {
                            break;
                        }
                        if ((tries & 1023) == 1023) {
                            sched_yield();
                        }
                        __builtin_ia32_pause();
                    }
                    if (got_grant <= 0) {
                        printf("[driver_m3_e1000e] FAIL: VFIO SHARE_RO grant failed (got=%d)\n", got_grant);
                        return -1;
                    }

                    struct GrantInfo reply_g;
                    memset(&reply_g, 0, sizeof(reply_g));
                    if (syscall(SYS_LEXELL_RECV_GRANT, (long)&reply_g, 0L) != 0) {
                        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_RECV_GRANT failed\n");
                        return -2;
                    }
                    const uint8_t *rpage = (const uint8_t *)(uintptr_t)reply_g.userVaddr;
                    uint32_t reply_len = 0;
                    memcpy(&reply_len, rpage, 4);
                    if (reply_len > 1400U) {
                        syscall(SYS_LEXELL_RELEASE_GRANT);
                        printf("[driver_m3_e1000e] FAIL: invalid reply_len=%u\n", reply_len);
                        return -3;
                    }

                    uint8_t tx_buf[1518];
                    memcpy(tx_buf + 0, peer_mac, 6);
                    memcpy(tx_buf + 6, my_mac, 6);
                    put_be16(tx_buf + 12, 0x0800U);

                    uint16_t udp_len = (uint16_t)(8U + reply_len);
                    uint16_t ip_len  = (uint16_t)(20U + udp_len);
                    uint8_t *ip = tx_buf + 14;
                    ip[0] = 0x45U;
                    ip[1] = 0x00U;
                    put_be16(ip + 2, ip_len);
                    put_be16(ip + 4, (uint16_t)seq);
                    put_be16(ip + 6, 0x4000U); /* DF */
                    ip[8] = 64U;               /* TTL */
                    ip[9] = 17U;               /* UDP */
                    ip[10] = 0U; ip[11] = 0U;
                    memcpy(ip + 12, local_ip, 4);
                    memcpy(ip + 16, peer_ip, 4);
                    put_be16(ip + 10, ip_checksum(ip, 20U));

                    uint8_t *udp = ip + 20;
                    put_be16(udp + 0, UDP_LISTEN_PORT);
                    put_be16(udp + 2, peer_port);
                    put_be16(udp + 4, udp_len);
                    put_be16(udp + 6, 0U);
                    memcpy(udp + 8, rpage + 4, reply_len);
                    put_be16(udp + 6, udp_checksum(local_ip, peer_ip, udp, udp_len));

                    if (syscall(SYS_LEXELL_RELEASE_GRANT) != 0) {
                        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_RELEASE_GRANT failed\n");
                        return -4;
                    }

                    e1000e_tx_frame(info, &tx_idx, tx_buf, (uint16_t)(14U + ip_len));
                    echoed++;
                }
            }
        }

        uint32_t refill_idx = (rx_idx + 4U) & 7U;
        rx[rx_idx].status = 0;
        rx[refill_idx].buffer_addr = info->dma_iova + 0x2000ULL + (uint64_t)(refill_idx & 3U) * 0x1000ULL;
        rx[refill_idx].status = 0;
        __atomic_thread_fence(__ATOMIC_RELEASE);
        mmio_w32(info->bar0_va + E1000_RDT0, (rx_idx + 5U) & 7U);
        rx_idx = (rx_idx + 1U) & 7U;
    }
    return 0;
}

static int send_app_shutdown_grant(struct RingCtrlPage *ctrl, struct SqEntry *sq_ring, struct CqEntry *cq_ring) {
    struct SqEntry ge = {
        .opcode      = LXL_OP_GRANT_PAGES,
        .handleIdx   = 0,
        .arenaOffset = 0x8000U,
        .byteLen     = 4096U,
        .sectorOrArg = ((uint64_t)GRANT_MODE_SHARE_RO << 32) | 0xFFFFULL,
        .coroPtr     = 0xAFFFULL,
        .qosClass    = 1,
        .flags       = SQE_F_GRANT_VFIO_DMA
    };
    sq_push(ctrl, sq_ring, ge);
    for (int tries = 0; tries < 10000000; tries++) {
        uint32_t tail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);
        uint32_t head = ctrl->cqHead;
        if (head != tail) {
            struct CqEntry cqe = cq_ring[head & CQ_RING_MASK];
            __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
            if (cqe.coroPtr == 0xAFFFULL) {
                return (cqe.result == 4096) ? 0 : -1;
            }
        }
        if ((tries & 1023) == 1023) {
            sched_yield();
        }
        __builtin_ia32_pause();
    }
    return -2;
}

static int run_driver_child(
    uint32_t claim_bdf,
    uint16_t e1k_sid,
    int is_respawn,
    uint16_t expected_min_gen,
    int done_pipe_wr,
    int kill_pipe_rd
) {
    struct VfioDeviceInfo info;
    memset(&info, 0, sizeof(info));
    long h = syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info, 0L);
    if (h < 0) {
        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_VFIO_CLAIM errno=%d\n", errno);
        return 1;
    }
    if (info.bdf != e1k_sid || info.vendor_id != 0x8086U || info.device_id != 0x10d3U ||
        info.bar0_va != 0x630000000000ULL || info.bar0_mapped < 131072ULL ||
        info.dma_va != 0x620000000000ULL || info.dma_iova != 0x10000000ULL ||
        info.dma_size != 65536U || info.has_msix != 1) {
        printf("[driver_m3_e1000e] FAIL: unexpected VfioDeviceInfo (mapped=%llu dma=%u msix=%u flr=%u)\n",
               (unsigned long long)info.bar0_mapped, info.dma_size, info.has_msix, info.has_flr);
        return 2;
    }
    if (is_respawn && info.generation < expected_min_gen) {
        printf("[driver_m3_e1000e] FAIL: expected gen >= %u, got %u\n", expected_min_gen, info.generation);
        return 3;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_SETUP_RINGS errno=%d\n", errno);
        return 4;
    }
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(ring_va + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(ring_va + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000);

    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info.handle, 0L, (long)IRQ_COOKIE) != 0) {
        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_VFIO_BIND_IRQ errno=%d\n", errno);
        return 5;
    }

    uint8_t mac[6];
    if (e1000e_hw_init(&info, mac) != 0) {
        printf("[driver_m3_e1000e] FAIL: e1000e_hw_init failed\n");
        return 6;
    }

    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi);

    if (!is_respawn) {
        printf("[driver_m3_e1000e] READY mac=%02x:%02x:%02x:%02x:%02x:%02x port=%u gen=%u has_flr=%u\n",
               mac[0], mac[1], mac[2], mac[3], mac[4], mac[5], UDP_LISTEN_PORT, info.generation, info.has_flr);
    } else {
        printf("[driver_m3_e1000e] RESPAWNED gen=%u flr_count=%u mac=%02x:%02x:%02x:%02x:%02x:%02x\n",
               info.generation, fi.flr_count, mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]);
    }
    fflush(stdout);

    uint64_t irq_seen = 0;
    uint32_t seq_base = is_respawn ? 4U : 1U;
    if (run_udp_echo_batch(&info, ctrl, sq, cq, mac, seq_base, 3U, &irq_seen) != 0) {
        return 7;
    }

    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi) != 0 || fi.fault_count != 0 || fi.irq_count == 0 || irq_seen == 0) {
        printf("[driver_m3_e1000e] FAIL: post-batch faults=%llu irq_count=%llu irq_seen=%llu\n",
               (unsigned long long)fi.fault_count, (unsigned long long)fi.irq_count, (unsigned long long)irq_seen);
        return 8;
    }

    if (!is_respawn) {
        uint16_t g1 = info.generation;
        if (write(done_pipe_wr, &g1, sizeof(g1)) != (ssize_t)sizeof(g1)) {
            return 9;
        }
        /* Wait on pipe for supervisor SIGKILL mid-stream crash simulation */
        uint8_t dummy = 0;
        (void)read(kill_pipe_rd, &dummy, 1);
        return 10;
    }

    if (send_app_shutdown_grant(ctrl, sq, cq) != 0) {
        printf("[driver_m3_e1000e] FAIL: shutdown grant to driver_m3_app failed\n");
        return 11;
    }
    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info.handle, (long)&fi) != 0) {
        printf("[driver_m3_e1000e] FAIL: SYS_LEXELL_VFIO_RELEASE failed\n");
        return 12;
    }
    printf("[driver_m3_e1000e @ core 0] batch2 done: gen=%u irq_count=%llu flr_count=%u faults=%llu\n",
           info.generation, (unsigned long long)fi.irq_count, fi.flr_count, (unsigned long long)fi.fault_count);
    return 0;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    uint32_t claim_bdf = 0;
    uint16_t e1k_sid   = 0;
    if (find_free_e1000e(&claim_bdf, &e1k_sid) != 0) {
        return 1;
    }

    int done_pipe[2];
    int kill_pipe[2];
    if (pipe(done_pipe) != 0 || pipe(kill_pipe) != 0) {
        printf("[driver_m3_e1000e] FAIL: pipe errno=%d\n", errno);
        return 1;
    }

    pid_t c1 = fork();
    if (c1 < 0) {
        printf("[driver_m3_e1000e] FAIL: fork(1) errno=%d\n", errno);
        return 1;
    }
    if (c1 == 0) {
        close(done_pipe[0]);
        close(kill_pipe[1]);
        _exit(run_driver_child(claim_bdf, e1k_sid, 0, 1U, done_pipe[1], kill_pipe[0]));
    }
    close(done_pipe[1]);
    close(kill_pipe[0]);

    uint16_t gen1 = 0;
    if (read(done_pipe[0], &gen1, sizeof(gen1)) != (ssize_t)sizeof(gen1)) {
        printf("[driver_m3_e1000e] FAIL: Child 1 failed before Batch 1 completion\n");
        return 1;
    }
    close(done_pipe[0]);

    printf("[driver_m3_e1000e @ core 0] Killing Ring-3 e1000e driver child (pid=%d gen=%u) mid-stream...\n",
           (int)c1, gen1);
    if (kill(c1, SIGKILL) != 0) {
        printf("[driver_m3_e1000e] FAIL: kill(SIGKILL) errno=%d\n", errno);
        return 1;
    }
    int st1 = 0;
    if (waitpid(c1, &st1, 0) != c1 || !WIFSIGNALED(st1) || WTERMSIG(st1) != SIGKILL) {
        printf("[driver_m3_e1000e] FAIL: expected Child 1 SIGKILL, got st=0x%x\n", st1);
        return 1;
    }
    close(kill_pipe[1]);

    pid_t c2 = fork();
    if (c2 < 0) {
        printf("[driver_m3_e1000e] FAIL: fork(2) errno=%d\n", errno);
        return 1;
    }
    if (c2 == 0) {
        _exit(run_driver_child(claim_bdf, e1k_sid, 1, (uint16_t)(gen1 + 1U), -1, -1));
    }

    int st2 = 0;
    if (waitpid(c2, &st2, 0) != c2 || !WIFEXITED(st2) || WEXITSTATUS(st2) != 0) {
        printf("[driver_m3_e1000e] FAIL: Child 2 exited abnormally st=0x%x\n", st2);
        return 1;
    }

    printf("DRIVER_M3_GATE28_PASS\n");
    return 0;
}
