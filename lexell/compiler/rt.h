/* The lxl runtime, included at the top of every generated C file. */
/* No MMX registers, for the whole file (so before the includes: a function the headers define
   must not need a feature the code that inlines it lacks). With -msse4.1 (or -march=x86-64-v2),
   gcc 13 at -O2 can build a 128-bit value (a Decimal's coefficient, a u128) in an SSE register
   by `movq mem, %mm0; movq2dq %mm0, %xmm; pinsrq`: an MMX instruction with no EMMS after it.
   That leaves every x87 register in use, so the next x87 push, in C code the program calls,
   overflows the stack and gives NaN: SQLite (which uses long double to parse "1.50") then
   stored NULL for 1.50 in a NUMERIC column (tests/compiler/unit/x87_clean_sqlite.lxl). The C is
   valid; the instruction choice breaks the ABI's rule that the x87 unit is free at calls.
   Without MMX gcc uses movq/movhps-style SSE moves; nothing in Lexell uses MMX. */
#if defined(__GNUC__) && !defined(__clang__) && defined(__x86_64__)
#pragma GCC target("no-mmx")
#endif
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <sys/resource.h>
#include <dirent.h>
#include <sys/stat.h>
#include <sys/ioctl.h>
#include <time.h>
#include <sys/mman.h>
#include <sys/epoll.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <stddef.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <sys/eventfd.h>
#include <sys/signalfd.h>
#include <sys/wait.h>
#include <sys/prctl.h>
#include <sys/auxv.h>
#include <sys/random.h>
#include <sys/syscall.h>
#if defined(__SANITIZE_ADDRESS__)
#include <sanitizer/common_interface_defs.h>
#include <sanitizer/asan_interface.h>
#include <sanitizer/lsan_interface.h>
#endif

typedef struct { char* p; uint32_t len, cap; } lxl_str;
#define RT_SP(s) ((const char*)(s).p)
typedef struct { void* data; int64_t len, cap; } lxl_arr;
typedef struct { void* data; int64_t len; } lxl_slice;
typedef struct { void* fn; void* env; } lxl_clo;     // a closure: code and environment
typedef __int128 i128;
typedef unsigned __int128 u128;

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
#ifndef SYS_pkey_alloc
#define SYS_pkey_alloc 330
#endif
#ifndef SYS_pkey_free
#define SYS_pkey_free 331
#endif

/* The read-only capability mask, initialised once in rt_hw_init (called from rt_init after
   rt_cpu_check) before any user code runs; bits 16..63 always read zero. */
uint64_t rt_hw_caps;
uint64_t lxllib_hw_caps(void) { return rt_hw_caps; }

static int64_t rt_live;             /* live objects, counted only when rt_check */
static bool rt_check;               /* LXL_CHECK=1: a leak at exit stops the program (exit 5) */
static int rt_argc;
static char** rt_argv;
static char rt_obuf[1 << 16];
static size_t rt_olen;
/* Set as the program ends (main returned, exit, a trap): output from then on, by a callback C
   calls at exit (SPEC 12), is written at once, since nothing flushes the buffer later. */
static bool rt_ended;

static int rt_oerr;                 /* the first failed write of rt_obuf (lxllib_flush_out) */
static void rt_flush(void) {
    size_t off = 0;
    while (off < rt_olen) {
        ssize_t n = write(1, rt_obuf + off, rt_olen - off);
        if (n <= 0) { if (!rt_oerr) rt_oerr = n < 0 ? errno : EIO; break; }
        off += (size_t)n;
    }
    rt_olen = 0;
}

__attribute__((noreturn)) static void rt_trap(int code, const char* msg, const char* where) {
    rt_flush();
    rt_ended = true;
    fprintf(stderr, "Lexell: %s at %s\n", msg, where);
    exit(code);
}
/* A trap about a Shared.with that is open: "Lexell: <msg> (the with at <with>) at <where>". */
__attribute__((noreturn)) static void rt_trap_with(int code, const char* msg, const char* with, const char* where) {
    rt_flush();
    rt_ended = true;
    fprintf(stderr, "Lexell: %s (the with at %s) at %s\n", msg, with, where);
    exit(code);
}

/* Not zeroed: every caller stores each byte it later reads (all the fields of a record or of the
   variant built, every array element, a str's bytes and its NUL). */
static void* rt_alloc(size_t n) {
    void* p = malloc(n ? n : 1);
    if (!p) rt_trap(2, "out of memory", "runtime");
    if (rt_check) rt_live++;
    return p;
}
static void rt_free(void* p) { free(p); if (rt_check) rt_live--; }

/* Drop actions: drop glue pushes the parts of a value instead of recursing (SPEC 9.4). */
typedef void (*rt_dfn)(void*);
typedef struct { rt_dfn f; void* p; } rt_dact;
static rt_dact* rt_ds;
static int64_t rt_dn, rt_dcap;
static void rt_dpush(rt_dfn f, void* p) {
    if (rt_dn == rt_dcap) {
        rt_dcap = rt_dcap ? rt_dcap * 2 : 256;
        rt_ds = realloc(rt_ds, (size_t)rt_dcap * sizeof *rt_ds);
        if (!rt_ds) rt_trap(2, "out of memory", "runtime");
    }
    rt_ds[rt_dn].f = f; rt_ds[rt_dn++].p = p;
}
static void rt_drun(rt_dfn f, void* p) {
    int64_t base = rt_dn;
    f(p);
    while (rt_dn > base) { rt_dact a = rt_ds[--rt_dn]; a.f(a.p); }
}
static void rt_free_act(void* p) { rt_free(p); }
/* A drop method's own values, dropped as it returns, go onto the worklist (in a heap copy) to be
   dropped right after it, so that a method that detaches a child does not recurse (SPEC 9.4). */
static void rt_ddefer(rt_dfn f, void* p, size_t n) {
    void* q = rt_alloc(n);
    memcpy(q, p, n);
    rt_dpush(rt_free_act, q);
    rt_dpush(f, q);
}

/* Per-Cell local slots (lib/percell.lxl): one process-wide table in the C backend. */
#define RT_LOCAL_N 128
static void* rt_local_p[RT_LOCAL_N];
static rt_dfn rt_local_d[RT_LOCAL_N];
static int64_t rt_local_i[RT_LOCAL_N];
void* lxllib_local_get(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return 0;
    return rt_local_p[key];
}
void lxllib_local_set(int64_t key, void* p, rt_dfn drop) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_p[key] = p; rt_local_d[key] = drop;
}
void lxllib_local_clear(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_p[key] = 0; rt_local_d[key] = 0;
}
int64_t lxllib_local_iget(int64_t key) {
    if (key < 0 || key >= RT_LOCAL_N) return 0;
    return rt_local_i[key];
}
void lxllib_local_iset(int64_t key, int64_t v) {
    if (key < 0 || key >= RT_LOCAL_N) return;
    rt_local_i[key] = v;
}
void lxllib_fd_track(int64_t fd) { (void)fd; }
int64_t lxllib_self_mem_kib(void) { return 0; }
static void rt_local_drop_all(void) {
    for (int pass = 0; pass < 4; pass++) {
        int any = 0;
        for (int i = 0; i < RT_LOCAL_N; i++) {
            void* p = rt_local_p[i]; rt_dfn d = rt_local_d[i];
            rt_local_p[i] = 0; rt_local_d[i] = 0;
            if (p && d) { any = 1; rt_drun(d, p); }
        }
        if (!any) break;
    }
}

/* Tasks (lib/task.lxl, design/concurrency.md stage C1a): stackful coroutines on one thread. A
   task runs on its own mmap'd stack (RT_STACK bytes) with a guard page (RT_GUARD) below it; the
   root task is main's stack. The functions are at the end of this file. */
#define RT_STACK (256 * 1024)
#define RT_GUARD 4096
typedef struct rt_task rt_task;
typedef struct rt_scope rt_scope;
struct rt_scope {
    rt_task* owner;                 /* the task that opened it (and closes it) */
    rt_scope* outer;                /* the owner's scope opened before it */
    rt_task *tasks, *last;          /* its unfinished tasks, in start order */
    int64_t live;                   /* how many */
    bool closing;                   /* the owner is parked until live is 0 */
};
enum { RT_RUN, RT_PARKED, RT_DONE };
struct rt_task {
    void* sp;                       /* the saved stack pointer while switched out */
    char* stk;                      /* the stack's mapping, guard page first; 0 for the root and promises */
    void* (*run)(void*);            /* the entry (a callback of lib/task) and its argument box */
    void* job;
    void* res;                      /* the result box once done, until taken or dropped */
    void (*resdrop)(void*);         /* drops a result box */
    rt_task* waiter;                /* the task parked waiting for this one */
    rt_task* next;                  /* the run queue */
    rt_scope* scope;                /* while unfinished: its scope, and its links in the scope's list */
    rt_task *snext, *sprev;
    rt_scope* scopes;               /* the innermost scope this task has open */
    int state, refs;                /* refs: the future, the promise, and the running task itself */
    bool cancelled, cancellable, promise, abandoned, forgotten;
    bool rcancel;                   /* cancelled only by a signal's cancellation region (task.cancellable) */
    const char* pw;                 /* while parked: where (the user's call, "file:line") */
    int why;                        /* why it was woken: RT_WOK, or RT_WTIMEOUT by its timer */
    int64_t deadline;               /* task.within's deadline (monotonic ns), or RT_NEVER */
    int64_t wake_at, hidx;          /* while parked with a timer: when, and its heap index + 1 */
    uint64_t tseq;                  /* the order of timers with one wake_at */
    int64_t hup_chk_fd;             /* 1-based fd awaiting lazy POLLRDHUP check before park/yield */
    int shdrop;                     /* inside a Shared value's drop: more go onto the worklist */
    rt_dact* ds;                    /* its drop-action stack and C string copies while switched out */
    int64_t dn, dcap;
    char** ctmp;
    int64_t nctmp, cctmp;
#if defined(__SANITIZE_ADDRESS__)
    void* fake;                     /* ASan's fake stack while switched out, and the stack's bounds */
    const void* sbot;
    size_t ssz;
#endif
};
#define RT_NEVER INT64_MAX
static rt_task rt_root = {.refs = 1, .deadline = RT_NEVER};
static rt_task* rt_cur = &rt_root;

/* Stack overflow (SPEC 14, exit 4): a SIGSEGV near the stack, or in the guard page of the running
   task's stack, caught on an alternate stack. */
static char* rt_stack_top;
static size_t rt_stack_max;
static pthread_t rt_main_thr;       /* a fault on a helper thread (C code, stage C1c) is not ours */
static pid_t rt_loop_pid;                  /* the process the event loop's kernel objects belong to */
static void rt_segv(int sig, siginfo_t* si, void* uc) {
    char* a = si->si_addr;
    (void)uc;
    /* Large frames, especially under ASan, can jump several MiB past the stack limit. */
    if (pthread_equal(pthread_self(), rt_main_thr) &&
        ((a <= rt_stack_top && (size_t)(rt_stack_top - a) <= rt_stack_max + (16 << 20)) ||
         (rt_cur->stk && a >= rt_cur->stk && a < rt_cur->stk + RT_GUARD))) {
        static const char m[] = "Lexell: stack overflow\n";
        rt_flush();
        if (write(2, m, sizeof m - 1)) {}
        _exit(4);
    }
    signal(sig, SIG_DFL);           /* any other fault: the default action when it repeats */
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
    (void)!write(2, m1, sizeof m1 - 1); (void)!write(2, miss, n); (void)!write(2, m2, sizeof m2 - 1);
    _exit(16);
}

/* ---- hardware capabilities (design/hw-accel.md 1) ----
   Mirrors native/rt.c: CPUID (and XCR0 for AVX-512) plus live probes (pkey_alloc/pkey_free for
   MPK; a timed 100-cycle C0 wait under a temporary SIGILL handler for MWAITX/WAITPKG, disabled
   on #UD or when elapsed RDTSC exceeds 1,500 cycles).  LXL_CPU is parsed before probing; v3 or
   x86-64-v3 clears optional bits 0..14 and keeps HW_BASE_V3, no-<feature> clears one bit and
   skips its live probe, unknown tokens are ignored, and LXL_MWAIT=0 clears MWAITX/WAITPKG. */
#define RT_MWAIT_PROBE_CYCLES 100u
#define RT_MWAIT_PROBE_MAX_CYCLES 1500u
enum { RT_MWAIT_OFF = 0, RT_MWAIT_AMD = 1, RT_MWAIT_INTEL = 2 };

#if defined(__linux__) && defined(__x86_64__)
static volatile uint64_t rt_mwait_recover_rip;
static volatile int rt_mwait_sigill;

static void rt_mwait_sigill_handler(int sig, siginfo_t* si, void* uc) {
    (void)sig; (void)si;
    rt_mwait_sigill = 1;
    *(uint64_t*)((char*)uc + 168) = rt_mwait_recover_rip;   /* saved RIP (x86-64 Linux ucontext) */
}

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

static int rt_mwait_selftest(int kind) {
    struct sigaction sa, old;
    memset(&sa, 0, sizeof sa);
    sa.sa_sigaction = rt_mwait_sigill_handler;
    sa.sa_flags = SA_SIGINFO;
    sigemptyset(&sa.sa_mask);
    rt_mwait_sigill = 0;
    rt_mwait_recover_rip = (uint64_t)(uintptr_t)&rt_mwait_probe_recover;
    if (sigaction(SIGILL, &sa, &old) != 0) return 0;
    uint64_t line[8] __attribute__((aligned(64))) = {0};
    uint64_t cycles = kind == RT_MWAIT_AMD
        ? rt_mwait_try_amd(line, RT_MWAIT_PROBE_CYCLES)
        : rt_mwait_try_intel(line, RT_MWAIT_PROBE_CYCLES);
    sigaction(SIGILL, &old, 0);
    return !rt_mwait_sigill && cycles <= RT_MWAIT_PROBE_MAX_CYCLES;
}
#endif

static void rt_cpuid_hw(uint32_t leaf, uint32_t sub, uint32_t* a, uint32_t* b, uint32_t* c, uint32_t* d) {
    uint32_t ra = leaf, rb = 0, rc = sub, rd = 0;
    __asm__ volatile("cpuid" : "+a"(ra), "=b"(rb), "+c"(rc), "=d"(rd));
    *a = ra; *b = rb; *c = rc; *d = rd;
}

static int rt_env_sep(char c) { return c == ' ' || c == '\t' || c == ',' || c == ';'; }

static int rt_env_tok(const char* p, size_t n, const char* tok) {
    size_t m = strlen(tok);
    return n == m && memcmp(p, tok, m) == 0;
}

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
    if (off & RT_HW_BIT(HW_AVX512))
        off |= RT_HW_BIT(HW_AVX512_HEAVY_OK) | RT_HW_BIT(HW_VAES512) | RT_HW_BIT(HW_IFMA);
    return off;
}

static int rt_env_mwait_zero(void) {
    const char* p = getenv("LXL_MWAIT");
    if (!p) return 0;
    while (*p == ' ' || *p == '\t') p++;
    if (*p != '0') return 0;
    while (*p == '0') p++;
    while (*p == ' ' || *p == '\t') p++;
    return *p == 0;
}

static void rt_hw_init(void) {
    uint64_t off = rt_cpu_env_off();
    if (off == RT_HW_OPT_MASK) {                 /* LXL_CPU=v3: no CPUID or live probes */
        rt_hw_caps = RT_HW_BIT(HW_BASE_V3);
        return;
    }
    if (rt_env_mwait_zero()) off |= RT_HW_BIT(HW_MWAITX) | RT_HW_BIT(HW_WAITPKG);
    uint64_t caps = 0;
    uint32_t l0a = 0, l0b = 0, l0c = 0, l0d = 0;
    rt_cpuid_hw(0, 0, &l0a, &l0b, &l0c, &l0d);
    unsigned max_basic = l0a;
    int intel = l0b == 0x756e6547u && l0d == 0x49656e69u && l0c == 0x6c65746eu;
    uint32_t l1a = 0, l1b = 0, l1c = 0, l1d = 0;
    if (max_basic >= 1) rt_cpuid_hw(1, 0, &l1a, &l1b, &l1c, &l1d);
    unsigned base_family = (l1a >> 8) & 0xfu;
    unsigned family = base_family == 0xfu ? base_family + ((l1a >> 20) & 0xffu) : base_family;
    unsigned base_model = (l1a >> 4) & 0xfu;
    unsigned model = (base_family == 0x6u || base_family == 0xfu)
        ? base_model | (((l1a >> 16) & 0xfu) << 4) : base_model;
    int have7 = max_basic >= 7;
    uint32_t b7 = 0, c7 = 0, d7 = 0;
    if (have7) {
        uint32_t l7a = 0, l7d = 0;
        rt_cpuid_hw(7, 0, &l7a, &b7, &c7, &l7d);
        d7 = l7d;
    }
    uint32_t max_ext = 0, e1c = 0, e8b = 0;
    {
        uint32_t ea = 0, eb = 0, ec = 0, ed = 0;
        rt_cpuid_hw(0x80000000u, 0, &ea, &eb, &ec, &ed);
        max_ext = ea;
        if (max_ext >= 0x80000001u) {
            rt_cpuid_hw(0x80000001u, 0, &ea, &eb, &ec, &ed);
            e1c = ec;
        }
        if (max_ext >= 0x80000008u) {
            rt_cpuid_hw(0x80000008u, 0, &ea, &eb, &ec, &ed);
            e8b = eb;
        }
    }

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

#if defined(__linux__) && defined(__x86_64__)
    if (have7 && (c7 & (1u << 4)) && !(off & RT_HW_BIT(HW_MPK))) {      /* OSPKE */
        long key = syscall(SYS_pkey_alloc, 0L, 0L);
        if (key > 0) {
            long fr = syscall(SYS_pkey_free, key);
            if (key <= 15 && fr == 0) caps |= RT_HW_BIT(HW_MPK);
        }
    }
    if (have7 && (c7 & (1u << 5)) && !(off & RT_HW_BIT(HW_WAITPKG))) {  /* WAITPKG */
        if (rt_mwait_selftest(RT_MWAIT_INTEL)) caps |= RT_HW_BIT(HW_WAITPKG);
    }
    if (max_ext >= 0x80000001u && (e1c & (1u << 29)) && !(off & RT_HW_BIT(HW_MWAITX))) {
        if (rt_mwait_selftest(RT_MWAIT_AMD)) caps |= RT_HW_BIT(HW_MWAITX);
    }
#endif

    caps &= ~off;
    rt_hw_caps = (caps & RT_HW_OPT_MASK) | RT_HW_BIT(HW_BASE_V3);
}

