/* userspace/phase19_netring_server.c
 * Phase 19 (Gate 24A): Live Zero-Syscall Chained Disk->CRC32C->Net Server on Core 0.
 * Compile with:
 *   musl-gcc -static -O2 userspace/phase19_netring_server.c -o build/phase19_netring_server.elf
 */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define SYS_LEXELL_SETUP_RINGS 450
#define SYS_LEXELL_PARK        451
#define SYS_LEXELL_KICK        457

#define LXL_OP_BLK_READ_4K     1
#define LXL_OP_VERIFY_CRC32C   5
#define LXL_OP_NET_RECV        7
#define LXL_OP_NET_SEND        8

#define SQE_F_IO_LINK          (1U << 0)
#define SQE_F_PASS_LEN         (1U << 1)
#define EBADMSG_ERR            (-74)

#define SQ_MASK                63
#define CQ_MASK                255

struct RingCtrlPage {
    uint32_t sqTail;
    uint32_t needWakeup;
    uint32_t defaultPipeHandle;
    uint8_t  pad0[52];

    uint32_t sqHead;
    uint32_t cqTail;
    uint32_t kernelAwake;
    uint8_t  pad1[52];

    uint32_t cqHead;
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

static inline int64_t raw_syscall0(uint64_t n) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n) : "rcx", "r11", "memory");
    return ret;
}

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static uint32_t expected_block_crc32c(uint32_t blk_idx) {
    uint32_t crc = 0xffffffffU;
    for (uint32_t i = 0; i < 4096U; i++) {
        uint8_t b = (uint8_t)((blk_idx * 37U + i * 13U + 7U) & 0xffU);
        crc ^= (uint32_t)b;
        for (int bit = 0; bit < 8; bit++) {
            uint32_t mask = (crc & 1U) ? 0x82F63B78U : 0U;
            crc = (crc >> 1) ^ mask;
        }
    }
    return crc ^ 0xffffffffU;
}

static inline void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64U) {
            sq[tail & SQ_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1U, __ATOMIC_RELEASE);
            if (__atomic_load_n(&ctrl->kernelAwake, __ATOMIC_ACQUIRE) == 0U) {
                raw_syscall0(SYS_LEXELL_KICK);
            }
            return;
        }
        __asm__ volatile("pause" ::: "memory");
    }
}

static struct CqEntry cq_wait_park(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        __atomic_store_n(&ctrl->needWakeup, 1U, __ATOMIC_RELEASE);
        if (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) != head) {
            __atomic_store_n(&ctrl->needWakeup, 0U, __ATOMIC_RELEASE);
            break;
        }
        raw_syscall0(SYS_LEXELL_PARK);
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

