/* userspace/e1000e_drv.c
 * Standalone Ring-3 Intel 82574L (e1000e) NIC Daemon over LexVFIO:
 *   - Multi-core MSI-X affinity (`target_core` in SYS_LEXELL_VFIO_BIND_IRQ)
 *   - Real RFC 2131 DHCP client (DHCPDISCOVER -> DHCPOFFER -> DHCPREQUEST -> DHCPACK)
 *   - ARP responder & RFC 862 UDP echo using the DHCP-acquired IP address
 *
 * CLI: e1000e_drv <bdf_hex_or_auto> <target_core> <port> <max_echoes> [done_wr_fd]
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
#define IRQ_COOKIE                  0xE100ULL

/* Intel 82574L (e1000e) MMIO Registers */
#define E1000_CTRL                  0x0000U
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
#define RXD_STAT_DD                 0x01U
#define TXD_CMD_EOP                 0x01U
#define TXD_CMD_IFCS                0x02U
#define TXD_CMD_RS                  0x08U
#define TXD_STAT_DD                 0x01U

#define DHCP_SERVER_PORT            67U
#define DHCP_CLIENT_PORT            68U
#define DHCP_MAGIC_COOKIE           0x63825363U
#define DHCP_MSG_DISCOVER           1U
#define DHCP_MSG_OFFER              2U
#define DHCP_MSG_REQUEST            3U
#define DHCP_MSG_ACK                5U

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

struct dhcp_lease {
    uint8_t ip[4];
    uint8_t mask[4];
    uint8_t gw[4];
    uint8_t dns[4];
    uint8_t server_id[4];
};

static inline uint32_t mmio_r32(uint64_t addr) { return *(volatile uint32_t *)(uintptr_t)addr; }
static inline void mmio_w32(uint64_t addr, uint32_t v) { *(volatile uint32_t *)(uintptr_t)addr = v; }
static inline uint16_t be16(const uint8_t *p) { return (uint16_t)(((uint16_t)p[0] << 8) | p[1]); }
static inline uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}
static inline void put_be16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v >> 8); p[1] = (uint8_t)(v & 0xffU); }
static inline void put_be32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v >> 24); p[1] = (uint8_t)((v >> 16) & 0xffU);
    p[2] = (uint8_t)((v >> 8) & 0xffU); p[3] = (uint8_t)(v & 0xffU);
}

static uint16_t ip_checksum(const uint8_t *buf, uint32_t len) {
    uint32_t sum = 0;
    for (uint32_t i = 0; i + 1U < len; i += 2U) sum += (uint32_t)be16(buf + i);
    if (len & 1U) sum += (uint32_t)buf[len - 1U] << 8;
    while (sum >> 16) sum = (sum & 0xffffU) + (sum >> 16);
    return (uint16_t)(~sum & 0xffffU);
}

