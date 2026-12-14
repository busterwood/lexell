/* userspace/shadow_primary.c
 * Freestanding Ring-3 Core 1 Primary worker for Phase B Milestone B4 (Gate 19A):
 * Opts into ENCLAVE_F_SHADOW_PAIR, runs 4 zero-syscall VirtIO-Blk 4 KiB reads
 * (producing 4 teed OP_SHADOW_CQE checkpoints on Core 0), then crashes via #PF.
 * Compile with:
 *   cc -nostdlib -static -O2 -fno-stack-protector -fno-pie -no-pie userspace/shadow_primary.c -o build/shadow_primary.elf
 */
#include <stdint.h>

#define SYS_WRITE              1
#define SYS_EXIT_GROUP         231
#define SYS_LEXELL_SETUP_RINGS 450
#define SYS_LEXELL_SET_ENCLAVE 452

#define LXL_OP_BLK_READ_4K     1
#define QOS_LATENCY_SLA        1ULL
#define ENCLAVE_F_SHADOW_PAIR  1ULL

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
    if (raw_syscall3(SYS_LEXELL_SET_ENCLAVE, QOS_LATENCY_SLA, 5ULL, ENCLAVE_F_SHADOW_PAIR) != 0) {
        raw_syscall1(SYS_EXIT_GROUP, 1);
    }

    int64_t base = raw_syscall1(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        raw_syscall1(SYS_EXIT_GROUP, 2);
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(base + 0x2000);

    /* Run 4 VirtIO-Blk 4 KiB reads (blocks 0..3) with 0 I/O syscalls */
    for (uint32_t b = 0; b < 4U; b++) {
        struct SqEntry rd = {
            .opcode        = LXL_OP_BLK_READ_4K,
            .handleIdx     = 0,
            .arenaOffset   = b * 4096U,
            .byteLen       = 4096U,
            .sectorOrArg   = (uint64_t)b * 8ULL,
            .coroPtr       = 0x5001ULL + b,
            .qosClass      = 1,
            .enclaveFlags  = 1,
            .deadlineTicks = 5,
            .flags         = 0
        };
        sq_push(ctrl, sq, rd);
        struct CqEntry cqe = cq_wait_one(ctrl, cq);
        if (cqe.coroPtr != (0x5001ULL + b) || cqe.result != 4096) {
            raw_syscall1(SYS_EXIT_GROUP, 3);
        }
    }

    static const char pre_msg[] =
        "[shadow_primary @ core 1] 4 checkpoints teed (io_syscalls=0), triggering fault!\n";
    raw_syscall3(SYS_WRITE, 1, (uint64_t)(uintptr_t)pre_msg, sizeof(pre_msg) - 1);

    /* Let Core 0 finish flushing pre_msg to UART/FB so failover timing measures pure #PF->promote latency */
    struct { int64_t tv_sec; int64_t tv_nsec; } flush_ts = { 0, 3000000 };
    __asm__ volatile("syscall"
                     :
                     : "a"(35ULL), "D"((uint64_t)(uintptr_t)&flush_ts), "S"(0ULL)
                     : "rcx", "r11", "memory");

    /* Intentional Ring-3 NULL dereference (#PF) to trigger Tandem failover */
    *(volatile int *)0 = 1;

    raw_syscall1(SYS_EXIT_GROUP, 99);
    __builtin_unreachable();
}