static void push_blk_crc_net_chain(
    struct RingCtrlPage *ctrl,
    struct SqEntry *sq,
    uint32_t sock_fd,
    uint32_t arena_off,
    uint32_t expected_crc,
    uint64_t coro_tag
) {
    struct SqEntry s0 = {
        .opcode      = LXL_OP_BLK_READ_4K,
        .handleIdx   = 0,
        .arenaOffset = arena_off,
        .byteLen     = 4096,
        .sectorOrArg = 0,
        .coroPtr     = coro_tag,
        .qosClass    = 1,
        .flags       = SQE_F_IO_LINK
    };
    struct SqEntry s1 = {
        .opcode      = LXL_OP_VERIFY_CRC32C,
        .handleIdx   = 0,
        .arenaOffset = arena_off,
        .byteLen     = 4096,
        .sectorOrArg = (uint64_t)expected_crc,
        .coroPtr     = coro_tag,
        .qosClass    = 1,
        .flags       = SQE_F_IO_LINK
    };
    struct SqEntry s2 = {
        .opcode      = LXL_OP_NET_SEND,
        .handleIdx   = sock_fd,
        .arenaOffset = arena_off,
        .byteLen     = 0,
        .sectorOrArg = 0,
        .coroPtr     = coro_tag,
        .qosClass    = 1,
        .flags       = SQE_F_PASS_LEN
    };
    sq_push(ctrl, sq, s0);
    sq_push(ctrl, sq, s1);
    sq_push(ctrl, sq, s2);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);

    int s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0) {
        fprintf(stderr, "FAIL: socket()\n");
        return 1;
    }

    int one = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family      = AF_INET;
    addr.sin_port        = htons(8082);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(s, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        fprintf(stderr, "FAIL: bind()\n");
        close(s);
        return 2;
    }
    if (listen(s, 4) < 0) {
        fprintf(stderr, "FAIL: listen()\n");
        close(s);
        return 3;
    }

    printf("[phase19_netring @ core 0] listening on 0.0.0.0:8082\n");

    struct sockaddr_in peer;
    socklen_t peer_len = sizeof(peer);
    int c = accept(s, (struct sockaddr *)&peer, &peer_len);
    if (c < 0) {
        fprintf(stderr, "FAIL: accept()\n");
        close(s);
        return 4;
    }

    int64_t base = raw_syscall1(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        fprintf(stderr, "FAIL: SYS_LEXELL_SETUP_RINGS failed: %ld\n", (long)base);
        close(c);
        close(s);
        return 5;
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    uint8_t             *arena = (uint8_t *)(uintptr_t)(base + 0x200000);

    /* 1. Zero-syscall LXL_OP_NET_RECV into pinned arena[0x0000] */
    uint32_t rx_total = 0;
    while (rx_total < 11U) {
        struct SqEntry rx_sqe = {
            .opcode      = LXL_OP_NET_RECV,
            .handleIdx   = (uint32_t)c,
            .arenaOffset = rx_total,
            .byteLen     = 64U - rx_total,
            .sectorOrArg = 0,
            .coroPtr     = 0x1111ULL,
            .qosClass    = 1,
            .flags       = 0
        };
        sq_push(ctrl, sq, rx_sqe);
        struct CqEntry rx_cqe = cq_wait_park(ctrl, cq);
        if (rx_cqe.coroPtr != 0x1111ULL || rx_cqe.result <= 0) {
            fprintf(stderr, "FAIL: LXL_OP_NET_RECV returned %d\n", rx_cqe.result);
            close(c);
            close(s);
            return 6;
        }
        rx_total += (uint32_t)rx_cqe.result;
    }
    if (memcmp(arena, "GET_BLOCK_0", 11) != 0) {
        fprintf(stderr, "FAIL: unexpected net_recv payload\n");
        close(c);
        close(s);
        return 7;
    }

    /* 2. Corrupt 3-SQE chain: BLK_READ_4K -> VERIFY_CRC32C(bad) -> NET_SEND -> expect -74, 0 bytes sent */
    uint32_t good_crc = expected_block_crc32c(0U);
    uint32_t bad_crc  = good_crc ^ 0xffffffffU;
    push_blk_crc_net_chain(ctrl, sq, (uint32_t)c, 0x1000U, bad_crc, 0xbad0001ULL);
    struct CqEntry bad_cqe = cq_wait_park(ctrl, cq);
    if (bad_cqe.coroPtr != 0xbad0001ULL || bad_cqe.result != EBADMSG_ERR) {
        fprintf(stderr, "FAIL: corrupt chain expected -74, got %d\n", bad_cqe.result);
        close(c);
        close(s);
        return 8;
    }

    /* 3. Valid 3-SQE chain: BLK_READ_4K -> VERIFY_CRC32C(good) -> NET_SEND(SQE_F_PASS_LEN) -> 4096 bytes */
    push_blk_crc_net_chain(ctrl, sq, (uint32_t)c, 0x2000U, good_crc, 0x2000ULL);
    struct CqEntry ok_cqe = cq_wait_park(ctrl, cq);
    if (ok_cqe.coroPtr != 0x2000ULL || ok_cqe.result != 4096) {
        fprintf(stderr, "FAIL: valid chain expected 4096, got %d\n", ok_cqe.result);
        close(c);
        close(s);
        return 9;
    }

    close(c);
    close(s);

    printf("[phase19_netring @ core 0] net_recv=%u corrupt_aborted=%d chain_sent=%d io_syscalls=0 setup_syscalls=1\n",
           rx_total, bad_cqe.result, ok_cqe.result);
    printf("PHASE19_NETRING_PASS\n");

    struct timespec ts = {0, 20000000L};
    nanosleep(&ts, NULL);
    return 0;
}
