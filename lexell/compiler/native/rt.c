/* The native runtime: ref/rt.h without libc. Freestanding C (raw Linux syscalls), compiled
   by gen_rtx.py with gcc at fixed addresses (rt.ld) and embedded in the compiler as data
   (rtx.lxl). Every rt_* function has the observable behaviour of its rt.h namesake: the
   same output buffering, trap messages and exit codes, reference counts, drop actions and
   LXL_CHECK=1 live-object counting. It also provides the small part of libc that lib/
   declares as externs (close, opendir, mkdir, getenv, ...) and the lxl_* helpers of rt.h.
   See design/native.md, "Runtime". */

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdarg.h>
#include "lxlrt.h"

typedef long i64;
typedef unsigned long u64;

/* Hardware capability contract (design/hw-accel.md 1): bit positions of rt_hw_caps. */
#define HW_AVX512 0
#define HW_AVX512_HEAVY_OK 1
#define HW_SHANI 2
#define HW_VAES512 3
#define HW_GFNI 4
#define HW_IFMA 5
#define HW_ADX 6
#define HW_FSRM 7
#define HW_CLZERO 8
#define HW_RDPID 9
#define HW_RDPRU 10
#define HW_MPK 11
#define HW_MWAITX 12
#define HW_WAITPKG 13
#define HW_AESNI 14
#define HW_BASE_V3 15
#define RT_HW_BIT(n) ((uint64_t)1 << (n))
#define RT_HW_OPT_MASK (RT_HW_BIT(15) - 1)     /* optional bits 0..14 */

/* The read-only capability mask, initialised once in rt_hw_init (called from rt_init after
   rt_cpu_check) before any user code or worker Cell runs; bits 16..63 always read zero. */
uint64_t rt_hw_caps;
uint64_t lxllib_hw_caps(void) { return rt_hw_caps; }

#ifdef RT_CELLS
/* Worker Cells (native/cell_worker.inc, included at the end of this file). */
struct rt_cellpub;
__attribute__((noreturn)) static void rt_cell_contain(int code, const char* msg, const char* where);
__attribute__((noreturn)) static void rt_cell_contain_with(int code, const char* msg, const char* with, const char* where);
__attribute__((noreturn)) static void rt_cell_contain_panic(lxl_str msg, const char* where);
__attribute__((noreturn)) static void rt_cell_contain_exit(int64_t code);
static int rt_cell_signal_fault(int sig, void* si, void* uc);
static int rt_cell_cancel_pending(void);
static void rt_cell_cancel_point(bool parking);
static void rt_cell_crit_add(int d);
static void rt_cell_crit_add_self(int d);
static int64_t rt_arena_live_count(void);
static int64_t rt_x_live_count(void);
static void rt_cell_set_stack(char* stk);
static int rt_ncpu(void);
/* Cross-Cell eventfd wakeups (native/cell_wake.inc, included at the end). */
#define RT_CELL_TAG (~(uint64_t)2)
static void rt_wake_membar_init(void);
static void rt_wake_ensure_self(void);
static bool rt_wake_self_active(void);
static bool rt_wake_has_waits(void);
static void rt_wake_scan_current(void);
static int rt_wake_pre_sleep(void);
static void rt_wake_after_block(void);
static void rt_wake_on_event(void);
static void rt_wake_after_fork_reset(void);
static void* rt_wake_poll_spin_begin(void);
static void* rt_wake_poll_spin_prepare(void);
static void rt_wake_poll_spin_end(void);
#endif

/* ---- syscalls */

static i64 sys6(i64 n, i64 a, i64 b, i64 c, i64 d, i64 e, i64 f) {
    i64 r;
    register i64 r10 __asm__("r10") = d;
    register i64 r8 __asm__("r8") = e;
    register i64 r9 __asm__("r9") = f;
    __asm__ volatile ("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9)
                      : "rcx", "r11", "memory");
    return r;
}
#define SYS(n, a, b, c) sys6(n, (i64)(a), (i64)(b), (i64)(c), 0, 0, 0)
#define SYS4(n, a, b, c, d) sys6(n, (i64)(a), (i64)(b), (i64)(c), (i64)(d), 0, 0)

enum { S_READ = 0, S_WRITE = 1, S_OPEN = 2, S_CLOSE = 3, S_LSEEK = 8, S_MMAP = 9, S_MUNMAP = 11, S_RT_SIGACTION = 13,
       S_MREMAP = 25, S_MADVISE = 28,
       S_NANOSLEEP = 35, S_GETPID = 39, S_FORK = 57, S_EXECVE = 59, S_WAIT4 = 61, S_KILL = 62, S_GETCWD = 79, S_READLINK = 89, S_IOCTL = 16,
       S_CHDIR = 80, S_RENAME = 82, S_MKDIR = 83, S_RMDIR = 84, S_UNLINK = 87, S_SYMLINK = 88,
       S_CHMOD = 90, S_GETRLIMIT = 97, S_SIGALTSTACK = 131, S_GETDENTS64 = 217, S_FCNTL = 72,
       S_CLOCK_GETTIME = 228, S_EXIT_GROUP = 231, S_NEWFSTATAT = 262, S_GETRANDOM = 318
#ifdef RT_CELLS
       , S_ARCH_PRCTL = 158
#endif
       };

/* In a dynamically linked program (design/native.md, "Dynamic linking") the dynamic linker
   fills these with libc's exit, getenv and __errno_location, so that the runtime ends the
   process, reads the environment and reports errors through libc, as the C backend does; in
   a static program they stay zero and the runtime's own versions serve. The fourth is libc's
   pthread_create, for the helper pool (stage C1c; a program that calls a blocking extern is
   always dynamically linked). The fifth and sixth are libc's fork and fflush, for task.workers
   (stage C2): with libc loaded the fork must be libc's, which runs the atfork handlers and gives
   the child's thread its own id in libc's thread structure (raise, abort and libc's locks use
   it); a raw fork leaves the parent's there. The seventh is the address of libc's environ: there
   the environment is libc's (the program's setenv is libc's too), and rt_environ is never set.
   The eighth (cell build only, x64gen's CELL_HOOKS) is libc's pthread_join, to stop and join a
   worker Cell's helper pool before its memory is reclaimed (design/cells.md 11.3). The ninth
   and tenth (cell build only too) are libc's setenv and unsetenv, which the runtime's guarded
   setenv/unsetenv delegate to after the after-spawn guard, so a dynamic cell program's
   environment stays libc's. */
#ifdef RT_CELLS
void* rt_n_libc[10];
#else
void* rt_n_libc[7];
#endif
#ifndef RT_CELLS
static int rt_errno_v;
__attribute__((noinline)) static int* rt_errno_at(void) { return rt_n_libc[2] ? ((int* (*)(void))rt_n_libc[2])() : &rt_errno_v; }
#else
static int* rt_errno_at(void);
#endif
#define rt_errno (*rt_errno_at())
/* a syscall result as libc returns it: -1 with errno set on failure */
static i64 sysret(i64 r) {
    if (r < 0 && r > -4096) { rt_errno = (int)-r; return -1; }
    return r;
}
__attribute__((noreturn)) static void sys_exit(int code) {
    for (;;) SYS(S_EXIT_GROUP, code, 0, 0);
}
/* Set as the program ends: output from then on, by a callback libc calls at exit (SPEC 12), is
   written at once, since nothing flushes the buffer later. */
static int rt_ended;
/* The end of the program (rt.h's exit): with libc, its exit runs the atexit handlers and
   flushes stdio, after the runtime has flushed its own buffer. */
static void (*rt_rc_report)(void);         /* rcstat (exp/borrow): the counts at exit */
static void rt_rc_done(void) {             /* once: main's end (rt_finish) and rt_quit both come here */
    static int done;
    if (rt_rc_report && !done) { done = 1; rt_rc_report(); }
}
__attribute__((noreturn, noinline)) static void rt_quit(int code) {
    rt_rc_done();
    rt_ended = 1;
    if (rt_n_libc[0]) ((void (*)(int))rt_n_libc[0])(code);
    sys_exit(code);
}

/* ---- what gcc may call even in freestanding code, and the string basics */

/* rep movsb / rep stosb past a few words (fast since Ivy Bridge, ERMSB; slow to start) */
void* memcpy(void* d, const void* s, size_t n) {
    void* r = d;
    if (n < 64) {
        unsigned char* p = d;
        const unsigned char* q = s;
        while (n >= 8) { __builtin_memcpy(p, q, 8); p += 8; q += 8; n -= 8; }
        while (n--) *p++ = *q++;
        return r;
    }
    /* rep movsb is about 15 times slower when the destination is a few bytes past the
       source modulo 4 KiB (AMD Zen 4: 1 to about 32): then 64 bytes a step with SSE2. */
    if ((((uintptr_t)d - (uintptr_t)s) & 4095) - 1 < 63) {
        typedef char v16 __attribute__((vector_size(16), aligned(1)));
        unsigned char* p = d;
        const unsigned char* q = s;
        while (n >= 64) {
            v16 a = *(const v16*)q, b = *(const v16*)(q + 16), c = *(const v16*)(q + 32), e = *(const v16*)(q + 48);
            *(v16*)p = a; *(v16*)(p + 16) = b; *(v16*)(p + 32) = c; *(v16*)(p + 48) = e;
            p += 64; q += 64; n -= 64;
        }
        if (n) {    /* the last 64 bytes again, overlapping what is written (n >= 64 at the start) */
            p += n - 64; q += n - 64;
            v16 a = *(const v16*)q, b = *(const v16*)(q + 16), c = *(const v16*)(q + 32), e = *(const v16*)(q + 48);
            *(v16*)p = a; *(v16*)(p + 16) = b; *(v16*)(p + 32) = c; *(v16*)(p + 48) = e;
        }
        return r;
    }
    __asm__ volatile("rep movsb" : "+D"(d), "+S"(s), "+c"(n) : : "memory");
    return r;
}
void* memmove(void* d, const void* s, size_t n) {
    unsigned char* p = d;
    const unsigned char* q = s;
    if (p <= q || p >= q + n) return memcpy(d, s, n);
    p += n; q += n; while (n--) *--p = *--q;
    return d;
}
void* memset(void* d, int c, size_t n) {
    void* r = d;
    if (n < 64) {
        unsigned char* p = d;
        while (n--) *p++ = (unsigned char)c;
        return r;
    }
    __asm__ volatile("rep stosb" : "+D"(d), "+c"(n) : "a"(c) : "memory");
    return r;
}
#if defined(__SSE2__)
typedef char rt_v16 __attribute__((vector_size(16)));
static inline rt_v16 rt_v16_at(const void* p) { rt_v16 v; __builtin_memcpy(&v, p, 16); return v; }
static inline rt_v16 rt_v16_of(uint8_t c) { rt_v16 v = {0}; return v + (char)c; }
static inline unsigned rt_v16_mask(rt_v16 v) { return (unsigned)__builtin_ia32_pmovmskb128(v); }
#endif
#if defined(__AVX2__)
typedef char rt_v32 __attribute__((vector_size(32)));
static inline rt_v32 rt_v32_at(const void* p) { rt_v32 v; __builtin_memcpy(&v, p, 32); return v; }
static inline rt_v32 rt_v32_of(uint8_t c) { rt_v32 v = {0}; return v + (char)c; }
static inline unsigned rt_v32_mask(rt_v32 v) { return (unsigned)__builtin_ia32_pmovmskb256(v); }
#endif
int memcmp(const void* a, const void* b, size_t n) {
    const unsigned char* p = a;
    const unsigned char* q = b;
#if defined(__AVX2__)
    for (; n >= 32; n -= 32, p += 32, q += 32) {
        unsigned m = rt_v32_mask(rt_v32_at(p) == rt_v32_at(q));
        if (m != 0xffffffffu) {
            int i = __builtin_ctz(~m);
            return p[i] < q[i] ? -1 : 1;
        }
    }
#endif
#if defined(__SSE2__)
    if (n >= 16) {
        unsigned m = rt_v16_mask(rt_v16_at(p) == rt_v16_at(q));
        if (m != 0xffffu) {
            int i = __builtin_ctz(~m);
            return p[i] < q[i] ? -1 : 1;
        }
        n -= 16; p += 16; q += 16;
    }
#endif
    for (; n >= 8; n -= 8, p += 8, q += 8) {
        uint64_t x, y;
        __builtin_memcpy(&x, p, 8);
        __builtin_memcpy(&y, q, 8);
        if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
    }
    if (n >= 4) {
        uint32_t x, y;
        __builtin_memcpy(&x, p, 4);
        __builtin_memcpy(&y, q, 4);
        if (x != y) return __builtin_bswap32(x) < __builtin_bswap32(y) ? -1 : 1;
        n -= 4; p += 4; q += 4;
    }
    for (; n; n--, p++, q++)
        if (*p != *q) return *p < *q ? -1 : 1;
    return 0;
}
void* memchr(const void* s, int c, size_t n) {
    const unsigned char* p = s;
    const unsigned char* e = p + n;
    uint8_t b = (uint8_t)c;
#if defined(__AVX2__)
    if (n >= 32) {
        rt_v32 vc = rt_v32_of(b);
        for (; p + 64 <= e; p += 64) {
            unsigned m0 = rt_v32_mask(rt_v32_at(p) == vc);
            unsigned m1 = rt_v32_mask(rt_v32_at(p + 32) == vc);
            if (m0 | m1) return (void*)(m0 ? p + __builtin_ctz(m0) : p + 32 + __builtin_ctz(m1));
        }
        for (; p + 32 <= e; p += 32) {
            unsigned m = rt_v32_mask(rt_v32_at(p) == vc);
            if (m) return (void*)(p + __builtin_ctz(m));
        }
    }
#endif
#if defined(__SSE2__)
    if (p + 16 <= e) {
        rt_v16 vc16 = rt_v16_of(b);
        for (; p + 16 <= e; p += 16) {
            unsigned m = rt_v16_mask(rt_v16_at(p) == vc16);
            if (m) return (void*)(p + __builtin_ctz(m));
        }
    }
#endif
    for (; p < e; p++)
        if (*p == b) return (void*)p;
    return 0;
}
size_t strlen(const char* s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}
static int str_eqn(const char* a, const char* b, size_t n) {
    for (size_t i = 0; i < n; i++)
        if (a[i] != b[i]) return 0;
    return 1;
}

/* ---- the heap: size classes on mmap'd chunks, a free list per chunk and class; a large block
   is its own mapping. Every block has an 8-byte header just below it: its class (below NCLASS),
   or for a large block its mapping size. The small classes are 8 bytes short of a multiple of
   16 (8, 24, 40, ...) and a chunk's blocks start at an aligned header, so header and block fill a
   multiple of 16 and blocks are 16-byte aligned like malloc's (a 70-byte string takes 80 bytes,
   as with glibc, not 96). A large block starts 16 bytes into its mapping.

   EXPERIMENT (design/runtime-memory.md 8): the free lists moved from the heap into the chunk, and
   a chunk is retired whole when its last live block is freed. The intent is to return memory with
   no scan: a wholly free chunk's blocks are all in its own lists, so it can be detached from the
   heap's per-class chunk lists without walking them.

   Freed large blocks of up to KEEP bytes each are kept in a small pool per heap (POOL blocks, at
   most POOL_MAIN bytes in all on the main thread's heap, KEEP on a worker's), the oldest unmapped
   first when it is full. A large malloc, or a large block's growth in realloc, takes the smallest
   kept block of its size to twice its size, so a vector built by doubling again and again reuses
   the blocks of the last one instead of mapping and faulting fresh pages. The idle trim unmaps
   the main heap's pool. */

#define NCLASS 40
#define ALIGNED_MARK 0xfe                /* a posix_memalign (>16B) block's class byte */
#define LARGE_MARK 0xff                 /* a large block's class byte */
static size_t class_size[NCLASS];
#define CHUNK ((size_t)2 << 20)          /* a huge page (HUGE) */
#define LARGE (1 << 16)
static uint8_t class_tab[(LARGE >> 4) + 1];   /* class_of's table, set by heap_init */
#define KEEP ((size_t)32 << 20)          /* the largest freed large block kept */
#define POOL 8                           /* freed large blocks kept per heap */
#define POOL_MAIN ((size_t)64 << 20)     /* their bytes at most, the main thread's heap */
/* A thread's heap (design/parallel.md 2.2). The main thread's is rt_mheap; each par worker has
   its own in its context (rt_wctx). A block's header word is its class (or LARGE_MARK) in the
   low 8 bits and its owner's tag in the other 56: 0 for the main thread, a fresh tag for each
   par.map a worker works on. A large block's mapping size is in word 0 of its mapping. Blocks
   pass from a worker to the main thread with par.map's results and are then the main thread's:
   it frees them onto its own lists (their stale tags match no worker's again). */
typedef struct rt_chunk rt_chunk;
typedef struct rt_hp {
    uint64_t inline_ok;             /* rt_mheap only: generated code may use the inline paths */
    rt_chunk* cur;                  /* the chunk being carved, or 0 */
    uint64_t cur_live;              /* the current chunk's live blocks (its header's live is stale) */
    void* cur_free[NCLASS];         /* the current chunk's free blocks, off the class lists */
    rt_chunk* class_head[NCLASS];   /* chunks with a free block of a class, doubly linked */
    rt_chunk* queue;                /* chunks with no live block, to retire */
    int64_t queued;                 /* the queue's length */
    void* legacy[NCLASS];           /* blocks freed here whose chunk another heap owns */
    size_t* pool[POOL];             /* freed large blocks kept (size in word 0), oldest first */
    int npool;
    size_t pool_bytes;
    uint64_t tag;                   /* the owner tag written into each block's header */
    void* remote_free;              /* lock-free stack of blocks freed on another thread */
} rt_hp;
struct rt_chunk {
    rt_chunk* qnext;                /* the retire queue */
    rt_chunk* class_next[NCLASS];
    rt_chunk* class_prev[NCLASS];
    void* free_list[NCLASS];
    char* at;                       /* where the next new block starts */
    size_t left;
    uint64_t live;                  /* blocks of this chunk not freed */
    uint32_t queued;                /* in the retire queue */
    struct rt_hp* owner;
};
#define CHUNK_HDR ((sizeof(rt_chunk) + 15) & ~(size_t)15)
/* The main thread's heap. Generated code allocates and frees small blocks of it inline
   (x64gen memInline): when inline_ok, a block of class c is popped from or pushed onto
   cur_free[c] (a freed block only when its chunk is cur and its header is a bare class) and
   cur_live counts it, as malloc_h's and free_h's first paths do; anything else calls rt_alloc
   or rt_free. inline_ok is 0 until the heap is set up, under LXL_CHECK (which counts every
   block) and once a par pool has started (malloc then goes through the pool's hooks). x64gen
   has these offsets and constants as RT_HP_*: */
/* Whole chunks returned (MADV_DONTNEED), for reuse. Their list is kept here, not in the chunks:
   one word written into a returned chunk faults it in again, and where the kernel's huge pages
   are "always" that is the whole 2 MiB (each retired chunk stayed resident). Past HP_FREE, a
   retired chunk is unmapped. */
#define HP_FREE 4096
/* Types held by a Cell (design/cells.md 3.1). rt_dact, rt_task and kstat are defined here so
   that rt_cell can hold them by value in the cell build; their earlier definitions (with the
   same contents) are moved here once, which changes no object symbol. */
typedef struct rt_dact { rt_dfn f; void* p; } rt_dact;
typedef struct rt_shared rt_shared;
typedef struct rt_job rt_job;
typedef struct rt_cc rt_cc;
typedef struct rt_fdw rt_fdw;
typedef struct rt_task rt_task;
typedef struct rt_scope rt_scope;
struct rt_task {
    void* sp;
    char* stk;
    void* (*run)(void*);
    void* job;
    void* res;
    void (*resdrop)(void*);
    rt_task* waiter;
    rt_task* next;
    rt_scope* scope;
    rt_task *snext, *sprev;
    rt_scope* scopes;
    int state, refs;
    bool cancelled, cancellable, promise, abandoned, forgotten;
    bool rcancel;                   /* cancelled only by a signal's cancellation region (task.cancellable) */
    const char* pw;                 /* while parked: where (the user's call, "file:line") */
    int why;                        /* the event loop's fields: see rt.h */
    int64_t deadline;
    int64_t wake_at, hidx;
    uint64_t tseq;
    int64_t hup_chk_fd;             /* 1-based fd awaiting lazy POLLRDHUP check before park/yield */
    int shdrop;
    rt_dact* ds;
    int64_t dn, dcap;
    char** ctmp;
    int64_t nctmp, cctmp;
};
#define RT_NEVER INT64_MAX
#define RT_SPIN_N 32                       /* idle gaps remembered */
struct kstat { u64 dev, ino, nlink; unsigned mode, uid, gid, pad0; u64 rdev; i64 size, blksize, blocks;
               i64 atime, atime_ns, mtime, mtime_ns, ctime, ctime_ns; i64 unused[3]; };
struct rt_cellpub;
struct rt_region;
struct rt_rwait;
struct rt_jwait;
struct k_sqe;
struct k_cqe;
#ifdef RT_CELLS
/* A Cell's private half, reached through %gs (design/cells.md 3): the heap at offset 0 (so
   x64gen's RT_HP_* constants are unchanged), and at RT_CTX_SELF its address, which generated
   code loads for inline allocation in place of an immediate (memInline, x64gen). */
typedef struct rt_cell rt_cell;
struct rt_cell {
    rt_hp heap;                     /* offset 0 */
    rt_cell* self;                  /* RT_CTX_SELF = 1096: generated code loads the heap's address here */
    unsigned id;
    int key;
    struct rt_region* regions;
    size_t nregions, cregions;
    struct rt_cellpub* pub;
    /* scheduler */
    rt_task root;                   /* initialised by rt_cell_defaults */
    rt_task* cur;
    rt_task *rq_head, *rq_tail, *dead;
    rt_shared* with_top;
    char* stk_free;
    int nstk_free;
    int64_t ntasks;
    rt_dact* ds;
    int64_t dn, dcap;
    char** ctmp;
    int64_t nctmp, cctmp;
    char* stack_top;
    size_t stack_max;
    /* timers and the reactor */
    rt_task** theap;
    int64_t nheap, cheap;
    uint64_t tseq;
    unsigned ticks;
    rt_fdw* fds;
    int64_t nfds;
    int epfd;
    int64_t nreg, nio, nsig, njobs, nring;
    int uring, ring;
    uint32_t *sqh, *sqt, *cqh, *cqt;
    uint32_t sqmask, sqn, cqmask, sqlocal;
    struct k_sqe* sqes;
    struct k_cqe* cqes;
    bool ur_epoll_armed;
    int64_t ur_inflight;
    int64_t spin_cur;
    int64_t spin_gaps[RT_SPIN_N];
    int spin_ngap;
    int64_t idle_from;
    int64_t now_cached, wall_sec_cached, wall_sec_mono;
    uint32_t exp_skips;
    /* the helper pool */
    int pool_lk, pool_seq, pool_idle, npool, pool_spinning, jqn, pool_asleep;
    int pool_efd;
    bool pool_spins;
    unsigned long helpers[64];
    int helper_stop;
    rt_job *jq, *jq_tail, *jdone;
    rt_cc* ccs;
    /* cross-Cell waits */
    struct rt_rwait* rwaits;
    struct rt_jwait* jwaits;
    /* LXL_CHECK, errno (static builds), two-call protocols and returned buffers */
    int64_t live;
    int errno_v;
    char errbuf[32];
    struct kstat st;
    char link[4097];
    char cwd[4096];
    rt_chunk* hp_free[HP_FREE];
    int hp_nfree;
    /* reclamation and output */
    uint64_t* fdown;
    int64_t nfdown;
    int ring_status;
    size_t olen, elen;
    int oerr;
    char ebuf[4096];
    char obuf[1 << 16];
};
#define RT_CTX_SELF 1096
_Static_assert(__builtin_offsetof(rt_cell, self) == RT_CTX_SELF, "x64gen RT_CTX_SELF");
/* The running Cell's private half: gs:offsetof(rt_cell, x), one segment-relative instruction. */
#define RTC() ((__seg_gs rt_cell*)0)
#define RTP() (RTC()->self)
#define RTG(x) (RTP()->x)
/* Nonzero defaults for a zeroed rt_cell (the normal build's static initialisers). Defined
   before the field-name macros so that its own member accesses are not rewritten. */
static void rt_cell_defaults(rt_cell* ctx) {
    ctx->root.refs = 1;
    ctx->root.deadline = RT_NEVER;
    ctx->cur = &ctx->root;
    ctx->epfd = -1;
    ctx->uring = -1;
    ctx->ring = -1;
    ctx->pool_efd = -1;
}
/* Per-Cell state: in the cell build every Cell-class static of rt.c is a field of the running
   Cell, reached through its %gs base (self holds the plain pointer to the Cell's rt_cell). */
#define rt_mheap (RTC()->self->heap)
#define hp_free (RTC()->self->hp_free)
#define hp_nfree (RTC()->self->hp_nfree)
#define rt_errno_v (RTC()->self->errno_v)
#define rt_live (RTC()->self->live)
#define rt_obuf (RTC()->self->obuf)
#define rt_olen (RTC()->self->olen)
#define rt_oerr (RTC()->self->oerr)
#define ebuf (RTC()->self->ebuf)
#define elen (RTC()->self->elen)
#define rt_ds (RTC()->self->ds)
#define rt_dn (RTC()->self->dn)
#define rt_dcap (RTC()->self->dcap)
#define rt_ctmp (RTC()->self->ctmp)
#define rt_nctmp (RTC()->self->nctmp)
#define rt_cctmp (RTC()->self->cctmp)
#define errbuf (RTC()->self->errbuf)
#define lxl_st (RTC()->self->st)
#define lxllib_link (RTC()->self->link)
#define rt_root (RTC()->self->root)
#define rt_cur (RTC()->self->cur)
#define rt_stack_top (RTC()->self->stack_top)
#define rt_stack_max (RTC()->self->stack_max)
#define rt_now_cached (RTC()->self->now_cached)
#define rt_exp_skips (RTC()->self->exp_skips)
#define rt_wall_sec_cached (RTC()->self->wall_sec_cached)
#define rt_wall_sec_mono (RTC()->self->wall_sec_mono)
#define rt_rq_head (RTC()->self->rq_head)
#define rt_rq_tail (RTC()->self->rq_tail)
#define rt_dead (RTC()->self->dead)
#define rt_with_top (RTC()->self->with_top)
#define rt_stk_free (RTC()->self->stk_free)
#define rt_nstk_free (RTC()->self->nstk_free)
#define rt_ntasks (RTC()->self->ntasks)
#define rt_fds (RTC()->self->fds)
#define rt_nfds (RTC()->self->nfds)
#define rt_epfd (RTC()->self->epfd)
#define rt_nreg (RTC()->self->nreg)
#define rt_nio (RTC()->self->nio)
#define rt_nsig (RTC()->self->nsig)
#define rt_njobs (RTC()->self->njobs)
#define rt_heap (RTC()->self->theap)
#define rt_nheap (RTC()->self->nheap)
#define rt_cheap (RTC()->self->cheap)
#define rt_tseq (RTC()->self->tseq)
#define rt_ticks (RTC()->self->ticks)
#define rt_uring (RTC()->self->uring)
#define rt_ring (RTC()->self->ring)
#define rt_sqh (RTC()->self->sqh)
#define rt_sqt (RTC()->self->sqt)
#define rt_cqh (RTC()->self->cqh)
#define rt_cqt (RTC()->self->cqt)
#define rt_sqmask (RTC()->self->sqmask)
#define rt_sqn (RTC()->self->sqn)
#define rt_cqmask (RTC()->self->cqmask)
#define rt_sqlocal (RTC()->self->sqlocal)
#define rt_sqes (RTC()->self->sqes)
#define rt_cqes (RTC()->self->cqes)
#define rt_ur_epoll_armed (RTC()->self->ur_epoll_armed)
#define rt_spin_cur (RTC()->self->spin_cur)
#define rt_spin_gaps (RTC()->self->spin_gaps)
#define rt_spin_ngap (RTC()->self->spin_ngap)
#define rt_idle_from (RTC()->self->idle_from)
#define rt_pool_lk (RTC()->self->pool_lk)
#define rt_pool_seq (RTC()->self->pool_seq)
#define rt_jq (RTC()->self->jq)
#define rt_jq_tail (RTC()->self->jq_tail)
#define rt_jdone (RTC()->self->jdone)
#define rt_pool_idle (RTC()->self->pool_idle)
#define rt_pool_efd (RTC()->self->pool_efd)
#define rt_npool (RTC()->self->npool)
#define rt_pool_spins (RTC()->self->pool_spins)
#define rt_pool_spinning (RTC()->self->pool_spinning)
#define rt_jqn (RTC()->self->jqn)
#define rt_pool_asleep (RTC()->self->pool_asleep)
#define rt_ccs (RTC()->self->ccs)
__attribute__((noinline)) static int* rt_errno_at(void) { return rt_n_libc[2] ? ((int* (*)(void))rt_n_libc[2])() : &rt_errno_v; }
/* Process-wide live Cell count (Cell 0 plus worker Cells) and the process's
   affinity CPU count.  The spin window clamps when live Cells exceed CPUs. */
static int rt_ncpus = 1;
static int64_t rt_active_cells;
#include "cell_memory.inc"
#include "cell_fds.inc"
static int rt_cell_spawned;
static int64_t rt_cells_leaked;   /* only normally completed workers contribute */
#else
rt_hp rt_mheap;
#endif
_Static_assert(__builtin_offsetof(rt_hp, inline_ok) == 0, "x64gen RT_HP_OK");
_Static_assert(__builtin_offsetof(rt_hp, cur) == 8, "x64gen RT_HP_CUR");
_Static_assert(__builtin_offsetof(rt_hp, cur_live) == 16, "x64gen RT_HP_LIVE");
_Static_assert(__builtin_offsetof(rt_hp, cur_free) == 24, "x64gen RT_HP_FREE");
_Static_assert(NCLASS == 40 && CHUNK == ((size_t)1 << 21), "x64gen RT_NCLASS, RT_CHUNK_BITS");
#ifndef RT_CELLS
static rt_chunk* hp_free[HP_FREE];
static int hp_nfree;
#endif
/* A par worker's context, at the top of its stack slot (design/parallel.md 2.1). rt_wme() is the
   calling thread's, or 0 on the main thread: a stack-range test, no TLS. */
typedef struct rt_clog rt_clog;
typedef struct rt_pjob rt_pjob;
typedef struct rt_wctx {
    rt_hp heap;
    rt_dact* ds;                    /* the drop-action stack (rt_dpush) */
    int64_t dn, dcap;
    int64_t live;                   /* LXL_CHECK's count of this worker's objects, given to the job */
    rt_clog* log;                   /* the counts of foreign strings changed (2.3) */
    rt_pjob* job;                   /* the job being worked on */
    int id;
} rt_wctx;
#ifndef RT_CELLS
#define PAR_SLOT ((size_t)8 << 20)      /* a worker's stack slot: guard page, stack, altstack, context */
static char* rt_par_base;               /* the slots, or 0 before the pool starts */
static size_t rt_par_span;
static int rt_npar;                     /* par workers started: 0 not yet, -1 none (LXL_PAR=0, one CPU) */
#endif
#ifdef RT_CELLS
#define rt_par_span ((size_t)0)
#define rt_npar (-1)
/* No par pool in the cell build: par.map runs as a loop on the calling thread. */
static inline __attribute__((always_inline)) rt_wctx* rt_wme(void) { return 0; }
#else
static inline __attribute__((always_inline)) rt_wctx* rt_wme(void) {
    char* sp;
    __asm__("mov %%rsp, %0" : "=r"(sp));        /* not __builtin_frame_address: no frame for its callers */
    size_t o = (size_t)(sp - rt_par_base);
    if (__builtin_expect(o >= rt_par_span, 1)) return 0;
    return (rt_wctx*)(rt_par_base + (o & ~(PAR_SLOT - 1)) + PAR_SLOT - sizeof(rt_wctx));
}
#endif
static inline rt_hp* rt_hp_me(void) {
    rt_wctx* w = rt_wme();
    return w ? &w->heap : &rt_mheap;
}
/* The par pool's side of allocation, traps and str counts (the par.map section at the end of this
   file), reached only through these, which rt_par_start sets: a program without par.map links none
   of it (the link keeps what is reachable). Called only when rt_wme() is a worker's. */
typedef struct {
    void* (*malloc)(size_t n);
    void (*free)(void* p, size_t h);
    lxl_str (*dup)(lxl_str s);
    void (*drop)(lxl_str s);
    __attribute__((noreturn)) void (*stop)(rt_wctx* w, int code, const char* text, size_t n);
    __attribute__((noreturn)) void (*trap)(rt_wctx* w, int code, const char* a, const char* b, size_t bn, const char* where);
    int64_t (*write)(int64_t fd, const char* p, int64_t n);
    void (*segv)(char* a);
} rt_par_hooks_t;
static rt_par_hooks_t rt_par_hooks;
/* A hook's value, opaque to gcc (which would otherwise call the one function stored in it, and so
   link it into every program). */
#define RT_HOOK(f) ({ __typeof__(rt_par_hooks.f) h_ = rt_par_hooks.f; __asm__("" : "+r"(h_)); h_; })

static void* sys_mmap(size_t n) {
    i64 r = sys6(S_MMAP, 0, (i64)n, 3, 0x22, -1, 0);       /* PROT_READ|WRITE, MAP_PRIVATE|ANONYMOUS */
    if (r < 0 && r > -4096) return 0;
    return (void*)r;
}
/* Transparent huge pages (design/runtime-memory.md 6): the heap's chunks are 2 MiB, aligned to
   2 MiB and marked MADV_HUGEPAGE, and so are large blocks of 2 MiB or more (rounded up to whole
   2 MiB): where the kernel has huge pages (its setting is "always" or "madvise"), their first
   touch is one huge page, not 512 small ones; where it is "never", the mark does nothing.
   LXL_THP=0 marks them MADV_NOHUGEPAGE instead: no huge pages, even under "always". */
static int rt_thp_adv = 14;         /* MADV_HUGEPAGE, or MADV_NOHUGEPAGE (15) with LXL_THP=0 */
#define HUGE ((size_t)2 << 20)
/* n bytes (a multiple of HUGE) at a HUGE-aligned address, marked: over-map by HUGE and unmap
   the ends. */
__attribute__((noinline)) static void* sys_mmap_thp(size_t n) {
    char* p = sys_mmap(n + HUGE);
    if (!p) return 0;
    size_t lead = (HUGE - ((size_t)p & (HUGE - 1))) & (HUGE - 1);
    if (lead) SYS(S_MUNMAP, p, lead, 0);
    if (HUGE - lead) SYS(S_MUNMAP, p + lead + n, HUGE - lead, 0);
    p += lead;
#ifdef RT_CELLS
    if (!rt_key_region(RTP(), p, n)) { SYS(S_MUNMAP, p, n, 0); return 0; }
#endif
    SYS(S_MADVISE, p, n, rt_thp_adv);
    return p;
}
static void class_link(rt_hp* h, rt_chunk* ch, int c);
static inline void class_unlink(rt_hp* h, rt_chunk* ch, int c);
static void heap_drain_remote(rt_hp* h);
/* Take one wholly free chunk from h's retire queue and unlink its class lists for reuse or unmap. */
static rt_chunk* heap_take_queued(rt_hp* h) {
    while (h->queue) {
        rt_chunk* ch = h->queue;
        h->queue = ch->qnext;
        h->queued--;
        ch->qnext = 0;
        if (ch->live != 0 || ch == h->cur) { ch->queued = 0; continue; }
        for (int c = 0; c < NCLASS; c++)
            if (ch->free_list[c]) class_unlink(h, ch, c);
        return ch;
    }
    return 0;
}
/* The current chunk's free blocks sit in the heap (one load on the fast path); when it is
   full, they move into its header and onto the class lists, and a new chunk is carved. */
__attribute__((noinline)) static void cur_flush(rt_hp* h) {
    rt_chunk* ch = h->cur;
    if (!ch) return;
    for (int c = 0; c < NCLASS; c++) {
        if (!h->cur_free[c]) continue;
        ch->free_list[c] = h->cur_free[c];
        h->cur_free[c] = 0;
        class_link(h, ch, c);
    }
}
/* A chunk with no live block goes on the heap's retire queue; trimHeap takes it off. */
static inline void chunk_queue(rt_hp* h, rt_chunk* ch) {
    if (!ch->queued && ch != h->cur) {
        ch->queued = 1;
        ch->qnext = h->queue;
        h->queue = ch;
        h->queued++;
    }
}
/* A fresh (or pooled) chunk for the small classes, out of line. */
__attribute__((noinline)) static bool heap_chunk(rt_hp* h) {
    if (__atomic_load_n(&h->remote_free, __ATOMIC_RELAXED)) heap_drain_remote(h);
    char* p;
    rt_chunk* qch = heap_take_queued(h);
    if (qch) {
        p = (char*)qch;
    } else if (h == &rt_mheap && hp_nfree) {
        p = (char*)hp_free[--hp_nfree];
    } else
        p = sys_mmap_thp(CHUNK);
    if (!p) return false;
    rt_chunk* old = h->cur;
    if (old) {
        old->live = h->cur_live;
        h->cur_live = 0;
        cur_flush(h);
        h->cur = 0;
        if (old->live == 0) chunk_queue(h, old);
    }
    rt_chunk* ch = (rt_chunk*)p;
    memset(ch, 0, sizeof *ch);
    ch->owner = h;
    ch->at = p + CHUNK_HDR;
    ch->left = CHUNK - CHUNK_HDR;
    h->cur = ch;
    return true;
}
static void heap_init(void) {
    size_t s = 8;
    for (int i = 0; i < NCLASS; i++) {
        class_size[i] = s;
        s = s < 120 ? s + 16 : s + s / 4;
        s = ((s + 7) & ~(size_t)15) + 8;        /* the next 16k + 8 at or above s */
    }
    /* a class's range of entries at a time (entry k is 16k + 8 bytes): a few hundred
       instructions at start, where one entry at a time took about 40,000 */
    size_t k = 0;
    for (int c = 0; c < NCLASS && k < sizeof class_tab; c++) {
        size_t end = (class_size[c] - 8) / 16 + 1;           /* the entries this class covers */
        if (end > sizeof class_tab) end = sizeof class_tab;
        if (end > k) { memset(class_tab + k, c, end - k); k = end; }
    }
}
/* The class of n bytes (1 to LARGE). Classes 0-7 (8, 24, ..., 120) by arithmetic, with no
   load: a table load there made bench alloc up to 29% slower at some heap addresses (the
   blocks' stores and the load collided). Above, by one load: every class size is 16k + 8, so
   the n in (16(k-1) + 8, 16k + 8] share the smallest class of at least 16k + 8, entry k. A
   search of the sizes took about 20 instructions a block (gcc vectorized it, and hoisted its
   set-up above the test for small sizes). */
static int class_of(size_t n) { return n <= 120 ? (int)((n + 7) >> 4) : class_tab[(n + 7) >> 4]; }
/* The kept block that best fits a large block of m bytes (mapping size): the smallest of m to
   2m, taken out of the pool; or 0. The pool's code is cold, out of the way of the hot paths
   (where the runtime's code lies moves the allocator's speed: gen_rtx.py). */
__attribute__((noinline, cold)) static size_t* pool_take(rt_hp* h, size_t m) {
    int b = -1;
    for (int i = 0; i < h->npool; i++) {
        size_t s = h->pool[i][0];
        if (s >= m && s / 2 <= m && (b < 0 || s < h->pool[b][0])) b = i;
    }
    if (b < 0) return 0;
    size_t* k = h->pool[b];
    h->pool_bytes -= k[0];
    h->npool--;
    for (int i = b; i < h->npool; i++) h->pool[i] = h->pool[i + 1];
    return k;
}
/* The large blocks, out of line: the small classes' paths in malloc and free stay straight. */
__attribute__((noinline)) static void* malloc_large(rt_hp* h, size_t need) {
    size_t m = (need + 16 + 4095) & ~(size_t)4095;
    if (m < need) return 0;
    size_t* k = pool_take(h, m);
    if (k) {
        k[1] = LARGE_MARK | h->tag << 8;
        return (char*)k + 16;       /* k[0] stays its mapping size */
    }
    char* p;
    if (m >= HUGE) {
        m = (m + HUGE - 1) & ~(HUGE - 1);
        p = sys_mmap_thp(m);
    } else
#ifdef RT_CELLS
        p = rt_mmap_keyed(m);
#else
        p = sys_mmap(m);
#endif
    if (!p) return 0;
    ((size_t*)p)[0] = m;
    ((size_t*)p)[1] = LARGE_MARK | h->tag << 8;
    return p + 16;
}
/* A freed large block goes into the pool, and the oldest kept blocks out of it (unmapped) while
   it holds more than POOL blocks or its heap's bytes. */
__attribute__((noinline, cold)) static void pool_put(rt_hp* h, size_t* k) {
    size_t cap = h == &rt_mheap ? POOL_MAIN : KEEP;
    while (h->npool == POOL || (h->npool && h->pool_bytes + k[0] > cap)) {
        size_t* o = h->pool[0];
        h->pool_bytes -= o[0];
        h->npool--;
        for (int i = 0; i < h->npool; i++) h->pool[i] = h->pool[i + 1];
#ifdef RT_CELLS
        rt_munmap_keyed(o, o[0]);
#else
        SYS(S_MUNMAP, o, o[0], 0);
#endif
    }
    h->pool[h->npool++] = k;
    h->pool_bytes += k[0];
}
/* A block over KEEP is unmapped at once. */
__attribute__((noinline)) static void free_large(rt_hp* h, size_t* k) {
    if (k[0] <= KEEP) pool_put(h, k);
    else
#ifdef RT_CELLS
        rt_munmap_keyed(k, k[0]);
#else
        SYS(S_MUNMAP, k, k[0], 0);
#endif
}
/* Unmap a heap's kept large blocks (the idle trim). */
static void pool_release(rt_hp* h) {
    while (h->npool) {
        size_t* o = h->pool[--h->npool];
#ifdef RT_CELLS
        rt_munmap_keyed(o, o[0]);
#else
        SYS(S_MUNMAP, o, o[0], 0);
#endif
    }
    h->pool_bytes = 0;
}
/* The main thread's paths test one word (rt_par_span: 0 until the pool starts) and then work on
   rt_mheap at fixed addresses, as before there were workers. A block popped from the main thread's
   lists keeps its header: a stale worker tag in it matches no worker's tag again. */
static inline void class_link(rt_hp* h, rt_chunk* ch, int c) {
    rt_chunk* old = h->class_head[c];
    ch->class_next[c] = old;
    ch->class_prev[c] = 0;
    if (old) old->class_prev[c] = ch;
    h->class_head[c] = ch;
}
static inline void class_unlink(rt_hp* h, rt_chunk* ch, int c) {
    rt_chunk* nx = ch->class_next[c], * pv = ch->class_prev[c];
    if (pv) pv->class_next[c] = nx; else h->class_head[c] = nx;
    if (nx) nx->class_prev[c] = pv;
    ch->class_next[c] = 0;
    ch->class_prev[c] = 0;
}
/* The main thread's paths test one word (rt_par_span: 0 until the pool starts) and then work on
   rt_mheap at fixed addresses, as before there were workers. A block popped from the main thread's
   lists keeps its header: a stale worker tag in it matches no worker's tag again. */
static inline __attribute__((always_inline)) void* malloc_h(rt_hp* h, size_t n, bool tagit) {
    size_t need = n ? n : 1;
    if (__builtin_expect(need > LARGE, 0)) return malloc_large(h, need);
    int c = class_of(need);
    void* f = h->cur_free[c];
    if (f) {
        h->cur_free[c] = *(void**)f;
        h->cur_live++;
        if (tagit) ((size_t*)f)[-1] = (size_t)c | h->tag << 8;
        return f;
    }
    rt_chunk* ch = h->class_head[c];
    if (ch) {
        void* f = ch->free_list[c];
        ch->free_list[c] = *(void**)f;
        if (!ch->free_list[c]) class_unlink(h, ch, c);
        ch->live++;
        if (tagit) ((size_t*)f)[-1] = (size_t)c | h->tag << 8;
        return f;
    }
    f = h->legacy[c];
    if (f) {
        h->legacy[c] = *(void**)f;
        if (tagit) ((size_t*)f)[-1] = (size_t)c | h->tag << 8;
        return f;
    }
    size_t bs = class_size[c] + 8;
    if ((!h->cur || h->cur->left < bs) && !heap_chunk(h)) return 0;
    rt_chunk* cur = h->cur;
    char* b = cur->at;
    cur->at += bs;
    cur->left -= bs;
    ((size_t*)b)[0] = tagit ? (size_t)c | h->tag << 8 : (size_t)c;     /* the main thread's tag is 0 */
    h->cur_live++;
    return b + 8;
}
/* malloc's one test, as before there were workers: rt_heap_slow is set until the heap is set up,
   and again once a par pool has started (then a worker's malloc is its own heap's). */
static bool rt_heap_slow = true;
static bool rt_check;               /* LXL_CHECK=1 (below) */
void* malloc(size_t n);
__attribute__((noinline)) static void* malloc_slow(size_t n) {
    if (rt_par_span) return RT_HOOK(malloc)(n);       /* the pool's (worker or main thread) */
    heap_init();                                      /* the first malloc, before any pool */
    rt_heap_slow = false;
    rt_mheap.inline_ok = !rt_check;
    return malloc(n);
}
void* malloc(size_t n) {
    if (__builtin_expect(rt_heap_slow, 0)) return malloc_slow(n);
    return malloc_h(&rt_mheap, n, false);
}
static size_t block_size(void* p) {
    size_t h = ((size_t*)p)[-1] & 0xff;
    if (h == ALIGNED_MARK) {
        size_t* base = ((size_t**)p)[-2];
        return base[0] - (size_t)((char*)p - (char*)base);
    }
    return h < NCLASS ? class_size[h] : ((size_t*)p)[-2] - 16;
}
static inline __attribute__((always_inline)) void free_h(rt_hp* hp, void* p) {
    size_t h = ((size_t*)p)[-1];
    int c = (int)(h & 0xff);
    if (__builtin_expect(c >= NCLASS, 0)) {
        if (c == ALIGNED_MARK) {
            size_t* base = ((size_t**)p)[-2];
#ifdef RT_CELLS
            rt_munmap_keyed(base, base[0]);
#else
            SYS(S_MUNMAP, base, base[0], 0);
#endif
            return;
        }
        free_large(hp, (size_t*)((char*)p - 16));
        return;
    }
    rt_chunk* ch = (rt_chunk*)((uintptr_t)p & ~(CHUNK - 1));
    if (__builtin_expect(ch == hp->cur, 1)) {            /* the common case: the chunk being carved */
        *(void**)p = hp->cur_free[c];
        hp->cur_free[c] = p;
        hp->cur_live--;
        return;
    }
    if (__builtin_expect(ch->owner != hp, 0)) {         /* a block whose chunk another heap owns: return it lock-free */
        rt_hp* ow = ch->owner;
        void* old = __atomic_load_n(&ow->remote_free, __ATOMIC_RELAXED);
        do {
            *(void**)p = old;
        } while (!__atomic_compare_exchange_n(&ow->remote_free, &old, p, true, __ATOMIC_RELEASE, __ATOMIC_RELAXED));
        return;
    }
    bool was_empty = ch->free_list[c] == 0;
    *(void**)p = ch->free_list[c];
    ch->free_list[c] = p;
    if (was_empty) class_link(hp, ch, c);
    ch->live--;
    if (ch->live == 0) chunk_queue(hp, ch);
}
__attribute__((noinline)) static void heap_drain_remote(rt_hp* h) {
    void* list = __atomic_exchange_n(&h->remote_free, 0, __ATOMIC_ACQUIRE);
    while (list) {
        void* nx = *(void**)list;
        free_h(h, list);
        list = nx;
    }
}
/* free's one test, as before there were workers: a header word at or above NCLASS is a large
   block, or a block with a worker's tag (a worker's own, or one that came to the main thread with
   par.map's results). Only untagged blocks of the main thread take the short path. */
__attribute__((noinline)) static void free_slow(void* p, size_t h) {
    if ((h & 0xff) == ALIGNED_MARK) {
        size_t* base = ((size_t**)p)[-2];
#ifdef RT_CELLS
        rt_munmap_keyed(base, base[0]);
#else
        SYS(S_MUNMAP, base, base[0], 0);
#endif
        return;
    }
    if (rt_par_span) { RT_HOOK(free)(p, h); return; }   /* the pool's (worker or main thread) */
    free_large(&rt_mheap, (size_t*)((char*)p - 16));
}
static inline __attribute__((always_inline)) void free_fast(void* p) {
    if (!p) return;
    size_t h = ((size_t*)p)[-1];
    if (__builtin_expect(h >= NCLASS, 0)) { free_slow(p, h); return; }
    free_h(&rt_mheap, p);
}
void free(void* p) { free_fast(p); }
void* realloc(void* p, size_t n) {
    if (!p) return malloc(n);
    size_t have = block_size(p);
    if (n <= have) return p;
    if ((((size_t*)p)[-1] & 0xff) == LARGE_MARK) {     /* a large block grows by moving its pages, not its bytes */
        size_t* k = (size_t*)((char*)p - 16);
        size_t m = (n + 16 + 4095) & ~(size_t)4095;
        if (m < n) return 0;
        rt_hp* h = rt_hp_me();
        size_t* q = pool_take(h, m);        /* a kept block: a copy, but no fresh pages to fault */
        if (q) {
            memcpy(q + 1, k + 1, have + 8);     /* the header word (its owner's tag) and the bytes */
            free_large(h, k);
            return q + 2;
        }
#ifdef RT_CELLS
        i64 r = rt_mremap_keyed(k, k[0], m);                         /* keeps the key */
#else
        i64 r = sys6(S_MREMAP, (i64)k, (i64)k[0], (i64)m, 1, 0, 0);    /* MREMAP_MAYMOVE */
#endif
        if (r < 0 && r > -4096) return 0;
        ((size_t*)r)[0] = m;
        return (char*)r + 16;
    }
    void* q = malloc(n);
    if (!q) return 0;
    memcpy(q, p, have);
    free(p);
    return q;
}

/* ---- process state, output, traps */

#ifndef RT_CELLS
static int64_t rt_live;             /* live objects, counted only when rt_check */
#endif
static bool rt_check;               /* LXL_CHECK=1: a leak at exit stops the program (exit 5) */
static int rt_argc;
static char** rt_argv;
static char** rt_environ;           /* the initial environment, or the copy setenv made */
#ifndef RT_CELLS
static char rt_obuf[1 << 16];
static size_t rt_olen;
#endif

static void write_all(int fd, const char* p, size_t n) {
    while (n > 0) {
        i64 w = SYS(S_WRITE, fd, p, n);
        if (w <= 0) return;
        p += w;
        n -= (size_t)w;
    }
}

#ifndef RT_CELLS
static int rt_oerr;                 /* the first failed write of rt_obuf (lxllib_flush_out) */
#endif
void rt_flush(void) {
    if (__builtin_expect(rt_par_span != 0, 0) && rt_wme()) return;     /* the buffer is the main thread's */
    size_t off = 0;
    while (off < rt_olen) {
        i64 n = SYS(S_WRITE, 1, rt_obuf + off, rt_olen - off);
        if (n <= 0) { if (!rt_oerr) rt_oerr = n < 0 ? (int)-n : 5; break; }
        off += (size_t)n;
    }
    rt_olen = 0;
}

/* stderr text, built in one buffer and written at once (as fprintf to unbuffered stderr) */
#ifndef RT_CELLS
static char ebuf[4096];
static size_t elen;
#endif
static void eput(const char* s, size_t n) {
    for (size_t i = 0; i < n && elen < sizeof ebuf; i++) ebuf[elen++] = s[i];
}
static void eputs(const char* s) { eput(s, strlen(s)); }
static void eputd(int64_t v) {
    char b[24];
    int i = 24;
    uint64_t u = v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
    do b[--i] = (char)('0' + u % 10); while (u /= 10);
    if (v < 0) b[--i] = '-';
    eput(b + i, (size_t)(24 - i));
}
static void eflush(void) { write_all(2, ebuf, elen); elen = 0; }

/* Retire one wholly free chunk: detach its (all-free) lists, MADV_DONTNEED it, and keep it for
   reuse. O(NCLASS), no scan of the blocks. Returns 1 if it took a chunk off the queue, 0 when the
   queue is empty. */
int64_t lxllib_heaptrim(void) {
    rt_chunk* ch = rt_mheap.queue;
    if (!ch) return 0;
    rt_mheap.queue = ch->qnext;
    rt_mheap.queued--;
    ch->qnext = 0;
    if (ch->live != 0 || ch == rt_mheap.cur) { ch->queued = 0; return 1; }
    for (int c = 0; c < NCLASS; c++)
        if (ch->free_list[c]) class_unlink(&rt_mheap, ch, c);
    if (hp_nfree < HP_FREE) {
        SYS(S_MADVISE, (char*)ch, CHUNK, 4);        /* MADV_DONTNEED: nothing written to it after */
        hp_free[hp_nfree++] = ch;
    } else
#ifdef RT_CELLS
        rt_munmap_keyed((char*)ch, CHUNK);
#else
        SYS(S_MUNMAP, (char*)ch, CHUNK, 0);
#endif
    return 1;
}

__attribute__((noreturn)) void rt_trap(int code, const char* msg, const char* where) {
#ifdef RT_CELLS
    if (RTC()->id != 0) rt_cell_contain(code, msg, where);
#endif
    if (__builtin_expect(rt_par_span != 0, 0)) { rt_wctx* w = rt_wme(); if (w) RT_HOOK(trap)(w, code, msg, "", 0, where); }
    rt_flush();
    eputs("Lexell: "); eputs(msg); eputs(" at "); eputs(where); eputs("\n");
    eflush();
    rt_quit(code);
}
#ifdef RT_CELLS
/* Cell-build refusals (design/cells.md 5, 10.3): exit 15, a CellFault.Panicked in a worker Cell.
   Process-wide state (fork, environment, working directory, task.workers) closes when the first
   Cell starts; Cell 0's signal and user-database state is never a worker Cell's to touch. */
static inline bool rt_cell_after_spawn(void) {
    return __atomic_load_n(&rt_cell_spawned, __ATOMIC_ACQUIRE) != 0;
}
static inline void rt_cell_refuse_after_spawn(const char* msg, const char* where) {
    if (__builtin_expect(rt_cell_after_spawn(), 0)) rt_trap(15, msg, where);
}
static inline void rt_cell_refuse_worker(const char* msg, const char* where) {
    if (__builtin_expect(RTC()->id != 0, 0)) rt_trap(15, msg, where);
}
#endif
__attribute__((noreturn, cold)) void rt_trap_fl(int code, const char* msg, uint32_t fl, const char* const* files) {
    const char* f = files[fl >> 18];
    uint32_t ln = fl & 0x3ffffu;
    char buf[512];
    size_t i = 0;
    while (f[i] && i < sizeof(buf) - 16) { buf[i] = f[i]; i++; }
    buf[i++] = ':';
    char tmp[16];
    int n = 0;
    do { tmp[n++] = (char)('0' + (ln % 10)); ln /= 10; } while (ln);
    while (n > 0) buf[i++] = tmp[--n];
    buf[i] = 0;
    rt_trap(code, msg, buf);
}
/* A trap about a Shared.with that is open: "Lexell: <msg> (the with at <with>) at <where>". */
__attribute__((noreturn)) static void rt_trap_with(int code, const char* msg, const char* with, const char* where) {
#ifdef RT_CELLS
    if (RTC()->id != 0) rt_cell_contain_with(code, msg, with, where);
#endif
    rt_flush();
    eputs("Lexell: "); eputs(msg); eputs(" (the with at "); eputs(with); eputs(") at "); eputs(where); eputs("\n");
    eflush();
    rt_quit(code);
}

/* Not zeroed: every caller stores each byte it later reads. A par worker counts its own objects,
   and gives the count to its job (design/parallel.md 2.4): rt_live is the main thread's. */
__attribute__((noinline, cold)) static void rt_live_add(int64_t d) {
    rt_wctx* w = rt_wme();
    if (w) w->live += d; else rt_live += d;
}
void* rt_alloc(size_t n) {
    void* p = malloc(n ? n : 1);
    if (!p) rt_trap(2, "out of memory", "runtime");
    if (rt_check) rt_live_add(1);
    return p;
}
/* Generated code's inline rt_alloc when the free list is empty (x64gen memInline): rt_alloc with
   malloc's paths inline, one call for a fresh block. rt_alloc itself stays as it was: inlining
   malloc into it changed how gcc laid out the allocator (jq +2% cycles at fewer instructions). */
__attribute__((noinline)) void* rt_alloc_miss(size_t n) {
    size_t need = n ? n : 1;
    void* p = __builtin_expect(rt_heap_slow, 0) ? malloc_slow(need) : malloc_h(&rt_mheap, need, false);
    if (!p) rt_trap(2, "out of memory", "runtime");
    if (rt_check) rt_live_add(1);
    return p;
}
/* Size-class allocation thunks for dynamically linked binaries (x64gen inlineRt): leaf fast
   path on rt_mheap.cur_free[c], tail-calling rt_alloc_miss on miss or when inline_ok is 0. */
static inline __attribute__((always_inline)) void* rt_alloc_c(int c) {
    if (__builtin_expect(rt_mheap.inline_ok, 1)) {
        void* f = rt_mheap.cur_free[c];
        if (__builtin_expect(f != 0, 1)) {
            rt_mheap.cur_free[c] = *(void**)f;
            rt_mheap.cur_live++;
            return f;
        }
    }
    return rt_alloc_miss((size_t)c * 16 + 8);
}
void* rt_alloc_c0(void) { return rt_alloc_c(0); }
void* rt_alloc_c1(void) { return rt_alloc_c(1); }
void* rt_alloc_c2(void) { return rt_alloc_c(2); }
void* rt_alloc_c3(void) { return rt_alloc_c(3); }
void* rt_alloc_c4(void) { return rt_alloc_c(4); }
void* rt_alloc_c5(void) { return rt_alloc_c(5); }
void* rt_alloc_c6(void) { return rt_alloc_c(6); }
void* rt_alloc_c7(void) { return rt_alloc_c(7); }

void rt_free(void* p) { free_fast(p); if (rt_check) rt_live_add(-1); }

/* Drop actions: drop glue pushes the parts of a value instead of recursing (SPEC 9.4). The
   stack is the current task's (rt_switch swaps it), or a par worker's own. */
#ifndef RT_CELLS
static rt_dact* rt_ds;
static int64_t rt_dn, rt_dcap;
#endif
static void rt_dgrow(rt_dact** ds, int64_t* cap) {
    *cap = *cap ? *cap * 2 : 256;
    *ds = realloc(*ds, (size_t)*cap * sizeof **ds);
    if (!*ds) rt_trap(2, "out of memory", "runtime");
}
#ifndef RT_CELLS
/* A par worker's stack outlives its jobs, so it is a mapping of its own, not a block of its heap
   (whose blocks belong to one job). */
__attribute__((noinline)) static void rt_wdgrow(rt_wctx* w) {
    int64_t cap = w->dcap ? w->dcap * 2 : 4096;
    rt_dact* d = sys_mmap((size_t)cap * sizeof *d);
    if (!d) rt_trap(2, "out of memory", "runtime");
    if (w->ds) {
        memcpy(d, w->ds, (size_t)w->dn * sizeof *d);
        SYS(S_MUNMAP, w->ds, (size_t)w->dcap * sizeof *d, 0);
    }
    w->ds = d;
    w->dcap = cap;
}
__attribute__((noinline)) static void rt_dpush_w(rt_dfn f, void* p) {
    rt_wctx* w = rt_wme();
    if (!w) {
        if (rt_dn == rt_dcap) rt_dgrow(&rt_ds, &rt_dcap);
        rt_ds[rt_dn].f = f; rt_ds[rt_dn++].p = p;
        return;
    }
    if (w->dn == w->dcap) rt_wdgrow(w);
    w->ds[w->dn].f = f; w->ds[w->dn++].p = p;
}
__attribute__((noinline)) static void rt_drun_w(rt_dfn f, void* p) {
    rt_wctx* w = rt_wme();
    int64_t* dn = w ? &w->dn : &rt_dn;
    int64_t base = *dn;
    f(p);
    while (*dn > base) { rt_dact a = (w ? w->ds : rt_ds)[--*dn]; a.f(a.p); }
}
#endif
void rt_dpush(rt_dfn f, void* p) {
#ifndef RT_CELLS
    if (__builtin_expect(rt_par_span != 0, 0)) { rt_dpush_w(f, p); return; }
#endif
    if (rt_dn == rt_dcap) rt_dgrow(&rt_ds, &rt_dcap);
    rt_ds[rt_dn].f = f; rt_ds[rt_dn++].p = p;
}
void rt_drun(rt_dfn f, void* p) {
#ifndef RT_CELLS
    if (__builtin_expect(rt_par_span != 0, 0)) { rt_drun_w(f, p); return; }
#endif
    int64_t base = rt_dn;
    f(p);
    while (rt_dn > base) { rt_dact a = rt_ds[--rt_dn]; a.f(a.p); }
}
void rt_free_act(void* p) { rt_free(p); }
void rt_ddefer(rt_dfn f, void* p, size_t n) {
    void* q = rt_alloc(n);
    memcpy(q, p, n);
    rt_dpush(rt_free_act, q);
    rt_dpush(f, q);
}

/* ---- environment */

char* getenv(const char* name) {
    if (rt_n_libc[1]) return ((char* (*)(const char*))rt_n_libc[1])(name);
    size_t n = strlen(name);
    if (!rt_environ) return 0;
    for (char** e = rt_environ; *e; e++)
        if (str_eqn(*e, name, n) && (*e)[n] == '=') return *e + n + 1;
    return 0;
}

/* The environment a child inherits: libc's in a dynamically linked program, else the runtime's. */
static char** rt_env_now(void) { return rt_n_libc[6] ? *(char***)rt_n_libc[6] : rt_environ; }

#ifdef RT_CELLS
/* The static cell build keeps its environment in key-0 memory, never on Cell 0's keyed heap: a
   worker Cell's PKRU denies Cell 0's key, so an entry or list malloc'd there faults when a worker
   calls getenv (or the runtime reads an LXL_* variable). The whole environment is rebuilt into one
   raw key-0 mmap on each setenv/unsetenv (both refused after the first spawn, so only Cell 0 writes
   it before any worker exists and getenv needs no lock); the old mapping is unmapped whole, so
   repeated mutations leak neither strings nor the pointer array. A dynamically linked program
   has libc's environment (getenv and the setenv/unsetenv hooks in rt_n_libc) and never builds
   this snapshot. */
static char* rt_env_map;            /* the key-0 mapping holding rt_environ, or 0 for the initial stack */
static size_t rt_env_map_len;       /* its page-rounded length */

/* Drop entries named drop_name (when non-null) and append set_name=set_value (when non-null)
   into a fresh key-0 mmap. Returns 0, or -1 with errno 12 leaving the old environment intact. */
static int rt_env_rebuild(const char* drop_name, const char* set_name, const char* set_value) {
    size_t n = 0;
    if (rt_environ) while (rt_environ[n]) n++;
    size_t dl = drop_name ? strlen(drop_name) : 0;
    size_t nl = set_name ? strlen(set_name) : 0;
    size_t vl = set_value ? strlen(set_value) : 0;
    size_t cnt = 0, bytes = 0;
    int changed = set_name != 0;
    for (size_t i = 0; i < n; i++) {
        const char* s = rt_environ[i];
        if (drop_name && str_eqn(s, drop_name, dl) && s[dl] == '=') { changed = 1; continue; }
        cnt++;
        bytes += strlen(s) + 1;
    }
    if (!changed) return 0;
    if (set_name) {
        if (nl > ~(size_t)0 - vl - 2) { rt_errno = 12; return -1; }
        cnt++;
        bytes += nl + vl + 2;
    }
    if (cnt > ~(size_t)0 / sizeof(char*) - 1) { rt_errno = 12; return -1; }
    size_t arr = (cnt + 1) * sizeof(char*);
    if (bytes > ~(size_t)0 - arr) { rt_errno = 12; return -1; }
    size_t maplen = rt_cm_page_up(arr + bytes);
    if (!maplen) { rt_errno = 12; return -1; }
    char* p = (char*)sys_mmap(maplen);
    if (!p) { rt_errno = 12; return -1; }
    char** ep = (char**)p;
    char* w = p + arr;
    size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        const char* s = rt_environ[i];
        if (drop_name && str_eqn(s, drop_name, dl) && s[dl] == '=') continue;
        size_t sl = strlen(s);
        memcpy(w, s, sl + 1);
        ep[k++] = w;
        w += sl + 1;
    }
    if (set_name) {
        memcpy(w, set_name, nl);
        w[nl] = '=';
        memcpy(w + nl + 1, set_value, vl);
        w[nl + 1 + vl] = 0;
        ep[k++] = w;
    }
    ep[k] = 0;
    char* old = rt_env_map;
    size_t oldlen = rt_env_map_len;
    rt_environ = ep;
    rt_env_map = p;
    rt_env_map_len = maplen;
    if (old) SYS(S_MUNMAP, old, oldlen, 0);
    return 0;
}
#else
static int env_owned;           /* rt_environ is a malloc'd copy */
static void env_own(void) {
    if (env_owned) return;
    size_t n = 0;
    if (rt_environ) while (rt_environ[n]) n++;
    char** e = malloc((n + 1) * sizeof *e);
    if (!e) rt_trap(2, "out of memory", "runtime");
    for (size_t i = 0; i < n; i++) e[i] = rt_environ[i];
    e[n] = 0;
    rt_environ = e;
    env_owned = 1;
}
#endif
static int env_name_ok(const char* name) {
    if (!name || !*name) return 0;
    for (const char* p = name; *p; p++)
        if (*p == '=') return 0;
    return 1;
}
int unsetenv(const char* name) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("unsetenv after the first Cell spawn (the environment is process-wide)", "runtime");
    if (rt_n_libc[9]) return ((int (*)(const char*))rt_n_libc[9])(name);
#endif
    if (!env_name_ok(name)) { rt_errno = 22; return -1; }
#ifdef RT_CELLS
    return rt_env_rebuild(name, 0, 0);
#else
    env_own();
    size_t n = strlen(name), j = 0;
    for (size_t i = 0; rt_environ[i]; i++)
        if (!(str_eqn(rt_environ[i], name, n) && rt_environ[i][n] == '=')) rt_environ[j++] = rt_environ[i];
    rt_environ[j] = 0;
    return 0;
#endif
}
int setenv(const char* name, const char* value, int overwrite) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("setenv after the first Cell spawn (the environment is process-wide)", "runtime");
    if (rt_n_libc[8]) return ((int (*)(const char*, const char*, int))rt_n_libc[8])(name, value, overwrite);
#endif
    if (!env_name_ok(name)) { rt_errno = 22; return -1; }
    if (getenv(name) && !overwrite) return 0;
#ifdef RT_CELLS
    return rt_env_rebuild(name, name, value);
#else
    unsetenv(name);
    size_t n = strlen(name), m = strlen(value), k = 0;
    char* s = malloc(n + m + 2);
    if (!s) { rt_errno = 12; return -1; }
    memcpy(s, name, n); s[n] = '='; memcpy(s + n + 1, value, m + 1);
    while (rt_environ[k]) k++;
    char** e = realloc(rt_environ, (k + 2) * sizeof *e);
    if (!e) { rt_errno = 12; return -1; }
    e[k] = s; e[k + 1] = 0;
    rt_environ = e;
    return 0;
#endif
}

/* ---- the clock through the vDSO
   The kernel maps a small shared library into every process, the vDSO, whose clock_gettime
   reads the clock in user space (about 20 ns against 250 for the system call). rt_init finds
   it from the auxiliary vector (AT_SYSINFO_EHDR, after the environment on the initial stack),
   reads its dynamic symbol table and looks up __vdso_clock_gettime of version LINUX_2.6, as
   the kernel's tools/testing/selftests/vDSO/parse_vdso.c does. Anything unexpected (no vDSO,
   as with vdso=0; not a 64-bit x86-64 ELF; no dynamic table; the symbol missing; a first call
   that fails) leaves rt_vdso_cg zero, and every read is the system call; LXL_NO_VDSO=1 forces
   that. The vDSO function follows the SysV ABI and needs a few dozen bytes of stack, also on a
   task's stack (entered 16-byte aligned, as every C function). */
typedef struct { i64 s, ns; } rt_ts;
static int (*rt_vdso_cg)(int, rt_ts*);

typedef struct { unsigned char ident[16]; uint16_t type, machine; uint32_t version; u64 entry, phoff, shoff;
                 uint32_t flags; uint16_t ehsize, phentsize, phnum, shentsize, shnum, shstrndx; } rt_ehdr;
typedef struct { uint32_t type, flags; u64 offset, vaddr, paddr, filesz, memsz, align; } rt_phdr;
typedef struct { i64 tag; u64 val; } rt_dyn;
typedef struct { uint32_t name; unsigned char info, other; uint16_t shndx; u64 value, size; } rt_esym;
typedef struct { uint16_t version, flags, ndx, cnt; uint32_t hash, aux, next; } rt_verdef;

static bool rt_vdso_eq(const char* a, const char* b) {
    while (*a && *a == *b) { a++; b++; }
    return *a == *b;
}
static void* rt_vdso_sym(const char* base, const char* name, const char* ver) {
    const rt_ehdr* e = (const rt_ehdr*)base;
    if (e->ident[0] != 0x7f || e->ident[1] != 'E' || e->ident[2] != 'L' || e->ident[3] != 'F' ||
        e->ident[4] != 2 || e->ident[5] != 1 || e->machine != 62 || e->phentsize != sizeof(rt_phdr))
        return 0;
    const rt_phdr* ph = (const rt_phdr*)(base + e->phoff);
    const rt_dyn* dyn = 0;
    const char* bias = 0;
    bool load = false;
    for (int i = 0; i < e->phnum; i++) {
        if (ph[i].type == 1 && !load) { bias = base + ph[i].offset - ph[i].vaddr; load = true; }   /* PT_LOAD */
        else if (ph[i].type == 2) dyn = (const rt_dyn*)(base + ph[i].offset);                    /* PT_DYNAMIC */
    }
    if (!load || !dyn) return 0;
    const uint32_t *hash = 0, *gnu = 0;
    const rt_esym* syms = 0;
    const char* strs = 0;
    const uint16_t* versym = 0;
    const rt_verdef* verdef = 0;
    for (; dyn->tag != 0; dyn++) {
        const char* p = bias + dyn->val;
        switch (dyn->tag) {
        case 4: hash = (const uint32_t*)p; break;                 /* DT_HASH */
        case 0x6ffffef5: gnu = (const uint32_t*)p; break;         /* DT_GNU_HASH */
        case 5: strs = p; break;                                  /* DT_STRTAB */
        case 6: syms = (const rt_esym*)p; break;                  /* DT_SYMTAB */
        case 0x6ffffff0: versym = (const uint16_t*)p; break;      /* DT_VERSYM */
        case 0x6ffffffc: verdef = (const rt_verdef*)p; break;     /* DT_VERDEF */
        }
    }
    if (!syms || !strs || (!hash && !gnu)) return 0;
    uint32_t n;
    if (hash) n = hash[1];                                        /* nchain: the symbol count */
    else {                                                        /* past the last chain's end */
        uint32_t nb = gnu[0], off = gnu[1], top = 0;
        const uint32_t* bk = (const uint32_t*)((const u64*)(gnu + 4) + gnu[2]);
        for (uint32_t i = 0; i < nb; i++) if (bk[i] > top) top = bk[i];
        if (top < off) n = off;
        else {
            while (!(bk[nb + top - off] & 1)) top++;
            n = top + 1;
        }
    }
    if (n > 65536) return 0;
    for (uint32_t i = 0; i < n; i++) {
        const rt_esym* s = &syms[i];
        if ((s->info & 0xf) != 2 || ((s->info >> 4) != 1 && (s->info >> 4) != 2) || s->shndx == 0 ||
            !rt_vdso_eq(strs + s->name, name))
            continue;                                             /* a global or weak defined function */
        if (versym && verdef) {
            uint16_t want = versym[i] & 0x7fff;
            const rt_verdef* d = verdef;
            for (;;) {
                if (!(d->flags & 1) && (d->ndx & 0x7fff) == want) break;     /* not VER_FLG_BASE */
                if (!d->next) return 0;
                d = (const rt_verdef*)((const char*)d + d->next);
            }
            if (!rt_vdso_eq(strs + *(const uint32_t*)((const char*)d + d->aux), ver)) continue;
        }
        return (void*)(bias + s->value);
    }
    return 0;
}
/* The value of the auxiliary vector's entry of type t (it follows the environment on the
   initial stack), or 0 when there is none. */
static u64 rt_auxval(char** envp, u64 t) {
    while (*envp) envp++;
    for (u64* av = (u64*)(envp + 1); av[0] != 0; av += 2)            /* AT_NULL ends the vector */
        if (av[0] == t) return av[1];
    return 0;
}
static void rt_vdso_init(char** envp) {
    const char* off = getenv("LXL_NO_VDSO");
    if (off && off[0] == '1') return;
    const char* base = (const char*)rt_auxval(envp, 33);             /* AT_SYSINFO_EHDR */
    if (!base) return;
    int (*f)(int, rt_ts*) = (int (*)(int, rt_ts*))rt_vdso_sym(base, "__vdso_clock_gettime", "LINUX_2.6");
    rt_ts t;
    if (f && f(1, &t) == 0) rt_vdso_cg = f;
}
/* LXL_HASH_SEED=n: a fixed hash key instead of the per-process random one, for benchmark runs
   that must hash identically over repeated runs and in both backends. Off by default: without
   the variable, or with an empty or non-numeric value, the random key below is used. n is
   decimal; the second word is n through the splitmix64 finalizer. */
static int rt_hash_seed_env(unsigned char* k) {
    const char* s = getenv("LXL_HASH_SEED");
    if (!s || *s < '0' || *s > '9') return 0;
    u64 w0 = 0, w1;
    while (*s >= '0' && *s <= '9') { w0 = w0 * 10 + (u64)(*s - '0'); s++; }
    w1 = w0 + 0x9e3779b97f4a7c15ULL;
    w1 = (w1 ^ (w1 >> 30)) * 0xbf58476d1ce4e5b9ULL;
    w1 = (w1 ^ (w1 >> 27)) * 0x94d049bb133111ebULL;
    w1 ^= w1 >> 31;
    for (int j = 0; j < 8; j++) { k[j] = (unsigned char)(w0 >> (8 * j)); k[8 + j] = (unsigned char)(w1 >> (8 * j)); }
    return 1;
}
/* lib std's hash key (std.lxl, "keyed hashing"): the 16 random bytes the kernel gives every
   process (AT_RANDOM), which rt_init finds; std derives its key from them. Without AT_RANDOM
   (never on Linux since 2.6.29) the getrandom system call fills them. Word i, 0 or 1. */
static const unsigned char* rt_at_random;
u64 lxllib_hash_key(i64 i) {
    static unsigned char k[16];
    static bool got;
    if (!got) {
        if (!rt_hash_seed_env(k)) {
            if (rt_at_random) for (int j = 0; j < 16; j++) k[j] = rt_at_random[j];
            else SYS(S_GETRANDOM, k, 16, 0);
        }
        got = true;
    }
    u64 w = 0;
    for (int j = 7; j >= 0; j--) w = w << 8 | k[(i & 1) * 8 + j];
    return w;
}
/* lib math's bitsOf and fromBits (math.lxl): a double's IEEE 754 bits as an int and back, as they
   are in memory (math keeps its NaN rules). */
i64 lxllib_float_bits(double x) { union { double d; i64 b; } u; u.d = x; return u.b; }
double lxllib_float_from_bits(i64 b) { union { double d; i64 b; } u; u.b = b; return u.d; }
/* lib hash's crc32c (hash.lxl): the CRC32C (Castagnoli) of n bytes at p, continuing crc (0 to
   start). SSE4.2's crc32 instruction, which computes exactly this CRC, 8 bytes a step; x86-64-v3,
   which programs require, includes SSE4.2. */
uint32_t lxllib_hash_crc32c(const void* p, i64 n, uint32_t crc) {
    const unsigned char* b = (const unsigned char*)p;
    u64 c = (uint32_t)~crc;
    for (; n >= 8; b += 8, n -= 8) {
        u64 w;
        __builtin_memcpy(&w, b, 8);
        c = __builtin_ia32_crc32di(c, w);
    }
    uint32_t c32 = (uint32_t)c;
    for (; n > 0; b++, n--) c32 = __builtin_ia32_crc32qi(c32, *b);
    return ~c32;
}

/* Routed through rt_hw_caps (set once in rt_init): LXL_CPU=v3/no-shani/no-aesni disable the
   helpers too, with no lazy CPUID cache left to race or to bypass the override. */
static inline int rt_has_shani(void) { return (rt_hw_caps & RT_HW_BIT(HW_SHANI)) != 0; }

typedef int rt_v4si __attribute__((vector_size(16)));
typedef long long rt_v2di __attribute__((vector_size(16)));
typedef char rt_v16qi __attribute__((vector_size(16)));
static inline rt_v4si rt_loadu128(const void* p) { rt_v4si v; __builtin_memcpy(&v, p, 16); return v; }
static inline void rt_storeu128(void* p, rt_v4si v) { __builtin_memcpy(p, &v, 16); }

__attribute__((target("sha,sse4.1,ssse3")))
int64_t lxllib_sha256_blocks(uint32_t* state, const uint8_t* data, int64_t nblocks) {
    if (!rt_has_shani()) return 0;
    if (nblocks <= 0) return 1;
    static const uint32_t k[64] = {
        0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
        0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
        0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
        0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
        0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
        0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
        0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
        0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
        0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
        0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
        0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
        0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
        0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
        0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
        0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
        0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
    };
    const rt_v16qi shuf_mask = {3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12};
    rt_v4si s0 = rt_loadu128(state);
    rt_v4si s1 = rt_loadu128(state + 4);
    rt_v4si state0 = __builtin_shufflevector(s0, s1, 5, 4, 1, 0);
    rt_v4si state1 = __builtin_shufflevector(s0, s1, 7, 6, 3, 2);

    for (int64_t b = 0; b < nblocks; b++) {
        rt_v4si abef = state0;
        rt_v4si cdgh = state1;

        rt_v4si msg0 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data), shuf_mask);
        rt_v4si msg = msg0 + rt_loadu128(k + 0);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);

        rt_v4si msg1 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 16), shuf_mask);
        msg = msg1 + rt_loadu128(k + 4);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg0 = __builtin_ia32_sha256msg1(msg0, msg1);

        rt_v4si msg2 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 32), shuf_mask);
        msg = msg2 + rt_loadu128(k + 8);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg1 = __builtin_ia32_sha256msg1(msg1, msg2);

        rt_v4si msg3 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 48), shuf_mask);
        msg = msg3 + rt_loadu128(k + 12);
        state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
        msg = __builtin_ia32_pshufd(msg, 0x0E);
        state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
        msg0 = msg0 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg3, (rt_v2di)msg2, 32);
        msg0 = __builtin_ia32_sha256msg2(msg0, msg3);
        msg2 = __builtin_ia32_sha256msg1(msg2, msg3);

        for (int r = 16; r < 64; r += 16) {
            msg = msg0 + rt_loadu128(k + r);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg1 = msg1 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg0, (rt_v2di)msg3, 32);
            msg1 = __builtin_ia32_sha256msg2(msg1, msg0);
            msg3 = __builtin_ia32_sha256msg1(msg3, msg0);

            msg = msg1 + rt_loadu128(k + r + 4);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg2 = msg2 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg1, (rt_v2di)msg0, 32);
            msg2 = __builtin_ia32_sha256msg2(msg2, msg1);
            if (r + 16 < 64) msg0 = __builtin_ia32_sha256msg1(msg0, msg1);

            msg = msg2 + rt_loadu128(k + r + 8);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            msg3 = msg3 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg2, (rt_v2di)msg1, 32);
            msg3 = __builtin_ia32_sha256msg2(msg3, msg2);
            if (r + 16 < 64) msg1 = __builtin_ia32_sha256msg1(msg1, msg2);

            msg = msg3 + rt_loadu128(k + r + 12);
            state1 = __builtin_ia32_sha256rnds2(state1, state0, msg);
            msg = __builtin_ia32_pshufd(msg, 0x0E);
            state0 = __builtin_ia32_sha256rnds2(state0, state1, msg);
            if (r + 16 < 64) {
                msg0 = msg0 + (rt_v4si)__builtin_ia32_palignr128((rt_v2di)msg3, (rt_v2di)msg2, 32);
                msg0 = __builtin_ia32_sha256msg2(msg0, msg3);
                msg2 = __builtin_ia32_sha256msg1(msg2, msg3);
            }
        }
        state0 += abef;
        state1 += cdgh;
        data += 64;
    }

    s0 = __builtin_shufflevector(state0, state1, 3, 2, 7, 6);
    s1 = __builtin_shufflevector(state0, state1, 1, 0, 5, 4);
    rt_storeu128(state, s0);
    rt_storeu128(state + 4, s1);
    return 1;
}

__attribute__((target("sha,sse4.1,ssse3")))
int64_t lxllib_sha1_blocks(uint32_t* state, const uint8_t* data, int64_t nblocks) {
    if (!rt_has_shani()) return 0;
    if (nblocks <= 0) return 1;
    const rt_v16qi shuf_mask = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v4si abcd = __builtin_ia32_pshufd(rt_loadu128(state), 0x1B);
    rt_v4si e0 = {0, 0, 0, (int)state[4]};

    for (int64_t b = 0; b < nblocks; b++) {
        rt_v4si abcd_save = abcd;
        rt_v4si e0_save = e0;

        rt_v4si msg0 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data), shuf_mask);
        rt_v4si e1 = e0 + msg0;
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);

        rt_v4si msg1 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 16), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg1);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg0 = __builtin_ia32_sha1msg1(msg0, msg1);

        rt_v4si msg2 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 32), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg2);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg0 ^= msg2;
        msg1 = __builtin_ia32_sha1msg1(msg1, msg2);

        rt_v4si msg3 = (rt_v4si)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + 48), shuf_mask);
        e1 = __builtin_ia32_sha1nexte(e0, msg3);
        e0 = abcd;
        msg0 = __builtin_ia32_sha1msg2(msg0, msg3);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 0);
        msg1 ^= msg3;
        msg2 = __builtin_ia32_sha1msg1(msg2, msg3);

        #define RT_S1_ROUND(fn, mA, mB, mC, mD) \
            e1 = __builtin_ia32_sha1nexte(e0, mA); \
            e0 = abcd; \
            mB = __builtin_ia32_sha1msg2(mB, mA); \
            abcd = __builtin_ia32_sha1rnds4(abcd, e1, fn); \
            mC ^= mA; \
            mD = __builtin_ia32_sha1msg1(mD, mA);

        RT_S1_ROUND(0, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(1, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(1, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(1, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(1, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(1, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(2, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(2, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(2, msg0, msg1, msg2, msg3)
        RT_S1_ROUND(2, msg1, msg2, msg3, msg0)
        RT_S1_ROUND(2, msg2, msg3, msg0, msg1)
        RT_S1_ROUND(3, msg3, msg0, msg1, msg2)
        RT_S1_ROUND(3, msg0, msg1, msg2, msg3)
        #undef RT_S1_ROUND

        e1 = __builtin_ia32_sha1nexte(e0, msg1);
        e0 = abcd;
        msg2 = __builtin_ia32_sha1msg2(msg2, msg1);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);
        msg3 ^= msg1;

        e1 = __builtin_ia32_sha1nexte(e0, msg2);
        e0 = abcd;
        msg3 = __builtin_ia32_sha1msg2(msg3, msg2);
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);

        e1 = __builtin_ia32_sha1nexte(e0, msg3);
        e0 = abcd;
        abcd = __builtin_ia32_sha1rnds4(abcd, e1, 3);

        e0 = __builtin_ia32_sha1nexte(e0, e0_save);
        abcd += abcd_save;
        data += 64;
    }

    rt_storeu128(state, __builtin_ia32_pshufd(abcd, 0x1B));
    state[4] = (uint32_t)e0[3];
    return 1;
}

/* AVX-512 8-way SHA-384/SHA-512 for 8 equal-length chunks (design/hw-accel.md 3,
   Track C): each zmm lane hashes one independent chunk at the same block index, so
   the compression rounds and the padding block run in lockstep across lanes.  Gated
   on HW_AVX512; returns 0 (and changes nothing) without it so callers use the
   scalar sha512Block path, bit for bit. */
typedef unsigned long long rt_v8u64 __attribute__((vector_size(64)));
typedef char rt_v64qi __attribute__((vector_size(64)));
typedef unsigned char rt_v64u8 __attribute__((vector_size(64)));

#define RT_S512_TGT "avx512f,avx512bw,avx512vl"
__attribute__((target(RT_S512_TGT)))
static inline rt_v8u64 rt_s512_loadu(const void* p) { rt_v8u64 v; __builtin_memcpy(&v, p, 64); return v; }
__attribute__((target(RT_S512_TGT)))
static inline rt_v8u64 rt_s512_bcast(uint64_t x) { return (rt_v8u64){x, x, x, x, x, x, x, x}; }
__attribute__((target(RT_S512_TGT)))
static inline rt_v8u64 rt_s512_rotr(rt_v8u64 x, int n) { return (x >> n) | (x << (64 - n)); }
__attribute__((target(RT_S512_TGT)))
static inline rt_v8u64 rt_s512_bswap(rt_v8u64 x) {
    const rt_v64u8 m = {
        7, 6, 5, 4, 3, 2, 1, 0, 15, 14, 13, 12, 11, 10, 9, 8,
        23, 22, 21, 20, 19, 18, 17, 16, 31, 30, 29, 28, 27, 26, 25, 24,
        39, 38, 37, 36, 35, 34, 33, 32, 47, 46, 45, 44, 43, 42, 41, 40,
        55, 54, 53, 52, 51, 50, 49, 48, 63, 62, 61, 60, 59, 58, 57, 56
    };
    return (rt_v8u64)__builtin_shuffle((rt_v64u8)x, m);
}

/* 8x8 transpose of qwords: out[w][lane] = in[lane][w]. */
#define RT_S512_T8(r0,r1,r2,r3,r4,r5,r6,r7,o0,o1,o2,o3,o4,o5,o6,o7) do { \
    const rt_v8u64 iu1 = {0, 8, 2, 10, 4, 12, 6, 14}; \
    const rt_v8u64 iu2 = {1, 9, 3, 11, 5, 13, 7, 15}; \
    const rt_v8u64 ic0 = {0, 1, 8, 9, 2, 3, 10, 11}; \
    const rt_v8u64 ic1 = {4, 5, 12, 13, 6, 7, 14, 15}; \
    const rt_v8u64 ij0 = {0, 1, 2, 3, 8, 9, 10, 11}; \
    const rt_v8u64 ij1 = {4, 5, 6, 7, 12, 13, 14, 15}; \
    rt_v8u64 p01 = __builtin_shuffle((r0), (r1), iu1); \
    rt_v8u64 q01 = __builtin_shuffle((r0), (r1), iu2); \
    rt_v8u64 p23 = __builtin_shuffle((r2), (r3), iu1); \
    rt_v8u64 q23 = __builtin_shuffle((r2), (r3), iu2); \
    rt_v8u64 p45 = __builtin_shuffle((r4), (r5), iu1); \
    rt_v8u64 q45 = __builtin_shuffle((r4), (r5), iu2); \
    rt_v8u64 p67 = __builtin_shuffle((r6), (r7), iu1); \
    rt_v8u64 q67 = __builtin_shuffle((r6), (r7), iu2); \
    rt_v8u64 ae0 = __builtin_shuffle(p01, p23, ic0); \
    rt_v8u64 ae1 = __builtin_shuffle(p01, p23, ic1); \
    rt_v8u64 be0 = __builtin_shuffle(p45, p67, ic0); \
    rt_v8u64 be1 = __builtin_shuffle(p45, p67, ic1); \
    rt_v8u64 ao0 = __builtin_shuffle(q01, q23, ic0); \
    rt_v8u64 ao1 = __builtin_shuffle(q01, q23, ic1); \
    rt_v8u64 bo0 = __builtin_shuffle(q45, q67, ic0); \
    rt_v8u64 bo1 = __builtin_shuffle(q45, q67, ic1); \
    (o0) = __builtin_shuffle(ae0, be0, ij0); \
    (o2) = __builtin_shuffle(ae0, be0, ij1); \
    (o4) = __builtin_shuffle(ae1, be1, ij0); \
    (o6) = __builtin_shuffle(ae1, be1, ij1); \
    (o1) = __builtin_shuffle(ao0, bo0, ij0); \
    (o3) = __builtin_shuffle(ao0, bo0, ij1); \
    (o5) = __builtin_shuffle(ao1, bo1, ij0); \
    (o7) = __builtin_shuffle(ao1, bo1, ij1); \
} while (0)

#define RT_S512_ROUND(A,B,C,D,E,F,G,H,WT,KC) do { \
    rt_v8u64 ch = ((E) & (F)) ^ (~(E) & (G)); \
    rt_v8u64 maj = (((A) & (B)) ^ ((A) & (C)) ^ ((B) & (C))); \
    rt_v8u64 s1 = rt_s512_rotr((E), 14) ^ rt_s512_rotr((E), 18) ^ rt_s512_rotr((E), 41); \
    rt_v8u64 s0 = rt_s512_rotr((A), 28) ^ rt_s512_rotr((A), 34) ^ rt_s512_rotr((A), 39); \
    rt_v8u64 t1 = (H) + s1 + ch + rt_s512_bcast(rt_s512_k[(KC)]) + (WT); \
    rt_v8u64 t2 = s0 + maj; \
    (D) = (D) + t1; \
    (H) = t1 + t2; \
} while (0)

#define RT_S512_WU(WT,WA,WB,WC) do { \
    rt_v8u64 x = (WT); \
    rt_v8u64 y = (WA); \
    x += rt_s512_rotr(y, 1) ^ rt_s512_rotr(y, 8) ^ (y >> 7); \
    x += (WB); \
    y = (WC); \
    x += rt_s512_rotr(y, 19) ^ rt_s512_rotr(y, 61) ^ (y >> 6); \
    (WT) = x; \
} while (0)

#define RT_S512_INIT_BLOCK() do { \
    RT_S512_ROUND(a,b,c,d,e,f,g,h,W0,0); \
    RT_S512_ROUND(h,a,b,c,d,e,f,g,W1,1); \
    RT_S512_ROUND(g,h,a,b,c,d,e,f,W2,2); \
    RT_S512_ROUND(f,g,h,a,b,c,d,e,W3,3); \
    RT_S512_ROUND(e,f,g,h,a,b,c,d,W4,4); \
    RT_S512_ROUND(d,e,f,g,h,a,b,c,W5,5); \
    RT_S512_ROUND(c,d,e,f,g,h,a,b,W6,6); \
    RT_S512_ROUND(b,c,d,e,f,g,h,a,W7,7); \
    RT_S512_ROUND(a,b,c,d,e,f,g,h,W8,8); \
    RT_S512_ROUND(h,a,b,c,d,e,f,g,W9,9); \
    RT_S512_ROUND(g,h,a,b,c,d,e,f,W10,10); \
    RT_S512_ROUND(f,g,h,a,b,c,d,e,W11,11); \
    RT_S512_ROUND(e,f,g,h,a,b,c,d,W12,12); \
    RT_S512_ROUND(d,e,f,g,h,a,b,c,W13,13); \
    RT_S512_ROUND(c,d,e,f,g,h,a,b,W14,14); \
    RT_S512_ROUND(b,c,d,e,f,g,h,a,W15,15); \
} while (0)

#define RT_S512_GROUP(KB) do { \
    RT_S512_WU(W0,W1,W9,W14);  RT_S512_ROUND(a,b,c,d,e,f,g,h,W0,(KB)+0); \
    RT_S512_WU(W1,W2,W10,W15); RT_S512_ROUND(h,a,b,c,d,e,f,g,W1,(KB)+1); \
    RT_S512_WU(W2,W3,W11,W0);  RT_S512_ROUND(g,h,a,b,c,d,e,f,W2,(KB)+2); \
    RT_S512_WU(W3,W4,W12,W1);  RT_S512_ROUND(f,g,h,a,b,c,d,e,W3,(KB)+3); \
    RT_S512_WU(W4,W5,W13,W2);  RT_S512_ROUND(e,f,g,h,a,b,c,d,W4,(KB)+4); \
    RT_S512_WU(W5,W6,W14,W3);  RT_S512_ROUND(d,e,f,g,h,a,b,c,W5,(KB)+5); \
    RT_S512_WU(W6,W7,W15,W4);  RT_S512_ROUND(c,d,e,f,g,h,a,b,W6,(KB)+6); \
    RT_S512_WU(W7,W8,W0,W5);   RT_S512_ROUND(b,c,d,e,f,g,h,a,W7,(KB)+7); \
    RT_S512_WU(W8,W9,W1,W6);   RT_S512_ROUND(a,b,c,d,e,f,g,h,W8,(KB)+8); \
    RT_S512_WU(W9,W10,W2,W7);  RT_S512_ROUND(h,a,b,c,d,e,f,g,W9,(KB)+9); \
    RT_S512_WU(W10,W11,W3,W8); RT_S512_ROUND(g,h,a,b,c,d,e,f,W10,(KB)+10); \
    RT_S512_WU(W11,W12,W4,W9); RT_S512_ROUND(f,g,h,a,b,c,d,e,W11,(KB)+11); \
    RT_S512_WU(W12,W13,W5,W10);RT_S512_ROUND(e,f,g,h,a,b,c,d,W12,(KB)+12); \
    RT_S512_WU(W13,W14,W6,W11);RT_S512_ROUND(d,e,f,g,h,a,b,c,W13,(KB)+13); \
    RT_S512_WU(W14,W15,W7,W12);RT_S512_ROUND(c,d,e,f,g,h,a,b,W14,(KB)+14); \
    RT_S512_WU(W15,W0,W8,W13); RT_S512_ROUND(b,c,d,e,f,g,h,a,W15,(KB)+15); \
} while (0)

#define RT_S512_COMPRESS(P0,P1,P2,P3,P4,P5,P6,P7) do { \
    rt_v8u64 sa=a, sb=b, sc=c, sd=d, se=e, sf=f, sg=g, sh=h; \
    rt_v8u64 r0 = rt_s512_bswap(rt_s512_loadu((P0))); \
    rt_v8u64 r1 = rt_s512_bswap(rt_s512_loadu((P1))); \
    rt_v8u64 r2 = rt_s512_bswap(rt_s512_loadu((P2))); \
    rt_v8u64 r3 = rt_s512_bswap(rt_s512_loadu((P3))); \
    rt_v8u64 r4 = rt_s512_bswap(rt_s512_loadu((P4))); \
    rt_v8u64 r5 = rt_s512_bswap(rt_s512_loadu((P5))); \
    rt_v8u64 r6 = rt_s512_bswap(rt_s512_loadu((P6))); \
    rt_v8u64 r7 = rt_s512_bswap(rt_s512_loadu((P7))); \
    rt_v8u64 W0,W1,W2,W3,W4,W5,W6,W7,W8,W9,W10,W11,W12,W13,W14,W15; \
    RT_S512_T8(r0,r1,r2,r3,r4,r5,r6,r7,W0,W1,W2,W3,W4,W5,W6,W7); \
    r0 = rt_s512_bswap(rt_s512_loadu((P0)+64)); r1 = rt_s512_bswap(rt_s512_loadu((P1)+64)); \
    r2 = rt_s512_bswap(rt_s512_loadu((P2)+64)); r3 = rt_s512_bswap(rt_s512_loadu((P3)+64)); \
    r4 = rt_s512_bswap(rt_s512_loadu((P4)+64)); r5 = rt_s512_bswap(rt_s512_loadu((P5)+64)); \
    r6 = rt_s512_bswap(rt_s512_loadu((P6)+64)); r7 = rt_s512_bswap(rt_s512_loadu((P7)+64)); \
    RT_S512_T8(r0,r1,r2,r3,r4,r5,r6,r7,W8,W9,W10,W11,W12,W13,W14,W15); \
    RT_S512_INIT_BLOCK(); \
    RT_S512_GROUP(16); \
    RT_S512_GROUP(32); \
    RT_S512_GROUP(48); \
    RT_S512_GROUP(64); \
    a += sa; b += sb; c += sc; d += sd; e += se; f += sf; g += sg; h += sh; \
} while (0)

__attribute__((target(RT_S512_TGT)))
int64_t lxllib_sha512_chunks8(const uint8_t* data, int64_t chunk_len, int64_t is384, uint8_t* out) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return 0;
    if (chunk_len < 0) return 0;
    static const uint64_t rt_s512_k[80] = {
        0x428a2f98d728ae22ULL, 0x7137449123ef65cdULL, 0xb5c0fbcfec4d3b2fULL, 0xe9b5dba58189dbbcULL,
        0x3956c25bf348b538ULL, 0x59f111f1b605d019ULL, 0x923f82a4af194f9bULL, 0xab1c5ed5da6d8118ULL,
        0xd807aa98a3030242ULL, 0x12835b0145706fbeULL, 0x243185be4ee4b28cULL, 0x550c7dc3d5ffb4e2ULL,
        0x72be5d74f27b896fULL, 0x80deb1fe3b1696b1ULL, 0x9bdc06a725c71235ULL, 0xc19bf174cf692694ULL,
        0xe49b69c19ef14ad2ULL, 0xefbe4786384f25e3ULL, 0x0fc19dc68b8cd5b5ULL, 0x240ca1cc77ac9c65ULL,
        0x2de92c6f592b0275ULL, 0x4a7484aa6ea6e483ULL, 0x5cb0a9dcbd41fbd4ULL, 0x76f988da831153b5ULL,
        0x983e5152ee66dfabULL, 0xa831c66d2db43210ULL, 0xb00327c898fb213fULL, 0xbf597fc7beef0ee4ULL,
        0xc6e00bf33da88fc2ULL, 0xd5a79147930aa725ULL, 0x06ca6351e003826fULL, 0x142929670a0e6e70ULL,
        0x27b70a8546d22ffcULL, 0x2e1b21385c26c926ULL, 0x4d2c6dfc5ac42aedULL, 0x53380d139d95b3dfULL,
        0x650a73548baf63deULL, 0x766a0abb3c77b2a8ULL, 0x81c2c92e47edaee6ULL, 0x92722c851482353bULL,
        0xa2bfe8a14cf10364ULL, 0xa81a664bbc423001ULL, 0xc24b8b70d0f89791ULL, 0xc76c51a30654be30ULL,
        0xd192e819d6ef5218ULL, 0xd69906245565a910ULL, 0xf40e35855771202aULL, 0x106aa07032bbd1b8ULL,
        0x19a4c116b8d2d0c8ULL, 0x1e376c085141ab53ULL, 0x2748774cdf8eeb99ULL, 0x34b0bcb5e19b48a8ULL,
        0x391c0cb3c5c95a63ULL, 0x4ed8aa4ae3418acbULL, 0x5b9cca4f7763e373ULL, 0x682e6ff3d6b2b8a3ULL,
        0x748f82ee5defb2fcULL, 0x78a5636f43172f60ULL, 0x84c87814a1f0ab72ULL, 0x8cc702081a6439ecULL,
        0x90befffa23631e28ULL, 0xa4506cebde82bde9ULL, 0xbef9a3f7b2c67915ULL, 0xc67178f2e372532bULL,
        0xca273eceea26619cULL, 0xd186b8c721c0c207ULL, 0xeada7dd6cde0eb1eULL, 0xf57d4f7fee6ed178ULL,
        0x06f067aa72176fbaULL, 0x0a637dc5a2c898a6ULL, 0x113f9804bef90daeULL, 0x1b710b35131c471bULL,
        0x28db77f523047d84ULL, 0x32caab7b40c72493ULL, 0x3c9ebe0a15c9bebcULL, 0x431d67c49c100d4cULL,
        0x4cc5d4becb3e42b6ULL, 0x597f299cfc657e2aULL, 0x5fcb6fab3ad6faecULL, 0x6c44198c4a475817ULL
    };
    /* IVs are per-lane constants: the 8 lanes are independent chunks with the same IV. */
    static const uint64_t iv512[8] = {
        0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL, 0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
        0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL, 0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
    };
    static const uint64_t iv384[8] = {
        0xcbbb9d5dc1059ed8ULL, 0x629a292a367cd507ULL, 0x9159015a3070dd17ULL, 0x152fecd8f70e5939ULL,
        0x67332667ffc00b31ULL, 0x8eb44a8768581511ULL, 0xdb0c2e0d64f98fa7ULL, 0x47b5481dbefa4fa4ULL
    };
    const uint64_t* iv = is384 ? iv384 : iv512;
    rt_v8u64 a = rt_s512_bcast(iv[0]), b = rt_s512_bcast(iv[1]);
    rt_v8u64 c = rt_s512_bcast(iv[2]), d = rt_s512_bcast(iv[3]);
    rt_v8u64 e = rt_s512_bcast(iv[4]), f = rt_s512_bcast(iv[5]);
    rt_v8u64 g = rt_s512_bcast(iv[6]), h = rt_s512_bcast(iv[7]);
    int64_t full = chunk_len / 128;
    int64_t rem = chunk_len % 128;
    int64_t total = full + (rem <= 111 ? 1 : 2);
    for (int64_t blk = 0; blk < full; blk++) {
        const uint8_t* base = data + blk * 128;
        RT_S512_COMPRESS(base + 0 * chunk_len, base + 1 * chunk_len, base + 2 * chunk_len,
                         base + 3 * chunk_len, base + 4 * chunk_len, base + 5 * chunk_len,
                         base + 6 * chunk_len, base + 7 * chunk_len);
    }
    if (total > full) {
        uint8_t pad[8][256];
        for (int i = 0; i < 8; i++) {
            __builtin_memset(pad[i], 0, 256);
            if (rem) __builtin_memcpy(pad[i], data + i * chunk_len + full * 128, (size_t)rem);
            pad[i][rem] = 0x80;
            int loff = (rem <= 111) ? 112 : 240;
            uint64_t bits = (uint64_t)chunk_len * 8ULL;
            uint64_t hi = (uint64_t)chunk_len >> 61;
            for (int k = 0; k < 8; k++) {
                pad[i][loff + k] = (uint8_t)(hi >> (56 - 8 * k));
                pad[i][loff + 8 + k] = (uint8_t)(bits >> (56 - 8 * k));
            }
        }
        RT_S512_COMPRESS(pad[0], pad[1], pad[2], pad[3], pad[4], pad[5], pad[6], pad[7]);
        if (rem > 111) {
            RT_S512_COMPRESS(pad[0] + 128, pad[1] + 128, pad[2] + 128, pad[3] + 128,
                             pad[4] + 128, pad[5] + 128, pad[6] + 128, pad[7] + 128);
        }
    }
    uint64_t st[8][8];
    __builtin_memcpy(st[0], &a, 64); __builtin_memcpy(st[1], &b, 64);
    __builtin_memcpy(st[2], &c, 64); __builtin_memcpy(st[3], &d, 64);
    __builtin_memcpy(st[4], &e, 64); __builtin_memcpy(st[5], &f, 64);
    __builtin_memcpy(st[6], &g, 64); __builtin_memcpy(st[7], &h, 64);
    int nw = is384 ? 6 : 8;
    for (int lane = 0; lane < 8; lane++) {
        uint8_t* o = out + lane * nw * 8;
        for (int w = 0; w < nw; w++) {
            uint64_t v = st[w][lane];
            for (int k = 0; k < 8; k++) o[w * 8 + k] = (uint8_t)(v >> (56 - 8 * k));
        }
    }
    return 1;
}
#undef RT_S512_COMPRESS
#undef RT_S512_GROUP
#undef RT_S512_INIT_BLOCK
#undef RT_S512_WU
#undef RT_S512_ROUND
#undef RT_S512_T8
#undef RT_S512_TGT

/* 16-wide AVX-512 ML-KEM NTT experimental helper (design/hw-accel.md 3, Track C):
   same Montgomery arithmetic and canonicalisation as nttInPlace/inverseNttInPlace,
   with 16 i32 lanes in zmm for steps >= 16 and 8-lane ymm for step 8.  Gated on
   HW_AVX512; returns 0 without it so crypto_pq keeps its AVX2/scalar path. */
typedef int rt_v16i32 __attribute__((vector_size(64)));
typedef unsigned int rt_v16u32 __attribute__((vector_size(64)));
typedef int rt_v8i32 __attribute__((vector_size(32)));
typedef unsigned int rt_v8u32 __attribute__((vector_size(32)));
#define RT_NTT_TGT "avx512f,avx512vl"
__attribute__((target(RT_NTT_TGT)))
static inline rt_v16i32 rt_ntt16_load(const int32_t* p) { rt_v16i32 v; __builtin_memcpy(&v, p, 64); return v; }
__attribute__((target(RT_NTT_TGT)))
static inline void rt_ntt16_store(int32_t* p, rt_v16i32 v) { __builtin_memcpy(p, &v, 64); }
__attribute__((target(RT_NTT_TGT)))
static inline rt_v8i32 rt_ntt8_load(const int32_t* p) { rt_v8i32 v; __builtin_memcpy(&v, p, 32); return v; }
__attribute__((target(RT_NTT_TGT)))
static inline void rt_ntt8_store(int32_t* p, rt_v8i32 v) { __builtin_memcpy(p, &v, 32); }
__attribute__((target(RT_NTT_TGT)))
static inline rt_v16i32 rt_ntt16_splat(int32_t x) { return (rt_v16i32){x,x,x,x,x,x,x,x,x,x,x,x,x,x,x,x}; }
__attribute__((target(RT_NTT_TGT)))
static inline rt_v8i32 rt_ntt8_splat(int32_t x) { return (rt_v8i32){x,x,x,x,x,x,x,x}; }
__attribute__((target(RT_NTT_TGT)))
static inline rt_v16i32 rt_ntt16_mul(rt_v16i32 a, rt_v16i32 b) {
    return (rt_v16i32)((rt_v16u32)a * (rt_v16u32)b);
}
__attribute__((target(RT_NTT_TGT)))
static inline rt_v8i32 rt_ntt8_mul(rt_v8i32 a, rt_v8i32 b) {
    return (rt_v8i32)((rt_v8u32)a * (rt_v8u32)b);
}
__attribute__((target(RT_NTT_TGT)))
static inline rt_v16i32 rt_ntt16_mont(rt_v16i32 a, rt_v16i32 z) {
    const rt_v16i32 qinv = rt_ntt16_splat(-3327);
    const rt_v16i32 q = rt_ntt16_splat(3329);
    rt_v16i32 p = rt_ntt16_mul(a, z);
    rt_v16i32 mt = rt_ntt16_mul(p, qinv);
    mt = (rt_v16i32)((rt_v16u32)mt << 16) >> 16;
    return (rt_v16i32)((rt_v16u32)(p - rt_ntt16_mul(mt, q))) >> 16;
}
__attribute__((target(RT_NTT_TGT)))
static inline rt_v8i32 rt_ntt8_mont(rt_v8i32 a, rt_v8i32 z) {
    const rt_v8i32 qinv = rt_ntt8_splat(-3327);
    const rt_v8i32 q = rt_ntt8_splat(3329);
    rt_v8i32 p = rt_ntt8_mul(a, z);
    rt_v8i32 mt = rt_ntt8_mul(p, qinv);
    mt = (rt_v8i32)((rt_v8u32)mt << 16) >> 16;
    return (rt_v8i32)((rt_v8u32)(p - rt_ntt8_mul(mt, q))) >> 16;
}
__attribute__((target(RT_NTT_TGT)))
int64_t lxllib_mlkem_ntt_avx512(int32_t* f, const int32_t* zetas, int64_t inverse) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return 0;
    const int32_t Q = 3329, QINV = -3327, BARRETT = 20159, HALF = 33554432, INV128 = 512;
    if (!inverse) {
        int k = 1;
        for (int step = 128; step >= 8; step >>= 1) {
            for (int start = 0; start < 256; start += step << 1) {
                int32_t zeta = zetas[k++];
                if (step >= 16) {
                    rt_v16i32 vz = rt_ntt16_splat(zeta);
                    for (int j = 0; j < step; j += 16) {
                        rt_v16i32 f0 = rt_ntt16_load(f + start + j);
                        rt_v16i32 f1 = rt_ntt16_load(f + start + j + step);
                        rt_v16i32 t = rt_ntt16_mont(f1, vz);
                        rt_ntt16_store(f + start + j, (rt_v16i32)((rt_v16u32)f0 + (rt_v16u32)t));
                        rt_ntt16_store(f + start + j + step, (rt_v16i32)((rt_v16u32)f0 - (rt_v16u32)t));
                    }
                } else {
                    rt_v8i32 vz = rt_ntt8_splat(zeta);
                    rt_v8i32 f0 = rt_ntt8_load(f + start);
                    rt_v8i32 f1 = rt_ntt8_load(f + start + step);
                    rt_v8i32 t = rt_ntt8_mont(f1, vz);
                    rt_ntt8_store(f + start, (rt_v8i32)((rt_v8u32)f0 + (rt_v8u32)t));
                    rt_ntt8_store(f + start + step, (rt_v8i32)((rt_v8u32)f0 - (rt_v8u32)t));
                }
            }
        }
        for (int step = 4; step >= 2; step >>= 1) {
            for (int start = 0; start < 256; start += step << 1) {
                int32_t zeta = zetas[k++];
                for (int j = 0; j < step; j++) {
                    int i0 = start + j, i1 = i0 + step;
                    uint32_t a = (uint32_t)f[i1] * (uint32_t)zeta;
                    uint32_t aq = a * (uint32_t)QINV;
                    int32_t mt = (int32_t)(int16_t)(uint16_t)aq;
                    int32_t t = ((int32_t)(a - (uint32_t)mt * (uint32_t)Q)) >> 16;
                    int32_t u = f[i0];
                    f[i0] = (int32_t)((uint32_t)u + (uint32_t)t);
                    f[i1] = (int32_t)((uint32_t)u - (uint32_t)t);
                }
            }
        }
        const rt_v16i32 vB = rt_ntt16_splat(BARRETT);
        const rt_v16i32 vHalf = rt_ntt16_splat(HALF);
        const rt_v16i32 vQ = rt_ntt16_splat(Q);
        for (int i = 0; i < 256; i += 16) {
            rt_v16i32 x = rt_ntt16_load(f + i);
            rt_v16i32 q = (rt_v16i32)((rt_v16u32)(rt_ntt16_mul(x, vB) + vHalf)) >> 26;
            rt_v16i32 r = (rt_v16i32)((rt_v16u32)x - (rt_v16u32)rt_ntt16_mul(q, vQ));
            r = (rt_v16i32)((rt_v16u32)r + ((rt_v16u32)(r >> 31) & (rt_v16u32)vQ));
            rt_v16i32 s = (rt_v16i32)((rt_v16u32)r - (rt_v16u32)vQ);
            rt_v16i32 o = (rt_v16i32)((rt_v16u32)s + ((rt_v16u32)(s >> 31) & (rt_v16u32)vQ));
            rt_ntt16_store(f + i, o);
        }
        return 1;
    }
    int k = 127;
    for (int step = 2; step <= 4; step <<= 1) {
        for (int start = 0; start < 256; start += step << 1) {
            int32_t zeta = zetas[k--];
            for (int j = 0; j < step; j++) {
                int i0 = start + j, i1 = i0 + step;
                int32_t u = f[i0], v = f[i1];
                f[i0] = (int32_t)((uint32_t)u + (uint32_t)v);
                uint32_t a = (uint32_t)((uint32_t)v - (uint32_t)u) * (uint32_t)zeta;
                uint32_t aq = a * (uint32_t)QINV;
                int32_t mt = (int32_t)(int16_t)(uint16_t)aq;
                f[i1] = ((int32_t)(a - (uint32_t)mt * (uint32_t)Q)) >> 16;
            }
        }
    }
    for (int step = 8; step <= 128; step <<= 1) {
        for (int start = 0; start < 256; start += step << 1) {
            int32_t zeta = zetas[k--];
            if (step >= 16) {
                rt_v16i32 vz = rt_ntt16_splat(zeta);
                for (int j = 0; j < step; j += 16) {
                    rt_v16i32 u = rt_ntt16_load(f + start + j);
                    rt_v16i32 v = rt_ntt16_load(f + start + j + step);
                    rt_ntt16_store(f + start + j, (rt_v16i32)((rt_v16u32)u + (rt_v16u32)v));
                    rt_ntt16_store(f + start + j + step, rt_ntt16_mont((rt_v16i32)((rt_v16u32)v - (rt_v16u32)u), vz));
                }
            } else {
                rt_v8i32 vz = rt_ntt8_splat(zeta);
                rt_v8i32 u = rt_ntt8_load(f + start);
                rt_v8i32 v = rt_ntt8_load(f + start + step);
                rt_ntt8_store(f + start, (rt_v8i32)((rt_v8u32)u + (rt_v8u32)v));
                rt_ntt8_store(f + start + step, rt_ntt8_mont((rt_v8i32)((rt_v8u32)v - (rt_v8u32)u), vz));
            }
        }
        if (step == 16) {
            const rt_v16i32 vB = rt_ntt16_splat(BARRETT);
            const rt_v16i32 vHalf = rt_ntt16_splat(HALF);
            const rt_v16i32 vQ = rt_ntt16_splat(Q);
            for (int i = 0; i < 256; i += 16) {
                rt_v16i32 x = rt_ntt16_load(f + i);
                rt_v16i32 q = (rt_v16i32)((rt_v16u32)(rt_ntt16_mul(x, vB) + vHalf)) >> 26;
                rt_ntt16_store(f + i, (rt_v16i32)((rt_v16u32)x - (rt_v16u32)rt_ntt16_mul(q, vQ)));
            }
        }
    }
    const rt_v16i32 vInv = rt_ntt16_splat(INV128);
    const rt_v16i32 vQinv = rt_ntt16_splat(QINV);
    const rt_v16i32 vQ = rt_ntt16_splat(Q);
    for (int i = 0; i < 256; i += 16) {
        rt_v16i32 a = rt_ntt16_mul(rt_ntt16_load(f + i), vInv);
        rt_v16i32 mt = (rt_v16i32)((rt_v16u32)rt_ntt16_mul(a, vQinv) << 16) >> 16;
        rt_v16i32 r = (rt_v16i32)((rt_v16u32)(a - rt_ntt16_mul(mt, vQ))) >> 16;
        r = (rt_v16i32)((rt_v16u32)r + ((rt_v16u32)(r >> 31) & (rt_v16u32)vQ));
        rt_v16i32 s = (rt_v16i32)((rt_v16u32)r - (rt_v16u32)vQ);
        rt_v16i32 o = (rt_v16i32)((rt_v16u32)s + ((rt_v16u32)(s >> 31) & (rt_v16u32)vQ));
        rt_ntt16_store(f + i, o);
    }
    return 1;
}
#undef RT_NTT_TGT

static inline int rt_has_aesni(void) { return (rt_hw_caps & RT_HW_BIT(HW_AESNI)) != 0; }

int64_t lxllib_has_aesni(void) {
    return rt_has_aesni() ? 1 : 0;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes128_step(rt_v2di k, rt_v2di kg) {
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0xff);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    return k ^ t;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes256_step2(rt_v2di k, rt_v2di kg) {
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0xaa);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    k ^= __builtin_ia32_pslldqi128(k, 32);
    return k ^ t;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static int64_t rt_aes_expand_enc(const uint8_t* key, int64_t key_len, uint8_t* rk_out, int64_t* rounds_out) {
    if (key_len == 16) {
        *rounds_out = 10;
        rt_v2di k = (rt_v2di)rt_loadu128(key);
        rt_storeu128(rk_out + 0 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x01)); rt_storeu128(rk_out + 1 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x02)); rt_storeu128(rk_out + 2 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x04)); rt_storeu128(rk_out + 3 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x08)); rt_storeu128(rk_out + 4 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x10)); rt_storeu128(rk_out + 5 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x20)); rt_storeu128(rk_out + 6 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x40)); rt_storeu128(rk_out + 7 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x80)); rt_storeu128(rk_out + 8 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x1b)); rt_storeu128(rk_out + 9 * 16, (rt_v4si)k);
        k = rt_aes128_step(k, __builtin_ia32_aeskeygenassist128(k, 0x36)); rt_storeu128(rk_out + 10 * 16, (rt_v4si)k);
        return 1;
    } else if (key_len == 32) {
        *rounds_out = 14;
        rt_v2di k1 = (rt_v2di)rt_loadu128(key);
        rt_v2di k2 = (rt_v2di)rt_loadu128(key + 16);
        rt_storeu128(rk_out + 0 * 16, (rt_v4si)k1);
        rt_storeu128(rk_out + 1 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x01)); rt_storeu128(rk_out + 2 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 3 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x02)); rt_storeu128(rk_out + 4 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 5 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x04)); rt_storeu128(rk_out + 6 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 7 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x08)); rt_storeu128(rk_out + 8 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 9 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x10)); rt_storeu128(rk_out + 10 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 11 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x20)); rt_storeu128(rk_out + 12 * 16, (rt_v4si)k1);
        k2 = rt_aes256_step2(k2, __builtin_ia32_aeskeygenassist128(k1, 0x00)); rt_storeu128(rk_out + 13 * 16, (rt_v4si)k2);
        k1 = rt_aes128_step(k1, __builtin_ia32_aeskeygenassist128(k2, 0x40)); rt_storeu128(rk_out + 14 * 16, (rt_v4si)k1);
        return 1;
    }
    return 0;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_aes_enc1(const uint8_t* rk, int64_t rounds, rt_v2di b) {
    b ^= (rt_v2di)rt_loadu128(rk);
    for (int64_t r = 1; r < rounds; r++) {
        b = __builtin_ia32_aesenc128(b, (rt_v2di)rt_loadu128(rk + r * 16));
    }
    return __builtin_ia32_aesenclast128(b, (rt_v2di)rt_loadu128(rk + rounds * 16));
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_ghash_reduce(rt_v2di hi, rt_v2di lo) {
    const rt_v2di poly = {1LL, (long long)0xc200000000000000ULL};
    rt_v2di a = __builtin_ia32_pclmulqdq128(lo, poly, 0x10);
    rt_v2di tmp = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)lo, 0x4e) ^ a;
    rt_v2di b = __builtin_ia32_pclmulqdq128(tmp, poly, 0x10);
    return hi ^ (rt_v2di)__builtin_ia32_pshufd((rt_v4si)tmp, 0x4e) ^ b;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline rt_v2di rt_ghash_mul(rt_v2di x, rt_v2di h) {
    rt_v2di lo = __builtin_ia32_pclmulqdq128(x, h, 0x00);
    rt_v2di hi = __builtin_ia32_pclmulqdq128(x, h, 0x11);
    rt_v2di xh = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)x, 0x4e) ^ x;
    rt_v2di hh = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)h, 0x4e) ^ h;
    rt_v2di mid = __builtin_ia32_pclmulqdq128(xh, hh, 0x00) ^ lo ^ hi;
    lo ^= __builtin_ia32_pslldqi128(mid, 64);
    hi ^= __builtin_ia32_psrldqi128(mid, 64);
    return rt_ghash_reduce(hi, lo);
}

/* VAES/VPCLMULQDQ bulk AES-GCM helpers (design/hw-accel.md 3, Track C).  Gated on
   HW_VAES512, which already requires HW_AVX512: 16 AES blocks per loop iteration in
   four zmm registers for CTR, and eight blocks per reduction for GHASH.  The bytes
   are identical to the AES-NI/PCLMUL paths; small inputs keep the AES-NI path. */
typedef long long rt_v8di __attribute__((vector_size(64)));
typedef int rt_v16si __attribute__((vector_size(64)));

#define RT_VAES_TGT "avx512f,avx512bw,avx512vl,vaes,vpclmulqdq,aes,pclmul,ssse3,sse4.1"
__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_vaes_loadu512(const void* p) { rt_v8u64 v; __builtin_memcpy(&v, p, 64); return v; }
__attribute__((target(RT_VAES_TGT)))
static inline void rt_vaes_storeu512(void* p, rt_v8u64 v) { __builtin_memcpy(p, &v, 64); }
__attribute__((target(RT_VAES_TGT)))
static inline rt_v16si rt_vaes_bcast128(const uint8_t* p) {
    rt_v4si k = rt_loadu128(p);
    return (rt_v16si){k[0], k[1], k[2], k[3], k[0], k[1], k[2], k[3],
                      k[0], k[1], k[2], k[3], k[0], k[1], k[2], k[3]};
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v16si rt_vaes_ctr_bcast(rt_v4si c) {
    return (rt_v16si){c[0], c[1], c[2], c[3], c[0], c[1], c[2], c[3],
                      c[0], c[1], c[2], c[3], c[0], c[1], c[2], c[3]};
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v16si rt_vaes_cswap(rt_v16si c) {
    const rt_v64u8 m = {
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15, 14, 13, 12,
        16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 31, 30, 29, 28,
        32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 47, 46, 45, 44,
        48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 63, 62, 61, 60
    };
    return (rt_v16si)__builtin_shuffle((rt_v64u8)c, m);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v16si rt_vaes_enc(rt_v16si a, rt_v16si b) {
    return (rt_v16si)__builtin_ia32_vaesenc_v64qi((rt_v64qi)a, (rt_v64qi)b);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v16si rt_vaes_enclast(rt_v16si a, rt_v16si b) {
    return (rt_v16si)__builtin_ia32_vaesenclast_v64qi((rt_v64qi)a, (rt_v64qi)b);
}
__attribute__((target(RT_VAES_TGT)))
static int64_t rt_aes_ctr_vaes(const uint8_t* rk, int64_t rounds, rt_v4si* ctr_p,
                               const uint8_t* src, uint8_t* dst, int64_t len) {
    if (len < 256) return 0;
    rt_v4si c4 = *ctr_p;
    rt_v16si base = rt_vaes_ctr_bcast(c4);
    const rt_v16si lane_inc = {0,0,0,0, 0,0,0,1, 0,0,0,2, 0,0,0,3};
    const rt_v16si inc4 = {0,0,0,4, 0,0,0,4, 0,0,0,4, 0,0,0,4};
    const rt_v16si inc8 = {0,0,0,8, 0,0,0,8, 0,0,0,8, 0,0,0,8};
    const rt_v16si inc12 = {0,0,0,12, 0,0,0,12, 0,0,0,12, 0,0,0,12};
    const rt_v16si inc16 = {0,0,0,16, 0,0,0,16, 0,0,0,16, 0,0,0,16};
    base = base + lane_inc;
    rt_v16si k0 = rt_vaes_bcast128(rk);
    rt_v16si kl = rt_vaes_bcast128(rk + rounds * 16);
    int64_t off = 0;
    while (off + 256 <= len) {
        rt_v16si x0 = rt_vaes_cswap(base);
        rt_v16si x1 = rt_vaes_cswap(base + inc4);
        rt_v16si x2 = rt_vaes_cswap(base + inc8);
        rt_v16si x3 = rt_vaes_cswap(base + inc12);
        x0 ^= k0; x1 ^= k0; x2 ^= k0; x3 ^= k0;
        base = base + inc16;
        for (int64_t r = 1; r < rounds; r++) {
            rt_v16si k = rt_vaes_bcast128(rk + r * 16);
            x0 = rt_vaes_enc(x0, k);
            x1 = rt_vaes_enc(x1, k);
            x2 = rt_vaes_enc(x2, k);
            x3 = rt_vaes_enc(x3, k);
        }
        x0 = rt_vaes_enclast(x0, kl);
        x1 = rt_vaes_enclast(x1, kl);
        x2 = rt_vaes_enclast(x2, kl);
        x3 = rt_vaes_enclast(x3, kl);
        rt_v8u64 p0 = rt_vaes_loadu512(src + off);
        rt_v8u64 p1 = rt_vaes_loadu512(src + off + 64);
        rt_v8u64 p2 = rt_vaes_loadu512(src + off + 128);
        rt_v8u64 p3 = rt_vaes_loadu512(src + off + 192);
        rt_vaes_storeu512(dst + off,       (rt_v8u64)(p0 ^ (rt_v8u64)x0));
        rt_vaes_storeu512(dst + off + 64,  (rt_v8u64)(p1 ^ (rt_v8u64)x1));
        rt_vaes_storeu512(dst + off + 128, (rt_v8u64)(p2 ^ (rt_v8u64)x2));
        rt_vaes_storeu512(dst + off + 192, (rt_v8u64)(p3 ^ (rt_v8u64)x3));
        off += 256;
    }
    if (off > 0) {
        rt_v4si nc = c4;
        nc[3] = (int)((uint32_t)c4[3] + (uint32_t)(off / 16));
        *ctr_p = nc;
    }
    return off;
}

__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_ghash_pshufb512(rt_v8u64 v) {
    const rt_v64u8 m = {
        15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0,
        31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17, 16,
        47, 46, 45, 44, 43, 42, 41, 40, 39, 38, 37, 36, 35, 34, 33, 32,
        63, 62, 61, 60, 59, 58, 57, 56, 55, 54, 53, 52, 51, 50, 49, 48
    };
    return (rt_v8u64)__builtin_shuffle((rt_v64u8)v, m);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_ghash_swap64(rt_v8u64 v) {
    const rt_v8u64 idx = {1, 0, 3, 2, 5, 4, 7, 6};
    return __builtin_shuffle(v, idx);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_ghash_vpclmul00(rt_v8u64 a, rt_v8u64 b) {
    return (rt_v8u64)__builtin_ia32_vpclmulqdq_v8di((rt_v8di)a, (rt_v8di)b, 0x00);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_ghash_vpclmul11(rt_v8u64 a, rt_v8u64 b) {
    return (rt_v8u64)__builtin_ia32_vpclmulqdq_v8di((rt_v8di)a, (rt_v8di)b, 0x11);
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v8u64 rt_ghash_hsum4(rt_v8u64 v) {
    const rt_v8u64 s2 = {4, 5, 6, 7, 0, 1, 2, 3};
    const rt_v8u64 s1 = {2, 3, 0, 1, 6, 7, 4, 5};
    v ^= __builtin_shuffle(v, s2);
    v ^= __builtin_shuffle(v, s1);
    return v;
}
__attribute__((target(RT_VAES_TGT)))
static inline rt_v2di rt_ghash_low128(rt_v8u64 v) {
    rt_v2di r;
    __builtin_memcpy(&r, &v, 16);
    return r;
}
__attribute__((target(RT_VAES_TGT)))
static rt_v2di rt_ghash_update_vp(rt_v2di y, const uint8_t* htab, const uint8_t* data,
                                  int64_t len, int64_t* off_out) {
    int64_t off = 0;
    const rt_v8u64 rev = {6, 7, 4, 5, 2, 3, 0, 1};
    const rt_v8u64 lane0mask = {~0ULL, ~0ULL, 0, 0, 0, 0, 0, 0};
    rt_v8u64 ha = __builtin_shuffle(rt_vaes_loadu512(htab + 4 * 16), rev);  /* H^8..H^5 */
    rt_v8u64 hb = __builtin_shuffle(rt_vaes_loadu512(htab), rev);          /* H^4..H^1 */
    rt_v8u64 haz = rt_ghash_swap64(ha) ^ ha;
    rt_v8u64 hbz = rt_ghash_swap64(hb) ^ hb;
    while (off + 128 <= len) {
        rt_v8u64 da = rt_ghash_pshufb512(rt_vaes_loadu512(data + off));
        rt_v8u64 db = rt_ghash_pshufb512(rt_vaes_loadu512(data + off + 64));
        uint64_t ylo = (uint64_t)y[0], yhi = (uint64_t)y[1];
        rt_v8u64 yb = {ylo, yhi, ylo, yhi, ylo, yhi, ylo, yhi};
        da ^= (yb & lane0mask);
        rt_v8u64 lo = rt_ghash_vpclmul00(da, ha) ^ rt_ghash_vpclmul00(db, hb);
        rt_v8u64 hi = rt_ghash_vpclmul11(da, ha) ^ rt_ghash_vpclmul11(db, hb);
        rt_v8u64 daz = rt_ghash_swap64(da) ^ da;
        rt_v8u64 dbz = rt_ghash_swap64(db) ^ db;
        rt_v8u64 mid = rt_ghash_vpclmul00(daz, haz) ^ rt_ghash_vpclmul00(dbz, hbz);
        lo = rt_ghash_hsum4(lo);
        hi = rt_ghash_hsum4(hi);
        mid = rt_ghash_hsum4(mid);
        rt_v2di lo2 = rt_ghash_low128(lo);
        rt_v2di hi2 = rt_ghash_low128(hi);
        rt_v2di mid2 = rt_ghash_low128(mid);
        mid2 ^= lo2 ^ hi2;
        lo2 ^= __builtin_ia32_pslldqi128(mid2, 64);
        hi2 ^= __builtin_ia32_psrldqi128(mid2, 64);
        y = rt_ghash_reduce(hi2, lo2);
        off += 128;
    }
    *off_out = off;
    return y;
}
#undef RT_VAES_TGT

/* 4-way AVX-512 (AVX512VL, 256-bit ymm with 32 vector registers) Keccak-f[1600]:
   states is 4 contiguous 25-word states; each round runs four independent sponge
   states in lockstep.  Gated on HW_AVX512; returns 0 without it so the caller runs
   the scalar keccakF1600 and gets the same bytes. */
typedef unsigned long long rt_v4u64 __attribute__((vector_size(32)));
#define RT_KECCAK_TGT "avx512f,avx512vl"
__attribute__((target(RT_KECCAK_TGT)))
static inline rt_v4u64 rt_keccak_rotl(rt_v4u64 x, int n) {
    return n ? (x << n) | (x >> (64 - n)) : x;
}
__attribute__((target(RT_KECCAK_TGT)))
int64_t lxllib_keccak_f1600_x4(uint64_t* states) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return 0;
    static const uint64_t rc[24] = {
        0x0000000000000001ULL, 0x0000000000008082ULL, 0x800000000000808aULL, 0x8000000080008000ULL,
        0x000000000000808bULL, 0x0000000080000001ULL, 0x8000000080008081ULL, 0x8000000000008009ULL,
        0x000000000000008aULL, 0x0000000000000088ULL, 0x0000000080008009ULL, 0x000000008000000aULL,
        0x000000008000808bULL, 0x800000000000008bULL, 0x8000000000008089ULL, 0x8000000000008003ULL,
        0x8000000000008002ULL, 0x8000000000000080ULL, 0x000000000000800aULL, 0x800000008000000aULL,
        0x8000000080008081ULL, 0x8000000000008080ULL, 0x0000000080000001ULL, 0x8000000080008008ULL
    };
    rt_v4u64 a[25];
    for (int i = 0; i < 25; i++)
        a[i] = (rt_v4u64){states[i], states[25 + i], states[50 + i], states[75 + i]};
    for (int r = 0; r < 24; r++) {
        rt_v4u64 c0 = a[0] ^ a[5] ^ a[10] ^ a[15] ^ a[20];
        rt_v4u64 c1 = a[1] ^ a[6] ^ a[11] ^ a[16] ^ a[21];
        rt_v4u64 c2 = a[2] ^ a[7] ^ a[12] ^ a[17] ^ a[22];
        rt_v4u64 c3 = a[3] ^ a[8] ^ a[13] ^ a[18] ^ a[23];
        rt_v4u64 c4 = a[4] ^ a[9] ^ a[14] ^ a[19] ^ a[24];
        rt_v4u64 d[5];
        d[0] = c4 ^ rt_keccak_rotl(c1, 1);
        d[1] = c0 ^ rt_keccak_rotl(c2, 1);
        d[2] = c1 ^ rt_keccak_rotl(c3, 1);
        d[3] = c2 ^ rt_keccak_rotl(c4, 1);
        d[4] = c3 ^ rt_keccak_rotl(c0, 1);
        rt_v4u64 b[25];
#define RT_KECCAK_PI(x, y, rr) b[(y) + 5 * ((2 * (x) + 3 * (y)) % 5)] = \
        rt_keccak_rotl(a[(x) + 5 * (y)] ^ d[(x)], (rr))
        RT_KECCAK_PI(0,0,0);  RT_KECCAK_PI(1,0,1);  RT_KECCAK_PI(2,0,62); RT_KECCAK_PI(3,0,28); RT_KECCAK_PI(4,0,27);
        RT_KECCAK_PI(0,1,36); RT_KECCAK_PI(1,1,44); RT_KECCAK_PI(2,1,6);  RT_KECCAK_PI(3,1,55); RT_KECCAK_PI(4,1,20);
        RT_KECCAK_PI(0,2,3);  RT_KECCAK_PI(1,2,10); RT_KECCAK_PI(2,2,43); RT_KECCAK_PI(3,2,25); RT_KECCAK_PI(4,2,39);
        RT_KECCAK_PI(0,3,41); RT_KECCAK_PI(1,3,45); RT_KECCAK_PI(2,3,15); RT_KECCAK_PI(3,3,21); RT_KECCAK_PI(4,3,8);
        RT_KECCAK_PI(0,4,18); RT_KECCAK_PI(1,4,2);  RT_KECCAK_PI(2,4,61); RT_KECCAK_PI(3,4,56); RT_KECCAK_PI(4,4,14);
#undef RT_KECCAK_PI
#define RT_KECCAK_CH(x, y) a[(x) + 5 * (y)] = b[(x) + 5 * (y)] ^ \
        ((~b[((x) + 1) % 5 + 5 * (y)]) & b[((x) + 2) % 5 + 5 * (y)])
        RT_KECCAK_CH(0,0); RT_KECCAK_CH(1,0); RT_KECCAK_CH(2,0); RT_KECCAK_CH(3,0); RT_KECCAK_CH(4,0);
        RT_KECCAK_CH(0,1); RT_KECCAK_CH(1,1); RT_KECCAK_CH(2,1); RT_KECCAK_CH(3,1); RT_KECCAK_CH(4,1);
        RT_KECCAK_CH(0,2); RT_KECCAK_CH(1,2); RT_KECCAK_CH(2,2); RT_KECCAK_CH(3,2); RT_KECCAK_CH(4,2);
        RT_KECCAK_CH(0,3); RT_KECCAK_CH(1,3); RT_KECCAK_CH(2,3); RT_KECCAK_CH(3,3); RT_KECCAK_CH(4,3);
        RT_KECCAK_CH(0,4); RT_KECCAK_CH(1,4); RT_KECCAK_CH(2,4); RT_KECCAK_CH(3,4); RT_KECCAK_CH(4,4);
#undef RT_KECCAK_CH
        a[0] ^= (rt_v4u64){rc[r], rc[r], rc[r], rc[r]};
    }
    for (int l = 0; l < 4; l++)
        for (int i = 0; i < 25; i++)
            states[l * 25 + i] = a[i][l];
    return 1;
}
#undef RT_KECCAK_TGT

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static rt_v2di rt_ghash_update(rt_v2di y, const uint8_t* htab, const uint8_t* data, int64_t len) {
    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    int64_t off = 0;
    if (len >= 256 && (rt_hw_caps & RT_HW_BIT(HW_VAES512)))
        y = rt_ghash_update_vp(y, htab, data, len, &off);
    if (len >= 128) {
        rt_v2di h[8];
        for (int i = 0; i < 8; i++) h[i] = (rt_v2di)rt_loadu128(htab + i * 16);
        while (off + 128 <= len) {
            rt_v2di d0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap) ^ y;
            rt_v2di lo  = __builtin_ia32_pclmulqdq128(d0, h[7], 0x00);
            rt_v2di hi  = __builtin_ia32_pclmulqdq128(d0, h[7], 0x11);
            rt_v2di dx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)d0, 0x4e) ^ d0;
            rt_v2di hx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)h[7], 0x4e) ^ h[7];
            rt_v2di mid = __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            for (int i = 1; i < 8; i++) {
                rt_v2di di = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off + i * 16), bswap);
                rt_v2di hk = h[7 - i];
                lo  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x00);
                hi  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x11);
                dx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)di, 0x4e) ^ di;
                hx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hk, 0x4e) ^ hk;
                mid ^= __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            }
            mid ^= lo ^ hi;
            lo  ^= __builtin_ia32_pslldqi128(mid, 64);
            hi  ^= __builtin_ia32_psrldqi128(mid, 64);
            y = rt_ghash_reduce(hi, lo);
            off += 128;
        }
    }
    if (off + 64 <= len) {
        rt_v2di h0 = (rt_v2di)rt_loadu128(htab + 0 * 16);
        rt_v2di h1 = (rt_v2di)rt_loadu128(htab + 1 * 16);
        rt_v2di h2 = (rt_v2di)rt_loadu128(htab + 2 * 16);
        rt_v2di h3 = (rt_v2di)rt_loadu128(htab + 3 * 16);
        rt_v2di hs[4] = {h0, h1, h2, h3};
        while (off + 64 <= len) {
            rt_v2di d0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap) ^ y;
            rt_v2di lo  = __builtin_ia32_pclmulqdq128(d0, hs[3], 0x00);
            rt_v2di hi  = __builtin_ia32_pclmulqdq128(d0, hs[3], 0x11);
            rt_v2di dx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)d0, 0x4e) ^ d0;
            rt_v2di hx  = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hs[3], 0x4e) ^ hs[3];
            rt_v2di mid = __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            for (int i = 1; i < 4; i++) {
                rt_v2di di = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off + i * 16), bswap);
                rt_v2di hk = hs[3 - i];
                lo  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x00);
                hi  ^= __builtin_ia32_pclmulqdq128(di, hk, 0x11);
                dx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)di, 0x4e) ^ di;
                hx   = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)hk, 0x4e) ^ hk;
                mid ^= __builtin_ia32_pclmulqdq128(dx, hx, 0x00);
            }
            mid ^= lo ^ hi;
            lo  ^= __builtin_ia32_pslldqi128(mid, 64);
            hi  ^= __builtin_ia32_psrldqi128(mid, 64);
            y = rt_ghash_reduce(hi, lo);
            off += 64;
        }
    }
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    while (off + 16 <= len) {
        rt_v2di d = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(data + off), bswap);
        y = rt_ghash_mul(y ^ d, h1);
        off += 16;
    }
    if (off < len) {
        uint8_t partial[16];
        rt_storeu128(partial, (rt_v4si){0, 0, 0, 0});
        for (int64_t i = off; i < len; i++) partial[i - off] = data[i];
        rt_v2di d = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_loadu128(partial), bswap);
        y = rt_ghash_mul(y ^ d, h1);
    }
    return y;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static void rt_aes_ctr_crypt(const uint8_t* rk, int64_t rounds, rt_v4si ctr_le,
                             const uint8_t* src, uint8_t* dst, int64_t len) {
    const rt_v16qi cswap = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 15, 14, 13, 12};
    const rt_v4si one = {0, 0, 0, 1};
    const rt_v4si two = {0, 0, 0, 2};
    const rt_v4si three = {0, 0, 0, 3};
    const rt_v4si four = {0, 0, 0, 4};
    int64_t off = 0;
    if (len >= 256 && (rt_hw_caps & RT_HW_BIT(HW_VAES512)))
        off = rt_aes_ctr_vaes(rk, rounds, &ctr_le, src, dst, len);
    if (len >= 64) {
        rt_v2di k0 = (rt_v2di)rt_loadu128(rk);
        rt_v2di kl = (rt_v2di)rt_loadu128(rk + rounds * 16);
        while (off + 64 <= len) {
            rt_v2di b0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap) ^ k0;
            rt_v2di b1 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + one), cswap) ^ k0;
            rt_v2di b2 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + two), cswap) ^ k0;
            rt_v2di b3 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)(ctr_le + three), cswap) ^ k0;
            ctr_le = ctr_le + four;
            for (int64_t r = 1; r < rounds; r++) {
                rt_v2di k = (rt_v2di)rt_loadu128(rk + r * 16);
                b0 = __builtin_ia32_aesenc128(b0, k);
                b1 = __builtin_ia32_aesenc128(b1, k);
                b2 = __builtin_ia32_aesenc128(b2, k);
                b3 = __builtin_ia32_aesenc128(b3, k);
            }
            b0 = __builtin_ia32_aesenclast128(b0, kl);
            b1 = __builtin_ia32_aesenclast128(b1, kl);
            b2 = __builtin_ia32_aesenclast128(b2, kl);
            b3 = __builtin_ia32_aesenclast128(b3, kl);
            rt_v2di p0 = (rt_v2di)rt_loadu128(src + off);
            rt_v2di p1 = (rt_v2di)rt_loadu128(src + off + 16);
            rt_v2di p2 = (rt_v2di)rt_loadu128(src + off + 32);
            rt_v2di p3 = (rt_v2di)rt_loadu128(src + off + 48);
            rt_storeu128(dst + off,      (rt_v4si)(p0 ^ b0));
            rt_storeu128(dst + off + 16, (rt_v4si)(p1 ^ b1));
            rt_storeu128(dst + off + 32, (rt_v4si)(p2 ^ b2));
            rt_storeu128(dst + off + 48, (rt_v4si)(p3 ^ b3));
            off += 64;
        }
    }
    while (off + 16 <= len) {
        rt_v2di ks = rt_aes_enc1(rk, rounds, (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap));
        ctr_le = ctr_le + one;
        rt_v2di p = (rt_v2di)rt_loadu128(src + off);
        rt_storeu128(dst + off, (rt_v4si)(p ^ ks));
        off += 16;
    }
    if (off < len) {
        rt_v2di ks = rt_aes_enc1(rk, rounds, (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)ctr_le, cswap));
        uint8_t mask[16];
        rt_storeu128(mask, (rt_v4si)ks);
        for (int64_t i = off; i < len; i++) dst[i] = src[i] ^ mask[i - off];
    }
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_init_enc(const uint8_t* key, int64_t key_len, uint8_t* rk_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, rk_out, &rounds)) return 0;
    __builtin_memcpy(rk_out + 240, &rounds, 8);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_enc_block(const uint8_t* rk_state, const uint8_t* src, uint8_t* dst) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, rk_state + 240, 8);
    if (rounds != 10 && rounds != 14) return 0;
    rt_v2di out = rt_aes_enc1(rk_state, rounds, (rt_v2di)rt_loadu128(src));
    rt_storeu128(dst, (rt_v4si)out);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_init(const uint8_t* key, int64_t key_len, uint8_t* state_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, state_out, &rounds)) return 0;
    __builtin_memcpy(state_out + 240, &rounds, 8);
    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    const rt_v2di poly = {1LL, (long long)0xc200000000000000ULL};
    rt_v2di h0 = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)rt_aes_enc1(state_out, rounds, (rt_v2di){0, 0}), bswap);
    rt_v4si sign = __builtin_ia32_pshufd(__builtin_ia32_psradi128((rt_v4si)h0, 31), 0xff);
    rt_v2di h1 = __builtin_ia32_psllqi128(h0, 1) | __builtin_ia32_pslldqi128(__builtin_ia32_psrlqi128(h0, 63), 64);
    h1 ^= ((rt_v2di)sign & poly);
    rt_v2di cur = h1;
    rt_storeu128(state_out + 256, (rt_v4si)cur);
    for (int i = 1; i < 8; i++) {
        cur = rt_ghash_mul(cur, h1);
        rt_storeu128(state_out + 256 + i * 16, (rt_v4si)cur);
    }
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_seal(const uint8_t* state, const uint8_t* nonce,
                            const uint8_t* aad, int64_t aad_len,
                            const uint8_t* pt, int64_t pt_len,
                            uint8_t* dst, uint8_t* tag_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 14) return 0;

    uint8_t j0_bytes[16];
    for (int i = 0; i < 12; i++) j0_bytes[i] = nonce[i];
    j0_bytes[12] = 0; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 1;
    rt_v2di tag_mask = rt_aes_enc1(state, rounds, (rt_v2di)rt_loadu128(j0_bytes));

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);

    if (pt_len > 0) rt_aes_ctr_crypt(state, rounds, ctr_le, pt, dst, pt_len);

    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v2di len_blk = {(long long)((uint64_t)pt_len * 8ULL), (long long)((uint64_t)aad_len * 8ULL)};
    const uint8_t* htab = state + 256;
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    rt_v2di y = {0, 0};
    if (aad_len > 0) y = rt_ghash_update(y, htab, aad, aad_len);
    if (pt_len > 0) y = rt_ghash_update(y, htab, dst, pt_len);
    y = rt_ghash_mul(y ^ len_blk, h1);
    rt_v2di t = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)y, bswap) ^ tag_mask;
    rt_storeu128(tag_out, (rt_v4si)t);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_open(const uint8_t* state, const uint8_t* nonce,
                            const uint8_t* aad, int64_t aad_len,
                            const uint8_t* ct, int64_t ct_len,
                            uint8_t* dst, const uint8_t* tag) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    __builtin_memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 14) return 0;

    uint8_t j0_bytes[16];
    for (int i = 0; i < 12; i++) j0_bytes[i] = nonce[i];
    j0_bytes[12] = 0; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 1;
    rt_v2di tag_mask = rt_aes_enc1(state, rounds, (rt_v2di)rt_loadu128(j0_bytes));

    const rt_v16qi bswap = {15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0};
    rt_v2di len_blk = {(long long)((uint64_t)ct_len * 8ULL), (long long)((uint64_t)aad_len * 8ULL)};
    const uint8_t* htab = state + 256;
    rt_v2di h1 = (rt_v2di)rt_loadu128(htab);
    rt_v2di y = {0, 0};
    if (aad_len > 0) y = rt_ghash_update(y, htab, aad, aad_len);
    if (ct_len > 0) y = rt_ghash_update(y, htab, ct, ct_len);
    y = rt_ghash_mul(y ^ len_blk, h1);
    rt_v2di calc = (rt_v2di)__builtin_ia32_pshufb128((rt_v16qi)y, bswap) ^ tag_mask;
    rt_v2di exp  = (rt_v2di)rt_loadu128(tag);
    uint32_t eq  = (uint32_t)__builtin_ia32_pmovmskb128(__builtin_ia32_pcmpeqb128((rt_v16qi)calc, (rt_v16qi)exp));
    if (eq != 0xffffu) return -1;

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);
    if (ct_len > 0) rt_aes_ctr_crypt(state, rounds, ctr_le, ct, dst, ct_len);
    return 1;
}

/* clock_gettime(which): through the vDSO when rt_init found it, else the system call */
static void rt_clock(int which, rt_ts* t) {
    if (rt_vdso_cg && rt_vdso_cg(which, t) == 0) return;
    SYS(S_CLOCK_GETTIME, which, t, 0);
}

/* ---- start, stack overflow (SPEC 14, exit 4), finish */

struct k_sigaction { void (*handler)(int, void*, void*); unsigned long flags; void (*restorer)(void);
                     unsigned long mask; };
void rt_n_restore(void);
/* Top-level asm goes in a section of its own, as gcc puts each function (-ffunction-sections),
   so that the backend's link keeps it only when something reaches it (gen_rtx.py). */
__asm__(".pushsection .text.rt_n_restore,\"ax\",@progbits\n.globl rt_n_restore\nrt_n_restore:\n\tmov $15, %eax\n\tsyscall\n\thlt\n.popsection\n");

/* ---- hardware capabilities (design/hw-accel.md 1) ----
   rt_hw_init runs once from rt_init, after rt_cpu_check has confirmed the x86-64-v3 baseline
   and before rt_keys_init/rt_cell_enter and before any rt_has_shani/rt_has_aesni use.  A bit is
   set only when CPUID (and XCR0 for AVX-512) permits it and the live probe passes: pkey_alloc +
   pkey_free for MPK, and a timed 100-cycle C0 wait under a temporary SIGILL handler for
   MWAITX/WAITPKG (a #UD or an elapsed RDTSC over 1,500 cycles disables it).  LXL_CPU is parsed
   once before probing: v3/x86-64-v3 clears optional bits 0..14 and keeps HW_BASE_V3; no-<name>
   clears one named bit after probing; unknown tokens are ignored; LXL_MWAIT=0 clears MWAITX and
   WAITPKG.  Features overridden off skip their live probe/self-test.  The baseline has neither
   monitorx/mwaitx nor waitpkg, so every optional instruction is encoded .byte in a helper and
   XGETBV is issued only when OSXSAVE and AVX are set. */
#define RT_SYS_PKEY_ALLOC 330
#define RT_SYS_PKEY_FREE 331
#define RT_MWAIT_PROBE_CYCLES 100u
#define RT_MWAIT_PROBE_MAX_CYCLES 1500u
enum { RT_MWAIT_OFF = 0, RT_MWAIT_AMD = 1, RT_MWAIT_INTEL = 2 };
static volatile uint64_t rt_mwait_recover_rip;
static volatile int rt_mwait_sigill;

extern uint64_t rt_mwait_try_amd(void* line, uint64_t cycles);
extern uint64_t rt_mwait_try_intel(void* line, uint64_t cycles);
extern void rt_mwait_probe_recover(void);

__asm__(
".pushsection .text.rt_mwait_try_amd,\"ax\",@progbits\n"
".type rt_mwait_try_amd,@function\n"
".globl rt_mwait_try_amd\n"
"rt_mwait_try_amd:\n"
"  pushq %rbx\n"
"  movq %rdi, %rax\n"
"  xorl %ecx, %ecx\n"
"  xorl %edx, %edx\n"
"  .byte 0x0f, 0x01, 0xfa\n"          /* monitorx */
"  rdtsc\n"
"  shlq $32, %rdx\n"
"  orq %rdx, %rax\n"
"  movq %rax, %r8\n"
"  movl $0xf0, %eax\n"                /* shallow C0 sub-state */
"  movl $2, %ecx\n"                   /* TSC timeout enabled, interrupts off in ring 3 */
"  movl %esi, %ebx\n"
"  .byte 0x0f, 0x01, 0xfb\n"          /* mwaitx */
"  rdtsc\n"
"  shlq $32, %rdx\n"
"  orq %rdx, %rax\n"
"  subq %r8, %rax\n"
"  popq %rbx\n"
"  ret\n"
".size rt_mwait_try_amd, .-rt_mwait_try_amd\n"
".pushsection .text.rt_mwait_try_intel,\"ax\",@progbits\n"
".type rt_mwait_try_intel,@function\n"
".globl rt_mwait_try_intel\n"
"rt_mwait_try_intel:\n"
"  pushq %rbx\n"
"  movq %rdi, %rax\n"
"  .byte 0xf3, 0x0f, 0xae, 0xf0\n"     /* umonitor %rax */
"  rdtsc\n"
"  shlq $32, %rdx\n"
"  orq %rdx, %rax\n"
"  movq %rax, %r8\n"
"  addq %rsi, %rax\n"
"  adcq $0, %rdx\n"
"  movl $1, %edi\n"                    /* C0.1 rapid-wake state */
"  .byte 0xf2, 0x0f, 0xae, 0xf7\n"     /* umwait %edi */
"  rdtsc\n"
"  shlq $32, %rdx\n"
"  orq %rdx, %rax\n"
"  subq %r8, %rax\n"
"  popq %rbx\n"
"  ret\n"
".size rt_mwait_try_intel, .-rt_mwait_try_intel\n"
".pushsection .text.rt_mwait_probe_recover,\"ax\",@progbits\n"
".type rt_mwait_probe_recover,@function\n"
".globl rt_mwait_probe_recover\n"
"rt_mwait_probe_recover:\n"
"  popq %rbx\n"
"  xorl %eax, %eax\n"
"  ret\n"
".size rt_mwait_probe_recover, .-rt_mwait_probe_recover\n"
".popsection\n");

__attribute__((optimize("Os")))
static void rt_mwait_sigill_handler(int sig, void* si, void* uc) {
    (void)sig; (void)si;
    rt_mwait_sigill = 1;
    *(uint64_t*)((char*)uc + 168) = rt_mwait_recover_rip;   /* saved RIP (x86-64 Linux ucontext) */
}

__attribute__((optimize("Os")))
static int rt_mwait_selftest(int kind) {
    struct k_sigaction sa = {0}, old = {0};
    sa.handler = rt_mwait_sigill_handler;
    sa.flags = 4 | 0x04000000;                           /* SA_SIGINFO | SA_RESTORER */
    sa.restorer = rt_n_restore;
    rt_mwait_sigill = 0;
    rt_mwait_recover_rip = (uint64_t)(uintptr_t)&rt_mwait_probe_recover;
    SYS4(S_RT_SIGACTION, 4, &sa, &old, 8);               /* SIGILL */
    uint64_t line[8] __attribute__((aligned(64))) = {0};
    uint64_t cycles = kind == RT_MWAIT_AMD
        ? rt_mwait_try_amd(line, RT_MWAIT_PROBE_CYCLES)
        : rt_mwait_try_intel(line, RT_MWAIT_PROBE_CYCLES);
    SYS4(S_RT_SIGACTION, 4, &old, 0, 8);                 /* restore prior handler */
    return !rt_mwait_sigill && cycles <= RT_MWAIT_PROBE_MAX_CYCLES;
}

__attribute__((optimize("Os")))
static void rt_cpuid(uint32_t leaf, uint32_t sub, uint32_t* a, uint32_t* b, uint32_t* c, uint32_t* d) {
    uint32_t ra = leaf, rb = 0, rc = sub, rd = 0;
    __asm__ volatile("cpuid" : "+a"(ra), "=b"(rb), "+c"(rc), "=d"(rd));
    *a = ra; *b = rb; *c = rc; *d = rd;
}

static int rt_env_sep(char c) { return c == ' ' || c == '\t' || c == ',' || c == ';'; }

__attribute__((optimize("Os")))
static int rt_env_tok(const char* p, size_t n, const char* tok) {
    size_t m = strlen(tok);
    return n == m && str_eqn(p, tok, m);
}

/* The LXL_CPU override mask: comma/space/tab/semicolon-separated tokens, exact matches. */
__attribute__((optimize("Os")))
static uint64_t rt_cpu_env_off(void) {
    uint64_t off = 0;
    const char* p = getenv("LXL_CPU");
    if (!p) return 0;
    while (*p) {
        while (*p && rt_env_sep(*p)) p++;
        if (!*p) break;
        const char* t = p;
        while (*p && !rt_env_sep(*p)) p++;
        size_t n = (size_t)(p - t);
        if (rt_env_tok(t, n, "v3") || rt_env_tok(t, n, "x86-64-v3")) off |= RT_HW_OPT_MASK;
        else if (rt_env_tok(t, n, "no-avx512")) off |= RT_HW_BIT(HW_AVX512);
        else if (rt_env_tok(t, n, "no-avx512-heavy")) off |= RT_HW_BIT(HW_AVX512_HEAVY_OK);
        else if (rt_env_tok(t, n, "no-shani")) off |= RT_HW_BIT(HW_SHANI);
        else if (rt_env_tok(t, n, "no-vaes512")) off |= RT_HW_BIT(HW_VAES512);
        else if (rt_env_tok(t, n, "no-gfni")) off |= RT_HW_BIT(HW_GFNI);
        else if (rt_env_tok(t, n, "no-ifma")) off |= RT_HW_BIT(HW_IFMA);
        else if (rt_env_tok(t, n, "no-adx")) off |= RT_HW_BIT(HW_ADX);
        else if (rt_env_tok(t, n, "no-fsrm")) off |= RT_HW_BIT(HW_FSRM);
        else if (rt_env_tok(t, n, "no-clzero")) off |= RT_HW_BIT(HW_CLZERO);
        else if (rt_env_tok(t, n, "no-rdpid")) off |= RT_HW_BIT(HW_RDPID);
        else if (rt_env_tok(t, n, "no-rdpru")) off |= RT_HW_BIT(HW_RDPRU);
        else if (rt_env_tok(t, n, "no-mpk")) off |= RT_HW_BIT(HW_MPK);
        else if (rt_env_tok(t, n, "no-mwaitx")) off |= RT_HW_BIT(HW_MWAITX);
        else if (rt_env_tok(t, n, "no-waitpkg")) off |= RT_HW_BIT(HW_WAITPKG);
        else if (rt_env_tok(t, n, "no-aesni")) off |= RT_HW_BIT(HW_AESNI);
    }
    if (off & RT_HW_BIT(HW_AVX512))      /* depend on the AVX-512 cohesive subset */
        off |= RT_HW_BIT(HW_AVX512_HEAVY_OK) | RT_HW_BIT(HW_VAES512) | RT_HW_BIT(HW_IFMA);
    return off;
}

__attribute__((optimize("Os")))
static int rt_env_mwait_zero(void) {
    const char* p = getenv("LXL_MWAIT");
    if (!p) return 0;
    while (*p == ' ' || *p == '\t') p++;
    if (*p != '0') return 0;
    while (*p == '0') p++;
    while (*p == ' ' || *p == '\t') p++;
    return *p == 0;
}

__attribute__((optimize("Os")))
static void rt_hw_init(void) {
    uint64_t off = rt_cpu_env_off();
    if (off == RT_HW_OPT_MASK) {                 /* LXL_CPU=v3: no CPUID or live probes */
        rt_hw_caps = RT_HW_BIT(HW_BASE_V3);
        return;
    }
    if (rt_env_mwait_zero()) off |= RT_HW_BIT(HW_MWAITX) | RT_HW_BIT(HW_WAITPKG);
    uint64_t caps = 0;
    uint32_t l0a = 0, l0b = 0, l0c = 0, l0d = 0;
    rt_cpuid(0, 0, &l0a, &l0b, &l0c, &l0d);
    unsigned max_basic = l0a;
    int intel = l0b == 0x756e6547u && l0d == 0x49656e69u && l0c == 0x6c65746eu;  /* "GenuineIntel" */
    uint32_t l1a = 0, l1b = 0, l1c = 0, l1d = 0;
    if (max_basic >= 1) rt_cpuid(1, 0, &l1a, &l1b, &l1c, &l1d);
    unsigned base_family = (l1a >> 8) & 0xfu;
    unsigned family = base_family == 0xfu ? base_family + ((l1a >> 20) & 0xffu) : base_family;
    unsigned base_model = (l1a >> 4) & 0xfu;
    unsigned model = (base_family == 0x6u || base_family == 0xfu)
        ? base_model | (((l1a >> 16) & 0xfu) << 4) : base_model;
    int have7 = max_basic >= 7;
    uint32_t b7 = 0, c7 = 0, d7 = 0;
    if (have7) {
        uint32_t l7a = 0, l7d = 0;
        rt_cpuid(7, 0, &l7a, &b7, &c7, &l7d);
        d7 = l7d;
    }
    uint32_t max_ext = 0, e1c = 0, e8b = 0;
    {
        uint32_t ea = 0, eb = 0, ec = 0, ed = 0;
        rt_cpuid(0x80000000u, 0, &ea, &eb, &ec, &ed);
        max_ext = ea;
        if (max_ext >= 0x80000001u) {
            rt_cpuid(0x80000001u, 0, &ea, &eb, &ec, &ed);
            e1c = ec;
        }
        if (max_ext >= 0x80000008u) {
            rt_cpuid(0x80000008u, 0, &ea, &eb, &ec, &ed);
            e8b = eb;
        }
    }

    /* AVX-512: the cohesive modern subset, with the OS enabling the full ZMM state. */
    if ((l1c & (1u << 27)) && (l1c & (1u << 28)) && have7) {      /* OSXSAVE and AVX */
        const uint32_t ebx_need = (1u << 16) | (1u << 17) | (1u << 30) | (1u << 31);
        const uint32_t ecx_need = (1u << 1) | (1u << 6) | (1u << 12) | (1u << 14);
        if ((b7 & ebx_need) == ebx_need && (c7 & ecx_need) == ecx_need) {
            unsigned lo = 0, hi = 0;
            __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
            if ((lo & 0xE6u) == 0xE6u) caps |= RT_HW_BIT(HW_AVX512);
        }
    }
    if ((caps & RT_HW_BIT(HW_AVX512)) && !(intel && family == 6 && model == 0x55))
        caps |= RT_HW_BIT(HW_AVX512_HEAVY_OK);
    if (have7 && (b7 & (1u << 29)) &&
        (l1c & ((1u << 9) | (1u << 19))) == ((1u << 9) | (1u << 19)))
        caps |= RT_HW_BIT(HW_SHANI);
    if ((caps & RT_HW_BIT(HW_AVX512)) && have7 && (c7 & (1u << 9)) && (c7 & (1u << 10)))
        caps |= RT_HW_BIT(HW_VAES512);
    if (have7 && (c7 & (1u << 8))) caps |= RT_HW_BIT(HW_GFNI);
    if ((caps & RT_HW_BIT(HW_AVX512)) && have7 && (b7 & (1u << 21))) caps |= RT_HW_BIT(HW_IFMA);
    if (have7 && (b7 & (1u << 19))) caps |= RT_HW_BIT(HW_ADX);
    if (have7 && (d7 & (1u << 4))) caps |= RT_HW_BIT(HW_FSRM);
    if (max_ext >= 0x80000008u && (e8b & 1u)) caps |= RT_HW_BIT(HW_CLZERO);
    if (have7 && (c7 & (1u << 22))) caps |= RT_HW_BIT(HW_RDPID);
    if (max_ext >= 0x80000008u && (e8b & (1u << 4))) caps |= RT_HW_BIT(HW_RDPRU);
    if ((l1c & ((1u << 25) | (1u << 1) | (1u << 9) | (1u << 19))) ==
        ((1u << 25) | (1u << 1) | (1u << 9) | (1u << 19)))
        caps |= RT_HW_BIT(HW_AESNI);

    /* Live probes: skipped when the user disabled the feature via LXL_CPU or LXL_MWAIT=0. */
    if (have7 && (c7 & (1u << 4)) && !(off & RT_HW_BIT(HW_MPK))) {      /* OSPKE */
        i64 key = SYS(RT_SYS_PKEY_ALLOC, 0, 0, 0);
        if (key > 0) {                                                 /* free unconditionally */
            i64 fr = SYS(RT_SYS_PKEY_FREE, key, 0, 0);
            if (key <= 15 && fr == 0) caps |= RT_HW_BIT(HW_MPK);
        }
    }
    if (have7 && (c7 & (1u << 5)) && !(off & RT_HW_BIT(HW_WAITPKG))) {  /* WAITPKG */
        if (rt_mwait_selftest(RT_MWAIT_INTEL)) caps |= RT_HW_BIT(HW_WAITPKG);
    }
    if (max_ext >= 0x80000001u && (e1c & (1u << 29)) && !(off & RT_HW_BIT(HW_MWAITX))) {
        if (rt_mwait_selftest(RT_MWAIT_AMD)) caps |= RT_HW_BIT(HW_MWAITX);
    }

    caps &= ~off;
    rt_hw_caps = (caps & RT_HW_OPT_MASK) | RT_HW_BIT(HW_BASE_V3);
}

#ifdef RT_CELLS
/* ---- hardware cache-line waits (RT_CELLS; AMD MONITORX/MWAITX, Intel WAITPKG) ----
   The runtime kind comes from rt_hw_caps, already CPUID- and self-test-gated in rt_hw_init:
   prefer MWAITX when set, else WAITPKG, else the baseline PAUSE loop.  Only the TSC rate is
   calibrated here, once, before any Cell starts. */
static int rt_mwait_kind;
static uint64_t rt_mwait_cycles_per_us;    /* calibrated TSC ticks per us */
#define RT_MWAIT_SLICE_NS 10000            /* check reactor state every <= 10 us */

static inline uint64_t rt_rdtsc(void) {
    unsigned lo, hi;
    __asm__ volatile("rdtsc" : "=a"(lo), "=d"(hi));
    return ((uint64_t)hi << 32) | lo;
}

static void rt_mwait_init(void) {
    rt_mwait_kind = RT_MWAIT_OFF;
    if (rt_hw_caps & RT_HW_BIT(HW_MWAITX)) rt_mwait_kind = RT_MWAIT_AMD;
    else if (rt_hw_caps & RT_HW_BIT(HW_WAITPKG)) rt_mwait_kind = RT_MWAIT_INTEL;
    if (rt_mwait_kind == RT_MWAIT_OFF) return;

    /* Calibrate the TSC rate on the live CPU clock so slice_cycles tracks the
       LXL_SPIN_US wall window even when TSC frequency differs from core MHz. */
    rt_ts t0, t1;
    rt_clock(1, &t0);
    uint64_t c0 = rt_rdtsc();
    int64_t n0 = (int64_t)t0.s * 1000000000 + t0.ns;
    int64_t n1 = n0;
    int spins = 0;
    do {
        rt_clock(1, &t1);
        n1 = (int64_t)t1.s * 1000000000 + t1.ns;
    } while (n1 - n0 < 50000 && ++spins < 100000);
    uint64_t c1 = rt_rdtsc();
    uint64_t dn = n1 > n0 ? (uint64_t)(n1 - n0) : 0;
    uint64_t dc = c1 > c0 ? c1 - c0 : 0;
    uint64_t cpns = dn ? dc * 1000 / dn : 0;
    if (cpns < 100 || cpns > 10000000) cpns = 3800;
    rt_mwait_cycles_per_us = cpns;
}

static inline uint32_t rt_mwait_slice_cycles(int64_t ns) {
    if (ns <= 0) return 1;
    uint64_t cpns = rt_mwait_cycles_per_us ? rt_mwait_cycles_per_us : 3800;
    uint64_t c = (uint64_t)ns * cpns / 1000ull;
    if (c < 500) c = 500;
    if (c > 0xffffffffull) c = 0xffffffffull;
    return (uint32_t)c;
}

static inline void rt_monitor_arm(const void* addr) {
    uint64_t a = (uint64_t)(uintptr_t)addr;
    if (rt_mwait_kind == RT_MWAIT_AMD) {
        __asm__ volatile("mov %0, %%rax\n xor %%ecx, %%ecx\n xor %%edx, %%edx\n .byte 0x0f, 0x01, 0xfa"
                         : : "r"(a) : "rax", "rcx", "rdx", "memory");
    } else if (rt_mwait_kind == RT_MWAIT_INTEL) {
        __asm__ volatile("mov %0, %%rax\n .byte 0xf3, 0x0f, 0xae, 0xf0"
                         : : "r"(a) : "rax", "memory");
    }
}

static inline void rt_monitor_wait_c0(uint32_t cycles) {
    if (rt_mwait_kind == RT_MWAIT_AMD) {
        __asm__ volatile("mov $0xf0, %%eax\n mov $2, %%ecx\n mov %0, %%ebx\n .byte 0x0f, 0x01, 0xfb"
                         : : "r"(cycles) : "rax", "rbx", "rcx", "rdx", "memory");
    } else if (rt_mwait_kind == RT_MWAIT_INTEL) {
        uint64_t deadline = rt_rdtsc() + (uint64_t)cycles;
        uint32_t lo = (uint32_t)deadline, hi = (uint32_t)(deadline >> 32);
        __asm__ volatile("movl $1, %%edi\n .byte 0xf2, 0x0f, 0xae, 0xf7"
                         : : "a"(lo), "d"(hi) : "rdi", "memory");
    }
}
#endif /* RT_CELLS */

/* Tasks (see the end of this file and rt.h): the root task is main's stack. */
#define RT_STACK (256 * 1024)
#define RT_GUARD 4096
struct rt_scope { rt_task* owner; rt_scope* outer; rt_task *tasks, *last; int64_t live; bool closing; };
enum { RT_RUN, RT_PARKED, RT_DONE };
#ifndef RT_CELLS
static rt_task rt_root = {.refs = 1, .deadline = RT_NEVER};
static rt_task* rt_cur = &rt_root;
#endif

#ifndef RT_CELLS
static char* rt_stack_top;
static size_t rt_stack_max;
#endif
static i64 rt_main_tid;         /* a fault on a helper thread (C code, stage C1c) is not ours */
static int64_t rt_loop_pid;                /* the process the event loop's kernel objects belong to */
static void rt_segv(int sig, void* si, void* uc) {
#ifdef RT_CELLS
    if (rt_cell_signal_fault(sig, si, uc)) return;
#endif
    char* a = *(char**)((char*)si + 16);        /* si_addr */
    (void)uc;
    if (rt_par_span) RT_HOOK(segv)(a);          /* a par worker's guard page (design/parallel.md 2.7) */
#ifdef RT_CELLS
    /* sigreturn restores a worker's PKRU. Cell 0 reads keyed state in the handler itself. */
    if (SYS(186, 0, 0, 0) == rt_main_tid)
        rt_sig_pkru_restore();
#endif
    if (SYS(186, 0, 0, 0) == rt_main_tid &&    /* gettid */
        ((a <= rt_stack_top && (size_t)(rt_stack_top - a) <= rt_stack_max + (1 << 20)) ||
         (rt_cur->stk && a >= rt_cur->stk && a < rt_cur->stk + RT_GUARD))) {
        static const char m[] = "Lexell: stack overflow\n";
        rt_flush();
        SYS(S_WRITE, 2, m, sizeof m - 1);
        sys_exit(4);
    }
    struct k_sigaction sa = {0};         /* any other fault: the default action when it repeats */
    SYS4(S_RT_SIGACTION, sig, &sa, 0, 8);
}

/* The CPU check, once at startup: Lexell programs need x86-64-v3 (AVX2, BMI1, BMI2, FMA3, F16C,
   LZCNT, MOVBE, with SSE4.1 and AVX; Intel Haswell, 2013, AMD Excavator, 2015, or later). CPUID
   leaves 0, 1, 7 and 0x80000001 and, when AVX is there, one XGETBV; on a miss, one line on stderr
   and exit code 16. */
static void rt_cpu_check(void) {
    unsigned a = 0, b, c = 0, d;
    __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
    unsigned top = a;
    a = 1; c = 0;
    __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
    unsigned c1 = c;
    unsigned b7 = 0;
    if (top >= 7) {
        a = 7; c = 0;
        __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
        b7 = b;
    }
    a = 0x80000000u; c = 0;
    __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
    unsigned c81 = 0;
    if (a >= 0x80000001u) {
        a = 0x80000001u; c = 0;
        __asm__ volatile("cpuid" : "+a"(a), "=b"(b), "+c"(c), "=d"(d));
        c81 = c;
    }
    const char* miss = 0;
    if (!(c1 >> 19 & 1)) miss = "SSE4.1";
    else if (!(c1 >> 28 & 1) || !(c1 >> 27 & 1)) miss = "AVX";
    else if (!(c1 >> 12 & 1)) miss = "FMA3";
    else if (!(c1 >> 22 & 1)) miss = "MOVBE";
    else if (!(c1 >> 29 & 1)) miss = "F16C";
    else if (!(b7 >> 5 & 1)) miss = "AVX2";
    else if (!(b7 >> 3 & 1)) miss = "BMI1";
    else if (!(b7 >> 8 & 1)) miss = "BMI2";
    else if (!(c81 >> 5 & 1)) miss = "LZCNT";
    else {
        unsigned lo, hi;
        __asm__ volatile("xgetbv" : "=a"(lo), "=d"(hi) : "c"(0));
        if ((lo & 6) != 6) miss = "AVX (the OS does not enable YMM state)";
    }
    if (!miss) return;
    static const char m1[] = "Lexell: this CPU lacks ";
    static const char m2[] = "; Lexell programs need an x86-64-v3 CPU (AVX2, BMI1, BMI2, FMA3, F16C, LZCNT, MOVBE: Intel Haswell, 2013, AMD Excavator, 2015, or later)\n";
    size_t n = 0;
    while (miss[n]) n++;
    SYS(S_WRITE, 2, m1, sizeof m1 - 1); SYS(S_WRITE, 2, miss, n); SYS(S_WRITE, 2, m2, sizeof m2 - 1);
    sys_exit(16);
}

#ifdef RT_CELLS
static void rt_poll_env_cfg(void);
#endif
void rt_init(int argc, char** argv) {
    rt_cpu_check();
    rt_hw_init();
#ifdef RT_CELLS
    rt_keys_init();
    if (!rt_cell_enter(0, 0)) sys_exit(15);
#endif
    static char alt[1 << 16];
    struct { void* sp; int flags; size_t size; } ss = {alt, 0, sizeof alt};
    struct { unsigned long cur, max; } rl;
    struct k_sigaction sa = {0};
    const char* c = getenv("LXL_CHECK");
    rt_check = c && c[0] == '1';
#ifdef RT_CELLS
    heap_init();                                    /* before any Cell allocates */
    rt_heap_slow = false;
#endif
    if (!rt_heap_slow) rt_mheap.inline_ok = !rt_check;
    const char* t = getenv("LXL_THP");
    if (t && t[0] == '0') rt_thp_adv = 15;          /* MADV_NOHUGEPAGE */
    rt_argc = argc; rt_argv = argv;
    rt_at_random = (const unsigned char*)rt_auxval(argv + argc + 1, 25);     /* AT_RANDOM */
    rt_vdso_init(argv + argc + 1);
#ifdef RT_CELLS
    /* The shared lazy hash key is forced here, before any worker Cell can race on it. */
    lxllib_hash_key(0);
    rt_poll_env_cfg();                              /* TSC calibration for the hardware waits */
    rt_wake_membar_init();
#endif
    rt_stack_top = __builtin_frame_address(0);
    rt_main_tid = SYS(186, 0, 0, 0);            /* gettid */
    rt_loop_pid = SYS(39, 0, 0, 0);              /* getpid: whose event loop this is (proc.afterFork) */
    rt_stack_max = SYS(S_GETRLIMIT, 3, &rl, 0) == 0 && rl.cur != ~0UL ? rl.cur : (size_t)1 << 30;
    SYS(S_SIGALTSTACK, &ss, 0, 0);
    sa.handler = rt_segv;
    sa.flags = 4 | 0x08000000 | 0x04000000;      /* SA_SIGINFO | SA_ONSTACK | SA_RESTORER */
    sa.restorer = rt_n_restore;
    SYS4(S_RT_SIGACTION, 11, &sa, 0, 8);
#ifdef RT_CELLS
    SYS4(S_RT_SIGACTION, 7, &sa, 0, 8);   /* SIGBUS, SIGFPE, SIGILL */
    SYS4(S_RT_SIGACTION, 8, &sa, 0, 8);
    SYS4(S_RT_SIGACTION, 4, &sa, 0, 8);
#endif
}

/* The entry: the native program's _start passes the initial stack pointer and its main. */
void rt_n_start(int64_t* sp, void* mainf) {
    int argc = (int)sp[0];
    char** argv = (char**)(sp + 1);
    rt_environ = argv + argc + 1;
    int r = ((int (*)(int, char**))mainf)(argc, argv);
    rt_quit(r);
}

static rt_dfn rt_end_fn;                   /* the program's global drops (task.workers) */
void rt_on_end(rt_dfn f) { rt_end_fn = f; }
static int rt_root_sig;                    /* the signal that cancelled the root (design/signals.md) */
static void rt_sig_raise(int s);
void rt_finish(void) {
    rt_flush();
    rt_rc_done();           /* a dynamic program returns from main into libc's exit, not rt_quit */
    rt_ended = 1;
#ifdef RT_CELLS
    if (rt_check) rt_live += __atomic_load_n(&rt_cells_leaked, __ATOMIC_ACQUIRE) + rt_arena_live_count() + rt_x_live_count();
#endif
    if (rt_check && rt_live != 0) {
        eputs("Lexell: leak: "); eputd(rt_live); eputs(" live objects at exit at runtime\n");
        eflush();
        rt_quit(5);
    }
    if (rt_root_sig) {      /* main unwound from a signal's cancellation: die of it, as C would */
        rt_sig_raise(rt_root_sig);
        rt_quit(128 + rt_root_sig);
    }
}
__attribute__((noreturn)) void rt_exit(int64_t code) {
#ifdef RT_CELLS
    if (RTC()->id != 0) rt_cell_contain_exit(code);
#endif
    if (__builtin_expect(rt_par_span != 0, 0)) { rt_wctx* w = rt_wme(); if (w) RT_HOOK(stop)(w, (int)code, "", 0); }
    rt_flush();
    rt_quit((int)code);
}
__attribute__((noreturn)) void exit(int code) { sys_exit(code); }

/* ---- strings (see rt.h) */

#define RT_SP(s) ((const char*)(s).p)
#define RT_STR_MAX UINT32_MAX
static char rt_empty[1] = "";
/* A new string of len bytes (and the NUL); inline in rt_str_of, whatever else calls rt_str_new
   (gcc stopped inlining it there when the concat functions became its callers: every rt_str_dup
   paid a call more, +1% instructions in jq, json and cmark). */
static inline __attribute__((always_inline)) lxl_str rt_str_mk(int64_t len) {
    if (len == 0) return (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
    if (len < 0 || len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    char* p = rt_alloc((size_t)len + 1);
    p[len] = 0;
    return (lxl_str){.p = p, .cap = (uint32_t)len, .len = (uint32_t)len};
}
lxl_str rt_str_new(int64_t len) { return rt_str_mk(len); }
lxl_str rt_str_of(const char* p, int64_t len) {
    lxl_str s = rt_str_mk(len);
    if (len) memcpy(s.p, p, (size_t)len);
    return s;
}
/* A second owner: static bytes (cap 0) are shared, a heap buffer is copied. Strings have no
   counts (design/owned-str.md), so a par worker copies and frees as any thread does. */
lxl_str rt_str_dup(lxl_str s) { return s.cap == 0 ? s : rt_str_of(RT_SP(s), s.len); }
void rt_str_drop(lxl_str s) { if (s.cap) rt_free(s.p); }
/* strStatic(s): a copy of s whose bytes are never freed, so copies of it share them (cap 0).
   LXL_CHECK does not count them. */
lxl_str rt_str_static(lxl_str s) {
    if (s.cap == 0) return s;
    lxl_str r = rt_str_of(RT_SP(s), s.len);
    if (r.cap && rt_check) rt_live_add(-1);
    r.cap = 0;
    return r;
}
/* Equal lengths and bytes. Up to 16 bytes as two overlapping words of the widest size that fits,
   no memcmp call (identifiers and keys are mostly short); 1 to 3 bytes by the first, middle and
   last, which are all of them; longer by memcmp. */
bool rt_str_eq(lxl_str a, lxl_str b) {
    if (a.len != b.len) return false;
    const unsigned char *p = (const unsigned char*)RT_SP(a), *q = (const unsigned char*)RT_SP(b);
    size_t n = a.len;
    if (p == q) return true;
    if (n <= 16) {
        if (n >= 8) {
            uint64_t x0, y0, x1, y1;
            __builtin_memcpy(&x0, p, 8);
            __builtin_memcpy(&y0, q, 8);
            __builtin_memcpy(&x1, p + n - 8, 8);
            __builtin_memcpy(&y1, q + n - 8, 8);
            return ((x0 ^ y0) | (x1 ^ y1)) == 0;
        }
        if (n >= 4) {
            uint32_t x0, y0, x1, y1;
            __builtin_memcpy(&x0, p, 4);
            __builtin_memcpy(&y0, q, 4);
            __builtin_memcpy(&x1, p + n - 4, 4);
            __builtin_memcpy(&y1, q + n - 4, 4);
            return ((x0 ^ y0) | (x1 ^ y1)) == 0;
        }
        return n == 0 || (p[0] == q[0] && p[n / 2] == q[n / 2] && p[n - 1] == q[n - 1]);
    }
#if defined(__SSE2__)
    if (n <= 32) {
        unsigned m0 = rt_v16_mask(rt_v16_at(p) == rt_v16_at(q));
        unsigned m1 = rt_v16_mask(rt_v16_at(p + n - 16) == rt_v16_at(q + n - 16));
        return (m0 & m1) == 0xffffu;
    }
#endif
    return memcmp(p, q, n) == 0;
}
/* Short strings compared as overlapping big-endian words (matching rt_str_eq), with no
   byte-by-byte loop for 4..16 bytes and no call to memcmp up to 32 bytes. */
int rt_str_cmp(lxl_str a, lxl_str b) {
    int64_t n = a.len < b.len ? a.len : b.len;
    const unsigned char *pa = (const unsigned char*)RT_SP(a), *pb = (const unsigned char*)RT_SP(b);
    if (n <= 16) {
        if (n >= 8) {
            uint64_t x, y;
            __builtin_memcpy(&x, pa, 8);
            __builtin_memcpy(&y, pb, 8);
            if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
            __builtin_memcpy(&x, pa + n - 8, 8);
            __builtin_memcpy(&y, pb + n - 8, 8);
            if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
            return a.len < b.len ? -1 : a.len > b.len;
        }
        if (n >= 4) {
            uint32_t x, y;
            __builtin_memcpy(&x, pa, 4);
            __builtin_memcpy(&y, pb, 4);
            if (x != y) return __builtin_bswap32(x) < __builtin_bswap32(y) ? -1 : 1;
            __builtin_memcpy(&x, pa + n - 4, 4);
            __builtin_memcpy(&y, pb + n - 4, 4);
            if (x != y) return __builtin_bswap32(x) < __builtin_bswap32(y) ? -1 : 1;
            return a.len < b.len ? -1 : a.len > b.len;
        }
        if (n > 0) {
            if (pa[0] != pb[0]) return pa[0] < pb[0] ? -1 : 1;
            if (n > 1) {
                if (pa[1] != pb[1]) return pa[1] < pb[1] ? -1 : 1;
                if (n > 2 && pa[2] != pb[2]) return pa[2] < pb[2] ? -1 : 1;
            }
        }
        return a.len < b.len ? -1 : a.len > b.len;
    }
    if (n <= 32) {
        int64_t i = 0;
        for (; i + 8 <= n; i += 8) {
            uint64_t x, y;
            __builtin_memcpy(&x, pa + i, 8);
            __builtin_memcpy(&y, pb + i, 8);
            if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
        }
        if (i < n) {
            uint64_t x, y;
            __builtin_memcpy(&x, pa + n - 8, 8);
            __builtin_memcpy(&y, pb + n - 8, 8);
            if (x != y) return __builtin_bswap64(x) < __builtin_bswap64(y) ? -1 : 1;
        }
        return a.len < b.len ? -1 : a.len > b.len;
    }
    int c = memcmp(pa, pb, (size_t)n);
    if (c) return c < 0 ? -1 : 1;
    return a.len < b.len ? -1 : a.len > b.len;
}
/* a + b + c ... (3 to 8 parts, check.lxl xChain): the result sized once, each part copied once.
   As the nested rt_str_concat: a lone non-empty part is duplicated (a static one shared).
   Written out per arity, scalar, reading each part's p and len (never a part as one 16-byte
   value: the native caller stores a part passed on the stack as two 8-byte words, and a 16-byte
   load of them cannot be forwarded), and short parts copied inline (opt-experiments.md, 17). */
static int rt_ndig64(uint64_t w);
static char* rt_digits64(char* end, uint64_t w);
/* A part that is an int (check.lxl xChain: x.toStr() or intToStr(x) of an int x): the int in p,
   len 2 and cap 1, which no string has (an owned one has cap >= len, a static one cap 0). Its
   text is written straight into the result: no string of its own. The len and cap word is read
   as one 8-byte load, as the caller stores it (store forwarding). */
#define RT_IPART ((uint64_t)1 << 32 | 2)
static inline __attribute__((always_inline)) bool rt_ipart(lxl_str x) {
    uint64_t w;
    __builtin_memcpy(&w, (const char*)&x + 8, 8);
    return w == RT_IPART;
}
static inline __attribute__((always_inline)) uint64_t rt_ipart_mag(lxl_str x) {
    int64_t v = (int64_t)(intptr_t)x.p;
    return v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
}
/* The length of an int part's text. */
static __attribute__((noinline)) int64_t rt_ipart_len(lxl_str x) {
    return rt_ndig64(rt_ipart_mag(x)) + ((intptr_t)x.p < 0);
}
static inline __attribute__((always_inline)) int64_t rt_part_len(lxl_str x) {
    return rt_ipart(x) ? rt_ipart_len(x) : (int64_t)x.len;
}
/* A part that is not a string of at most 16 bytes, written at q: an int part's text, or a
   longer string by memcpy; returns the end. */
static __attribute__((noinline)) char* rt_cat_slow(char* q, lxl_str x, int64_t n) {
    if (rt_ipart(x)) {
        rt_digits64(q + n, rt_ipart_mag(x));
        if ((intptr_t)x.p < 0) q[0] = '-';
        return q + n;
    }
    memcpy(q, RT_SP(x), x.len);
    return q + x.len;
}
/* Part x, of length len (rt_part_len, counted once), written at q; returns the end. A string of
   at most 16 bytes inline: two overlapping 8-byte (or 4-byte) copies, or up to 3 single bytes. */
static inline __attribute__((always_inline)) char* rt_cat_put(char* q, lxl_str x, int64_t len) {
    uint32_t n = x.len;
    if (__builtin_expect(n > 16 || rt_ipart(x), 0)) return rt_cat_slow(q, x, len);
    const char* p = RT_SP(x);
    if (n >= 8) {
        uint64_t u, v;
        __builtin_memcpy(&u, p, 8);
        __builtin_memcpy(&v, p + n - 8, 8);
        __builtin_memcpy(q, &u, 8);
        __builtin_memcpy(q + n - 8, &v, 8);
    } else if (n >= 4) {
        uint32_t u, v;
        __builtin_memcpy(&u, p, 4);
        __builtin_memcpy(&v, p + n - 4, 4);
        __builtin_memcpy(q, &u, 4);
        __builtin_memcpy(q + n - 4, &v, 4);
    } else if (n) {
        q[0] = p[0];
        q[n / 2] = p[n / 2];
        q[n - 1] = p[n - 1];
    }
    return q + n;
}
/* The rare case of at most one non-empty part, out of line. */
static __attribute__((noinline, cold)) lxl_str rt_cat_lone(lxl_str x) {
    return rt_ipart(x) ? rt_int_to_str((int64_t)(intptr_t)x.p) : rt_str_dup(x);
}
/* a + b; either may be an int part (a chain of + joined early to two parts, check.lxl xChain). */
lxl_str rt_str_concat(lxl_str a, lxl_str b) {
    if (b.len == 0) return rt_cat_lone(a);
    if (a.len == 0) return rt_cat_lone(b);
    int64_t la = rt_part_len(a), lb = rt_part_len(b);
    lxl_str s = rt_str_new(la + lb);
    rt_cat_put(rt_cat_put(s.p, a, la), b, lb);
    return s;
}
lxl_str rt_str_concat3(lxl_str a, lxl_str b, lxl_str c) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); return rt_cat_lone(c); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c);
    lxl_str s = rt_str_new(la + lb + lc);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    return s;
}
lxl_str rt_str_concat4(lxl_str a, lxl_str b, lxl_str c, lxl_str d) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); return rt_cat_lone(d); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d);
    lxl_str s = rt_str_new(la + lb + lc + ld);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    q = rt_cat_put(q, d, ld);
    return s;
}
lxl_str rt_str_concat5(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); return rt_cat_lone(e); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e);
    lxl_str s = rt_str_new(la + lb + lc + ld + le);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    q = rt_cat_put(q, d, ld);
    q = rt_cat_put(q, e, le);
    return s;
}
lxl_str rt_str_concat6(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); return rt_cat_lone(f); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    q = rt_cat_put(q, d, ld);
    q = rt_cat_put(q, e, le);
    q = rt_cat_put(q, f, lf);
    return s;
}
lxl_str rt_str_concat7(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) + (g.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); if (f.len) return rt_cat_lone(f); return rt_cat_lone(g); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f), lg = rt_part_len(g);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf + lg);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    q = rt_cat_put(q, d, ld);
    q = rt_cat_put(q, e, le);
    q = rt_cat_put(q, f, lf);
    q = rt_cat_put(q, g, lg);
    return s;
}
lxl_str rt_str_concat8(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g, lxl_str h) {
    if (__builtin_expect((a.len != 0) + (b.len != 0) + (c.len != 0) + (d.len != 0) + (e.len != 0) + (f.len != 0) + (g.len != 0) + (h.len != 0) <= 1, 0)) { if (a.len) return rt_cat_lone(a); if (b.len) return rt_cat_lone(b); if (c.len) return rt_cat_lone(c); if (d.len) return rt_cat_lone(d); if (e.len) return rt_cat_lone(e); if (f.len) return rt_cat_lone(f); if (g.len) return rt_cat_lone(g); return rt_cat_lone(h); }
    int64_t la = rt_part_len(a), lb = rt_part_len(b), lc = rt_part_len(c), ld = rt_part_len(d), le = rt_part_len(e), lf = rt_part_len(f), lg = rt_part_len(g), lh = rt_part_len(h);
    lxl_str s = rt_str_new(la + lb + lc + ld + le + lf + lg + lh);
    char* q = s.p;
    q = rt_cat_put(q, a, la);
    q = rt_cat_put(q, b, lb);
    q = rt_cat_put(q, c, lc);
    q = rt_cat_put(q, d, ld);
    q = rt_cat_put(q, e, le);
    q = rt_cat_put(q, f, lf);
    q = rt_cat_put(q, g, lg);
    q = rt_cat_put(q, h, lh);
    return s;
}
/* s += b on an owned string (design/consistency.md): appended in place when the buffer has room,
   else into a new buffer of at least twice the capacity, so n appends cost O(total length). A b
   inside s's own buffer is copied first through a new string. */
void rt_str_append_to(lxl_str* s, lxl_str b) {
    if (b.len == 0) return;
    int64_t n = (int64_t)s->len + b.len;
    if (n > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    const char* bp = RT_SP(b);
    if (s->cap && bp >= s->p && bp <= s->p + s->cap) {
        lxl_str t = rt_str_concat(*s, b);
        rt_str_drop(*s);
        *s = t;
        return;
    }
    if (s->cap >= n) {
        memcpy(s->p + s->len, bp, (size_t)b.len);
        s->len = (uint32_t)n;
        s->p[n] = 0;
        return;
    }
    int64_t nc = (int64_t)s->cap * 2;
    if (nc < n) nc = n;
    if (nc < 16) nc = 16;
    if (nc > (int64_t)RT_STR_MAX) nc = n;
    char* q = rt_alloc((size_t)nc + 1);
    memcpy(q, RT_SP(*s), (size_t)s->len);
    memcpy(q + s->len, bp, (size_t)b.len);
    q[n] = 0;
    if (s->cap) rt_free(s->p);
    s->p = q;
    s->cap = (uint32_t)nc;
    s->len = (uint32_t)n;
}
/* s.addByte(c) and s.clear() (design/consistency.md): in place, as s += x. clear keeps a heap
   buffer for the next appends. */
void rt_str_append_byte(lxl_str* s, uint8_t c) {
    if (s->cap > s->len) {          /* room in the buffer (cap + 1 bytes, the last for the NUL) */
        s->p[s->len++] = (char)c;
        s->p[s->len] = 0;
        return;
    }
    char b[2] = {(char)c, 0};
    rt_str_append_to(s, (lxl_str){.p = b, .cap = 0, .len = 1});
}
void rt_str_clear(lxl_str* s) {
    if (s->cap) { s->len = 0; s->p[0] = 0; return; }
    *s = (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
}
/* s.bytes() (design/consistency.md): the string's bytes as a borrowed slice, no copy. */
lxl_slice rt_str_bytes(lxl_str s) { return (lxl_slice){s.p, (int64_t)s.len}; }
uint8_t rt_str_byte(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i >= s.len) rt_trap(3, "string index out of range", w);
    return (uint8_t)RT_SP(s)[i];
}
uint64_t rt_str_word(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i > (int64_t)s.len - 8) rt_trap(3, "string index out of range", w);
    uint64_t v; __builtin_memcpy(&v, RT_SP(s) + i, 8); return v;
}
lxl_str rt_str_sub(lxl_str s, int64_t a, int64_t b, const char* w) {
    if (a < 0 || b < a || b > s.len) rt_trap(3, "string slice out of range", w);
    if (s.cap == 0) return (lxl_str){.p = s.p + a, .cap = 0, .len = (uint32_t)(b - a)};
    return rt_str_of(RT_SP(s) + a, b - a);
}
lxl_str rt_str_view(lxl_str s, int64_t a, int64_t b, const char* w) {
    if (a < 0 || b < a || b > s.len) rt_trap(3, "string slice out of range", w);
    return (lxl_str){.p = s.p + a, .cap = s.cap, .len = (uint32_t)(b - a)};
}
/* Searching (the regex prefilters): the first index >= from in s of the byte c, of any byte of
   set, or of the string n; -1 when there is none (from < 0 counts as 0). With SSE2 the loops
   look at 16 bytes a step. A string is found by two of its bytes, the rarest by rt_byte_rank,
   compared at once over 16 positions and only then the whole string: the "packed pair"
   search of Rust's memchr crate (Unlicense or MIT, used under MIT; Copyright Andrew Gallant). */
static const uint8_t rt_byte_rank[256] = {   /* 0 rarest .. 255 most common, in Lexell's sources */
    105,   0,   1,   2,   3,   4,   5,   6,   7, 163, 247,   8,   9, 150,  10,  11,
     12,  13,  14,  15,  16,  17,  18,  19,  20,  21,  22,  23,  24,  25,  26,  27,
    255, 176, 230, 173, 164, 175, 199, 210, 244, 243, 182, 201, 240, 228, 237, 222,
    245, 235, 225, 216, 219, 215, 211, 220, 209, 221, 232, 200, 180, 226, 183, 167,
    160, 202, 190, 197, 196, 205, 193, 174, 178, 184, 159, 170, 186, 181, 187, 188,
    185, 165, 191, 198, 195, 177, 172, 171, 169, 168, 166, 206, 218, 203, 161, 212,
    208, 250, 229, 239, 238, 254, 234, 217, 227, 249, 179, 213, 242, 231, 252, 246,
    236, 194, 251, 248, 253, 233, 214, 204, 241, 207, 192, 224, 189, 223, 162,  28,
    155, 124, 146, 133, 118,  29, 140,  30, 135, 142,  31,  32,  33,  34,  35,  36,
     37,  38, 144, 152, 141,  39, 106, 145, 149,  40,  41,  42, 107,  43,  44, 148,
    125, 108,  45, 119, 136, 128, 109, 153,  46, 154, 120,  47, 143, 137,  48, 121,
     49, 110, 122,  50, 111, 151, 126,  51, 112,  52, 127, 113, 129, 130,  53, 131,
     54,  55, 156, 157,  56, 114,  57,  58,  59,  60,  61,  62, 123,  63, 134, 139,
    132,  64,  65,  66,  67,  68,  69,  70,  71,  72,  73,  74,  75,  76,  77,  78,
     79,  80, 158, 115, 116,  81,  82,  83,  84,  85,  86,  87,  88,  89,  90, 138,
    147,  91,  92,  93,  94,  95,  96,  97,  98,  99, 100, 101, 102, 103, 104, 117,
};
/* AVX-512 masked-tail 64-byte scan kernels (design/hw-accel.md 3, Track D).
   Every kernel here is target-attributed and called only when HW_AVX512 is set, so the
   baseline runtime and rt_init never execute EVEX/zmm.  Full 64-byte blocks are unaligned
   loads; the final < 64 bytes always use a masked load (vmovdqu8 zmm{k}{z}, [p]) so a scan
   never reads past the end of the string or across a page boundary. */
#if defined(__AVX2__)
#define RT_SCAN512_TGT "avx512f,avx512bw,avx512vl"
#define RT_SCAN512_MIN 64
#define RT_SCAN512_SET_MIN 1024       /* the nibble-LUT setup breaks even near 1 KiB */
typedef char rt_v64b __attribute__((vector_size(64)));
typedef unsigned short rt_v32u16b __attribute__((vector_size(64)));
typedef unsigned long long rt_v8u64b __attribute__((vector_size(64)));
__attribute__((target(RT_SCAN512_TGT)))
static inline rt_v64b rt_scan512_at(const char* p) { rt_v64b v; __builtin_memcpy(&v, p, 64); return v; }
__attribute__((target(RT_SCAN512_TGT)))
static inline rt_v64b rt_scan512_at_mask(const char* p, unsigned long long k) {
    rt_v64b z = {0};
    return __builtin_ia32_loaddquqi512_mask(p, z, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline rt_v64b rt_scan512_of(uint8_t c) { rt_v64b v = {0}; return v + (char)c; }
__attribute__((target(RT_SCAN512_TGT)))
static inline rt_v64b rt_scan512_shuf(rt_v64b tab, rt_v64b idx, unsigned long long k) {
    rt_v64b z = {0};
    return __builtin_ia32_pshufb512_mask(tab, idx, z, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_eq(rt_v64b a, rt_v64b b, unsigned long long k) {
    return __builtin_ia32_pcmpeqb512_mask(a, b, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_ltu(rt_v64b a, rt_v64b b, unsigned long long k) {
    return __builtin_ia32_ucmpb512_mask(a, b, 1, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_geu(rt_v64b a, rt_v64b b, unsigned long long k) {
    return __builtin_ia32_ucmpb512_mask(a, b, 5, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_lts(rt_v64b a, rt_v64b b, unsigned long long k) {
    return __builtin_ia32_pcmpgtb512_mask(b, a, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_test(rt_v64b a, rt_v64b b, unsigned long long k) {
    return (unsigned long long)__builtin_ia32_ptestmb512(a, b, k);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_or(unsigned long long a, unsigned long long b) {
    return (unsigned long long)__builtin_ia32_kordi((unsigned long long)a, (unsigned long long)b);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_and(unsigned long long a, unsigned long long b) {
    return (unsigned long long)__builtin_ia32_kanddi((unsigned long long)a, (unsigned long long)b);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_not(unsigned long long a) {
    return (unsigned long long)__builtin_ia32_knotdi((unsigned long long)a);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline int rt_scan512_empty(unsigned long long m) {
    return (int)__builtin_ia32_kortestzdi((unsigned long long)m, (unsigned long long)m);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline int rt_scan512_full(unsigned long long m) {
    return (int)__builtin_ia32_kortestcdi((unsigned long long)m, (unsigned long long)m);
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_set2(rt_v64b v, rt_v64b a, rt_v64b b, unsigned long long k) {
    return rt_scan512_or(rt_scan512_eq(v, a, k), rt_scan512_eq(v, b, k));
}
__attribute__((target(RT_SCAN512_TGT)))
static inline unsigned long long rt_scan512_set4(rt_v64b v, rt_v64b a, rt_v64b b, rt_v64b c, rt_v64b d,
                                                 unsigned long long k) {
    return rt_scan512_or(rt_scan512_or(rt_scan512_eq(v, a, k), rt_scan512_eq(v, b, k)),
                         rt_scan512_or(rt_scan512_eq(v, c, k), rt_scan512_eq(v, d, k)));
}

__attribute__((target(RT_SCAN512_TGT)))
static int64_t rt_find1_avx512(const char* s, int64_t from, int64_t n, uint8_t c) {
    const char* b = s + from;
    int64_t len = n - from;
    rt_v64b vc = rt_scan512_of(c);
    int64_t i = 0;
    for (; i + 128 <= len; i += 128) {
        unsigned long long m0 = rt_scan512_eq(rt_scan512_at(b + i), vc, ~0ULL);
        unsigned long long m1 = rt_scan512_eq(rt_scan512_at(b + i + 64), vc, ~0ULL);
        unsigned long long m = rt_scan512_or(m0, m1);
        if (rt_scan512_empty(m)) continue;
        if (!rt_scan512_empty(m0)) return from + i + (int64_t)__builtin_ctzll(m0);
        return from + i + 64 + (int64_t)__builtin_ctzll(m1);
    }
    for (; i + 64 <= len; i += 64) {
        unsigned long long m = rt_scan512_eq(rt_scan512_at(b + i), vc, ~0ULL);
        if (rt_scan512_empty(m)) continue;
        return from + i + (int64_t)__builtin_ctzll(m);
    }
    int64_t rem = len - i;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        unsigned long long m = rt_scan512_eq(rt_scan512_at_mask(b + i, mk), vc, mk);
        if (m) return from + i + (int64_t)__builtin_ctzll(m);
    }
    return -1;
}

__attribute__((target(RT_SCAN512_TGT)))
static int64_t rt_find_set_avx512(const char* s, int64_t from, int64_t n, const char* set, int64_t k) {
    const char* b = s + from;
    int64_t len = n - from;
    /* One vpshufb nibble lookup per 64 bytes: low/high nibble tables map each set byte j
       to bit j, so (lowLUT[c & 15] & highLUT[c >> 4]) != 0 iff c is in set (k <= 4). */
    uint64_t l0 = 0, l1 = 0, h0 = 0, h1 = 0;
    for (int64_t j = 0; j < k; j++) {
        uint8_t c = (uint8_t)set[j];
        uint64_t bit = (uint64_t)1 << j;
        unsigned ln = c & 15, hn = c >> 4;
        if (ln < 8) l0 |= bit << (ln * 8); else l1 |= bit << ((ln - 8) * 8);
        if (hn < 8) h0 |= bit << (hn * 8); else h1 |= bit << ((hn - 8) * 8);
    }
    rt_v64b lowv = (rt_v64b)(rt_v8u64b){l0, l1, l0, l1, l0, l1, l0, l1};
    rt_v64b highv = (rt_v64b)(rt_v8u64b){h0, h1, h0, h1, h0, h1, h0, h1};
    rt_v64b m0f = rt_scan512_of(0x0f);
    int64_t i = 0;
    for (; i + 128 <= len; i += 128) {
        rt_v64b v0 = rt_scan512_at(b + i);
        rt_v64b h0v = (rt_v64b)(((rt_v32u16b)v0) >> 4) & m0f;
        unsigned long long nz0 = rt_scan512_test(rt_scan512_shuf(lowv, v0 & m0f, ~0ULL),
                                                 rt_scan512_shuf(highv, h0v, ~0ULL), ~0ULL);
        rt_v64b v1 = rt_scan512_at(b + i + 64);
        rt_v64b h1v = (rt_v64b)(((rt_v32u16b)v1) >> 4) & m0f;
        unsigned long long nz1 = rt_scan512_test(rt_scan512_shuf(lowv, v1 & m0f, ~0ULL),
                                                 rt_scan512_shuf(highv, h1v, ~0ULL), ~0ULL);
        if (rt_scan512_empty(rt_scan512_or(nz0, nz1))) continue;
        if (!rt_scan512_empty(nz0)) return from + i + (int64_t)__builtin_ctzll(nz0);
        return from + i + 64 + (int64_t)__builtin_ctzll(nz1);
    }
    for (; i + 64 <= len; i += 64) {
        rt_v64b v = rt_scan512_at(b + i);
        rt_v64b hv = (rt_v64b)(((rt_v32u16b)v) >> 4) & m0f;
        unsigned long long nz = rt_scan512_test(rt_scan512_shuf(lowv, v & m0f, ~0ULL),
                                                rt_scan512_shuf(highv, hv, ~0ULL), ~0ULL);
        if (rt_scan512_empty(nz)) continue;
        return from + i + (int64_t)__builtin_ctzll(nz);
    }
    int64_t rem = len - i;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        rt_v64b v = rt_scan512_at_mask(b + i, mk);
        rt_v64b hv = (rt_v64b)(((rt_v32u16b)v) >> 4) & m0f;
        unsigned long long nz = rt_scan512_test(rt_scan512_shuf(lowv, v & m0f, mk),
                                                rt_scan512_shuf(highv, hv, mk), mk);
        if (!rt_scan512_empty(nz)) return from + i + (int64_t)__builtin_ctzll(nz);
    }
    return -1;
}

/* Verify the packed-pair candidates of one block on the rare match path. */
__attribute__((noinline))
static int64_t rt_find_str_bits(const char* s, int64_t base, unsigned long long m, int64_t last_abs,
                                const char* t, int64_t k) {
    while (m) {
        int64_t c = base + (int64_t)__builtin_ctzll(m);
        if (c <= last_abs && (k == 2 || memcmp(s + c, t, (size_t)k) == 0)) return c;
        m &= m - 1;
    }
    return -1;
}
__attribute__((target(RT_SCAN512_TGT)))
static int64_t rt_find_str_avx512(const char* s, int64_t from, int64_t n, const char* t, int64_t k,
                                  int64_t i1, int64_t i2) {
    const char* b = s + from;
    int64_t len = n - from;
    int64_t last = len - k;
    int64_t hi = i1 > i2 ? i1 : i2;
    int64_t last_abs = from + last;
    rt_v64b w1 = rt_scan512_of((uint8_t)t[i1]), w2 = rt_scan512_of((uint8_t)t[i2]);
    int64_t i = 0;
    /* Scan on the rarest needle byte first; the second byte (and full memcmp) runs only
       for the few blocks where that byte occurs. */
    for (; i + hi + 128 <= len; i += 128) {
        unsigned long long m0 = rt_scan512_eq(rt_scan512_at(b + i + i1), w1, ~0ULL);
        unsigned long long m1 = rt_scan512_eq(rt_scan512_at(b + i + 64 + i1), w1, ~0ULL);
        if (rt_scan512_empty(rt_scan512_or(m0, m1))) continue;
        if (!rt_scan512_empty(m0)) {
            unsigned long long m = rt_scan512_and(m0, rt_scan512_eq(rt_scan512_at(b + i + i2), w2, ~0ULL));
            if (!rt_scan512_empty(m)) {
                int64_t c = rt_find_str_bits(s, from + i, m, last_abs, t, k);
                if (c >= 0) return c;
            }
        }
        if (!rt_scan512_empty(m1)) {
            unsigned long long m = rt_scan512_and(m1, rt_scan512_eq(rt_scan512_at(b + i + 64 + i2), w2, ~0ULL));
            if (!rt_scan512_empty(m)) {
                int64_t c = rt_find_str_bits(s, from + i + 64, m, last_abs, t, k);
                if (c >= 0) return c;
            }
        }
    }
    for (; i + hi + 64 <= len; i += 64) {
        unsigned long long m = rt_scan512_eq(rt_scan512_at(b + i + i1), w1, ~0ULL);
        if (rt_scan512_empty(m)) continue;
        m = rt_scan512_and(m, rt_scan512_eq(rt_scan512_at(b + i + i2), w2, ~0ULL));
        if (rt_scan512_empty(m)) continue;
        int64_t c = rt_find_str_bits(s, from + i, m, last_abs, t, k);
        if (c >= 0) return c;
    }
    int64_t rem = last - i + 1;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        unsigned long long m = rt_scan512_eq(rt_scan512_at_mask(b + i + i1, mk), w1, mk);
        if (!rt_scan512_empty(m)) {
            m = rt_scan512_and(m, rt_scan512_eq(rt_scan512_at_mask(b + i + i2, mk), w2, mk));
            if (!rt_scan512_empty(m)) {
                int64_t c = rt_find_str_bits(s, from + i, m, last_abs, t, k);
                if (c >= 0) return c;
            }
        }
    }
    return -1;
}

__attribute__((target(RT_SCAN512_TGT)))
static int64_t rt_find_pair_avx512(const char* s, int64_t from, int64_t n,
                                   int64_t i1, const char* s1, int64_t k1, int64_t i2, const char* s2, int64_t k2) {
    /* Scan the smaller set first; the other set is checked only on a primary hit. */
    if (k1 > k2) {
        int64_t ti = i1; i1 = i2; i2 = ti;
        const char* ts = s1; s1 = s2; s2 = ts;
        int64_t tk = k1; k1 = k2; k2 = tk;
    }
    const char* b = s + from;
    int64_t len = n - from;
    int64_t hi = i1 > i2 ? i1 : i2;
    int64_t last = len - 1 - hi;
    rt_v64b a0 = rt_scan512_of((uint8_t)s1[0]), a1 = rt_scan512_of((uint8_t)s1[k1 > 1 ? 1 : 0]);
    rt_v64b a2 = rt_scan512_of((uint8_t)s1[k1 > 2 ? 2 : 0]), a3 = rt_scan512_of((uint8_t)s1[k1 > 3 ? 3 : 0]);
    rt_v64b b0 = rt_scan512_of((uint8_t)s2[0]), b1 = rt_scan512_of((uint8_t)s2[k2 > 1 ? 1 : 0]);
    rt_v64b b2 = rt_scan512_of((uint8_t)s2[k2 > 2 ? 2 : 0]), b3 = rt_scan512_of((uint8_t)s2[k2 > 3 ? 3 : 0]);
    int p2 = k1 <= 2, q2 = k2 <= 2;
    int64_t i = 0;
    for (; i + 128 <= last + 1; i += 128) {
        unsigned long long m0 = p2 ? rt_scan512_set2(rt_scan512_at(b + i + i1), a0, a1, ~0ULL)
                                   : rt_scan512_set4(rt_scan512_at(b + i + i1), a0, a1, a2, a3, ~0ULL);
        unsigned long long m1 = p2 ? rt_scan512_set2(rt_scan512_at(b + i + 64 + i1), a0, a1, ~0ULL)
                                   : rt_scan512_set4(rt_scan512_at(b + i + 64 + i1), a0, a1, a2, a3, ~0ULL);
        if (rt_scan512_empty(rt_scan512_or(m0, m1))) continue;
        if (!rt_scan512_empty(m0)) {
            unsigned long long sm = q2 ? rt_scan512_set2(rt_scan512_at(b + i + i2), b0, b1, ~0ULL)
                                       : rt_scan512_set4(rt_scan512_at(b + i + i2), b0, b1, b2, b3, ~0ULL);
            unsigned long long m = rt_scan512_and(m0, sm);
            if (!rt_scan512_empty(m)) return from + i + (int64_t)__builtin_ctzll(m);
        }
        if (!rt_scan512_empty(m1)) {
            unsigned long long sm = q2 ? rt_scan512_set2(rt_scan512_at(b + i + 64 + i2), b0, b1, ~0ULL)
                                       : rt_scan512_set4(rt_scan512_at(b + i + 64 + i2), b0, b1, b2, b3, ~0ULL);
            unsigned long long m = rt_scan512_and(m1, sm);
            if (!rt_scan512_empty(m)) return from + i + 64 + (int64_t)__builtin_ctzll(m);
        }
    }
    for (; i + 64 <= last + 1; i += 64) {
        unsigned long long m = p2 ? rt_scan512_set2(rt_scan512_at(b + i + i1), a0, a1, ~0ULL)
                                  : rt_scan512_set4(rt_scan512_at(b + i + i1), a0, a1, a2, a3, ~0ULL);
        if (rt_scan512_empty(m)) continue;
        unsigned long long sm = q2 ? rt_scan512_set2(rt_scan512_at(b + i + i2), b0, b1, ~0ULL)
                                   : rt_scan512_set4(rt_scan512_at(b + i + i2), b0, b1, b2, b3, ~0ULL);
        m = rt_scan512_and(m, sm);
        if (!rt_scan512_empty(m)) return from + i + (int64_t)__builtin_ctzll(m);
    }
    int64_t rem = last - i + 1;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        unsigned long long m = p2 ? rt_scan512_set2(rt_scan512_at_mask(b + i + i1, mk), a0, a1, mk)
                                  : rt_scan512_set4(rt_scan512_at_mask(b + i + i1, mk), a0, a1, a2, a3, mk);
        if (!rt_scan512_empty(m)) {
            unsigned long long sm = q2 ? rt_scan512_set2(rt_scan512_at_mask(b + i + i2, mk), b0, b1, mk)
                                       : rt_scan512_set4(rt_scan512_at_mask(b + i + i2, mk), b0, b1, b2, b3, mk);
            m = rt_scan512_and(m, sm);
            if (!rt_scan512_empty(m)) return from + i + (int64_t)__builtin_ctzll(m);
        }
    }
    return -1;
}

/* Branchless odd-backslash-run masking and prefix XOR (the same 64-bit arithmetic as
   json_scan.findEscaped64/prefixXor64, used by the JSON scan helpers below). */
static inline uint64_t rt_json_find_escaped64(uint64_t bs, uint64_t* prevEsc) {
    uint64_t pe = *prevEsc;
    if (bs == 0) { *prevEsc = 0; return pe; }
    uint64_t bsNoPrev = bs & ~pe;
    uint64_t starts = bsNoPrev & ~(bsNoPrev << 1);
    uint64_t evenCarries = bsNoPrev + (starts & 0x5555555555555555ULL);
    uint64_t oddStarts = starts & 0xAAAAAAAAAAAAAAAAULL;
    uint64_t oddSum = bsNoPrev + oddStarts;
    *prevEsc = oddSum < bsNoPrev ? 1 : 0;
    uint64_t oddCarries = oddSum | pe;
    return ((evenCarries & 0xAAAAAAAAAAAAAAAAULL) | (oddCarries & 0x5555555555555555ULL)) & ~bs;
}
static inline uint64_t rt_json_prefix_xor64(uint64_t x) {
    x ^= x << 1;
    x ^= x << 2;
    x ^= x << 4;
    x ^= x << 8;
    x ^= x << 16;
    x ^= x << 32;
    return x;
}

/* JSON scan helpers for json_scan.lxl.  Each returns -1 (skip space) or -2 (the other three)
   when HW_AVX512 is clear so the pure-Lexell AVX2/scalar path runs and produces the same
   result; the final < 64 bytes use masked loads so no buffer is over-read. */
__attribute__((target(RT_SCAN512_TGT)))
int64_t lxllib_json_skip_space(const void* sp, int64_t pos, int64_t n) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return -1;
    if (pos < 0 || pos > n) return -1;
    const char* s = (const char*)sp;
    int64_t i = pos;
    if (i >= n) return n;
    if ((uint8_t)s[i] > ' ') return i;
    if (s[i] != ' ' && s[i] != '\t' && s[i] != '\n' && s[i] != '\r') return i;
    i += 1;
    if (i < n && (uint8_t)s[i] > ' ') return i;
    rt_v64b wlut = {
        0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x0a, 0, 0, 0x0d, 0, 0,
        0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x0a, 0, 0, 0x0d, 0, 0,
        0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x0a, 0, 0, 0x0d, 0, 0,
        0x20, 0, 0, 0, 0, 0, 0, 0, 0, 0x09, 0x0a, 0, 0, 0x0d, 0, 0
    };
    for (; i + 64 <= n; i += 64) {
        rt_v64b v = rt_scan512_at(s + i);
        unsigned long long wsm = rt_scan512_eq(v, rt_scan512_shuf(wlut, v, ~0ULL), ~0ULL);
        if (rt_scan512_full(wsm)) continue;
        return i + (int64_t)__builtin_ctzll(rt_scan512_not(wsm));
    }
    int64_t rem = n - i;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        rt_v64b v = rt_scan512_at_mask(s + i, mk);
        unsigned long long wsm = rt_scan512_eq(v, rt_scan512_shuf(wlut, v, mk), mk);
        unsigned long long m = (~wsm) & mk;
        if (m) return i + (int64_t)__builtin_ctzll(m);
    }
    return n;
}

__attribute__((target(RT_SCAN512_TGT)))
int64_t lxllib_json_scan_plain_ascii(const void* sp, int64_t pos, int64_t n) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return -2;
    if (pos < 0 || pos > n) return -2;
    const char* s = (const char*)sp;
    int64_t i = pos;
    if (i >= n) return -1;
    rt_v64b vq = rt_scan512_of('"'), vb = rt_scan512_of('\\');
    rt_v64b vlo = rt_scan512_of(0x20);
    for (; i + 128 <= n; i += 128) {
        rt_v64b v0 = rt_scan512_at(s + i);
        unsigned long long m0 = rt_scan512_or(rt_scan512_or(rt_scan512_eq(v0, vq, ~0ULL), rt_scan512_eq(v0, vb, ~0ULL)),
                                              rt_scan512_lts(v0, vlo, ~0ULL));
        rt_v64b v1 = rt_scan512_at(s + i + 64);
        unsigned long long m1 = rt_scan512_or(rt_scan512_or(rt_scan512_eq(v1, vq, ~0ULL), rt_scan512_eq(v1, vb, ~0ULL)),
                                              rt_scan512_lts(v1, vlo, ~0ULL));
        if (rt_scan512_empty(rt_scan512_or(m0, m1))) continue;
        if (!rt_scan512_empty(m0)) {
            int64_t hit = i + (int64_t)__builtin_ctzll(m0);
            return s[hit] == '"' ? hit : -1;
        }
        int64_t hit = i + 64 + (int64_t)__builtin_ctzll(m1);
        return s[hit] == '"' ? hit : -1;
    }
    for (; i + 64 <= n; i += 64) {
        rt_v64b v = rt_scan512_at(s + i);
        unsigned long long m = rt_scan512_or(rt_scan512_or(rt_scan512_eq(v, vq, ~0ULL), rt_scan512_eq(v, vb, ~0ULL)),
                                             rt_scan512_lts(v, vlo, ~0ULL));
        if (rt_scan512_empty(m)) continue;
        int64_t hit = i + (int64_t)__builtin_ctzll(m);
        return s[hit] == '"' ? hit : -1;
    }
    int64_t rem = n - i;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        rt_v64b v = rt_scan512_at_mask(s + i, mk);
        unsigned long long m = rt_scan512_or(rt_scan512_or(rt_scan512_eq(v, vq, mk), rt_scan512_eq(v, vb, mk)),
                               rt_scan512_lts(v, vlo, mk));
        if (!rt_scan512_empty(m)) {
            int64_t hit = i + (int64_t)__builtin_ctzll(m);
            return s[hit] == '"' ? hit : -1;
        }
    }
    return -1;
}

__attribute__((target(RT_SCAN512_TGT)))
int64_t lxllib_json_skip_string(const void* sp, int64_t pos, int64_t n) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return -2;
    if (pos < 0 || pos > n) return -2;
    const char* s = (const char*)sp;
    int64_t at = pos;
    rt_v64b vq = rt_scan512_of('"'), vb = rt_scan512_of('\\');
    uint64_t prevEsc = 0;
    for (; at + 64 <= n; at += 64) {
        rt_v64b v = rt_scan512_at(s + at);
        uint64_t q = rt_scan512_eq(v, vq, ~0ULL);
        uint64_t bs = rt_scan512_eq(v, vb, ~0ULL);
        uint64_t unq = q & ~rt_json_find_escaped64(bs, &prevEsc);
        if (unq) return at + (int64_t)__builtin_ctzll(unq) + 1;
    }
    int64_t rem = n - at;
    if (rem > 0) {
        unsigned long long mk = (1ULL << rem) - 1;
        rt_v64b v = rt_scan512_at_mask(s + at, mk);
        uint64_t q = rt_scan512_eq(v, vq, mk);
        uint64_t bs = rt_scan512_eq(v, vb, mk);
        uint64_t unq = q & ~rt_json_find_escaped64(bs, &prevEsc);
        if (unq) return at + (int64_t)__builtin_ctzll(unq) + 1;
    }
    return -1;
}

__attribute__((target(RT_SCAN512_TGT)))
int64_t lxllib_json_skip_container(const void* sp, int64_t pos, int64_t n) {
    if (!(rt_hw_caps & RT_HW_BIT(HW_AVX512))) return -2;
    if (pos < 0 || pos > n) return -2;
    const char* s = (const char*)sp;
    rt_v64b vq = rt_scan512_of('"'), vb = rt_scan512_of('\\'), v20 = rt_scan512_of(0x20);
    rt_v64b vopen = rt_scan512_of('{'), vclose = rt_scan512_of('}');
    uint64_t prevEsc = 0, inStr = 0;
    int64_t depth = 0;
    int64_t at = pos;
    while (at + 64 <= n) {
        rt_v64b v = rt_scan512_at(s + at);
        uint64_t q = rt_scan512_eq(v, vq, ~0ULL);
        uint64_t bs = rt_scan512_eq(v, vb, ~0ULL);
        uint64_t unq = q & ~rt_json_find_escaped64(bs, &prevEsc);
        uint64_t strMask = rt_json_prefix_xor64(unq) ^ inStr;
        inStr = (strMask >> 63) ? ~0ULL : 0;
        uint64_t outMask = ~strMask;
        rt_v64b lo = v | v20;
        uint64_t openBr = rt_scan512_eq(lo, vopen, ~0ULL) & outMask;
        uint64_t closeBr = rt_scan512_eq(lo, vclose, ~0ULL) & outMask;
        if (closeBr == 0) {
            depth += __builtin_popcountll(openBr);
            at += 64;
            continue;
        }
        if (openBr == 0) {
            int cc = __builtin_popcountll(closeBr);
            if (cc < depth) {
                depth -= cc;
                at += 64;
                continue;
            }
        }
        uint64_t m = openBr | closeBr;
        while (m) {
            uint64_t bit = m & (0ULL - m);
            int kbit = __builtin_ctzll(m);
            m &= m - 1;
            if (openBr & bit) depth++;
            else {
                depth--;
                if (depth <= 0) return at + kbit + 1;
            }
        }
        at += 64;
    }
    if (at < n) {
        int64_t rem = n - at;
        unsigned long long mk = (1ULL << rem) - 1;
        rt_v64b v = rt_scan512_at_mask(s + at, mk);
        uint64_t q = rt_scan512_eq(v, vq, mk);
        uint64_t bs = rt_scan512_eq(v, vb, mk);
        uint64_t unq = q & ~rt_json_find_escaped64(bs, &prevEsc);
        uint64_t strMask = rt_json_prefix_xor64(unq) ^ inStr;
        uint64_t outMask = (~strMask) & mk;
        rt_v64b lo = v | v20;
        uint64_t openBr = rt_scan512_eq(lo, vopen, mk) & outMask;
        uint64_t closeBr = rt_scan512_eq(lo, vclose, mk) & outMask;
        uint64_t m = openBr | closeBr;
        while (m) {
            uint64_t bit = m & (0ULL - m);
            int kbit = __builtin_ctzll(m);
            m &= m - 1;
            if (openBr & bit) depth++;
            else {
                depth--;
                if (depth <= 0) return at + kbit + 1;
            }
        }
    }
    return -1;
}
#undef RT_SCAN512_TGT
#endif
/* Normalise a negative from to 0 as a bit expression, not MAX_EXPR: gcc 16 IPA-CP
   mis-evaluates a MAX_EXPR jump function on a disjoint constant range and would
   specialise the AVX-512 helper with from = 0. */
static int64_t rt_find1(const char* s, int64_t from, int64_t n, uint8_t c) {
    from = (int64_t)((uint64_t)from & ~(0ULL - ((uint64_t)from >> 63)));
    if (from >= n) return -1;
#if defined(__AVX2__)
    if ((rt_hw_caps & RT_HW_BIT(HW_AVX512)) && n - from >= RT_SCAN512_MIN)
        return rt_find1_avx512(s, from, n, c);
#endif
    const char* p = memchr(s + from, c, (size_t)(n - from));
    return p ? p - s : -1;
}
static int64_t rt_find_set(const char* s, int64_t from, int64_t n, const char* set, int64_t k) {
    from = (int64_t)((uint64_t)from & ~(0ULL - ((uint64_t)from >> 63)));
    if (k == 0 || from >= n) return -1;
    if (k == 1) return rt_find1(s, from, n, (uint8_t)set[0]);
#if defined(__AVX2__)
    if ((rt_hw_caps & RT_HW_BIT(HW_AVX512)) && k <= 4 && n - from >= RT_SCAN512_SET_MIN)
        return rt_find_set_avx512(s, from, n, set, k);
#endif
    const char* p = s + from;
    const char* e = s + n;
#if defined(__SSE2__)
    if (k <= 4) {
#if defined(__AVX2__)
        if (p + 32 <= e) {
            rt_v32 w0 = rt_v32_of((uint8_t)set[0]), w1 = rt_v32_of((uint8_t)set[1]);
            rt_v32 w2 = rt_v32_of((uint8_t)set[k > 2 ? 2 : 1]), w3 = rt_v32_of((uint8_t)set[k > 3 ? 3 : 1]);
            for (; p + 32 <= e; p += 32) {
                rt_v32 x = rt_v32_at(p);
                unsigned m = rt_v32_mask((x == w0) | (x == w1) | (x == w2) | (x == w3));
                if (m) return p - s + __builtin_ctz(m);
            }
        }
#endif
        if (p + 16 <= e) {
            rt_v16 v0 = rt_v16_of((uint8_t)set[0]), v1 = rt_v16_of((uint8_t)set[1]);
            rt_v16 v2 = rt_v16_of((uint8_t)set[k > 2 ? 2 : 1]), v3 = rt_v16_of((uint8_t)set[k > 3 ? 3 : 1]);
            for (; p + 16 <= e; p += 16) {
                rt_v16 x = rt_v16_at(p);
                unsigned m = rt_v16_mask((x == v0) | (x == v1) | (x == v2) | (x == v3));
                if (m) return p - s + __builtin_ctz(m);
            }
        }
        for (; p < e; p++)
            for (int64_t i = 0; i < k; i++)
                if (*p == set[i]) return p - s;
        return -1;
    }
#endif
    uint8_t t[256];
    for (int i = 0; i < 256; i++) t[i] = 0;
    for (int64_t i = 0; i < k; i++) t[(uint8_t)set[i]] = 1;
    for (; p + 4 <= e; p += 4) {
        if (t[(uint8_t)p[0]] | t[(uint8_t)p[1]] | t[(uint8_t)p[2]] | t[(uint8_t)p[3]]) break;
    }
    for (; p < e; p++)
        if (t[(uint8_t)*p]) return p - s;
    return -1;
}
/* The first p >= from with p + i1 and p + i2 in s, s[p + i1] a byte of set1 and s[p + i2] one of
   set2 (the regex prefilters' two rarest positions of a window of byte sets). */
static inline int rt_in_set(const char* set, int64_t k, char c) {
    for (int64_t i = 0; i < k; i++)
        if (set[i] == c) return 1;
    return 0;
}
static int64_t rt_find_pair(const char* s, int64_t from, int64_t n, int64_t i1, const char* s1, int64_t k1, int64_t i2,
                            const char* s2, int64_t k2) {
    from = (int64_t)((uint64_t)from & ~(0ULL - ((uint64_t)from >> 63)));
    if (k1 == 0 || k2 == 0 || i1 < 0 || i2 < 0) return -1;
    int64_t hi = i1 > i2 ? i1 : i2;
    if (from + hi >= n) return -1;
    const char* p = s + from;
    const char* last = s + n - 1 - hi;
#if defined(__AVX2__)
    if ((rt_hw_caps & RT_HW_BIT(HW_AVX512)) && k1 <= 4 && k2 <= 4 && n - from >= RT_SCAN512_MIN)
        return rt_find_pair_avx512(s, from, n, i1, s1, k1, i2, s2, k2);
#endif
#if defined(__SSE2__)
    if (k1 <= 4 && k2 <= 4) {
#if defined(__AVX2__)
        if (k1 <= 2 && k2 <= 2) {
            rt_v32 a0 = rt_v32_of((uint8_t)s1[0]), a1 = rt_v32_of((uint8_t)s1[k1 > 1 ? 1 : 0]);
            rt_v32 b0 = rt_v32_of((uint8_t)s2[0]), b1 = rt_v32_of((uint8_t)s2[k2 > 1 ? 1 : 0]);
            for (; p + 63 <= last; p += 64) {
                rt_v32 x0 = rt_v32_at(p + i1), y0 = rt_v32_at(p + i2);
                rt_v32 x1 = rt_v32_at(p + 32 + i1), y1 = rt_v32_at(p + 32 + i2);
                rt_v32 r0 = ((x0 == a0) | (x0 == a1)) & ((y0 == b0) | (y0 == b1));
                rt_v32 r1 = ((x1 == a0) | (x1 == a1)) & ((y1 == b0) | (y1 == b1));
                if (__builtin_expect(rt_v32_mask(r0 | r1) != 0, 0)) {
                    unsigned m = rt_v32_mask(r0);
                    if (m) return p - s + __builtin_ctz(m);
                    return p + 32 - s + __builtin_ctz(rt_v32_mask(r1));
                }
            }
            for (; p + 31 <= last; p += 32) {
                rt_v32 x = rt_v32_at(p + i1), y = rt_v32_at(p + i2);
                unsigned m = rt_v32_mask(((x == a0) | (x == a1)) & ((y == b0) | (y == b1)));
                if (m) return p - s + __builtin_ctz(m);
            }
        } else if (p + 31 <= last) {
            rt_v32 a0 = rt_v32_of((uint8_t)s1[0]), a1 = rt_v32_of((uint8_t)s1[k1 > 1 ? 1 : 0]);
            rt_v32 a2 = rt_v32_of((uint8_t)s1[k1 > 2 ? 2 : 0]), a3 = rt_v32_of((uint8_t)s1[k1 > 3 ? 3 : 0]);
            rt_v32 b0 = rt_v32_of((uint8_t)s2[0]), b1 = rt_v32_of((uint8_t)s2[k2 > 1 ? 1 : 0]);
            rt_v32 b2 = rt_v32_of((uint8_t)s2[k2 > 2 ? 2 : 0]), b3 = rt_v32_of((uint8_t)s2[k2 > 3 ? 3 : 0]);
            for (; p + 63 <= last; p += 64) {
                rt_v32 x0 = rt_v32_at(p + i1), y0 = rt_v32_at(p + i2);
                rt_v32 x1 = rt_v32_at(p + 32 + i1), y1 = rt_v32_at(p + 32 + i2);
                rt_v32 r0 = ((x0 == a0) | (x0 == a1) | (x0 == a2) | (x0 == a3)) & ((y0 == b0) | (y0 == b1) | (y0 == b2) | (y0 == b3));
                rt_v32 r1 = ((x1 == a0) | (x1 == a1) | (x1 == a2) | (x1 == a3)) & ((y1 == b0) | (y1 == b1) | (y1 == b2) | (y1 == b3));
                if (__builtin_expect(rt_v32_mask(r0 | r1) != 0, 0)) {
                    unsigned m = rt_v32_mask(r0);
                    if (m) return p - s + __builtin_ctz(m);
                    return p + 32 - s + __builtin_ctz(rt_v32_mask(r1));
                }
            }
            for (; p + 31 <= last; p += 32) {
                rt_v32 x = rt_v32_at(p + i1), y = rt_v32_at(p + i2);
                unsigned m = rt_v32_mask(((x == a0) | (x == a1) | (x == a2) | (x == a3)) & ((y == b0) | (y == b1) | (y == b2) | (y == b3)));
                if (m) return p - s + __builtin_ctz(m);
            }
        }
#endif
        if (p + 15 <= last) {
            rt_v16 a0 = rt_v16_of((uint8_t)s1[0]), a1 = rt_v16_of((uint8_t)s1[k1 > 1 ? 1 : 0]);
            rt_v16 a2 = rt_v16_of((uint8_t)s1[k1 > 2 ? 2 : 0]), a3 = rt_v16_of((uint8_t)s1[k1 > 3 ? 3 : 0]);
            rt_v16 b0 = rt_v16_of((uint8_t)s2[0]), b1 = rt_v16_of((uint8_t)s2[k2 > 1 ? 1 : 0]);
            rt_v16 b2 = rt_v16_of((uint8_t)s2[k2 > 2 ? 2 : 0]), b3 = rt_v16_of((uint8_t)s2[k2 > 3 ? 3 : 0]);
            for (; p + 15 <= last; p += 16) {
                rt_v16 x = rt_v16_at(p + i1), y = rt_v16_at(p + i2);
                unsigned m = rt_v16_mask(((x == a0) | (x == a1) | (x == a2) | (x == a3)) & ((y == b0) | (y == b1) | (y == b2) | (y == b3)));
                if (m) return p - s + __builtin_ctz(m);
            }
        }
    }
#endif
    for (; p <= last; p++)
        if (rt_in_set(s1, k1, p[i1]) && rt_in_set(s2, k2, p[i2])) return p - s;
    return -1;
}
static int64_t rt_find_str(const char* s, int64_t from, int64_t n, const char* t, int64_t k) {
    from = (int64_t)((uint64_t)from & ~(0ULL - ((uint64_t)from >> 63)));
    if (k == 0) return from <= n ? from : -1;
    if (from > n - k) return -1;
    if (k == 1) return rt_find1(s, from, n, (uint8_t)t[0]);
    int64_t i1 = 0, i2 = 1;
    for (int64_t i = 0; i < k; i++)
        if (rt_byte_rank[(uint8_t)t[i]] < rt_byte_rank[(uint8_t)t[i1]]) i1 = i;
    if (i2 == i1) i2 = 0;
    for (int64_t i = 0; i < k; i++)
        if (i != i1 && rt_byte_rank[(uint8_t)t[i]] < rt_byte_rank[(uint8_t)t[i2]]) i2 = i;
    const char* p = s + from;
    const char* last = s + n - k;
#if defined(__AVX2__)
    if ((rt_hw_caps & RT_HW_BIT(HW_AVX512)) && n - from >= RT_SCAN512_MIN)
        return rt_find_str_avx512(s, from, n, t, k, i1, i2);
#endif
#if defined(__SSE2__)
    const char* e = s + n;
    int64_t hi = i1 > i2 ? i1 : i2;
#if defined(__AVX2__)
    if (p + hi + 32 <= e) {
        rt_v32 w1 = rt_v32_of((uint8_t)t[i1]), w2 = rt_v32_of((uint8_t)t[i2]);
        for (; p + hi + 128 <= e; p += 128) {
            rt_v32 r0 = (rt_v32_at(p + i1) == w1) & (rt_v32_at(p + i2) == w2);
            rt_v32 r1 = (rt_v32_at(p + 32 + i1) == w1) & (rt_v32_at(p + 32 + i2) == w2);
            rt_v32 r2 = (rt_v32_at(p + 64 + i1) == w1) & (rt_v32_at(p + 64 + i2) == w2);
            rt_v32 r3 = (rt_v32_at(p + 96 + i1) == w1) & (rt_v32_at(p + 96 + i2) == w2);
            if (__builtin_expect(rt_v32_mask((r0 | r1) | (r2 | r3)) != 0, 0)) {
                unsigned m;
                const char* q;
                if ((m = rt_v32_mask(r0))) { q = p; while (m) { const char* c = q + __builtin_ctz(m); if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s; m &= m - 1; } }
                if ((m = rt_v32_mask(r1))) { q = p + 32; while (m) { const char* c = q + __builtin_ctz(m); if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s; m &= m - 1; } }
                if ((m = rt_v32_mask(r2))) { q = p + 64; while (m) { const char* c = q + __builtin_ctz(m); if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s; m &= m - 1; } }
                if ((m = rt_v32_mask(r3))) { q = p + 96; while (m) { const char* c = q + __builtin_ctz(m); if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s; m &= m - 1; } }
            }
        }
        for (; p + hi + 32 <= e; p += 32) {
            unsigned m = rt_v32_mask((rt_v32_at(p + i1) == w1) & (rt_v32_at(p + i2) == w2));
            while (m) {
                const char* c = p + __builtin_ctz(m);
                if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s;
                m &= m - 1;
            }
        }
    }
#endif
    if (p + hi + 16 <= e) {
        rt_v16 v1 = rt_v16_of((uint8_t)t[i1]), v2 = rt_v16_of((uint8_t)t[i2]);
        for (; p + hi + 16 <= e; p += 16) {
            unsigned m = rt_v16_mask((rt_v16_at(p + i1) == v1) & (rt_v16_at(p + i2) == v2));
            while (m) {
                const char* c = p + __builtin_ctz(m);
                if (c <= last && (k == 2 || memcmp(c, t, (size_t)k) == 0)) return c - s;
                m &= m - 1;
            }
        }
    }
#endif
    for (; p <= last; p++)
        if (p[i1] == t[i1] && p[i2] == t[i2] && (k == 2 || memcmp(p, t, (size_t)k) == 0)) return p - s;
    return -1;
}
int64_t rt_str_find_byte(lxl_str s, int64_t from, uint8_t c) { return rt_find1(RT_SP(s), from, s.len, c); }
int64_t rt_str_find_any(lxl_str s, int64_t from, lxl_str set) { return rt_find_set(RT_SP(s), from, s.len, RT_SP(set), set.len); }
int64_t rt_str_find(lxl_str s, int64_t from, lxl_str t) { return rt_find_str(RT_SP(s), from, s.len, RT_SP(t), t.len); }
int64_t rt_str_find_pair(lxl_str s, int64_t from, int64_t i1, lxl_str set1, int64_t i2, lxl_str set2) {
    return rt_find_pair(RT_SP(s), from, s.len, i1, RT_SP(set1), set1.len, i2, RT_SP(set2), set2.len);
}
lxl_str rt_str_from_bytes(lxl_slice b) { return rt_str_of(b.data, b.len); }
lxl_str rt_str_from_c(void* p) {
    if (!p) return rt_str_new(0);
    return rt_str_of(p, (int64_t)strlen(p));
}
static char* rt_cdup(lxl_str s) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) return 0;
    char* c = malloc((size_t)s.len + 1);
    if (!c) rt_trap(2, "out of memory", "runtime");
    memcpy(c, RT_SP(s), (size_t)s.len);
    c[s.len] = 0;
    return c;
}
#ifndef RT_CELLS
static char** rt_ctmp;
static int64_t rt_nctmp, rt_cctmp;
#endif
const char* rt_cstr(lxl_str s, const char* w) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) rt_trap(12, "a string passed to C contains a NUL byte", w);
    if (RT_SP(s)[s.len] == 0) return RT_SP(s);
    if (rt_nctmp == rt_cctmp) {
        rt_cctmp = rt_cctmp ? rt_cctmp * 2 : 8;
        rt_ctmp = realloc(rt_ctmp, (size_t)rt_cctmp * sizeof *rt_ctmp);
        if (!rt_ctmp) rt_trap(2, "out of memory", "runtime");
    }
    return rt_ctmp[rt_nctmp++] = rt_cdup(s);
}
int64_t rt_cmark(void) { return rt_nctmp; }
static char rt_cempty;
void* rt_cdata(void* p) { return p ? p : &rt_cempty; }
void rt_cfree(int64_t m) { while (rt_nctmp > m) free(rt_ctmp[--rt_nctmp]); }
/* v / 10^19 into *v; returns the remainder. Two 64-bit divisions (the first by a constant, so a
   multiply) instead of a libgcc 128-bit one: hi % 10^19 < 10^19 keeps divq from overflowing. */
static uint64_t rt_div1e19(u128* v) {
    const uint64_t d = 10000000000000000000ULL;
    uint64_t hi = (uint64_t)(*v >> 64), lo = (uint64_t)*v, q, r;
    __asm__("divq %4" : "=a"(q), "=d"(r) : "a"(lo), "d"(hi % d), "rm"(d));
    *v = ((u128)(hi / d) << 64) | q;
    return r;
}
/* "00" to "99", for two digits per division */
static const char rt_dig2[201] =
    "0001020304050607080910111213141516171819"
    "2021222324252627282930313233343536373839"
    "4041424344454647484950515253545556575859"
    "6061626364656667686970717273747576777879"
    "8081828384858687888990919293949596979899";
/* The decimal digits of w, written backwards before end; returns the first: two digits per
   division by 100 (a constant divisor: a multiply). */
static __attribute__((noinline)) char* rt_digits64(char* end, uint64_t w) {
    for (; w >= 100; w /= 100) {
        const char* p = rt_dig2 + 2 * (w % 100);
        *--end = p[1];
        *--end = p[0];
    }
    if (w >= 10) {
        *--end = rt_dig2[2 * w + 1];
        *--end = rt_dig2[2 * w];
    } else {
        *--end = (char)('0' + (int)w);
    }
    return end;
}
/* The decimal digits of v, written backwards before end; returns the first. Above 2^64, 19 digits
   at a time from the remainder of a division by 10^19; then 64-bit loops, two digits per division
   by 100 (a constant divisor: a multiply). */
static char* rt_digits(char* end, u128 v) {
    while (v > UINT64_MAX) {
        uint64_t r = rt_div1e19(&v);
        for (int i = 0; i < 9; i++, r /= 100) {
            const char* p = rt_dig2 + 2 * (r % 100);
            *--end = p[1];
            *--end = p[0];
        }
        *--end = (char)('0' + (int)r);
    }
    return rt_digits64(end, (uint64_t)v);
}
/* The number of decimal digits of w (1 for 0): its bit length times log10(2) (1233 / 4096) is
   the number of digits or one less, and one compare with a power of ten settles which. */
static int rt_ndig64(uint64_t w) {
    static const uint64_t p10[20] = {1ULL, 10ULL, 100ULL, 1000ULL, 10000ULL, 100000ULL, 1000000ULL,
        10000000ULL, 100000000ULL, 1000000000ULL, 10000000000ULL, 100000000000ULL,
        1000000000000ULL, 10000000000000ULL, 100000000000000ULL, 1000000000000000ULL,
        10000000000000000ULL, 100000000000000000ULL, 1000000000000000000ULL,
        10000000000000000000ULL};
    int t = ((64 - __builtin_clzll(w | 1)) * 1233) >> 12;
    int n = t + (w >= p10[t]);
    return n ? n : 1;
}
/* The text of v (with neg, a leading '-'): below 2^64 its digits are written straight into the
   new string, sized first, instead of into a stack buffer that a memcpy then reads back (a
   wide load of bytes just stored one by one cannot be store-forwarded). */
static lxl_str rt_mag_to_str(u128 v, bool neg) {
    if (v > UINT64_MAX) {
        char buf[48], *p = rt_digits(buf + 48, v);
        if (neg) *--p = '-';
        return rt_str_of(p, buf + 48 - p);
    }
    int n = rt_ndig64((uint64_t)v) + neg;
    lxl_str s = rt_str_new(n);
    rt_digits(s.p + n, v);
    if (neg) s.p[0] = '-';
    return s;
}
lxl_str rt_u128_to_str(u128 v) { return rt_mag_to_str(v, false); }
lxl_str rt_i128_to_str(i128 v) { return rt_mag_to_str(v < 0 ? (u128)0 - (u128)v : (u128)v, v < 0); }
lxl_str rt_int_to_str(int64_t v) {
    uint64_t m = v < 0 ? 0 - (uint64_t)v : (uint64_t)v;
    int n = rt_ndig64(m) + (v < 0);
    lxl_str s = rt_str_new(n);
    rt_digits64(s.p + n, m);
    if (v < 0) s.p[0] = '-';
    return s;
}
lxl_str rt_u64_to_str(uint64_t v) { return rt_u128_to_str(v); }

/* ------------------------------------------------------------ floats
   Exact conversions between doubles and decimal text, as glibc's printf("%.*g") and
   strtod (round half to even), with big integers of 32-bit words. */
typedef struct { int n; uint32_t w[240]; } rt_big;
static void big_set(rt_big* a, uint64_t v) { a->n = 0; while (v) { a->w[a->n++] = (uint32_t)v; v >>= 32; } }
static void big_trim(rt_big* a) { while (a->n > 0 && a->w[a->n - 1] == 0) a->n--; }
static void big_mul_small(rt_big* a, uint32_t m) {
    uint64_t c = 0;
    for (int i = 0; i < a->n; i++) { uint64_t t = (uint64_t)a->w[i] * m + c; a->w[i] = (uint32_t)t; c = t >> 32; }
    if (c) a->w[a->n++] = (uint32_t)c;
}
static void big_add_small(rt_big* a, uint32_t d) {
    uint64_t c = d;
    for (int i = 0; i < a->n && c; i++) { uint64_t t = (uint64_t)a->w[i] + c; a->w[i] = (uint32_t)t; c = t >> 32; }
    if (c) a->w[a->n++] = (uint32_t)c;
}
static void big_pow5(rt_big* a, int k) {
    for (; k >= 13; k -= 13) big_mul_small(a, 1220703125u);
    uint32_t m = 1;
    while (k-- > 0) m *= 5;
    big_mul_small(a, m);
}
static int big_bits(const rt_big* a) { return a->n ? 32 * (a->n - 1) + 32 - __builtin_clz(a->w[a->n - 1]) : 0; }
static int big_bit(const rt_big* a, int i) { return i / 32 < a->n ? (a->w[i / 32] >> (i % 32)) & 1 : 0; }
static void big_shl(rt_big* out, const rt_big* a, int s) {
    int ws = s / 32, bs = s % 32;
    if (!a->n) { out->n = 0; return; }
    out->n = a->n + ws + 1;
    for (int i = 0; i < out->n; i++) out->w[i] = 0;
    for (int i = 0; i < a->n; i++) {
        uint64_t v = (uint64_t)a->w[i] << bs;
        out->w[i + ws] |= (uint32_t)v;
        out->w[i + ws + 1] |= (uint32_t)(v >> 32);
    }
    big_trim(out);
}
static int big_cmp(const rt_big* a, const rt_big* b) {
    if (a->n != b->n) return a->n < b->n ? -1 : 1;
    for (int i = a->n - 1; i >= 0; i--) if (a->w[i] != b->w[i]) return a->w[i] < b->w[i] ? -1 : 1;
    return 0;
}
static void big_sub(rt_big* a, const rt_big* b) {     /* a -= b, a >= b */
    int64_t br = 0;
    for (int i = 0; i < a->n; i++) {
        int64_t t = (int64_t)a->w[i] - (i < b->n ? b->w[i] : 0) - br;
        br = t < 0;
        a->w[i] = (uint32_t)(t + (br ? ((int64_t)1 << 32) : 0));
    }
    big_trim(a);
}
static uint32_t big_div_small(rt_big* a, uint32_t d) {
    uint64_t r = 0;
    for (int i = a->n - 1; i >= 0; i--) { uint64_t t = (r << 32) | a->w[i]; a->w[i] = (uint32_t)(t / d); r = t % d; }
    big_trim(a);
    return (uint32_t)r;
}
/* The top 64 bits of a as q, with *drop the bits below them and *sticky whether any is set. */
static uint64_t big_top(const rt_big* a, int* drop, int* sticky) {
    int L = big_bits(a), lo = L > 64 ? L - 64 : 0;
    uint64_t q = 0;
    for (int i = L - 1; i >= lo; i--) q = q << 1 | (uint64_t)big_bit(a, i);
    *sticky = 0;
    for (int i = 0; i < lo / 32 && i < a->n; i++) if (a->w[i]) *sticky = 1;
    for (int i = lo / 32 * 32; i < lo; i++) if (big_bit(a, i)) *sticky = 1;
    *drop = lo;
    return q;
}
/* The double nearest (q + a fraction, nonzero when sticky) * 2^e2. */
static uint64_t flt_round(uint64_t q, int sticky, int e2, int neg) {
    uint64_t sign = (uint64_t)neg << 63;
    if (q == 0) return sign;
    int L = 64 - __builtin_clzll(q);
    int exp = L - 1 + e2;
    int drop = exp >= -1022 ? L - 53 : -1074 - e2;
    uint64_t m;
    if (drop <= 0) {
        m = q << -drop;
    } else if (drop > 64) {
        m = 0;
    } else {
        uint64_t rest = drop == 64 ? q : q & (((uint64_t)1 << drop) - 1);
        uint64_t half = (uint64_t)1 << (drop - 1);
        m = drop == 64 ? 0 : q >> drop;
        if (rest > half || (rest == half && (sticky || (m & 1)))) m++;
    }
    int lsb = e2 + drop;
    if (m >= ((uint64_t)1 << 53)) { m >>= 1; lsb++; }
    if (m >= ((uint64_t)1 << 52)) {
        int biased = lsb + 52 + 1023;
        if (biased >= 2047) return sign | 0x7ff0000000000000ULL;
        return sign | (uint64_t)biased << 52 | (m & 0xfffffffffffffULL);
    }
    return sign | m;
}
static double flt_of_bits(uint64_t b) { union { uint64_t b; double d; } u; u.b = b; return u.d; }
static uint64_t flt_bits(double d) { union { uint64_t b; double d; } u; u.d = d; return u.b; }
static int flt_lower(char c) { return c >= 'A' && c <= 'Z' ? c + 32 : c; }
static int flt_word(const char* p, const char* e, const char* w) {
    int n = 0;
    for (; w[n]; n++) if (p + n >= e || flt_lower(p[n]) != w[n]) return 0;
    return n;
}
static int flt_hex(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    c = (char)flt_lower(c);
    return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}
/* The fast path of decimal to double (design/native.md, "Parsing floats"): Clinger's, then the
   Eisel-Lemire algorithm, as in Lemire's fast_double_parser (github.com/lemire/fast_double_parser;
   D. Lemire, "Number Parsing at a Gigabyte per Second", Software: Practice and Experience 51(8),
   2021), written again here. w * 10^q, w nonzero and at most 19 digits, into *out (the sign neg),
   1; or 0 when it cannot be sure of the rounding (a near tie, a subnormal, out of range), and the
   exact path below decides. */
#include "pow5.inc"
#define FLT_POW5_MIN (-342)
#define FLT_POW5_MAX 308
static const double flt_pow10[23] = {1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11,
                                     1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22};
static int flt_fast(uint64_t w, int q, int neg, double* out) {
    /* Clinger: w and 10^|q| both exact doubles, so one correctly rounded multiply or divide */
    if (w < ((uint64_t)1 << 53) && q >= -22 && q <= 22) {
        double d = (double)w;
        d = q < 0 ? d / flt_pow10[-q] : d * flt_pow10[q];
        *out = neg ? -d : d;
        return 1;
    }
    if (q < FLT_POW5_MIN || q > FLT_POW5_MAX) return 0;
    const uint64_t* t = flt_pow5[q - FLT_POW5_MIN];
    /* 1024 + 63 + q + floor(log2(5^q)), for q in (-400, 350) */
    int64_t exponent = ((((int64_t)152170 + 65536) * q) >> 16) + 1024 + 63;
    int lz = __builtin_clzll(w);
    w <<= lz;
    unsigned __int128 p = (unsigned __int128)w * t[0];
    uint64_t lower = (uint64_t)p, upper = (uint64_t)(p >> 64);
    /* the table's truncation can be off by w in lower: only when that could carry into the bits
       kept is the low half of the power needed */
    if ((upper & 0x1FF) == 0x1FF && lower + w < lower) {
        unsigned __int128 p2 = (unsigned __int128)w * t[1];
        uint64_t plow = (uint64_t)p2, mid = lower + (uint64_t)(p2 >> 64), high = upper;
        if (mid < lower) high++;
        if (mid + 1 == 0 && (high & 0x1FF) == 0x1FF && plow + w < plow) return 0;
        upper = high;
        lower = mid;
    }
    uint64_t upperbit = upper >> 63;
    uint64_t m = upper >> (upperbit + 9);     /* 54 bits, the leading one set */
    lz += (int)(1 ^ upperbit);
    if (lower == 0 && (upper & 0x1FF) == 0 && (m & 3) == 1) return 0;     /* maybe a tie */
    m += m & 1;
    m >>= 1;
    if (m >= ((uint64_t)1 << 53)) { m = (uint64_t)1 << 52; lz--; }
    m &= ~((uint64_t)1 << 52);
    int64_t re = exponent - lz;
    if (re < 1 || re > 2046) return 0;        /* subnormal or out of range */
    *out = flt_of_bits(m | (uint64_t)re << 52 | (uint64_t)neg << 63);
    return 1;
}
/* strtod over [p, e): the end of the longest prefix that is a number (p when none). */
static const char* flt_parse(const char* p, const char* e, double* out) {
    const char* s = p;
    while (s < e && (*s == ' ' || (*s >= '\t' && *s <= '\r'))) s++;
    int neg = 0;
    if (s < e && (*s == '+' || *s == '-')) neg = *s++ == '-';
    int n;
    if ((n = flt_word(s, e, "infinity")) || (n = flt_word(s, e, "inf"))) {
        *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL);
        return s + n;
    }
    if ((n = flt_word(s, e, "nan"))) {
        s += n;
        const char* t = s;
        if (t < e && *t == '(') {
            t++;
            while (t < e && (flt_hex(*t) >= 0 || (*t >= 'g' && *t <= 'z') || (*t >= 'G' && *t <= 'Z') || *t == '_' ||
                             (*t >= '0' && *t <= '9'))) t++;
            if (t < e && *t == ')') s = t + 1;
        }
        *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff8000000000000ULL);
        return s;
    }
    rt_big m, d, r, t;          /* on the stack: par workers parse floats too */
    big_set(&m, 0);
    int digits = 0, k = 0, any = 0;
    if (e - s >= 3 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X') &&
        (flt_hex(s[2]) >= 0 || (s[2] == '.' && e - s >= 4 && flt_hex(s[3]) >= 0))) {
        s += 2;
        int frac = 0;
        for (; s < e; s++) {
            if (*s == '.' && !frac) { frac = 1; continue; }
            int h = flt_hex(*s);
            if (h < 0) break;
            if (m.n || h) { big_mul_small(&m, 16); big_add_small(&m, (uint32_t)h); }
            if (frac) k -= 4;
        }
        if (s < e && (*s == 'p' || *s == 'P')) {
            const char* q = s + 1;
            int en = 0;
            if (q < e && (*q == '+' || *q == '-')) en = *q++ == '-';
            if (q < e && *q >= '0' && *q <= '9') {
                int x = 0;
                for (; q < e && *q >= '0' && *q <= '9'; q++) if (x < 100000) x = x * 10 + (*q - '0');
                k += en ? -x : x;
                s = q;
            }
        }
        int drop, sticky;
        uint64_t q = big_top(&m, &drop, &sticky);
        if (q && drop + k + big_bits(&m) - drop > 1100) { *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL); return s; }
        if (q && drop + k + 64 < -1200) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
        *out = flt_of_bits(flt_round(q, sticky, drop + k, neg));
        return s;
    }
    /* the first 19 significant digits as w (w * 10^dq the number, the digits after them dropped:
       cut when one is not 0) */
    const char* d0 = s;
    uint64_t w = 0;
    int nd = 0, dq = 0, frac = 0, cut = 0;
    for (; s < e; s++) {
        if (*s == '.' && !frac) { frac = 1; continue; }
        if (*s < '0' || *s > '9') break;
        any = 1;
        if (nd < 19) {
            if (nd || *s != '0') { w = w * 10 + (uint64_t)(*s - '0'); nd++; }
            if (frac) dq--;
        } else {
            if (*s != '0') cut = 1;
            if (!frac) dq++;
        }
    }
    if (!any) return p;
    int ex = 0;
    if (s < e && (*s == 'e' || *s == 'E')) {
        const char* q = s + 1;
        int en = 0;
        if (q < e && (*q == '+' || *q == '-')) en = *q++ == '-';
        if (q < e && *q >= '0' && *q <= '9') {
            int x = 0;
            for (; q < e && *q >= '0' && *q <= '9'; q++) if (x < 100000) x = x * 10 + (*q - '0');
            ex = en ? -x : x;
            s = q;
        }
    }
    if (w == 0) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
    if (!cut && flt_fast(w, dq + ex, neg, out)) return s;
    /* the exact path: the digits read again as a big integer m, m * 10^k the number */
    const char* end = s;
    frac = 0;
    for (s = d0; s < end; s++) {
        if (*s == '.' && !frac) { frac = 1; continue; }
        if (*s < '0' || *s > '9') break;
        if (m.n || *s != '0') { big_mul_small(&m, 10); big_add_small(&m, (uint32_t)(*s - '0')); digits++; }
        if (frac) k--;
    }
    k += ex;
    s = end;
    if (digits + k > 310) { *out = flt_of_bits((uint64_t)neg << 63 | 0x7ff0000000000000ULL); return s; }
    if (digits + k < -330) { *out = flt_of_bits((uint64_t)neg << 63); return s; }
    int drop, sticky;
    uint64_t q;
    if (k >= 0) {
        big_pow5(&m, k);
        q = big_top(&m, &drop, &sticky);
        *out = flt_of_bits(flt_round(q, sticky, drop + k, neg));
        return s;
    }
    big_set(&d, 1);
    big_pow5(&d, -k);
    int sh = big_bits(&d) - big_bits(&m) + 63;
    if (sh >= 0) { big_shl(&r, &m, sh); } else { r = m; t = d; big_shl(&d, &t, -sh); }
    q = 0;
    for (int i = 63; i >= 0; i--) {
        big_shl(&t, &d, i);
        if (big_cmp(&r, &t) >= 0) { big_sub(&r, &t); q |= (uint64_t)1 << i; }
    }
    *out = flt_of_bits(flt_round(q, r.n != 0, k - sh, neg));
    return s;
}
bool rt_parse_float(lxl_str s, double* out) {
    if (s.len == 0 || s.len > 400 || memchr(RT_SP(s), 0, (size_t)s.len)) return false;
    double d;
    if (flt_parse(RT_SP(s), RT_SP(s) + s.len, &d) != RT_SP(s) + s.len) return false;
    *out = d;
    return true;
}
/* printf("%.*g", p, d) into b. */
static int flt_fmt(double d, int p, char* b) {
    uint64_t bits = flt_bits(d);
    int neg = (int)(bits >> 63), n = 0;
    int ex = (int)(bits >> 52 & 0x7ff);
    uint64_t mant = bits & 0xfffffffffffffULL;
    if (neg) b[n++] = '-';
    if (ex == 0x7ff) { const char* w = mant ? "nan" : "inf"; for (int i = 0; i < 3; i++) b[n++] = w[i]; return n; }
    if (ex == 0 && mant == 0) { b[n++] = '0'; return n; }
    uint64_t m = ex ? mant | (uint64_t)1 << 52 : mant;
    int e2 = ex ? ex - 1075 : -1074;
    rt_big a, t;                /* on the stack: par workers format floats too */
    char dg[800];
    big_set(&a, m);
    int dexp = 0;
    if (e2 >= 0) { t = a; big_shl(&a, &t, e2); } else { big_pow5(&a, -e2); dexp = e2; }
    /* the decimal digits of a, most significant first */
    int nd = 0;
    char rev[800];
    while (a.n) {
        uint32_t c = big_div_small(&a, 1000000000u);
        for (int i = 0; i < 9; i++) { rev[nd++] = (char)('0' + c % 10); c /= 10; }
    }
    while (nd > 1 && rev[nd - 1] == '0') nd--;
    for (int i = 0; i < nd; i++) dg[i] = rev[nd - 1 - i];
    int X = nd - 1 + dexp;
    if (nd > p) {
        int up = 0;
        if (dg[p] > '5') up = 1;
        else if (dg[p] == '5') {
            int rest = 0;
            for (int i = p + 1; i < nd; i++) if (dg[i] != '0') rest = 1;
            up = rest || ((dg[p - 1] - '0') & 1);
        }
        nd = p;
        if (up) {
            int i = p - 1;
            while (i >= 0 && dg[i] == '9') dg[i--] = '0';
            if (i >= 0) dg[i]++;
            else { dg[0] = '1'; for (int j = 1; j < p; j++) dg[j] = '0'; X++; }
        }
    }
    while (nd > 1 && dg[nd - 1] == '0') nd--;
    if (X < -4 || X >= p) {
        b[n++] = dg[0];
        if (nd > 1) { b[n++] = '.'; for (int i = 1; i < nd; i++) b[n++] = dg[i]; }
        b[n++] = 'e';
        b[n++] = X < 0 ? '-' : '+';
        int x = X < 0 ? -X : X;
        if (x >= 100) b[n++] = (char)('0' + x / 100);
        b[n++] = (char)('0' + x / 10 % 10);
        b[n++] = (char)('0' + x % 10);
    } else if (X >= 0) {
        for (int i = 0; i <= X; i++) b[n++] = i < nd ? dg[i] : '0';
        if (nd > X + 1) { b[n++] = '.'; for (int i = X + 1; i < nd; i++) b[n++] = dg[i]; }
    } else {
        b[n++] = '0';
        b[n++] = '.';
        for (int i = 0; i < -X - 1; i++) b[n++] = '0';
        for (int i = 0; i < nd; i++) b[n++] = dg[i];
    }
    return n;
}
lxl_str rt_float_to_str(double d) {
    char buf[64];
    int n = 0;
    for (int p = 15; p <= 17; p++) {
        n = flt_fmt(d, p, buf);
        double back = 0;
        flt_parse(buf, buf + n, &back);
        if (back == d || d != d) break;
    }
    return rt_str_of(buf, n);
}
int64_t rt_write_fd(int64_t fd, lxl_str s) {
    if (__builtin_expect(rt_par_span != 0, 0) && rt_wme()) return RT_HOOK(write)(fd, RT_SP(s), s.len);  /* a par worker's stop */
    if (fd == 1 && !rt_ended) {
        if (rt_olen + (size_t)s.len > sizeof rt_obuf) rt_flush();
        if ((size_t)s.len <= sizeof rt_obuf) {
            memcpy(rt_obuf + rt_olen, RT_SP(s), (size_t)s.len);
            rt_olen += (size_t)s.len;
            return s.len;
        }
    }
    rt_flush();
    int64_t off = 0;
    while (off < s.len) {
        i64 n = sysret(SYS(S_WRITE, fd, RT_SP(s) + off, (size_t)(s.len - off)));
        if (n <= 0) return -1;
        off += n;
    }
    return off;
}
int64_t rt_read_file(lxl_str path, lxl_str* out) {
    char* cp = rt_cdup(path);
    if (!cp) return 22;                             /* EINVAL */
    int fd = (int)sysret(SYS(S_OPEN, cp, 0, 0));
    free(cp);
    if (fd < 0) return rt_errno;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    size_t cap = 4096, len = 0;
    char* buf = malloc(cap);
    for (;;) {
        if (len == cap) { cap *= 2; buf = realloc(buf, cap); }
        if (!buf) rt_trap(2, "out of memory", "runtime");
        i64 n = sysret(SYS(S_READ, fd, buf + len, cap - len));
        if (n < 0) { int e = rt_errno; free(buf);
#ifdef RT_CELLS
            rt_cell_fd_close(fd);
#else
            SYS(S_CLOSE, fd, 0, 0);
#endif
            return e; }
        if (n == 0) break;
        len += (size_t)n;
    }
#ifdef RT_CELLS
    rt_cell_fd_close(fd);
#else
    SYS(S_CLOSE, fd, 0, 0);
#endif
    lxl_str s = rt_str_of(buf, (int64_t)len);
    free(buf);
    rt_str_drop(*out);
    *out = s;
    return 0;
}
bool rt_getenv(lxl_str name, lxl_str* out) {
    char* cn = rt_cdup(name);
    if (!cn) return false;
    const char* v = getenv(cn);
    free(cn);
    if (!v) return false;
    rt_str_drop(*out);
    *out = rt_str_of(v, (int64_t)strlen(v));
    return true;
}
__attribute__((noreturn)) void rt_panic(lxl_str msg, const char* w) {
#ifdef RT_CELLS
    if (RTC()->id != 0) rt_cell_contain_panic(msg, w);
#endif
    if (__builtin_expect(rt_par_span != 0, 0)) { rt_wctx* wc = rt_wme(); if (wc) RT_HOOK(trap)(wc, 12, "panic: ", RT_SP(msg), msg.len, w); }
    rt_flush();
    eputs("Lexell: panic: "); eput(RT_SP(msg), msg.len); eputs(" at "); eputs(w); eputs("\n");
    eflush();
    rt_quit(12);
}

/* ---- arrays */

int64_t rt_idx(int64_t i, int64_t len, const char* w) {
    if (i < 0 || i >= len) rt_trap(3, "index out of range", w);
    return i;
}
/* the index of a byte of a str, checked against its length (loops.lxl's hoisted str headers) */
int64_t rt_sidx(int64_t i, int64_t len, const char* w) {
    if (i < 0 || i >= len) rt_trap(3, "string index out of range", w);
    return i;
}
lxl_arr rt_arr_new(int64_t n, size_t size) {
    lxl_arr a = {0, n, n};
    if (n > 0) a.data = rt_alloc((size_t)n * size);
    return a;
}
lxl_arr rt_arr_fill(int64_t n, size_t size, const char* w) {
    if (n < 0) rt_trap(2, "negative array length", w);
    if (n > (int64_t)1 << 40) rt_trap(2, "out of memory", w);
    return rt_arr_new(n, size);
}
/* withCapacity(n): an empty array with room for n elements, n rounded up to a power of two */
lxl_arr rt_arr_cap(int64_t n, size_t size, const char* w) {
    if (n < 0) rt_trap(2, "negative array capacity", w);
    if (n > (int64_t)1 << 40) rt_trap(2, "out of memory", w);
    lxl_arr a = {0, 0, 0};
    if (n == 0) return a;
    int64_t c = 1;
    while (c < n) c *= 2;
    a.data = rt_alloc((size_t)c * size);
    a.cap = c;
    return a;
}
void rt_arr_free(lxl_arr a) { if (a.data) rt_free(a.data); }
void* rt_arr_push(lxl_arr* a, size_t size) {
    if (a->len == a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 4;
        void* d = realloc(a->data, (size_t)nc * size);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    return (char*)a->data + (size_t)(a->len++) * size;
}
void* rt_arr_pop(lxl_arr* a, size_t size, const char* w) {
    if (a->len == 0) rt_trap(3, "pop on an empty array", w);
    return (char*)a->data + (size_t)(--a->len) * size;
}
void rt_swap(lxl_slice a, int64_t i, int64_t j, size_t size, const char* w) {
    rt_idx(i, a.len, w); rt_idx(j, a.len, w);
    char* p = (char*)a.data + (size_t)i * size;
    char* q = (char*)a.data + (size_t)j * size;
    /* a word at a time (p == q swaps each word with itself), the bytes of a tail one by one */
    size_t k = 0;
    for (; k + 8 <= size; k += 8) {
        uint64_t x, y;
        __builtin_memcpy(&x, p + k, 8);
        __builtin_memcpy(&y, q + k, 8);
        __builtin_memcpy(p + k, &y, 8);
        __builtin_memcpy(q + k, &x, 8);
    }
    for (; k < size; k++) { char t = p[k]; p[k] = q[k]; q[k] = t; }
}
lxl_slice rt_as_slice(lxl_arr* a) { return (lxl_slice){a->data, a->len}; }
lxl_slice rt_sub(lxl_slice s, int64_t lo, int64_t hi, size_t size, const char* w) {
    if (lo < 0 || hi < lo || hi > s.len) rt_trap(3, "slice range out of bounds", w);
    return (lxl_slice){(char*)s.data + (size_t)lo * size, hi - lo};
}
/* appendStr(mut &bytes, s): the bytes of s at the end of a, in one copy (the capacity at
   least doubles when it grows, as rt_arr_push's does) */
void rt_str_append(lxl_arr* a, lxl_str s) {
    if (s.len == 0) return;
    int64_t n = a->len + (int64_t)s.len;
    if (n > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < n) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    memcpy((char*)a->data + a->len, RT_SP(s), (size_t)s.len);
    a->len = n;
}
/* bytesGrow(mut &bytes, n): n zero bytes at the end of a, with one check of the capacity (which
   grows as rt_str_append's does); returns where they start, for writing them by index. A
   negative n stops the program. */
int64_t rt_bytes_grow(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0) rt_trap(2, "bytesGrow: negative length", w);
    int64_t at = a->len, m = at + n;
    if (m > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < m) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    memset((char*)a->data + at, 0, (size_t)n);
    a->len = m;
    return at;
}
void rt_bytes_trunc(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0 || n > a->len) rt_trap(3, "bytesTrunc: length out of bounds", w);
    a->len = n;
}
/* strView(mut &bytes): the bytes as a &str, without copying (StrBuf.text, design/consistency.md).
   A NUL is written past the end, within the array's capacity (grown if need be): a string's
   p[len] is always readable. The view's cap is not 0, so a copy of it copies the bytes. */
lxl_str rt_str_view_bytes(lxl_arr* a) {
    if (a->len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    if (a->len + 1 > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < a->len + 1) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live_add(1);
        a->data = d; a->cap = nc;
    }
    ((char*)a->data)[a->len] = 0;
    return (lxl_str){.p = (char*)a->data, .cap = 1, .len = (uint32_t)a->len};
}
lxl_arr rt_str_to_bytes(lxl_str s) {
    lxl_arr a = rt_arr_new(s.len, 1);
    if (s.len) memcpy(a.data, RT_SP(s), (size_t)s.len);
    return a;
}
lxl_arr rt_args(void) {
    lxl_arr a = rt_arr_new(rt_argc, sizeof(lxl_str));
    for (int i = 0; i < rt_argc; i++)
        ((lxl_str*)a.data)[i] = rt_str_of(rt_argv[i], (int64_t)strlen(rt_argv[i]));
    return a;
}

/* ---- integers (the macros of rt.h) */

#define RT_OVF(w) rt_trap(10, "integer overflow", w)
#define RT_INT(N, T, MIN, BITS, SIGNED)                                                     \
T rt_add_##N(T a, T b, const char* w) { T r; if (__builtin_add_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_sub_##N(T a, T b, const char* w) { T r; if (__builtin_sub_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_mul_##N(T a, T b, const char* w) { T r; if (__builtin_mul_overflow(a, b, &r)) RT_OVF(w); return r; } \
T rt_wadd_##N(T a, T b) { T r; __builtin_add_overflow(a, b, &r); return r; }               \
T rt_wsub_##N(T a, T b) { T r; __builtin_sub_overflow(a, b, &r); return r; }               \
T rt_wmul_##N(T a, T b) { T r; __builtin_mul_overflow(a, b, &r); return r; }               \
T rt_div_##N(T a, T b, const char* w) {                                                     \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a / b; }                                                                         \
T rt_rem_##N(T a, T b, const char* w) {                                                     \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a % b; }                                                                         \
T rt_neg_##N(T a, const char* w) { T r; if (__builtin_sub_overflow((T)0, a, &r)) RT_OVF(w); return r; } \
T rt_shl_##N(T a, int64_t n, const char* w) {                                               \
    if (n < 0 || n >= BITS) rt_trap(10, "shift count out of range", w);                     \
    return (T)((u128)a << n); }                                                             \
T rt_shr_##N(T a, int64_t n, const char* w) {                                               \
    if (n < 0 || n >= BITS) rt_trap(10, "shift count out of range", w);                     \
    return a >> n; }

#define I128_MIN ((i128)((u128)1 << 127))
RT_INT(int, int64_t, INT64_MIN, 64, 1)
RT_INT(i32, int32_t, INT32_MIN, 32, 1)
RT_INT(u32, uint32_t, 0, 32, 0)
RT_INT(u64, uint64_t, 0, 64, 0)
RT_INT(byte, uint8_t, 0, 8, 0)
RT_INT(u16, uint16_t, 0, 16, 0)
RT_INT(i128, i128, I128_MIN, 128, 1)
RT_INT(u128, u128, 0, 128, 0)

#define RT_CV(N, T, LO, HI)                                                                 \
T rt_cvs_##N(i128 v, const char* w) {                                                       \
    if (v < (i128)(LO) || ((HI) >= 0 && (u128)v > (u128)(HI) && v >= 0))                   \
        rt_trap(10, "conversion out of range", w);                                         \
    return (T)v; }                                                                          \
T rt_cvu_##N(u128 v, const char* w) {                                                       \
    if (v > (u128)(HI)) rt_trap(10, "conversion out of range", w);                          \
    return (T)v; }                                                                          \
T rt_cvf_##N(double d, const char* w) {                                                     \
    if (!((d >= (double)(LO) || d > (double)(LO) - 1.0) && d < (double)(HI) + 1.0))         \
        rt_trap(10, "conversion out of range", w);                                         \
    return (T)d; }

#define U128_MAX (~(u128)0)
#define I128_MAX ((i128)(U128_MAX >> 1))
RT_CV(int, int64_t, INT64_MIN, INT64_MAX)
RT_CV(i32, int32_t, INT32_MIN, INT32_MAX)
RT_CV(u32, uint32_t, 0, UINT32_MAX)
RT_CV(u64, uint64_t, 0, UINT64_MAX)
RT_CV(byte, uint8_t, 0, 255)
RT_CV(u16, uint16_t, 0, UINT16_MAX)
RT_CV(i128, i128, I128_MIN, I128_MAX)
RT_CV(u128, u128, 0, U128_MAX)

/* ---- what the code generator does not inline */

u128 rt_n_udiv128(u128 a, u128 b) { return a / b; }
u128 rt_n_umod128(u128 a, u128 b) { return a % b; }
i128 rt_n_sdiv128(i128 a, i128 b) { return a / b; }
i128 rt_n_smod128(i128 a, i128 b) { return a % b; }
u128 rt_n_mul128(u128 a, u128 b) { return a * b; }
double rt_n_u64_to_double(uint64_t v) { return (double)v; }
double rt_n_i128_to_double(i128 v) { return (double)v; }
double rt_n_u128_to_double(u128 v) { return (double)v; }
i128 rt_n_double_to_i128(double d) { return (i128)d; }
u128 rt_n_double_to_u128(double d) { return (u128)d; }
uint64_t rt_n_double_to_u64(double d) { return (uint64_t)d; }

/* ---- the part of libc that lib/ (and the tests) declare as externs */

#include "strerror.inc"
#ifndef RT_CELLS
static char errbuf[32];
#endif
char* strerror(int e) {
    if (e >= 0 && e < (int)(sizeof err_text / sizeof err_text[0])) return (char*)err_text[e];
    elen = 0;
    eputs("Unknown error "); eputd(e);
    memcpy(errbuf, ebuf, elen); errbuf[elen] = 0;
    elen = 0;
    return errbuf;
}
int close(int fd) {
#ifdef RT_CELLS
    return (int)sysret(rt_cell_fd_close(fd));
#else
    return (int)sysret(SYS(S_CLOSE, fd, 0, 0));
#endif
}
int mkdir(const char* p, unsigned mode) { return (int)sysret(SYS(S_MKDIR, p, mode, 0)); }
int rmdir(const char* p) { return (int)sysret(SYS(S_RMDIR, p, 0, 0)); }
int unlink(const char* p) { return (int)sysret(SYS(S_UNLINK, p, 0, 0)); }
int rename(const char* a, const char* b) { return (int)sysret(SYS(S_RENAME, a, b, 0)); }
int symlink(const char* a, const char* b) { return (int)sysret(SYS(S_SYMLINK, a, b, 0)); }
int chmod(const char* p, unsigned mode) { return (int)sysret(SYS(S_CHMOD, p, mode, 0)); }
int chdir(const char* p) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("chdir after the first Cell spawn (the working directory is process-wide)", "runtime");
#endif
    return (int)sysret(SYS(S_CHDIR, p, 0, 0));
}
int getpid(void) { return (int)SYS(S_GETPID, 0, 0, 0); }
int usleep(unsigned us) {
    struct { i64 s, ns; } t = {us / 1000000, (i64)(us % 1000000) * 1000};
    return (int)sysret(SYS(S_NANOSLEEP, &t, 0, 0));
}
int64_t time(int64_t* t) {
    rt_ts ts;
    rt_clock(0, &ts);
    if (t) *t = ts.s;
    return ts.s;
}
int abs(int n) { return n < 0 ? -n : n; }
long labs(long n) { return n < 0 ? -n : n; }
int toupper(int c) { return c >= 'a' && c <= 'z' ? c - 32 : c; }
int atoi(const char* s) {
    while (*s == ' ' || (*s >= '\t' && *s <= '\r')) s++;
    int neg = *s == '-';
    if (*s == '-' || *s == '+') s++;
    long v = 0;
    while (*s >= '0' && *s <= '9') v = v * 10 + (*s++ - '0');
    return (int)(neg ? -v : v);
}
char* strdup(const char* s) {
    size_t n = strlen(s);
    char* d = malloc(n + 1);
    if (d) memcpy(d, s, n + 1);
    return d;
}

/* directories: a DIR is a descriptor and a getdents64 buffer */
typedef struct { int fd; int pos, len; char buf[8192]; } DIR;
DIR* opendir(const char* path) {
    int fd = (int)sysret(SYS(S_OPEN, path, 0x10000 | 0x800 | 0x80000, 0));  /* O_DIRECTORY|O_NONBLOCK|O_CLOEXEC */
    if (fd < 0) return 0;
    DIR* d = malloc(sizeof(DIR));
    if (!d) { SYS(S_CLOSE, fd, 0, 0); rt_errno = 12; return 0; }
    d->fd = fd; d->pos = d->len = 0;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    return d;
}
void* readdir(DIR* d) {
    if (d->pos >= d->len) {
        i64 n = sysret(SYS(S_GETDENTS64, d->fd, d->buf, sizeof d->buf));
        if (n <= 0) return 0;
        d->len = (int)n; d->pos = 0;
    }
    char* e = d->buf + d->pos;
    d->pos += *(unsigned short*)(e + 16);
    return e;
}
int closedir(DIR* d) {
#ifdef RT_CELLS
    int r = (int)sysret(rt_cell_fd_close(d->fd));
#else
    int r = (int)sysret(SYS(S_CLOSE, d->fd, 0, 0));
#endif
    free(d);
    return r;
}

int system(const char* cmd) {
    if (!cmd) return 1;
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("system after the first Cell spawn (fork is unsafe once Cells exist)", "runtime");
#endif
    i64 pid = SYS(S_FORK, 0, 0, 0);
    if (pid == 0) {
        const char* argv[] = {"sh", "-c", cmd, 0};
        SYS(S_EXECVE, "/bin/sh", argv, rt_environ);
        sys_exit(127);
    }
    if (pid < 0) return -1;
    int st = 0;
    for (;;) {
        i64 r = SYS4(S_WAIT4, pid, &st, 0, 0);
        if (r == pid) return st;
        if (r != -4) return -1;                     /* EINTR: wait again */
    }
}
char* mkdtemp(char* t) {
    size_t n = strlen(t);
    static const char cs[] = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
    if (n < 6 || !str_eqn(t + n - 6, "XXXXXX", 6)) { rt_errno = 22; return 0; }
    for (int tries = 0; tries < 100; tries++) {
        unsigned char r[6];
        if (SYS(S_GETRANDOM, r, 6, 0) != 6) { uint64_t x = (uint64_t)(size_t)&r ^ (uint64_t)tries * 0x9e3779b97f4a7c15ULL; for (int i = 0; i < 6; i++) r[i] = (unsigned char)(x >> (8 * i)); }
        for (int i = 0; i < 6; i++) t[n - 6 + i] = cs[r[i] % 62];
        if (mkdir(t, 0700) == 0) return t;
        if (rt_errno != 17) return 0;               /* EEXIST: try another name */
    }
    return 0;
}

/* ---- the lxl_* helpers of rt.h */

int64_t lxl_errno(void) { return rt_errno; }
void* lxl_dirent_name(void* d) { return (char*)d + 19; }
int64_t lxl_dirent_type(void* d) { return *((unsigned char*)d + 18); }

#ifndef RT_CELLS
static struct kstat lxl_st;
#endif
int64_t lxl_stat(const char* path, int64_t follow) {
    int r = (int)sysret(SYS4(S_NEWFSTATAT, -100, path, &lxl_st, follow ? 0 : 0x100));
    return r == 0 ? 0 : rt_errno;
}
int64_t lxl_stat_field(int64_t i) {
    switch (i) {
    case 0: return (int64_t)lxl_st.size;
    case 1: return (int64_t)lxl_st.mode;
    case 2: return (int64_t)lxl_st.mtime;
    case 3: return (int64_t)lxl_st.mtime_ns;
    case 4: return (int64_t)lxl_st.nlink;
    case 5: return (int64_t)lxl_st.uid;
    case 6: return (int64_t)lxl_st.gid;
    case 7: return (int64_t)lxl_st.ino;
    case 8: return (int64_t)lxl_st.dev;
    case 9: return (int64_t)lxl_st.atime;
    case 10: return (int64_t)lxl_st.ctime;
    case 11: return (int64_t)lxl_st.blocks;
    default: return 0;
    }
}
int64_t lxl_open(const char* path, int64_t how) {
    static const int flags[4] = {0, 1 | 0x40 | 0x200, 1 | 0x40 | 0x400, 1 | 0x40 | 0x80};
    if (how < 0 || how > 3) return -22;
    int fd = (int)sysret(SYS(S_OPEN, path, flags[how] | 0x80000, 0666));
#ifdef RT_CELLS
    if (fd >= 0) rt_cell_fd_mark(fd);
#endif
    return fd < 0 ? -(int64_t)rt_errno : fd;
}
int64_t lxl_read(int64_t fd, void* b, int64_t n) { return SYS(S_READ, fd, b, n); }
int64_t lxl_seek(int64_t fd, int64_t off, int64_t whence) { return SYS(S_LSEEK, fd, off, whence); }
int64_t lxllib_flush_out(void) {
    rt_flush();
    int e = rt_oerr;
    rt_oerr = 0;
    return e;
}
#ifndef RT_CELLS
static char lxllib_link[4097];
#endif
int64_t lxllib_readlink(const char* path) {
    i64 n = SYS(S_READLINK, path, lxllib_link, sizeof lxllib_link - 1);
    if (n < 0) return n;
    lxllib_link[n] = 0;
    return n;
}
void* lxllib_readlink_text(void) { return lxllib_link; }
/* The file-system calls of fs and io (lib/fs.lxl, lib/io.lxl), declared blocking (SPEC 12): in a
   dynamically linked program they run on a helper thread while the task parks; a static program
   has no helpers and runs them inline (rt_pool_start), and calling one does not make a program
   dynamic (x64gen.dynNames). So each one only makes system calls, writes only into the caller's
   buffers, and returns -errno (never through errno). */
int64_t lxllib_dir_open(const char* path) {
#ifdef RT_CELLS
    i64 fd = SYS(S_OPEN, path, 0x10000 | 0x800 | 0x80000, 0);   /* O_DIRECTORY|O_NONBLOCK|O_CLOEXEC */
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return SYS(S_OPEN, path, 0x10000 | 0x800 | 0x80000, 0);     /* O_DIRECTORY|O_NONBLOCK|O_CLOEXEC */
#endif
}
int64_t lxllib_dir_read(int64_t fd, void* buf, int64_t n) { return SYS(S_GETDENTS64, fd, buf, n); }
/* stat (follow != 0) or lstat: out[0..11] are size, mode, mtime, mtime_ns, nlink, uid, gid, ino,
   dev, atime, ctime, blocks (lxl_stat_field's order); 0 or -errno */
int64_t lxllib_stat_into(const char* path, int64_t follow, int64_t* out) {
    struct kstat st;
    i64 r = SYS4(S_NEWFSTATAT, -100, path, &st, follow ? 0 : 0x100);
    if (r < 0) return r;
    out[0] = st.size; out[1] = st.mode; out[2] = st.mtime; out[3] = st.mtime_ns; out[4] = (i64)st.nlink;
    out[5] = st.uid; out[6] = st.gid; out[7] = (i64)st.ino; out[8] = (i64)st.dev; out[9] = st.atime;
    out[10] = st.ctime; out[11] = st.blocks;
    return 0;
}
int64_t lxllib_readlink_into(const char* path, void* buf, int64_t n) { return SYS(S_READLINK, path, buf, n); }
/* op: 0 mkdir a (mode), 1 rmdir a, 2 unlink a, 3 rename a to b, 4 symlink: b becomes a link to a,
   5 chmod a (mode); 0 or -errno */
int64_t lxllib_path_op(int64_t op, const char* a, const char* b, int64_t mode) {
    switch (op) {
    case 0: return SYS(S_MKDIR, a, mode, 0);
    case 1: return SYS(S_RMDIR, a, 0, 0);
    case 2: return SYS(S_UNLINK, a, 0, 0);
    case 3: return SYS(S_RENAME, a, b, 0);
    case 4: return SYS(S_SYMLINK, a, b, 0);
    case 5: return SYS(S_CHMOD, a, mode, 0);
    default: return -22;
    }
}
int64_t lxllib_write(int64_t fd, const void* buf, int64_t n) { return SYS(S_WRITE, fd, buf, n); }
int64_t lxllib_isatty(int64_t fd) {
    char t[64];                                     /* struct termios */
    return SYS(S_IOCTL, fd, 0x5401, t) == 0;        /* TCGETS */
}
int64_t lxllib_term_cols(int64_t fd) {
    unsigned short w[4];                            /* struct winsize: rows, cols, xpixel, ypixel */
    if (SYS(S_IOCTL, fd, 0x5413, w) != 0 || w[0] == 0 || w[1] == 0) return 0;   /* TIOCGWINSZ */
    return w[1];
}
/* C memory for lib/ffi (and through it the database adapters): a zeroed buffer from the runtime's
   allocator (counted by LXL_CHECK), byte, int32 and pointer access by index, and copies between
   lxl byte arrays and C memory */
void* lxllib_alloc(int64_t n) {
    size_t k = n > 0 ? (size_t)n : 1;
    void* p = rt_alloc(k);
    memset(p, 0, k);
    return p;
}
void lxllib_free(void* p) { if (p) rt_free(p); }
int64_t lxllib_peek(const void* p, int64_t i) { return ((const uint8_t*)p)[i]; }
void lxllib_poke(void* p, int64_t i, int64_t v) { ((uint8_t*)p)[i] = (uint8_t)v; }
int64_t lxllib_peek_i32(const void* p, int64_t i) { return ((const int32_t*)p)[i]; }
void lxllib_poke_i32(void* p, int64_t i, int64_t v) { ((int32_t*)p)[i] = (int32_t)v; }
void* lxllib_peek_ptr(const void* p, int64_t i) { return ((void* const*)p)[i]; }
void lxllib_poke_ptr(void* p, int64_t i, void* q) { ((void**)p)[i] = q; }
void lxllib_copy_in(void* dst, int64_t at, const void* src, int64_t n) { memcpy((char*)dst + at, src, (size_t)n); }
void lxllib_copy_out(void* dst, const void* src, int64_t at, int64_t n) { memcpy(dst, (const char*)src + at, (size_t)n); }
typedef int64_t (*lxllib_jit4_fn)(void*, void*, void*, int64_t);
int64_t lxllib_call_jit4(const void* code, void* a0, void* a1, void* a2, int64_t a3) {
    return ((lxllib_jit4_fn)(uintptr_t)code)(a0, a1, a2, a3);
}
int64_t lxllib_ptr_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_bytes_addr(const void* p) { return (int64_t)(uintptr_t)p; }
extern double sin(double), cos(double), pow(double, double), tan(double), log(double), exp(double), atan2(double, double);
int64_t lxllib_math_fn_addr(int64_t which) {
    switch (which) {
        case 0: return (int64_t)(uintptr_t)&sin;
        case 1: return (int64_t)(uintptr_t)&cos;
        case 2: return (int64_t)(uintptr_t)&pow;
        case 3: return (int64_t)(uintptr_t)&tan;
        case 4: return (int64_t)(uintptr_t)&log;
        case 5: return (int64_t)(uintptr_t)&exp;
        case 6: return (int64_t)(uintptr_t)&atan2;
        default: return 0;
    }
}
#ifndef RT_CELLS
static int64_t rt_now_cached;
static uint32_t rt_exp_skips;
static int64_t rt_wall_sec_cached, rt_wall_sec_mono;
#endif
int64_t lxl_clock_ns(int64_t which) {
    rt_ts t;
    rt_clock(which ? 1 : 0, &t);
    int64_t ns = (int64_t)t.s * 1000000000 + t.ns;
    if (which) { rt_now_cached = ns; rt_exp_skips = 0; }
    return ns;
}
int64_t lxllib_clock_coarse_sec(void) {
    int64_t now = rt_now_cached;
    if (!rt_wall_sec_cached || !now || (uint64_t)(now - rt_wall_sec_mono) > 20000000ULL) {
        rt_ts m; rt_clock(1, &m);
        rt_ts w; rt_clock(0, &w);
        rt_now_cached = rt_wall_sec_mono = (int64_t)m.s * 1000000000 + m.ns;
        rt_wall_sec_cached = (int64_t)w.s;
    }
    return rt_wall_sec_cached;
}
void* lxl_getcwd(void) {
#ifdef RT_CELLS
    char* buf = RTC()->self->cwd;
    return sysret(SYS(S_GETCWD, buf, sizeof RTC()->self->cwd, 0)) < 0 ? 0 : buf;
#else
    static char buf[4096];
    return sysret(SYS(S_GETCWD, buf, sizeof buf, 0)) < 0 ? 0 : buf;
#endif
}

/* ------------------------------------------------------------ libm
   The libm of Lexell programs is native/math.c, an object of its own (gen_rtx.py). */

/* ------------------------------------------------------------ more of libc
   C functions that programs declare with `extern "c"` and that need no dynamic linking. */
int strcmp(const char* a, const char* b) {
    while (*a && *a == *b) { a++; b++; }
    return (unsigned char)*a - (unsigned char)*b;
}
int strncmp(const char* a, const char* b, size_t n) {
    for (; n; n--, a++, b++) if (*a != *b || !*a) return (unsigned char)*a - (unsigned char)*b;
    return 0;
}
char* strchr(const char* s, int c) {
    for (;; s++) { if (*s == (char)c) return (char*)s; if (!*s) return 0; }
}
char* strrchr(const char* s, int c) {
    const char* r = 0;
    for (;; s++) { if (*s == (char)c) r = s; if (!*s) return (char*)r; }
}
char* strstr(const char* h, const char* n) {
    size_t k = strlen(n);
    for (; *h; h++) if (!strncmp(h, n, k)) return (char*)h;
    return k ? 0 : (char*)h;
}
__attribute__((noreturn)) void abort(void) {
    struct { void* h; unsigned long flags; void* restorer; unsigned long mask; } sa = {0, 0, 0, 0};
    SYS4(S_RT_SIGACTION, 6, &sa, 0, 8);            /* SIGABRT back to the default: terminate */
    unsigned long set = 1ul << 5;
    SYS4(14, 1, &set, 0, 8);                        /* rt_sigprocmask: unblock it */
    SYS(S_KILL, SYS(S_GETPID, 0, 0, 0), 6, 0);
    sys_exit(127);
}

/* ------------------------------------------------------------ tasks
   rt.h's tasks (lib/task.lxl; design/concurrency.md, stage C1a), the same code without ASan:
   stackful coroutines on one thread, a FIFO run queue, every suspension through rt_park, the
   drop-action stack and the C string copies per task, a deadlock when nothing is runnable
   (exit 14), parking inside Shared.with (exit 13). */

void rt_ctx_swap(void** save, void* to);
__asm__(".pushsection .text.rt_ctx_swap,\"ax\",@progbits\n.p2align 4\n.globl rt_ctx_swap\n.type rt_ctx_swap,@function\nrt_ctx_swap:\n"
        "\tpushq %rbp\n\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r14\n\tpushq %r15\n"
        "\tsubq $8, %rsp\n\tstmxcsr (%rsp)\n\tfnstcw 4(%rsp)\n\tmovq %rsp, (%rdi)\n\tmovq %rsi, %rsp\n"
        "\tldmxcsr (%rsp)\n\tfldcw 4(%rsp)\n\taddq $8, %rsp\n"
        "\tpopq %r15\n\tpopq %r14\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tret\n"
        ".size rt_ctx_swap, .-rt_ctx_swap\n.popsection\n");

#ifndef RT_CELLS
static rt_task *rt_rq_head, *rt_rq_tail;
static rt_task* rt_dead;
#endif
typedef struct rt_shared rt_shared;
#ifndef RT_CELLS
static rt_shared* rt_with_top;             /* the innermost open Shared.with (no task may park) */
static char* rt_stk_free;
static int rt_nstk_free;
static int64_t rt_ntasks;                  /* started tasks not yet finished (task.workers) */
#endif

static void rt_enqueue(rt_task* t) {
    t->next = 0;
    if (rt_rq_tail) rt_rq_tail->next = t; else rt_rq_head = t;
    rt_rq_tail = t;
}
static rt_task* rt_dequeue(void) {
    rt_task* t = rt_rq_head;
    if (t) { rt_rq_head = t->next; if (!rt_rq_head) rt_rq_tail = 0; }
    return t;
}
static char* rt_stack_get(void) {
    char* s = rt_stk_free;
    if (s) {
        rt_stk_free = *(char**)(s + RT_GUARD);
        rt_nstk_free--;
        return s;
    }
#ifdef RT_CELLS
    s = (char*)rt_mmap_keyed_flags(RT_STACK + RT_GUARD, 3, 0x4022, -1, 0);
    if (!s) rt_trap(2, "out of memory (a task's stack)", "runtime");
#else
    i64 r = sys6(S_MMAP, 0, RT_STACK + RT_GUARD, 3, 0x4022, -1, 0);    /* MAP_PRIVATE|ANONYMOUS|NORESERVE */
    if (r < 0 && r > -4096) rt_trap(2, "out of memory (a task's stack)", "runtime");
    s = (char*)r;
#endif
    SYS(10, s, RT_GUARD, 0);                    /* mprotect: PROT_NONE */
    return s;
}
static void rt_stack_put(char* s) {
    if (rt_nstk_free >= 256) {
#ifdef RT_CELLS
        rt_munmap_keyed(s, RT_STACK + RT_GUARD);
#else
        SYS(S_MUNMAP, s, RT_STACK + RT_GUARD, 0);
#endif
        return;
    }
    *(char**)(s + RT_GUARD) = rt_stk_free;
    rt_stk_free = s;
    rt_nstk_free++;
}
static void rt_release(rt_task* t) { if (--t->refs == 0) rt_free(t); }
static void rt_reap(rt_task* t) {
    rt_stack_put(t->stk);
    free(t->ds);
    free(t->ctmp);
    rt_release(t);
}
static void rt_resumed(void) {
    if (rt_dead) { rt_task* d = rt_dead; rt_dead = 0; rt_reap(d); }
}
static void rt_switch(rt_task* to) {
    rt_task* me = rt_cur;
    me->ds = rt_ds; me->dn = rt_dn; me->dcap = rt_dcap;
    me->ctmp = rt_ctmp; me->nctmp = rt_nctmp; me->cctmp = rt_cctmp;
    rt_ds = to->ds; rt_dn = to->dn; rt_dcap = to->dcap;
    rt_ctmp = to->ctmp; rt_nctmp = to->nctmp; rt_cctmp = to->cctmp;
    rt_cur = to;
#ifdef RT_CELLS
    if (RTC()->id != 0) rt_cell_set_stack(to->stk);
#endif
    rt_ctx_swap(&me->sp, to->sp);
    rt_resumed();
}
static void rt_wake(rt_task* t) {
    if (t->state == RT_PARKED) { t->state = RT_RUN; rt_enqueue(t); }
}
/* Wakes a task to run next rather than after every runnable task: for a file operation's
   completion, whose task (lexdb's log writer, with sessions waiting on its flush) is often what
   the runnable ones wait for (design/lexdb.md 9.60). */
static void rt_wake_front(rt_task* t) {
    if (t->state != RT_PARKED) return;
    t->state = RT_RUN;
    t->next = rt_rq_head;
    rt_rq_head = t;
    if (!rt_rq_tail) rt_rq_tail = t;
}

/* ---- the event loop (stage C1b): rt.h's timers (a heap of parked tasks by deadline) and
   sockets (registered with epoll, edge-triggered, when made), with raw system calls */
enum { S_SOCKET = 41, S_CONNECT = 42, S_SENDTO = 44, S_SHUTDOWN = 48, S_BIND = 49, S_LISTEN = 50,
       S_GETSOCKNAME = 51, S_GETPEERNAME = 52, S_SETSOCKOPT = 54, S_GETSOCKOPT = 55, S_EPOLL_WAIT = 232,
       S_EPOLL_CTL = 233, S_ACCEPT4 = 288, S_EPOLL_CREATE1 = 291, S_RECVMMSG = 299, S_SENDMMSG = 307 };
enum { RT_WOK = 0, RT_WCANCEL = 1, RT_WTIMEOUT = 3 };
struct k_epoll_event { uint32_t events; uint64_t data; } __attribute__((packed));
#define K_EPOLLIN 0x001
#define K_EPOLLOUT 0x004
#define K_EPOLLERR 0x008
#define K_EPOLLHUP 0x010
#define K_EPOLLRDHUP 0x2000
#define K_EPOLLET (1u << 31)
#define K_EAGAIN 11
#define K_EINPROGRESS 115
#define K_O_NONBLOCK 0x800
#define K_O_CLOEXEC 0x80000
#define K_EPOLLEXCLUSIVE (1u << 28)
/* ur: a socket read through io_uring (below); not in rt.h, whose sockets are epoll's only */
typedef struct rt_fdw { rt_task *rd, *wr; uint8_t reg, lazy; rt_task* hup; uint8_t hupmode, gone, halves, ur; } rt_fdw;    /* see rt.h */
#ifndef RT_CELLS
static rt_fdw* rt_fds;
static int64_t rt_nfds;
static int rt_epfd = -1;
static int64_t rt_nreg;
#endif
#define RT_SIG_TAG (~(uint64_t)1)
static void rt_sig_read(void);
static void rt_hup_seen(int64_t fd, uint32_t e);
#ifndef RT_CELLS
static int64_t rt_nio;
static int64_t rt_nsig;                    /* bindings of signals to cancellation: the loop reads the signalfd */
static int64_t rt_njobs;                   /* tasks parked in a blocking C call (the helper pool) or a par.map */
static int64_t rt_npjobs;                  /* of them, those in a par.map: while any is, malloc is the pool's (rt_heap_slow) */
#endif
#define RT_POOL_TAG (~(uint64_t)0)
static void rt_pool_drain(bool rd);
static int rt_pool_check(int ms);
static bool rt_pool_done(void);
#ifndef RT_CELLS
static int rt_pool_asleep;
static rt_task** rt_heap;
static int64_t rt_nheap, rt_cheap;
static uint64_t rt_tseq;
static unsigned rt_ticks;
#endif

/* out of line, and rt_expired in line: a call there only when a deadline is set, so that the
   paths without one (yield, wait) stay as they were with the inline system call */
__attribute__((noinline)) static int64_t rt_mono(void) {
    rt_ts t;
    rt_clock(1, &t);
    int64_t ns = (int64_t)t.s * 1000000000 + t.ns;
    rt_now_cached = ns;
    rt_exp_skips = 0;
    return ns;
}
static int64_t rt_after(int64_t ms) {
    int64_t now = rt_mono();
    if (ms <= 0) return now;
    return ms >= (RT_NEVER - 1 - now) / 1000000 ? RT_NEVER - 1 : now + ms * 1000000;
}
__attribute__((always_inline)) static inline bool rt_expired(void) {
    int64_t dl = rt_cur->deadline;
    if (dl == RT_NEVER) return false;
    if (rt_now_cached && dl - rt_now_cached > 50000000LL && ++rt_exp_skips < 32) return false;
    return rt_mono() >= dl;
}
static bool rt_tless(rt_task* a, rt_task* b) {
    return a->wake_at < b->wake_at || (a->wake_at == b->wake_at && a->tseq < b->tseq);
}
static void rt_hset(int64_t i, rt_task* t) { rt_heap[i] = t; t->hidx = i + 1; }
static void rt_hup(int64_t i) {
    rt_task* t = rt_heap[i];
    while (i > 0 && rt_tless(t, rt_heap[(i - 1) / 2])) { rt_hset(i, rt_heap[(i - 1) / 2]); i = (i - 1) / 2; }
    rt_hset(i, t);
}
static void rt_hdown(int64_t i) {
    rt_task* t = rt_heap[i];
    for (;;) {
        int64_t c = 2 * i + 1;
        if (c >= rt_nheap) break;
        if (c + 1 < rt_nheap && rt_tless(rt_heap[c + 1], rt_heap[c])) c++;
        if (!rt_tless(rt_heap[c], t)) break;
        rt_hset(i, rt_heap[c]);
        i = c;
    }
    rt_hset(i, t);
}
static void rt_timer_add(rt_task* t, int64_t at) {
    if (rt_nheap == rt_cheap) {
        rt_cheap = rt_cheap ? 2 * rt_cheap : 64;
        rt_heap = realloc(rt_heap, (size_t)rt_cheap * sizeof *rt_heap);
        if (!rt_heap) rt_trap(2, "out of memory", "runtime");
    }
    t->wake_at = at;
    t->tseq = rt_tseq++;
    rt_heap[rt_nheap++] = t;
    rt_hup(rt_nheap - 1);
}
static void rt_timer_del(rt_task* t) {
    int64_t i = t->hidx - 1;
    rt_task* last = rt_heap[--rt_nheap];
    t->hidx = 0;
    if (i < rt_nheap) { rt_hset(i, last); rt_hup(i); rt_hdown(last->hidx - 1); }
}
static void rt_epoll_events(struct k_epoll_event* ev, i64 n) {
    for (i64 i = 0; i < n; i++) {
#ifdef RT_CELLS
        if (ev[i].data == RT_CELL_TAG) { rt_wake_on_event(); continue; }
#endif
        if (ev[i].data == RT_POOL_TAG) { rt_pool_drain(true); continue; }
        if (ev[i].data == RT_SIG_TAG) { rt_sig_read(); continue; }
        int64_t fd = (int64_t)ev[i].data;
        uint32_t e = ev[i].events;
        if (fd >= rt_nfds) continue;
        if (e & (K_EPOLLRDHUP | K_EPOLLHUP | K_EPOLLERR)) rt_hup_seen(fd, e);
        if (rt_fds[fd].rd && (e & (K_EPOLLIN | K_EPOLLRDHUP | K_EPOLLHUP | K_EPOLLERR))) rt_wake(rt_fds[fd].rd);
        if (rt_fds[fd].wr && (e & (K_EPOLLOUT | K_EPOLLHUP | K_EPOLLERR))) rt_wake(rt_fds[fd].wr);
    }
}

/* ---- io_uring for socket reads and file I/O (LXL_URING=1; design/lexdb.md 9.57, 9.58). A read
   that parks queues a receive (IORING_OP_RECV) into the caller's buffer instead of waiting for
   readiness, and fs's pread, pwrite, fdatasync, fsync and fallocate queue their operation instead
   of running on a helper thread; the event loop's wait is one io_uring_enter that submits all
   that is queued and waits for the first completion. A turn of the scheduler (every task run
   until it parks) thus costs one system call for all its I/O, where epoll costs a read that finds
   nothing per socket and an epoll_wait, and the helper pool a futex wake, a thread switch and an
   eventfd write per call. Each operation is an rt_uop on its task's stack, which the task does
   not leave before the completion has arrived (the kernel may write its buffer until then).
   Everything else stays with epoll: the epoll set itself is watched from the ring (a multishot
   poll on its descriptor), and sockets are in it for hangups only (EPOLLRDHUP), with EPOLLIN or
   EPOLLOUT added for the time of a readiness wait (a write that found the buffer full, a timed
   wait). One ring per process, made at the first socket (so a task.workers child makes its own);
   SINGLE_ISSUER | DEFER_TASKRUN: completions are produced only inside io_uring_enter, on this
   thread, with no interrupt of the running code. */
enum { S_IO_URING_SETUP = 425, S_IO_URING_ENTER = 426 };
struct k_sqe { uint8_t op, flags; uint16_t ioprio; int32_t fd; uint64_t off, addr; uint32_t len, opflags;
               uint64_t ud; uint16_t bufi, pers; int32_t splice; uint64_t addr3, pad; };
struct k_cqe { uint64_t ud; int32_t res; uint32_t flags; };
struct k_ur_params { uint32_t sq_entries, cq_entries, flags, sq_thread_cpu, sq_thread_idle, features, wq_fd, resv[3];
                     uint32_t sq_head, sq_tail, sq_mask, sq_n, sq_flags, sq_dropped, sq_array, sq_r1; uint64_t sq_ua;
                     uint32_t cq_head, cq_tail, cq_mask, cq_n, cq_overflow, cq_cqes, cq_flags, cq_r1; uint64_t cq_ua; };
#define K_UR_RECV 27
#define K_UR_POLL 6
#define K_UR_CANCEL 14
#define K_UR_FSYNC 3
#define K_UR_FALLOCATE 17
#define K_UR_READ 22
#define K_UR_WRITE 23
#define K_UR_TAG_OP (1ull << 56)
#define K_UR_TAG_EPOLL (2ull << 56)
#define K_UR_TAG_CANCEL (3ull << 56)
#define K_ECANCELED 125
#ifndef RT_CELLS
static int rt_uring = -1;                 /* -1 not decided yet, 0 epoll only, 1 the ring */
static int rt_ring = -1;
static uint32_t *rt_sqh, *rt_sqt, *rt_cqh, *rt_cqt;
static uint32_t rt_sqmask, rt_sqn, rt_cqmask, rt_sqlocal;
static struct k_sqe* rt_sqes;
static struct k_cqe* rt_cqes;
static bool rt_ur_epoll_armed;
#endif
typedef struct { rt_task* t; int32_t res; uint8_t done, file; } rt_uop;   /* file: a file operation */
static uint64_t rt_uop_ud(rt_uop* o) { return K_UR_TAG_OP | (uint64_t)o; }
static i64 rt_ur_submit(uint32_t minc, int ms) {
    __atomic_store_n(rt_sqt, rt_sqlocal, __ATOMIC_RELEASE);
    uint32_t sub = rt_sqlocal - __atomic_load_n(rt_sqh, __ATOMIC_ACQUIRE);
    struct { uint64_t sigmask; uint32_t sigsz, pad; uint64_t ts; } arg = {0, 0, 0, 0};
    struct { i64 s, ns; } ts = {ms / 1000, (i64)(ms % 1000) * 1000000};
    uint32_t flags = 1;                                             /* IORING_ENTER_GETEVENTS */
    if (minc && ms > 0) { arg.ts = (uint64_t)&ts; flags |= 8; }    /* IORING_ENTER_EXT_ARG */
    return sys6(S_IO_URING_ENTER, rt_ring, sub, minc, flags, (flags & 8) ? (i64)&arg : 0, (flags & 8) ? sizeof arg : 0);
}
static struct k_sqe* rt_sqe(void) {
    if (rt_sqlocal - __atomic_load_n(rt_sqh, __ATOMIC_ACQUIRE) >= rt_sqn) rt_ur_submit(0, 0);
    struct k_sqe* q = &rt_sqes[rt_sqlocal & rt_sqmask];
    rt_sqlocal++;
    memset(q, 0, sizeof *q);
    return q;
}
static void rt_ur_arm_epoll(void) {
    struct k_sqe* q = rt_sqe();
    q->op = K_UR_POLL;
    q->fd = rt_epfd;
    q->opflags = 1;                                                 /* POLLIN */
    q->len = 1;                                                     /* IORING_POLL_ADD_MULTI */
    q->ud = K_UR_TAG_EPOLL;
    rt_ur_epoll_armed = true;
}
/* Decides, at the first socket or file operation (the epoll set exists by then), whether I/O goes
   through the ring: unless LXL_URING=0, when the kernel sets one up with these flags (6.1 and
   later; not where io_uring is disabled, kernel.io_uring_disabled or a seccomp filter), else
   epoll and the helper pool (design/lexdb.md 9.65). */
static i64 rt_fd_room(i64 fd);
static i64 rt_fd_high(i64 fd);
static bool rt_uring_on(void) {
    if (rt_uring >= 0) return rt_uring;
    rt_uring = 0;
#ifdef RT_CELLS
    /* Worker Cells stay on epoll until io_uring quiescence is implemented for reclamation: an
       epoll set has no user-memory write in flight once its descriptor is closed, while the
       kernel may still write a receive or read buffer until its io_uring completion arrives. */
    if (RTC()->self->id != 0) return false;
#endif
    const char* v = getenv("LXL_URING");
    if (v && v[0] == '0') return false;
    if (rt_fd_room(0) < 0) return false;                            /* the epoll set, watched from the ring */
    struct k_ur_params p;
    memset(&p, 0, sizeof p);
    p.flags = (1u << 12) | (1u << 13);                              /* SINGLE_ISSUER | DEFER_TASKRUN */
    i64 fd = SYS(S_IO_URING_SETUP, 1024, &p, 0);
    if (fd < 0 || !(p.features & 1)) { if (fd >= 0) SYS(S_CLOSE, fd, 0, 0); return false; }   /* FEAT_SINGLE_MMAP */
    fd = rt_fd_high(fd);
    i64 sl = p.sq_array + p.sq_entries * 4, cl = p.cq_cqes + (i64)p.cq_entries * sizeof(struct k_cqe);
    if (cl > sl) sl = cl;
#ifdef RT_CELLS
    i64 m = (i64)rt_mmap_keyed_flags(sl, 3, 0x8001, fd, 0);             /* MAP_SHARED|MAP_POPULATE, IORING_OFF_SQ_RING */
    i64 e = (i64)rt_mmap_keyed_flags((i64)p.sq_entries * sizeof(struct k_sqe), 3, 0x8001, fd, 0x10000000);
#else
    i64 m = sys6(S_MMAP, 0, sl, 3, 0x8001, fd, 0);                    /* MAP_SHARED|MAP_POPULATE, IORING_OFF_SQ_RING */
    i64 e = sys6(S_MMAP, 0, (i64)p.sq_entries * sizeof(struct k_sqe), 3, 0x8001, fd, 0x10000000);
    if (m < 0 && m > -4096) m = 0;
    if (e < 0 && e > -4096) e = 0;
#endif
    if (!m || !e) {
#ifdef RT_CELLS
        if (m) rt_munmap_keyed((void*)m, (size_t)sl);
        if (e) rt_munmap_keyed((void*)e, (size_t)p.sq_entries * sizeof(struct k_sqe));
#endif
        SYS(S_CLOSE, fd, 0, 0);
        return false;
    }
    char* b = (char*)m;
    rt_sqh = (uint32_t*)(b + p.sq_head);
    rt_sqt = (uint32_t*)(b + p.sq_tail);
    rt_sqmask = *(uint32_t*)(b + p.sq_mask);
    rt_sqn = p.sq_entries;
    uint32_t* arr = (uint32_t*)(b + p.sq_array);
    for (uint32_t i = 0; i < p.sq_entries; i++) arr[i] = i;
    rt_cqh = (uint32_t*)(b + p.cq_head);
    rt_cqt = (uint32_t*)(b + p.cq_tail);
    rt_cqmask = *(uint32_t*)(b + p.cq_mask);
    rt_cqes = (struct k_cqe*)(b + p.cq_cqes);
    rt_sqes = (struct k_sqe*)e;
    rt_sqlocal = *rt_sqt;
    rt_ring = (int)fd;
    rt_uring = 1;
    rt_ur_arm_epoll();
    return true;
}
/* Takes the completions: an operation's result goes to its rt_uop and wakes its task; the
   epoll set's poll firing collects its events without waiting. */
static void rt_ur_reap(struct k_epoll_event* ev, i64 nev) {
    uint32_t h = *rt_cqh, t = __atomic_load_n(rt_cqt, __ATOMIC_ACQUIRE);
    bool ep = false;
    for (; h != t; h++) {
        struct k_cqe* c = &rt_cqes[h & rt_cqmask];
        uint64_t kind = c->ud & (0xffull << 56);
        if (kind == K_UR_TAG_OP) {
            rt_uop* o = (rt_uop*)(c->ud & ((1ull << 56) - 1));
            o->res = c->res;
            o->done = 1;
            if (o->file) rt_wake_front(o->t); else rt_wake(o->t);
        } else if (kind == K_UR_TAG_EPOLL) {
            ep = true;
            if (!(c->flags & 2)) rt_ur_epoll_armed = false;       /* IORING_CQE_F_MORE: still armed */
        }
    }
    __atomic_store_n(rt_cqh, h, __ATOMIC_RELEASE);
    if (ep) rt_epoll_events(ev, SYS4(S_EPOLL_WAIT, rt_epfd, ev, nev, 0));
    if (!rt_ur_epoll_armed) rt_ur_arm_epoll();
}
/* A ring socket's epoll interest: hangups, and in or out for the time of a readiness wait. */
static void rt_ur_interest(int64_t fd, uint32_t extra) {
    struct k_epoll_event ev = {K_EPOLLRDHUP | K_EPOLLET | extra, (uint64_t)fd};
    SYS4(S_EPOLL_CTL, rt_epfd, 3, fd, &ev);                        /* EPOLL_CTL_MOD */
}

/* Polling before sleeping (design/lexdb.md 9.57, 9.64): when the loop would block with tasks
   waiting for I/O, it first looks without waiting (never past the nearest timer). A client's next
   request then finds the loop awake, which saves the wakeup of this thread (some microseconds of
   latency; an interrupt from the CPU the request arrived on) at the price of the CPU time spent
   looking. By default the window adapts (rt_spin_note), up to 50 us; LXL_SPIN_US=N polls N us
   every time, LXL_SPIN_US=0 never, LXL_SPIN_US=aN adapts up to N us. */
static int64_t rt_spin_ns = -1;
static bool rt_spin_adapt;                 /* the window adapts, up to rt_spin_ns */
#ifdef RT_CELLS
static bool rt_spin_explicit;              /* LXL_SPIN_US was set by the user */
#endif
#ifndef RT_CELLS
static int64_t rt_spin_cur;                /* the adaptive window now */
#endif
#define RT_SPIN_STEP 10000                 /* windows are multiples of 10 us */
#ifndef RT_CELLS
static int64_t rt_spin_gaps[RT_SPIN_N];
static int rt_spin_ngap;
#endif
/* An idle gap (the loop found nothing to run until an event came, took ns later) is noted; the
   window becomes the least multiple of RT_SPIN_STEP, up to the maximum, that would have caught
   80% of the last RT_SPIN_N gaps, else 0: polling pays when the next event nearly always comes
   within it (a client waiting on the reply), not when gaps are long or scattered. */
static void rt_spin_note(int64_t took) {
    rt_spin_gaps[rt_spin_ngap++ % RT_SPIN_N] = took;
    int n = rt_spin_ngap < RT_SPIN_N ? rt_spin_ngap : RT_SPIN_N;
#ifdef RT_CELLS
    /* Already at the minimum window: the previous n-sample window had at
       least 80% of gaps <= RT_SPIN_STEP, and adding a gap <= RT_SPIN_STEP
       while dropping the oldest can only keep or raise that fraction, so
       re-scanning is guaranteed to select RT_SPIN_STEP again. A gap larger
       than RT_SPIN_STEP still recomputes (the window may grow or drop to 0
       after idle). */
    if (rt_spin_cur == RT_SPIN_STEP && took <= RT_SPIN_STEP) return;
#endif
    rt_spin_cur = 0;
    if (n < RT_SPIN_N / 2) return;
    for (int64_t w = RT_SPIN_STEP; w <= rt_spin_ns; w += RT_SPIN_STEP) {
        int in = 0;
        for (int i = 0; i < n; i++) in += rt_spin_gaps[i] <= w;
        if (in * 5 >= n * 4) { rt_spin_cur = w; return; }
    }
}
/* When the heap is idle: the retire queue is drained (when it holds 4 chunks or more), and the
   kept large blocks unmapped, after this long with nothing to run (LXL_TRIM_MS, default 300 ms);
   LXL_TRIM=0 turns it off. */
static int rt_trim_on = -1;
static int64_t rt_trim_delay;
#ifndef RT_CELLS
static int64_t rt_idle_from;
#endif
static void rt_trim_cfg(void) {
    const char* e = getenv("LXL_TRIM");
    rt_trim_on = !(e && e[0] == '0');
    int64_t ms = 300;
    const char* d = getenv("LXL_TRIM_MS");
    if (d) {
        int64_t v = 0;
        int any = 0;
        for (; *d >= '0' && *d <= '9'; d++) {
            v = v * 10 + (*d - '0');
            any = 1;
            if (v > 600000) { v = 600000; break; }
        }
        if (any) ms = v;
    }
    rt_trim_delay = ms * 1000000;
}
#ifdef RT_CELLS
/* Initialise the process-wide poll/trim knobs in rt_init, before any Cell starts, so that no
   worker Cell races on their lazy initialisation (design/cells.md 5: Init). */
static void rt_poll_env_cfg(void) {
    rt_ncpus = rt_ncpu();
    const char* v = getenv("LXL_SPIN_US");
    rt_spin_explicit = v != 0;
    int64_t us = 0;
    if (!v) { v = "50"; rt_spin_adapt = true; }
    else if (*v == 'a') { rt_spin_adapt = true; v++; }
    if (v) for (; *v >= '0' && *v <= '9'; v++) us = us * 10 + (*v - '0');
    rt_spin_ns = us > 1000000 ? 1000000000 : us * 1000;
    rt_trim_cfg();
    rt_mwait_init();
}
#define RT_SPIN_OVER_NS 1000               /* over-subscribed clamp: 1 us */
/* The effective user-space spin window for this Cell.  In the normal
   one-Cell-per-CPU regime it is the configured/adaptive LXL_SPIN_US window;
   when live Cells outnumber the process's affinity CPUs (and the user did not
   explicitly choose LXL_SPIN_US), clamp it to 1 us so parked Cells yield
   logical CPUs to runnable sibling Cells instead of holding TASK_RUNNING. */
static inline int64_t rt_spin_effective_ns(void) {
    int64_t win = rt_spin_adapt ? rt_spin_cur : rt_spin_ns;
    if (!rt_spin_explicit && win > RT_SPIN_OVER_NS &&
        __atomic_load_n(&rt_active_cells, __ATOMIC_RELAXED) > rt_ncpus)
        win = RT_SPIN_OVER_NS;
    return win;
}
#endif
static void rt_poll(bool block, const char* w) {
    struct k_epoll_event ev[256];
    bool spun = false;
#ifdef RT_CELLS
    bool wk_cancel_done = false;
    bool wk_block = false;
#endif
    int64_t idle_from = 0;                 /* adaptive: when the loop found nothing to run */
    if (rt_spin_ns < 0) {
        const char* v = getenv("LXL_SPIN_US");
        int64_t us = 0;
        if (!v) { v = "50"; rt_spin_adapt = true; }
        else if (*v == 'a') { rt_spin_adapt = true; v++; }
        if (v) for (; *v >= '0' && *v <= '9'; v++) us = us * 10 + (*v - '0');
        rt_spin_ns = us > 1000000 ? 1000000000 : us * 1000;
    }
    for (;;) {
#ifdef RT_CELLS
        if (block && !wk_cancel_done && RTC()->id != 0 && rt_cell_cancel_pending()) {
            wk_cancel_done = true;
            rt_cell_cancel_point(true);
        }
        rt_wake_scan_current();
#endif
        int64_t wait = block && !rt_rq_head ? -1 : 0;
        if (rt_nheap) {
            int64_t now = rt_mono();
            while (rt_nheap && rt_heap[0]->wake_at <= now) {
                rt_task* t = rt_heap[0];
                rt_timer_del(t);
                if (t->state == RT_PARKED) t->why = RT_WTIMEOUT;
                rt_wake(t);
            }
            if (rt_rq_head) wait = 0;
            else if (rt_nheap && wait) wait = rt_heap[0]->wake_at - now;
        }
#ifndef RT_CELLS
        if (wait < 0 && !rt_nio && !rt_nsig && !rt_njobs) rt_trap(14, "deadlock: every task is parked", w);
#else
        if (wait < 0 && !rt_nio && !rt_nsig && !rt_njobs && !rt_wake_has_waits())
            rt_trap(14, "deadlock: every task is parked", w);
        /* Without the Cell's eventfd the old bounded poll remains the fallback so a remote
           ring change or a drop's cancel flag is still seen. */
        if (!rt_wake_self_active() && (RTC()->id != 0 || rt_wake_has_waits()) &&
            (wait < 0 || wait > 10000000)) wait = 10000000;
#endif
        if (rt_trim_on < 0) rt_trim_cfg();
        if (!block || rt_rq_head || !rt_trim_on || (rt_mheap.queued < 4 && !rt_mheap.npool)) {
            rt_idle_from = 0;
        } else if (rt_nio || rt_njobs) {
            int64_t now = rt_mono();
            if (!rt_idle_from) rt_idle_from = now;
            int64_t idle = now - rt_idle_from;
            if (idle >= rt_trim_delay) {
                pool_release(&rt_mheap);                 /* a few munmaps */
                if (rt_mheap.queued >= 4) {
                    int64_t until = now + 250000;        /* at most 250 us of retiring */
                    while (rt_mheap.queue && lxllib_heaptrim() && rt_mono() < until) {}
                    if (rt_mheap.queue) {
                        int64_t cap = 5 * 1000000;       /* drain the rest while idle */
                        if (wait < 0 || wait > cap) wait = cap;
                    }
                }
            } else {
                int64_t rem = rt_trim_delay - idle;
                if (wait < 0 || wait > rem) wait = rem;   /* wake when the idle time is up */
            }
        }
#ifdef RT_CELLS
        /* Design 8.4: nring joins rt_nio, so a Cell parked on a ring spins on its
           peers' rings in the adaptive window before the 8.3 sleep handshake. */
        if (wait != 0 && (rt_nio || rt_wake_has_waits()) && rt_spin_ns && !spun) {
#else
        if (wait != 0 && rt_nio && rt_spin_ns && !spun) {
#endif
            spun = true;
#ifdef RT_CELLS
            int64_t win = rt_spin_effective_ns();
#else
            int64_t win = rt_spin_adapt ? rt_spin_cur : rt_spin_ns;
#endif
            int64_t now = rt_mono();
            if (rt_spin_adapt) idle_from = now;
            if (win) {
                int64_t end = now + (wait > 0 && wait < win ? wait : win);
#ifdef RT_CELLS
                void* hw_watch = 0;
                /* Pure ring/join waits can sleep in hardware on one watched
                   cache line (the single ring's producer word or the Cell's
                   multi-wait doorbell).  Keep the pause/epoll path when I/O,
                   signals, jobs or io_uring also need polling each round. */
                if (rt_mwait_kind && !rt_nio && !rt_nsig && !rt_njobs && rt_ring < 0)
                    hw_watch = rt_wake_poll_spin_begin();
                if (hw_watch) {
                    for (;;) {
                        /* Fast local scan burst before the hardware sleep. */
                        for (int k = 0; k < 8 && !rt_rq_head && !rt_pool_done(); k++) {
                            rt_wake_scan_current();
                            if (rt_rq_head || rt_pool_done()) break;
                            __builtin_ia32_pause();
                        }
                        if (rt_rq_head || rt_pool_done()) break;
                        int64_t left = end - rt_mono();
                        if (left <= 0) break;
                        void* watch = rt_wake_poll_spin_prepare();
                        if (!watch) break;
                        /* Store-before-arm: arm the monitor, then recheck all
                           readiness, then sleep until line invalidation or the
                           bounded C0-slice timeout. */
                        rt_monitor_arm(watch);
                        rt_wake_scan_current();
                        if (rt_rq_head || rt_pool_done()) break;
                        left = end - rt_mono();
                        if (left <= 0) break;
                        int64_t slice_ns = left < RT_MWAIT_SLICE_NS ? left : RT_MWAIT_SLICE_NS;
                        rt_monitor_wait_c0(rt_mwait_slice_cycles(slice_ns));
                    }
                    rt_wake_poll_spin_end();
                } else {
                    do {
                        /* Scan ring/join waits directly: pure ring traffic needs no
                           system call. Poll epoll/io_uring only when there is I/O,
                           signals, jobs or the uring to service, as before. */
                        rt_wake_scan_current();
                        if (!rt_rq_head && (rt_nio || rt_nsig || rt_njobs || rt_ring >= 0)) {
                            if (rt_ring >= 0) { rt_ur_submit(0, 0); rt_ur_reap(ev, 256); }
                            else rt_epoll_events(ev, SYS4(S_EPOLL_WAIT, rt_epfd, ev, 256, 0));
                        }
                    } while (!rt_rq_head && !rt_pool_done() && rt_mono() < end);
                }
#else
                do {
                    if (rt_ring >= 0) { rt_ur_submit(0, 0); rt_ur_reap(ev, 256); }
                    else rt_epoll_events(ev, SYS4(S_EPOLL_WAIT, rt_epfd, ev, 256, 0));
                } while (!rt_rq_head && !rt_pool_done() && rt_mono() < end);
#endif
#ifdef RT_CELLS
                if (rt_rq_head && idle_from) {
                    /* At the minimum adaptive window a spin-found gap is at most
                       RT_SPIN_STEP, so skip the extra clock read: the fast path in
                       rt_spin_note would only recompute the same window. */
                    rt_spin_note(rt_spin_cur == RT_SPIN_STEP ? RT_SPIN_STEP
                                                            : rt_mono() - idle_from);
                    idle_from = 0;
                }
#else
                if (rt_rq_head && idle_from) { rt_spin_note(rt_mono() - idle_from); idle_from = 0; }
#endif
            }
            continue;                       /* timers again; then sleep if still nothing */
        }
        if (wait != 0 && rt_mheap.queue) {
            static int trim_on = -1;
#ifdef RT_CELLS
            int trim_v = __atomic_load_n(&trim_on, __ATOMIC_RELAXED);
            if (trim_v < 0) { const char* e = getenv("LXL_TRIM"); trim_v = e && e[0] == '1'; __atomic_store_n(&trim_on, trim_v, __ATOMIC_RELAXED); }
            if (trim_v && rt_mheap.queued >= 4) {    /* keep a few chunks; do not thrash */
#else
            if (trim_on < 0) { const char* e = getenv("LXL_TRIM"); trim_on = e && e[0] == '1'; }
            if (trim_on && rt_mheap.queued >= 4) {   /* keep a few chunks; do not thrash */
#endif
                int64_t until = rt_mono() + 250000;      /* at most 250 us of retiring */
                while (rt_mheap.queue && lxllib_heaptrim() && rt_mono() < until) {}
            }
        }
#ifdef RT_CELLS
        wk_block = rt_wake_self_active() && wait != 0;
        if (wk_block && rt_wake_pre_sleep()) continue;
        if (rt_nio || rt_nsig || rt_njobs || wk_block) {
#else
        if (rt_nio || rt_nsig || rt_njobs) {
#endif
            int ms = wait < 0 ? -1 : wait > (int64_t)INT32_MAX * 1000000 ? INT32_MAX
                   : (int)(wait / 1000000 + (wait % 1000000 != 0));
            if (rt_njobs) ms = rt_pool_check(ms);
            if (rt_ring >= 0) {
                /* one call: submit the queued receives, wait for a completion unless one is in */
                bool have = *rt_cqh != __atomic_load_n(rt_cqt, __ATOMIC_ACQUIRE);
                if (rt_nio || rt_nsig || ms) rt_ur_submit(have || !ms ? 0 : 1, ms);
                __atomic_store_n(&rt_pool_asleep, 0, __ATOMIC_RELAXED);
                rt_ur_reap(ev, 256);
            } else {
                i64 n = rt_nio || rt_nsig || ms ? SYS4(S_EPOLL_WAIT, rt_epfd, ev, 256, ms) : 0;
                __atomic_store_n(&rt_pool_asleep, 0, __ATOMIC_RELAXED);
                rt_epoll_events(ev, n);
            }
#ifdef RT_CELLS
            if (wk_block) rt_wake_after_block();
#endif
        } else if (wait > 0) {
            struct { i64 s, ns; } d = {wait / 1000000000, wait % 1000000000};
            SYS(S_NANOSLEEP, &d, 0, 0);
        }
        if (idle_from && rt_rq_head) {      /* slept: how long the next event took */
            rt_spin_note(rt_mono() - idle_from);
            idle_from = 0;
        }
        if (!block || rt_rq_head) { rt_idle_from = 0; return; }
    }
}
static rt_task* rt_next(const char* w) {
#ifdef RT_CELLS
    if ((rt_nio | rt_nsig | rt_nheap | rt_njobs | (rt_wake_has_waits() ? 1 : 0)) &&
        (++rt_ticks & 63) == 0) rt_poll(false, w);
#else
    if ((rt_nio | rt_nsig | rt_nheap | rt_njobs) && (++rt_ticks & 63) == 0) rt_poll(false, w);
#endif
    rt_task* t = rt_dequeue();
    if (!t) { rt_poll(true, w); t = rt_dequeue(); }
    return t;
}
static void rt_hup_flush(rt_task* t);
static int rt_park_until(bool cancellable, int64_t at, const char* w) {
    rt_task* me = rt_cur;
    if (me->hup_chk_fd) rt_hup_flush(me);
    me->pw = w;
    me->state = RT_PARKED;
    me->cancellable = cancellable;
    me->why = RT_WOK;
    if (at != RT_NEVER) rt_timer_add(me, at);
    rt_task* nx = rt_next(w);
    if (nx != me) rt_switch(nx);
    if (me->hidx) rt_timer_del(me);
    me->cancellable = false;
    return cancellable && me->cancelled ? RT_WCANCEL : me->why;
}
static void rt_park(bool cancellable, const char* w) { rt_park_until(cancellable, RT_NEVER, w); }
static void rt_nopark(const char* w);
static void rt_cancel(rt_task* t) {
    if (t->promise || t->state == RT_DONE || (t->cancelled && !t->rcancel)) return;
    t->cancelled = true;
    t->rcancel = false;             /* a real cancellation: a region's end no longer undoes it */
    for (rt_scope* s = t->scopes; s; s = s->outer)
        for (rt_task* u = s->tasks; u; u = u->snext) rt_cancel(u);
    if (t->state == RT_PARKED && t->cancellable) rt_wake(t);
}
__attribute__((noreturn)) static void rt_task_boot(void) {
    rt_resumed();
    rt_task* t = rt_cur;
    void* r = t->run(t->job);
    t->job = 0;
    while (t->forgotten && r) { void* x = r; r = 0; t->resdrop(x); }
    t->res = r;
    t->state = RT_DONE;
    rt_ntasks--;
    rt_scope* s = t->scope;
    if (t->sprev) t->sprev->snext = t->snext; else s->tasks = t->snext;
    if (t->snext) t->snext->sprev = t->sprev; else s->last = t->sprev;
    t->scope = 0;
    if (--s->live == 0 && s->closing) rt_wake(s->owner);
    if (t->waiter) rt_wake(t->waiter);
    rt_task* nx = rt_next(s->owner->pw ? s->owner->pw : "runtime");
    rt_dead = t;
    rt_switch(nx);
    __builtin_unreachable();
}

void* lxllib_task_scope_open(void) {
    rt_scope* s = rt_alloc(sizeof *s);
    s->owner = rt_cur; s->outer = rt_cur->scopes; s->tasks = s->last = 0; s->live = 0; s->closing = false;
    rt_cur->scopes = s;
    return s;
}
void lxllib_task_scope_close(void* p, const char* w) {
    rt_scope* s = p;
    rt_nopark(w);
    while (s->live > 0) { s->closing = true; rt_park(false, w); }
    s->closing = false;
    rt_cur->scopes = s->outer;
    rt_free(s);
}
void* lxllib_task_start(void* sp, void* run, void* job, void* resdrop) {
    rt_scope* s = sp;
    rt_task* t = rt_alloc(sizeof *t);
    memset(t, 0, sizeof *t);
    t->stk = rt_stack_get();
    t->run = (void* (*)(void*))run; t->job = job; t->resdrop = (void (*)(void*))resdrop;
    t->refs = 2;
    t->cancelled = rt_cur->cancelled;
    t->deadline = rt_cur->deadline;
    t->scope = s;
    t->sprev = s->last;
    if (s->last) s->last->snext = t; else s->tasks = t;
    s->last = t;
    s->live++;
    rt_ntasks++;
    uint64_t* top = (uint64_t*)(t->stk + RT_GUARD + RT_STACK);
    uint32_t mx;
    uint16_t cw;
    __asm__ volatile("stmxcsr %0" : "=m"(mx));
    __asm__ volatile("fnstcw %0" : "=m"(cw));
    *--top = 0;
    *--top = (uint64_t)(uintptr_t)rt_task_boot;
    for (int i = 0; i < 6; i++) *--top = 0;
    *--top = (uint64_t)mx | (uint64_t)cw << 32;
    t->sp = top;
    rt_enqueue(t);
    return t;
}
int64_t lxllib_task_wait(void* p, const char* w) {
    rt_task* t = p;
    rt_nopark(w);
    while (t->state != RT_DONE) {
        if (rt_cur->cancelled) return 1;
        if (rt_expired()) return 3;
        t->waiter = rt_cur;
        rt_park_until(true, rt_cur->deadline, w);
        t->waiter = 0;
    }
    return t->abandoned ? 2 : 0;
}
int64_t lxllib_task_wait_any(void** ts, int64_t n, const char* w) {
    rt_nopark(w);
    for (;;) {
        for (int64_t i = 0; i < n; i++)
            if (((rt_task*)ts[i])->state == RT_DONE) return i;
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -2;
        for (int64_t i = 0; i < n; i++) ((rt_task*)ts[i])->waiter = rt_cur;
        rt_park_until(true, rt_cur->deadline, w);
        for (int64_t i = 0; i < n; i++) ((rt_task*)ts[i])->waiter = 0;
    }
}
void lxllib_task_forget(void* p) {
    rt_task* t = p;
    if (t->state == RT_DONE) {
        if (t->res) { void* x = t->res; t->res = 0; t->resdrop(x); }
    } else {
        t->forgotten = true;
        rt_cancel(t);
    }
    rt_release(t);
}
/* Scope.spawn: the future is given up without cancelling its task; its result is dropped when
   there is one. The scope still waits for the task. */
void lxllib_task_detach(void* p) {
    rt_task* t = p;
    if (t->state == RT_DONE) {
        if (t->res) { void* x = t->res; t->res = 0; t->resdrop(x); }
    } else {
        t->forgotten = true;
    }
    rt_release(t);
}
void lxllib_task_join(void* p, const char* w) {
    rt_task* t = p;
    rt_cancel(t);
    while (t->state != RT_DONE && !t->promise) {
        t->waiter = rt_cur;
        rt_park(false, w);
        t->waiter = 0;
    }
    lxllib_task_forget(t);
}
void* lxllib_task_take(void* p) {
    rt_task* t = p;
    void* r = t->res;
    t->res = 0;
    rt_release(t);
    return r;
}
/* An explicit yield looks at the timers and sockets every time (without waiting), not every
   64 switches: it asks for the others to run, and a task that is woken by a socket is one of
   them (a long computation yielding now and then lets a waiting client in at once). */
int64_t lxllib_task_yield(const char* w) {
    rt_nopark(w);
#ifdef RT_CELLS
    rt_cell_cancel_point(false);
#endif
    if (rt_cur->hup_chk_fd) rt_hup_flush(rt_cur);
#ifdef RT_CELLS
    if (rt_nio | rt_nsig | rt_nheap | rt_njobs || rt_wake_has_waits()) rt_poll(false, w);
#else
    if (rt_nio | rt_nsig | rt_nheap | rt_njobs) rt_poll(false, w);
#endif
    if (rt_rq_head) {
        rt_enqueue(rt_cur);
        rt_switch(rt_dequeue());
    }
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
int64_t lxllib_task_cancelled(void) { return rt_cur->cancelled; }
/* The bytes of stack the running task has left below the caller's frame (task.stackLeft): a task's
   down to its guard page, the root task's down to the stack limit (RLIMIT_STACK) under main's first
   frame. A program that recurses on input checks it to fail gracefully before an overflow (exit 4). */
int64_t lxllib_task_stack_left(void) {
    char* sp = (char*)__builtin_frame_address(0);
#ifdef RT_CELLS
    if (rt_cur == &rt_root) return (int64_t)rt_stack_max - (int64_t)(rt_stack_top - sp);
#endif
    if (rt_cur->stk) return (int64_t)(sp - (rt_cur->stk + RT_GUARD));
    return (int64_t)rt_stack_max - (int64_t)(rt_stack_top - sp);
}
int64_t lxllib_task_check(const char* w) {
    rt_nopark(w);
#ifdef RT_CELLS
    rt_cell_cancel_point(false);
#endif
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
int64_t lxllib_task_sleep(int64_t ms, const char* w) {
    int64_t c = lxllib_task_check(w);
    if (c || ms <= 0) return c;
    int64_t at = rt_after(ms), dl = rt_cur->deadline;
    int r = rt_park_until(true, at < dl ? at : dl, w);
    return r == RT_WTIMEOUT && at <= dl ? 0 : r;
}
int64_t lxllib_task_within(int64_t ms) {
    int64_t old = rt_cur->deadline, at = rt_after(ms);
    if (at < old) rt_cur->deadline = at;
    return old;
}
void lxllib_task_restore(int64_t old) { rt_cur->deadline = old; }

/* ---- sockets (rt.h's, with raw system calls; results are counts or descriptors, or -errno) */
static void rt_fd_table(i64 fd) {
    if (fd >= rt_nfds) {
        int64_t n = rt_nfds ? rt_nfds : 64;
        while (n <= fd) n *= 2;
        rt_fdw* f = realloc(rt_fds, (size_t)n * sizeof *rt_fds);
        if (!f) rt_trap(2, "out of memory", "runtime");
        memset(f + rt_nfds, 0, (size_t)(n - rt_nfds) * sizeof *f);
        rt_fds = f;
        rt_nfds = n;
    }
}
/* The runtime's own descriptors (the epoll set, the signalfd, the helper pool's eventfd, the
   io_uring ring) live for the whole process. They must not take 0-2, which a program may start
   with closed, nor a number a program opens itself (a shell's `exec 3>f`): a program owns 0, 1,
   2 and everything it opens from 3 up, however high it opens (an applet that takes 4096
   explicitly included). So each is moved with F_DUPFD_CLOEXEC to the top of the descriptor
   range: RLIMIT_NOFILE less RT_FD_GAP, so that the program's own descriptors stay below them.
   A small limit (hush's `ulimit -n 100`) puts the range just below it instead, and a limit of
   RT_FD_GAP + 3 or less leaves the runtime only what the program has not taken: at an absurdly
   small limit a collision is unavoidable, and the runtime takes the highest few. With
   RLIM_INFINITY (or a limit past 2147483647) there is no usable top, so RT_FD_TOP is it. When
   the move fails (the descriptor table is full) the original stays: the old behaviour, still
   close-on-exec. */
#define RT_FD_TOP 65536
#define RT_FD_GAP 8
static i64 rt_fd_base(void) {
    struct { uint64_t cur, max; } rl;
    if (SYS(S_GETRLIMIT, 7, &rl, 0) < 0 || rl.cur == ~0UL || rl.cur > 2147483647UL) return RT_FD_TOP;
    i64 hi = rl.cur > RT_FD_GAP ? (i64)rl.cur - RT_FD_GAP : 3;
    return hi < 3 ? 3 : hi;
}
static i64 rt_fd_high(i64 fd) {
    if (fd < 0) return fd;
    i64 base = rt_fd_base();
    if (fd >= base) return fd;
    i64 n = SYS(S_FCNTL, fd, 1030, base);                         /* F_DUPFD_CLOEXEC */
    if (n < 0) { SYS(S_FCNTL, fd, 2, 1); return fd; }             /* F_SETFD, FD_CLOEXEC */
    SYS(S_CLOSE, fd, 0, 0);
    return n;
}
/* The epoll set exists and rt_fds has room for fd: 0, or -errno. */
static i64 rt_fd_room(i64 fd) {
    if (rt_epfd < 0) {
        i64 e = SYS(S_EPOLL_CREATE1, K_O_CLOEXEC, 0, 0);
        if (e < 0) return e;
        rt_epfd = (int)rt_fd_high(e);
    }
    rt_fd_table(fd);
    return 0;
}
static int64_t rt_net_new(i64 fd) {
    i64 e = rt_fd_room(fd);
    if (e < 0) { SYS(S_CLOSE, fd, 0, 0); return e; }
    bool ur = rt_uring_on();
    struct k_epoll_event ev = {(ur ? 0 : K_EPOLLIN | K_EPOLLOUT) | K_EPOLLRDHUP | K_EPOLLET, (uint64_t)fd};
    i64 r = SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev);             /* EPOLL_CTL_ADD */
    if (r < 0) { SYS(S_CLOSE, fd, 0, 0); return r; }
    rt_fds[fd].reg = 1;
    rt_fds[fd].ur = ur;
    rt_fds[fd].lazy = 0;
    rt_fds[fd].hup = 0;
    rt_fds[fd].hupmode = rt_fds[fd].gone = rt_fds[fd].halves = 0;
    rt_nreg++;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    return fd;
}
/* struct sockaddr_in or sockaddr_in6 in ss (28 bytes); its length */
static int rt_net_sa(int64_t fam, const uint8_t* a, int64_t port, unsigned char* ss) {
    memset(ss, 0, 28);
    ss[0] = fam == 6 ? 10 : 2;                                   /* AF_INET6, AF_INET */
    ss[2] = (unsigned char)(port >> 8);
    ss[3] = (unsigned char)port;
    if (fam == 6) { memcpy(ss + 8, a, 16); return 28; }
    memcpy(ss + 4, a, 4);
    return 16;
}
int64_t lxllib_net_listen(int64_t fam, const uint8_t* a, int64_t port, int64_t backlog, int64_t reuseport) {
    unsigned char ss[28];
    int n = rt_net_sa(fam, a, port, ss);
    i64 fd = SYS(S_SOCKET, ss[0], 1 | K_O_NONBLOCK | K_O_CLOEXEC, 0);  /* SOCK_STREAM */
    if (fd < 0) return fd;
    int one = 1;
    i64 r = sys6(S_SETSOCKOPT, fd, 1, 2, (i64)&one, sizeof one, 0);    /* SOL_SOCKET, SO_REUSEADDR */
    if (r >= 0 && reuseport) r = sys6(S_SETSOCKOPT, fd, 1, 15, (i64)&one, sizeof one, 0);   /* SO_REUSEPORT */
    if (r >= 0) r = SYS(S_BIND, fd, ss, n);
    if (r >= 0) r = SYS(S_LISTEN, fd, backlog, 0);
    if (r < 0) { SYS(S_CLOSE, fd, 0, 0); return r; }
    rt_fd_table(fd);
    rt_fds[fd].reg = 0;
    rt_fds[fd].lazy = 1;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    return fd;
}
int64_t lxllib_net_connect(int64_t fam, const uint8_t* a, int64_t port, int64_t* pending) {
    unsigned char ss[28];
    int n = rt_net_sa(fam, a, port, ss);
    i64 fd = SYS(S_SOCKET, ss[0], 1 | K_O_NONBLOCK | K_O_CLOEXEC, 0);
    if (fd < 0) return fd;
    *pending = 0;
    i64 r = SYS(S_CONNECT, fd, ss, n);
    if (r < 0) {
        if (r != -K_EINPROGRESS) { SYS(S_CLOSE, fd, 0, 0); return r; }
        *pending = 1;
    }
    return rt_net_new(fd);
}
int64_t lxllib_net_accept(int64_t fd) {
    i64 c = SYS4(S_ACCEPT4, fd, 0, 0, K_O_NONBLOCK | K_O_CLOEXEC);
    return c < 0 ? c : rt_net_new(c);
}
int64_t lxllib_net_read(int64_t fd, void* b, int64_t n) { return SYS(S_READ, fd, b, n); }
int64_t lxllib_net_write(int64_t fd, const void* b, int64_t n) {
    return sys6(S_SENDTO, fd, (i64)b, n, 0x4000, 0, 0);          /* MSG_NOSIGNAL */
}
int64_t lxllib_net_addr(int64_t fd, int64_t peer, uint8_t* out) {
    unsigned char ss[128];
    int n = sizeof ss;
    i64 r = SYS(peer ? S_GETPEERNAME : S_GETSOCKNAME, fd, ss, &n);
    if (r < 0) return r;
    memset(out, 0, 19);
    if (ss[0] == 1) { out[0] = 1; return 0; }                     /* AF_UNIX: no port or address bytes */
    out[1] = ss[2];
    out[2] = ss[3];
    if (ss[0] == 10) { out[0] = 6; memcpy(out + 3, ss + 8, 16); }
    else { out[0] = 4; memcpy(out + 3, ss + 4, 4); }
    return 0;
}
int64_t lxllib_net_nodelay(int64_t fd, int64_t on) {
    int v = on != 0;
    i64 r = sys6(S_SETSOCKOPT, fd, 6, 1, (i64)&v, sizeof v, 0);   /* IPPROTO_TCP, TCP_NODELAY */
    return r < 0 ? r : 0;
}
int64_t lxllib_net_soerror(int64_t fd) {
    int v = 0, n = sizeof v;
    i64 r = sys6(S_GETSOCKOPT, fd, 1, 4, (i64)&v, (i64)&n, 0);   /* SOL_SOCKET, SO_ERROR */
    return r < 0 ? -r : v;
}
int64_t lxllib_net_shutdown(int64_t fd, int64_t how) {
    i64 r = SYS(S_SHUTDOWN, fd, how, 0);
    return r < 0 ? r : 0;
}
void lxllib_net_close(int64_t fd) {
    if (fd < rt_nfds) {
        rt_fds[fd].rd = rt_fds[fd].wr = 0;
        if (rt_fds[fd].reg == 1) rt_nreg--;
        rt_fds[fd].reg = rt_fds[fd].lazy = 0;
        rt_fds[fd].hup = 0;
        rt_fds[fd].hupmode = rt_fds[fd].gone = rt_fds[fd].halves = 0;
        rt_fds[fd].ur = 0;
    }
#ifdef RT_CELLS
    rt_cell_fd_close(fd);
#else
    SYS(S_CLOSE, fd, 0, 0);
#endif
}
int64_t lxllib_net_wait(int64_t fd, int64_t dir, const char* w) {
    rt_nopark(w);
    if (rt_cur->cancelled) return 1;
    if (rt_expired()) return 3;
    if (!rt_fds[fd].reg) {                                         /* a listener's first wait (rt.h) */
        i64 e = rt_fd_room(fd);
        if (e < 0) return e;
        struct k_epoll_event ev = {K_EPOLLIN | K_EPOLLET | K_EPOLLEXCLUSIVE, (uint64_t)fd};
        if (SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev) < 0) {
            ev.events = K_EPOLLIN | K_EPOLLET;
            e = SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev);
            if (e < 0) return e;
        }
        rt_fds[fd].reg = 1;
        rt_nreg++;
    }
    bool ur = rt_fds[fd].ur;
    if (ur) rt_ur_interest(fd, dir ? K_EPOLLOUT : K_EPOLLIN);
    if (dir) rt_fds[fd].wr = rt_cur; else rt_fds[fd].rd = rt_cur;
    rt_nio++;
    int r = rt_park_until(true, rt_cur->deadline, w);
    rt_nio--;
    if (dir) rt_fds[fd].wr = 0; else rt_fds[fd].rd = 0;
    if (ur) rt_ur_interest(fd, 0);
    return r;
}
/* Reads what has arrived, up to n bytes, parking until there is something: the count (0 at the
   end of the stream), -errno, or 0 with *stop 1 (cancelled) or 3 (the deadline passed). Through
   the ring, a receive is queued and the task parks until it completes; if the task is stopped
   first, the receive is cancelled and its completion still awaited (the kernel may be writing
   into b until then), and data that arrived meanwhile is returned rather than lost. */
int64_t lxllib_net_recv(int64_t fd, void* b, int64_t n, const char* w, int64_t* stop) {
    *stop = 0;
    if (fd >= rt_nfds || !rt_fds[fd].ur) {
        for (;;) {
            i64 k = SYS(S_READ, fd, b, n);
            if (k >= 0) return k;
            if (k == -K_EAGAIN) {
                int64_t r = lxllib_net_wait(fd, 0, w);
                if (r < 0) return r;
                if (r) { *stop = r; return 0; }
            } else if (k != -4) return k;                           /* EINTR: again */
        }
    }
    if (n <= 0) return 0;
    rt_nopark(w);
    if (rt_cur->cancelled) { *stop = 1; return 0; }
    if (rt_expired()) { *stop = 3; return 0; }
    rt_uop o = {rt_cur, 0, 0};
    struct k_sqe* q = rt_sqe();
    q->op = K_UR_RECV;
    q->fd = (int32_t)fd;
    q->addr = (uint64_t)b;
    q->len = (uint32_t)(n > 0x7fffffff ? 0x7fffffff : n);
    q->ud = rt_uop_ud(&o);
    rt_fds[fd].rd = rt_cur;             /* a hangup wakes it too (it parks again until o is done) */
    rt_nio++;
    int r = RT_WOK;
    while (!o.done) {
        r = rt_park_until(true, rt_cur->deadline, w);
        if (r != RT_WOK && !o.done) {
            struct k_sqe* c = rt_sqe();
            c->op = K_UR_CANCEL;
            c->addr = rt_uop_ud(&o);
            c->ud = K_UR_TAG_CANCEL;
            /* submitted and reaped now: a receive waiting for data is cancelled inline, so the
               task goes on in this turn as with epoll; one in progress is awaited */
            struct k_epoll_event ev[64];
            rt_ur_submit(0, 0);
            rt_ur_reap(ev, 64);
            while (!o.done) rt_park_until(false, RT_NEVER, w);
        }
    }
    rt_nio--;
    rt_fds[fd].rd = 0;
    i64 res = o.res;
    /* stopped: bytes that arrived are returned (they were taken from the socket); the end of the
       stream is not, it consumes nothing and a later read sees it again (a peer's close can be
       completed before the cancel: net_read_cancel on Linux 7.2) */
    if (r == RT_WOK || res > 0) return res == -K_ECANCELED ? -4 : res;
    *stop = r;
    return 0;
}
/* fs's file operations (op 0 pread, 1 pwrite, 2 fdatasync, 3 fsync, 4 fallocate with mode 0)
   through the ring: the result (a count, 0, or -errno), parking the task until it completes; not
   cancellable (the operation is not undone by stopping the wait). RT_NORING when there is no
   ring, or when no other task could run meanwhile: then fs makes the call itself (a blocking C
   call, which then runs on this thread, as rt_blocking would). */
#define RT_NORING (-((int64_t)1 << 40))
static bool rt_cc_timed(void);
int64_t lxllib_file_op(int64_t op, int64_t fd, void* b, int64_t n, int64_t off, const char* w) {
    if (!rt_uring_on()) return RT_NORING;
    rt_nopark(w);
    if (!rt_rq_head && !rt_nio && !rt_nheap && !rt_njobs && !rt_cc_timed()) return RT_NORING;
    rt_uop o = {rt_cur, 0, 0, 1};
    struct k_sqe* q = rt_sqe();
    q->fd = (int32_t)fd;
    q->ud = rt_uop_ud(&o);
    switch (op) {
    case 0: case 1: case 5:
        q->op = op == 1 ? K_UR_WRITE : K_UR_READ;
        q->addr = (uint64_t)b;
        q->len = (uint32_t)(n > 0x7ffff000 ? 0x7ffff000 : n);     /* as read(2) caps a call */
        q->off = (uint64_t)off;
        break;
    case 2: case 3:
        q->op = K_UR_FSYNC;
        q->opflags = op == 2;                                       /* IORING_FSYNC_DATASYNC */
        break;
    default:
        q->op = K_UR_FALLOCATE;
        q->off = (uint64_t)off;
        q->addr = (uint64_t)n;                                      /* the length; len is the mode */
        break;
    }
    /* A read of an O_DIRECT descriptor (op 5, fs.preadDirect) while other tasks are runnable goes
       to the kernel's io-wq workers (IOSQE_ASYNC): issuing it inline costs this thread the block
       layer's work and the drive's interrupt, about a quarter of its time when it is the
       bottleneck (design/lexdb.md 9.62). With nothing else to run it is issued inline, which is
       quicker for the one waiting. A buffered read (op 0) is always tried inline first: from the
       page cache it completes there, a copy; a miss goes to io-wq by itself (9.69). */
    if (op == 5 && rt_rq_head) q->flags |= 16;                       /* IOSQE_ASYNC */
    /* Started now, not at the loop's next look at the ring: with other tasks runnable that may be
       64 task switches away, and lexdb's log writer waits on this (design/lexdb.md 9.60). */
    if (rt_rq_head) rt_ur_submit(0, 0);
    rt_nio++;
    while (!o.done) rt_park_until(false, RT_NEVER, w);
    rt_nio--;
    return o.res;
}
void* lxllib_task_promise(void* resdrop) {
    rt_task* t = rt_alloc(sizeof *t);
    memset(t, 0, sizeof *t);
    t->promise = true;
    t->resdrop = (void (*)(void*))resdrop;
    t->refs = 2;
    return t;
}
void lxllib_task_complete(void* p, void* res) {
    rt_task* t = p;
    t->state = RT_DONE;
    if (t->forgotten) t->resdrop(res); else t->res = res;
    if (t->waiter) rt_wake(t->waiter);
    rt_release(t);
}
void lxllib_task_abandon(void* p) {
    rt_task* t = p;
    t->state = RT_DONE;
    t->abandoned = true;
    if (t->waiter) rt_wake(t->waiter);
    rt_release(t);
}

struct rt_shared {
    int64_t rc;
    int64_t wk;                     /* weak handles (task.Weak): the block outlives the value for them */
    bool busy;                      /* its with is open: opened at w, inside the with up */
    const char* w;
    rt_shared* up;
    void* box;
    void (*drop)(void*);
};
static void rt_nopark(const char* w) {
    if (rt_with_top) rt_trap_with(13, "a task parked inside Shared.with", rt_with_top->w, w);
}
void* lxllib_sh_new(void* box, void* drop) {
    rt_shared* s = rt_alloc(sizeof *s);
    s->rc = 1; s->wk = 0; s->busy = false; s->box = box; s->drop = (void (*)(void*))drop;
    return s;
}
void rt_sh_dup(void* p) { if (p) ((rt_shared*)p)->rc++; }
static void rt_sh_free(rt_shared* s) {
    void* b = s->box;
    void (*d)(void*) = s->drop;
    s->box = 0;
    if (s->wk == 0) rt_free(s);     /* else the last weak handle frees it */
    if (rt_cur->shdrop) { rt_dpush(d, b); return; }
    rt_cur->shdrop++;
    rt_drun(d, b);
    rt_cur->shdrop--;
}
void rt_sh_drop(void* p) {
    rt_shared* s = p;
    if (s && --s->rc == 0 && !s->busy) rt_sh_free(s);
}
void* lxllib_sh_enter(void* p, const char* w) {
    rt_shared* s = p;
    if (s->busy) rt_trap_with(13, "Shared.with on a value whose with is already open", s->w, w);
    s->busy = true;
    s->w = w;
    s->up = rt_with_top;
    rt_with_top = s;
    return s->box;
}
void lxllib_sh_leave(void* p, void* box) {
    rt_shared* s = p;
    s->box = box;
    s->busy = false;
    rt_with_top = s->up;
    if (s->rc == 0) rt_sh_free(s);
}
/* task.Weak: a handle that does not keep the value (design/consistency.md, finding 1). */
void* lxllib_sh_weak(void* p) { ((rt_shared*)p)->wk++; return p; }
void lxllib_weak_drop(void* p) {
    rt_shared* s = p;
    if (--s->wk == 0 && s->rc == 0 && !s->busy) rt_free(s);
}
/* Another strong handle while one exists, else 0 (the value is gone). */
void* lxllib_weak_upgrade(void* p) {
    rt_shared* s = p;
    if (s->rc == 0) return 0;
    s->rc++;
    return p;
}

/* ------------------------------------------------------------ the helper pool (stage C1c)
   rt.h's descriptor wait for a C library's socket (lxllib_fd_wait) and its helper pool for
   blocking C calls (rt_blocking), with raw system calls: the queue's lock and the helpers'
   wait are futexes, the wakeup an eventfd in the epoll set. A program that calls a blocking
   extern is always dynamically linked (x64gen.dynNames), so libc is loaded: the helpers are
   created with libc's pthread_create (rt_n_libc[3]), which gives each its TLS (errno) and an
   8 MiB stack with a guard page, and the C functions they run use libc's malloc (the executable
   exports no symbols, so the C libraries never bind to the runtime's). A helper runs only the
   thunk and the C function: never Lexell code, the runtime's allocator, reference counts, task
   structures or the output buffer; errno is libc's per-thread errno (rt_errno_at). Signals are
   blocked on the helpers (they inherit the creator's mask, set with rt_sigprocmask around the
   creation), and the SIGSEGV handler ignores a fault on any thread but main's. */

enum { S_RT_SIGPROCMASK = 14, S_FUTEX = 202, S_EVENTFD2 = 290 };
#define K_EPOLLONESHOT (1u << 30)
#define K_ENOENT 2
#define K_FUTEX_WAIT_PRIVATE 128
#define K_FUTEX_WAKE_PRIVATE 129

static int64_t rt_fd_until(int64_t ms, bool cancellable) {
    int64_t at = cancellable ? rt_cur->deadline : RT_NEVER;
    if (ms > 0 && rt_after(ms) < at) at = rt_after(ms);
    return at;
}
static void rt_fork_check(void);
int64_t lxllib_fd_wait(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    rt_nopark(w);
    rt_fork_check();
    if (cancellable && rt_cur->cancelled) return 1;
    if ((cancellable && rt_expired()) || ms == 0) return 3;
    i64 e = rt_fd_room(fd);
    if (e < 0) return e;
    struct k_epoll_event ev = {(dir == 1 ? 0 : K_EPOLLIN | K_EPOLLRDHUP) | (dir ? K_EPOLLOUT : 0) | K_EPOLLONESHOT,
                               (uint64_t)fd};
    e = SYS4(S_EPOLL_CTL, rt_epfd, 3, fd, &ev);                  /* EPOLL_CTL_MOD */
    if (e == -K_ENOENT) e = SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev);
    if (e < 0) return e;
    if (rt_fds[fd].reg != 1) rt_fds[fd].reg = 2;
    if (dir != 1) rt_fds[fd].rd = rt_cur;
    if (dir != 0) rt_fds[fd].wr = rt_cur;
    rt_nio++;
    int r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
    rt_nio--;
    if (rt_fds[fd].rd == rt_cur) rt_fds[fd].rd = 0;
    if (rt_fds[fd].wr == rt_cur) rt_fds[fd].wr = 0;
    return r;
}

typedef struct rt_job rt_job;
struct rt_job {
    void (*fn)(void*);
    void* a;
    int err;
    bool done;
    rt_task* t;
    rt_job* next;
};
#ifndef RT_CELLS
static int rt_pool_lk;                     /* the queues' lock: 0 free, 1 taken, 2 taken with waiters */
static int rt_pool_seq;                    /* changed (and woken) when a job is queued */
static rt_job *rt_jq, *rt_jq_tail;         /* queued (under the lock) */
static rt_job* rt_jdone;                   /* finished, the latest first (under the lock) */
static int rt_pool_idle;                   /* helpers waiting for a job (under the lock) */
static int rt_pool_efd = -1;
static int rt_npool;                       /* helpers started; -1: none */
#endif
/* Spinning (stage C1c): a short C call is done in a few microseconds, while putting a thread
   to sleep and waking it costs tens (55 us a round trip measured on WSL2). So a helper that
   finds no job looks again for RT_SPIN_NS before it sleeps, and the event loop, with no task to
   run but jobs out, looks at the done list for as long before it sleeps in epoll_wait. Neither
   spins when the process may use only one CPU (sched_getaffinity at the pool's start), where it
   would only delay the thread it waits for. A queued job wakes a sleeping helper only when the
   spinning ones are fewer than the jobs queued. */
#define RT_SPIN_NS 50000
#ifndef RT_CELLS
static bool rt_pool_spins;
static int rt_pool_spinning;                /* helpers spinning for a job (atomic) */
static int rt_jqn;                          /* jobs queued (under the lock) */
#endif
static bool rt_pool_spin(void) {
    if (!rt_pool_spins) return false;
#ifdef RT_CELLS
    /* Over-subscribed Cell processes yield instead of holding a core in PAUSE. */
    if (!rt_spin_explicit && __atomic_load_n(&rt_active_cells, __ATOMIC_RELAXED) > rt_ncpus)
        return __atomic_load_n(&rt_jdone, __ATOMIC_ACQUIRE) != 0;
#endif
    int64_t t0 = rt_mono();
    for (int k = 1;; k++) {
        if (__atomic_load_n(&rt_jdone, __ATOMIC_ACQUIRE)) return true;
        __builtin_ia32_pause();
        if ((k & 63) == 0 && rt_mono() - t0 > RT_SPIN_NS) return false;
    }
}
static void rt_helper_spin(void) {
    if (!rt_pool_spins) return;
#ifdef RT_CELLS
    if (!rt_spin_explicit && __atomic_load_n(&rt_active_cells, __ATOMIC_RELAXED) > rt_ncpus &&
        !__atomic_load_n(&rt_jq, __ATOMIC_RELAXED))
        return;
#endif
    __atomic_add_fetch(&rt_pool_spinning, 1, __ATOMIC_RELAXED);
    int64_t t0 = rt_mono();
    for (int k = 1;; k++) {
        if (__atomic_load_n(&rt_jq, __ATOMIC_RELAXED)) break;
        __builtin_ia32_pause();
        if ((k & 63) == 0 && rt_mono() - t0 > RT_SPIN_NS) break;
    }
    __atomic_sub_fetch(&rt_pool_spinning, 1, __ATOMIC_RELAXED);
}

static void rt_pool_lock(void) {
    int c = 0;
    if (__atomic_compare_exchange_n(&rt_pool_lk, &c, 1, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED)) {
#ifdef RT_CELLS
        rt_cell_crit_add(1);
#endif
        return;
    }
    if (c != 2) c = __atomic_exchange_n(&rt_pool_lk, 2, __ATOMIC_ACQUIRE);
    while (c != 0) {
        SYS4(S_FUTEX, &rt_pool_lk, K_FUTEX_WAIT_PRIVATE, 2, 0);
        c = __atomic_exchange_n(&rt_pool_lk, 2, __ATOMIC_ACQUIRE);
    }
#ifdef RT_CELLS
    rt_cell_crit_add(1);
#endif
}
static void rt_pool_unlock(void) {
#ifdef RT_CELLS
    rt_cell_crit_add(-1);
#endif
    if (__atomic_exchange_n(&rt_pool_lk, 0, __ATOMIC_RELEASE) == 2) SYS4(S_FUTEX, &rt_pool_lk, K_FUTEX_WAKE_PRIVATE, 1, 0);
}
static void* rt_helper(void* unused) {
    (void)unused;
    for (;;) {
        rt_helper_spin();
        rt_pool_lock();
        while (!rt_jq) {
#ifdef RT_CELLS
            /* A Cell stopping its pool has this set only after its last job was queued: queued
               jobs still run (drained), then the helper exits. */
            if (RTC()->self->helper_stop) { rt_pool_unlock(); return 0; }
#endif
            int seq = __atomic_load_n(&rt_pool_seq, __ATOMIC_RELAXED);
            rt_pool_idle++;
            rt_pool_unlock();
            SYS4(S_FUTEX, &rt_pool_seq, K_FUTEX_WAIT_PRIVATE, seq, 0);
            rt_pool_lock();
            rt_pool_idle--;
        }
        rt_job* j = rt_jq;
        __atomic_store_n(&rt_jq, j->next, __ATOMIC_RELAXED);
        if (!rt_jq) rt_jq_tail = 0;
        rt_jqn--;
        rt_pool_unlock();
        rt_errno = j->err;
        j->fn(j->a);
        j->err = rt_errno;
        rt_pool_lock();
        j->next = rt_jdone;                 /* j belongs to its task again from here */
        __atomic_store_n(&rt_jdone, j, __ATOMIC_RELEASE);
        rt_pool_unlock();
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        if (__atomic_load_n(&rt_pool_asleep, __ATOMIC_RELAXED)) {
            uint64_t one = 1;
            SYS(S_WRITE, rt_pool_efd, &one, 8);
        }
    }
    return 0;
}
/* The eventfd in the epoll set that a finished job (a helper's, or a par.map's) writes when the
   event loop sleeps: opened by whichever pool starts first. */
static void rt_pool_efd_open(void) {
    if (rt_pool_efd >= 0) return;
    i64 fd = rt_fd_room(0);
    if (fd >= 0) fd = SYS(S_EVENTFD2, 0, K_O_NONBLOCK | K_O_CLOEXEC, 0);
    if (fd >= 0) fd = rt_fd_high(fd);
    if (fd < 0) rt_trap(2, "out of memory (a thread pool)", "runtime");
    rt_pool_efd = (int)fd;
    struct k_epoll_event ev = {K_EPOLLIN | K_EPOLLET, RT_POOL_TAG};
    if (SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev) < 0) rt_trap(2, "out of memory (a thread pool)", "runtime");
}
static void rt_pool_start(void) {
    const char* e = getenv("LXL_HELPERS");
    int n = e && *e ? atoi(e) : 4;
    rt_npool = -1;
#ifdef RT_CELLS
    rt_cell* c = RTC()->self;
    c->helper_stop = 0;
    for (int i = 0; i < 64; i++) c->helpers[i] = 0;
#endif
    if (n <= 0 || !rt_n_libc[3]) return;
    if (n > 64) n = 64;
    uint64_t cpus[16] = {0};                                     /* sched_getaffinity */
    i64 nb = SYS(204, 0, sizeof cpus, cpus), ncpu = 0;
    for (i64 i = 0; i < nb / 8; i++) ncpu += __builtin_popcountll(cpus[i]);
    rt_pool_spins = ncpu > 1;
    rt_pool_efd_open();
    unsigned long all = ~0UL, old = 0;
    SYS4(S_RT_SIGPROCMASK, 2, &all, &old, 8);                    /* SIG_SETMASK */
    int (*create)(unsigned long*, const void*, void* (*)(void*), void*) =
        (int (*)(unsigned long*, const void*, void* (*)(void*), void*))rt_n_libc[3];
    int k = 0;
    for (; k < n; k++) {
        unsigned long t;
        if (create(&t, 0, rt_helper, 0) != 0) break;
#ifdef RT_CELLS
        c->helpers[k] = t;              /* joinable (the default attr): quiesce joins them */
#endif
    }
    SYS4(S_RT_SIGPROCMASK, 2, &old, 0, 8);
    if (k == 0) rt_trap(2, "out of memory (a helper thread)", "runtime");
    rt_npool = k;
}
static void rt_pool_drain(bool rd) {
    uint64_t v;
    if (rd) SYS(S_READ, rt_pool_efd, &v, 8);
    rt_pool_lock();
    rt_job* d = rt_jdone;
    __atomic_store_n(&rt_jdone, (rt_job*)0, __ATOMIC_RELAXED);
    rt_pool_unlock();
    rt_job* r = 0;
    while (d) { rt_job* nx = d->next; d->next = r; r = d; d = nx; }
    while (r) {
        rt_job* nx = r->next;
        r->done = true;
        rt_wake(r->t);
        r = nx;
    }
}
/* The event loop's look at the pool before epoll_wait for ms (rt_poll, while tasks are parked in
   blocking calls): when it would sleep, it spins for a while first; when it still would, it marks
   itself asleep, so that a helper finishing a job writes the eventfd (and only then: a store of
   the done list and a load of rt_pool_asleep on the helper, a store of rt_pool_asleep and a load
   of the done list here, each pair with a full fence between, so one side sees the other). Then
   wakes the tasks of the jobs done. The new ms: 0 when there were any. */
/* A helper's job has finished: the loop's polling before sleeping (rt_poll) stops for it, since
   rt_pool_check picks it up. Without this a task waiting on a blocking call (a step of SQLite)
   cost a whole window of polling each time, and the window, measured from that wait, never
   shrank: lxa spent four fifths of its time there. */
static bool rt_pool_done(void) { return __atomic_load_n(&rt_jdone, __ATOMIC_ACQUIRE) != 0; }
static int rt_pool_check(int ms) {
    if (ms != 0 && !rt_pool_spin()) {
        __atomic_store_n(&rt_pool_asleep, 1, __ATOMIC_SEQ_CST);
        if (!__atomic_load_n(&rt_jdone, __ATOMIC_SEQ_CST)) return ms;
        __atomic_store_n(&rt_pool_asleep, 0, __ATOMIC_RELAXED);
    }
    if (!__atomic_load_n(&rt_jdone, __ATOMIC_ACQUIRE)) return ms;
    rt_pool_drain(false);
    return 0;
}
typedef struct rt_cc rt_cc;
#ifndef RT_CELLS
static rt_cc* rt_ccs;                      /* task.onCancelCall's registrations (stage S1) */
#endif
static void rt_cc_wait(bool* done, const char* w);
static bool rt_cc_timed(void);
void rt_blocking(rt_dfn fn, void* a, const char* w) {
    rt_nopark(w);
    if (!rt_rq_head && !rt_nio && !rt_nheap && !rt_njobs && !rt_cc_timed()) { fn(a); return; }
    if (!rt_npool) rt_pool_start();
    if (rt_npool < 0) {
        if (rt_rq_head) {
            rt_enqueue(rt_cur);
            rt_switch(rt_dequeue());
        }
        fn(a);
        return;
    }
    rt_job j = {fn, a, rt_errno, false, rt_cur, 0};
    rt_pool_lock();
    if (rt_jq_tail) rt_jq_tail->next = &j; else __atomic_store_n(&rt_jq, &j, __ATOMIC_RELAXED);
    rt_jq_tail = &j;
    rt_jqn++;
    bool wake = rt_pool_idle > 0 && rt_jqn > __atomic_load_n(&rt_pool_spinning, __ATOMIC_RELAXED);
    __atomic_add_fetch(&rt_pool_seq, 1, __ATOMIC_RELEASE);
    rt_pool_unlock();
    if (wake) SYS4(S_FUTEX, &rt_pool_seq, K_FUTEX_WAKE_PRIVATE, 1, 0);
    rt_njobs++;
    if (rt_ccs) rt_cc_wait(&j.done, w);   /* task.onCancelCall (stage S1, at the end of this file) */
    while (!__atomic_load_n(&j.done, __ATOMIC_RELAXED)) rt_park(false, w);
    rt_njobs--;
    rt_errno = j.err;
}

#ifdef RT_CELLS
/* Stop a worker Cell's helper pool and close its reactor descriptors, on the Cell's OS stack
   after its root task returned or faulted and before reclamation (design/cells.md 11.3). No task
   or reactor runs any more, and this thread alone owns the pool. Helpers drain the jobs still
   queued (their buffers stay mapped until reclamation), then exit on helper_stop; pthread_join
   (rt_n_libc[7]) waits for every helper, and with it the job it was running, so no helper can
   touch the Cell's memory or eventfd afterwards. io_uring is not used by a worker Cell until its
   own quiescence exists (rt_uring_on), so closing the epoll set leaves nothing in flight. */
static void rt_cell_quiesce(void) {
    rt_cell* c = RTC()->self;
    __atomic_store_n(&rt_pool_asleep, 0, __ATOMIC_RELAXED);
    if (rt_npool > 0) {
        rt_pool_lock();
        c->helper_stop = 1;
        __atomic_add_fetch(&rt_pool_seq, 1, __ATOMIC_RELEASE);
        rt_pool_unlock();
        SYS4(S_FUTEX, &rt_pool_seq, K_FUTEX_WAKE_PRIVATE, 0x7fffffff, 0);
        int (*join)(unsigned long, void**) = (int (*)(unsigned long, void**))rt_n_libc[7];
        if (join) {
            for (int i = 0; i < rt_npool; i++) {
                if (c->helpers[i]) join(c->helpers[i], 0);
                c->helpers[i] = 0;
            }
        }
        rt_pool_lock();
        rt_jq = rt_jq_tail = 0;
        rt_jdone = 0;
        rt_jqn = 0;
        rt_pool_idle = 0;
        rt_pool_spinning = 0;
        rt_npool = 0;
        rt_pool_unlock();
    }
    /* The Cell's own reactor descriptors; no task or helper uses them now. If reclamation keeps
       an fdown bitmap, these two must not be closed a second time (a number may be reused). */
    if (rt_pool_efd >= 0) { SYS(S_CLOSE, rt_pool_efd, 0, 0); rt_pool_efd = -1; }
    if (rt_epfd >= 0) { SYS(S_CLOSE, rt_epfd, 0, 0); rt_epfd = -1; }
}
#endif

/* ------------------------------------------------------------ signals and workers (stage C2)
   rt.h's signal watch (a signalfd in the epoll set) and task.workers (fork, a supervisor that
   waits with rt_sigtimedwait), with raw system calls: the kernel's sigset is one 64-bit word,
   bit s-1 for signal s. In a dynamically linked program the fork is libc's (rt_n_libc[4]; see
   its comment) and C's stdio is flushed with libc's fflush (rt_n_libc[5]) first. */

enum { S_GETPPID = 110, S_PRCTL = 157, S_RT_SIGTIMEDWAIT = 128, S_SIGNALFD4 = 289, S_GETTID = 186 };
#define K_SIGINT 2
#define K_SIGTERM 15
#define K_SIGCHLD 17
#define K_SIG(s) ((uint64_t)1 << ((s) - 1))

static int rt_sigfd = -1;
static uint64_t rt_sig_watched;
static uint64_t rt_sig_pending;
typedef struct rt_sigw rt_sigw;
struct rt_sigw { rt_task* t; uint64_t mask; int got; rt_sigw* next; };
static rt_sigw* rt_sigws;
static void rt_fork_check(void);
int64_t lxllib_sig_watch(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_fork_check();
    uint64_t m = rt_sig_watched | (uint64_t)mask;
    if (m == rt_sig_watched) return 0;
    i64 e = rt_fd_room(0);
    if (e < 0) return e;
    uint64_t add = m & ~rt_sig_watched;
    SYS4(S_RT_SIGPROCMASK, 0, &add, 0, 8);                        /* SIG_BLOCK */
    i64 fd = SYS4(S_SIGNALFD4, rt_sigfd, &m, 8, K_O_NONBLOCK | K_O_CLOEXEC);
    if (fd >= 0 && rt_sigfd < 0) {
        fd = rt_fd_high(fd);
        struct k_epoll_event ev = {K_EPOLLIN, RT_SIG_TAG};
        i64 r = SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev);
        if (r < 0) { SYS(S_CLOSE, fd, 0, 0); fd = r; }
        else rt_sigfd = (int)fd;
    }
    if (fd < 0) {
        SYS4(S_RT_SIGPROCMASK, 1, &add, 0, 8);                    /* SIG_UNBLOCK */
        return fd;
    }
    rt_sig_watched = m;
    return 0;
}
static bool rt_sig_cancel(int s);
static void rt_sig_read(void) {
    uint32_t si[32];                                               /* struct signalfd_siginfo */
    while (SYS(S_READ, rt_sigfd, si, sizeof si) == (i64)sizeof si) {
        uint64_t b = K_SIG(si[0]);
        if (rt_sig_cancel((int)si[0])) continue;   /* cancellation (design/signals.md) */
        bool given = false;
        for (rt_sigw* x = rt_sigws; x; x = x->next)
            if ((x->mask & b) && !x->got) { x->got = (int)si[0]; rt_wake(x->t); given = true; }
        if (!given) rt_sig_pending |= b;
    }
}
int64_t lxllib_sig_wait(uint64_t mask, const char* w) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", w);
#endif
    rt_nopark(w);
    for (;;) {
        uint64_t hit = rt_sig_pending & (uint64_t)mask;
        if (hit) {
            int s = __builtin_ctzll(hit) + 1;
            rt_sig_pending &= ~K_SIG(s);
            return s;
        }
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        rt_sigw me = {rt_cur, (uint64_t)mask, 0, rt_sigws};
        rt_sigws = &me;
        rt_nio++;
        int r = rt_park_until(true, rt_cur->deadline, w);
        rt_nio--;
        for (rt_sigw** p = &rt_sigws; *p; p = &(*p)->next)
            if (*p == &me) { *p = me.next; break; }
        if (me.got) return me.got;
        if (r == RT_WCANCEL) return -1;
        if (r == RT_WTIMEOUT) return -3;
    }
}

/* ---- signals as cancellation, an inbox and dispositions (design/signals.md)
   A signal bound to cancellation never reaches the inbox: rt_sig_read gives it to the innermost
   region of task.cancellable whose mask has it, else to the root (task.cancelOn). A region
   cancels its task's parks and the tasks of the scopes opened since it began, and its end undoes
   the task's flag (rcancel) unless a real cancellation came meanwhile. The root's cancellation
   is ordinary: main unwinds, and rt_finish then re-raises the signal so the parent sees the
   process killed by it, as for a C program. No handler ever runs: everything is the signalfd. */
typedef struct rt_creg rt_creg;
struct rt_creg { rt_task* t; uint64_t mask; rt_scope* scopes; int sig; bool set; rt_creg* outer; };
static rt_creg* rt_cregs;                  /* active regions, the latest first */
static uint64_t rt_sig_root;               /* signals that cancel the root task */
static int64_t rt_sig_checked;             /* checkpoint: the last read of the signalfd (ns) */
static void rt_sig_raise(int s) {          /* default action now: the process dies (or stops) */
    struct k_sigaction sa = {0};
    uint64_t b = K_SIG(s);
    SYS4(S_RT_SIGACTION, s, &sa, 0, 8);                              /* SIG_DFL */
    SYS4(S_RT_SIGPROCMASK, 1, &b, 0, 8);                             /* SIG_UNBLOCK */
    SYS(S_KILL, SYS(S_GETPID, 0, 0, 0), s, 0);
}
static bool rt_sig_cancel(int s) {
    uint64_t b = K_SIG(s);
    for (rt_creg* r = rt_cregs; r; r = r->outer) {
        if (!(r->mask & b)) continue;
        if (r->sig) return true;                                     /* already unwinding */
        r->sig = s;
        rt_task* t = r->t;
        if (t->state == RT_DONE) return true;
        for (rt_scope* sc = t->scopes; sc && sc != r->scopes; sc = sc->outer)
            for (rt_task* u = sc->tasks; u; u = u->snext) rt_cancel(u);
        if (!t->cancelled) { t->cancelled = true; t->rcancel = true; r->set = true; }
        if (t->state == RT_PARKED && t->cancellable) rt_wake(t);
        return true;
    }
    if (!(rt_sig_root & b)) return false;
    if (rt_root_sig) {                                               /* a second one: no waiting */
        rt_flush();
        rt_sig_raise(s);
        rt_quit(128 + s);
    }
    rt_root_sig = s;
    rt_cancel(&rt_root);
    return true;
}
/* task.cancelOn: signals of mask cancel the root task. */
static uint64_t rt_sig_inbox;              /* signals owned by an inbox (task.signals) */
int64_t lxllib_sig_root(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    if (rt_sig_inbox & (uint64_t)mask) return -16;                   /* EBUSY: an inbox has it */
    int64_t e = lxllib_sig_watch(mask);
    if (e < 0) return e;
    if (!rt_sig_root) rt_nsig++;
    rt_sig_root |= (uint64_t)mask;
    return 0;
}
int64_t lxllib_sig_root_sig(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    return rt_root_sig;
}
/* task.signals: an inbox takes the signals of mask; -16 when one is owned already. */
int64_t lxllib_sig_own(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    if ((rt_sig_root | rt_sig_inbox) & (uint64_t)mask) return -16;
    int64_t e = lxllib_sig_watch(mask);
    if (e < 0) return e;
    rt_sig_inbox |= (uint64_t)mask;
    return 0;
}
/* task.trySignals: the lowest signal of mask that an owner has (cancelOn or an inbox), or 0.
   A read, so that the -16 of lxllib_sig_own can name the signal it refused. */
int64_t lxllib_sig_busy(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    uint64_t b = (rt_sig_root | rt_sig_inbox) & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
/* task.tryCancelOn: the lowest signal of mask that an inbox has, or 0. */
int64_t lxllib_sig_busy_cancel(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    uint64_t b = rt_sig_inbox & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
/* task.cancellable: a region of the running task, until lxllib_creg_leave. */
void* lxllib_creg_enter(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_creg* r = rt_alloc(sizeof *r);
    *r = (rt_creg){rt_cur, (uint64_t)mask, rt_cur->scopes, 0, false, rt_cregs};
    rt_cregs = r;
    rt_nsig++;
    return r;
}
/* Ends the region: the signal that cancelled it, or 0. */
int64_t lxllib_creg_leave(void* p) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_creg* r = p;
    for (rt_creg** q = &rt_cregs; *q; q = &(*q)->outer)
        if (*q == r) { *q = r->outer; rt_nsig--; break; }   /* not there after proc.afterFork */
    int s = r->sig;
    if (r->set && r->t->rcancel) { r->t->cancelled = false; r->t->rcancel = false; }
    rt_free(r);
    return s;
}
/* task.checkpoint: reads the signalfd without waiting, at most once a millisecond, so a loop
   that never parks still sees a signal; then 1 cancelled, 3 past the deadline, or 0. */
int64_t lxllib_checkpoint(void) {
#ifdef RT_CELLS
    if (RTC()->id != 0) return lxllib_task_check("task.checkpoint");
#endif
    if (rt_sigfd >= 0) {
        int64_t ns = rt_mono();
        if (ns - rt_sig_checked >= 1000000) { rt_sig_checked = ns; rt_sig_read(); }
    }
    if (rt_cur->cancelled) return 1;
    if (rt_expired()) return 3;
    return 0;
}
/* The inbox without waiting: a pending signal of mask (taken), or 0. */
int64_t lxllib_sig_try(uint64_t mask) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    if (rt_sigfd >= 0) rt_sig_read();
    uint64_t hit = rt_sig_pending & (uint64_t)mask;
    if (!hit) return 0;
    int s = __builtin_ctzll(hit) + 1;
    rt_sig_pending &= ~K_SIG(s);
    return s;
}
/* Stops watching signal s and gives it disposition h (0 SIG_DFL, 1 SIG_IGN). */
int64_t lxllib_sig_disp(int64_t s, int64_t h) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_fork_check();
    if (s < 1 || s > 64) return -22;
    uint64_t b = K_SIG(s);
    struct k_sigaction sa = {0};
    sa.handler = (void (*)(int, void*, void*))(intptr_t)h;
    i64 e = SYS4(S_RT_SIGACTION, s, &sa, 0, 8);
    if (e < 0) return e;
    if (rt_sig_watched & b) {
        rt_sig_watched &= ~b;
        if (rt_sigfd >= 0) SYS4(S_SIGNALFD4, rt_sigfd, &rt_sig_watched, 8, K_O_NONBLOCK | K_O_CLOEXEC);
        SYS4(S_RT_SIGPROCMASK, 1, &b, 0, 8);                         /* SIG_UNBLOCK */
    }
    rt_sig_pending &= ~b;
    rt_sig_inbox &= ~b;
    if (rt_sig_root & b) { rt_sig_root &= ~b; if (!rt_sig_root) rt_nsig--; }
    return 0;
}
/* task.disposition: what signal s does now, as sigaction reads it: 0 SIG_DFL, 1 SIG_IGN,
   2 a caught handler, or -errno. A watched signal is blocked and read from the signalfd, so
   its disposition is unchanged (SIG_DFL unless the program inherited SIG_IGN). */
int64_t lxllib_sig_query(int64_t s) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    if (s < 1 || s > 64) return -22;                                 /* EINVAL */
    struct k_sigaction old = {0};
    i64 e = SYS4(S_RT_SIGACTION, s, 0, &old, 8);
    if (e < 0) return e;
    uintptr_t h = (uintptr_t)old.handler;
    return h == 0 ? 0 : h == 1 ? 1 : 2;                              /* SIG_DFL, SIG_IGN, a handler */
}
/* task.stopSelf: SIGTSTP's default action now (the process stops); returns after SIGCONT, with
   SIGTSTP watched again if it was. */
void lxllib_sig_stop_self(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_flush();
    uint64_t b = K_SIG(20);
    bool w = rt_sig_watched & b;
    rt_sig_raise(20);
    if (w) SYS4(S_RT_SIGPROCMASK, 0, &b, 0, 8);                       /* SIG_BLOCK again */
}
/* task.dieBySignal: flushes, then dies of signal s (its default action); 128+s if it survives. */
__attribute__((noreturn)) void lxllib_sig_die(int64_t s) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_flush();
    rt_sig_raise((int)s);
    rt_quit(128 + (int)s);
}
/* proc.afterFork: in a child the program forked itself (fork() from C), the event loop's kernel
   objects (the epoll set, the signalfd, the ring, the pool's eventfd) are still the parent's:
   changing them would change the parent's. The child closes its copies and starts afresh, without
   touching anything shared: no descriptor is registered any more (a socket is put in the new set
   at its next wait), the helper threads do not exist in the child, and no signal is bound or
   watched (the watched ones get their default action and are unblocked, as exec would do to C's
   handled signals). The signal calls and io.poll do it themselves when they find a new pid. */
void lxllib_after_fork(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    rt_loop_pid = SYS(S_GETPID, 0, 0, 0);
    rt_main_tid = SYS(S_GETTID, 0, 0, 0);
    if (rt_epfd >= 0) { SYS(S_CLOSE, rt_epfd, 0, 0); rt_epfd = -1; }
#ifdef RT_CELLS
    rt_wake_after_fork_reset();
#endif
    if (rt_ring >= 0) { SYS(S_CLOSE, rt_ring, 0, 0); rt_ring = -1; }
    rt_uring = -1;
    if (rt_sigfd >= 0) { SYS(S_CLOSE, rt_sigfd, 0, 0); rt_sigfd = -1; }
    if (rt_pool_efd >= 0) { SYS(S_CLOSE, rt_pool_efd, 0, 0); rt_pool_efd = -1; }
    for (int64_t fd = 0; fd < rt_nfds; fd++) {
        rt_fdw* f = &rt_fds[fd];
        if (f->reg == 1) f->lazy = 1;
        f->reg = 0; f->ur = 0;
        f->rd = f->wr = f->hup = 0;
    }
    rt_nreg = 0;
    rt_npool = 0; rt_njobs = 0; rt_pool_lk = 0; rt_pool_idle = 0;
    rt_jq = rt_jq_tail = rt_jdone = 0;
    uint64_t w = rt_sig_watched;
    for (int s = 1; s <= 64; s++)
        if (w & K_SIG(s)) {
            struct k_sigaction sa = {0};
            SYS4(S_RT_SIGACTION, s, &sa, 0, 8);                      /* SIG_DFL */
        }
    SYS4(S_RT_SIGPROCMASK, 1, &w, 0, 8);                             /* SIG_UNBLOCK */
    rt_sig_watched = rt_sig_pending = rt_sig_root = rt_sig_inbox = 0;
    rt_sigws = 0;
    rt_cregs = 0;
    rt_nsig = 0;
}
static void rt_fork_check(void) {
    if (SYS(S_GETPID, 0, 0, 0) != rt_loop_pid) lxllib_after_fork();
}
/* proc.adopt: a pidfd for a child this program forked itself (close-on-exec), or -errno. */
int64_t lxllib_pidfd_open(int64_t pid) {
#ifdef RT_CELLS
    i64 fd = SYS(434, pid, 0, 0);
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return SYS(434, pid, 0, 0);
#endif
}
/* proc.prepareExec: in a forked child before exec, no signal blocked (exec keeps the mask). */
void lxllib_sig_prepare_exec(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("signals in a worker Cell (signals belong to Cell 0)", "runtime");
#endif
    for (int s = 1; s <= 64; s++)                                    /* watched = handled: SIG_DFL at exec */
        if (rt_sig_watched & K_SIG(s)) {
            struct k_sigaction sa = {0};
            SYS4(S_RT_SIGACTION, s, &sa, 0, 8);
        }
    uint64_t none = 0;
    SYS4(S_RT_SIGPROCMASK, 2, &none, 0, 8);                          /* SIG_SETMASK */
}
/* io.poll: parks until one of the n descriptors is ready (fds[2i] the fd, fds[2i+1] the events,
   replaced by its revents), a signal of sigmask arrives (*sig), or ms passes (ms < 0: no limit).
   The count of ready descriptors, 0 on timeout or a signal, -1 cancelled, -3 past the deadline,
   or -errno. A descriptor may have one waiting task at a time. */
int64_t lxllib_poll(int64_t* fds, int64_t n, int64_t ms, uint64_t sigmask, int64_t* sig, const char* w) {
#ifdef RT_CELLS
    if (sigmask) rt_cell_refuse_worker("io.poll with a signal mask in a worker Cell (signals belong to Cell 0)", w);
#endif
    rt_nopark(w);
    rt_fork_check();
    *sig = 0;
    struct { int fd; short ev, rev; } pf[64];
    if (n > 64) return -22;
    for (int64_t i = 0; i < n; i++) pf[i] = (typeof(pf[0])){(int)fds[2 * i], (short)fds[2 * i + 1], 0};
    for (;;) {
        if (rt_sigfd >= 0 && sigmask) rt_sig_read();
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        uint64_t hit = rt_sig_pending & (uint64_t)sigmask;
        if (hit) {
            int s = __builtin_ctzll(hit) + 1;
            rt_sig_pending &= ~K_SIG(s);
            *sig = s;
            return 0;
        }
        i64 k = SYS(7, pf, n, 0);                                    /* poll, no wait */
        if (k < 0 && k != -4) return k;
        if (k > 0) {
            for (int64_t i = 0; i < n; i++) fds[2 * i + 1] = pf[i].rev;
            return k;
        }
        if (ms == 0) return 0;
        int64_t at = rt_fd_until(ms, true);
        for (int64_t i = 0; i < n; i++) {
            int fd = pf[i].fd;
            i64 e = rt_fd_room(fd);
            if (e < 0) return e;
            struct k_epoll_event ev = {((pf[i].ev & 1) ? K_EPOLLIN | K_EPOLLRDHUP : 0) | ((pf[i].ev & 4) ? K_EPOLLOUT : 0)
                                       | K_EPOLLONESHOT, (uint64_t)fd};
            e = SYS4(S_EPOLL_CTL, rt_epfd, 3, fd, &ev);
            if (e == -K_ENOENT) e = SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev);
            if (e < 0) return e;
            if (rt_fds[fd].reg != 1) rt_fds[fd].reg = 2;
            if (pf[i].ev & 1) rt_fds[fd].rd = rt_cur;
            if (pf[i].ev & 4) rt_fds[fd].wr = rt_cur;
        }
        rt_sigw me = {rt_cur, (uint64_t)sigmask, 0, rt_sigws};
        if (sigmask) rt_sigws = &me;
        rt_nio++;
        int r = rt_park_until(true, at, w);
        rt_nio--;
        if (sigmask)
            for (rt_sigw** p = &rt_sigws; *p; p = &(*p)->next)
                if (*p == &me) { *p = me.next; break; }
        for (int64_t i = 0; i < n; i++) {
            int fd = pf[i].fd;
            if (rt_fds[fd].rd == rt_cur) rt_fds[fd].rd = 0;
            if (rt_fds[fd].wr == rt_cur) rt_fds[fd].wr = 0;
        }
        if (me.got) { *sig = me.got; return 0; }
        if (r == RT_WCANCEL) return -1;
        if (r == RT_WTIMEOUT) {
            if (ms > 0 && !rt_expired()) {                           /* our own limit, not the deadline */
                k = SYS(7, pf, n, 0);
                if (k > 0) { for (int64_t i = 0; i < n; i++) fds[2 * i + 1] = pf[i].rev; return k; }
                return 0;
            }
            return -3;
        }
        ms = ms > 0 ? (at - rt_after(0)) / 1000000 : ms;               /* a spurious wake: what is left */
        if (ms == 0) ms = 1;
    }
}

#define K_SUP_SET (K_SIG(K_SIGTERM) | K_SIG(K_SIGINT) | K_SIG(K_SIGCHLD))
static uint64_t rt_sup_old;
static int64_t rt_worker_base;
static i64 rt_worker_parent;
static int64_t rt_regs(void) {
    int64_t n = rt_nreg + (rt_sigfd >= 0);
    for (int64_t fd = 0; fd < rt_nfds; fd++) {
        if (rt_fds[fd].reg != 2) continue;
        struct k_epoll_event ev = {0, (uint64_t)fd};
        if (rt_epfd >= 0 && SYS4(S_EPOLL_CTL, rt_epfd, 3, fd, &ev) == 0) n++;
        else rt_fds[fd].reg = 0;
    }
    return n;
}
void lxllib_workers_begin(const char* w) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("task.workers after the first Cell spawn (fork is unsafe once Cells exist)", w);
#endif
    rt_nopark(w);
    if (rt_npool > 0) rt_trap(15, "task.workers after the helper pool has started (fork is unsafe once threads exist)", w);
    if (rt_npar > 0) rt_trap(15, "task.workers after the par pool has started (fork is unsafe once threads exist)", w);
    if (rt_ntasks) rt_trap(15, "task.workers while other tasks exist", w);
    if (rt_regs()) rt_trap(15, "task.workers while the event loop holds registrations (a socket in use, or a signal watch)", w);
    uint64_t s = K_SUP_SET;
    SYS4(S_RT_SIGPROCMASK, 0, &s, &rt_sup_old, 8);
}
void lxllib_workers_end(void) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("task.workers after the first Cell spawn (fork is unsafe once Cells exist)", "runtime");
#endif
    uint64_t s = K_SUP_SET;
    struct { i64 s, ns; } z = {0, 0};
    uint32_t si[32];
    while (SYS4(S_RT_SIGTIMEDWAIT, &s, si, &z, 8) > 0) {}
    SYS4(S_RT_SIGPROCMASK, 2, &rt_sup_old, 0, 8);
}
int64_t lxllib_proc_fork(void) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("proc.fork after the first Cell spawn (fork is unsafe once Cells exist)", "runtime");
#endif
    rt_flush();
    if (rt_n_libc[5]) ((int (*)(void*))rt_n_libc[5])(0);
    i64 parent = SYS(S_GETPID, 0, 0, 0);
    i64 p;
    if (rt_n_libc[4]) {
        p = ((int (*)(void))rt_n_libc[4])();
        if (p < 0) p = -rt_errno;
    } else {
        p = SYS(S_FORK, 0, 0, 0);
    }
    if (p == 0) {
        rt_main_tid = SYS(S_GETTID, 0, 0, 0);
        rt_loop_pid = SYS(S_GETPID, 0, 0, 0);
        rt_worker_parent = parent;
        rt_worker_base = rt_live;
        if (rt_epfd >= 0) { SYS(S_CLOSE, rt_epfd, 0, 0); rt_epfd = -1; }
#ifdef RT_CELLS
        rt_wake_after_fork_reset();
#endif
        if (rt_ring >= 0) { SYS(S_CLOSE, rt_ring, 0, 0); rt_ring = -1; rt_uring = -1; }
        SYS4(S_RT_SIGPROCMASK, 2, &rt_sup_old, 0, 8);
        SYS(S_PRCTL, 1, K_SIGTERM, 0);                             /* PR_SET_PDEATHSIG */
        if (SYS(S_GETPPID, 0, 0, 0) != parent) SYS(S_KILL, SYS(S_GETPID, 0, 0, 0), K_SIGTERM, 0);
    }
    return p;
}
int64_t lxllib_proc_wait(int64_t ms, int64_t* status) {
#ifdef RT_CELLS
    rt_cell_refuse_after_spawn("task.workers after the first Cell spawn (fork is unsafe once Cells exist)", "runtime");
#endif
    int64_t end = ms < 0 ? RT_NEVER : rt_after(ms);
    uint64_t s = K_SUP_SET;
    for (;;) {
        int st = 0;
        i64 p = SYS4(S_WAIT4, -1, &st, 1, 0);                      /* WNOHANG */
        if (p > 0) { *status = st; return p; }
        uint32_t si[32];
        i64 r;
        if (end == RT_NEVER) {
            r = SYS4(S_RT_SIGTIMEDWAIT, &s, si, 0, 8);
        } else {
            int64_t left = end - rt_mono();
            if (left <= 0) return 0;
            struct { i64 s, ns; } ts = {left / 1000000000, left % 1000000000};
            r = SYS4(S_RT_SIGTIMEDWAIT, &s, si, &ts, 8);
        }
        if (r == K_SIGTERM || r == K_SIGINT) { *status = si[4]; return -r; }    /* si_pid: offset 16 */
        if (r == -K_EAGAIN) return 0;
    }
}
int64_t lxllib_proc_kill(int64_t pid, int64_t sig) {
    i64 r = SYS(S_KILL, pid, sig, 0);
    return r < 0 ? r : 0;
}
int64_t lxllib_proc_start_time(int64_t pid) { (void)pid; return 0; }
void lxllib_worker_exit(int64_t code) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (rt_end_fn) rt_end_fn(0);
    rt_flush();
    rt_ended = 1;
    if (rt_check && rt_live > rt_worker_base) {
        eputs("Lexell: leak: "); eputd(rt_live - rt_worker_base); eputs(" live objects at exit at runtime\n");
        eflush();
        rt_quit(5);
    }
    rt_quit((int)code);
}
int64_t lxllib_worker_stop(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (!rt_worker_parent || SYS(S_GETPPID, 0, 0, 0) != rt_worker_parent) return -1;
    return SYS(S_KILL, rt_worker_parent, K_SIGTERM, 0) == 0 ? 0 : -1;
}

/* ---- other programs (lib/proc.lxl; rt.h has the same functions, with libc)
   lxllib_proc_spawn starts a program in the parent's name: the program is found in PATH, the
   files and pipes are opened, and the argument and environment vectors are built before the
   fork, so that nothing can fail in the child but the system calls it makes. The child (raw
   system calls only) restores the default signal mask and dispositions, makes descriptors 0 to 2
   what was asked, changes directory and executes; when that fails it writes the errno to a
   close-on-exec pipe, which the parent reads (it reads end of file when the exec worked). All
   descriptors are close-on-exec, so the program has only 0, 1 and 2. The blob is NUL-terminated
   strings: the program, the directory ("": none), the paths for stdin, stdout and stderr (""
   unless the mode is a file), argc arguments, envc "NAME=value" strings (they replace the parent's
   variables of the same names, or are all there is when bit 12 of modes is set; bit 13 puts the child
   in a process group of its own). A PATH among them is the one the program is looked up in. A mode (4 bits for each of stdin, stdout, stderr) is 0 inherit, 1 pipe, 2
   /dev/null, 3 file (stdin read; the others created and emptied), 4 file appended to, 5 (stderr
   only) the same as stdout. out[0] is the pidfd (-1: none; LXL_NO_PIDFD=1 or an old kernel),
   out[1..3] the parent's ends of the pipes, non-blocking and in the epoll set (-1: none).
   Result: the pid, or -errno. */
enum { S_SETPGID = 109, S_DUP2 = 33, S_ACCESS = 21, S_PIPE2 = 293, S_PIDFD_OPEN = 434 };
static i64 rt_proc_hi(i64 fd) {                       /* a descriptor above 2 (the child dup2s onto 0 to 2) */
    if (fd < 0 || fd > 2) return fd;
    i64 n = SYS(S_FCNTL, fd, 1030, 3);               /* F_DUPFD_CLOEXEC */
    SYS(S_CLOSE, fd, 0, 0);
    return n;
}
static void rt_proc_closeall(i64* fds, int n) {
    for (int i = 0; i < n; i++) if (fds[i] >= 0) { SYS(S_CLOSE, fds[i], 0, 0); fds[i] = -1; }
}
/* PATH lookup for a name without "/": 0 and the path in *out, or -errno. The PATH searched is the
   one the child gets: a PATH= entry among the envc given ones (env, NUL-separated), else the default
   when the environment is clean, else the parent's. */
static i64 rt_proc_find(const char* prog, char** out, const char* env, int64_t envc, int clean) {
    size_t pl = strlen(prog);
    if (pl == 0) return -2;
    for (size_t i = 0; i < pl; i++) if (prog[i] == '/') {
        char* o = malloc(pl + 1);
        memcpy(o, prog, pl + 1);
        *out = o;
        return 0;
    }
    const char* path = 0;
    for (int64_t i = 0; i < envc; i++) {
        size_t el = strlen(env);
        if (!path && strncmp(env, "PATH=", 5) == 0) path = env + 5;
        env += el + 1;
    }
    if (!path && !clean) path = getenv("PATH");
    if (!path) path = "/usr/local/bin:/usr/bin:/bin";
    size_t cap = strlen(path) + pl + 3;
    char* o = malloc(cap);
    i64 err = -2;
    for (const char* d = path;;) {
        const char* e = d;
        while (*e && *e != ':') e++;
        size_t dl = (size_t)(e - d), k = 0;
        if (dl == 0) { o[k++] = '.'; } else { memcpy(o, d, dl); k = dl; }
        o[k++] = '/';
        memcpy(o + k, prog, pl + 1);
        i64 r = SYS(S_ACCESS, o, 1, 0);              /* X_OK */
        if (r == 0) { *out = o; return 0; }
        if (r == -13) err = -13;
        if (!*e) break;
        d = e + 1;
    }
    free(o);
    return err;
}
int64_t lxllib_proc_spawn(const uint8_t* blob, int64_t argc, int64_t envc, int64_t modes, int64_t* out) {
    const char* p = (const char*)blob;
    const char* prog = p; p += strlen(p) + 1;
    const char* cwd = p; p += strlen(p) + 1;
    const char* fpath[3];
    for (int i = 0; i < 3; i++) { fpath[i] = p; p += strlen(p) + 1; }
    char* path = 0;
    char** argv = malloc((size_t)(argc + 2) * sizeof *argv);
    argv[0] = (char*)prog;
    for (int64_t i = 0; i < argc; i++) { argv[i + 1] = (char*)p; p += strlen(p) + 1; }
    argv[argc + 1] = 0;
    i64 r = rt_proc_find(prog, &path, p, envc, (int)((modes >> 12) & 1));
    if (r < 0) { free(argv); return r; }
    char** envp;
    char** envbuf;
    {
        const char** over = malloc((size_t)(envc + 1) * sizeof *over);   /* the given entries */
        for (int64_t i = 0; i < envc; i++) { over[i] = p; p += strlen(p) + 1; }
        int clean = (int)((modes >> 12) & 1);
        size_t ne = 0;
        char** inh = clean ? 0 : rt_env_now();
        for (char** e = inh; e && *e; e++) ne++;
        envbuf = malloc((ne + (size_t)envc + 1) * sizeof *envbuf);
        size_t k = 0;
        for (char** e = inh; e && *e; e++) {
            size_t nl = 0;
            while ((*e)[nl] && (*e)[nl] != '=') nl++;
            int hidden = 0;
            for (int64_t i = 0; i < envc && !hidden; i++) hidden = strncmp(over[i], *e, nl) == 0 && over[i][nl] == '=';
            if (!hidden) envbuf[k++] = *e;
        }
        for (int64_t i = 0; i < envc; i++) envbuf[k++] = (char*)over[i];
        envbuf[k] = 0;
        free(over);
        envp = envbuf;
    }
    i64 cfd[3] = {-1, -1, -1}, pfd[3] = {-1, -1, -1}, ep[2] = {-1, -1};
    for (int i = 0; i < 3 && r >= 0; i++) {
        int m = (int)((modes >> (4 * i)) & 15);
        if (m == 1) {
            int pp[2];
            r = SYS(S_PIPE2, pp, K_O_CLOEXEC, 0);
            if (r < 0) break;
            cfd[i] = rt_proc_hi(pp[i == 0 ? 0 : 1]);
            pfd[i] = rt_proc_hi(pp[i == 0 ? 1 : 0]);
            if (cfd[i] < 0 || pfd[i] < 0) { r = -24; break; }
            r = SYS(S_FCNTL, pfd[i], 4, K_O_NONBLOCK);   /* F_SETFL */
        } else if (m == 2 || m == 3 || m == 4) {
            const char* f = m == 2 ? "/dev/null" : fpath[i];
            int fl = i == 0 ? 0 : (m == 2 ? 1 : m == 3 ? (1 | 0x40 | 0x200) : (1 | 0x40 | 0x400));
            r = SYS(S_OPEN, f, fl | K_O_CLOEXEC, 0666);
            if (r >= 0) { cfd[i] = rt_proc_hi(r); r = cfd[i] < 0 ? cfd[i] : 0; }
        }
    }
    if (r >= 0) {
        int pp[2];
        r = SYS(S_PIPE2, pp, K_O_CLOEXEC, 0);
        if (r >= 0) { ep[0] = rt_proc_hi(pp[0]); ep[1] = rt_proc_hi(pp[1]); if (ep[0] < 0 || ep[1] < 0) r = -24; }
    }
    int dup_err = (int)((modes >> 8) & 15) == 5;
    i64 pid = r;
    if (r >= 0) {
        rt_flush();
        if (rt_n_libc[5]) ((int (*)(void*))rt_n_libc[5])(0);
        pid = SYS(S_FORK, 0, 0, 0);
        if (pid > 0 && ((modes >> 13) & 1)) SYS(S_SETPGID, pid, pid, 0);   /* also in the parent: no race */
        if (pid == 0) {
            uint64_t none = 0;
            SYS4(S_RT_SIGPROCMASK, 2, &none, 0, 8);
            struct k_sigaction sa = {0};
            /* the watched signals (C's handled ones) to their default; ignored ones stay ignored */
            for (int s = 1; s <= 64; s++) if (rt_sig_watched & K_SIG(s)) SYS4(S_RT_SIGACTION, s, &sa, 0, 8);
            i64 e = 0;
            if ((modes >> 13) & 1) e = SYS(S_SETPGID, 0, 0, 0);
            for (int i = 0; i < 3 && e >= 0; i++) if (cfd[i] >= 0) e = SYS(S_DUP2, cfd[i], i, 0);
            if (e >= 0 && dup_err) e = SYS(S_DUP2, 1, 2, 0);
            if (e >= 0 && cwd[0]) e = SYS(S_CHDIR, cwd, 0, 0);
            if (e >= 0) e = SYS(S_EXECVE, path, argv, envp);
            int32_t code = (int32_t)-e;
            SYS(S_WRITE, ep[1], &code, 4);
            SYS(S_EXIT_GROUP, 127, 0, 0);
        }
    }
    free(path);
    free(argv);
    free(envbuf);
    if (pid < 0) {
        rt_proc_closeall(cfd, 3);
        rt_proc_closeall(pfd, 3);
        rt_proc_closeall(ep, 2);
        return pid;
    }
    rt_proc_closeall(cfd, 3);
    SYS(S_CLOSE, ep[1], 0, 0);
    int32_t code = 0;
    i64 got;
    do got = SYS(S_READ, ep[0], &code, 4); while (got == -4);
    SYS(S_CLOSE, ep[0], 0, 0);
    if (got == 4) {                                        /* the exec (or a step before it) failed */
        int st = 0;
        while (SYS4(S_WAIT4, pid, &st, 0, 0) == -4) {}
        rt_proc_closeall(pfd, 3);
        return -(i64)code;
    }
    out[0] = -1;
    const char* np = getenv("LXL_NO_PIDFD");
    if (!(np && np[0] == '1')) {
        i64 fd = SYS(S_PIDFD_OPEN, pid, 0, 0);
        if (fd >= 0) out[0] = fd;
    }
    for (int i = 0; i < 3; i++) {
        out[i + 1] = pfd[i];
        if (pfd[i] >= 0) {
            i64 e = rt_net_new(pfd[i]);                    /* closes the descriptor when it fails */
            if (e < 0) {
                pfd[i] = -1;
                SYS(S_KILL, pid, 9, 0);
                int st = 0;
                while (SYS4(S_WAIT4, pid, &st, 0, 0) == -4) {}
                for (int j = 0; j < 3; j++) if (pfd[j] >= 0) lxllib_net_close(pfd[j]);
                if (out[0] >= 0) SYS(S_CLOSE, out[0], 0, 0);
                return e;
            }
        }
    }
#ifdef RT_CELLS
    if (out[0] >= 0) rt_cell_fd_mark(out[0]);
#endif
    return pid;
}
/* A write to a pipe: the same as a socket's, except that a closed reader raises SIGPIPE, which
   is blocked around the call and taken back, so it is EPIPE and nothing else. */
int64_t lxllib_proc_write(int64_t fd, const void* b, int64_t n) {
    uint64_t sp = K_SIG(13), old = 0;
    SYS4(S_RT_SIGPROCMASK, 0, &sp, &old, 8);
    i64 r = SYS(S_WRITE, fd, b, n);
    if (r == -32) {
        uint32_t si[32];
        struct { i64 s, ns; } z = {0, 0};
        SYS4(S_RT_SIGTIMEDWAIT, &sp, si, &z, 8);
    }
    if (!(old & sp)) SYS4(S_RT_SIGPROCMASK, 1, &sp, 0, 8);
    return r;
}
/* wait4 for the child: its pid, 0 (block = 0) when it still runs, or -errno; *status */
int64_t lxllib_proc_reap(int64_t pid, int64_t block, int64_t* status) {
    for (;;) {
        int st = 0;
        i64 r = SYS4(S_WAIT4, pid, &st, block ? 0 : 1, 0);
        if (r == -4) continue;
        if (r > 0) *status = st;
        return r;
    }
}
/* Sleeps ms milliseconds on the thread (a kernel without pidfd, after a cancellation). */
void lxllib_proc_nap(int64_t ms) {
    struct { i64 s, ns; } t = {ms / 1000, (ms % 1000) * 1000000};
    SYS(S_NANOSLEEP, &t, 0, 0);
}

/* ------------------------------------------------------------ the HTTP server's pieces (stage S1)
   rt.h's hangup detection, split sockets, TCP_DEFER_ACCEPT, the spare descriptor, random bytes,
   the descriptor limit, task.onCancelCall and task.workerReady's shared marks, with raw system
   calls. See rt.h for what each does. */
enum { S_SETRLIMIT = 160 };
static void rt_hup_seen(int64_t fd, uint32_t e) {
    uint8_t g = (uint8_t)(((e & K_EPOLLRDHUP) ? 1 : 0) | ((e & (K_EPOLLHUP | K_EPOLLERR)) ? 2 : 0));
    rt_fds[fd].gone |= g;
    rt_task* t = rt_fds[fd].hup;
    if (t && (g & rt_fds[fd].hupmode)) { rt_fds[fd].hup = 0; rt_cancel(t); }
}
/* poll(2) on one descriptor, without waiting. */
static int rt_poll1(void* p) { return (int)SYS(7, p, 1, 0); }
static void rt_hup_flush(rt_task* t) {
    int64_t fd = t->hup_chk_fd - 1;
    t->hup_chk_fd = 0;
    if (fd < 0 || fd >= rt_nfds || rt_fds[fd].hup != t || !(rt_fds[fd].hupmode & 1)) return;
    struct { int fd; short events, revents; } p = { (int)fd, 0x2000 /* POLLRDHUP */, 0 };
    if (rt_poll1(&p) == 1 && (p.revents & 0x2000)) {
        rt_fds[fd].gone |= 1;
        rt_fds[fd].hupmode &= ~(uint8_t)1;
        if (rt_fds[fd].hupmode == 0) rt_fds[fd].hup = 0;
    }
}
int64_t lxllib_net_hangup(int64_t fd, int64_t mode) {
    if (fd < 0 || fd >= rt_nfds) return 0;
    if (mode & 4) return rt_fds[fd].gone;
    if (mode == 0) { rt_fds[fd].hup = 0; rt_fds[fd].hupmode = 0; rt_cur->hup_chk_fd = 0; return 0; }
    if (rt_fds[fd].gone & 1) {
        mode &= ~(int64_t)1;
        if (mode == 0) return 0;
    }
    if (rt_fds[fd].gone & (uint8_t)(mode & 2)) { rt_cancel(rt_cur); return 1; }
    rt_fds[fd].hup = rt_cur;
    rt_fds[fd].hupmode = (uint8_t)mode;
    if (mode & 1) rt_cur->hup_chk_fd = fd + 1;
    return 0;
}
void lxllib_net_split(int64_t fd) {
    rt_fd_table(fd);
    rt_fds[fd].halves = 2;
}
void lxllib_net_release(int64_t fd) {
    if (fd < rt_nfds && rt_fds[fd].halves > 1) { rt_fds[fd].halves--; return; }
    lxllib_net_close(fd);
}
int64_t lxllib_net_defer(int64_t fd, int64_t secs) {
    int v = (int)secs;
    i64 r = sys6(S_SETSOCKOPT, fd, 6, 9, (i64)&v, sizeof v, 0);   /* IPPROTO_TCP, TCP_DEFER_ACCEPT */
    return r < 0 ? r : 0;
}
int64_t lxllib_net_spare(void) {
#ifdef RT_CELLS
    i64 fd = SYS(S_OPEN, "/dev/null", K_O_CLOEXEC, 0);            /* O_RDONLY */
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return SYS(S_OPEN, "/dev/null", K_O_CLOEXEC, 0);              /* O_RDONLY */
#endif
}
int64_t lxllib_random(uint8_t* b, int64_t n) {
    if (n < 0) return -22;
    int64_t k = 0;
    while (k < n) {
        i64 r = SYS(S_GETRANDOM, b + k, n - k, 0);
        if (r == -4) continue;                                      /* EINTR */
        if (r < 0) return r;
        k += r;
    }
    return 0;
}
int64_t lxllib_win_root_certs(uint8_t* dst, int64_t cap) {
    (void)dst; (void)cap;
    return 0;
}
int64_t lxllib_nofile(int64_t want) {
    struct { uint64_t cur, max; } rl;
    i64 r = SYS(S_GETRLIMIT, 7, &rl, 0);                            /* RLIMIT_NOFILE */
    if (r < 0) return r;
    if (rl.cur != ~0UL && (int64_t)rl.cur < want) {
        uint64_t old = rl.cur;
        rl.cur = rl.max == ~0UL || (int64_t)rl.max >= want ? (uint64_t)want : rl.max;
        if (SYS(S_SETRLIMIT, 7, &rl, 0) < 0) rl.cur = old;
    }
    return rl.cur == ~0UL ? INT64_MAX : (int64_t)rl.cur;
}

struct k_iovec { void* iov_base; size_t iov_len; };
struct k_msghdr {
    void* msg_name;
    int msg_namelen;
    int _pad0;
    struct k_iovec* msg_iov;
    size_t msg_iovlen;
    void* msg_control;
    size_t msg_controllen;
    unsigned int msg_flags;
    int _pad1;
};
struct k_mmsghdr {
    struct k_msghdr msg_hdr;
    unsigned int msg_len;
    unsigned int _pad;
};
static void rt_udp_unpack_sa(const uint8_t* sa, int32_t* out) {
    uint16_t fam = *(const uint16_t*)sa;
    const int32_t* w = (const int32_t*)sa;
    if (fam == 2) {
        out[0] = w[0]; out[1] = w[1];
        out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
    } else if (fam == 10) {
        if (w[2] == 0 && w[3] == 0 && w[4] == -65536) {
            out[0] = (w[0] & -65536) | 2;
            out[1] = w[5];
            out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
        } else {
            out[0] = w[0]; out[1] = 0;
            out[2] = w[2]; out[3] = w[3]; out[4] = w[4]; out[5] = w[5]; out[6] = w[6];
        }
    } else {
        out[0] = 0; out[1] = 0; out[2] = 0; out[3] = 0; out[4] = 0; out[5] = 0; out[6] = 0;
    }
}
static int rt_udp_pack_sa(const int32_t* a, int64_t fam, int32_t* sa) {
    int af = a[0] & 0xffff;
    if (af == 2) {
        if (fam == 6) {
            sa[0] = (a[0] & -65536) | 10;
            sa[1] = 0; sa[2] = 0; sa[3] = 0;
            sa[4] = -65536; sa[5] = a[1]; sa[6] = 0;
            return 28;
        }
        sa[0] = a[0]; sa[1] = a[1]; sa[2] = 0; sa[3] = 0;
        return 16;
    }
    sa[0] = a[0]; sa[1] = a[1]; sa[2] = a[2]; sa[3] = a[3];
    sa[4] = a[4]; sa[5] = a[5]; sa[6] = a[6];
    return 28;
}
int64_t lxllib_udp_recvmmsg(int64_t fd, uint8_t* bufs, int64_t stride, int64_t count, int64_t* sizes, int32_t* addrs) {
    if (count <= 0) return 0;
    if (count > 64) count = 64;
    uint8_t sas[64][32];
    struct k_iovec iovs[64];
    struct k_mmsghdr msgs[64];
    for (int64_t i = 0; i < count; i++) {
        iovs[i].iov_base = bufs + i * stride;
        iovs[i].iov_len = (size_t)stride;
        msgs[i].msg_hdr.msg_name = sas[i];
        msgs[i].msg_hdr.msg_namelen = 28;
        msgs[i].msg_hdr._pad0 = 0;
        msgs[i].msg_hdr.msg_iov = &iovs[i];
        msgs[i].msg_hdr.msg_iovlen = 1;
        msgs[i].msg_hdr.msg_control = 0;
        msgs[i].msg_hdr.msg_controllen = 0;
        msgs[i].msg_hdr.msg_flags = 0;
        msgs[i].msg_hdr._pad1 = 0;
        msgs[i].msg_len = 0;
        msgs[i]._pad = 0;
    }
    i64 r;
    for (;;) {
        r = sys6(S_RECVMMSG, fd, (i64)msgs, count, 0x20 | 0x40, 0, 0); /* MSG_TRUNC | MSG_DONTWAIT */
        if (r != -4) break;                                         /* EINTR */
    }
    if (r == -K_EAGAIN) return 0;
    if (r < 0) return r;
    for (int64_t i = 0; i < r; i++) {
        sizes[i] = (int64_t)msgs[i].msg_len;
        rt_udp_unpack_sa(sas[i], addrs + i * 7);
    }
    return r;
}
int64_t lxllib_udp_sendmmsg(int64_t fd, const uint8_t* buf, const int64_t* offs, const int64_t* lens, const int32_t* addrs, int64_t fam, int64_t count) {
    if (count <= 0) return 0;
    if (count == 1) {
        int32_t sa[8];
        int salen = rt_udp_pack_sa(addrs, fam, sa);
        for (;;) {
            i64 r = sys6(S_SENDTO, fd, (i64)(buf + offs[0]), lens[0], 0x4000, (i64)sa, salen);
            if (r >= 0) return 1;
            if (r == -K_EAGAIN || r == -105) return 0;              /* EAGAIN / ENOBUFS */
            if (r != -4) return r;
        }
    }
    int64_t done = 0;
    while (done < count) {
        int64_t n = count - done;
        if (n > 64) n = 64;
        int32_t sas[64][8];
        struct k_iovec iovs[64];
        struct k_mmsghdr msgs[64];
        for (int64_t i = 0; i < n; i++) {
            int64_t idx = done + i;
            int salen = rt_udp_pack_sa(addrs + idx * 7, fam, sas[i]);
            iovs[i].iov_base = (void*)(buf + offs[idx]);
            iovs[i].iov_len = (size_t)lens[idx];
            msgs[i].msg_hdr.msg_name = sas[i];
            msgs[i].msg_hdr.msg_namelen = salen;
            msgs[i].msg_hdr._pad0 = 0;
            msgs[i].msg_hdr.msg_iov = &iovs[i];
            msgs[i].msg_hdr.msg_iovlen = 1;
            msgs[i].msg_hdr.msg_control = 0;
            msgs[i].msg_hdr.msg_controllen = 0;
            msgs[i].msg_hdr.msg_flags = 0;
            msgs[i].msg_hdr._pad1 = 0;
            msgs[i].msg_len = 0;
            msgs[i]._pad = 0;
        }
        i64 r;
        for (;;) {
            r = SYS4(S_SENDMMSG, fd, msgs, n, 0x4000);              /* MSG_NOSIGNAL */
            if (r != -4) break;
        }
        if (r < 0) {
            if (r == -K_EAGAIN || r == -105) return done;
            return done > 0 ? done : r;
        }
        done += r;
        if (r < n) break;
    }
    return done;
}

struct rt_cc { rt_task* t; void (*fn)(void*); void* arg; rt_cc* next; };
static rt_cc* rt_cc_of(rt_task* t) {
    for (rt_cc* c = rt_ccs; c; c = c->next)
        if (c->t == t) return c;
    return 0;
}
static bool rt_cc_timed(void) { return rt_ccs && rt_cur->deadline != RT_NEVER && rt_cc_of(rt_cur); }
static void rt_cc_wait(bool* done, const char* w) {
    rt_cc* c = rt_cc_of(rt_cur);
    if (!c) return;
    while (!__atomic_load_n(done, __ATOMIC_RELAXED)) {
        if (rt_cur->cancelled || rt_expired()) { c->fn(c->arg); return; }
        rt_park_until(true, rt_cur->deadline, w);
    }
}
void* lxllib_task_cancel_call(void* fn, void* arg) {
    rt_cc* c = malloc(sizeof *c);
    if (!c) rt_trap(2, "out of memory", "runtime");
    c->t = rt_cur;
    c->fn = (void (*)(void*))fn;
    c->arg = arg;
    c->next = rt_ccs;
    rt_ccs = c;
    return c;
}
void lxllib_task_cancel_call_end(void* h) {
    for (rt_cc** p = &rt_ccs; *p; p = &(*p)->next)
        if (*p == h) { *p = ((rt_cc*)h)->next; free(h); return; }
}

static uint8_t* rt_wmarks;
static int64_t rt_nwmarks, rt_wself = -1;
int64_t lxllib_worker_marks(int64_t n) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (rt_wmarks) { SYS(S_MUNMAP, rt_wmarks, rt_nwmarks, 0); rt_wmarks = 0; }
    i64 p = sys6(S_MMAP, 0, n, 3, 0x21, -1, 0);                     /* PROT_READ|WRITE, MAP_SHARED|ANONYMOUS */
    if (p < 0 && p > -4096) return p;
    rt_wmarks = (uint8_t*)p;
    rt_nwmarks = n;
    return 0;
}
void lxllib_worker_marks_free(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (rt_wmarks) SYS(S_MUNMAP, rt_wmarks, rt_nwmarks, 0);
    rt_wmarks = 0;
    rt_nwmarks = 0;
}
int64_t lxllib_worker_mark(int64_t i, int64_t v) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (!rt_wmarks || i < 0 || i >= rt_nwmarks) return -1;
    int64_t old = __atomic_load_n(&rt_wmarks[i], __ATOMIC_SEQ_CST);
    if (v >= 0) __atomic_store_n(&rt_wmarks[i], (uint8_t)v, __ATOMIC_SEQ_CST);
    return old;
}
void lxllib_worker_self(int64_t i) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    rt_wself = i;
}
int64_t lxllib_worker_ready(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("task.workers in a worker Cell (task.workers belongs to Cell 0)", "runtime");
#endif
    if (!rt_worker_parent || rt_wself < 0 || !rt_wmarks || rt_wself >= rt_nwmarks) return -1;
    __atomic_store_n(&rt_wmarks[rt_wself], (uint8_t)1, __ATOMIC_SEQ_CST);
    return 0;
}

/* ------------------------------------------------------------ the PostgreSQL client's pieces (stage P0)
   rt.h's Unix-domain sockets, TCP keepalive and bounded socket wait, with raw system calls. */
#define K_ENAMETOOLONG 36
#define K_EINVAL_ 22
static int rt_unix_sa(const uint8_t* path, int64_t n, unsigned char* su) {   /* struct sockaddr_un, 110 bytes */
    if (n <= 0) return -K_ENOENT;
    if (n > 107) return -K_ENAMETOOLONG;
    memset(su, 0, 110);
    su[0] = 1;                                                      /* AF_UNIX */
    memcpy(su + 2, path, (size_t)n);
    if (path[0] == '@') { su[2] = 0; return (int)(2 + n); }
    return 110;
}
int64_t lxllib_net_connect_unix(const uint8_t* path, int64_t n, int64_t* pending) {
    unsigned char su[110];
    int len = rt_unix_sa(path, n, su);
    if (len < 0) return len;
    i64 fd = SYS(S_SOCKET, 1, 1 | K_O_NONBLOCK | K_O_CLOEXEC, 0);
    if (fd < 0) return fd;
    *pending = 0;
    i64 r = SYS(S_CONNECT, fd, su, len);
    if (r < 0) {
        if (r != -K_EINPROGRESS && r != -K_EAGAIN) { SYS(S_CLOSE, fd, 0, 0); return r; }
        *pending = 1;
    }
    return rt_net_new(fd);
}
int64_t lxllib_net_listen_unix(const uint8_t* path, int64_t n, int64_t backlog) {
    unsigned char su[110];
    int len = rt_unix_sa(path, n, su);
    if (len < 0) return len;
    i64 fd = SYS(S_SOCKET, 1, 1 | K_O_NONBLOCK | K_O_CLOEXEC, 0);
    if (fd < 0) return fd;
    i64 r = SYS(S_BIND, fd, su, len);
    if (r >= 0) r = SYS(S_LISTEN, fd, backlog, 0);
    if (r < 0) { SYS(S_CLOSE, fd, 0, 0); return r; }
    rt_fd_table(fd);
    rt_fds[fd].reg = 0;
    rt_fds[fd].lazy = 1;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    return fd;
}
int64_t lxllib_net_keepalive(int64_t fd, int64_t on, int64_t idle, int64_t intvl, int64_t cnt) {
    int v = on != 0;
    i64 r = sys6(S_SETSOCKOPT, fd, 1, 9, (i64)&v, sizeof v, 0);      /* SOL_SOCKET, SO_KEEPALIVE */
    if (r < 0) return r;
    if (!v) return 0;
    int k;
    if (idle > 0) { k = (int)idle; r = sys6(S_SETSOCKOPT, fd, 6, 4, (i64)&k, sizeof k, 0); if (r < 0) return r; }    /* TCP_KEEPIDLE */
    if (intvl > 0) { k = (int)intvl; r = sys6(S_SETSOCKOPT, fd, 6, 5, (i64)&k, sizeof k, 0); if (r < 0) return r; }  /* TCP_KEEPINTVL */
    if (cnt > 0) { k = (int)cnt; r = sys6(S_SETSOCKOPT, fd, 6, 6, (i64)&k, sizeof k, 0); if (r < 0) return r; }     /* TCP_KEEPCNT */
    return 0;
}
int64_t lxllib_net_wait_for(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    rt_nopark(w);
    if (cancellable && rt_cur->cancelled) return 1;
    if ((cancellable && rt_expired()) || ms == 0) return 3;
    if (fd < 0) {                           /* no socket: a pause of ms that only ms ends (or, if cancellable, cancellation) */
        int r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
        return r;
    }
    if (fd >= rt_nfds || !rt_fds[fd].reg) return -K_EINVAL_;
    bool ur = rt_fds[fd].ur;
    if (ur) rt_ur_interest(fd, dir ? K_EPOLLOUT : K_EPOLLIN);
    if (dir) rt_fds[fd].wr = rt_cur; else rt_fds[fd].rd = rt_cur;
    rt_nio++;
    int r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
    rt_nio--;
    if (dir) rt_fds[fd].wr = 0; else rt_fds[fd].rd = 0;
    if (ur) rt_ur_interest(fd, 0);
    return r;
}

/* ------------------------------------------------------------ par.map (design/parallel.md)
   lib/par.lxl's runtime: n items, item(f, xs, i) boxing the result of item i into res[i].

   The pool: LXL_PAR worker threads (at most 64; by default the CPUs the process may use, less
   one), started at the first map, by raw clone (they run only kernels: no libc, no TLS). Each has
   a slot of PAR_SLOT bytes in one mapping: a guard page, its stack, an alternate signal stack and
   its context (rt_wctx) at the top, so rt_wme() finds the context from the stack pointer.

   A map is a job on the stack of its caller, queued under rt_pool_lk (the helper pool's lock).
   Workers take ranges of indexes with an atomic add. The calling task parks until the job is done
   (rt_njobs counts it, so the loop waits for it as for a helper's call); when no other task could
   run, the calling thread first takes ranges itself, as ordinary main-thread code. The last thread
   to leave the job (users 0, every range handed out) finishes it: a worker pushes it on rt_jdone
   and wakes the loop as a helper does.

   A worker runs each job under a fresh tag: the blocks it allocates are its own while the job
   runs and pass to the main thread with the results. Strings have no counts (design/owned-str.md):
   a worker copies and frees them as any thread does. (rt_clog, its log of count changes to
   strings it did not own, is no longer written.)
   A trap on a worker (or an exit, or stack overflow) is recorded in the job, which finishes at
   once; the main thread then stops the program with that message and code. */

#ifndef RT_CELLS
struct rt_clog {                        /* a worker's count changes, block -> net change */
    void** k;
    int64_t* d;
    size_t cap, n;
    rt_clog* next;
};
struct rt_pjob {
    rt_job done;                        /* the loop's record (rt_jdone, rt_pool_drain) */
    void* (*item)(void*, void*, int64_t);
    void* f;
    void* xs;
    void** res;
    int64_t n, chunk;
    int64_t next;                       /* the next index handed out (atomic) */
    int users;                          /* threads working on it (under the lock) */
    bool removed, finished;             /* out of the queue; finished (under the lock) */
    int fail;                           /* a stop's exit code, 0 for none (under the lock) */
    size_t msgn;
    char msg[1024];                     /* its message */
    rt_clog* logs;                      /* the workers' logs (under the lock) */
    int64_t live;                       /* the workers' LXL_CHECK counts (under the lock) */
    rt_pjob* qnext;
};
static rt_pjob *rt_pq, *rt_pq_tail;     /* the jobs not yet handed out whole (under the lock) */
static int rt_par_seq;                  /* changed (and woken) when a job is queued */
static uint64_t rt_par_tags;            /* the last tag given to a worker (atomic) */
#define PAR_ALT (1 << 16)

__attribute__((noreturn)) static void rt_wstop(rt_wctx* w, int code, const char* text, size_t n);
/* Once the pool has started: malloc and free of any thread (a worker's heap, or the main thread's). */
static void* rt_pmalloc(size_t n) {
    rt_wctx* w = rt_wme();
    return w ? malloc_h(&w->heap, n, true) : malloc_h(&rt_mheap, n, false);
}
static void rt_pfree(void* p, size_t h) {          /* a large block, or one with a worker's tag */
    rt_wctx* w = rt_wme();
    rt_hp* hp = w ? &w->heap : &rt_mheap;
    if ((h & 0xff) >= NCLASS) { free_large(hp, (size_t*)((char*)p - 16)); return; }
    static const char m[] = "Lexell: internal error: a par worker freed a block it does not own\n";
    if (w && h >> 8 != w->heap.tag) rt_wstop(w, 2, m, sizeof m - 1);
    free_h(hp, p);
}
/* "Lexell: <a><b> at <where>\n" for a par worker's stop, in its own buffer. */
__attribute__((noreturn, noinline)) static void rt_wtrap(rt_wctx* w, int code, const char* a, const char* b, size_t bn,
                                                          const char* where) {
    char t[1024];
    size_t n = 0;
    const char* parts[3] = {"Lexell: ", a, 0};
    for (int i = 0; parts[i]; i++) for (const char* q = parts[i]; *q && n < 900; q++) t[n++] = *q;
    for (size_t i = 0; i < bn && n < 900; i++) t[n++] = b[i];
    for (const char* q = " at "; *q; q++) t[n++] = *q;
    for (const char* q = where; *q && n < 1020; q++) t[n++] = *q;
    t[n++] = '\n';
    rt_wstop(w, code, t, n);
}
static int64_t rt_wwrite(int64_t fd, const char* p, int64_t n) {    /* a stop's message: unbuffered */
    write_all((int)fd, p, (size_t)n);
    return n;
}
static void rt_wsegv(char* a) {
    size_t o = (size_t)(a - rt_par_base);
    rt_wctx* w = rt_wme();
    if (w && o < rt_par_span && o % PAR_SLOT < 4096) {
        static const char m[] = "Lexell: stack overflow\n";
        rt_wstop(w, 4, m, sizeof m - 1);
    }
}
/* Under the lock: j out of the queue, once every index is handed out. */
static void rt_par_unqueue(rt_pjob* j) {
    if (j->removed || __atomic_load_n(&j->next, __ATOMIC_RELAXED) < j->n) return;
    j->removed = true;
    rt_pjob** pp = &rt_pq;
    rt_pjob* prev = 0;
    while (*pp && *pp != j) { prev = *pp; pp = &(*pp)->qnext; }
    if (*pp) {
        *pp = j->qnext;
        if (rt_pq_tail == j) rt_pq_tail = prev;
    }
}
/* Under the lock: whether this leave finishes j. A worker then hands it to the loop. */
static bool rt_par_last(rt_pjob* j) {
    if (j->users != 0 || !j->removed || j->finished) return false;
    j->finished = true;
    return true;
}
static void rt_par_post(rt_pjob* j) {           /* a worker finished j: wake its task */
    rt_pool_lock();
    j->done.next = rt_jdone;
    __atomic_store_n(&rt_jdone, &j->done, __ATOMIC_RELEASE);
    rt_pool_unlock();
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    if (__atomic_load_n(&rt_pool_asleep, __ATOMIC_RELAXED)) {
        uint64_t one = 1;
        SYS(S_WRITE, rt_pool_efd, &one, 8);
    }
}
/* Items of j until none is left (or it failed), on any thread. */
static void rt_par_items(rt_pjob* j) {
    for (;;) {
        int64_t i0 = __atomic_fetch_add(&j->next, j->chunk, __ATOMIC_RELAXED);
        if (i0 >= j->n) return;
        int64_t i1 = i0 + j->chunk < j->n ? i0 + j->chunk : j->n;
        for (int64_t i = i0; i < i1; i++) {
            if (__atomic_load_n(&j->fail, __ATOMIC_RELAXED)) return;
            j->res[i] = j->item(j->f, j->xs, i);
        }
    }
}
__attribute__((noreturn)) static void rt_wstop(rt_wctx* w, int code, const char* text, size_t n) {
    rt_pjob* j = w->job;
    if (!j) sys_exit(code);             /* not in a job: cannot happen */
    rt_pool_lock();
    if (!j->fail) {
        j->fail = code ? code : 1;
        if (n > sizeof j->msg) n = sizeof j->msg;
        memcpy(j->msg, text, n);
        j->msgn = n;
    }
    __atomic_store_n(&j->next, j->n, __ATOMIC_RELAXED);    /* nothing more is handed out */
    rt_par_unqueue(j);
    j->users--;
    bool fin = rt_par_last(j);
    rt_pool_unlock();
    if (fin) rt_par_post(j);
    for (;;) { int z = 0; SYS4(S_FUTEX, &z, K_FUTEX_WAIT_PRIVATE, 0, 0); }     /* the main thread stops the program */
}
static void rt_par_worker(rt_wctx* w) {
    struct { void* sp; int flags; size_t size; } ss = {(char*)w - PAR_ALT, 0, PAR_ALT};
    SYS(S_SIGALTSTACK, &ss, 0, 0);
    unsigned long segv = (unsigned long)1 << 10;                 /* SIGSEGV: stack overflow is reported */
    SYS4(S_RT_SIGPROCMASK, 1, &segv, 0, 8);                       /* SIG_UNBLOCK */
    for (;;) {
        rt_pool_lock();
        while (!rt_pq) {
            int seq = __atomic_load_n(&rt_par_seq, __ATOMIC_RELAXED);
            rt_pool_unlock();
            SYS4(S_FUTEX, &rt_par_seq, K_FUTEX_WAIT_PRIVATE, seq, 0);
            rt_pool_lock();
        }
        rt_pjob* j = rt_pq;
        j->users++;
        rt_pool_unlock();
        if (__atomic_load_n(&w->heap.remote_free, __ATOMIC_RELAXED)) heap_drain_remote(&w->heap);
        w->heap.tag = __atomic_add_fetch(&rt_par_tags, 1, __ATOMIC_RELAXED);
        w->log = 0;
        w->live = 0;
        w->job = j;
        rt_par_items(j);
        while (w->heap.queued > 4) {
            rt_chunk* qch = heap_take_queued(&w->heap);
            if (!qch) break;
            SYS(S_MUNMAP, qch, CHUNK, 0);
        }
        rt_pool_lock();
        if (w->log) { w->log->next = j->logs; j->logs = w->log; }
        j->live += w->live;
        rt_par_unqueue(j);
        j->users--;
        bool fin = rt_par_last(j);
        rt_pool_unlock();
        w->job = 0;
        w->log = 0;
        if (fin) rt_par_post(j);
    }
}
/* clone(2) of a thread on stack top running fn(arg); 0 on failure. */
static bool rt_clone(void* top, void (*fn)(rt_wctx*), rt_wctx* arg) {
    void** sp = (void**)top;
    *--sp = (void*)arg;
    *--sp = (void*)fn;
    register long r10 __asm__("r10") = 0;
    register long r8 __asm__("r8") = 0;
    long r;
    __asm__ volatile(
        "syscall\n\t"
        "test %%rax, %%rax\n\t"
        "jnz 1f\n\t"
        "xor %%ebp, %%ebp\n\t"
        "pop %%rax\n\t"
        "pop %%rdi\n\t"
        "and $-16, %%rsp\n\t"
        "call *%%rax\n\t"
        "mov $60, %%eax\n\t"
        "xor %%edi, %%edi\n\t"
        "syscall\n\t"
        "1:\n\t"
        : "=a"(r)
        : "0"(56L), "D"(0x50f00L), "S"(sp), "d"(0L), "r"(r10), "r"(r8)
        : "rcx", "r11", "memory");
    return r > 0;
}
#endif
static int rt_ncpu(void) {
    uint64_t cpus[16] = {0};                                     /* sched_getaffinity */
    i64 nb = SYS(204, 0, sizeof cpus, cpus), n = 0;
    for (i64 i = 0; i < nb / 8; i++) n += __builtin_popcountll(cpus[i]);
    return n > 0 ? (int)n : 1;
}
#ifndef RT_CELLS
static void rt_par_start(void) {
    const char* e = getenv("LXL_PAR");
    int ncpu = rt_ncpu();
    int n = e && *e ? atoi(e) : (ncpu > 1 ? ncpu : 0);
    if (n > 64) n = 64;
    rt_npar = -1;
    if (n <= 0) return;
    lxllib_hash_key(0);                                          /* its key, before any worker reads it */
    if (!class_size[0]) heap_init();
    rt_par_hooks.malloc = rt_pmalloc;
    rt_par_hooks.free = rt_pfree;
    rt_par_hooks.stop = rt_wstop;
    rt_par_hooks.trap = rt_wtrap;
    rt_par_hooks.write = rt_wwrite;
    rt_par_hooks.segv = rt_wsegv;
    rt_pool_efd_open();
    if (ncpu > 1) rt_pool_spins = true;
    i64 m = sys6(S_MMAP, 0, (i64)((size_t)n * PAR_SLOT), 3, 0x4022, -1, 0);  /* MAP_PRIVATE|ANONYMOUS|NORESERVE */
    if (m < 0 && m > -4096) return;
    char* base = (char*)m;
    for (int i = 0; i < n; i++) {
        char* slot = base + (size_t)i * PAR_SLOT;
        SYS(10, slot, 4096, 0);                                  /* mprotect PROT_NONE: the guard page */
        rt_wctx* w = (rt_wctx*)(slot + PAR_SLOT - sizeof(rt_wctx));
        memset(w, 0, sizeof *w);
        w->id = i + 1;
    }
    rt_par_base = base;
    __atomic_store_n(&rt_par_span, (size_t)n * PAR_SLOT, __ATOMIC_RELEASE);
    unsigned long all = ~0UL, old = 0;
    SYS4(S_RT_SIGPROCMASK, 2, &all, &old, 8);                    /* SIG_SETMASK: workers start with all blocked */
    int k = 0;
    for (; k < n; k++) {
        char* slot = base + (size_t)k * PAR_SLOT;
        rt_wctx* w = (rt_wctx*)(slot + PAR_SLOT - sizeof(rt_wctx));
        char* top = (char*)(((uintptr_t)w - PAR_ALT - 64) & ~(uintptr_t)63);
        if (!rt_clone(top, rt_par_worker, w)) break;
    }
    SYS4(S_RT_SIGPROCMASK, 2, &old, 0, 8);
    rt_npar = k > 0 ? k : -1;
}
#endif

void* lxllib_par_run(int64_t n, void* (*item)(void*, void*, int64_t), void* f, void* xs, const char* w) {
#ifdef RT_CELLS
    rt_nopark(w);
    void** r = (void**)rt_alloc((size_t)n * sizeof(void*));
    for (int64_t i = 0; i < n; i++) r[i] = item(f, xs, i);
    return r;
#else
    rt_nopark(w);
    void** r = (void**)rt_alloc((size_t)n * sizeof(void*));
    if (!rt_npar) rt_par_start();
    if (rt_npar < 0 || n == 1) {
        for (int64_t i = 0; i < n; i++) r[i] = item(f, xs, i);
        return r;
    }
    bool alone = !rt_rq_head && !rt_nio && !rt_nheap && !rt_njobs && !rt_cc_timed();
    int64_t chunk = n / (8 * (int64_t)(rt_npar + 1));
    if (chunk < 1) chunk = 1;
    rt_pjob j;
    memset(&j, 0, sizeof j);
    j.done.t = rt_cur;
    j.item = item; j.f = f; j.xs = xs; j.res = r; j.n = n; j.chunk = chunk;
    /* The pool's allocation from the first map on (its workers' heaps), whatever helper calls are parked: keyed on
       rt_njobs, a map that began while a task was in a blocking call left the workers on the main thread's heap. */
    if (rt_npjobs == 0) {
        rt_heap_slow = true;
        rt_mheap.inline_ok = 0;
    }
    rt_npjobs++;
    rt_njobs++;
    rt_pool_lock();
    if (rt_pq_tail) rt_pq_tail->qnext = &j; else rt_pq = &j;
    rt_pq_tail = &j;
    if (alone) j.users++;
    __atomic_add_fetch(&rt_par_seq, 1, __ATOMIC_RELEASE);
    rt_pool_unlock();
    int64_t ranges = (n + chunk - 1) / chunk;
    int maxw = (alone && rt_npar > 1) ? rt_npar - 1 : rt_npar;
    SYS4(S_FUTEX, &rt_par_seq, K_FUTEX_WAKE_PRIVATE, ranges < maxw ? ranges : maxw, 0);
    if (alone) {                                            /* nothing else to run: work too */
        rt_par_items(&j);
        rt_pool_lock();
        rt_par_unqueue(&j);
        j.users--;
        if (rt_par_last(&j)) j.done.done = true;
        rt_pool_unlock();
    }
    while (!__atomic_load_n(&j.done.done, __ATOMIC_ACQUIRE)) rt_park(false, w);
    rt_njobs--;
    rt_npjobs--;
    if (rt_npjobs == 0) {
        rt_heap_slow = false;
        rt_mheap.inline_ok = !rt_check;
    }
    if (j.fail) {                                           /* a worker stopped: stop the program */
        rt_flush();
        write_all(2, j.msg, j.msgn);
        rt_quit(j.fail);
    }
    if (rt_check) rt_live += j.live;
    return r;
#endif
}
void* lxllib_par_get(void* r, int64_t i) { return ((void**)r)[i]; }
void lxllib_par_free(void* r) { rt_free(r); }
int64_t lxllib_par_threads(void) {
#ifdef RT_CELLS
    return 1;
#else
    if (rt_npar > 0) return (int64_t)rt_npar;
    if (rt_npar < 0) return 1;
    const char* e = getenv("LXL_PAR");
    int ncpu = rt_ncpu();
    int n = e && *e ? atoi(e) : (ncpu > 1 ? ncpu : 0);
    if (n > 64) n = 64;
    return n > 0 ? (int64_t)n : 1;
#endif
}

/* ------------------------------------------------------------ rcstat (exp/borrow: compiler/rcstat.lxl)
   rt_str_dup and rt_str_drop counted by kind (0 other, 1 a dup for a borrowed parameter, 2 the drop
   of a borrowed parameter), and by whether the block is counted (a literal's is not). */
static int64_t rt_rcs[3][2][2];             /* kind, dup or drop, literal or counted */
static void rt_rcs_put(const char* name, int64_t v) {
    char b[24];
    int i = 24;
    uint64_t u = (uint64_t)v;
    do b[--i] = (char)('0' + u % 10); while (u /= 10);
    write_all(2, name, strlen(name));
    write_all(2, b + i, (size_t)(24 - i));
}
static void rt_rcs_print(void) {
    static const char* kinds[3] = {"other", "for a borrowed parameter", "of a borrowed parameter"};
    for (int k = 0; k < 3; k++) {
        write_all(2, "rcstat: ", 8);
        write_all(2, kinds[k], strlen(kinds[k]));
        rt_rcs_put(": dups ", rt_rcs[k][0][1]);
        rt_rcs_put(" (+ literals ", rt_rcs[k][0][0]);
        rt_rcs_put("), drops ", rt_rcs[k][1][1]);
        rt_rcs_put(" (+ literals ", rt_rcs[k][1][0]);
        write_all(2, ")\n", 2);
    }
}
/* LXL_RCSTAT=sites: kind 3 + a site's number; heap copies and their bytes, by site */
#define RCS_SITES 65536
static int64_t rt_rcs_site[RCS_SITES][2];
static void rt_rcs_sites_print(void) {
    for (int64_t k = 0; k < RCS_SITES; k++) {
        if (!rt_rcs_site[k][0]) continue;
        rt_rcs_put("strsite ", k);
        rt_rcs_put(" ", rt_rcs_site[k][0]);
        rt_rcs_put(" ", rt_rcs_site[k][1]);
        write_all(2, "\n", 1);
    }
}
lxl_str rt_str_dup_k(lxl_str s, int64_t k) {
    if (k >= 3) {
        rt_rc_report = rt_rcs_sites_print;
        if (s.cap && k < RCS_SITES) { rt_rcs_site[k][0]++; rt_rcs_site[k][1] += s.len; }
        return rt_str_dup(s);
    }
    rt_rc_report = rt_rcs_print;
    rt_rcs[k][0][s.cap != 0]++;
    return rt_str_dup(s);
}
void rt_str_drop_k(lxl_str s, int64_t k) {
    rt_rc_report = rt_rcs_print;
    rt_rcs[k][1][s.cap != 0]++;
    rt_str_drop(s);
}

/* ------------------------------------------------------------ static POSIX/Linux wrappers
   Direct x86-64 Linux syscall wrappers so core OS, desktop, compiler, and CLI binaries link
   100% statically with zero PT_INTERP. Each function is placed in its own section by
   -ffunction-sections, so programs pay zero bytes for wrappers they do not reference. */

enum {
    S_FSTAT = 5, S_POLL = 7, S_PREAD64 = 17, S_PWRITE64 = 18, S_PIPE = 22,
    S_RECVFROM = 45, S_UNAME = 63, S_FLOCK = 73, S_FSYNC = 74, S_FDATASYNC = 75,
    S_FTRUNCATE = 77, S_LINK = 86, S_CHOWN = 92, S_UMASK = 95, S_SYSINFO = 99,
    S_GETUID = 102, S_GETGID = 104, S_SETUID = 105, S_SETGID = 106,
    S_GETEUID = 107, S_GETEGID = 108, S_SETSID = 112,
    S_SETRESUID = 117, S_SETRESGID = 119, S_STATFS = 137,
    S_SETPRIORITY = 141, S_CHROOT = 161,
    S_INOTIFY_ADD_WATCH = 254, S_FALLOCATE = 285, S_INOTIFY_INIT1 = 294
};

int* __errno_location(void) { return rt_errno_at(); }

/* ---- File / FD / FS */

int open(const char* path, int flags, unsigned mode) {
    unsigned m = ((flags & 0x40) || ((flags & 0x410000) == 0x410000)) ? mode : 0;
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_OPEN, path, flags, m));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_OPEN, path, flags, m));
#endif
}
i64 read(int fd, void* buf, size_t n) { return sysret(SYS(S_READ, fd, buf, n)); }
i64 write(int fd, const void* buf, size_t n) { return sysret(SYS(S_WRITE, fd, buf, n)); }
i64 lseek(int fd, i64 off, int whence) { return sysret(SYS(S_LSEEK, fd, off, whence)); }
i64 pread(int fd, void* buf, size_t n, i64 off) { return sysret(SYS4(S_PREAD64, fd, buf, n, off)); }
i64 pwrite(int fd, const void* buf, size_t n, i64 off) { return sysret(SYS4(S_PWRITE64, fd, buf, n, off)); }
int fsync(int fd) { return (int)sysret(SYS(S_FSYNC, fd, 0, 0)); }
int fdatasync(int fd) { return (int)sysret(SYS(S_FDATASYNC, fd, 0, 0)); }
int posix_fallocate(int fd, i64 off, i64 len) {
    if (off < 0 || len <= 0) return 22;   /* EINVAL */
    if (off > 0x7fffffffffffffffLL - len) return 27;   /* EFBIG */
    i64 r = SYS4(S_FALLOCATE, fd, 0, off, len);
    if (r == -95) {   /* EOPNOTSUPP: fall back to zero-filling past EOF via pwrite */
        struct kstat st;
        i64 sr = SYS(S_FSTAT, fd, &st, 0);
        if (sr < 0) return (int)-sr;
        i64 end = off + len;
        if (st.size < end) {
            static const char zbuf[4096];
            i64 pos = st.size > off ? st.size : off;
            while (pos < end) {
                i64 chunk = end - pos;
                if (chunk > (i64)sizeof zbuf) chunk = (i64)sizeof zbuf;
                i64 wr = SYS4(S_PWRITE64, fd, zbuf, chunk, pos);
                if (wr < 0) {
                    if (wr == -4) continue;   /* EINTR */
                    return (int)-wr;
                }
                if (wr == 0) return 28;       /* ENOSPC */
                pos += wr;
            }
        }
        return 0;
    }
    return r < 0 ? (int)-r : 0;
}
int ioctl(int fd, unsigned long req, i64 arg) { return (int)sysret(SYS(S_IOCTL, fd, req, arg)); }
int fcntl(int fd, int cmd, i64 arg) { return (int)sysret(SYS(S_FCNTL, fd, cmd, arg)); }
int link(const char* oldp, const char* newp) { return (int)sysret(SYS(S_LINK, oldp, newp, 0)); }
int access(const char* path, int mode) { return (int)sysret(SYS(S_ACCESS, path, mode, 0)); }
int chown(const char* path, unsigned uid, unsigned gid) { return (int)sysret(SYS(S_CHOWN, path, uid, gid)); }
int chroot(const char* path) { return (int)sysret(SYS(S_CHROOT, path, 0, 0)); }
unsigned umask(unsigned mask) { return (unsigned)SYS(S_UMASK, mask, 0, 0); }
int pipe(int fds[2]) {
#ifdef RT_CELLS
    int r = (int)sysret(SYS(S_PIPE, fds, 0, 0));
    if (r == 0) { rt_cell_fd_mark(fds[0]); rt_cell_fd_mark(fds[1]); }
    return r;
#else
    return (int)sysret(SYS(S_PIPE, fds, 0, 0));
#endif
}
int dup2(int oldfd, int newfd) {
#ifdef RT_CELLS
    return (int)sysret(rt_cell_fd_dup2(oldfd, newfd));
#else
    return (int)sysret(SYS(S_DUP2, oldfd, newfd, 0));
#endif
}
int flock(int fd, int op) { return (int)sysret(SYS(S_FLOCK, fd, op, 0)); }
int fstat(int fd, void* st) { return (int)sysret(SYS(S_FSTAT, fd, st, 0)); }
int ftruncate(int fd, i64 len) { return (int)sysret(SYS(S_FTRUNCATE, fd, len, 0)); }
int inotify_init1(int flags) {
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_INOTIFY_INIT1, flags, 0, 0));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_INOTIFY_INIT1, flags, 0, 0));
#endif
}
int inotify_add_watch(int fd, const char* path, uint32_t mask) {
    return (int)sysret(SYS(S_INOTIFY_ADD_WATCH, fd, path, mask));
}

struct u_statfs {
    i64 f_type, f_bsize;
    u64 f_blocks, f_bfree, f_bavail, f_files, f_ffree;
    int f_fsid[2];
    i64 f_namelen, f_frsize, f_flags, f_spare[4];
};
struct u_statvfs {
    u64 f_bsize, f_frsize, f_blocks, f_bfree, f_bavail, f_files, f_ffree, f_favail, f_fsid, f_flag, f_namemax;
    int __f_spare[6];
};
_Static_assert(sizeof(struct u_statfs) == 120, "linux statfs size");
_Static_assert(sizeof(struct u_statvfs) == 112, "linux statvfs size");

int statvfs(const char* path, void* out) {
    struct u_statfs k;
    i64 r = sysret(SYS(S_STATFS, path, &k, 0));
    if (r < 0) return -1;
    struct u_statvfs* v = (struct u_statvfs*)out;
    memset(v, 0, sizeof *v);
    v->f_bsize = (u64)k.f_bsize;
    v->f_frsize = k.f_frsize ? (u64)k.f_frsize : (u64)k.f_bsize;
    v->f_blocks = k.f_blocks;
    v->f_bfree = k.f_bfree;
    v->f_bavail = k.f_bavail;
    v->f_files = k.f_files;
    v->f_ffree = k.f_ffree;
    v->f_favail = k.f_ffree;
    v->f_fsid = (u64)(unsigned)k.f_fsid[0] | ((u64)(unsigned)k.f_fsid[1] << 32);
    v->f_flag = (u64)k.f_flags;
    v->f_namemax = (u64)k.f_namelen;
    return 0;
}

static int rt_shm_path(const char* name, char* buf, size_t bufsz) {
    if (!name) return -1;
    while (*name == '/') name++;
    size_t n = strlen(name);
    if (n == 0 || n + 10 > bufsz) return -1;
    if (strchr(name, '/') != 0) return -1;
    if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) return -1;
    memcpy(buf, "/dev/shm/", 9);
    memcpy(buf + 9, name, n + 1);
    return 0;
}
int shm_open(const char* name, int oflag, unsigned mode) {
    char p[512];
    if (rt_shm_path(name, p, sizeof p) < 0) { rt_errno = 22; return -1; }
    return open(p, oflag | 0x80000 | 0x20000, mode);   /* O_CLOEXEC | O_NOFOLLOW */
}
int shm_unlink(const char* name) {
    char p[512];
    if (rt_shm_path(name, p, sizeof p) < 0) { rt_errno = 22; return -1; }
    return unlink(p);
}

/* ---- Memory / Proc / Sys / Creds */

void* mmap(void* addr, size_t len, int prot, int flags, int fd, i64 off) {
    i64 r = sys6(S_MMAP, (i64)addr, (i64)len, prot, flags, fd, off);
    if (r < 0 && r > -4096) { rt_errno = (int)-r; return (void*)-1; }
    return (void*)r;
}
int munmap(void* addr, size_t len) { return (int)sysret(SYS(S_MUNMAP, addr, len, 0)); }

int posix_memalign(void** memptr, size_t align, size_t size) {
    if (align < sizeof(void*) || (align & (align - 1)) != 0) return 22;  /* EINVAL */
    if (align <= 16) {
        void* p = malloc(size ? size : 1);
        if (!p) return 12;   /* ENOMEM */
        *memptr = p;
        return 0;
    }
    size_t pad = align >= 32 ? align : 32;
    if (pad > ~(size_t)0 - 24 - 4095 || size > ~(size_t)0 - pad - 24 - 4095) return 12;
    size_t total = (size + pad + 24 + 4095) & ~(size_t)4095;
    if (total < size) return 12;
#ifdef RT_CELLS
    void* pm = rt_mmap_keyed(total);
    if (!pm) return 12;
    size_t* base = (size_t*)pm;
#else
    i64 r = sys6(S_MMAP, 0, (i64)total, 3, 0x22, -1, 0);   /* PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS */
    if (r < 0 && r > -4096) return 12;
    size_t* base = (size_t*)r;
#endif
    base[0] = total;
    uintptr_t p = ((uintptr_t)base + 24 + align - 1) & ~(align - 1);
    ((size_t**)p)[-2] = base;
    ((size_t*)p)[-1] = ALIGNED_MARK;
    *memptr = (void*)p;
    return 0;
}

int fork(void) {
    if (rt_n_libc[4]) return ((int (*)(void))rt_n_libc[4])();
    return (int)sysret(SYS(S_FORK, 0, 0, 0));
}
int setsid(void) { return (int)sysret(SYS(S_SETSID, 0, 0, 0)); }
int waitpid(int pid, int* status, int options) {
    return (int)sysret(SYS4(S_WAIT4, pid, status, options, 0));
}
int kill(int pid, int sig) { return (int)sysret(SYS(S_KILL, pid, sig, 0)); }
long syscall(long n, i64 a1, i64 a2, i64 a3, i64 a4, i64 a5, i64 a6) {
    return sysret(sys6(n, a1, a2, a3, a4, a5, a6));
}
int uname(void* buf) { return (int)sysret(SYS(S_UNAME, buf, 0, 0)); }
uint32_t getuid(void) { return (uint32_t)SYS(S_GETUID, 0, 0, 0); }
uint32_t geteuid(void) { return (uint32_t)SYS(S_GETEUID, 0, 0, 0); }
uint32_t getgid(void) { return (uint32_t)SYS(S_GETGID, 0, 0, 0); }
uint32_t getegid(void) { return (uint32_t)SYS(S_GETEGID, 0, 0, 0); }
int setuid(uint32_t u) { return (int)sysret(SYS(S_SETUID, u, 0, 0)); }
int setgid(uint32_t g) { return (int)sysret(SYS(S_SETGID, g, 0, 0)); }
int setresuid(uint32_t r, uint32_t e, uint32_t s) { return (int)sysret(SYS(S_SETRESUID, r, e, s)); }
int setresgid(uint32_t r, uint32_t e, uint32_t s) { return (int)sysret(SYS(S_SETRESGID, r, e, s)); }
int prctl(int opt, u64 a2, u64 a3, u64 a4, u64 a5) {
    return (int)sysret(sys6(S_PRCTL, opt, (i64)a2, (i64)a3, (i64)a4, (i64)a5, 0));
}
int setpriority(int which, uint32_t who, int prio) {
    return (int)sysret(SYS(S_SETPRIORITY, which, who, prio));
}
int getrlimit(int res, void* rlim) { return (int)sysret(SYS(S_GETRLIMIT, res, rlim, 0)); }
int setrlimit(int res, const void* rlim) { return (int)sysret(SYS(S_SETRLIMIT, res, rlim, 0)); }
i64 getrandom(void* buf, size_t n, unsigned flags) { return sysret(SYS(S_GETRANDOM, buf, n, flags)); }
int execve(const char* path, char* const argv[], char* const envp[]) {
    return (int)sysret(SYS(S_EXECVE, path, argv, envp));
}
int execv(const char* path, char* const argv[]) {
    return execve(path, argv, rt_env_now());
}
int execvp(const char* file, char* const argv[]) {
    if (!file || !*file) { rt_errno = 2; return -1; }
    if (strchr(file, '/')) return execve(file, argv, rt_env_now());
    const char* path = getenv("PATH");
    if (!path) path = "/bin:/usr/bin";
    size_t flen = strlen(file);
    char buf[4096];
    int saved_err = 2;   /* ENOENT */
    const char* p = path;
    for (;;) {
        const char* c = strchr(p, ':');
        size_t dlen = c ? (size_t)(c - p) : strlen(p);
        if (dlen + 1 + flen + 1 <= sizeof buf) {
            if (dlen == 0) {
                memcpy(buf, file, flen + 1);
            } else {
                memcpy(buf, p, dlen);
                buf[dlen] = '/';
                memcpy(buf + dlen + 1, file, flen + 1);
            }
            i64 r = SYS(S_EXECVE, buf, argv, rt_env_now());
            int e = (int)-r;
            if (e != 2 && e != 20) saved_err = e;   /* keep non-ENOENT/ENOTDIR error */
        }
        if (!c) break;
        p = c + 1;
    }
    rt_errno = saved_err;
    return -1;
}
int execl(const char* path, const char* arg0, ...) {
    char* stk[128];
    int n = 0;
    stk[n++] = (char*)arg0;
    va_list ap;
    va_start(ap, arg0);
    while (arg0 && n < 127) {
        char* a = va_arg(ap, char*);
        stk[n++] = a;
        if (!a) break;
    }
    va_end(ap);
    stk[n < 128 ? n : 127] = 0;
    return execve(path, stk, rt_env_now());
}
__attribute__((noreturn)) void _exit(int code) { sys_exit(code); }

struct u_sysinfo {
    i64 uptime;
    u64 loads[3];
    u64 totalram, freeram, sharedram, bufferram, totalswap, freeswap;
    uint16_t procs, pad;
    u64 totalhigh, freehigh;
    uint32_t mem_unit;
    char _f[20];
};
long sysconf(int name) {
    switch (name) {
    case 0: return 2097152;        /* _SC_ARG_MAX */
    case 1: {                      /* _SC_CHILD_MAX */
        u64 rl[2];
        if (SYS(S_GETRLIMIT, 6, rl, 0) == 0 && rl[0] != ~(u64)0) return (long)rl[0];
        return 4096;
    }
    case 2: return 100;            /* _SC_CLK_TCK */
    case 4: {                      /* _SC_OPEN_MAX */
        u64 rl[2];
        if (SYS(S_GETRLIMIT, 7, rl, 0) == 0 && rl[0] != ~(u64)0) return (long)rl[0];
        return 1024;
    }
    case 30: return 4096;          /* _SC_PAGESIZE / _SC_PAGE_SIZE */
    case 43: return 2048;          /* _SC_LINE_MAX */
    case 69: return 1024;          /* _SC_GETGR_R_SIZE_MAX */
    case 70: return 1024;          /* _SC_GETPW_R_SIZE_MAX */
    case 71: return 256;           /* _SC_LOGIN_NAME_MAX */
    case 83:                       /* _SC_NPROCESSORS_CONF */
    case 84: {                     /* _SC_NPROCESSORS_ONLN */
        int n = rt_ncpu();
        return n > 0 ? n : 1;
    }
    case 85:                       /* _SC_PHYS_PAGES */
    case 86: {                     /* _SC_AVPHYS_PAGES */
        struct u_sysinfo si;
        if (sysret(SYS(S_SYSINFO, &si, 0, 0)) < 0) return -1;
        u64 unit = si.mem_unit ? si.mem_unit : 1;
        u64 v = (name == 85 ? si.totalram : si.freeram);
        return (long)((v * unit) >> 12);
    }
    case 180: return 64;           /* _SC_HOST_NAME_MAX */
    default:
        rt_errno = 22;
        return -1;
    }
}

/* ---- IPC / Net / Event */

int socket(int domain, int ty, int proto) {
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_SOCKET, domain, ty, proto));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_SOCKET, domain, ty, proto));
#endif
}
int bind(int fd, const void* sa, unsigned len) { return (int)sysret(SYS(S_BIND, fd, sa, len)); }
int listen(int fd, int backlog) { return (int)sysret(SYS(S_LISTEN, fd, backlog, 0)); }
int accept4(int fd, void* sa, unsigned* len, int flags) {
#ifdef RT_CELLS
    int c = (int)sysret(SYS4(S_ACCEPT4, fd, sa, len, flags));
    if (c >= 0) rt_cell_fd_mark(c);
    return c;
#else
    return (int)sysret(SYS4(S_ACCEPT4, fd, sa, len, flags));
#endif
}
int connect(int fd, const void* sa, unsigned len) { return (int)sysret(SYS(S_CONNECT, fd, sa, len)); }
int setsockopt(int fd, int level, int name, const void* val, unsigned len) {
    return (int)sysret(sys6(S_SETSOCKOPT, fd, level, name, (i64)val, len, 0));
}
int getsockopt(int fd, int level, int name, void* val, unsigned* len) {
    return (int)sysret(sys6(S_GETSOCKOPT, fd, level, name, (i64)val, (i64)len, 0));
}
int getsockname(int fd, void* sa, unsigned* len) { return (int)sysret(SYS(S_GETSOCKNAME, fd, sa, len)); }
i64 sendto(int fd, const void* buf, size_t n, int flags, const void* sa, unsigned salen) {
    return sysret(sys6(S_SENDTO, fd, (i64)buf, (i64)n, flags, (i64)sa, salen));
}
i64 send(int fd, const void* buf, size_t n, int flags) { return sendto(fd, buf, n, flags, 0, 0); }
i64 recvfrom(int fd, void* buf, size_t n, int flags, void* sa, unsigned* salen) {
    return sysret(sys6(S_RECVFROM, fd, (i64)buf, (i64)n, flags, (i64)sa, (i64)salen));
}
i64 recv(int fd, void* buf, size_t n, int flags) { return recvfrom(fd, buf, n, flags, 0, 0); }
int poll(void* fds, unsigned long nfds, int timeout) { return (int)sysret(SYS(S_POLL, fds, nfds, timeout)); }
int epoll_create1(int flags) {
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_EPOLL_CREATE1, flags, 0, 0));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_EPOLL_CREATE1, flags, 0, 0));
#endif
}
int epoll_ctl(int epfd, int op, int fd, void* ev) { return (int)sysret(SYS4(S_EPOLL_CTL, epfd, op, fd, ev)); }
int epoll_wait(int epfd, void* evs, int maxev, int timeout) {
    return (int)sysret(SYS4(S_EPOLL_WAIT, epfd, evs, maxev, timeout));
}
int eventfd(unsigned initval, int flags) {
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_EVENTFD2, initval, flags, 0));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_EVENTFD2, initval, flags, 0));
#endif
}
int eventfd_read(int fd, uint64_t* value) {
    i64 r = sysret(SYS(S_READ, fd, value, 8));
    return r == 8 ? 0 : -1;
}
int eventfd_write(int fd, uint64_t value) {
    i64 r = sysret(SYS(S_WRITE, fd, &value, 8));
    return r == 8 ? 0 : -1;
}

/* ---- TTY / PTY */

int tcgetattr(int fd, void* t) { return (int)sysret(SYS(S_IOCTL, fd, 0x5401UL, t)); }
int tcsetattr(int fd, int how, const void* t) {
    unsigned long req;
    if (how == 0) req = 0x5402UL;         /* TCSETS */
    else if (how == 1) req = 0x5403UL;    /* TCSETSW */
    else if (how == 2) req = 0x5404UL;    /* TCSETSF */
    else { rt_errno = 22; return -1; }
    return (int)sysret(SYS(S_IOCTL, fd, req, t));
}
void cfmakeraw(void* tp) {
    uint32_t* f = (uint32_t*)tp;
    f[0] &= ~(0x1u | 0x2u | 0x8u | 0x20u | 0x40u | 0x80u | 0x100u | 0x400u);
    f[1] &= ~0x1u;
    f[3] &= ~(0x8u | 0x40u | 0x2u | 0x1u | 0x8000u);
    f[2] &= ~(0x30u | 0x100u);
    f[2] |= 0x30u;
    ((uint8_t*)tp)[17 + 6] = 1;           /* VMIN = 1 */
    ((uint8_t*)tp)[17 + 5] = 0;           /* VTIME = 0 */
}
int posix_openpt(int flags) {
#ifdef RT_CELLS
    int fd = (int)sysret(SYS(S_OPEN, "/dev/ptmx", flags, 0));
    if (fd >= 0) rt_cell_fd_mark(fd);
    return fd;
#else
    return (int)sysret(SYS(S_OPEN, "/dev/ptmx", flags, 0));
#endif
}
int grantpt(int fd) { (void)fd; return 0; }
int unlockpt(int fd) {
    int unlock = 0;
    return (int)sysret(SYS(S_IOCTL, fd, 0x40045431UL, &unlock));   /* TIOCSPTLCK */
}
int ptsname_r(int fd, char* buf, size_t buflen) {
    unsigned pty = 0;
    i64 r = SYS(S_IOCTL, fd, 0x80045430UL, &pty);                  /* TIOCGPTN */
    if (r < 0) { rt_errno = (int)-r; return (int)-r; }
    char tmp[32];
    memcpy(tmp, "/dev/pts/", 9);
    char rev[16];
    int n = 0;
    unsigned v = pty;
    do { rev[n++] = (char)('0' + (v % 10)); v /= 10; } while (v);
    for (int i = 0; i < n; i++) tmp[9 + i] = rev[n - 1 - i];
    size_t len = (size_t)(9 + n);
    tmp[len] = 0;
    if (len + 1 > buflen) { rt_errno = 34; return 34; }            /* ERANGE */
    memcpy(buf, tmp, len + 1);
    return 0;
}

/* ---- User database (/etc/passwd) */

struct u_passwd {
    char* pw_name;
    char* pw_passwd;
    uint32_t pw_uid;
    uint32_t pw_gid;
    char* pw_gecos;
    char* pw_dir;
    char* pw_shell;
};
_Static_assert(sizeof(struct u_passwd) == 48, "linux passwd size");

static struct u_passwd rt_pw_res;
static char rt_pw_line[1024];

static int rt_pw_parse(char* line, struct u_passwd* out) {
    char* f[7];
    int nf = 0;
    char* p = line;
    f[nf++] = p;
    while (*p && nf < 7) {
        if (*p == ':') { *p = 0; f[nf++] = p + 1; }
        p++;
    }
    if (nf != 7 || !*f[0]) return 0;
    uint32_t uid = 0, gid = 0;
    const char* s = f[2];
    if (!*s) return 0;
    while (*s >= '0' && *s <= '9') uid = uid * 10 + (uint32_t)(*s++ - '0');
    if (*s) return 0;
    s = f[3];
    if (!*s) return 0;
    while (*s >= '0' && *s <= '9') gid = gid * 10 + (uint32_t)(*s++ - '0');
    if (*s) return 0;
    out->pw_name = f[0];
    out->pw_passwd = f[1];
    out->pw_uid = uid;
    out->pw_gid = gid;
    out->pw_gecos = f[4];
    out->pw_dir = f[5];
    out->pw_shell = f[6];
    return 1;
}

static struct u_passwd* rt_pw_fallback(int by_uid, uint32_t uid, const char* name) {
    const char* def = 0;
    if ((by_uid && uid == 0) || (!by_uid && name && strcmp(name, "root") == 0))
        def = "root:x:0:0:root:/root:/bin/sh";
    else if ((by_uid && uid == 1000) || (!by_uid && name && strcmp(name, "lex") == 0))
        def = "lex:x:1000:1000:lex:/home/lex:/bin/sh";
    if (!def) return 0;
    size_t n = strlen(def);
    memcpy(rt_pw_line, def, n + 1);
    return rt_pw_parse(rt_pw_line, &rt_pw_res) ? &rt_pw_res : 0;
}

static struct u_passwd* rt_pw_scan(int by_uid, uint32_t uid, const char* name) {
    i64 fd = SYS(S_OPEN, "/etc/passwd", 0x80000, 0);
    if (fd < 0) return rt_pw_fallback(by_uid, uid, name);
    char buf[4096];
    size_t llen = 0;
    int skip = 0;
    for (;;) {
        i64 n = SYS(S_READ, fd, buf, sizeof buf);
        if (n <= 0) break;
        for (i64 i = 0; i < n; i++) {
            char c = buf[i];
            if (c == '\n') {
                if (!skip && llen > 0) {
                    if (rt_pw_line[llen - 1] == '\r') llen--;
                    rt_pw_line[llen] = 0;
                    if (rt_pw_line[0] != '#' && rt_pw_parse(rt_pw_line, &rt_pw_res)) {
                        if ((by_uid && rt_pw_res.pw_uid == uid) ||
                            (!by_uid && name && strcmp(rt_pw_res.pw_name, name) == 0)) {
                            SYS(S_CLOSE, fd, 0, 0);
                            return &rt_pw_res;
                        }
                    }
                }
                llen = 0;
                skip = 0;
            } else if (!skip) {
                if (llen + 1 < sizeof rt_pw_line) rt_pw_line[llen++] = c;
                else skip = 1;
            }
        }
    }
    if (!skip && llen > 0) {
        if (rt_pw_line[llen - 1] == '\r') llen--;
        rt_pw_line[llen] = 0;
        if (rt_pw_line[0] != '#' && rt_pw_parse(rt_pw_line, &rt_pw_res)) {
            if ((by_uid && rt_pw_res.pw_uid == uid) ||
                (!by_uid && name && strcmp(rt_pw_res.pw_name, name) == 0)) {
                SYS(S_CLOSE, fd, 0, 0);
                return &rt_pw_res;
            }
        }
    }
    SYS(S_CLOSE, fd, 0, 0);
    return 0;
}

void* getpwuid(uint32_t uid) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("the user database in a worker Cell (its parse state belongs to Cell 0)", "runtime");
#endif
    return rt_pw_scan(1, uid, 0);
}
void* getpwnam(const char* name) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("the user database in a worker Cell (its parse state belongs to Cell 0)", "runtime");
#endif
    return name ? rt_pw_scan(0, 0, name) : 0;
}

static int rt_pw_fd = -1;
static char rt_pw_ebuf[4096];
static i64 rt_pw_epos, rt_pw_elen;
static int rt_pw_fb_idx;

void endpwent(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("the user database in a worker Cell (its parse state belongs to Cell 0)", "runtime");
#endif
    if (rt_pw_fd >= 0) { SYS(S_CLOSE, rt_pw_fd, 0, 0); rt_pw_fd = -1; }
    rt_pw_epos = rt_pw_elen = 0;
    rt_pw_fb_idx = 0;
}
void setpwent(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("the user database in a worker Cell (its parse state belongs to Cell 0)", "runtime");
#endif
    endpwent();
    rt_pw_fd = (int)SYS(S_OPEN, "/etc/passwd", 0x80000, 0);
}
void* getpwent(void) {
#ifdef RT_CELLS
    rt_cell_refuse_worker("the user database in a worker Cell (its parse state belongs to Cell 0)", "runtime");
#endif
    if (rt_pw_fd < 0) {
        if (rt_pw_fb_idx == 0) {
            rt_pw_fd = (int)SYS(S_OPEN, "/etc/passwd", 0x80000, 0);
            if (rt_pw_fd < 0) { rt_pw_fb_idx = 1; return rt_pw_fallback(1, 0, 0); }
        } else if (rt_pw_fb_idx == 1) {
            rt_pw_fb_idx = 2; return rt_pw_fallback(1, 1000, 0);
        } else {
            return 0;
        }
    }
    for (;;) {
        size_t llen = 0;
        int got_any = 0, skip = 0;
        for (;;) {
            if (rt_pw_epos >= rt_pw_elen) {
                rt_pw_elen = SYS(S_READ, rt_pw_fd, rt_pw_ebuf, sizeof rt_pw_ebuf);
                rt_pw_epos = 0;
                if (rt_pw_elen <= 0) break;
            }
            char c = rt_pw_ebuf[rt_pw_epos++];
            got_any = 1;
            if (c == '\n') break;
            if (!skip) {
                if (llen + 1 < sizeof rt_pw_line) rt_pw_line[llen++] = c;
                else skip = 1;
            }
        }
        if (!got_any && llen == 0) return 0;
        if (!skip && llen > 0) {
            if (rt_pw_line[llen - 1] == '\r') llen--;
            rt_pw_line[llen] = 0;
            if (rt_pw_line[0] != '#' && rt_pw_parse(rt_pw_line, &rt_pw_res)) return &rt_pw_res;
        }
    }
}

/* ---- getifaddrs / freeifaddrs (AF_NETLINK NETLINK_ROUTE) */

struct u_ifaddrs {
    struct u_ifaddrs* ifa_next;
    char* ifa_name;
    unsigned int ifa_flags;
    void* ifa_addr;
    void* ifa_netmask;
    void* ifa_ifu;
    void* ifa_data;
};
_Static_assert(sizeof(struct u_ifaddrs) == 56, "linux ifaddrs size");

struct rt_nlhdr { uint32_t len; uint16_t type, flags; uint32_t seq, pid; };
struct rt_ifinfo { uint8_t fam, pad; uint16_t type; int32_t idx; uint32_t flags, change; };
struct rt_ifaddr { uint8_t fam, prefixlen, flags, scope; uint32_t idx; };
struct rt_rta { uint16_t len, type; };
struct rt_sin4 { uint16_t fam, port; uint8_t addr[4]; uint8_t zero[8]; };
struct rt_sin6 { uint16_t fam, port; uint32_t flow; uint8_t addr[16]; uint32_t scope; };

struct rt_ifnode {
    struct u_ifaddrs pub;
    union { struct rt_sin4 v4; struct rt_sin6 v6; } addr;
    union { struct rt_sin4 v4; struct rt_sin6 v6; } mask;
    char name[32];
};

static void rt_prefix_mask(uint8_t* dst, int nbytes, int prefix) {
    memset(dst, 0, (size_t)nbytes);
    for (int i = 0; i < nbytes && prefix > 0; i++) {
        int bits = prefix >= 8 ? 8 : prefix;
        dst[i] = (uint8_t)(0xffu << (8 - bits));
        prefix -= bits;
    }
}

void freeifaddrs(void* ifa) {
    struct u_ifaddrs* p = (struct u_ifaddrs*)ifa;
    while (p) {
        struct u_ifaddrs* nx = p->ifa_next;
        free(p);
        p = nx;
    }
}

struct rt_iflink { int idx; unsigned flags; char name[32]; };

/* Resolver temporaries also belong to the worker if it faults mid-lookup. */
#ifdef RT_CELLS
#define RT_RESOLVER_CLOSE(fd) rt_cell_fd_close(fd)
#else
#define RT_RESOLVER_CLOSE(fd) SYS(S_CLOSE, fd, 0, 0)
#endif

int getifaddrs(void** ifap) {
    *ifap = 0;
    int fd = (int)SYS(S_SOCKET, 16, 2 | 0x80000, 0);   /* AF_NETLINK, SOCK_DGRAM|SOCK_CLOEXEC, NETLINK_ROUTE */
    if (fd < 0) return 0;   /* non-netlink kernel: empty list cleanly */
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif

    struct rt_iflink* links = malloc(128 * sizeof *links);
    uint8_t* rbuf = malloc(16384);
    if (!links || !rbuf) {
        free(links);
        free(rbuf);
        RT_RESOLVER_CLOSE(fd);
        rt_errno = 12;
        return -1;
    }
    int nlinks = 0;

    /* Pass 1: RTM_GETLINK (18) to map ifindex -> name + flags */
    struct { struct rt_nlhdr nh; struct rt_ifinfo ifi; } lreq;
    memset(&lreq, 0, sizeof lreq);
    lreq.nh.len = sizeof lreq;
    lreq.nh.type = 18;           /* RTM_GETLINK */
    lreq.nh.flags = 1 | 768;     /* NLM_F_REQUEST | NLM_F_DUMP */
    lreq.nh.seq = 1;
    if (sys6(S_SENDTO, fd, (i64)&lreq, sizeof lreq, 0, 0, 0) > 0) {
        int done = 0;
        while (!done) {
            i64 n = sys6(S_RECVFROM, fd, (i64)rbuf, 16384, 0, 0, 0);
            if (n <= 0) break;
            size_t off = 0;
            while (off + sizeof(struct rt_nlhdr) <= (size_t)n) {
                struct rt_nlhdr* nh = (struct rt_nlhdr*)(rbuf + off);
                if (nh->len < sizeof(struct rt_nlhdr) || off + nh->len > (size_t)n) { done = 1; break; }
                if (nh->type == 3 || nh->type == 2) { done = 1; break; }   /* NLMSG_DONE / ERROR */
                if (nh->type == 16 && nh->len >= sizeof(struct rt_nlhdr) + sizeof(struct rt_ifinfo) && nlinks < 128) {
                    struct rt_ifinfo* ifi = (struct rt_ifinfo*)(rbuf + off + sizeof(struct rt_nlhdr));
                    size_t aoff = off + sizeof(struct rt_nlhdr) + sizeof(struct rt_ifinfo);
                    size_t aend = off + nh->len;
                    links[nlinks].idx = ifi->idx;
                    links[nlinks].flags = ifi->flags;
                    links[nlinks].name[0] = 0;
                    while (aoff + 4 <= aend) {
                        struct rt_rta* rta = (struct rt_rta*)(rbuf + aoff);
                        if (rta->len < 4 || aoff + rta->len > aend) break;
                        if (rta->type == 3) {   /* IFLA_IFNAME */
                            size_t sl = rta->len - 4;
                            if (sl >= sizeof links[nlinks].name) sl = sizeof links[nlinks].name - 1;
                            memcpy(links[nlinks].name, rbuf + aoff + 4, sl);
                            links[nlinks].name[sl] = 0;
                        }
                        aoff += (rta->len + 3u) & ~3u;
                    }
                    nlinks++;
                }
                off += (nh->len + 3u) & ~3u;
            }
        }
    }

    /* Pass 2: RTM_GETADDR (22) */
    struct { struct rt_nlhdr nh; struct rt_ifaddr ifa; } areq;
    memset(&areq, 0, sizeof areq);
    areq.nh.len = sizeof areq;
    areq.nh.type = 22;           /* RTM_GETADDR */
    areq.nh.flags = 1 | 768;
    areq.nh.seq = 2;
    struct u_ifaddrs* head = 0;
    struct u_ifaddrs** tail = &head;
    if (sys6(S_SENDTO, fd, (i64)&areq, sizeof areq, 0, 0, 0) > 0) {
        int done = 0;
        while (!done) {
            i64 n = sys6(S_RECVFROM, fd, (i64)rbuf, 16384, 0, 0, 0);
            if (n <= 0) break;
            size_t off = 0;
            while (off + sizeof(struct rt_nlhdr) <= (size_t)n) {
                struct rt_nlhdr* nh = (struct rt_nlhdr*)(rbuf + off);
                if (nh->len < sizeof(struct rt_nlhdr) || off + nh->len > (size_t)n) { done = 1; break; }
                if (nh->type == 3 || nh->type == 2) { done = 1; break; }
                if (nh->type == 20 && nh->len >= sizeof(struct rt_nlhdr) + sizeof(struct rt_ifaddr)) {
                    struct rt_ifaddr* ia = (struct rt_ifaddr*)(rbuf + off + sizeof(struct rt_nlhdr));
                    if (ia->fam == 2 || ia->fam == 10) {
                        size_t aoff = off + sizeof(struct rt_nlhdr) + sizeof(struct rt_ifaddr);
                        size_t aend = off + nh->len;
                        const uint8_t* addrp = 0;
                        const uint8_t* localp = 0;
                        const char* labelp = 0;
                        size_t labellen = 0;
                        size_t want = ia->fam == 2 ? 4 : 16;
                        while (aoff + 4 <= aend) {
                            struct rt_rta* rta = (struct rt_rta*)(rbuf + aoff);
                            if (rta->len < 4 || aoff + rta->len > aend) break;
                            size_t plen = rta->len - 4;
                            if (rta->type == 2 && plen >= want) localp = rbuf + aoff + 4;
                            else if (rta->type == 1 && plen >= want) addrp = rbuf + aoff + 4;
                            else if (rta->type == 3 && plen > 0) { labelp = (const char*)(rbuf + aoff + 4); labellen = plen; }
                            aoff += (rta->len + 3u) & ~3u;
                        }
                        const uint8_t* use = localp ? localp : addrp;
                        if (use) {
                            struct rt_ifnode* nd = malloc(sizeof *nd);
                            if (nd) {
                                memset(nd, 0, sizeof *nd);
                                unsigned flags = 0;
                                if (labelp) {
                                    size_t sl = labellen < sizeof nd->name ? labellen : sizeof nd->name - 1;
                                    memcpy(nd->name, labelp, sl);
                                    nd->name[sl] = 0;
                                }
                                for (int k = 0; k < nlinks; k++) {
                                    if (links[k].idx == (int)ia->idx) {
                                        flags = links[k].flags;
                                        if (!nd->name[0]) memcpy(nd->name, links[k].name, sizeof nd->name);
                                        break;
                                    }
                                }
                                nd->pub.ifa_name = nd->name;
                                nd->pub.ifa_flags = flags;
                                if (ia->fam == 2) {
                                    nd->addr.v4.fam = 2;
                                    memcpy(nd->addr.v4.addr, use, 4);
                                    nd->mask.v4.fam = 2;
                                    rt_prefix_mask(nd->mask.v4.addr, 4, ia->prefixlen);
                                } else {
                                    nd->addr.v6.fam = 10;
                                    memcpy(nd->addr.v6.addr, use, 16);
                                    nd->mask.v6.fam = 10;
                                    rt_prefix_mask(nd->mask.v6.addr, 16, ia->prefixlen);
                                }
                                nd->pub.ifa_addr = &nd->addr;
                                nd->pub.ifa_netmask = &nd->mask;
                                *tail = &nd->pub;
                                tail = &nd->pub.ifa_next;
                            }
                        }
                    }
                }
                off += (nh->len + 3u) & ~3u;
            }
        }
    }
    free(links);
    free(rbuf);
    RT_RESOLVER_CLOSE(fd);
    *ifap = head;
    return 0;
}

/* ---- getaddrinfo / freeaddrinfo (IPv4/IPv6 literals, /etc/hosts, UDP DNS via /etc/resolv.conf) */

struct u_addrinfo {
    int ai_flags;
    int ai_family;
    int ai_socktype;
    int ai_protocol;
    uint32_t ai_addrlen;
    void* ai_addr;
    char* ai_canonname;
    struct u_addrinfo* ai_next;
};
_Static_assert(sizeof(struct u_addrinfo) == 48, "linux addrinfo size");

struct rt_ainode {
    struct u_addrinfo pub;
    union { struct rt_sin4 v4; struct rt_sin6 v6; } sa;
};

static int rt_parse_ipv4(const char* s, uint8_t out[4]) {
    if (!s || !*s) return 0;
    for (int i = 0; i < 4; i++) {
        if (*s < '0' || *s > '9') return 0;
        unsigned v = 0;
        int d = 0;
        while (*s >= '0' && *s <= '9') {
            v = v * 10 + (unsigned)(*s++ - '0');
            if (++d > 3 || v > 255) return 0;
        }
        out[i] = (uint8_t)v;
        if (i < 3) { if (*s != '.') return 0; s++; }
    }
    return *s == 0;
}

static int rt_hex_val(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int rt_parse_ipv6(const char* s, uint8_t out[16]) {
    if (!s || !*s) return 0;
    uint16_t hi[8], lo[8];
    int nhi = 0, nlo = 0, dbl = 0;
    if (s[0] == ':' && s[1] == ':') { dbl = 1; s += 2; }
    while (*s && *s != '%') {
        if (!dbl && *s == ':') return 0;
        /* embedded IPv4 tail */
        uint8_t v4[4];
        if (strchr(s, '.') && rt_parse_ipv4(s, v4)) {
            uint16_t w0 = (uint16_t)((v4[0] << 8) | v4[1]);
            uint16_t w1 = (uint16_t)((v4[2] << 8) | v4[3]);
            if (dbl) { if (nhi + nlo + 2 > 8) return 0; lo[nlo++] = w0; lo[nlo++] = w1; }
            else { if (nhi + 2 > 8) return 0; hi[nhi++] = w0; hi[nhi++] = w1; }
            while (*s) s++;
            break;
        }
        unsigned val = 0;
        int d = 0;
        while (*s) {
            int h = rt_hex_val(*s);
            if (h < 0) break;
            val = (val << 4) | (unsigned)h;
            if (++d > 4) return 0;
            s++;
        }
        if (d == 0) return 0;
        if (dbl) { if (nhi + nlo >= 8) return 0; lo[nlo++] = (uint16_t)val; }
        else { if (nhi >= 8) return 0; hi[nhi++] = (uint16_t)val; }
        if (*s == 0 || *s == '%') break;
        if (*s != ':') return 0;
        s++;
        if (*s == ':') {
            if (dbl) return 0;
            dbl = 1;
            s++;
            if (*s == 0 || *s == '%') break;
        } else if (*s == 0 || *s == '%') {
            return 0;
        }
    }
    if (!dbl && nhi != 8) return 0;
    if (dbl && nhi + nlo >= 8) return 0;
    memset(out, 0, 16);
    for (int i = 0; i < nhi; i++) { out[2 * i] = (uint8_t)(hi[i] >> 8); out[2 * i + 1] = (uint8_t)hi[i]; }
    int start = 8 - nlo;
    for (int i = 0; i < nlo; i++) { out[2 * (start + i)] = (uint8_t)(lo[i] >> 8); out[2 * (start + i) + 1] = (uint8_t)lo[i]; }
    return 1;
}

static int rt_str_ieq(const char* a, const char* b) {
    while (*a && *b) {
        char ca = *a++, cb = *b++;
        if (ca >= 'A' && ca <= 'Z') ca = (char)(ca + 32);
        if (cb >= 'A' && cb <= 'Z') cb = (char)(cb + 32);
        if (ca != cb) return 0;
    }
    return *a == 0 && *b == 0;
}

static int rt_ai_push(struct u_addrinfo*** tail, int fam, int socktype, int proto, uint16_t port, const uint8_t* addr) {
    struct rt_ainode* nd = malloc(sizeof *nd);
    if (!nd) return -10;   /* EAI_MEMORY */
    memset(nd, 0, sizeof *nd);
    nd->pub.ai_family = fam;
    nd->pub.ai_socktype = socktype ? socktype : 1;
    nd->pub.ai_protocol = proto ? proto : (nd->pub.ai_socktype == 2 ? 17 : 6);
    uint16_t nport = (uint16_t)((port >> 8) | (port << 8));
    if (fam == 2) {
        nd->pub.ai_addrlen = sizeof(struct rt_sin4);
        nd->sa.v4.fam = 2;
        nd->sa.v4.port = nport;
        memcpy(nd->sa.v4.addr, addr, 4);
    } else {
        nd->pub.ai_addrlen = sizeof(struct rt_sin6);
        nd->sa.v6.fam = 10;
        nd->sa.v6.port = nport;
        memcpy(nd->sa.v6.addr, addr, 16);
    }
    nd->pub.ai_addr = &nd->sa;
    **tail = &nd->pub;
    *tail = &nd->pub.ai_next;
    return 0;
}

static int rt_parse_service(const char* svc, uint16_t* out_port) {
    if (!svc || !*svc) { *out_port = 0; return 1; }
    if (*svc >= '0' && *svc <= '9') {
        unsigned v = 0;
        const char* p = svc;
        while (*p >= '0' && *p <= '9') { v = v * 10 + (unsigned)(*p++ - '0'); if (v > 65535) return 0; }
        if (*p == 0) { *out_port = (uint16_t)v; return 1; }
        return 0;
    }
    if (rt_str_ieq(svc, "http")) { *out_port = 80; return 1; }
    if (rt_str_ieq(svc, "https")) { *out_port = 443; return 1; }
    if (rt_str_ieq(svc, "postgresql") || rt_str_ieq(svc, "postgres")) { *out_port = 5432; return 1; }
    if (rt_str_ieq(svc, "domain")) { *out_port = 53; return 1; }
    if (rt_str_ieq(svc, "ssh")) { *out_port = 22; return 1; }
    return 0;
}

static int rt_dns_query(const uint8_t ns4[4], const char* host, uint16_t qtype,
                        int want_fam, int socktype, int proto, uint16_t port,
                        struct u_addrinfo*** tail) {
    uint8_t pkt[512];
    memset(pkt, 0, sizeof pkt);
    uint16_t id = 0;
    if (SYS(S_GETRANDOM, &id, 2, 0) != 2)
        id = (uint16_t)((uintptr_t)&pkt ^ (uintptr_t)host ^ qtype);
    pkt[0] = (uint8_t)(id >> 8); pkt[1] = (uint8_t)id;
    pkt[2] = 0x01; pkt[3] = 0x00;   /* RD=1 */
    pkt[5] = 1;                     /* QDCOUNT=1 */
    size_t pos = 12;
    const char* p = host;
    while (*p) {
        const char* dot = strchr(p, '.');
        size_t ll = dot ? (size_t)(dot - p) : strlen(p);
        if (ll == 0 || ll > 63 || pos + 1 + ll + 5 >= sizeof pkt) return 0;
        pkt[pos++] = (uint8_t)ll;
        memcpy(pkt + pos, p, ll);
        pos += ll;
        if (!dot) break;
        p = dot + 1;
    }
    pkt[pos++] = 0;
    pkt[pos++] = (uint8_t)(qtype >> 8); pkt[pos++] = (uint8_t)qtype;
    pkt[pos++] = 0; pkt[pos++] = 1;   /* IN */

    int fd = (int)SYS(S_SOCKET, 2, 2 | 0x80000, 17);
    if (fd < 0) return 0;
#ifdef RT_CELLS
    rt_cell_fd_mark(fd);
#endif
    struct rt_sin4 dst;
    memset(&dst, 0, sizeof dst);
    dst.fam = 2;
    dst.port = (uint16_t)((53 >> 8) | (53 << 8));
    memcpy(dst.addr, ns4, 4);
    int found = 0;
    if (SYS(S_CONNECT, fd, &dst, sizeof dst) == 0 && SYS(S_WRITE, fd, pkt, pos) == (i64)pos) {
        struct { int fd; short events, revents; } pfd = {fd, 1, 0};
        if (SYS(S_POLL, &pfd, 1, 2000) > 0 && (pfd.revents & 1)) {
            uint8_t resp[512];
            i64 rn = SYS(S_READ, fd, resp, sizeof resp);
            if (rn >= 12 && resp[0] == pkt[0] && resp[1] == pkt[1] &&
                (resp[2] & 0x80) != 0 && (resp[3] & 0x0f) == 0) {
                int qd = (resp[4] << 8) | resp[5];
                int an = (resp[6] << 8) | resp[7];
                size_t r = 12;
                for (int q = 0; q < qd && r < (size_t)rn; q++) {
                    while (r < (size_t)rn && resp[r] != 0) {
                        if ((resp[r] & 0xc0) == 0xc0) { r += 2; goto qskip; }
                        r += 1 + resp[r];
                    }
                    if (r < (size_t)rn) r++;
                qskip:
                    r += 4;
                }
                for (int a = 0; a < an && r + 12 <= (size_t)rn; a++) {
                    while (r < (size_t)rn && resp[r] != 0) {
                        if ((resp[r] & 0xc0) == 0xc0) { r += 2; goto askip; }
                        r += 1 + resp[r];
                    }
                    if (r < (size_t)rn) r++;
                askip:
                    if (r + 10 > (size_t)rn) break;
                    uint16_t rtype = (uint16_t)((resp[r] << 8) | resp[r + 1]);
                    uint16_t rdlen = (uint16_t)((resp[r + 8] << 8) | resp[r + 9]);
                    r += 10;
                    if (r + rdlen > (size_t)rn) break;
                    if (rtype == 1 && rdlen == 4 && (want_fam == 0 || want_fam == 2)) {
                        if (rt_ai_push(tail, 2, socktype, proto, port, resp + r) == 0) found++;
                    } else if (rtype == 28 && rdlen == 16 && (want_fam == 0 || want_fam == 10)) {
                        if (rt_ai_push(tail, 10, socktype, proto, port, resp + r) == 0) found++;
                    }
                    r += rdlen;
                }
            }
        }
    }
    RT_RESOLVER_CLOSE(fd);
    return found;
}

static int rt_hosts_line(char* line, const char* node, int fam, int socktype, int proto,
                         uint16_t port, struct u_addrinfo*** tail) {
    char* hash = strchr(line, '#');
    if (hash) *hash = 0;
    char* p = line;
    while (*p == ' ' || *p == '\t' || *p == '\r') p++;
    char* addr_tok = p;
    while (*p && *p != ' ' && *p != '\t' && *p != '\r') p++;
    if (!*p) return 0;
    *p++ = 0;
    int matched = 0;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\r') p++;
        if (!*p) break;
        char* tok = p;
        while (*p && *p != ' ' && *p != '\t' && *p != '\r') p++;
        char saved = *p;
        *p = 0;
        if (rt_str_ieq(tok, node)) matched = 1;
        *p = saved;
    }
    if (!matched) return 0;
    uint8_t ip4[4], ip6[16];
    if ((fam == 0 || fam == 2) && rt_parse_ipv4(addr_tok, ip4)) {
        return rt_ai_push(tail, 2, socktype, proto, port, ip4);
    }
    if ((fam == 0 || fam == 10) && rt_parse_ipv6(addr_tok, ip6)) {
        return rt_ai_push(tail, 10, socktype, proto, port, ip6);
    }
    return 0;
}

void freeaddrinfo(void* res) {
    struct u_addrinfo* p = (struct u_addrinfo*)res;
    while (p) {
        struct u_addrinfo* nx = p->ai_next;
        free(p);
        p = nx;
    }
}

int getaddrinfo(const char* node, const char* service, const void* hints_p, void** res_out) {
    *res_out = 0;
    const struct u_addrinfo* h = (const struct u_addrinfo*)hints_p;
    int fam = h ? h->ai_family : 0;
    int socktype = h ? h->ai_socktype : 0;
    int proto = h ? h->ai_protocol : 0;
    int flags = h ? h->ai_flags : 0;
    if (fam != 0 && fam != 2 && fam != 10) return -6;   /* EAI_FAMILY */

    uint16_t port = 0;
    if (!rt_parse_service(service, &port)) return -8;   /* EAI_SERVICE */

    struct u_addrinfo* head = 0;
    struct u_addrinfo** tail = &head;

    if (!node || !*node) {
        uint8_t ip4[4] = {127, 0, 0, 1};
        uint8_t ip6[16] = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1};
        if (flags & 1) { ip4[0] = ip4[3] = 0; ip6[15] = 0; }   /* AI_PASSIVE */
        if (fam == 0 || fam == 2) { int e = rt_ai_push(&tail, 2, socktype, proto, port, ip4); if (e) { freeaddrinfo(head); return e; } }
        if (fam == 0 || fam == 10) { int e = rt_ai_push(&tail, 10, socktype, proto, port, ip6); if (e) { freeaddrinfo(head); return e; } }
        *res_out = head;
        return 0;
    }

    uint8_t ip4[4], ip6[16];
    if (rt_parse_ipv4(node, ip4)) {
        if (fam == 10) return -2;
        int e = rt_ai_push(&tail, 2, socktype, proto, port, ip4);
        if (e) return e;
        *res_out = head;
        return 0;
    }
    if (rt_parse_ipv6(node, ip6)) {
        if (fam == 2) return -2;
        int e = rt_ai_push(&tail, 10, socktype, proto, port, ip6);
        if (e) return e;
        *res_out = head;
        return 0;
    }
    if (flags & 4) return -2;   /* AI_NUMERICHOST */

    /* Scan /etc/hosts */
    i64 hfd = SYS(S_OPEN, "/etc/hosts", 0x80000, 0);
    if (hfd >= 0) {
#ifdef RT_CELLS
        rt_cell_fd_mark(hfd);
#endif
        char hbuf[4096], line[1024];
        size_t llen = 0;
        int skip = 0;
        for (;;) {
            i64 n = SYS(S_READ, hfd, hbuf, sizeof hbuf);
            if (n <= 0) break;
            for (i64 i = 0; i < n; i++) {
                char c = hbuf[i];
                if (c == '\n') {
                    if (!skip && llen > 0) {
                        if (line[llen - 1] == '\r') llen--;
                        line[llen] = 0;
                        int e = rt_hosts_line(line, node, fam, socktype, proto, port, &tail);
                        if (e) { RT_RESOLVER_CLOSE(hfd); freeaddrinfo(head); return e; }
                    }
                    llen = 0;
                    skip = 0;
                } else if (!skip) {
                    if (llen + 1 < sizeof line) line[llen++] = c;
                    else skip = 1;
                }
            }
        }
        if (!skip && llen > 0) {
            if (line[llen - 1] == '\r') llen--;
            line[llen] = 0;
            int e = rt_hosts_line(line, node, fam, socktype, proto, port, &tail);
            if (e) { RT_RESOLVER_CLOSE(hfd); freeaddrinfo(head); return e; }
        }
        RT_RESOLVER_CLOSE(hfd);
    }

    if (!head) {
        int is_local = rt_str_ieq(node, "localhost");
        if (!is_local) {
            struct { char sysname[65], nodename[65], release[65], version[65], machine[65], domainname[65]; } un;
            if (SYS(S_UNAME, &un, 0, 0) == 0 && un.nodename[0] && rt_str_ieq(node, un.nodename)) is_local = 1;
        }
        if (is_local) {
            uint8_t lo4[4] = {127, 0, 0, 1};
            uint8_t lo6[16] = {0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1};
            if (fam == 0 || fam == 2) rt_ai_push(&tail, 2, socktype, proto, port, lo4);
            if (fam == 0 || fam == 10) rt_ai_push(&tail, 10, socktype, proto, port, lo6);
        }
    }

    /* UDP DNS via /etc/resolv.conf */
    if (!head) {
        i64 rfd = SYS(S_OPEN, "/etc/resolv.conf", 0x80000, 0);
        if (rfd >= 0) {
#ifdef RT_CELLS
            rt_cell_fd_mark(rfd);
#endif
            char rbuf[2048];
            i64 rn = SYS(S_READ, rfd, rbuf, sizeof rbuf - 1);
            RT_RESOLVER_CLOSE(rfd);
            if (rn > 0) {
                rbuf[rn] = 0;
                char* p = rbuf;
                while (*p && !head) {
                    char* nl = strchr(p, '\n');
                    if (nl) *nl = 0;
                    while (*p == ' ' || *p == '\t') p++;
                    if (strncmp(p, "nameserver", 10) == 0 && (p[10] == ' ' || p[10] == '\t')) {
                        char* ns = p + 10;
                        while (*ns == ' ' || *ns == '\t') ns++;
                        char* e = ns;
                        while (*e && *e != ' ' && *e != '\t' && *e != '\r' && *e != '#') e++;
                        *e = 0;
                        uint8_t ns4[4];
                        if (rt_parse_ipv4(ns, ns4)) {
                            if (fam == 0 || fam == 2) rt_dns_query(ns4, node, 1, fam, socktype, proto, port, &tail);
                            if (fam == 0 || fam == 10) rt_dns_query(ns4, node, 28, fam, socktype, proto, port, &tail);
                        }
                    }
                    if (!nl) break;
                    p = nl + 1;
                }
            }
        }
    }

    if (!head) return -2;   /* EAI_NONAME */
    *res_out = head;
    return 0;
}

#undef RT_RESOLVER_CLOSE
#ifdef RT_CELLS
#include "cell_ring.inc"
#include "cell_wake.inc"
#include "cell_worker.inc"

/* No arena pointer escapes the library. The calling task owns the handle
   throughout these non-parking operations; neither lookup retains a lock. */
void lxllib_arena_fill(int64_t h, int64_t byte) {
    void* p = lxllib_arena_data(h);
    if (p) memset(p, (int)byte, (size_t)lxllib_arena_len(h));
}
uint32_t lxllib_arena_crc32c(int64_t h) {
    void* p = lxllib_arena_data(h);
    return p ? lxllib_hash_crc32c(p, lxllib_arena_len(h), 0) : 0;
}
int64_t lxllib_arena_address(int64_t h) {
    return (int64_t)(uintptr_t)lxllib_arena_data(h);
}
#endif