static void rt_init(int argc, char** argv) {
    rt_cpu_check();
    rt_hw_init();
    static char alt[1 << 16];
    stack_t ss = {0};
    struct sigaction sa;
    struct rlimit rl;
    const char* c = getenv("LXL_CHECK");
    rt_check = c && c[0] == '1';
    rt_argc = argc; rt_argv = argv;
    rt_stack_top = __builtin_frame_address(0);
    rt_main_thr = pthread_self();
    rt_loop_pid = getpid();
    rt_stack_max = getrlimit(RLIMIT_STACK, &rl) == 0 && rl.rlim_cur != RLIM_INFINITY ? rl.rlim_cur : (size_t)1 << 30;
    ss.ss_sp = alt; ss.ss_size = sizeof alt;
    sigaltstack(&ss, 0);
    memset(&sa, 0, sizeof sa);
    sa.sa_sigaction = rt_segv;
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGSEGV, &sa, 0);
}
static rt_dfn rt_end_fn;                   /* the program's global drops (task.workers) */
static void rt_on_end(rt_dfn f) { rt_end_fn = f; }
static int rt_root_sig;                    /* the signal that cancelled the root (design/signals.md) */
static void rt_sig_raise(int s);
static void rt_finish(void) {
    rt_flush();
    rt_ended = true;
    rt_local_drop_all();
    if (rt_check && rt_live != 0) {
        fprintf(stderr, "Lexell: leak: %lld live objects at exit at runtime\n", (long long)rt_live);
        exit(5);
    }
    if (rt_root_sig) {      /* main unwound from a signal's cancellation: die of it, as C would */
        rt_sig_raise(rt_root_sig);
        exit(128 + rt_root_sig);
    }
}
__attribute__((noreturn)) static void rt_exit(int64_t code) { rt_flush(); rt_ended = true; exit((int)code); }

/* ---- strings
   A str is {p, len, cap} (16 bytes, so it is passed in registers; design/owned-str.md). It is
   owned: one owner, no count.
   - cap == 0: p is static bytes (a literal or constant, or the empty string). They are never
     freed, so a copy of the str can share them.
   - cap > 0: p is a buffer of the heap. The owner frees it when the str is dropped, and a
     copy (rt_str_dup, which clone() is) copies the bytes.
   A &str view is the header by value ({p + a, len, cap}): it is never dropped. A view of a
   static str keeps cap 0, so copying it shares; a view of a heap str keeps a nonzero cap, so
   copying it copies. Every buffer and every static string ends with a NUL, and a view lies
   inside one, so RT_SP(s)[s.len] can always be read. Lengths are 32 bits: a str holds < 4 GiB. */

#ifndef RT_STR_MAX
#define RT_STR_MAX UINT32_MAX       /* the longest str; a test lowers it with -DRT_STR_MAX=n */
#endif
static char rt_empty[1] = "";
/* Every str with new bytes is made here; lengths are computed in 64 bits by the callers. The
   empty string needs no buffer. */
static lxl_str rt_str_new(int64_t len) {
    if (len == 0) return (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
    if (len < 0 || len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    char* p = rt_alloc((size_t)len + 1);
    p[len] = 0;
    return (lxl_str){.p = p, .cap = (uint32_t)len, .len = (uint32_t)len};
}
static lxl_str rt_str_of(const char* p, int64_t len) {
    lxl_str s = rt_str_new(len);
    if (len) memcpy(s.p, p, (size_t)len);
    return s;
}
/* A second owner: static bytes are shared, a heap buffer is copied. */
static lxl_str rt_str_dup(lxl_str s) { return s.cap == 0 ? s : rt_str_of(RT_SP(s), s.len); }
/* strStatic(s): a copy of s whose bytes are never freed, so copies of it share them (cap 0).
   The buffers stay on a list, reachable for leak checkers; LXL_CHECK does not count them. */
static void* volatile rt_statics;
static lxl_str rt_str_static(lxl_str s) {
    if (s.cap == 0) return s;
    if (s.len == 0) return (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
    void** b = (void**)malloc(sizeof(void*) + (size_t)s.len + 1);
    if (!b) rt_trap(2, "out of memory", "runtime");
    char* p = (char*)(b + 1);
    memcpy(p, RT_SP(s), (size_t)s.len);
    p[s.len] = 0;
    void* h = __atomic_load_n(&rt_statics, __ATOMIC_RELAXED);
    do { *b = h; } while (!__atomic_compare_exchange_n(&rt_statics, &h, (void*)b, true, __ATOMIC_RELEASE, __ATOMIC_RELAXED));
    return (lxl_str){.p = p, .cap = 0, .len = s.len};
}
static void rt_str_drop(lxl_str s) { if (s.cap) rt_free(s.p); }
/* Equal lengths and bytes. Up to 16 bytes as two overlapping words of the widest size that fits,
   no memcmp call (identifiers and keys are mostly short); 1 to 3 bytes by the first, middle and
   last, which are all of them; longer by memcmp. */
static bool rt_str_eq(lxl_str a, lxl_str b) {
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
    return memcmp(p, q, n) == 0;
}
/* Short strings compared as overlapping big-endian words (matching rt_str_eq), with no
   byte-by-byte loop for 4..16 bytes and no call to memcmp up to 32 bytes. */
static int rt_str_cmp(lxl_str a, lxl_str b) {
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
static lxl_str rt_str_concat(lxl_str a, lxl_str b);
/* a + b + c ... (3 to 8 parts, check.lxl xChain): the result sized once, each part copied once.
   As the nested rt_str_concat: a lone non-empty part is duplicated (a static one shared). A part
   that is an int (x.toStr() or intToStr(x) of an int x) has the int in p, len 2 and cap 1, which
   no string has (an owned one has cap >= len, a static one cap 0): its text is written straight
   into the result (native/rt.c, RT_IPART). */
static char* rt_digits(char* end, u128 v);
static int rt_ndig64(uint64_t w);
static lxl_str rt_int_to_str(int64_t v);
static inline bool rt_ipart(lxl_str x) { return x.len == 2 && x.cap == 1; }
static inline int64_t rt_ipart_v(lxl_str x) { return (int64_t)(intptr_t)x.p; }
static inline uint64_t rt_ipart_mag(lxl_str x) { int64_t v = rt_ipart_v(x); return v < 0 ? 0 - (uint64_t)v : (uint64_t)v; }
static inline int64_t rt_part_len(lxl_str x) {
    return rt_ipart(x) ? rt_ndig64(rt_ipart_mag(x)) + (rt_ipart_v(x) < 0) : (int64_t)x.len;
}
static inline lxl_str rt_str_catv(const lxl_str* ps, int n) {
    int64_t len = 0;
    int nz = 0, last = 0;
    for (int i = 0; i < n; i++) {
        len += rt_part_len(ps[i]);
        if (ps[i].len) { nz++; last = i; }
    }
    if (nz <= 1) return rt_ipart(ps[last]) ? rt_int_to_str(rt_ipart_v(ps[last])) : rt_str_dup(ps[last]);
    lxl_str s = rt_str_new(len);
    char* q = s.p;
    for (int i = 0; i < n; i++) {
        if (rt_ipart(ps[i])) {
            int64_t k = rt_part_len(ps[i]);
            rt_digits(q + k, rt_ipart_mag(ps[i]));
            if (rt_ipart_v(ps[i]) < 0) q[0] = '-';
            q += k;
        } else {
            memcpy(q, RT_SP(ps[i]), (size_t)ps[i].len);
            q += ps[i].len;
        }
    }
    return s;
}
/* a + b; either may be an int part (a chain of + joined early to two parts). */
static lxl_str rt_str_concat(lxl_str a, lxl_str b) {
    lxl_str ps[2] = {a, b};
    return rt_str_catv(ps, 2);
}
static lxl_str rt_str_concat3(lxl_str a, lxl_str b, lxl_str c) {
    lxl_str ps[3] = {a, b, c};
    return rt_str_catv(ps, 3);
}
static lxl_str rt_str_concat4(lxl_str a, lxl_str b, lxl_str c, lxl_str d) {
    lxl_str ps[4] = {a, b, c, d};
    return rt_str_catv(ps, 4);
}
static lxl_str rt_str_concat5(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e) {
    lxl_str ps[5] = {a, b, c, d, e};
    return rt_str_catv(ps, 5);
}
static lxl_str rt_str_concat6(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f) {
    lxl_str ps[6] = {a, b, c, d, e, f};
    return rt_str_catv(ps, 6);
}
static lxl_str rt_str_concat7(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g) {
    lxl_str ps[7] = {a, b, c, d, e, f, g};
    return rt_str_catv(ps, 7);
}
static lxl_str rt_str_concat8(lxl_str a, lxl_str b, lxl_str c, lxl_str d, lxl_str e, lxl_str f, lxl_str g, lxl_str h) {
    lxl_str ps[8] = {a, b, c, d, e, f, g, h};
    return rt_str_catv(ps, 8);
}
/* s += b on an owned string (design/consistency.md): appended in place when the buffer has room,
   else into a new buffer of at least twice the capacity, so n appends cost O(total length). A b
   inside s's own buffer is copied first through a new string. */
static void rt_str_append_to(lxl_str* s, lxl_str b) {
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
static void rt_str_append_byte(lxl_str* s, uint8_t c) {
    if (s->cap > s->len) {          /* room in the buffer (cap + 1 bytes, the last for the NUL) */
        s->p[s->len++] = (char)c;
        s->p[s->len] = 0;
        return;
    }
    char b[2] = {(char)c, 0};
    rt_str_append_to(s, (lxl_str){.p = b, .cap = 0, .len = 1});
}
static void rt_str_clear(lxl_str* s) {
    if (s->cap) { s->len = 0; s->p[0] = 0; return; }
    *s = (lxl_str){.p = rt_empty, .cap = 0, .len = 0};
}
/* s.bytes() (design/consistency.md): the string's bytes as a borrowed slice, no copy. */
static lxl_slice rt_str_bytes(lxl_str s) { return (lxl_slice){s.p, (int64_t)s.len}; }
static uint8_t rt_str_byte(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i >= s.len) rt_trap(3, "string index out of range", w);
    return (uint8_t)RT_SP(s)[i];
}
/* s[a..b] as an owned str: a copy of the bytes (static bytes are shared) */
static lxl_str rt_str_sub(lxl_str s, int64_t a, int64_t b, const char* w) {
    if (a < 0 || b < a || b > s.len) rt_trap(3, "string slice out of range", w);
    if (s.cap == 0) return (lxl_str){.p = s.p + a, .cap = 0, .len = (uint32_t)(b - a)};
    return rt_str_of(RT_SP(s) + a, b - a);
}
/* &s[a..b]: a view of the bytes of s (a shared &str; design/borrow-types.md), never dropped */
static lxl_str rt_str_view(lxl_str s, int64_t a, int64_t b, const char* w) {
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
#if defined(__SSE2__)
typedef char rt_v16 __attribute__((vector_size(16)));
/* BEGIN lxlprim.inc (gen_lxlmath.py) */
/* lxlprim.inc: the libm functions that are single instructions (generated by gen_lxlmath.py;
   do not edit). In rt.h and native/rt.c; lxlmath.inc uses them. Needs AVX and FMA3 (VEX forms: no false dependency on the destination). */
#define LXLP static __attribute__((unused))
/* the instructions */
LXLP inline double lxl_sqrt(double x) { double r; __asm__("vsqrtsd %1, %1, %0" : "=x"(r) : "x"(x)); return r; }
LXLP inline double lxl_floor(double x) { double r; __asm__("vroundsd $9, %1, %1, %0" : "=x"(r) : "x"(x)); return r; }
LXLP inline double lxl_ceil(double x) { double r; __asm__("vroundsd $10, %1, %1, %0" : "=x"(r) : "x"(x)); return r; }
LXLP inline double lxl_trunc(double x) { double r; __asm__("vroundsd $11, %1, %1, %0" : "=x"(r) : "x"(x)); return r; }
LXLP inline double lxl_rint(double x) { double r; __asm__("vroundsd $12, %1, %1, %0" : "=x"(r) : "x"(x)); return r; }
LXLP inline double lxl_fma(double a, double b, double c) { __asm__("vfmadd213sd %2, %1, %0" : "+x"(a) : "x"(b), "x"(c)); return a; }
LXLP inline double lxl_fabs(double x) { union { double d; uint64_t u; } v; v.d = x; v.u &= ~(1ULL << 63); return v.d; }
LXLP inline double lxl_copysign(double x, double y) {
    union { double d; uint64_t u; } a, b;
    a.d = x; b.d = y;
    a.u = (a.u & ~(1ULL << 63)) | (b.u & (1ULL << 63));
    return a.d;
}
/* half away from zero: trunc(x + copysign(0.49999999999999994, x)) */
LXLP inline double lxl_round(double x) { return lxl_trunc(x + lxl_copysign(0.49999999999999994, x)); }
/* END lxlprim.inc */
static inline rt_v16 rt_v16_at(const char* p) { rt_v16 v; __builtin_memcpy(&v, p, 16); return v; }
static inline rt_v16 rt_v16_of(uint8_t c) { rt_v16 v = {0}; return v + (char)c; }
static inline unsigned rt_v16_mask(rt_v16 v) { return (unsigned)__builtin_ia32_pmovmskb128(v); }
#endif
#if defined(__AVX2__)
typedef char rt_v32 __attribute__((vector_size(32)));
static inline rt_v32 rt_v32_at(const char* p) { rt_v32 v; __builtin_memcpy(&v, p, 32); return v; }
static inline rt_v32 rt_v32_of(uint8_t c) { rt_v32 v = {0}; return v + (char)c; }
static inline unsigned rt_v32_mask(rt_v32 v) { return (unsigned)__builtin_ia32_pmovmskb256(v); }
#endif
/* AVX-512 masked-tail 64-byte scan kernels (design/hw-accel.md 3, Track D).
   Every kernel here is target-attributed and called only when HW_AVX512 is set, so the
   baseline runtime and rt_init never execute EVEX/zmm.  Full 64-byte blocks are unaligned
   loads; the final < 64 bytes always use a masked load (vmovdqu8 zmm{k}{z}, [p]) so a scan
   never reads past the end of the string or across a page boundary. */
#if defined(__AVX2__) && !defined(__clang__)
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
#if defined(__AVX2__) && !defined(__clang__)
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
#if defined(__AVX2__) && !defined(__clang__)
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
#if defined(__AVX2__) && !defined(__clang__)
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
#if defined(__AVX2__) && !defined(__clang__)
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
static int64_t rt_str_find_byte(lxl_str s, int64_t from, uint8_t c) { return rt_find1(RT_SP(s), from, s.len, c); }
static int64_t rt_str_find_any(lxl_str s, int64_t from, lxl_str set) { return rt_find_set(RT_SP(s), from, s.len, RT_SP(set), set.len); }
static int64_t rt_str_find(lxl_str s, int64_t from, lxl_str t) { return rt_find_str(RT_SP(s), from, s.len, RT_SP(t), t.len); }
static int64_t rt_str_find_pair(lxl_str s, int64_t from, int64_t i1, lxl_str set1, int64_t i2, lxl_str set2) {
    return rt_find_pair(RT_SP(s), from, s.len, i1, RT_SP(set1), set1.len, i2, RT_SP(set2), set2.len);
}
static lxl_str rt_str_from_bytes(lxl_slice b) { return rt_str_of(b.data, b.len); }
static lxl_str rt_str_from_c(void* p) {
    if (!p) return rt_str_new(0);
    return rt_str_of(p, (int64_t)strlen(p));
}
/* A NUL-terminated copy (malloc) or NULL when s contains a NUL byte. */
static char* rt_cdup(lxl_str s) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) return 0;
    char* c = malloc((size_t)s.len + 1);
    if (!c) rt_trap(2, "out of memory", "runtime");
    memcpy(c, RT_SP(s), (size_t)s.len);
    c[s.len] = 0;
    return c;
}
/* A str for a C call: its own bytes when a NUL follows them, else a copy freed by rt_cfree
   after the call. rt_cfree frees the copies made since the call's rt_cmark, so a callback
   (an lxl function C calls during the call) that calls C itself frees only its own. */
static char** rt_ctmp;
static int64_t rt_nctmp, rt_cctmp;
static const char* rt_cstr(lxl_str s, const char* w) {
    if (memchr(RT_SP(s), 0, (size_t)s.len)) rt_trap(12, "a string passed to C contains a NUL byte", w);
    if (RT_SP(s)[s.len] == 0) return RT_SP(s);
    if (rt_nctmp == rt_cctmp) {
        rt_cctmp = rt_cctmp ? rt_cctmp * 2 : 8;
        rt_ctmp = realloc(rt_ctmp, (size_t)rt_cctmp * sizeof *rt_ctmp);
        if (!rt_ctmp) rt_trap(2, "out of memory", "runtime");
    }
    return rt_ctmp[rt_nctmp++] = rt_cdup(s);
}
static int64_t rt_cmark(void) { return rt_nctmp; }
/* An array's elements for a C call: an empty array (no buffer) passes a pointer to a byte */
static char rt_cempty;
static void* rt_cdata(void* p) { return p ? p : &rt_cempty; }
static void rt_cfree(int64_t m) { while (rt_nctmp > m) free(rt_ctmp[--rt_nctmp]); }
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
    uint64_t w = (uint64_t)v;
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
/* The number of decimal digits of w (1 for 0), as native/rt.c's. */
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
/* The text of v (with neg, a leading '-'), written straight into the new string below 2^64
   (native/rt.c's rt_mag_to_str: no stack buffer read back by a memcpy). */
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
static lxl_str rt_u128_to_str(u128 v) { return rt_mag_to_str(v, false); }
static lxl_str rt_i128_to_str(i128 v) { return rt_mag_to_str(v < 0 ? (u128)0 - (u128)v : (u128)v, v < 0); }
static lxl_str rt_int_to_str(int64_t v) { return rt_i128_to_str(v); }
static lxl_str rt_u64_to_str(uint64_t v) { return rt_u128_to_str(v); }
static lxl_str rt_float_to_str(double d) {
    char buf[64];
    for (int p = 15; p <= 17; p++) {
        snprintf(buf, sizeof buf, "%.*g", p, d);
        if (strtod(buf, 0) == d || d != d) break;
    }
    return rt_str_of(buf, (int64_t)strlen(buf));
}
static bool rt_parse_float(lxl_str s, double* out) {
    char buf[401];
    if (s.len == 0 || s.len > 400 || memchr(RT_SP(s), 0, (size_t)s.len)) return false;
    memcpy(buf, RT_SP(s), (size_t)s.len);
    buf[s.len] = 0;
    char* end;
    errno = 0;
    double d = strtod(buf, &end);
    if (end != buf + s.len) return false;
    *out = d;
    return true;
}
static int64_t rt_write_fd(int64_t fd, lxl_str s) {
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
        ssize_t n = write((int)fd, RT_SP(s) + off, (size_t)(s.len - off));
        if (n <= 0) return -1;
        off += n;
    }
    return off;
}
static int64_t rt_read_file(lxl_str path, lxl_str* out) {
    char* cp = rt_cdup(path);
    if (!cp) return EINVAL;
    int fd = open(cp, O_RDONLY);
    free(cp);
    if (fd < 0) return errno;
    size_t cap = 4096, len = 0;
    char* buf = malloc(cap);
    for (;;) {
        if (len == cap) { cap *= 2; buf = realloc(buf, cap); }
        if (!buf) rt_trap(2, "out of memory", "runtime");
        ssize_t n = read(fd, buf + len, cap - len);
        if (n < 0) { int e = errno; free(buf); close(fd); return e; }
        if (n == 0) break;
        len += (size_t)n;
    }
    close(fd);
    lxl_str s = rt_str_of(buf, (int64_t)len);
    free(buf);
    rt_str_drop(*out);
    *out = s;
    return 0;
}
static bool rt_getenv(lxl_str name, lxl_str* out) {
    char* cn = rt_cdup(name);
    if (!cn) return false;
    const char* v = getenv(cn);
    free(cn);
    if (!v) return false;
    rt_str_drop(*out);
    *out = rt_str_of(v, (int64_t)strlen(v));
    return true;
}
__attribute__((noreturn)) static void rt_panic(lxl_str msg, const char* w) {
    rt_flush();
    rt_ended = true;
    fprintf(stderr, "Lexell: panic: %.*s at %s\n", (int)msg.len, RT_SP(msg), w);
    exit(12);
}

/* ---- arrays */

static int64_t rt_idx(int64_t i, int64_t len, const char* w) {
    if (i < 0 || i >= len) rt_trap(3, "index out of range", w);
    return i;
}
static lxl_arr rt_arr_new(int64_t n, size_t size) {
    lxl_arr a = {0, n, n};
    if (n > 0) a.data = rt_alloc((size_t)n * size);
    return a;
}
static lxl_arr rt_arr_fill(int64_t n, size_t size, const char* w) {
    if (n < 0) rt_trap(2, "negative array length", w);
    if (n > (int64_t)1 << 40) rt_trap(2, "out of memory", w);
    return rt_arr_new(n, size);
}
/* withCapacity(n): an empty array with room for n elements, n rounded up to a power of two */
static lxl_arr rt_arr_cap(int64_t n, size_t size, const char* w) {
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
static void rt_arr_free(lxl_arr a) { if (a.data) rt_free(a.data); }
static void* rt_arr_push(lxl_arr* a, size_t size) {
    if (a->len == a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 4;
        void* d = realloc(a->data, (size_t)nc * size);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live++;
        a->data = d; a->cap = nc;
    }
    return (char*)a->data + (size_t)(a->len++) * size;
}
static void* rt_arr_pop(lxl_arr* a, size_t size, const char* w) {
    if (a->len == 0) rt_trap(3, "pop on an empty array", w);
    return (char*)a->data + (size_t)(--a->len) * size;
}
static void rt_swap(lxl_slice a, int64_t i, int64_t j, size_t size, const char* w) {
    rt_idx(i, a.len, w); rt_idx(j, a.len, w);
    char tmp[size + 1];
    char* p = (char*)a.data + (size_t)i * size;
    char* q = (char*)a.data + (size_t)j * size;
    memcpy(tmp, p, size); memcpy(p, q, size); memcpy(q, tmp, size);
}
static inline lxl_slice rt_as_slice(lxl_arr* a) { return (lxl_slice){a->data, a->len}; }
/* s[lo..hi] (hi < 0: to the end), checked when it is made */
static lxl_slice rt_sub(lxl_slice s, int64_t lo, int64_t hi, size_t size, const char* w) {
    if (lo < 0 || hi < lo || hi > s.len) rt_trap(3, "slice range out of bounds", w);
    return (lxl_slice){(char*)s.data + (size_t)lo * size, hi - lo};
}
/* strWord(s, i): the 8 bytes of s at i as a little-endian u64 (checked once: 0 <= i, i + 8 <= len) */
static inline uint64_t rt_str_word(lxl_str s, int64_t i, const char* w) {
    if (i < 0 || i > (int64_t)s.len - 8) rt_trap(3, "string index out of range", w);
    uint64_t v; memcpy(&v, RT_SP(s) + i, 8); return v;
}
/* appendStr(mut &bytes, s): the bytes of s at the end of a, in one copy (the capacity at
   least doubles when it grows, as rt_arr_push's does) */
static void rt_str_append(lxl_arr* a, lxl_str s) {
    if (s.len == 0) return;
    int64_t n = a->len + (int64_t)s.len;
    if (n > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < n) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live++;
        a->data = d; a->cap = nc;
    }
    memcpy((char*)a->data + a->len, RT_SP(s), (size_t)s.len);
    a->len = n;
}
/* bytesGrow(mut &bytes, n): n zero bytes at the end of a, with one check of the capacity (which
   grows as rt_str_append's does); returns where they start, for writing them by index. A
   negative n stops the program. */
static int64_t rt_bytes_grow(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0) rt_trap(2, "bytesGrow: negative length", w);
    int64_t at = a->len, m = at + n;
    if (m > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < m) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live++;
        a->data = d; a->cap = nc;
    }
    memset((char*)a->data + at, 0, (size_t)n);
    a->len = m;
    return at;
}
static void rt_bytes_trunc(lxl_arr* a, int64_t n, const char* w) {
    if (n < 0 || n > a->len) rt_trap(3, "bytesTrunc: length out of bounds", w);
    a->len = n;
}
/* strView(mut &bytes): the bytes as a &str, without copying (StrBuf.text, design/consistency.md).
   A NUL is written past the end, within the array's capacity (grown if need be): a string's
   p[len] is always readable. The view's cap is not 0, so a copy of it copies the bytes. */