static uint16_t udp_checksum(const uint8_t *src_ip, const uint8_t *dst_ip,
                             const uint8_t *udp_hdr, uint16_t udp_len) {
    uint32_t sum = be16(src_ip) + be16(src_ip + 2) + be16(dst_ip) + be16(dst_ip + 2) + 17U + udp_len;
    for (uint32_t i = 0; i + 1U < udp_len; i += 2U) {
        if (i == 6U) continue;
        sum += (uint32_t)be16(udp_hdr + i);
    }
    if (udp_len & 1U) sum += (uint32_t)udp_hdr[udp_len - 1U] << 8;
    while (sum >> 16) sum = (sum & 0xffffU) + (sum >> 16);
    uint16_t csum = (uint16_t)(~sum & 0xffffU);
    return (csum == 0U) ? 0xffffU : csum;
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
        *sid_out = (uint16_t)((((raw >> 16) & 0xffUL) << 8) | (((raw >> 8) & 0x1fUL) << 3) | (raw & 0x07UL));
        return 0;
    }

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
        if (strstr(line, "vendor=0x8086") && strstr(line, "device=0x10d3") &&
            strstr(line, "class=0x020000") && strstr(line, "owner=free") && strstr(line, "msix=1")) {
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

static int e1000e_hw_init(const struct VfioDeviceInfo *info, uint8_t mac_out[6]) {
    uint64_t bar0 = info->bar0_va;
    mmio_w32(bar0 + E1000_IMC, 0xffffffffU);
    mmio_w32(bar0 + E1000_CTRL, mmio_r32(bar0 + E1000_CTRL) | CTRL_RST);
    for (int i = 0; i < 1000000; i++) {
        if ((mmio_r32(bar0 + E1000_CTRL) & CTRL_RST) == 0) break;
        __builtin_ia32_pause();
    }
    for (int i = 0; i < 10000; i++) __builtin_ia32_pause();
    if ((mmio_r32(bar0 + E1000_CTRL) & CTRL_RST) != 0) return -1;

    mmio_w32(bar0 + E1000_IMC, 0xffffffffU);
    (void)mmio_r32(bar0 + E1000_ICR);
    mmio_w32(bar0 + E1000_CTRL, (mmio_r32(bar0 + E1000_CTRL) | CTRL_SLU) & ~CTRL_LRST);

    uint32_t ral = mmio_r32(bar0 + E1000_RAL0);
    uint32_t rah = mmio_r32(bar0 + E1000_RAH0);
    mac_out[0] = (uint8_t)(ral & 0xffU);       mac_out[1] = (uint8_t)((ral >> 8) & 0xffU);
    mac_out[2] = (uint8_t)((ral >> 16) & 0xffU); mac_out[3] = (uint8_t)((ral >> 24) & 0xffU);
    mac_out[4] = (uint8_t)(rah & 0xffU);       mac_out[5] = (uint8_t)((rah >> 8) & 0xffU);
    mmio_w32(bar0 + E1000_RAH0, rah | 0x80000000U);

    for (uint32_t i = 0; i < 128U; i++) mmio_w32(bar0 + E1000_MTA + i * 4U, 0U);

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
    mmio_w32(bar0 + E1000_RDT0, 4U);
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
    mmio_w32(bar0 + E1000_TCTL, TCTL_EN | TCTL_PSP | (0x10U << 4) | (0x40U << 12));
    mmio_w32(bar0 + E1000_TIPG, 0x0060200AU);

    mmio_w32(bar0 + E1000_ITR, 0U);
    mmio_w32(bar0 + E1000_EIAC, 0U);
    mmio_w32(bar0 + E1000_IAM, 0U);
    mmio_w32(bar0 + E1000_IVAR, 0x80000000U | 0x00000808U);
    mmio_w32(bar0 + E1000_IMS, (1U << 20) | (1U << 22) | (1U << 7) | (1U << 0) | (1U << 1) | (1U << 4) | (1U << 6));
    (void)mmio_r32(bar0 + E1000_ICR);
    return 0;
}

static void e1000e_tx_frame(const struct VfioDeviceInfo *info, uint32_t *tx_idx,
                            const uint8_t *frame, uint16_t len) {
    uint32_t idx = *tx_idx;
    uint32_t buf_slot = idx & 1U;
    uint64_t buf_va   = info->dma_va + 0x6000ULL + (uint64_t)buf_slot * 0x1000ULL;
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
        if ((__atomic_load_n(&tx[idx].status, __ATOMIC_ACQUIRE) & TXD_STAT_DD) != 0) return;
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
        if ((cqe.flags & LXL_CQE_F_IRQ) != 0 && cqe.coroPtr == IRQ_COOKIE &&
            (uint32_t)cqe.result == info->handle) {
            (*irq_seen_out)++;
            uint32_t icr = mmio_r32(info->bar0_va + E1000_ICR);
            if (icr != 0) mmio_w32(info->bar0_va + E1000_ICR, icr);
        }
    }
}

