/* userspace/driver_m3_app.c
 * Gate 28 (Driver M3): Ring-3 Application Worker on Core 1.
 * Receives zero-copy RX packet pages (GRANT_MODE_SHARE_RO) directly from the
 * Ring-3 e1000e NIC driver's VFIO DMA arena, formats "ECHO_R3_E1000E:<payload>",
 * and grants the reply page back (GRANT_MODE_MOVE) with 0 packet read/write syscalls.
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS   450L
#define SYS_LEXELL_RECV_GRANT    453L
#define SYS_LEXELL_RELEASE_GRANT 454L

#define LXL_OP_GRANT_PAGES       6U
#define GRANT_MODE_SHARE_RO      0U
#define GRANT_MODE_MOVE          1U
#define EXPECTED_GRANT_VADDR     0x0000610000000000ULL
#define USER_ARENA_VADDR         0x0000600000200000ULL
#define SQ_MASK                  63U
#define CQ_MASK                  255U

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

static inline uint16_t be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64U) {
            sq[tail & SQ_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1U, __ATOMIC_RELEASE);
            return;
        }
        __builtin_ia32_pause();
    }
}

static struct CqEntry cq_wait_one(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        __builtin_ia32_pause();
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    long ring_va = syscall(SYS_LEXELL_SETUP_RINGS);
    if (ring_va < 0) {
        printf("[driver_m3_app] FAIL: SYS_LEXELL_SETUP_RINGS\n");
        return 1;
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(ring_va + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(ring_va + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(ring_va + 0x2000);

    uint32_t processed = 0;
    for (;;) {
        struct GrantInfo g;
        memset(&g, 0, sizeof(g));
        if (syscall(SYS_LEXELL_RECV_GRANT, (long)&g, 0L) != 0) {
            printf("[driver_m3_app] FAIL: SYS_LEXELL_RECV_GRANT\n");
            return 2;
        }
        if (g.userVaddr != EXPECTED_GRANT_VADDR || g.byteLen != 4096U) {
            printf("[driver_m3_app] FAIL: bad GrantInfo va=0x%llx len=%u\n",
                   (unsigned long long)g.userVaddr, g.byteLen);
            return 3;
        }
        if (g.grantSeq == 0xFFFFU) {
            syscall(SYS_LEXELL_RELEASE_GRANT);
            break;
        }

        const uint8_t *pkt = (const uint8_t *)(uintptr_t)g.userVaddr;
        uint16_t ethertype = be16(pkt + 12);
        if (ethertype != 0x0800U) {
            syscall(SYS_LEXELL_RELEASE_GRANT);
            printf("[driver_m3_app] FAIL: unexpected ethertype=0x%04x\n", ethertype);
            return 4;
        }
        uint32_t ihl = (uint32_t)(pkt[14] & 0x0fU) * 4U;
        uint32_t udp_off = 14U + ihl;
        uint16_t udp_len = be16(pkt + udp_off + 4);
        if (udp_len < 8U || udp_off + udp_len > 1518U) {
            syscall(SYS_LEXELL_RELEASE_GRANT);
            printf("[driver_m3_app] FAIL: bad udp_len=%u\n", udp_len);
            return 5;
        }
        uint32_t payload_len = (uint32_t)udp_len - 8U;
        const uint8_t *payload = pkt + udp_off + 8U;

        uint32_t arena_off = (g.grantSeq & 31U) * 4096U;
        uint8_t *out_page = (uint8_t *)(uintptr_t)(USER_ARENA_VADDR + arena_off);
        static const char prefix[] = "ECHO_R3_E1000E:";
        uint32_t prefix_len = (uint32_t)(sizeof(prefix) - 1);
        uint32_t reply_len = prefix_len + payload_len;
        if (reply_len > 1400U) {
            reply_len = 1400U;
            payload_len = reply_len - prefix_len;
        }
        memcpy(out_page, &reply_len, 4);
        memcpy(out_page + 4, prefix, prefix_len);
        memcpy(out_page + 4 + prefix_len, payload, payload_len);
        out_page[4 + reply_len] = '\0';

        if (syscall(SYS_LEXELL_RELEASE_GRANT) != 0) {
            printf("[driver_m3_app] FAIL: SYS_LEXELL_RELEASE_GRANT\n");
            return 6;
        }

        uint64_t cookie = 0xB000ULL + g.grantSeq;
        struct SqEntry ge = {
            .opcode      = LXL_OP_GRANT_PAGES,
            .handleIdx   = 0,
            .arenaOffset = arena_off,
            .byteLen     = 4096U,
            .sectorOrArg = ((uint64_t)GRANT_MODE_MOVE << 32) | (uint64_t)g.grantSeq,
            .coroPtr     = cookie,
            .qosClass    = 1,
            .flags       = 0
        };
        sq_push(ctrl, sq, ge);
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.coroPtr != cookie || cqe.result != 4096) {
            printf("[driver_m3_app] FAIL: reply grant CQE result=%d\n", cqe.result);
            return 7;
        }
        processed++;
    }

    printf("[driver_m3_app @ core 1] PASS: processed=%u zero-copy VFIO->App->Driver grants\n", processed);
    return 0;
}