static lxl_str rt_str_view_bytes(lxl_arr* a) {
    if (a->len > (int64_t)RT_STR_MAX) rt_trap(2, "string too long (4 GiB or more)", "runtime");
    if (a->len + 1 > a->cap) {
        int64_t nc = a->cap ? a->cap * 2 : 16;
        while (nc < a->len + 1) nc *= 2;
        void* d = realloc(a->data, (size_t)nc);
        if (!d) rt_trap(2, "out of memory", "runtime");
        if (!a->data && rt_check) rt_live++;
        a->data = d; a->cap = nc;
    }
    ((char*)a->data)[a->len] = 0;
    return (lxl_str){.p = (char*)a->data, .cap = 1, .len = (uint32_t)a->len};
}
static lxl_arr rt_str_to_bytes(lxl_str s) {
    lxl_arr a = rt_arr_new(s.len, 1);
    if (s.len) memcpy(a.data, RT_SP(s), (size_t)s.len);
    return a;
}
static lxl_arr rt_args(void) {
    lxl_arr a = rt_arr_new(rt_argc, sizeof(lxl_str));
    for (int i = 0; i < rt_argc; i++)
        ((lxl_str*)a.data)[i] = rt_str_of(rt_argv[i], (int64_t)strlen(rt_argv[i]));
    return a;
}

/* ---- integers */

#define RT_OVF(w) rt_trap(10, "integer overflow", w)
#define RT_INT(N, T, MIN, BITS, SIGNED)                                                     \
static T rt_add_##N(T a, T b, const char* w) { T r; if (__builtin_add_overflow(a, b, &r)) RT_OVF(w); return r; } \
static T rt_sub_##N(T a, T b, const char* w) { T r; if (__builtin_sub_overflow(a, b, &r)) RT_OVF(w); return r; } \
static T rt_mul_##N(T a, T b, const char* w) { T r; if (__builtin_mul_overflow(a, b, &r)) RT_OVF(w); return r; } \
static T rt_wadd_##N(T a, T b) { T r; __builtin_add_overflow(a, b, &r); return r; }        \
static T rt_wsub_##N(T a, T b) { T r; __builtin_sub_overflow(a, b, &r); return r; }        \
static T rt_wmul_##N(T a, T b) { T r; __builtin_mul_overflow(a, b, &r); return r; }        \
static T rt_div_##N(T a, T b, const char* w) {                                              \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a / b; }                                                                         \
static T rt_rem_##N(T a, T b, const char* w) {                                              \
    if (b == 0) rt_trap(10, "division by zero", w);                                         \
    if (SIGNED && a == MIN && b == (T)-1) RT_OVF(w);                                        \
    return a % b; }                                                                         \
static T rt_neg_##N(T a, const char* w) { T r; if (__builtin_sub_overflow((T)0, a, &r)) RT_OVF(w); return r; } \
static T rt_shl_##N(T a, int64_t n, const char* w) {                                        \
    if (n < 0 || n >= BITS) rt_trap(10, "shift count out of range", w);                     \
    return (T)((u128)a << n); }                                                             \
static T rt_shr_##N(T a, int64_t n, const char* w) {                                        \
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

/* conversions: from a signed value (as i128), an unsigned u128, or a float */
#define RT_CV(N, T, LO, HI)                                                                 \
static T rt_cvs_##N(i128 v, const char* w) {                                                \
    if (v < (i128)(LO) || ((HI) >= 0 && (u128)v > (u128)(HI) && v >= 0))                   \
        rt_trap(10, "conversion out of range", w);                                         \
    return (T)v; }                                                                          \
static T rt_cvu_##N(u128 v, const char* w) {                                                \
    if (v > (u128)(HI)) rt_trap(10, "conversion out of range", w);                          \
    return (T)v; }                                                                          \
static T rt_cvf_##N(double d, const char* w) {                                              \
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

/* ---- C helpers for the library (lib/io, fs, os, time), called through
   `extern "c"` declarations; every name starts with lxl_. They exist where a
   libc call needs a struct, errno or a pointer the language cannot express. */

int64_t lxl_errno(void) { return errno; }
void* lxl_dirent_name(void* d) { return ((struct dirent*)d)->d_name; }
int64_t lxl_dirent_type(void* d) { return ((struct dirent*)d)->d_type; }

static struct stat lxl_st;
/* stat (follow != 0) or lstat into a buffer read by lxl_stat_field; 0 or errno */
int64_t lxl_stat(const char* path, int64_t follow) {
    int r = follow ? stat(path, &lxl_st) : lstat(path, &lxl_st);
    return r == 0 ? 0 : errno;
}
int64_t lxl_stat_field(int64_t i) {
    switch (i) {
    case 0: return (int64_t)lxl_st.st_size;
    case 1: return (int64_t)lxl_st.st_mode;
    case 2: return (int64_t)lxl_st.st_mtim.tv_sec;
    case 3: return (int64_t)lxl_st.st_mtim.tv_nsec;
    case 4: return (int64_t)lxl_st.st_nlink;
    case 5: return (int64_t)lxl_st.st_uid;
    case 6: return (int64_t)lxl_st.st_gid;
    case 7: return (int64_t)lxl_st.st_ino;
    case 8: return (int64_t)lxl_st.st_dev;
    case 9: return (int64_t)lxl_st.st_atim.tv_sec;
    case 10: return (int64_t)lxl_st.st_ctim.tv_sec;
    case 11: return (int64_t)lxl_st.st_blocks;
    default: return 0;
    }
}
/* how: 0 read, 1 write (create, truncate), 2 append (create), 3 create new
   (fail if it exists); the fd, or -errno */
int64_t lxl_open(const char* path, int64_t how) {
    static const int flags[4] = {O_RDONLY, O_WRONLY | O_CREAT | O_TRUNC,
                                 O_WRONLY | O_CREAT | O_APPEND, O_WRONLY | O_CREAT | O_EXCL};
    if (how < 0 || how > 3) return -EINVAL;
    int fd = open(path, flags[how] | O_CLOEXEC, 0666);
    return fd < 0 ? -(int64_t)errno : fd;
}
/* read up to n bytes into b: how many (0 at the end), or -errno */
int64_t lxl_read(int64_t fd, void* b, int64_t n) {
    ssize_t k = read((int)fd, b, (size_t)n);
    return k < 0 ? -(int64_t)errno : (int64_t)k;
}
/* lseek: whence 0 the start, 1 the current offset, 2 the end; the new offset, or -errno */
int64_t lxl_seek(int64_t fd, int64_t off, int64_t whence) {
    off_t k = lseek((int)fd, (off_t)off, (int)whence);
    return k < 0 ? -(int64_t)errno : (int64_t)k;
}
/* flush the stdout buffer; the errno of the first write to stdout that failed since the last
   call, or 0 */
int64_t lxllib_flush_out(void) {
    rt_flush();
    int e = rt_oerr;
    rt_oerr = 0;
    return e;
}
/* readlink into a buffer read by lxllib_readlink_text; the length, or -errno */
static char lxllib_link[4097];
int64_t lxllib_readlink(const char* path) {
    ssize_t n = readlink(path, lxllib_link, sizeof lxllib_link - 1);
    if (n < 0) return -(int64_t)errno;
    lxllib_link[n] = 0;
    return n;
}
void* lxllib_readlink_text(void) { return lxllib_link; }
/* The file-system calls of fs and io (lib/fs.lxl, lib/io.lxl), declared blocking (SPEC 12): they
   run on a helper thread while the task parks, so each writes only into the caller's buffers and
   returns -errno (native/rt.c has the same, with system calls). */
int64_t lxllib_dir_open(const char* path) {
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC);
    return fd < 0 ? -(int64_t)errno : fd;
}
int64_t lxllib_dir_read(int64_t fd, void* buf, int64_t n) {
    long k = syscall(SYS_getdents64, (int)fd, buf, (size_t)n);
    return k < 0 ? -(int64_t)errno : (int64_t)k;
}
/* stat (follow != 0) or lstat: out[0..11] are size, mode, mtime, mtime_ns, nlink, uid, gid, ino,
   dev, atime, ctime, blocks (lxl_stat_field's order); 0 or -errno */
int64_t lxllib_stat_into(const char* path, int64_t follow, int64_t* out) {
    struct stat st;
    if ((follow ? stat(path, &st) : lstat(path, &st)) != 0) return -(int64_t)errno;
    out[0] = (int64_t)st.st_size; out[1] = (int64_t)st.st_mode; out[2] = (int64_t)st.st_mtim.tv_sec;
    out[3] = (int64_t)st.st_mtim.tv_nsec; out[4] = (int64_t)st.st_nlink; out[5] = (int64_t)st.st_uid;
    out[6] = (int64_t)st.st_gid; out[7] = (int64_t)st.st_ino; out[8] = (int64_t)st.st_dev;
    out[9] = (int64_t)st.st_atim.tv_sec; out[10] = (int64_t)st.st_ctim.tv_sec; out[11] = (int64_t)st.st_blocks;
    return 0;
}
int64_t lxllib_readlink_into(const char* path, void* buf, int64_t n) {
    ssize_t k = readlink(path, (char*)buf, (size_t)n);
    return k < 0 ? -(int64_t)errno : (int64_t)k;
}
/* op: 0 mkdir a (mode), 1 rmdir a, 2 unlink a, 3 rename a to b, 4 symlink: b becomes a link to a,
   5 chmod a (mode); 0 or -errno */
