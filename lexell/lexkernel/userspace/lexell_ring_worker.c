/* userspace/lexell_ring_worker.c
 * Freestanding Ring-3 native ring benchmark worker for Core 1 (can also be compiled directly from Lexell!).
 * Compile with:
 *   cc -nostdlib -static -O2 -fno-pie -no-pie userspace/lexell_ring_worker.c -o build/lexell_ring_worker.elf
 *
 * Demonstrates:
 *  - ONE setup syscall (`SYS_LEXELL_SETUP_RINGS = 1450`)
 *  - 32 concurrent lightweight state-machine coroutines reading 4 KiB blocks from VirtIO-Blk vq[1]
 *    and streaming those exact DMA arena offsets directly into Core 0's POSIX pipe (`LXL_OP_PIPE_WRITE`)
 *    with ZERO `syscall` traps during the entire I/O pipeline!
 */
#include <stdint.h>

#define SYS_WRITE              1
#define SYS_EXIT_GROUP         231
#define SYS_LEXELL_SETUP_RINGS 1450
#define SYS_LEXELL_PARK        1451

#define LXL_OP_BLK_READ_4K     1
#define LXL_OP_PIPE_WRITE      3
#define LXL_OP_PIPE_CLOSE      4

#define SQ_MASK                63
#define CQ_MASK                255

#define NUM_COROS              32
#ifndef TOTAL_BLOCKS_TO_STREAM
#define TOTAL_BLOCKS_TO_STREAM 16384 /* Full 64 MiB = 16,384 x 4 KiB blocks = 1,048,576 lines */
#endif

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

enum CoroPhase {
    PHASE_READING_DISK = 1,
    PHASE_WRITING_PIPE = 2,
    PHASE_DONE         = 3
};

struct WorkerCoro {
    uint32_t id;
    uint32_t phase;
    uint32_t arenaOffset;
    uint64_t currentBlock;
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

static uint32_t append_str(char *dst, uint32_t pos, const char *s) {
    while (*s) {
        dst[pos++] = *s++;
    }
    return pos;
}

static uint32_t append_u64(char *dst, uint32_t pos, uint64_t v) {
    if (v >= 10) {
        pos = append_u64(dst, pos, v / 10);
    }
    dst[pos++] = (char)('0' + (v % 10));
    return pos;
}

static inline void sq_push(struct RingCtrlPage *ctrl, struct SqEntry *sq, struct SqEntry e) {
    for (;;) {
        uint32_t tail = ctrl->sqTail;
        uint32_t head = __atomic_load_n(&ctrl->sqHead, __ATOMIC_ACQUIRE);
        if ((tail - head) < 64) {
            sq[tail & SQ_MASK] = e;
            __atomic_store_n(&ctrl->sqTail, tail + 1, __ATOMIC_RELEASE);
            return;
        }
        __asm__ volatile("pause" ::: "memory");
    }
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
    /* 1. Single setup syscall attaches SQ/CQ rings + 2 MiB pre-pinned DMA arena */
    uint64_t setup_syscalls = 1;
    uint64_t io_syscalls    = 0;
    int64_t base = raw_syscall1(SYS_LEXELL_SETUP_RINGS, 0);
    if (base < 0) {
        raw_syscall1(SYS_EXIT_GROUP, 1);
    }

    struct RingCtrlPage *ctrl = (struct RingCtrlPage *)(uintptr_t)(base + 0x0000);
    struct SqEntry      *sq   = (struct SqEntry *)(uintptr_t)(base + 0x1000);
    struct CqEntry      *cq   = (struct CqEntry *)(uintptr_t)(base + 0x2000);
    uint32_t pipeHandle       = ctrl->defaultPipeHandle;

    static struct WorkerCoro coros[NUM_COROS];
    uint32_t nextBlock = 0;
    uint32_t activeCoros = 0;

    /* 2. Seed up to NUM_COROS (32) concurrent stackless state-machine coroutines */
    for (uint32_t i = 0; i < NUM_COROS && nextBlock < TOTAL_BLOCKS_TO_STREAM; i++) {
        coros[i].id           = i;
        coros[i].phase        = PHASE_READING_DISK;
        coros[i].arenaOffset  = i * 4096;
        coros[i].currentBlock = nextBlock++;
        activeCoros++;

        struct SqEntry e = {
            .opcode      = LXL_OP_BLK_READ_4K,
            .handleIdx   = 0,
            .arenaOffset = coros[i].arenaOffset,
            .byteLen     = 4096,
            .sectorOrArg = coros[i].currentBlock * 8, /* 4096 B = 8 x 512B sectors */
            .coroPtr     = (uint64_t)(uintptr_t)&coros[i]
        };
        sq_push(ctrl, sq, e);
    }

    /* 3. Pure user-space coroutine event loop: ZERO syscalls while pumping disk -> pipe! */
    while (activeCoros > 0) {
        uint32_t cqHead = ctrl->cqHead;
        uint32_t cqTail = __atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE);

        if (cqHead == cqTail) {
            __asm__ volatile("pause" ::: "memory");
            continue;
        }

        while (cqHead != cqTail) {
            struct CqEntry cqe = cq[cqHead & CQ_MASK];
            cqHead++;

            struct WorkerCoro *c = (struct WorkerCoro *)(uintptr_t)cqe.coroPtr;
            if (cqe.result < 0) {
                raw_syscall1(SYS_EXIT_GROUP, 2);
            }

            if (c->phase == PHASE_READING_DISK) {
                /* Disk DMA landed in arenaOffset -> stream straight to Core 0 pipe (0 copies!) */
                c->phase = PHASE_WRITING_PIPE;
                struct SqEntry pw = {
                    .opcode      = LXL_OP_PIPE_WRITE,
                    .handleIdx   = pipeHandle,
                    .arenaOffset = c->arenaOffset,
                    .byteLen     = 4096,
                    .sectorOrArg = 0,
                    .coroPtr     = (uint64_t)(uintptr_t)c
                };
                sq_push(ctrl, sq, pw);
            } else if (c->phase == PHASE_WRITING_PIPE) {
                if (nextBlock < TOTAL_BLOCKS_TO_STREAM) {
                    c->phase        = PHASE_READING_DISK;
                    c->currentBlock = nextBlock++;
                    struct SqEntry br = {
                        .opcode      = LXL_OP_BLK_READ_4K,
                        .handleIdx   = 0,
                        .arenaOffset = c->arenaOffset,
                        .byteLen     = 4096,
                        .sectorOrArg = c->currentBlock * 8,
                        .coroPtr     = (uint64_t)(uintptr_t)c
                    };
                    sq_push(ctrl, sq, br);
                } else {
                    c->phase = PHASE_DONE;
                    activeCoros--;
                }
            }
        }
        __atomic_store_n(&ctrl->cqHead, cqHead, __ATOMIC_RELEASE);
    }