static void rx_refill_next(const struct VfioDeviceInfo *info,
                           volatile struct e1000_rx_desc *rx, uint32_t *rx_idx) {
    uint32_t idx = *rx_idx;
    uint32_t refill_idx = (idx + 4U) & 7U;
    rx[idx].status = 0;
    rx[refill_idx].buffer_addr = info->dma_iova + 0x2000ULL + (uint64_t)(refill_idx & 3U) * 0x1000ULL;
    rx[refill_idx].status = 0;
    __atomic_thread_fence(__ATOMIC_RELEASE);
    mmio_w32(info->bar0_va + E1000_RDT0, (idx + 5U) & 7U);
    *rx_idx = (idx + 1U) & 7U;
}

static void wait_for_rx_ready(const struct VfioDeviceInfo *info, struct RingCtrlPage *ctrl,
                              struct CqEntry *cq_ring, volatile struct e1000_rx_desc *rx,
                              uint32_t rx_idx, uint64_t *irq_seen_out) {
    for (;;) {
        drain_cq_irqs(info, ctrl, cq_ring, irq_seen_out);
        if ((__atomic_load_n(&rx[rx_idx].status, __ATOMIC_ACQUIRE) & RXD_STAT_DD) != 0) return;
        int woke = 0;
        for (int spin = 0; spin < 4000; spin++) {
            if (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) != ctrl->cqHead ||
                (__atomic_load_n(&rx[rx_idx].status, __ATOMIC_ACQUIRE) & RXD_STAT_DD) != 0) {
                woke = 1;
                break;
            }
            __builtin_ia32_pause();
        }
        if (!woke) syscall(SYS_LEXELL_PARK);
    }
}

static void send_udp_ipv4_frame(const struct VfioDeviceInfo *info, uint32_t *tx_idx,
                                const uint8_t dst_mac[6], const uint8_t src_mac[6],
                                const uint8_t src_ip[4], const uint8_t dst_ip[4],
                                uint16_t sport, uint16_t dport, uint16_t ip_id,
                                const uint8_t *payload, uint16_t plen) {
    uint8_t frame[1518];
    memcpy(frame + 0, dst_mac, 6);
    memcpy(frame + 6, src_mac, 6);
    put_be16(frame + 12, 0x0800U);

    uint16_t udp_len = (uint16_t)(8U + plen);
    uint16_t ip_len  = (uint16_t)(20U + udp_len);
    uint8_t *ip = frame + 14;
    ip[0] = 0x45U; ip[1] = 0x00U;
    put_be16(ip + 2, ip_len);
    put_be16(ip + 4, ip_id);
    put_be16(ip + 6, 0x4000U);
    ip[8] = 64U; ip[9] = 17U;
    ip[10] = 0U; ip[11] = 0U;
    memcpy(ip + 12, src_ip, 4);
    memcpy(ip + 16, dst_ip, 4);
    put_be16(ip + 10, ip_checksum(ip, 20U));

    uint8_t *udp = ip + 20;
    put_be16(udp + 0, sport);
    put_be16(udp + 2, dport);
    put_be16(udp + 4, udp_len);
    put_be16(udp + 6, 0U);
    memcpy(udp + 8, payload, plen);
    put_be16(udp + 6, udp_checksum(src_ip, dst_ip, udp, udp_len));

    e1000e_tx_frame(info, tx_idx, frame, (uint16_t)(14U + ip_len));
}