int64_t lxllib_path_op(int64_t op, const char* a, const char* b, int64_t mode) {
    int r;
    switch (op) {
    case 0: r = mkdir(a, (mode_t)mode); break;
    case 1: r = rmdir(a); break;
    case 2: r = unlink(a); break;
    case 3: r = rename(a, b); break;
    case 4: r = symlink(a, b); break;
    case 5: r = chmod(a, (mode_t)mode); break;
    default: return -EINVAL;
    }
    return r != 0 ? -(int64_t)errno : 0;
}
int64_t lxllib_write(int64_t fd, const void* buf, int64_t n) {
    ssize_t k = write((int)fd, buf, (size_t)n);
    return k < 0 ? -(int64_t)errno : (int64_t)k;
}
/* 1 when fd is a terminal; its width in columns, or 0 when it reports none */
int64_t lxllib_isatty(int64_t fd) { return isatty((int)fd); }
int64_t lxllib_term_cols(int64_t fd) {
    struct winsize w;
    if (ioctl((int)fd, TIOCGWINSZ, &w) != 0 || w.ws_col == 0 || w.ws_row == 0) return 0;
    return w.ws_col;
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
int64_t lxllib_peek_i64(const void* p, int64_t i) { return ((const int64_t*)p)[i]; }
void lxllib_poke_i64(void* p, int64_t i, int64_t v) { ((int64_t*)p)[i] = v; }
uint64_t lxllib_peek_u64(const void* p, int64_t i) { return ((const uint64_t*)p)[i]; }
void lxllib_poke_u64(void* p, int64_t i, uint64_t v) { ((uint64_t*)p)[i] = v; }
void lxllib_copy_in(void* dst, int64_t at, const void* src, int64_t n) { memcpy((char*)dst + at, src, (size_t)n); }
void lxllib_copy_out(void* dst, const void* src, int64_t at, int64_t n) { memcpy(dst, (const char*)src + at, (size_t)n); }
typedef int64_t (*lxllib_jit4_fn)(void*, void*, void*, int64_t);
int64_t lxllib_call_jit4(const void* code, void* a0, void* a1, void* a2, int64_t a3) {
    return ((lxllib_jit4_fn)(uintptr_t)code)(a0, a1, a2, a3);
}
int64_t lxllib_ptr_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_bytes_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_i32_addr(const void* p) { return (int64_t)(uintptr_t)p; }
int64_t lxllib_u32_addr(const void* p) { return (int64_t)(uintptr_t)p; }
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
/* LXL_HASH_SEED=n: a fixed hash key instead of the per-process random one, for benchmark runs
   that must hash identically over repeated runs and in both backends. Off by default: without
   the variable, or with an empty or non-numeric value, the random key below is used. n is
   decimal; the second word is n through the splitmix64 finalizer. */
static int rt_hash_seed_env(unsigned char* k) {
    const char* s = getenv("LXL_HASH_SEED");
    if (!s || *s < '0' || *s > '9') return 0;
    uint64_t w0 = 0, w1;
    while (*s >= '0' && *s <= '9') { w0 = w0 * 10 + (uint64_t)(*s - '0'); s++; }
    w1 = w0 + 0x9e3779b97f4a7c15ULL;
    w1 = (w1 ^ (w1 >> 30)) * 0xbf58476d1ce4e5b9ULL;
    w1 = (w1 ^ (w1 >> 27)) * 0x94d049bb133111ebULL;
    w1 ^= w1 >> 31;
    for (int j = 0; j < 8; j++) { k[j] = (uint8_t)(w0 >> (8 * j)); k[8 + j] = (uint8_t)(w1 >> (8 * j)); }
    return 1;
}
/* lib math's bitsOf and fromBits (math.lxl): a double's IEEE 754 bits as an int and back, as they
   are in memory (math keeps its NaN rules). */
int64_t lxllib_float_bits(double x) { int64_t b; memcpy(&b, &x, 8); return b; }
double lxllib_float_from_bits(int64_t b) { double x; memcpy(&x, &b, 8); return x; }
/* lib std's hash key (std.lxl, "keyed hashing"): the 16 random bytes the kernel gives every
   process (AT_RANDOM, no system call); std derives its key from them. Without AT_RANDOM (never
   on Linux since 2.6.29) getrandom fills them. Word i, 0 or 1. */
uint64_t lxllib_hash_key(int64_t i) {
    static unsigned char k[16];
    static bool got;
    if (!got) {
        if (!rt_hash_seed_env(k)) {
            const unsigned char* r = (const unsigned char*)getauxval(AT_RANDOM);
            if (r) memcpy(k, r, 16);
            else if (getrandom(k, 16, 0) != 16) {}
        }
        got = true;
    }
    uint64_t w;
    memcpy(&w, k + (i & 1) * 8, 8);
    return w;
}
/* lib hash's crc32c (hash.lxl): the CRC32C (Castagnoli) of n bytes at p, continuing crc (0 to
   start). SSE4.2's crc32 instruction, which computes exactly this CRC, 8 bytes a step; x86-64-v3,
   which programs require (rt_cpu_check), includes SSE4.2. */
__attribute__((target("sse4.2")))       /* the compiler's own build (build.sh) has no -march */
uint32_t lxllib_hash_crc32c(const void* p, int64_t n, uint32_t crc) {
    const unsigned char* b = (const unsigned char*)p;
    uint64_t c = (uint32_t)~crc;
    for (; n >= 8; b += 8, n -= 8) {
        uint64_t w;
        memcpy(&w, b, 8);
        c = __builtin_ia32_crc32di(c, w);
    }
    uint32_t c32 = (uint32_t)c;
    for (; n > 0; b++, n--) c32 = __builtin_ia32_crc32qi(c32, *b);
    return ~c32;
}

static inline int rt_has_shani(void) { return (rt_hw_caps & RT_HW_BIT(HW_SHANI)) != 0; }

typedef int rt_v4si __attribute__((vector_size(16)));
typedef long long rt_v2di __attribute__((vector_size(16)));
typedef char rt_v16qi __attribute__((vector_size(16)));
static inline rt_v4si rt_loadu128(const void* p) { rt_v4si v; memcpy(&v, p, 16); return v; }
static inline void rt_storeu128(void* p, rt_v4si v) { memcpy(p, &v, 16); }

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

#if !defined(__clang__)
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
#else
int64_t lxllib_sha512_chunks8(const uint8_t* data, int64_t chunk_len, int64_t is384, uint8_t* out) {
    (void)data; (void)chunk_len; (void)is384; (void)out;
    return 0;
}
#endif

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

static inline void rt_zeroize(void* p, size_t n) {
    volatile uint8_t* vp = (volatile uint8_t*)p;
    for (size_t i = 0; i < n; i++) vp[i] = 0;
    __asm__ volatile("" : : "r"(p) : "memory");
}
void lxllib_zeroize(void* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n);
}
void lxllib_zeroize_u32(uint32_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 4);
}
void lxllib_zeroize_u64(uint64_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 8);
}
void lxllib_zeroize_i32(int32_t* p, int64_t n) {
    if (!p || n <= 0) return;
    rt_zeroize(p, (size_t)n * 4);
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
static inline void rt_aes192_step(rt_v2di* a, rt_v2di* b, rt_v2di kg) {
    rt_v2di k1 = *a;
    rt_v2di k2 = *b;
    rt_v2di t1 = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)kg, 0x55);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= __builtin_ia32_pslldqi128(k1, 32);
    k1 ^= t1;
    rt_v2di t2 = (rt_v2di)__builtin_ia32_pshufd((rt_v4si)k1, 0xff);
    k2 ^= __builtin_ia32_pslldqi128(k2, 32);
    k2 ^= t2;
    *a = k1;
    *b = k2;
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
    } else if (key_len == 24) {
        *rounds_out = 12;
        rt_v2di k1 = (rt_v2di)rt_loadu128(key);
        uint8_t tail[16];
        memset(tail, 0, 16);
        memcpy(tail, key + 16, 8);
        rt_v2di k2 = (rt_v2di)rt_loadu128(tail);
        rt_zeroize(tail, sizeof(tail));
        uint64_t lo2 = 0;
        rt_storeu128(rk_out + 0, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 16, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x01)); rt_storeu128(rk_out + 24, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 40, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x02)); rt_storeu128(rk_out + 48, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 64, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x04)); rt_storeu128(rk_out + 72, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 88, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x08)); rt_storeu128(rk_out + 96, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 112, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x10)); rt_storeu128(rk_out + 120, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 136, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x20)); rt_storeu128(rk_out + 144, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 160, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x40)); rt_storeu128(rk_out + 168, (rt_v4si)k1); memcpy(&lo2, &k2, 8); memcpy(rk_out + 184, &lo2, 8);
        rt_aes192_step(&k1, &k2, __builtin_ia32_aeskeygenassist128(k2, 0x80)); rt_storeu128(rk_out + 192, (rt_v4si)k1);
        rt_zeroize(&lo2, sizeof(lo2));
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
static inline rt_v2di rt_aes_dec1(const uint8_t* rk, int64_t rounds, rt_v2di b) {
    b ^= (rt_v2di)rt_loadu128(rk);
    for (int64_t r = 1; r < rounds; r++) {
        b = __builtin_ia32_aesdec128(b, (rt_v2di)rt_loadu128(rk + r * 16));
    }
    return __builtin_ia32_aesdeclast128(b, (rt_v2di)rt_loadu128(rk + rounds * 16));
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

#if !defined(__clang__)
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
#else
static int64_t rt_aes_ctr_vaes(const uint8_t* rk, int64_t rounds, rt_v4si* ctr_p,
                               const uint8_t* src, uint8_t* dst, int64_t len) {
    (void)rk; (void)rounds; (void)ctr_p; (void)src; (void)dst; (void)len;
    return 0;
}
static rt_v2di rt_ghash_update_vp(rt_v2di y, const uint8_t* htab, const uint8_t* data,
                                  int64_t len, int64_t* off_out) {
    (void)htab; (void)data; (void)len;
    *off_out = 0;
    return y;
}
#endif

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
        rt_zeroize(mask, sizeof(mask));
    }
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_init_enc(const uint8_t* key, int64_t key_len, uint8_t* rk_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, rk_out, &rounds)) return 0;
    memcpy(rk_out + 240, &rounds, 8);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_init_dec(const uint8_t* key, int64_t key_len, uint8_t* rk_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    uint8_t enc[240];
    if (!rt_aes_expand_enc(key, key_len, enc, &rounds)) return 0;
    rt_storeu128(rk_out, rt_loadu128(enc + rounds * 16));
    for (int64_t r = 1; r < rounds; r++) {
        rt_v2di inv = __builtin_ia32_aesimc128((rt_v2di)rt_loadu128(enc + (rounds - r) * 16));
        rt_storeu128(rk_out + r * 16, (rt_v4si)inv);
    }
    rt_storeu128(rk_out + rounds * 16, rt_loadu128(enc));
    memcpy(rk_out + 240, &rounds, 8);
    rt_zeroize(enc, sizeof(enc));
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_enc_block(const uint8_t* rk_state, const uint8_t* src, uint8_t* dst) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    memcpy(&rounds, rk_state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;
    rt_v2di out = rt_aes_enc1(rk_state, rounds, (rt_v2di)rt_loadu128(src));
    rt_storeu128(dst, (rt_v4si)out);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_dec_block(const uint8_t* rk_state, const uint8_t* src, uint8_t* dst) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    memcpy(&rounds, rk_state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;
    rt_v2di out = rt_aes_dec1(rk_state, rounds, (rt_v2di)rt_loadu128(src));
    rt_storeu128(dst, (rt_v4si)out);
    return 1;
}

__attribute__((target("aes,pclmul,ssse3,sse4.1")))
int64_t lxllib_aes_gcm_init(const uint8_t* key, int64_t key_len, uint8_t* state_out) {
    if (!rt_has_aesni()) return 0;
    int64_t rounds = 0;
    if (!rt_aes_expand_enc(key, key_len, state_out, &rounds)) return 0;
    memcpy(state_out + 240, &rounds, 8);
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
    memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;

    uint8_t j0_bytes[16];
    for (int i = 0; i < 12; i++) j0_bytes[i] = nonce[i];
    j0_bytes[12] = 0; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 1;
    rt_v2di tag_mask = rt_aes_enc1(state, rounds, (rt_v2di)rt_loadu128(j0_bytes));

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);
    rt_zeroize(j0_bytes, sizeof(j0_bytes));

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
    memcpy(&rounds, state + 240, 8);
    if (rounds != 10 && rounds != 12 && rounds != 14) return 0;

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
    if (eq != 0xffffu) {
        rt_zeroize(j0_bytes, sizeof(j0_bytes));
        return -1;
    }

    j0_bytes[12] = 2; j0_bytes[13] = 0; j0_bytes[14] = 0; j0_bytes[15] = 0;
    rt_v4si ctr_le = rt_loadu128(j0_bytes);
    rt_zeroize(j0_bytes, sizeof(j0_bytes));
    if (ct_len > 0) rt_aes_ctr_crypt(state, rounds, ctr_le, ct, dst, ct_len);
    return 1;
}
/* clock: 0 realtime, 1 monotonic; nanoseconds */
static int64_t rt_now_cached;
static uint32_t rt_exp_skips;
static int64_t rt_wall_sec_cached, rt_wall_sec_mono;
int64_t lxl_clock_ns(int64_t which) {
    struct timespec t;
    clock_gettime(which ? CLOCK_MONOTONIC : CLOCK_REALTIME, &t);
    int64_t ns = (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
    if (which) { rt_now_cached = ns; rt_exp_skips = 0; }
    return ns;
}
int64_t lxllib_clock_coarse_sec(void) {
    int64_t now = rt_now_cached;
    if (!rt_wall_sec_cached || !now || (uint64_t)(now - rt_wall_sec_mono) > 20000000ULL) {
        struct timespec m, w;
        clock_gettime(CLOCK_MONOTONIC, &m);
        clock_gettime(CLOCK_REALTIME, &w);
        rt_now_cached = rt_wall_sec_mono = (int64_t)m.tv_sec * 1000000000 + m.tv_nsec;
        rt_wall_sec_cached = (int64_t)w.tv_sec;
    }
    return rt_wall_sec_cached;
}
void* lxl_getcwd(void) {
    static char buf[4096];
    return getcwd(buf, sizeof buf);
}

/* ---- tasks (lib/task.lxl; design/concurrency.md, stage C1a)
   Stackful coroutines on one thread, scheduled cooperatively from a FIFO run queue. Every
   suspension goes through rt_park; a task that parks with no other task runnable is a deadlock
   (exit 14), since nothing else can wake it. rt_ctx_swap saves the callee-saved registers, the
   SSE and x87 control words and the stack pointer, and resumes another task where it saved its
   own. The drop-action stack and the C string copies are per task (swapped by rt_switch), so a
   task that parks inside a drop or a callback does not mix its actions with another's. With
   ASan the switches are announced (__sanitizer_start/finish_switch_fiber). */

void rt_ctx_swap(void** save, void* to);
__asm__(".text\n.globl rt_ctx_swap\n.type rt_ctx_swap,@function\nrt_ctx_swap:\n"
        "\tpushq %rbp\n\tpushq %rbx\n\tpushq %r12\n\tpushq %r13\n\tpushq %r14\n\tpushq %r15\n"
        "\tsubq $8, %rsp\n\tstmxcsr (%rsp)\n\tfnstcw 4(%rsp)\n\tmovq %rsp, (%rdi)\n\tmovq %rsi, %rsp\n"
        "\tldmxcsr (%rsp)\n\tfldcw 4(%rsp)\n\taddq $8, %rsp\n"
        "\tpopq %r15\n\tpopq %r14\n\tpopq %r13\n\tpopq %r12\n\tpopq %rbx\n\tpopq %rbp\n\tret\n"
        ".size rt_ctx_swap, .-rt_ctx_swap\n");

static rt_task *rt_rq_head, *rt_rq_tail;   /* runnable tasks, first to run first */
static rt_task* rt_dead;                   /* a finished task, released by the next one to run */
static rt_task* rt_from;                   /* the task the running one was resumed from */
typedef struct rt_shared rt_shared;
static rt_shared* rt_with_top;             /* the innermost open Shared.with (no task may park) */
static char* rt_stk_free;                  /* stacks for reuse, linked through their lowest word */
static int rt_nstk_free;
static int64_t rt_ntasks;                  /* started tasks not yet finished (task.workers refuses to fork) */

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
    } else {
        s = mmap(0, RT_STACK + RT_GUARD, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
        if (s == MAP_FAILED) rt_trap(2, "out of memory (a task's stack)", "runtime");
        mprotect(s, RT_GUARD, PROT_NONE);
    }
#if defined(__SANITIZE_ADDRESS__)
    ASAN_UNPOISON_MEMORY_REGION(s + RT_GUARD, RT_STACK);
    __lsan_register_root_region(s + RT_GUARD, RT_STACK);   /* a parked task's locals are reachable */
#endif
    return s;
}
static void rt_stack_put(char* s) {
#if defined(__SANITIZE_ADDRESS__)
    __lsan_unregister_root_region(s + RT_GUARD, RT_STACK);
#endif
    if (rt_nstk_free >= 256) { munmap(s, RT_STACK + RT_GUARD); return; }
    *(char**)(s + RT_GUARD) = rt_stk_free;
    rt_stk_free = s;
    rt_nstk_free++;
}
static void rt_release(rt_task* t) { if (--t->refs == 0) rt_free(t); }
/* A finished task's stack and buffers, once another task runs. */
static void rt_reap(rt_task* t) {
    rt_stack_put(t->stk);
    free(t->ds);
    free(t->ctmp);
    rt_release(t);
}
/* What a task does first when it runs again after a switch. */
#if defined(__SANITIZE_ADDRESS__)
static char* rt_root_lo;   /* while another task runs: the low end of main's stack, a root region */
#endif
static void rt_resumed(void) {
#if defined(__SANITIZE_ADDRESS__)
    const void* bot;
    size_t sz;
    __sanitizer_finish_switch_fiber(rt_cur->fake, &bot, &sz);
    if (rt_from && !rt_from->stk) { rt_from->sbot = bot; rt_from->ssz = sz; }
    if (rt_cur == &rt_root && rt_root_lo) {
        __lsan_unregister_root_region(rt_root_lo, (size_t)(rt_stack_top - rt_root_lo));
        rt_root_lo = 0;
    }
#endif
    if (rt_dead) { rt_task* d = rt_dead; rt_dead = 0; rt_reap(d); }
}
static void rt_switch(rt_task* to, bool dying) {
    rt_task* me = rt_cur;
    me->ds = rt_ds; me->dn = rt_dn; me->dcap = rt_dcap;
    me->ctmp = rt_ctmp; me->nctmp = rt_nctmp; me->cctmp = rt_cctmp;
    rt_ds = to->ds; rt_dn = to->dn; rt_dcap = to->dcap;
    rt_ctmp = to->ctmp; rt_nctmp = to->nctmp; rt_cctmp = to->cctmp;
    rt_cur = to;
    rt_from = me;
#if defined(__SANITIZE_ADDRESS__)
    if (me == &rt_root) {   /* main's stack is scanned for leaks only while it runs: register it */
        rt_root_lo = (char*)__builtin_frame_address(0) - 4096;
        __lsan_register_root_region(rt_root_lo, (size_t)(rt_stack_top - rt_root_lo));
    }
    __sanitizer_start_switch_fiber(dying ? 0 : &me->fake, to->stk ? to->stk + RT_GUARD : to->sbot,
                                   to->stk ? (size_t)RT_STACK : to->ssz);
#else
    (void)dying;
#endif
    rt_ctx_swap(&me->sp, to->sp);
    rt_resumed();
}
static void rt_wake(rt_task* t) {
    if (t->state == RT_PARKED) { t->state = RT_RUN; rt_enqueue(t); }
}

/* ---- the event loop (stage C1b): timers and sockets
   A task that parks with a deadline (task.sleep, or a cancellable wait inside task.within) has a
   timer: an entry in a binary heap ordered by (deadline, order of parking). A task waiting for a
   socket is in rt_fds[fd]; every socket is registered with epoll once, edge-triggered, when it is
   made, and an operation parks only after EAGAIN, so an edge always follows. When no task is
   runnable, rt_poll wakes the tasks whose timers have expired and waits in epoll_wait (or, with
   no socket waited for, nanosleep) until the nearest deadline or a ready socket. With no timer
   and no task waiting for a socket, nothing can wake any task: a deadlock (exit 14). Every 64
   switches it also looks without waiting, so tasks that keep each other runnable do not starve
   the sockets and timers. */
enum { RT_WOK = 0, RT_WCANCEL = 1, RT_WTIMEOUT = 3 };
/* reg: 0 not in the epoll set, 1 a socket of lib/net (counted in rt_nreg), 2 a C library's
   descriptor (lxllib_fd_wait; registered until the library closes it). lazy: a listener, put in
   the set at its first wait, so that one made before task.workers is in no set in the parent
   and each worker registers it in its own. */
/* hup, hupmode, gone, halves: the server's additions (stage S1, at the end of this file). */
typedef struct { rt_task *rd, *wr; uint8_t reg, lazy; rt_task* hup; uint8_t hupmode, gone, halves; } rt_fdw;
static rt_fdw* rt_fds;                     /* by descriptor: the tasks waiting to read and to write */
static int64_t rt_nfds;
static int rt_epfd = -1;
static int64_t rt_nreg;                    /* sockets of lib/net in the epoll set */
#define RT_SIG_TAG (~(uint64_t)1)           /* the epoll data of the signal watch's signalfd */
static void rt_sig_read(void);
static void rt_hup_seen(int64_t fd, uint32_t e);
static int64_t rt_nio;                     /* tasks waiting for a socket */
static int64_t rt_nsig;                    /* bindings of signals to cancellation: the loop reads the signalfd */
static int64_t rt_njobs;                   /* tasks parked in a blocking C call on the helper pool */
#define RT_POOL_TAG (~(uint64_t)0)          /* the epoll data of the helper pool's eventfd */
static void rt_pool_drain(bool rd);
static int rt_pool_check(int ms);
static int rt_pool_asleep;
static rt_task** rt_heap;                  /* the timers */
static int64_t rt_nheap, rt_cheap;
static uint64_t rt_tseq;
static unsigned rt_ticks;

static int64_t rt_mono(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    int64_t ns = (int64_t)t.tv_sec * 1000000000 + t.tv_nsec;
    rt_now_cached = ns;
    rt_exp_skips = 0;
    return ns;
}
/* The monotonic time ms milliseconds from now, short of RT_NEVER. */
static int64_t rt_after(int64_t ms) {
    int64_t now = rt_mono();
    if (ms <= 0) return now;
    return ms >= (RT_NEVER - 1 - now) / 1000000 ? RT_NEVER - 1 : now + ms * 1000000;
}
static inline bool rt_expired(void) {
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
/* Makes runnable the tasks whose timers have expired and whose sockets are ready. With block,
   waits until there is a runnable task; when nothing can make one, stops with a deadlock at w. */
static void rt_poll(bool block, const char* w) {
    struct epoll_event ev[256];
    for (;;) {
        int64_t wait = block && !rt_rq_head ? -1 : 0;   /* ns; -1: until a socket is ready */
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
        if (wait < 0 && !rt_nio && !rt_nsig && !rt_njobs) rt_trap(14, "deadlock: every task is parked", w);
        if (rt_nio || rt_nsig || rt_njobs) {
            int ms = wait < 0 ? -1 : wait > (int64_t)INT32_MAX * 1000000 ? INT32_MAX
                   : (int)(wait / 1000000 + (wait % 1000000 != 0));
            if (rt_njobs) ms = rt_pool_check(ms);
            int n = rt_nio || rt_nsig || ms ? epoll_wait(rt_epfd, ev, 256, ms) : 0;
            __atomic_store_n(&rt_pool_asleep, 0, __ATOMIC_RELAXED);
            for (int i = 0; i < n; i++) {
                if (ev[i].data.u64 == RT_POOL_TAG) { rt_pool_drain(true); continue; }
                if (ev[i].data.u64 == RT_SIG_TAG) { rt_sig_read(); continue; }
                int64_t fd = (int64_t)ev[i].data.u64;
                uint32_t e = ev[i].events;
                if (fd >= rt_nfds) continue;
                if (e & (EPOLLRDHUP | EPOLLHUP | EPOLLERR)) rt_hup_seen(fd, e);
                if (rt_fds[fd].rd && (e & (EPOLLIN | EPOLLRDHUP | EPOLLHUP | EPOLLERR))) rt_wake(rt_fds[fd].rd);
                if (rt_fds[fd].wr && (e & (EPOLLOUT | EPOLLHUP | EPOLLERR))) rt_wake(rt_fds[fd].wr);
            }
        } else if (wait > 0) {
            struct timespec d = {wait / 1000000000, wait % 1000000000};
            nanosleep(&d, 0);
        }
        if (!block || rt_rq_head) return;
    }
}
/* The task to run next: the run queue's first, after a look at the timers and sockets every 64
   switches; when the queue is empty, after waiting for one. */
static rt_task* rt_next(const char* w) {
    if ((rt_nio | rt_nsig | rt_nheap | rt_njobs) && (++rt_ticks & 63) == 0) rt_poll(false, w);
    rt_task* t = rt_dequeue();
    if (!t) { rt_poll(true, w); t = rt_dequeue(); }
    return t;
}
/* Suspends the running task until rt_wake, its timer at `at` (RT_NEVER: none) or, when
   cancellable, rt_cancel: RT_WOK, RT_WTIMEOUT or RT_WCANCEL. */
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
    if (nx != me) rt_switch(nx, false);
    if (me->hidx) rt_timer_del(me);
    me->cancellable = false;
    return cancellable && me->cancelled ? RT_WCANCEL : me->why;
}
static void rt_park(bool cancellable, const char* w) { rt_park_until(cancellable, RT_NEVER, w); }
/* Every operation that can park checks first that no Shared.with is open (exit 13); w is the
   user's call. Defined with Shared below. */
static void rt_nopark(const char* w);
/* Cancels t and every unfinished task of the scopes it has open. */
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
    while (t->forgotten && r) { void* x = r; r = 0; t->resdrop(x); }   /* nobody will wait for it */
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
    rt_switch(nx, true);
    __builtin_unreachable();
}

