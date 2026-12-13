/* userspace/channel_worker.c
 * Freestanding Ring-3 chained SQ channel program worker for Core 1 (Gate 17B).
 * Compile with:
 *   cc -nostdlib -static -O2 -fno-stack-protector -fno-pie -no-pie userspace/channel_worker.c -o build/channel_worker.elf
 */
#include <stdint.h>

#define SYS_WRITE              1
#define SYS_EXIT_GROUP         231
#define SYS_LEXELL_SETUP_RINGS 450

#define LXL_OP_BLK_READ_4K     1
#define LXL_OP_PIPE_WRITE      3
#define LXL_OP_PIPE_CLOSE      4
#define LXL_OP_VERIFY_CRC32C   5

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
    uint8_t  pad1[56];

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

static inline int64_t raw_syscall1(uint64_t n, uint64_t a1) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1) : "rcx", "r11", "memory");
    return ret;
}

static inline int64_t raw_syscall3(uint64_t n, uint64_t a1, uint64_t a2, uint64_t a3) {
    int64_t ret;
    __asm__ volatile("syscall" : "=a"(ret) : "a"(n), "D"(a1), "S"(a2), "d"(a3) : "rcx", "r11", "memory");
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
            return;
        }
        __asm__ volatile("pause" ::: "memory");
    }
}

static struct CqEntry cq_wait_one(struct RingCtrlPage *ctrl, struct CqEntry *cq) {
    uint32_t head = ctrl->cqHead;
    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == head) {
        __asm__ volatile("pause" ::: "memory");
    }
    struct CqEntry cqe = cq[head & CQ_MASK];
    __atomic_store_n(&ctrl->cqHead, head + 1U, __ATOMIC_RELEASE);
    return cqe;
}

static void push_chain3(
    struct RingCtrlPage *ctrl,
    struct SqEntry *sq,
    uint32_t pipeHandle,
    uint32_t blkIdx,
    uint32_t expectedCrc,
    uint64_t coroTag,
    uint32_t pipeWriteFlags
) {
    uint32_t off = blkIdx * 4096U;
    struct SqEntry s0 = {
        .opcode      = LXL_OP_BLK_READ_4K,
        .handleIdx   = 0,
        .arenaOffset = off,
        .byteLen     = 4096,
        .sectorOrArg = (uint64_t)blkIdx * 8ULL,
        .coroPtr     = coroTag,
        .qosClass    = 1,
        .flags       = SQE_F_IO_LINK
    };
    struct SqEntry s1 = {
        .opcode      = LXL_OP_VERIFY_CRC32C,
        .handleIdx   = 0,
        .arenaOffset = off,
        .byteLen     = 4096,
        .sectorOrArg = (uint64_t)expectedCrc,
        .coroPtr     = coroTag,
        .qosClass    = 1,
        .flags       = SQE_F_IO_LINK
    };
    struct SqEntry s2 = {
        .opcode      = LXL_OP_PIPE_WRITE,
        .handleIdx   = pipeHandle,
        .arenaOffset = off,
        .byteLen     = (pipeWriteFlags & SQE_F_PASS_LEN) ? 0U : 4096U,
        .sectorOrArg = 0,
        .coroPtr     = coroTag,
        .qosClass    = 1,
        .flags       = pipeWriteFlags
    };
    sq_push(ctrl, sq, s0);
    sq_push(ctrl, sq, s1);
    sq_push(ctrl, sq, s2);
}

__attribute__((noreturn)) void worker_main(void);

__attribute__((naked)) void _start(void) {
    __asm__ volatile(
        "andq $-16, %rsp\n\t"
        "call worker_main\n\t"
        "ud2"
    );
}

__attribute__((noreturn)) void worker_main(void) {
    int64_t base = raw_syscall1(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        raw_syscall1(SYS_EXIT_GROUP, 1);
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    uint32_t pipeHandle       = ctrl->defaultPipeHandle;

    /* 1. Submit 8 valid 3-SQE chains (24 SQEs -> expect exactly 8 CQEs!) */
    for (uint32_t b = 0; b < 8U; b++) {
        push_chain3(ctrl, sq, pipeHandle, b, expected_block_crc32c(b), 0x1000ULL + b, 0U);
    }
    for (uint32_t b = 0; b < 8U; b++) {
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.coroPtr != (0x1000ULL + b) || cqe.result != 4096) {
            raw_syscall1(SYS_EXIT_GROUP, 2);
        }
    }

    /* 2. Submit 1 corrupt 3-SQE chain (blk 8 with inverted CRC -> expect 1 CQE == -74, 0 pipe writes) */
    uint32_t badCrc = expected_block_crc32c(8U) ^ 0xffffffffU;
    push_chain3(ctrl, sq, pipeHandle, 8U, badCrc, 0xbad0008ULL, 0U);
    struct CqEntry badCqe = cq_wait_one(ctrl, cq);
    if (badCqe.coroPtr != 0xbad0008ULL || badCqe.result != EBADMSG_ERR) {
        raw_syscall1(SYS_EXIT_GROUP, 3);
    }

    /* 3. Submit 2 more valid 3-SQE chains (blocks 9 & 10, exercising SQE_F_PASS_LEN on PIPE_WRITE) */
    for (uint32_t b = 9U; b < 11U; b++) {
        push_chain3(ctrl, sq, pipeHandle, b, expected_block_crc32c(b), 0x2000ULL + b, SQE_F_PASS_LEN);
    }
    for (uint32_t b = 9U; b < 11U; b++) {
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.coroPtr != (0x2000ULL + b) || cqe.result != 4096) {
            raw_syscall1(SYS_EXIT_GROUP, 4);
        }
    }

    /* Log before PIPE_CLOSE so FIFO SPSC ring guarantees log arrives before Core 0 exits */
    static const char ok_msg[] =
        "[channel_worker @ core 1] chains_ok=10 corrupt_aborted=-74 io_syscalls=0 setup_syscalls=1\n";
    raw_syscall3(SYS_WRITE, 1, (uint64_t)(uintptr_t)ok_msg, sizeof(ok_msg) - 1);

    /* 4. Close pipe */
    struct SqEntry closeSqe = {
        .opcode    = LXL_OP_PIPE_CLOSE,
        .handleIdx = pipeHandle,
        .coroPtr   = 0x9999ULL
    };
    sq_push(ctrl, sq, closeSqe);
    struct CqEntry closeCqe = cq_wait_one(ctrl, cq);
    if (closeCqe.result != 0) {
        raw_syscall1(SYS_EXIT_GROUP, 5);
    }

    raw_syscall1(SYS_EXIT_GROUP, 0);
    __builtin_unreachable();
}