static void dhcp_send_msg(const struct VfioDeviceInfo *info, uint32_t *tx_idx,
                          const uint8_t mac[6], uint32_t xid, uint8_t msg_type,
                          const uint8_t req_ip[4], const uint8_t srv_id[4]) {
    uint8_t dhcp[300];
    memset(dhcp, 0, sizeof(dhcp));
    dhcp[0] = 1U; /* BOOTREQUEST */
    dhcp[1] = 1U; /* Ethernet */
    dhcp[2] = 6U; /* HLEN */
    put_be32(dhcp + 4, xid);
    put_be16(dhcp + 10, 0x8000U); /* Broadcast flag */
    memcpy(dhcp + 28, mac, 6);    /* chaddr */
    put_be32(dhcp + 236, DHCP_MAGIC_COOKIE);

    uint32_t o = 240U;
    dhcp[o++] = 53U; dhcp[o++] = 1U; dhcp[o++] = msg_type;
    if (msg_type == DHCP_MSG_REQUEST) {
        dhcp[o++] = 50U; dhcp[o++] = 4U; memcpy(dhcp + o, req_ip, 4); o += 4U;
        dhcp[o++] = 54U; dhcp[o++] = 4U; memcpy(dhcp + o, srv_id, 4); o += 4U;
    }
    dhcp[o++] = 55U; dhcp[o++] = 3U; dhcp[o++] = 1U; dhcp[o++] = 3U; dhcp[o++] = 6U;
    dhcp[o++] = 255U;

    const uint8_t bcast_mac[6] = { 0xff, 0xff, 0xff, 0xff, 0xff, 0xff };
    const uint8_t zero_ip[4]   = { 0, 0, 0, 0 };
    const uint8_t bcast_ip[4]  = { 255, 255, 255, 255 };
    send_udp_ipv4_frame(info, tx_idx, bcast_mac, mac, zero_ip, bcast_ip,
                        DHCP_CLIENT_PORT, DHCP_SERVER_PORT, (uint16_t)(xid & 0xffffU),
                        dhcp, sizeof(dhcp));
}

static int dhcp_parse_reply(const uint8_t *pkt, uint16_t pkt_len, const uint8_t mac[6],
                            uint32_t xid, uint8_t expected_type, struct dhcp_lease *lease) {
    if (pkt_len < 42U || be16(pkt + 12) != 0x0800U) return 0;
    uint32_t ihl = (uint32_t)(pkt[14] & 0x0fU) * 4U;
    if (ihl < 20U || pkt[23] != 17U || pkt_len < 14U + ihl + 8U + 240U) return 0;
    const uint8_t *udp = pkt + 14U + ihl;
    if (be16(udp + 0) != DHCP_SERVER_PORT || be16(udp + 2) != DHCP_CLIENT_PORT) return 0;

    const uint8_t *dhcp = udp + 8;
    uint16_t dhcp_len = (uint16_t)(pkt_len - (14U + ihl + 8U));
    if (dhcp[0] != 2U || be32(dhcp + 4) != xid || memcmp(dhcp + 28, mac, 6) != 0 ||
        be32(dhcp + 236) != DHCP_MAGIC_COOKIE) return 0;

    uint8_t msg_type = 0;
    struct dhcp_lease tmp;
    memset(&tmp, 0, sizeof(tmp));
    memcpy(tmp.ip, dhcp + 16, 4);      /* yiaddr */
    memcpy(tmp.server_id, pkt + 26, 4); /* fallback IP src */

    uint16_t off = 240U;
    while (off < dhcp_len) {
        uint8_t opt = dhcp[off++];
        if (opt == 0U) continue;
        if (opt == 255U) break;
        if (off >= dhcp_len) break;
        uint8_t olen = dhcp[off++];
        if (off + olen > dhcp_len) break;
        if (opt == 53U && olen >= 1U) msg_type = dhcp[off];
        else if (opt == 1U && olen >= 4U) memcpy(tmp.mask, dhcp + off, 4);
        else if (opt == 3U && olen >= 4U) memcpy(tmp.gw, dhcp + off, 4);
        else if (opt == 6U && olen >= 4U) memcpy(tmp.dns, dhcp + off, 4);
        else if (opt == 54U && olen >= 4U) memcpy(tmp.server_id, dhcp + off, 4);
        off = (uint16_t)(off + olen);
    }
    if (msg_type != expected_type || (tmp.ip[0] | tmp.ip[1] | tmp.ip[2] | tmp.ip[3]) == 0U) return 0;
    *lease = tmp;
    return 1;
}