void* lxllib_task_scope_open(void) {
    rt_scope* s = rt_alloc(sizeof *s);
    s->owner = rt_cur; s->outer = rt_cur->scopes; s->tasks = s->last = 0; s->live = 0; s->closing = false;
    rt_cur->scopes = s;
    return s;
}
/* Parks (not cancellable) until every task of the scope has finished. */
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
    *--top = 0;                                 /* rt_task_boot's return address: it never returns */
    *--top = (uint64_t)(uintptr_t)rt_task_boot;
    for (int i = 0; i < 6; i++) *--top = 0;     /* rbp rbx r12 r13 r14 r15 */
    *--top = (uint64_t)mx | (uint64_t)cw << 32;
    t->sp = top;
    rt_enqueue(t);
    return t;
}
/* 0 when t is done, 1 when the waiting task was cancelled, 2 when t is an abandoned promise, 3
   when the waiting task's deadline passed. */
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
/* The index of a future in ts[0..n) that is done; -1 when the waiting task was cancelled, -2 when
   its deadline passed. */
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
/* The future t is dropped: its task is cancelled, and its result dropped once there is one. */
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
/* Cancels t's task and parks (not cancellable) until it has finished; then drops the future. */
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
/* The result box of the finished t; the future is gone. */
void* lxllib_task_take(void* p) {
    rt_task* t = p;
    void* r = t->res;
    t->res = 0;
    rt_release(t);
    return r;
}
/* 0, or 1 when the task is cancelled, 3 when its deadline has passed. */
/* An explicit yield looks at the timers and sockets every time (without waiting), not every
   64 switches: it asks for the others to run, and a task that is woken by a socket is one of
   them (a long computation yielding now and then lets a waiting client in at once). */
int64_t lxllib_task_yield(const char* w) {
    rt_nopark(w);
    if (rt_cur->hup_chk_fd) rt_hup_flush(rt_cur);
    if (rt_nio | rt_nsig | rt_nheap | rt_njobs) rt_poll(false, w);
    if (rt_rq_head) {
        rt_enqueue(rt_cur);
        rt_switch(rt_dequeue(), false);
    }
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
int64_t lxllib_task_cancelled(void) { return rt_cur->cancelled; }
/* The bytes of stack the running task has left below the caller's frame (task.stackLeft): a task's
   down to its guard page, the root task's down to the stack limit (RLIMIT_STACK) under main's first
   frame. A program that recurses on input checks it to fail gracefully before an overflow (exit 4). */
int64_t lxllib_task_stack_left(void) {
    char* sp = (char*)__builtin_frame_address(0);
    if (rt_cur->stk) return (int64_t)(sp - (rt_cur->stk + RT_GUARD));
    return (int64_t)rt_stack_max - (int64_t)(rt_stack_top - sp);
}
/* What every library call that can park checks first, whether or not it parks: exit 13 inside
   Shared.with; then 1 when the task is cancelled, 3 when its deadline has passed, else 0. */
int64_t lxllib_task_check(const char* w) {
    rt_nopark(w);
    return rt_cur->cancelled ? 1 : rt_expired() ? 3 : 0;
}
/* Parks for ms milliseconds: 0, or 1 when cancelled, 3 when the task's deadline comes first. */
int64_t lxllib_task_sleep(int64_t ms, const char* w) {
    int64_t c = lxllib_task_check(w);
    if (c || ms <= 0) return c;
    int64_t at = rt_after(ms), dl = rt_cur->deadline;
    int r = rt_park_until(true, at < dl ? at : dl, w);
    return r == RT_WTIMEOUT && at <= dl ? 0 : r;
}
/* task.within: the deadline ms milliseconds from now, if it is earlier than the task's; the old
   one, which lxllib_task_restore puts back. Tasks started meanwhile inherit it. */
int64_t lxllib_task_within(int64_t ms) {
    int64_t old = rt_cur->deadline, at = rt_after(ms);
    if (at < old) rt_cur->deadline = at;
    return old;
}
void lxllib_task_restore(int64_t old) { rt_cur->deadline = old; }

/* ---- sockets (lib/net.lxl): non-blocking TCP sockets, registered with epoll when made. An
   address is a family (4 or 6), 16 bytes (an IPv4 address in the first 4) and a port. Results
   are a count or a descriptor, or -errno. Writes use MSG_NOSIGNAL: a closed peer is EPIPE, never
   SIGPIPE. */
/* rt_fds has room for fd. */
static void rt_fd_table(int64_t fd) {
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
/* The runtime's own descriptors (the epoll set, the signalfd, the helper pool's eventfd) live
   for the whole process. They must not take 0-2, which a program may start with closed, nor a
   number a program opens itself (a shell's `exec 3>f`): a program owns 0, 1, 2 and everything
   it opens from 3 up, however high it opens (an applet that takes 4096 explicitly included).
   So each is moved with F_DUPFD_CLOEXEC to the top of the descriptor range: RLIMIT_NOFILE
   less RT_FD_GAP, so that the program's own descriptors stay below them. A small limit
   (hush's `ulimit -n 100`) puts the range just below it instead, and a limit of RT_FD_GAP + 3
   or less leaves the runtime only what the program has not taken: at an absurdly small limit
   a collision is unavoidable, and the runtime takes the highest few. With RLIM_INFINITY there
   is no top, so RT_FD_TOP is it. When the move fails (the descriptor table is full) the
   original stays: the old behaviour, still close-on-exec. */
#define RT_FD_TOP 65536
#define RT_FD_GAP 8
static int rt_fd_base(void) {
    struct rlimit rl;
    if (getrlimit(RLIMIT_NOFILE, &rl) != 0 || rl.rlim_cur == RLIM_INFINITY || rl.rlim_cur > 2147483647L)
        return RT_FD_TOP;
    int hi = rl.rlim_cur > RT_FD_GAP ? (int)rl.rlim_cur - RT_FD_GAP : 3;
    return hi < 3 ? 3 : hi;
}
static int rt_fd_high(int fd) {
    if (fd < 0) return fd;
    int base = rt_fd_base();
    if (fd >= base) return fd;
    int n = fcntl(fd, F_DUPFD_CLOEXEC, base);
    if (n < 0) { fcntl(fd, F_SETFD, FD_CLOEXEC); return fd; }
    close(fd);
    return n;
}
/* The epoll set exists and rt_fds has room for fd: 0, or -errno. */
static int rt_fd_room(int64_t fd) {
    if (rt_epfd < 0) {
        int e = epoll_create1(EPOLL_CLOEXEC);
        if (e < 0) return -errno;
        rt_epfd = rt_fd_high(e);
    }
    rt_fd_table(fd);
    return 0;
}
static int64_t rt_net_new(int fd) {
    int r = rt_fd_room(fd);
    if (r < 0) { close(fd); return r; }
    struct epoll_event ev = {.events = EPOLLIN | EPOLLOUT | EPOLLRDHUP | EPOLLET, .data.u64 = (uint64_t)fd};
    if (epoll_ctl(rt_epfd, EPOLL_CTL_ADD, fd, &ev) != 0) { int e = errno; close(fd); return -e; }
    rt_fds[fd].reg = 1;
    rt_fds[fd].lazy = 0;
    rt_fds[fd].hup = 0;
    rt_fds[fd].hupmode = rt_fds[fd].gone = rt_fds[fd].halves = 0;
    rt_nreg++;
    return fd;
}
static socklen_t rt_net_sa(int64_t fam, const uint8_t* a, int64_t port, struct sockaddr_storage* ss) {
    memset(ss, 0, sizeof *ss);
    if (fam == 6) {
        struct sockaddr_in6* s = (struct sockaddr_in6*)ss;
        s->sin6_family = AF_INET6;
        s->sin6_port = htons((uint16_t)port);
        memcpy(&s->sin6_addr, a, 16);
        return sizeof *s;
    }
    struct sockaddr_in* s = (struct sockaddr_in*)ss;
    s->sin_family = AF_INET;
    s->sin_port = htons((uint16_t)port);
    memcpy(&s->sin_addr, a, 4);
    return sizeof *s;
}
/* A listening socket (SO_REUSEADDR; with reuseport also SO_REUSEPORT) bound to the address. It
   is put in the epoll set at its first wait (lazy), not here. */
int64_t lxllib_net_listen(int64_t fam, const uint8_t* a, int64_t port, int64_t backlog, int64_t reuseport) {
    struct sockaddr_storage ss;
    socklen_t n = rt_net_sa(fam, a, port, &ss);
    int fd = socket(ss.ss_family, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -errno;
    int one = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one) != 0 ||
        (reuseport && setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, sizeof one) != 0) ||
        bind(fd, (struct sockaddr*)&ss, n) != 0 || listen(fd, (int)backlog) != 0) {
        int e = errno;
        close(fd);
        return -e;
    }
    rt_fd_table(fd);
    rt_fds[fd].reg = 0;
    rt_fds[fd].lazy = 1;
    return fd;
}
/* A socket connecting to the address; *pending is 1 while the connection is in progress (the
   socket becomes writable when it is done, and lxllib_net_soerror tells how it went). */