    /* 4. Send OP_PIPE_CLOSE so Core 0's musl `wc -l` sees clean POSIX EOF (0-byte read) */
    struct WorkerCoro dummy;
    struct SqEntry closeSqe = {
        .opcode    = LXL_OP_PIPE_CLOSE,
        .handleIdx = pipeHandle,
        .coroPtr   = (uint64_t)(uintptr_t)&dummy
    };
    sq_push(ctrl, sq, closeSqe);

    while (__atomic_load_n(&ctrl->cqTail, __ATOMIC_ACQUIRE) == ctrl->cqHead) {
        __asm__ volatile("pause" ::: "memory");
    }
    __atomic_store_n(&ctrl->cqHead, ctrl->cqHead + 1, __ATOMIC_RELEASE);

    static char msg[160];
    uint32_t mlen = 0;
    uint64_t blocks = TOTAL_BLOCKS_TO_STREAM;
    uint64_t bytes  = blocks * 4096ULL;
    mlen = append_str(msg, mlen, "[lexell worker @ core 1] ring complete: blocks=");
    mlen = append_u64(msg, mlen, blocks);
    mlen = append_str(msg, mlen, " bytes=");
    mlen = append_u64(msg, mlen, bytes);
    mlen = append_str(msg, mlen, " io_syscalls=");
    mlen = append_u64(msg, mlen, io_syscalls);
    mlen = append_str(msg, mlen, " setup_syscalls=");
    mlen = append_u64(msg, mlen, setup_syscalls);
    msg[mlen++] = '\n';
    raw_syscall3(SYS_WRITE, 1, (uint64_t)(uintptr_t)msg, mlen);

    raw_syscall1(SYS_EXIT_GROUP, 0);
    __builtin_unreachable();
}