static int dhcp_acquire(const struct VfioDeviceInfo *info, struct RingCtrlPage *ctrl,
                        struct CqEntry *cq_ring, const uint8_t mac[6], uint16_t gen,
                        uint32_t *rx_idx, uint32_t *tx_idx, uint64_t *irq_seen_out,
                        struct dhcp_lease *lease_out) {
    volatile struct e1000_rx_desc *rx = (volatile struct e1000_rx_desc *)(uintptr_t)(info->dma_va + 0x0000ULL);
    uint32_t xid = 0x4c584c00U ^ ((uint32_t)gen << 8) ^ (uint32_t)mac[5];

    /* 1. DHCPDISCOVER -> DHCPOFFER */
    struct dhcp_lease offer;
    int got_offer = 0;
    for (int attempt = 0; attempt < 4 && !got_offer; attempt++) {
        dhcp_send_msg(info, tx_idx, mac, xid, DHCP_MSG_DISCOVER, NULL, NULL);
        for (int pkts = 0; pkts < 32; pkts++) {
            wait_for_rx_ready(info, ctrl, cq_ring, rx, *rx_idx, irq_seen_out);
            uint32_t off = 0x2000U + (*rx_idx & 3U) * 0x1000U;
            const uint8_t *pkt = (const uint8_t *)(uintptr_t)(info->dma_va + off);
            uint16_t plen = rx[*rx_idx].length;
            int matched = dhcp_parse_reply(pkt, plen, mac, xid, DHCP_MSG_OFFER, &offer);
            rx_refill_next(info, rx, rx_idx);
            if (matched) { got_offer = 1; break; }
        }
    }
    if (!got_offer) return -1;

    /* 2. DHCPREQUEST -> DHCPACK */
    int got_ack = 0;
    for (int attempt = 0; attempt < 4 && !got_ack; attempt++) {
        dhcp_send_msg(info, tx_idx, mac, xid, DHCP_MSG_REQUEST, offer.ip, offer.server_id);
        for (int pkts = 0; pkts < 32; pkts++) {
            wait_for_rx_ready(info, ctrl, cq_ring, rx, *rx_idx, irq_seen_out);
            uint32_t off = 0x2000U + (*rx_idx & 3U) * 0x1000U;
            const uint8_t *pkt = (const uint8_t *)(uintptr_t)(info->dma_va + off);
            uint16_t plen = rx[*rx_idx].length;
            int matched = dhcp_parse_reply(pkt, plen, mac, xid, DHCP_MSG_ACK, lease_out);
            rx_refill_next(info, rx, rx_idx);
            if (matched) { got_ack = 1; break; }
        }
    }
    return got_ack ? 0 : -1;
}

static void handle_arp_packet(const struct VfioDeviceInfo *info, uint32_t *tx_idx,
                              const uint8_t my_mac[6], const uint8_t my_ip[4],
                              const uint8_t *pkt, uint16_t len) {
    if (len < 42U) return;
    if (be16(pkt + 14) != 1U || be16(pkt + 16) != 0x0800U ||
        pkt[18] != 6U || pkt[19] != 4U || be16(pkt + 20) != 1U) return;
    if (memcmp(pkt + 38, my_ip, 4) != 0) return;

    uint8_t reply[42];
    memcpy(reply + 0, pkt + 6, 6);
    memcpy(reply + 6, my_mac, 6);
    put_be16(reply + 12, 0x0806U);
    put_be16(reply + 14, 1U);
    put_be16(reply + 16, 0x0800U);
    reply[18] = 6U; reply[19] = 4U;
    put_be16(reply + 20, 2U);
    memcpy(reply + 22, my_mac, 6);
    memcpy(reply + 28, my_ip, 4);
    memcpy(reply + 32, pkt + 22, 6);
    memcpy(reply + 38, pkt + 28, 4);
    e1000e_tx_frame(info, tx_idx, reply, sizeof(reply));
}