int64_t lxllib_net_connect(int64_t fam, const uint8_t* a, int64_t port, int64_t* pending) {
    struct sockaddr_storage ss;
    socklen_t n = rt_net_sa(fam, a, port, &ss);
    int fd = socket(ss.ss_family, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -errno;
    *pending = 0;
    if (connect(fd, (struct sockaddr*)&ss, n) != 0) {
        int e = errno;
        if (e != EINPROGRESS) { close(fd); return -e; }
        *pending = 1;
    }
    return rt_net_new(fd);
}
int accept4(int fd, struct sockaddr* a, socklen_t* n, int flags);   /* _GNU_SOURCE in <sys/socket.h> */
int sched_getaffinity(pid_t pid, size_t n, void* mask);              /* _GNU_SOURCE in <sched.h> */
int64_t lxllib_net_accept(int64_t fd) {
    int c = accept4((int)fd, 0, 0, SOCK_NONBLOCK | SOCK_CLOEXEC);
    return c < 0 ? -errno : rt_net_new(c);
}
int64_t lxllib_net_read(int64_t fd, void* b, int64_t n) {
    ssize_t r = read((int)fd, b, (size_t)n);
    return r < 0 ? -errno : r;
}
int64_t lxllib_net_write(int64_t fd, const void* b, int64_t n) {
    ssize_t r = send((int)fd, b, (size_t)n, MSG_NOSIGNAL);
    return r < 0 ? -errno : r;
}
/* The local (peer 0) or remote address into out[0..19): the family (4, 6, or 1 for a Unix socket,
   whose port and address bytes stay 0), the port (big-endian), 16 address bytes. */
int64_t lxllib_net_addr(int64_t fd, int64_t peer, uint8_t* out) {
    struct sockaddr_storage ss;
    socklen_t n = sizeof ss;
    if ((peer ? getpeername((int)fd, (struct sockaddr*)&ss, &n) : getsockname((int)fd, (struct sockaddr*)&ss, &n)) != 0)
        return -errno;
    memset(out, 0, 19);
    if (ss.ss_family == AF_UNIX) { out[0] = 1; return 0; }   /* no port or address bytes */
    if (ss.ss_family == AF_INET6) {
        struct sockaddr_in6* s = (struct sockaddr_in6*)&ss;
        out[0] = 6;
        memcpy(out + 1, &s->sin6_port, 2);
        memcpy(out + 3, &s->sin6_addr, 16);
    } else {
        struct sockaddr_in* s = (struct sockaddr_in*)&ss;
        out[0] = 4;
        memcpy(out + 1, &s->sin_port, 2);
        memcpy(out + 3, &s->sin_addr, 4);
    }
    return 0;
}
int64_t lxllib_net_nodelay(int64_t fd, int64_t on) {
    int v = on != 0;
    return setsockopt((int)fd, IPPROTO_TCP, TCP_NODELAY, &v, sizeof v) != 0 ? -errno : 0;
}
/* The outcome of a connect in progress (SO_ERROR): 0 or an errno. */
int64_t lxllib_net_soerror(int64_t fd) {
    int v = 0;
    socklen_t n = sizeof v;
    return getsockopt((int)fd, SOL_SOCKET, SO_ERROR, &v, &n) != 0 ? errno : v;
}
int64_t lxllib_net_shutdown(int64_t fd, int64_t how) { return shutdown((int)fd, (int)how) != 0 ? -errno : 0; }
/* Closing never parks (a socket is closed by its drop, also inside Shared.with). */
void lxllib_net_close(int64_t fd) {
    if (fd < rt_nfds) {
        rt_fds[fd].rd = rt_fds[fd].wr = 0;
        if (rt_fds[fd].reg == 1) rt_nreg--;
        rt_fds[fd].reg = rt_fds[fd].lazy = 0;
        rt_fds[fd].hup = 0;
        rt_fds[fd].hupmode = rt_fds[fd].gone = rt_fds[fd].halves = 0;
    }
    close((int)fd);
}
/* Parks until the socket is readable (dir 0) or writable (1): 0, or 1 when the task is
   cancelled, 3 when its deadline passes (both checked before parking too). */
int64_t lxllib_net_wait(int64_t fd, int64_t dir, const char* w) {
    rt_nopark(w);
    if (rt_cur->cancelled) return 1;
    if (rt_expired()) return 3;
    if (!rt_fds[fd].reg) {
        /* a listener's first wait. EPOLLEXCLUSIVE: of the processes waiting on one listener
           (made before task.workers), one is woken for a connection, not all */
        int r = rt_fd_room(fd);
        if (r < 0) return r;
        struct epoll_event ev = {.events = EPOLLIN | EPOLLET | EPOLLEXCLUSIVE, .data.u64 = (uint64_t)fd};
        if (epoll_ctl(rt_epfd, EPOLL_CTL_ADD, (int)fd, &ev) != 0) {
            ev.events = EPOLLIN | EPOLLET;      /* a kernel without it (before 4.5) */
            if (epoll_ctl(rt_epfd, EPOLL_CTL_ADD, (int)fd, &ev) != 0) return -errno;
        }
        rt_fds[fd].reg = 1;
        rt_nreg++;
    }
    if (dir) rt_fds[fd].wr = rt_cur; else rt_fds[fd].rd = rt_cur;
    rt_nio++;
    int r = rt_park_until(true, rt_cur->deadline, w);
    rt_nio--;
    if (dir) rt_fds[fd].wr = 0; else rt_fds[fd].rd = 0;   /* by index: rt_fds may have moved */
    return r;
}
/* Reads what has arrived, up to n bytes, parking until there is something: the count (0 at the
   end of the stream), -errno, or 0 with *stop 1 (cancelled) or 3 (the deadline passed). The
   native runtime does this through io_uring (unless LXL_URING=0); here it is always read and epoll. */
int64_t lxllib_net_recv(int64_t fd, void* b, int64_t n, const char* w, int64_t* stop) {
    *stop = 0;
    for (;;) {
        ssize_t k = read((int)fd, b, (size_t)n);
        if (k >= 0) return k;
        if (errno == EAGAIN) {
            int64_t r = lxllib_net_wait(fd, 0, w);
            if (r < 0) return r;
            if (r) { *stop = r; return 0; }
        } else if (errno != EINTR) return -errno;
    }
}
/* fs's file operations through io_uring: the native runtime's (unless LXL_URING=0). Here there is no
   ring: RT_NORING always, and fs makes the call itself on the helper pool. */
int64_t lxllib_file_op(int64_t op, int64_t fd, void* b, int64_t n, int64_t off, const char* w) {
    (void)op; (void)fd; (void)b; (void)n; (void)off; (void)w;
    return -((int64_t)1 << 40);
}
static int64_t rt_fd_until(int64_t ms, bool cancellable) {
    int64_t at = cancellable ? rt_cur->deadline : RT_NEVER;
    if (ms > 0 && rt_after(ms) < at) at = rt_after(ms);
    return at;
}
/* Parks until the descriptor fd, which a C library made and reads itself (libpq's socket, stage
   C1c), is readable (dir 0), writable (1) or either (2). It is armed one-shot in the epoll set
   each time, so readiness the library left unread is seen, and an idle one is never reported.
   With cancellable, the task's cancellation and deadline end the wait too; with ms >= 0, so do
   ms milliseconds. 0 ready, 1 cancelled, 3 a deadline or ms passed (as lxllib_net_wait), or
   -errno when epoll refuses fd. */
static void rt_fork_check(void);
int64_t lxllib_fd_wait(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    rt_nopark(w);
    rt_fork_check();
    if (cancellable && rt_cur->cancelled) return 1;
    if ((cancellable && rt_expired()) || ms == 0) return 3;
    int r = rt_fd_room(fd);
    if (r < 0) return r;
    struct epoll_event ev = {.events = (dir == 1 ? 0 : EPOLLIN | EPOLLRDHUP) | (dir ? EPOLLOUT : 0) | EPOLLONESHOT,
                             .data.u64 = (uint64_t)fd};
    if (epoll_ctl(rt_epfd, EPOLL_CTL_MOD, (int)fd, &ev) != 0 &&
        (errno != ENOENT || epoll_ctl(rt_epfd, EPOLL_CTL_ADD, (int)fd, &ev) != 0)) return -errno;
    if (rt_fds[fd].reg != 1) rt_fds[fd].reg = 2;
    if (dir != 1) rt_fds[fd].rd = rt_cur;
    if (dir != 0) rt_fds[fd].wr = rt_cur;
    rt_nio++;
    r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
    rt_nio--;
    if (rt_fds[fd].rd == rt_cur) rt_fds[fd].rd = 0;
    if (rt_fds[fd].wr == rt_cur) rt_fds[fd].wr = 0;
    return r;
}

/* ---- the helper pool (stage C1c): blocking C calls on helper threads
   A call of a blocking extern (SPEC 12) stores its arguments in slots on the calling task's
   stack and calls rt_blocking with the extern's thunk (bk1_<C name>, generated: it reads the
   slots, calls the C function and stores the result in the last slot). When nothing else could
   run meanwhile (no runnable task, no task waiting for a socket, a timer or another blocking
   call) the thunk runs inline. Otherwise the task parks, not cancellable, and a helper thread
   runs the thunk: the job (on the parked task's stack) is queued under a mutex, a helper takes
   it, runs the thunk with the task's errno, captures errno, puts the job on the done list and
   writes the pool's eventfd, which is in the event loop's epoll set; the scheduler then wakes
   the tasks of the done jobs, and each takes its errno back. A helper runs only C (the thunk
   and the C function): never Lexell code, the lxl allocator, reference counts or task structures.
   The helpers start with the first call that needs one, LXL_HELPERS of them (default 4, at
   most 64; 0: every blocking call runs inline), with every signal blocked, and wait for work
   until the process ends. */
typedef struct rt_job rt_job;
struct rt_job {
    void (*fn)(void*);              /* the thunk and its slots */
    void* a;
    int err;                        /* errno: the task's before the call, the helper's after */
    bool done;
    rt_task* t;
    rt_job* next;
};
static pthread_mutex_t rt_pool_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t rt_pool_cv = PTHREAD_COND_INITIALIZER;
static rt_job *rt_jq, *rt_jq_tail;         /* queued, first in first out (under rt_pool_mu) */
static rt_job* rt_jdone;                   /* finished, the latest first (under rt_pool_mu) */
static int rt_pool_idle;                   /* helpers waiting for a job (under rt_pool_mu) */
static int rt_pool_efd = -1;
static int rt_npool;                       /* helpers started; -1: none (LXL_HELPERS=0) */
/* Spinning (stage C1c): a short C call is done in a few microseconds, while putting a thread
   to sleep and waking it costs tens (55 us a round trip measured on WSL2). So a helper that
   finds no job looks again for RT_SPIN_NS before it sleeps, and the event loop, with no task to
   run but jobs out, looks at the done list for as long before it sleeps in epoll_wait. Neither
   spins when the process may use only one CPU (sched_getaffinity at the pool's start), where it
   would only delay the thread it waits for. A queued job wakes a sleeping helper only when the
   spinning ones are fewer than the jobs queued. */
#define RT_SPIN_NS 50000
static bool rt_pool_spins;
static int rt_pool_spinning;                /* helpers spinning for a job (atomic) */
static int rt_jqn;                          /* jobs queued (under the lock) */
static bool rt_pool_spin(void) {
    if (!rt_pool_spins) return false;
    int64_t t0 = rt_mono();
    for (int k = 1;; k++) {
        if (__atomic_load_n(&rt_jdone, __ATOMIC_ACQUIRE)) return true;
        __builtin_ia32_pause();
        if ((k & 63) == 0 && rt_mono() - t0 > RT_SPIN_NS) return false;
    }
}
static void rt_helper_spin(void) {
    if (!rt_pool_spins) return;
    __atomic_add_fetch(&rt_pool_spinning, 1, __ATOMIC_RELAXED);
    int64_t t0 = rt_mono();
    for (int k = 1;; k++) {
        if (__atomic_load_n(&rt_jq, __ATOMIC_RELAXED)) break;
        __builtin_ia32_pause();
        if ((k & 63) == 0 && rt_mono() - t0 > RT_SPIN_NS) break;
    }
    __atomic_sub_fetch(&rt_pool_spinning, 1, __ATOMIC_RELAXED);
}
static void* rt_helper(void* unused) {
    (void)unused;
    for (;;) {
        rt_helper_spin();
        pthread_mutex_lock(&rt_pool_mu);
        while (!rt_jq) {
            rt_pool_idle++;
            pthread_cond_wait(&rt_pool_cv, &rt_pool_mu);
            rt_pool_idle--;
        }
        rt_job* j = rt_jq;
        __atomic_store_n(&rt_jq, j->next, __ATOMIC_RELAXED);
        if (!rt_jq) rt_jq_tail = 0;
        rt_jqn--;
        pthread_mutex_unlock(&rt_pool_mu);
        errno = j->err;
        j->fn(j->a);
        j->err = errno;
        pthread_mutex_lock(&rt_pool_mu);
        j->next = rt_jdone;                 /* j belongs to its task again from here */
        __atomic_store_n(&rt_jdone, j, __ATOMIC_RELEASE);
        pthread_mutex_unlock(&rt_pool_mu);
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        if (__atomic_load_n(&rt_pool_asleep, __ATOMIC_RELAXED)) {
            uint64_t one = 1;
            if (write(rt_pool_efd, &one, sizeof one)) {}
        }
    }
    return 0;
}
static void rt_pool_start(void) {
    const char* e = getenv("LXL_HELPERS");
    int n = e && *e ? atoi(e) : 4;
    rt_npool = -1;
    if (n <= 0) return;
    if (n > 64) n = 64;
    uint64_t cpus[16] = {0};
    int ncpu = 0;
    if (sched_getaffinity(0, sizeof cpus, (void*)cpus) == 0)
        for (int i = 0; i < 16; i++) ncpu += __builtin_popcountll(cpus[i]);
    rt_pool_spins = ncpu > 1;
    if (rt_fd_room(0) < 0 || (rt_pool_efd = rt_fd_high(eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC))) < 0)
        rt_trap(2, "out of memory (the helper pool)", "runtime");
    struct epoll_event ev = {.events = EPOLLIN | EPOLLET, .data.u64 = RT_POOL_TAG};
    if (epoll_ctl(rt_epfd, EPOLL_CTL_ADD, rt_pool_efd, &ev) != 0) rt_trap(2, "out of memory (the helper pool)", "runtime");
    sigset_t all, old;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &old);
    pthread_attr_t at;
    pthread_attr_init(&at);
    pthread_attr_setdetachstate(&at, PTHREAD_CREATE_DETACHED);
    int k = 0;
    for (; k < n; k++) {
        pthread_t t;
        if (pthread_create(&t, &at, rt_helper, 0) != 0) break;
    }
    pthread_attr_destroy(&at);
    pthread_sigmask(SIG_SETMASK, &old, 0);
    if (k == 0) rt_trap(2, "out of memory (a helper thread)", "runtime");
    rt_npool = k;
}
/* The event loop saw the eventfd: wake the tasks of the finished jobs, in the order they
   finished. The eventfd is read before the list is taken, so a job finished after that writes
   it again. */
static void rt_pool_drain(bool rd) {
    uint64_t v;
    if (rd && read(rt_pool_efd, &v, sizeof v)) {}
    pthread_mutex_lock(&rt_pool_mu);
    rt_job* d = rt_jdone;
    __atomic_store_n(&rt_jdone, (rt_job*)0, __ATOMIC_RELAXED);
    pthread_mutex_unlock(&rt_pool_mu);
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
static rt_cc* rt_ccs;                      /* task.onCancelCall's registrations (stage S1) */
static void rt_cc_wait(bool* done, const char* w);
static bool rt_cc_timed(void);
/* A call of a blocking extern: the thunk fn on its slots a. w: the call ("file:line"). */
static void rt_blocking(rt_dfn fn, void* a, const char* w) {
    rt_nopark(w);
    if (!rt_rq_head && !rt_nio && !rt_nheap && !rt_njobs && !rt_cc_timed()) { fn(a); return; }   /* nothing else could run */
    if (!rt_npool) rt_pool_start();
    if (rt_npool < 0) { fn(a); return; }
    rt_job j = {.fn = fn, .a = a, .err = errno, .done = false, .t = rt_cur, .next = 0};
    pthread_mutex_lock(&rt_pool_mu);
    if (rt_jq_tail) rt_jq_tail->next = &j; else __atomic_store_n(&rt_jq, &j, __ATOMIC_RELAXED);
    rt_jq_tail = &j;
    rt_jqn++;
    if (rt_pool_idle && rt_jqn > __atomic_load_n(&rt_pool_spinning, __ATOMIC_RELAXED)) pthread_cond_signal(&rt_pool_cv);
    pthread_mutex_unlock(&rt_pool_mu);
    rt_njobs++;
    if (rt_ccs) rt_cc_wait(&j.done, w);   /* task.onCancelCall (stage S1, at the end of this file) */
    while (!j.done) rt_park(false, w);
    rt_njobs--;
    errno = j.err;
}
/* A promise: a task with no code, done by complete or abandon; refs for the promise and its future. */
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

/* Shared[T] (a lang item of lib/task): a counted block holding the value's box. The handle is a
   copy type; its dup and drop glue call rt_sh_dup and rt_sh_drop. */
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
static void rt_sh_dup(void* p) { if (p) ((rt_shared*)p)->rc++; }
/* The value is dropped through the worklist: a value that holds the last handle of another
   (a list of Shared nodes) is dropped by the outermost rt_drun, without nesting (SPEC 9.4). */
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
static void rt_sh_drop(void* p) {
    rt_shared* s = p;
    if (s && --s->rc == 0 && !s->busy) rt_sh_free(s);
}
/* Opens with on the value: its box, lent until lxllib_sh_leave; a nested with on it stops the program. */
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

/* ---- signals (stage C2): a task parks until a signal arrives (lib/task.lxl's waitSignal)
   A watched signal is blocked on the program's thread (the helper threads block every signal)
   and read from a signalfd in the epoll set, so it arrives as an event of the loop: no handler
   runs in the middle of Lexell code, and no system call fails with EINTR. Each arrival is given to
   every task waiting for that signal then; with none waiting it is kept (one of each signal, as
   the kernel keeps them) for the next task that waits. Watching cannot be undone. */
static int rt_sigfd = -1;
static uint64_t rt_sig_watched;            /* bit s-1: signal s is watched */
static uint64_t rt_sig_pending;            /* arrived, and given to no task yet */
typedef struct rt_sigw rt_sigw;
struct rt_sigw { rt_task* t; uint64_t mask; int got; rt_sigw* next; };
static rt_sigw* rt_sigws;                  /* the tasks waiting for a signal (on their stacks) */
static void rt_sigset_of(uint64_t m, sigset_t* s) {
    sigemptyset(s);
    for (int i = 0; i < 64; i++)
        if (m >> i & 1) sigaddset(s, i + 1);
}
/* Watches the signals of mask (bit s-1 for signal s): 0, or -errno. */
static void rt_fork_check(void);
int64_t lxllib_sig_watch(uint64_t mask) {
    rt_fork_check();
    uint64_t m = rt_sig_watched | (uint64_t)mask;
    if (m == rt_sig_watched) return 0;
    int r = rt_fd_room(0);
    if (r < 0) return r;
    sigset_t s, add;
    rt_sigset_of(m, &s);
    rt_sigset_of(m & ~rt_sig_watched, &add);
    sigprocmask(SIG_BLOCK, &add, 0);       /* first, so that none arrives unblocked and unread */
    int fd = signalfd(rt_sigfd, &s, SFD_NONBLOCK | SFD_CLOEXEC);
    if (fd >= 0 && rt_sigfd < 0) {
        fd = rt_fd_high(fd);
        struct epoll_event ev = {.events = EPOLLIN, .data.u64 = RT_SIG_TAG};
        if (epoll_ctl(rt_epfd, EPOLL_CTL_ADD, fd, &ev) != 0) { int e = errno; close(fd); fd = -1; errno = e; }
        else rt_sigfd = fd;
    }
    if (fd < 0) {
        int e = errno;
        sigprocmask(SIG_UNBLOCK, &add, 0);
        return -e;
    }
    rt_sig_watched = m;
    return 0;
}
static bool rt_sig_cancel(int s);
/* The event loop saw the signalfd: give each signal read to the tasks waiting for it, or keep it. */
static void rt_sig_read(void) {
    struct signalfd_siginfo si;
    while (read(rt_sigfd, &si, sizeof si) == (ssize_t)sizeof si) {
        uint64_t b = (uint64_t)1 << (si.ssi_signo - 1);
        if (rt_sig_cancel((int)si.ssi_signo)) continue;   /* cancellation (design/signals.md) */
        bool given = false;
        for (rt_sigw* x = rt_sigws; x; x = x->next)
            if ((x->mask & b) && !x->got) { x->got = (int)si.ssi_signo; rt_wake(x->t); given = true; }
        if (!given) rt_sig_pending |= b;
    }
}
/* Parks until one of the watched signals of mask arrives: the signal; -1 when the task is
   cancelled, -3 when its deadline passes. */
int64_t lxllib_sig_wait(uint64_t mask, const char* w) {
    rt_nopark(w);
    for (;;) {
        uint64_t hit = rt_sig_pending & (uint64_t)mask;
        if (hit) {
            int s = __builtin_ctzll(hit) + 1;
            rt_sig_pending &= ~((uint64_t)1 << (s - 1));
            return s;
        }
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        rt_sigw me = {.t = rt_cur, .mask = (uint64_t)mask, .got = 0, .next = rt_sigws};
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
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = SIG_DFL;
    sigaction(s, &sa, 0);
    sigset_t b;
    sigemptyset(&b);
    sigaddset(&b, s);
    sigprocmask(SIG_UNBLOCK, &b, 0);
    kill(getpid(), s);
}
static bool rt_sig_cancel(int s) {
    uint64_t b = (uint64_t)1 << (s - 1);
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
        exit(128 + s);
    }
    rt_root_sig = s;
    rt_cancel(&rt_root);
    return true;
}
/* task.cancelOn: signals of mask cancel the root task. */
static uint64_t rt_sig_inbox;              /* signals owned by an inbox (task.signals) */
int64_t lxllib_sig_root(uint64_t mask) {
    if (rt_sig_inbox & (uint64_t)mask) return -16;                   /* EBUSY: an inbox has it */
    int64_t e = lxllib_sig_watch(mask);
    if (e < 0) return e;
    if (!rt_sig_root) rt_nsig++;
    rt_sig_root |= (uint64_t)mask;
    return 0;
}
int64_t lxllib_sig_root_sig(void) { return rt_root_sig; }
/* task.signals: an inbox takes the signals of mask; -16 when one is owned already. */
int64_t lxllib_sig_own(uint64_t mask) {
    if ((rt_sig_root | rt_sig_inbox) & (uint64_t)mask) return -16;
    int64_t e = lxllib_sig_watch(mask);
    if (e < 0) return e;
    rt_sig_inbox |= (uint64_t)mask;
    return 0;
}
/* task.trySignals: the lowest signal of mask that an owner has (cancelOn or an inbox), or 0.
   A read, so that the -16 of lxllib_sig_own can name the signal it refused. */
int64_t lxllib_sig_busy(uint64_t mask) {
    uint64_t b = (rt_sig_root | rt_sig_inbox) & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
/* task.tryCancelOn: the lowest signal of mask that an inbox has, or 0. */
int64_t lxllib_sig_busy_cancel(uint64_t mask) {
    uint64_t b = rt_sig_inbox & (uint64_t)mask;
    return b ? __builtin_ctzll(b) + 1 : 0;
}
/* task.cancellable: a region of the running task, until lxllib_creg_leave. */
void* lxllib_creg_enter(uint64_t mask) {
    rt_creg* r = rt_alloc(sizeof *r);
    *r = (rt_creg){.t = rt_cur, .mask = (uint64_t)mask, .scopes = rt_cur->scopes, .sig = 0, .set = false, .outer = rt_cregs};
    rt_cregs = r;
    rt_nsig++;
    return r;
}
/* Ends the region: the signal that cancelled it, or 0. */
int64_t lxllib_creg_leave(void* p) {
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
    if (rt_sigfd >= 0) rt_sig_read();
    uint64_t hit = rt_sig_pending & (uint64_t)mask;
    if (!hit) return 0;
    int s = __builtin_ctzll(hit) + 1;
    rt_sig_pending &= ~((uint64_t)1 << (s - 1));
    return s;
}
/* Stops watching signal s and gives it disposition h (0 SIG_DFL, 1 SIG_IGN). */
int64_t lxllib_sig_disp(int64_t s, int64_t h) {
    rt_fork_check();
    if (s < 1 || s > 64) return -EINVAL;
    uint64_t b = (uint64_t)1 << (s - 1);
    struct sigaction sa;
    memset(&sa, 0, sizeof sa);
    sa.sa_handler = h ? SIG_IGN : SIG_DFL;
    if (sigaction((int)s, &sa, 0) != 0) return -errno;
    if (rt_sig_watched & b) {
        rt_sig_watched &= ~b;
        sigset_t m, u;
        rt_sigset_of(rt_sig_watched, &m);
        if (rt_sigfd >= 0) signalfd(rt_sigfd, &m, SFD_NONBLOCK | SFD_CLOEXEC);
        sigemptyset(&u);
        sigaddset(&u, (int)s);
        sigprocmask(SIG_UNBLOCK, &u, 0);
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
    if (s < 1 || s > 64) return -EINVAL;
    struct sigaction old;
    memset(&old, 0, sizeof old);
    if (sigaction((int)s, 0, &old) != 0) return -errno;
    if (old.sa_handler == SIG_DFL) return 0;
    if (old.sa_handler == SIG_IGN) return 1;
    return 2;
}
/* task.stopSelf: SIGTSTP's default action now (the process stops); returns after SIGCONT, with
   SIGTSTP watched again if it was. */
void lxllib_sig_stop_self(void) {
    rt_flush();
    bool w = rt_sig_watched & ((uint64_t)1 << (SIGTSTP - 1));
    rt_sig_raise(SIGTSTP);
    if (w) {
        sigset_t b;
        sigemptyset(&b);
        sigaddset(&b, SIGTSTP);
        sigprocmask(SIG_BLOCK, &b, 0);
    }
}
/* task.dieBySignal: flushes, then dies of signal s (its default action); 128+s if it survives. */
__attribute__((noreturn)) void lxllib_sig_die(int64_t s) {
    rt_flush();
    rt_sig_raise((int)s);
    exit(128 + (int)s);
}
/* proc.afterFork: see native/rt.c. In a child the program forked itself the epoll set, the
   signalfd and the pool's eventfd are still the parent's; the child closes its copies and starts
   afresh without touching anything shared. */
void lxllib_after_fork(void) {
    rt_loop_pid = getpid();
    if (rt_epfd >= 0) { close(rt_epfd); rt_epfd = -1; }
    if (rt_sigfd >= 0) { close(rt_sigfd); rt_sigfd = -1; }
    if (rt_pool_efd >= 0) { close(rt_pool_efd); rt_pool_efd = -1; }
    for (int64_t fd = 0; fd < rt_nfds; fd++) {
        rt_fdw* f = &rt_fds[fd];
        if (f->reg == 1) f->lazy = 1;
        f->reg = 0;
        f->rd = f->wr = f->hup = 0;
    }
    rt_nreg = 0;
    rt_npool = 0; rt_njobs = 0; rt_pool_idle = 0;
    rt_jq = rt_jq_tail = rt_jdone = 0;
    pthread_mutex_init(&rt_pool_mu, 0);
    pthread_cond_init(&rt_pool_cv, 0);
    sigset_t m;
    rt_sigset_of(rt_sig_watched, &m);
    for (int s = 1; s <= 64; s++)
        if (rt_sig_watched & ((uint64_t)1 << (s - 1))) signal(s, SIG_DFL);
    sigprocmask(SIG_UNBLOCK, &m, 0);
    rt_sig_watched = rt_sig_pending = rt_sig_root = rt_sig_inbox = 0;
    rt_sigws = 0;
    rt_cregs = 0;
    rt_nsig = 0;
}
static void rt_fork_check(void) {
    if (getpid() != rt_loop_pid) lxllib_after_fork();
}
/* proc.adopt: a pidfd for a child this program forked itself (close-on-exec), or -errno. */
int64_t lxllib_pidfd_open(int64_t pid) {
    long r = syscall(434, (long)pid, 0L);
    return r < 0 ? -errno : r;
}
/* proc.prepareExec: in a forked child before exec, no signal blocked (exec keeps the mask). */
void lxllib_sig_prepare_exec(void) {
    for (int s = 1; s <= 64; s++)                                    /* watched = handled: SIG_DFL at exec */
        if (rt_sig_watched & ((uint64_t)1 << (s - 1))) signal(s, SIG_DFL);
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, 0);
}
/* io.poll: parks until one of the n descriptors is ready (fds[2i] the fd, fds[2i+1] the events,
   replaced by its revents), a signal of sigmask arrives (*sig), or ms passes (ms < 0: no limit).
   The count of ready descriptors, 0 on timeout or a signal, -1 cancelled, -3 past the deadline,
   or -errno. A descriptor may have one waiting task at a time. */
int64_t lxllib_poll(int64_t* fds, int64_t n, int64_t ms, uint64_t sigmask, int64_t* sig, const char* w) {
    rt_nopark(w);
    rt_fork_check();
    *sig = 0;
    struct pollfd pf[64];
    if (n > 64) return -EINVAL;
    for (int64_t i = 0; i < n; i++) pf[i] = (struct pollfd){.fd = (int)fds[2 * i], .events = (short)fds[2 * i + 1], .revents = 0};
    for (;;) {
        if (rt_sigfd >= 0 && sigmask) rt_sig_read();
        if (rt_cur->cancelled) return -1;
        if (rt_expired()) return -3;
        uint64_t hit = rt_sig_pending & (uint64_t)sigmask;
        if (hit) {
            int s = __builtin_ctzll(hit) + 1;
            rt_sig_pending &= ~((uint64_t)1 << (s - 1));
            *sig = s;
            return 0;
        }
        int k = poll(pf, (nfds_t)n, 0);
        if (k < 0 && errno != EINTR) return -errno;
        if (k > 0) {
            for (int64_t i = 0; i < n; i++) fds[2 * i + 1] = pf[i].revents;
            return k;
        }
        if (ms == 0) return 0;
        int64_t at = rt_fd_until(ms, true);
        for (int64_t i = 0; i < n; i++) {
            int fd = pf[i].fd;
            int e = rt_fd_room(fd);
            if (e < 0) return e;
            struct epoll_event ev = {.events = ((pf[i].events & POLLIN) ? EPOLLIN | EPOLLRDHUP : 0) |
                                               ((pf[i].events & POLLOUT) ? EPOLLOUT : 0) | EPOLLONESHOT,
                                     .data.u64 = (uint64_t)fd};
            if (epoll_ctl(rt_epfd, EPOLL_CTL_MOD, fd, &ev) != 0 &&
                (errno != ENOENT || epoll_ctl(rt_epfd, EPOLL_CTL_ADD, fd, &ev) != 0)) return -errno;
            if (rt_fds[fd].reg != 1) rt_fds[fd].reg = 2;
            if (pf[i].events & POLLIN) rt_fds[fd].rd = rt_cur;
            if (pf[i].events & POLLOUT) rt_fds[fd].wr = rt_cur;
        }
        rt_sigw me = {.t = rt_cur, .mask = (uint64_t)sigmask, .got = 0, .next = rt_sigws};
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
                k = poll(pf, (nfds_t)n, 0);
                if (k > 0) { for (int64_t i = 0; i < n; i++) fds[2 * i + 1] = pf[i].revents; return k; }
                return 0;
            }
            return -3;
        }
        ms = ms > 0 ? (at - rt_after(0)) / 1000000 : ms;               /* a spurious wake: what is left */
        if (ms == 0) ms = 1;
    }
}

