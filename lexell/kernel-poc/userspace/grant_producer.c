/* userspace/grant_producer.c
 * Freestanding Ring-3 Core 1 producer for Phase B Milestone B3 (Gate 18):
 * Zero-copy arena page transfer IPC (LXL_OP_GRANT_PAGES SHARE_RO + MOVE).
 * Compile with:
 *   cc -nostdlib -static -O2 -fno-stack-protector -fno-pie -no-pie userspace/grant_producer.c -o build/grant_producer.elf
 */
#include <stdint.h>

#define SYS_WRITE              1
#define SYS_EXIT_GROUP         231
#define SYS_LEXELL_SETUP_RINGS 450

#define LXL_OP_BLK_READ_4K     1
#define LXL_OP_GRANT_PAGES     6

#define GRANT_MODE_SHARE_RO    0U
#define GRANT_MODE_MOVE        1U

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

    /* 1. Read 16 blocks (64 KiB, blocks 0..15) into arena offset 0x00000 with 0 I/O syscalls */
    for (uint32_t b = 0; b < 16U; b++) {
        struct SqEntry rd = {
            .opcode      = LXL_OP_BLK_READ_4K,
            .handleIdx   = 0,
            .arenaOffset = b * 4096U,
            .byteLen     = 4096U,
            .sectorOrArg = (uint64_t)b * 8ULL,
            .coroPtr     = 0x1000ULL + b,
            .qosClass    = 1,
            .flags       = 0
        };
        sq_push(ctrl, sq, rd);
    }
    for (uint32_t b = 0; b < 16U; b++) {
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.result != 4096) {
            raw_syscall1(SYS_EXIT_GROUP, 2);
        }
    }

    /* 2. Submit LXL_OP_GRANT_PAGES (SHARE_RO, 65536 bytes at offset 0x00000, seq=1) */
    struct SqEntry g1 = {
        .opcode      = LXL_OP_GRANT_PAGES,
        .handleIdx   = 0,
        .arenaOffset = 0x00000U,
        .byteLen     = 65536U,
        .sectorOrArg = ((uint64_t)GRANT_MODE_SHARE_RO << 32) | 1ULL,
        .coroPtr     = 0x2001ULL,
        .qosClass    = 1,
        .flags       = 0
    };
    sq_push(ctrl, sq, g1);
    struct CqEntry cqe1 = cq_wait_one(ctrl, cq);
    if (cqe1.coroPtr != 0x2001ULL || cqe1.result != 65536) {
        raw_syscall1(SYS_EXIT_GROUP, 3);
    }

    /* 3. Read 8 blocks (32 KiB, blocks 16..23) into arena offset 0x10000 with 0 I/O syscalls */
    for (uint32_t i = 0; i < 8U; i++) {
        uint32_t blk = 16U + i;
        struct SqEntry rd = {
            .opcode      = LXL_OP_BLK_READ_4K,
            .handleIdx   = 0,
            .arenaOffset = 0x10000U + i * 4096U,
            .byteLen     = 4096U,
            .sectorOrArg = (uint64_t)blk * 8ULL,
            .coroPtr     = 0x3000ULL + i,
            .qosClass    = 1,
            .flags       = 0
        };
        sq_push(ctrl, sq, rd);
    }
    for (uint32_t i = 0; i < 8U; i++) {
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.result != 4096) {
            raw_syscall1(SYS_EXIT_GROUP, 4);
        }
    }

    /* 4. Submit LXL_OP_GRANT_PAGES (MOVE, 32768 bytes at offset 0x10000, seq=2) */
    struct SqEntry g2 = {
        .opcode      = LXL_OP_GRANT_PAGES,
        .handleIdx   = 0,
        .arenaOffset = 0x10000U,
        .byteLen     = 32768U,
        .sectorOrArg = ((uint64_t)GRANT_MODE_MOVE << 32) | 2ULL,
        .coroPtr     = 0x4002ULL,
        .qosClass    = 1,
        .flags       = 0
    };
    sq_push(ctrl, sq, g2);
    struct CqEntry cqe2 = cq_wait_one(ctrl, cq);
    if (cqe2.coroPtr != 0x4002ULL || cqe2.result != 32768) {
        raw_syscall1(SYS_EXIT_GROUP, 5);
    }

    static const char ok_msg[] =
        "[grant_producer @ core 1] PASS: share_ro=65536 move=32768 io_syscalls=0 setup_syscalls=1\n";
    raw_syscall3(SYS_WRITE, 1, (uint64_t)(uintptr_t)ok_msg, sizeof(ok_msg) - 1);

    raw_syscall1(SYS_EXIT_GROUP, 0);
    __builtin_unreachable();
}