static void run_udp_echo(const struct VfioDeviceInfo *info, struct RingCtrlPage *ctrl,
                         struct CqEntry *cq_ring, const uint8_t my_mac[6],
                         const uint8_t my_ip[4], uint16_t port, uint32_t max_echoes,
                         uint32_t *rx_idx, uint32_t *tx_idx, uint64_t *irq_seen_out) {
    volatile struct e1000_rx_desc *rx = (volatile struct e1000_rx_desc *)(uintptr_t)(info->dma_va + 0x0000ULL);
    uint32_t echoed = 0;

    while (echoed < max_echoes) {
        wait_for_rx_ready(info, ctrl, cq_ring, rx, *rx_idx, irq_seen_out);
        uint32_t off = 0x2000U + (*rx_idx & 3U) * 0x1000U;
        const uint8_t *pkt = (const uint8_t *)(uintptr_t)(info->dma_va + off);
        uint16_t plen = rx[*rx_idx].length;
        uint16_t ethertype = (plen >= 14U) ? be16(pkt + 12) : 0U;

        if (ethertype == 0x0806U) {
            handle_arp_packet(info, tx_idx, my_mac, my_ip, pkt, plen);
        } else if (ethertype == 0x0800U && plen >= 42U) {
            uint32_t ihl = (uint32_t)(pkt[14] & 0x0fU) * 4U;
            if (ihl >= 20U && pkt[23] == 17U && plen >= 14U + ihl + 8U) {
                const uint8_t *udp = pkt + 14U + ihl;
                uint16_t dport = be16(udp + 2);
                if (dport == port && memcmp(pkt + 30, my_ip, 4) == 0) {
                    uint16_t sport   = be16(udp + 0);
                    uint16_t udp_len = be16(udp + 4);
                    uint16_t pay_len = (udp_len >= 8U && (14U + ihl + udp_len) <= plen)
                                       ? (uint16_t)(udp_len - 8U) : 0U;
                    send_udp_ipv4_frame(info, tx_idx, pkt + 6, my_mac, my_ip, pkt + 26,
                                        port, sport, (uint16_t)(echoed + 1U), udp + 8, pay_len);
                    echoed++;
                }
            }
        }
        rx_refill_next(info, rx, rx_idx);
    }
}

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

static volatile sig_atomic_t g_bridge_stop = 0;
static void bridge_sig_handler(int sig) { (void)sig; g_bridge_stop = 1; }