/* ---- worker processes (stage C2: lib/task.lxl's workers, a supervisor around fork)
   task.workers forks only from a process with one thread and nothing in its event loop: no
   helper thread (a lock another thread holds at the fork stays held in the child forever), no
   other task (the child would have a copy of each, and the parent blocks while it supervises),
   no descriptor in the epoll set (the child shares the parent's epoll instance; it closes it and
   makes its own) and no signal watch. Otherwise it stops the program with exit 15 at the call.
   The supervisor blocks SIGTERM, SIGINT and SIGCHLD and waits for them with sigtimedwait; each
   child restores the mask it had, asks for SIGTERM when the supervisor dies (PR_SET_PDEATHSIG),
   and checks under LXL_CHECK=1 that the objects it made are freed: the parent's, made before the
   fork, are still there and are not the child's to free. */
static sigset_t rt_sup_old;                /* the supervisor's signal mask before workers */
static int64_t rt_worker_base;             /* in a worker: the live objects at its fork */
static pid_t rt_worker_parent;             /* in a worker: the supervisor's pid; 0 elsewhere */
static void rt_sup_set(sigset_t* s) {
    sigemptyset(s);
    sigaddset(s, SIGTERM);
    sigaddset(s, SIGINT);
    sigaddset(s, SIGCHLD);
}
/* The descriptors in the epoll set: lib/net's sockets, the C libraries' (each probed, since a
   library that closed its descriptor took it out of the set unseen) and the signal watch. */
static int64_t rt_regs(void) {
    int64_t n = rt_nreg + (rt_sigfd >= 0);
    for (int64_t fd = 0; fd < rt_nfds; fd++) {
        if (rt_fds[fd].reg != 2) continue;
        struct epoll_event ev = {.events = 0, .data.u64 = (uint64_t)fd};
        if (rt_epfd >= 0 && epoll_ctl(rt_epfd, EPOLL_CTL_MOD, (int)fd, &ev) == 0) n++;
        else rt_fds[fd].reg = 0;
    }
    return n;
}
/* The checks before the first fork (exit 15 at w), then the supervisor's signal mask. */
void lxllib_workers_begin(const char* w) {
    rt_nopark(w);
    if (rt_npool > 0) rt_trap(15, "task.workers after the helper pool has started (fork is unsafe once threads exist)", w);
    if (rt_ntasks) rt_trap(15, "task.workers while other tasks exist", w);
    if (rt_regs()) rt_trap(15, "task.workers while the event loop holds registrations (a socket in use, or a signal watch)", w);
    sigset_t s;
    rt_sup_set(&s);
    sigprocmask(SIG_BLOCK, &s, &rt_sup_old);
}
/* After the last worker: signals still pending for the supervisor are dropped (they asked for
   the drain that has happened), and the mask is put back. */
void lxllib_workers_end(void) {
    sigset_t s;
    rt_sup_set(&s);
    struct timespec z = {0, 0};
    siginfo_t si;
    while (sigtimedwait(&s, &si, &z) > 0) {}
    sigprocmask(SIG_SETMASK, &rt_sup_old, 0);
}
/* Forks a worker: its pid in the parent, 0 in the child, or -errno. Both output buffers are
   flushed first (the runtime's and C's stdio), so nothing is written twice. */
int64_t lxllib_proc_fork(void) {
    rt_flush();
    fflush(0);
    pid_t parent = getpid();
    pid_t p = fork();
    if (p < 0) return -errno;
    if (p == 0) {
        rt_worker_parent = parent;
        rt_worker_base = rt_live;
        rt_loop_pid = getpid();
        if (rt_epfd >= 0) { close(rt_epfd); rt_epfd = -1; }
        sigprocmask(SIG_SETMASK, &rt_sup_old, 0);
        prctl(PR_SET_PDEATHSIG, SIGTERM);
        if (getppid() != parent) kill(getpid(), SIGTERM);   /* the supervisor died already */
    }
    return p;
}
/* The supervisor's wait, ms milliseconds at most (ms < 0: no limit): a child that ended (its
   pid, and its wait status in *status), -s for SIGTERM or SIGINT (s; the sender's pid in
   *status), or 0 when ms has passed. */
int64_t lxllib_proc_wait(int64_t ms, int64_t* status) {
    int64_t end = ms < 0 ? RT_NEVER : rt_after(ms);
    sigset_t s;
    rt_sup_set(&s);
    for (;;) {
        int st = 0;
        pid_t p = waitpid(-1, &st, WNOHANG);
        if (p > 0) { *status = st; return p; }
        siginfo_t si;
        int r;
        if (end == RT_NEVER) {
            r = sigwaitinfo(&s, &si);
        } else {
            int64_t left = end - rt_mono();
            if (left <= 0) return 0;
            struct timespec ts = {left / 1000000000, left % 1000000000};
            r = sigtimedwait(&s, &si, &ts);
        }
        if (r == SIGTERM || r == SIGINT) { *status = si.si_pid; return -r; }
        if (r < 0 && errno == EAGAIN) return 0;
        /* SIGCHLD, or EINTR: look again */
    }
}
int64_t lxllib_proc_kill(int64_t pid, int64_t sig) { return kill((pid_t)pid, (int)sig) == 0 ? 0 : -errno; }
int64_t lxllib_proc_start_time(int64_t pid) { (void)pid; return 0; }
/* ---- other programs (lib/proc.lxl; native/rt.c has the same functions, with raw system calls)
   lxllib_proc_spawn starts a program in the parent's name: the program is found in PATH, the
   files and pipes are opened, and the argument and environment vectors are built before the
   fork, so that nothing can fail in the child but the system calls it makes. The child (only
   async-signal-safe calls) restores the default signal mask and dispositions, makes descriptors
   0 to 2 what was asked, changes directory and executes; when that fails it writes the errno to
   a close-on-exec pipe, which the parent reads (it reads end of file when the exec worked). All
   descriptors are close-on-exec, so the program has only 0, 1 and 2. The blob is NUL-terminated
   strings: the program, the directory ("": none), the paths for stdin, stdout and stderr (""
   unless the mode is a file), argc arguments, envc "NAME=value" strings (they replace the parent's
   variables of the same names, or are all there is when bit 12 of modes is set; bit 13 puts the child
   in a process group of its own). A PATH among them is the one the program is looked up in. A mode (4 bits for each of stdin, stdout, stderr) is 0 inherit, 1 pipe, 2
   /dev/null, 3 file (stdin read; the others created and emptied), 4 file appended to, 5 (stderr
   only) the same as stdout. out[0] is the pidfd (-1: none; LXL_NO_PIDFD=1 or an old kernel),
   out[1..3] the parent's ends of the pipes, non-blocking and in the epoll set (-1: none).
   Result: the pid, or -errno. */
extern char** environ;
int pipe2(int fds[2], int flags);                                     /* _GNU_SOURCE in <unistd.h> */
static int rt_proc_hi(int fd) {                    /* a descriptor above 2 (the child dup2s onto 0 to 2) */
    if (fd < 0 || fd > 2) return fd;
    int n = fcntl(fd, F_DUPFD_CLOEXEC, 3);
    int e = errno;
    close(fd);
    errno = e;
    return n < 0 ? -errno : n;
}
static void rt_proc_closeall(int* fds, int n) {
    for (int i = 0; i < n; i++) if (fds[i] >= 0) { close(fds[i]); fds[i] = -1; }
}
/* PATH lookup for a name without "/": 0 and the path in *out, or -errno. The PATH searched is the
   one the child gets: a PATH= entry among the envc given ones (env, NUL-separated), else the default
   when the environment is clean, else the parent's. */
static int rt_proc_find(const char* prog, char** out, const char* env, int64_t envc, int clean) {
    size_t pl = strlen(prog);
    if (pl == 0) return -ENOENT;
    if (strchr(prog, '/')) { *out = strdup(prog); return 0; }
    const char* path = 0;
    for (int64_t i = 0; i < envc; i++) {
        size_t el = strlen(env);
        if (!path && strncmp(env, "PATH=", 5) == 0) path = env + 5;
        env += el + 1;
    }
    if (!path && !clean) path = getenv("PATH");
    if (!path) path = "/usr/local/bin:/usr/bin:/bin";
    char* o = malloc(strlen(path) + pl + 3);
    int err = -ENOENT;
    for (const char* d = path;;) {
        const char* e = d;
        while (*e && *e != ':') e++;
        size_t dl = (size_t)(e - d), k = 0;
        if (dl == 0) { o[k++] = '.'; } else { memcpy(o, d, dl); k = dl; }
        o[k++] = '/';
        memcpy(o + k, prog, pl + 1);
        if (access(o, X_OK) == 0) { *out = o; return 0; }
        if (errno == EACCES) err = -EACCES;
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
    int r = rt_proc_find(prog, &path, p, envc, (int)((modes >> 12) & 1));
    if (r < 0) { free(argv); return r; }
    char** envp;
    char** envbuf;
    {
        const char** over = malloc((size_t)(envc + 1) * sizeof *over);   /* the given entries */
        for (int64_t i = 0; i < envc; i++) { over[i] = p; p += strlen(p) + 1; }
        int clean = (int)((modes >> 12) & 1);
        size_t ne = 0;
        if (!clean) for (char** e = environ; e && *e; e++) ne++;
        envbuf = malloc((ne + (size_t)envc + 1) * sizeof *envbuf);
        size_t k = 0;
        if (!clean) for (char** e = environ; e && *e; e++) {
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
    int cfd[3] = {-1, -1, -1}, pfd[3] = {-1, -1, -1}, ep[2] = {-1, -1};
    for (int i = 0; i < 3 && r >= 0; i++) {
        int m = (int)((modes >> (4 * i)) & 15);
        if (m == 1) {
            int pp[2];
            if (pipe2(pp, O_CLOEXEC) != 0) { r = -errno; break; }
            cfd[i] = rt_proc_hi(pp[i == 0 ? 0 : 1]);
            pfd[i] = rt_proc_hi(pp[i == 0 ? 1 : 0]);
            if (cfd[i] < 0 || pfd[i] < 0) { r = cfd[i] < 0 ? cfd[i] : pfd[i]; break; }
            if (fcntl(pfd[i], F_SETFL, O_NONBLOCK) != 0) r = -errno;
        } else if (m == 2 || m == 3 || m == 4) {
            const char* f = m == 2 ? "/dev/null" : fpath[i];
            int fl = i == 0 ? O_RDONLY : (m == 2 ? O_WRONLY : m == 3 ? (O_WRONLY | O_CREAT | O_TRUNC) : (O_WRONLY | O_CREAT | O_APPEND));
            int fd = open(f, fl | O_CLOEXEC, 0666);
            if (fd < 0) { r = -errno; break; }
            cfd[i] = rt_proc_hi(fd);
            if (cfd[i] < 0) r = cfd[i];
        }
    }
    if (r >= 0) {
        int pp[2];
        if (pipe2(pp, O_CLOEXEC) != 0) r = -errno;
        else {
            ep[0] = rt_proc_hi(pp[0]);
            ep[1] = rt_proc_hi(pp[1]);
            if (ep[0] < 0 || ep[1] < 0) r = ep[0] < 0 ? ep[0] : ep[1];
        }
    }
    int dup_err = (int)((modes >> 8) & 15) == 5;
    pid_t pid = -1;
    if (r >= 0) {
        rt_flush();
        fflush(0);
        pid = fork();
        if (pid == 0) {
            sigset_t none;
            sigemptyset(&none);
            sigprocmask(SIG_SETMASK, &none, 0);
            struct sigaction sa;
            memset(&sa, 0, sizeof sa);
            sa.sa_handler = SIG_DFL;
            /* the watched signals (C's handled ones) to their default; ignored ones stay ignored */
            for (int s = 1; s < NSIG && s <= 64; s++) if (rt_sig_watched & ((uint64_t)1 << (s - 1))) sigaction(s, &sa, 0);
            int e = 0;
            if (((modes >> 13) & 1) && setpgid(0, 0) != 0) e = errno;
            for (int i = 0; i < 3 && e == 0; i++) if (cfd[i] >= 0 && dup2(cfd[i], i) < 0) e = errno;
            if (e == 0 && dup_err && dup2(1, 2) < 0) e = errno;
            if (e == 0 && cwd[0] && chdir(cwd) != 0) e = errno;
            if (e == 0) { execve(path, argv, envp); e = errno; }
            int32_t code = e;
            ssize_t wr = write(ep[1], &code, 4);
            (void)wr;
            _exit(127);
        }
        if (pid < 0) r = -errno;
        else if ((modes >> 13) & 1) setpgid(pid, pid);   /* also in the parent: no race */
    }
    free(path);
    free(argv);
    free(envbuf);
    if (r < 0) {
        rt_proc_closeall(cfd, 3);
        rt_proc_closeall(pfd, 3);
        rt_proc_closeall(ep, 2);
        return r;
    }
    rt_proc_closeall(cfd, 3);
    close(ep[1]);
    int32_t code = 0;
    ssize_t got;
    do got = read(ep[0], &code, 4); while (got < 0 && errno == EINTR);
    close(ep[0]);
    if (got == 4) {                                    /* the exec (or a step before it) failed */
        int st;
        while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
        rt_proc_closeall(pfd, 3);
        return -(int64_t)code;
    }
    out[0] = -1;
    const char* np = getenv("LXL_NO_PIDFD");
    if (!(np && np[0] == '1')) {
        long fd = syscall(434, pid, 0);                /* pidfd_open */
        if (fd >= 0) out[0] = fd;
    }
    for (int i = 0; i < 3; i++) {
        out[i + 1] = pfd[i];
        if (pfd[i] >= 0) {
            int64_t e = rt_net_new(pfd[i]);            /* closes the descriptor when it fails */
            if (e < 0) {
                pfd[i] = -1;
                kill(pid, SIGKILL);
                int st;
                while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
                for (int j = 0; j < 3; j++) if (pfd[j] >= 0) lxllib_net_close(pfd[j]);
                if (out[0] >= 0) close((int)out[0]);
                return e;
            }
        }
    }
    return pid;
}
/* A write to a pipe: the same as a socket's, except that a closed reader raises SIGPIPE, which
   is blocked around the call and taken back, so it is EPIPE and nothing else. */
int64_t lxllib_proc_write(int64_t fd, const void* b, int64_t n) {
    sigset_t sp, old;
    sigemptyset(&sp);
    sigaddset(&sp, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &sp, &old);
    ssize_t r = write((int)fd, b, (size_t)n);
    int e = errno;
    if (r < 0 && e == EPIPE) {
        struct timespec z = {0, 0};
        sigtimedwait(&sp, 0, &z);
    }
    if (!sigismember(&old, SIGPIPE)) pthread_sigmask(SIG_UNBLOCK, &sp, 0);
    errno = e;
    return r < 0 ? -e : r;
}
/* waitpid for the child: its pid, 0 (block = 0) when it still runs, or -errno; *status */
int64_t lxllib_proc_reap(int64_t pid, int64_t block, int64_t* status) {
    for (;;) {
        int st = 0;
        pid_t r = waitpid((pid_t)pid, &st, block ? 0 : WNOHANG);
        if (r < 0 && errno == EINTR) continue;
        if (r < 0) return -errno;
        if (r > 0) *status = st;
        return r;
    }
}
/* Sleeps ms milliseconds on the thread (a kernel without pidfd, after a cancellation). */
void lxllib_proc_nap(int64_t ms) {
    struct timespec t = {ms / 1000, (ms % 1000) * 1000000};
    nanosleep(&t, 0);
}
/* The end of a worker: its output flushed, and under LXL_CHECK=1 its own objects counted. */
void lxllib_worker_exit(int64_t code) {
    if (rt_end_fn) rt_end_fn(0);       /* the globals' drops, as at the end of main */
    rt_local_drop_all();
    rt_flush();
    rt_ended = true;
    if (rt_check && rt_live > rt_worker_base) {
        fprintf(stderr, "Lexell: leak: %lld live objects at exit at runtime\n", (long long)(rt_live - rt_worker_base));
        exit(5);
    }
    exit((int)code);
}
/* In a worker: SIGTERM to the supervisor, which forwards it to every worker. 0, or -1 when this
   process is not a worker (or its supervisor is gone). */
int64_t lxllib_worker_stop(void) {
    if (!rt_worker_parent || getppid() != rt_worker_parent) return -1;
    return kill(rt_worker_parent, SIGTERM) == 0 ? 0 : -1;
}

/* ---- the HTTP server's runtime pieces (stage S1; design/http-server.md sections 2.5, 2.7, 3.4)
   Hangup detection: the event loop notes, per socket, that the peer half-closed (EPOLLRDHUP: bit
   1 of gone) or that the connection is gone (EPOLLHUP or EPOLLERR: bit 2), whether or not a task
   waits for it then. A task arms the socket with a mode (the bits that count); when one of them
   is seen, or already was, the runtime cancels that task (rt_cancel), as dropping its future
   would. It is not a read: the data stays for the reader. Split sockets: a connection whose read
   and write halves are owned apart is closed when the second half is released. */
static void rt_hup_seen(int64_t fd, uint32_t e) {
    uint8_t g = (uint8_t)(((e & EPOLLRDHUP) ? 1 : 0) | ((e & (EPOLLHUP | EPOLLERR)) ? 2 : 0));
    rt_fds[fd].gone |= g;
    rt_task* t = rt_fds[fd].hup;
    if (t && (g & rt_fds[fd].hupmode)) { rt_fds[fd].hup = 0; rt_cancel(t); }
}
/* Arms (mode 1: a half-close, 2: a hangup, 3: either) or disarms (0) the hangup cancellation of
   the running task on socket fd: 1 when the peer had already gone (the task is cancelled now),
   else 0. A half-close already pending when mode 1 or 3 is armed does not count: the peer sent
   it before the handler began (with its request). Mode 4 only tells what has been seen (the
   gone bits). */
/* poll(2) on one descriptor, without waiting. */
static int rt_poll1(void* p) {
    struct pollfd* q = (struct pollfd*)p;
    return poll(q, 1, 0);
}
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
/* The socket's two halves are owned apart from now on. */
void lxllib_net_split(int64_t fd) {
    rt_fd_table(fd);
    rt_fds[fd].halves = 2;
}
/* A half is dropped: the socket is closed with the second. */
void lxllib_net_release(int64_t fd) {
    if (fd < rt_nfds && rt_fds[fd].halves > 1) { rt_fds[fd].halves--; return; }
    lxllib_net_close(fd);
}
/* TCP_DEFER_ACCEPT on a listener: a connection is handed to accept once data has arrived (or
   after secs seconds). 0, or -errno. */
int64_t lxllib_net_defer(int64_t fd, int64_t secs) {
    int v = (int)secs;
    return setsockopt((int)fd, IPPROTO_TCP, TCP_DEFER_ACCEPT, &v, sizeof v) != 0 ? -errno : 0;
}
/* The spare descriptor (/dev/null), kept so that an accept refused with EMFILE can be undone
   (net's Listener.shed closes it, accepts one connection, closes that at once and opens the
   spare again). The descriptor, or -errno. */
int64_t lxllib_net_spare(void) {
    int fd = open("/dev/null", O_RDONLY | O_CLOEXEC);
    return fd < 0 ? -errno : fd;
}
/* n random bytes into b (getrandom): 0, or -errno. */
ssize_t getrandom(void* b, size_t n, unsigned flags);
int64_t lxllib_random(uint8_t* b, int64_t n) {
    if (n < 0) return -22;
    int64_t k = 0;
    while (k < n) {
        ssize_t r = getrandom(b + k, (size_t)(n - k), 0);
        if (r < 0) { if (errno == EINTR) continue; return -errno; }
        k += r;
    }
    return 0;
}
int64_t lxllib_win_root_certs(uint8_t* dst, int64_t cap) {
    (void)dst; (void)cap;
    return 0;
}
/* The soft limit on open descriptors, raised first towards want (as far as the hard limit
   allows) when it is lower; -errno when it cannot be read. */
int64_t lxllib_nofile(int64_t want) {
    struct rlimit rl;
    if (getrlimit(RLIMIT_NOFILE, &rl) != 0) return -errno;
    if (rl.rlim_cur != RLIM_INFINITY && (int64_t)rl.rlim_cur < want) {
        rlim_t old = rl.rlim_cur;
        rl.rlim_cur = rl.rlim_max == RLIM_INFINITY || (int64_t)rl.rlim_max >= want ? (rlim_t)want : rl.rlim_max;
        if (setrlimit(RLIMIT_NOFILE, &rl) != 0) rl.rlim_cur = old;
    }
    return rl.rlim_cur == RLIM_INFINITY ? INT64_MAX : (int64_t)rl.rlim_cur;
}

#ifndef SYS_recvmmsg
#define SYS_recvmmsg 299
#endif
#ifndef SYS_sendmmsg
#define SYS_sendmmsg 307
#endif
struct k_mmsghdr {
    struct msghdr msg_hdr;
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
    struct iovec iovs[64];
    struct k_mmsghdr msgs[64];
    for (int64_t i = 0; i < count; i++) {
        iovs[i].iov_base = bufs + i * stride;
        iovs[i].iov_len = (size_t)stride;
        msgs[i].msg_hdr.msg_name = sas[i];
        msgs[i].msg_hdr.msg_namelen = 28;
        msgs[i].msg_hdr.msg_iov = &iovs[i];
        msgs[i].msg_hdr.msg_iovlen = 1;
        msgs[i].msg_hdr.msg_control = 0;
        msgs[i].msg_hdr.msg_controllen = 0;
        msgs[i].msg_hdr.msg_flags = 0;
        msgs[i].msg_len = 0;
        msgs[i]._pad = 0;
    }
    int64_t r;
    for (;;) {
        r = (int64_t)syscall(SYS_recvmmsg, (int)fd, msgs, (unsigned int)count, MSG_TRUNC | MSG_DONTWAIT, (void*)0);
        if (r >= 0) break;
        if (errno == EINTR) continue;
        if (errno == EAGAIN) return 0;
        return -errno;
    }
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
            ssize_t r = sendto((int)fd, buf + offs[0], (size_t)lens[0], MSG_NOSIGNAL, (const struct sockaddr*)sa, (socklen_t)salen);
            if (r >= 0) return 1;
            if (errno == EAGAIN || errno == ENOBUFS) return 0;
            if (errno != EINTR) return -errno;
        }
    }
    int64_t done = 0;
    while (done < count) {
        int64_t n = count - done;
        if (n > 64) n = 64;
        int32_t sas[64][8];
        struct iovec iovs[64];
        struct k_mmsghdr msgs[64];
        for (int64_t i = 0; i < n; i++) {
            int64_t idx = done + i;
            int salen = rt_udp_pack_sa(addrs + idx * 7, fam, sas[i]);
            iovs[i].iov_base = (void*)(buf + offs[idx]);
            iovs[i].iov_len = (size_t)lens[idx];
            msgs[i].msg_hdr.msg_name = sas[i];
            msgs[i].msg_hdr.msg_namelen = (socklen_t)salen;
            msgs[i].msg_hdr.msg_iov = &iovs[i];
            msgs[i].msg_hdr.msg_iovlen = 1;
            msgs[i].msg_hdr.msg_control = 0;
            msgs[i].msg_hdr.msg_controllen = 0;
            msgs[i].msg_hdr.msg_flags = 0;
            msgs[i].msg_len = 0;
            msgs[i]._pad = 0;
        }
        int64_t r;
        for (;;) {
            r = (int64_t)syscall(SYS_sendmmsg, (int)fd, msgs, (unsigned int)n, MSG_NOSIGNAL);
            if (r >= 0) break;
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == ENOBUFS) return done;
            return done > 0 ? done : -errno;
        }
        done += r;
        if (r < n) break;
    }
    return done;
}

/* task.onCancelCall: a C function (fn, arg) to call on the program's thread when the task that
   registered it is cancelled, or its deadline passes, while it is parked in a blocking call (the
   function must be safe to call while the call runs on a helper: sqlite3_interrupt, SQLCancel).
   The registrations are a stack per task, the innermost first; a task with one and a deadline
   always sends its blocking calls to the helper pool, so that the deadline can be seen. */
struct rt_cc { rt_task* t; void (*fn)(void*); void* arg; rt_cc* next; };
static rt_cc* rt_cc_of(rt_task* t) {
    for (rt_cc* c = rt_ccs; c; c = c->next)
        if (c->t == t) return c;
    return 0;
}
static bool rt_cc_timed(void) { return rt_ccs && rt_cur->deadline != RT_NEVER && rt_cc_of(rt_cur); }
/* While a blocking call runs (done is set by the event loop): wakes on cancellation or the
   deadline too, and then calls the registered function once. */
static void rt_cc_wait(bool* done, const char* w) {
    rt_cc* c = rt_cc_of(rt_cur);
    if (!c) return;
    while (!*done) {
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

/* task.workerReady: a page shared by the supervisor and its workers (MAP_SHARED, made before the
   first fork) with a byte per worker, which the worker sets when it is ready (has started
   serving). The supervisor clears it before each start and reads it when the worker ends: a
   crash after ready is not counted toward giving up (a request that kills a worker must not stop
   the server). */
static uint8_t* rt_wmarks;
static int64_t rt_nwmarks, rt_wself = -1;
int64_t lxllib_worker_marks(int64_t n) {
    if (rt_wmarks) { munmap(rt_wmarks, (size_t)rt_nwmarks); rt_wmarks = 0; }
    void* p = mmap(0, (size_t)n, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) return -errno;
    rt_wmarks = p;
    rt_nwmarks = n;
    return 0;
}
void lxllib_worker_marks_free(void) {
    if (rt_wmarks) munmap(rt_wmarks, (size_t)rt_nwmarks);
    rt_wmarks = 0;
    rt_nwmarks = 0;
}
/* Worker i's mark (v >= 0: set to v first): the old value, or -1 without marks. */
int64_t lxllib_worker_mark(int64_t i, int64_t v) {
    if (!rt_wmarks || i < 0 || i >= rt_nwmarks) return -1;
    int64_t old = __atomic_load_n(&rt_wmarks[i], __ATOMIC_SEQ_CST);
    if (v >= 0) __atomic_store_n(&rt_wmarks[i], (uint8_t)v, __ATOMIC_SEQ_CST);
    return old;
}
void lxllib_worker_self(int64_t i) { rt_wself = i; }
/* In a worker: marks it ready. 0, or -1 when this process is not a worker. */
int64_t lxllib_worker_ready(void) {
    if (!rt_worker_parent || rt_wself < 0 || !rt_wmarks || rt_wself >= rt_nwmarks) return -1;
    __atomic_store_n(&rt_wmarks[rt_wself], (uint8_t)1, __ATOMIC_SEQ_CST);
    return 0;
}

/* ------------------------------------------------------------ the PostgreSQL client's pieces (stage P0)
   Unix-domain sockets, TCP keepalive and a socket wait with a time limit that can ignore the
   task's cancellation (the cleanup I/O of a cancelled task). */

/* The address of a Unix socket path path[0..n): a leading '@' is the Linux abstract namespace
   (sun_path[0] = 0 and the rest after it). Its length, or -errno. */
static int rt_unix_sa(const uint8_t* path, int64_t n, struct sockaddr_un* su) {
    if (n <= 0) return -ENOENT;
    if (n > 107) return -ENAMETOOLONG;
    memset(su, 0, sizeof *su);
    su->sun_family = AF_UNIX;
    memcpy(su->sun_path, path, (size_t)n);
    if (path[0] == '@') {
        su->sun_path[0] = 0;
        return (int)(offsetof(struct sockaddr_un, sun_path) + (size_t)n);
    }
    return (int)sizeof *su;
}
/* A socket connecting to the Unix path; *pending is 1 when it did not finish at once (EINPROGRESS,
   or EAGAIN: the listener's backlog is full; the socket is then not connected, and the caller
   tries again). */
int64_t lxllib_net_connect_unix(const uint8_t* path, int64_t n, int64_t* pending) {
    struct sockaddr_un su;
    int len = rt_unix_sa(path, n, &su);
    if (len < 0) return len;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -errno;
    *pending = 0;
    if (connect(fd, (struct sockaddr*)&su, (socklen_t)len) != 0) {
        int e = errno;
        if (e != EINPROGRESS && e != EAGAIN) { close(fd); return -e; }
        *pending = 1;
    }
    return rt_net_new(fd);
}
int64_t lxllib_net_listen_unix(const uint8_t* path, int64_t n, int64_t backlog) {
    struct sockaddr_un su;
    int len = rt_unix_sa(path, n, &su);
    if (len < 0) return len;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -errno;
    if (bind(fd, (struct sockaddr*)&su, (socklen_t)len) != 0 || listen(fd, (int)backlog) != 0) {
        int e = errno;
        close(fd);
        return -e;
    }
    rt_fd_table(fd);
    rt_fds[fd].reg = 0;
    rt_fds[fd].lazy = 1;
    return fd;
}
/* SO_KEEPALIVE on or off; with on, each of TCP_KEEPIDLE (seconds), TCP_KEEPINTVL and TCP_KEEPCNT
   that is above 0. 0, or -errno. */
int64_t lxllib_net_keepalive(int64_t fd, int64_t on, int64_t idle, int64_t intvl, int64_t cnt) {
    int v = on != 0;
    if (setsockopt((int)fd, SOL_SOCKET, SO_KEEPALIVE, &v, sizeof v) != 0) return -errno;
    if (!v) return 0;
    int k;
    if (idle > 0 && (k = (int)idle, setsockopt((int)fd, IPPROTO_TCP, TCP_KEEPIDLE, &k, sizeof k) != 0)) return -errno;
    if (intvl > 0 && (k = (int)intvl, setsockopt((int)fd, IPPROTO_TCP, TCP_KEEPINTVL, &k, sizeof k) != 0)) return -errno;
    if (cnt > 0 && (k = (int)cnt, setsockopt((int)fd, IPPROTO_TCP, TCP_KEEPCNT, &k, sizeof k) != 0)) return -errno;
    return 0;
}
/* lxllib_net_wait with a time limit: parks until the socket is readable (dir 0) or writable (1),
   ms >= 0 milliseconds have passed (3), or, when cancellable, the task is cancelled (1) or its
   deadline passes (3). Not cancellable: both are ignored. It keeps the socket's edge-triggered
   registration (lxllib_fd_wait would replace it). A negative ms is no limit. With fd < 0 it is a pause
   of ms that only ms (or, when cancellable, cancellation) ends. */
int64_t lxllib_net_wait_for(int64_t fd, int64_t dir, int64_t ms, bool cancellable, const char* w) {
    rt_nopark(w);
    if (cancellable && rt_cur->cancelled) return 1;
    if ((cancellable && rt_expired()) || ms == 0) return 3;
    if (fd < 0) {                           /* no socket: a pause of ms that only ms ends (or, if cancellable, cancellation) */
        int r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
        return r;
    }
    if (fd >= rt_nfds || !rt_fds[fd].reg) return -EINVAL;
    if (dir) rt_fds[fd].wr = rt_cur; else rt_fds[fd].rd = rt_cur;
    rt_nio++;
    int r = rt_park_until(cancellable, rt_fd_until(ms, cancellable), w);
    rt_nio--;
    if (dir) rt_fds[fd].wr = 0; else rt_fds[fd].rd = 0;
    return r;
}