static int run_bridge_loop(const struct VfioDeviceInfo *info, struct RingCtrlPage *ctrl,
                           struct CqEntry *cq, const uint8_t mac[6],
                           uint32_t *rx_idx, uint32_t *tx_idx, uint64_t *irq_seen_out,
                           int ready_fd) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = bridge_sig_handler;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    uint64_t ctrl_va = info->dma_va + 0x8000ULL;
    uint64_t tx_va   = info->dma_va + 0x9000ULL;
    uint64_t rx_va   = info->dma_va + 0xB000ULL;
    struct LexNetBridgeCtrl *bctrl = (struct LexNetBridgeCtrl *)(uintptr_t)ctrl_va;
    memset(bctrl, 0, 4096);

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
        printf("[e1000e_drv] FAIL: SYS_LEXELL_NETDEV_ATTACH errno=%d\n", errno);
        return 1;
    }
    printf("[e1000e_drv] BRIDGE_ATTACHED mac=%02x:%02x:%02x:%02x:%02x:%02x bdf=%02x:%02x.%x\n",
           mac[0], mac[1], mac[2], mac[3], mac[4], mac[5],
           (info->bdf >> 8) & 0xffU, (info->bdf >> 3) & 0x1fU, info->bdf & 0x07U);
    if (ready_fd >= 0) {
        (void)write(ready_fd, "READY\n", 6);
        close(ready_fd);
    }

    volatile struct e1000_rx_desc *rx = (volatile struct e1000_rx_desc *)(uintptr_t)(info->dma_va + 0x0000ULL);
    uint32_t idle_spins = 0;
    struct LexNetdevAttach kick_req;
    memset(&kick_req, 0, sizeof(kick_req));
    kick_req.flags = 2U;

    while (!g_bridge_stop) {
        int did_work = 0;
        drain_cq_irqs(info, ctrl, cq, irq_seen_out);

        int rx_pushed = 0;
        while ((__atomic_load_n(&rx[*rx_idx].status, __ATOMIC_ACQUIRE) & RXD_STAT_DD) != 0) {
            uint32_t rxH = __atomic_load_n(&bctrl->rxHead, __ATOMIC_ACQUIRE);
            uint32_t rxT = bctrl->rxTail;
            if ((rxT - rxH) >= 4U) break;

            uint32_t off = 0x2000U + (*rx_idx & 3U) * 0x1000U;
            const uint8_t *pkt = (const uint8_t *)(uintptr_t)(info->dma_va + off);
            uint16_t plen = rx[*rx_idx].length;
            if (plen >= 14U && plen <= 1514U) {
                uint32_t slot = rxT & 3U;
                uint64_t slot_va = rx_va + (uint64_t)slot * 2048ULL;
                memcpy((void *)(uintptr_t)(slot_va + 16ULL), pkt, plen);
                __atomic_store_n((uint32_t *)(uintptr_t)slot_va, (uint32_t)plen, __ATOMIC_RELEASE);
                __atomic_store_n(&bctrl->rxTail, rxT + 1U, __ATOMIC_RELEASE);
                rx_pushed++;
            }
            rx_refill_next(info, rx, rx_idx);
            did_work = 1;
        }
        if (rx_pushed > 0) {
            (void)syscall(SYS_LEXELL_NETDEV_ATTACH, (long)&kick_req);
        }

        for (;;) {
            uint32_t txH = bctrl->txHead;
            uint32_t txT = __atomic_load_n(&bctrl->txTail, __ATOMIC_ACQUIRE);
            if (txH == txT) break;
            uint32_t slot = txH & 3U;
            uint64_t slot_va = tx_va + (uint64_t)slot * 2048ULL;
            uint32_t plen = __atomic_load_n((uint32_t *)(uintptr_t)slot_va, __ATOMIC_ACQUIRE);
            if (plen >= 14U && plen <= 1514U) {
                e1000e_tx_frame(info, tx_idx, (const uint8_t *)(uintptr_t)(slot_va + 16ULL), (uint16_t)plen);
            }
            __atomic_store_n(&bctrl->txHead, txH + 1U, __ATOMIC_RELEASE);
            did_work = 1;
        }

        if (!did_work) {
            idle_spins++;
            if (idle_spins >= 32U) {
                struct timespec ts = { 0, 100000L };
                nanosleep(&ts, NULL);
                idle_spins = 0;
            } else {
                __builtin_ia32_pause();
            }
        } else {
            idle_spins = 0;
        }
    }

    att.flags = 1U;
    (void)syscall(SYS_LEXELL_NETDEV_ATTACH, (long)&att);
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    int bridge_mode = 0;
    int ready_fd = -1;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--bridge") == 0) bridge_mode = 1;
        else if (strcmp(argv[i], "--ready-fd") == 0 && (i + 1) < argc) ready_fd = atoi(argv[++i]);
    }
    const char *bdf_arg = (argc >= 2) ? argv[1] : "auto";
    uint32_t target_core = (argc >= 3) ? (uint32_t)atoi(argv[2]) : 0U;
    uint16_t port        = (!bridge_mode && argc >= 4) ? (uint16_t)atoi(argv[3]) : 7788U;
    uint32_t max_echoes  = (!bridge_mode && argc >= 5) ? (uint32_t)atoi(argv[4]) : 2U;
    int done_wr_fd       = (!bridge_mode && argc >= 6) ? atoi(argv[5]) : -1;

    uint32_t claim_bdf = 0;
    uint16_t e1k_sid   = 0;
    if (parse_bdf_arg(bdf_arg, &claim_bdf, &e1k_sid) != 0) {
        printf("[e1000e_drv] FAIL: no free e1000e (%s)\n", bdf_arg);
        return 1;
    }

    struct VfioDeviceInfo info;
    memset(&info, 0, sizeof(info));
    if (syscall(SYS_LEXELL_VFIO_CLAIM, (long)claim_bdf, (long)&info, 0L) < 0 ||
        info.bdf != e1k_sid || info.vendor_id != 0x8086U || info.device_id != 0x10d3U) {
        printf("[e1000e_drv] FAIL: SYS_LEXELL_VFIO_CLAIM errno=%d\n", errno);
        return 1;
    }

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) return 1;
    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)ring_va;
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000UL);

    uint64_t msix_arg = ((uint64_t)(target_core & 0xffU) << 16) | 0ULL;
    if (syscall(SYS_LEXELL_VFIO_BIND_IRQ, (long)info.handle, (long)msix_arg, (long)IRQ_COOKIE) != 0) {
        printf("[e1000e_drv] FAIL: SYS_LEXELL_VFIO_BIND_IRQ(target_core=%u) errno=%d\n", target_core, errno);
        return 1;
    }

    uint8_t mac[6];
    if (e1000e_hw_init(&info, mac) != 0) {
        printf("[e1000e_drv] FAIL: e1000e_hw_init failed\n");
        return 1;
    }

    uint32_t rx_idx = 0, tx_idx = 0;
    uint64_t irq_seen = 0;
    if (bridge_mode) {
        int brc = run_bridge_loop(&info, ctrl, cq, mac, &rx_idx, &tx_idx, &irq_seen, ready_fd);
        struct VfioFaultInfo fi;
        memset(&fi, 0, sizeof(fi));
        (void)syscall(SYS_LEXELL_VFIO_RELEASE, (long)info.handle, (long)&fi);
        printf("[e1000e_drv] BRIDGE_EXIT irq_seen=%llu faults=%llu\n",
               (unsigned long long)irq_seen, (unsigned long long)fi.fault_count);
        return brc;
    }

    struct dhcp_lease lease;
    if (dhcp_acquire(&info, ctrl, cq, mac, info.generation, &rx_idx, &tx_idx, &irq_seen, &lease) != 0) {
        printf("[e1000e_drv] FAIL: RFC 2131 DHCP failed\n");
        return 1;
    }

    printf("[e1000e_drv] DHCP_LEASE ip=%u.%u.%u.%u gw=%u.%u.%u.%u dns=%u.%u.%u.%u gen=%u target_core=%u\n",
           lease.ip[0], lease.ip[1], lease.ip[2], lease.ip[3],
           lease.gw[0], lease.gw[1], lease.gw[2], lease.gw[3],
           lease.dns[0], lease.dns[1], lease.dns[2], lease.dns[3],
           info.generation, target_core);

    printf("[e1000e_drv] READY ip=%u.%u.%u.%u port=%u gen=%u\n",
           lease.ip[0], lease.ip[1], lease.ip[2], lease.ip[3], port, info.generation);

    run_udp_echo(&info, ctrl, cq, mac, lease.ip, port, max_echoes, &rx_idx, &tx_idx, &irq_seen);

    struct VfioFaultInfo fi;
    memset(&fi, 0, sizeof(fi));
    if (syscall(SYS_LEXELL_VFIO_POLL_FAULTS, (long)&fi) != 0 ||
        fi.fault_count != 0 || fi.irq_count == 0 || irq_seen == 0) {
        printf("[e1000e_drv] FAIL: faults=%llu irq_count=%llu irq_seen=%llu\n",
               (unsigned long long)fi.fault_count, (unsigned long long)fi.irq_count,
               (unsigned long long)irq_seen);
        return 1;
    }

    if (done_wr_fd >= 0) {
        (void)write(done_wr_fd, "BATCH1_DONE\n", 12);
        close(done_wr_fd);
        for (;;) sleep(10);
    }

    if (syscall(SYS_LEXELL_VFIO_RELEASE, (long)info.handle, (long)&fi) != 0 || fi.fault_count != 0) {
        printf("[e1000e_drv] FAIL: SYS_LEXELL_VFIO_RELEASE failed\n");
        return 1;
    }
    printf("[e1000e_drv] EXIT gen=%u echoes=%u irq_count=%llu irq_seen=%llu faults=%llu\n",
           info.generation, max_echoes, (unsigned long long)fi.irq_count,
           (unsigned long long)irq_seen, (unsigned long long)fi.fault_count);
    return 0;
}
