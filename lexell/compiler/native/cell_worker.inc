/* Worker Cells: lifecycle, isolation, faults and the tier-A scalar ABI
   (design/cells.md 3.1, 7, 11). Included once at the end of native/rt.c in the
   cell build (RT_CELLS), after the runtime's own definitions and after the
   per-Cell memory include (rt_cell_enter / rt_cell_leave / rt_cell_quiesce /
   rt_cell_fds_close / rt_cell_spawned / rt_nkeys / rt_ring_reclaim).

   One rt_cellpub per worker slot lives in key 0: the signal handler reads only
   this table (and its own altstack), and join/status/accessors read it from
   another Cell. The private half (rt_cell) is allocated by rt_cell_enter on
   the worker thread itself and is never dereferenced by another thread. */

#ifdef RT_CELLS

#define RT_CS_SLOTS 32
#define RT_CS_OSTACK (2u * 1024u * 1024u)
#define RT_CS_OGUARD 4096u
#define RT_CS_ALTSTACK (64u * 1024u)
#define RT_CS_PAGE 4096u

/* Syscalls not already named in rt.c (the rest use the S_* and K_FUTEX_* names there). */
enum {
    RT_CS_S_MPROTECT = 10, RT_CS_S_CLONE = 56, RT_CS_S_EXIT = 60,
    RT_CS_S_SCHED_SETAFFINITY = 203
};

/* Slot states, monotonic except the FREE reuse: FREE -> STARTING -> RUNNING ->
   FAULTING -> ENDED|FAULTED -> FREE. */
enum {
    RT_CS_FREE = 0, RT_CS_STARTING = 1, RT_CS_RUNNING = 2,
    RT_CS_FAULTING = 3, RT_CS_ENDED = 4, RT_CS_FAULTED = 5
};

/* Public fault codes, lxllib_cell_status / lxllib_cell_detail. */
enum {
    RT_CS_OK = 0, RT_CS_PANIC = 1, RT_CS_MEMORY = 2,
    RT_CS_STACK = 3, RT_CS_DEADLOCK = 4, RT_CS_EXIT = 5
};

struct rt_cellpub {
    uint32_t state;             /* atomic; offset 0, claimed by CAS from FREE */
    uint32_t id;                /* slot number, 1..31; 0 when the slot is free */
    uint32_t key;               /* protection key of this Cell's memory (0: none) */
    uint32_t pkru;              /* the Cell's PKRU value, for diagnostics */
    int32_t tid;                /* the worker thread's Linux tid (handler lookup) */
    int32_t efd;                /* this Cell's internal eventfd, or -1 (diagnostics) */
    uint32_t cancel;            /* atomic: drop asked this Cell to stop */
    uint32_t cancel_seen;       /* the root task has been cancelled once */
    uint32_t joiner;            /* atomic: joiner Cell id + 1, 0 when none */
    uint32_t parent;            /* spawning Cell's id */
    uint32_t exited;            /* CLONE_CHILD_CLEARTID / CLONE_CHILD_SETTID word */
    uint32_t crit;              /* atomic: helper-pool lock held (escalation) */
    uint32_t unwinding;         /* atomic: reclaiming; a new fault escalates */
    uint32_t joined;            /* a join has consumed the result */
    uint32_t fault;             /* 1 when status != 0 */
    int32_t status;             /* RT_CS_OK .. RT_CS_EXIT (meaningful when terminal) */
    int32_t code;               /* trap/exit code or pkey (same as detail) */
    int32_t pkey;               /* memory fault pkey, -1 when not a key fault */
    int64_t detail;             /* code for panic/exit, pkey for memory */
    uint64_t addr;              /* fault address for memory faults */
    uint64_t pthread;           /* pthread_t (dynamic build) */
    uint32_t dyn;               /* 1: pthread workers, 0: raw clone workers */
    uint64_t cur_stk;           /* key-0 mirror: current task's stack mapping base */
    uint64_t root_stk;          /* key-0 mirror: root stack mapping base (guard at base) */
    uint64_t jb[8];             /* saved rbx,rbp,r12-r15,rsp,rip: the unwind target */
    char* osstack;              /* static build's OS stack mapping (guard page at base) */
    char* altstack;             /* key-0 alternate signal stack */
    size_t osstack_size;
    rt_cell* ctx;               /* private half, allocated by the worker thread */
    void* (*run)(void*);        /* wrapper run[A, R] called with the receiver's Job box */
    int64_t job_size;           /* trusted sizeof(Job[A, R]) */
    int64_t result_size;        /* trusted sizeof(Pkg[R]) */
    void* stage;                /* key-0 raw mmap: Job in, Pkg out */
    size_t stage_size;          /* mapped bytes of stage */
    void* endpoint_rx;          /* Rx at Job byte 8 (sides 1 and 3) */
    void* endpoint_tx;          /* Tx at Job byte 8 (side 2) or 16 (side 3) */
    uint32_t ep_owned;          /* atomic: endpoint ownership transferred to this slot */
    char msg[512];
    char where[256];
} __attribute__((aligned(64)));
typedef struct rt_cellpub rt_cellpub;

static rt_cellpub rt_cellpubs[RT_CS_SLOTS];

/* Provided by the per-Cell memory, ring and guard includes before this file. */
static rt_cell* rt_cell_enter(unsigned id, struct rt_cellpub* pub);
static void rt_cell_leave(rt_cell* ctx);
static void rt_cell_quiesce(void);
static void rt_cell_fds_close(void);
static void rt_ring_reclaim(unsigned id, int fault);
static void rt_cell_wake_joiner(rt_cellpub* pub);
static void rt_cell_publish_terminal(rt_cellpub* pub, uint32_t state);

/* ---- small helpers */

static inline int rt_cs_is_err(long r) { return r < 0 && r > -4096; }

static void rt_cs_copy(char* dst, size_t cap, const char* src, size_t n) {
    size_t i = 0;
    if (src)
        for (; i < n && i + 1 < cap; i++) {
            char c = src[i];
            if (!c) break;
            dst[i] = c;
        }
    dst[i] = 0;
}
static int rt_cs_stage_map(int64_t job_size, int64_t result_size, size_t* out) {
    if (job_size < 0 || result_size < 0) return 0;
    uint64_t need = (uint64_t)job_size;
    if ((uint64_t)result_size > need) need = (uint64_t)result_size;
    if (need == 0) need = 1;
    if (need > (uint64_t)INT64_MAX - (RT_CS_PAGE - 1)) return 0;
    *out = (size_t)((need + (RT_CS_PAGE - 1)) & ~(uint64_t)(RT_CS_PAGE - 1));
    return 1;
}

static void* rt_cs_stage_alloc(size_t n) {
    i64 r = sys6(S_MMAP, 0, (i64)n, 3, 0x22, -1, 0);
    return (r < 0 && r > -4096) ? 0 : (void*)r;
}

static void rt_cs_stage_free(rt_cellpub* pub) {
    if (pub->stage) SYS(S_MUNMAP, pub->stage, pub->stage_size, 0);
    pub->stage = 0;
    pub->stage_size = 0;
}

/* No thread was launched. Restore both owners before the library drops Job. */
static void rt_cs_transfer_back(rt_cellpub* pub) {
    if (!__atomic_exchange_n(&pub->ep_owned, 0, __ATOMIC_ACQ_REL)) return;
    if (!rt_ring_transfer(pub->endpoint_rx, pub->endpoint_tx, pub->id, pub->parent))
        rt_ring_reclaim(pub->id, 1);
}

/* A worker that failed during startup closed its endpoints as a fault (its
   owner thread could not run the normal reclaim path). Any leftover endpoint
   ownership is closed by the joining/dropping Cell instead. */
static void rt_cs_settle_endpoint(rt_cellpub* pub) {
    if (__atomic_exchange_n(&pub->ep_owned, 0, __ATOMIC_ACQ_REL))
        rt_ring_reclaim(pub->id, 1);
}

static void rt_cs_copyz(char* dst, size_t cap, const char* src) {
    size_t i = 0;
    if (src)
        for (; i + 1 < cap && src[i]; i++) dst[i] = src[i];
    dst[i] = 0;
}

/* The fault handler runs with PKRU = key 0 only: this copies byte by byte,
   touches only key-0 literals and the key-0 pub. */
static void rt_cs_hcopy(char* dst, size_t cap, const char* src) {
    size_t i = 0;
    if (src) {
        while (i + 1 < cap) {
            char c = src[i];
            if (!c) break;
            dst[i++] = c;
        }
    }
    dst[i] = 0;
}

/* ---- asm: unwind target and the raw clone entry (freestanding, no libc) */

__asm__(
".pushsection .text.rt_cell_setjmp,\"ax\",@progbits\n"
".globl rt_cell_setjmp\n"
".type rt_cell_setjmp,@function\n"
"rt_cell_setjmp:\n"
"movq %rbx, 0(%rdi)\n"
"movq %rbp, 8(%rdi)\n"
"movq %r12, 16(%rdi)\n"
"movq %r13, 24(%rdi)\n"
"movq %r14, 32(%rdi)\n"
"movq %r15, 40(%rdi)\n"
"leaq 8(%rsp), %rax\n"
"movq %rax, 48(%rdi)\n"
"movq (%rsp), %rax\n"
"movq %rax, 56(%rdi)\n"
"xorl %eax, %eax\n"
"ret\n"
".size rt_cell_setjmp, .-rt_cell_setjmp\n"
".popsection\n");

__asm__(
".pushsection .text.rt_cell_unwind,\"ax\",@progbits\n"
".globl rt_cell_unwind\n"
".type rt_cell_unwind,@function\n"
"rt_cell_unwind:\n"
"movq 0(%rdi), %rbx\n"
"movq 8(%rdi), %rbp\n"
"movq 16(%rdi), %r12\n"
"movq 24(%rdi), %r13\n"
"movq 32(%rdi), %r14\n"
"movq 40(%rdi), %r15\n"
"movq 48(%rdi), %rsp\n"
"movq 56(%rdi), %rdx\n"
"movl $1, %eax\n"
"jmp *%rdx\n"
".size rt_cell_unwind, .-rt_cell_unwind\n"
".popsection\n");

/* long rt_cell_clone_call(pub, child_stack, parent_tid, child_tid): raw clone
   of a thread sharing the address space. The child inherits pub in r12 across
   the syscall and enters rt_cell_clone_child on its own stack. */
__asm__(
".pushsection .text.rt_cell_clone_call,\"ax\",@progbits\n"
".globl rt_cell_clone_call\n"
".type rt_cell_clone_call,@function\n"
"rt_cell_clone_call:\n"
"pushq %rbx\n"
"pushq %r12\n"
"movq %rdi, %r12\n"
"movq %rcx, %r10\n"
"movq $0x01350f00, %rdi\n"      /* VM|FS|FILES|SIGHAND|THREAD|SYSVSEM|PARENT_SETTID|CHILD_SETTID|CHILD_CLEARTID */
"xorl %r8d, %r8d\n"
"movl $56, %eax\n"              /* __NR_clone */
"syscall\n"
"testq %rax, %rax\n"
"jz rt_cell_clone_child_call\n"
"popq %r12\n"
"popq %rbx\n"
"ret\n"
"rt_cell_clone_child_call:\n"
"movq %r12, %rdi\n"
"andq $-16, %rsp\n"
"call rt_cell_clone_child\n"
"ud2\n"
".size rt_cell_clone_call, .-rt_cell_clone_call\n"
".popsection\n");

extern long rt_cell_clone_call(void* pub, void* stack, int* parent_tid, int* child_tid);
extern int rt_cell_setjmp(uint64_t* jb) __attribute__((returns_twice));
extern void rt_cell_unwind(uint64_t* jb) __attribute__((noreturn));

/* ---- fault recording and the unwind */

static void rt_cs_set_fault(rt_cellpub* pub, int status, int64_t detail,
                            const char* msg, size_t msgn, const char* where) {
    pub->status = status;
    pub->fault = 1;
    pub->detail = detail;
    pub->code = (int32_t)detail;
    if (status == RT_CS_MEMORY) pub->pkey = (int32_t)detail;
    else pub->pkey = -1;
    rt_cs_copy(pub->msg, sizeof pub->msg, msg, msgn);
    rt_cs_copyz(pub->where, sizeof pub->where, where);
}

/* Start unwinding: record FAULTING, flush this Cell's output, then restore the
   trampoline's frame; no drop glue runs (the heap is reclaimed whole). A
   fault before the setjmp point (startup) has no frame to return to, so end
   this thread after publishing the fault. */
static void rt_cell_begin_unwind(rt_cellpub* pub) {
    pub->unwinding = 1;
    __atomic_store_n(&pub->state, RT_CS_FAULTING, __ATOMIC_RELEASE);
    rt_flush();
}

__attribute__((noreturn)) static void rt_cell_finish_unwind(rt_cellpub* pub) {
    if (!pub->jb[6]) {
        /* A fault before the setjmp point (startup): no thread frame to return
           to. Close any endpoint ownership left on the slot, publish the
           terminal state with both wakes, and end this thread. */
        if (__atomic_exchange_n(&pub->ep_owned, 0, __ATOMIC_ACQ_REL))
            rt_ring_reclaim(pub->id, 1);
        pub->tid = 0;
        rt_cell_publish_terminal(pub, RT_CS_FAULTED);
        for (;;) SYS(RT_CS_S_EXIT, 0, 0, 0);
    }
    rt_cell_unwind(pub->jb);
}

__attribute__((noreturn)) static void rt_cell_contain(int code, const char* msg, const char* where) {
    rt_cellpub* pub = RTC()->pub;
    int status = code == 14 ? RT_CS_DEADLOCK : RT_CS_PANIC;
    int64_t detail = code == 14 ? 0 : code;
    rt_cell_begin_unwind(pub);
    rt_cs_set_fault(pub, status, detail, msg, msg ? 511 : 0, where);
    rt_cell_finish_unwind(pub);
}

__attribute__((noreturn)) static void rt_cell_contain_panic(lxl_str msg, const char* where) {
    rt_cellpub* pub = RTC()->pub;
    rt_cell_begin_unwind(pub);
    pub->status = RT_CS_PANIC;
    pub->fault = 1;
    pub->detail = 12;
    pub->code = 12;
    pub->pkey = -1;
    rt_cs_copy(pub->msg, sizeof pub->msg, msg.p, msg.len);
    rt_cs_copyz(pub->where, sizeof pub->where, where);
    rt_cell_finish_unwind(pub);
}

__attribute__((noreturn)) static void rt_cell_contain_with(int code, const char* msg, const char* with, const char* where) {
    rt_cellpub* pub = RTC()->pub;
    rt_cell_begin_unwind(pub);
    size_t i = 0;
    rt_cs_copyz(pub->msg, sizeof pub->msg, msg);
    while (pub->msg[i] && i + 1 < sizeof pub->msg) i++;
    if (with) {
        const char* a = " (the with at ";
        for (size_t k = 0; a[k] && i + 1 < sizeof pub->msg; k++) pub->msg[i++] = a[k];
        for (size_t k = 0; with[k] && i + 1 < sizeof pub->msg; k++) pub->msg[i++] = with[k];
        if (i + 1 < sizeof pub->msg) pub->msg[i++] = ')';
        pub->msg[i] = 0;
    }
    pub->status = RT_CS_PANIC;
    pub->fault = 1;
    pub->detail = code;
    pub->code = code;
    pub->pkey = -1;
    rt_cs_copyz(pub->where, sizeof pub->where, where);
    rt_cell_finish_unwind(pub);
}

__attribute__((noreturn)) static void rt_cell_contain_exit(int64_t code) {
    rt_cellpub* pub = RTC()->pub;
    rt_cell_begin_unwind(pub);
    pub->status = RT_CS_EXIT;
    pub->fault = 1;
    pub->detail = code;
    pub->code = (int32_t)code;
    pub->pkey = -1;
    pub->addr = 0;
    rt_cs_copy(pub->msg, sizeof pub->msg, "exit", 4);
    pub->where[0] = 0;
    rt_cell_finish_unwind(pub);
}

/* Called after sigreturn, when the Cell's PKRU is restored and the handler is
   off the altstack; the same entry as the trap path. */
__attribute__((noreturn, used, noinline)) static void rt_cell_unwound(void* p) {
    rt_cellpub* pub = (rt_cellpub*)p;
    rt_cell_unwind(pub->jb);
}

static void rt_cell_default_action(int sig) {
    struct k_sigaction sa = {0};
    SYS4(S_RT_SIGACTION, sig, &sa, 0, 8);
}

/* The SIGSEGV/SIGBUS/SIGFPE/SIGILL handler's worker arm: reads only key-0
   memory (the pub table, altstack, strings), records the fault and rewrites
   the interrupted context to return through sigreturn at rt_cell_unwound.
   Returns 1 when it handled (or escalated) the fault, 0 when this thread is
   not a worker Cell. */
static int rt_cell_signal_fault(int sig, void* si, void* uc) {
    int32_t tid = (int32_t)SYS(S_GETTID, 0, 0, 0);
    rt_cellpub* pub = 0;
    for (int i = 1; i < RT_CS_SLOTS; i++) {
        rt_cellpub* p = &rt_cellpubs[i];
        int32_t t = __atomic_load_n(&p->tid, __ATOMIC_ACQUIRE);
        if (t && t == tid) { pub = p; break; }
    }
    if (!pub) return 0;
    /* A fault while already unwinding/reclaiming, or while the helper pool's
       lock is held, cannot be cleaned up safely: take the default action. */
    if (__atomic_load_n(&pub->unwinding, __ATOMIC_ACQUIRE) ||
        __atomic_load_n(&pub->crit, __ATOMIC_ACQUIRE)) {
        rt_cell_default_action(sig);
        return 1;
    }
    uint64_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
    if (st != RT_CS_RUNNING) {
        rt_cell_default_action(sig);
        return 1;
    }
    int code = *(int*)((char*)si + 8);            /* si_code */
    uint64_t addr = *(uint64_t*)((char*)si + 16); /* si_addr */
    int pkey = (sig == 11 && code == 4) ? *(int*)((char*)si + 32) : -1; /* SEGV_PKUERR */
    uint64_t ursp = *(uint64_t*)((char*)uc + 160);

    int is_stack = 0;
    uint64_t cs = __atomic_load_n(&pub->cur_stk, __ATOMIC_ACQUIRE);
    uint64_t root = __atomic_load_n(&pub->root_stk, __ATOMIC_ACQUIRE);
    uint64_t guard = RT_GUARD;
    /* cell_stack.inc's root stack has RT_CS_ROOT_GUARD (64 KiB); the static
       build's OS stack keeps its 4 KiB guard page. */
    if (cs && cs == root && cs != (uint64_t)(uintptr_t)pub->osstack) guard = (uint64_t)64 << 10;
    if (cs && addr >= cs && addr < cs + guard) is_stack = 1;
    if (!is_stack && sig == 11 && code != 4 && addr <= ursp && ursp - addr <= 65536) is_stack = 1;

    pub->addr = addr;
    pub->unwinding = 1;
    if (is_stack) {
        pub->status = RT_CS_STACK;
        pub->fault = 1;
        pub->detail = 0;
        pub->code = 0;
        pub->pkey = -1;
        rt_cs_hcopy(pub->msg, sizeof pub->msg, "stack overflow");
        pub->where[0] = 0;
    } else if (sig == 11 || sig == 7) {
        pub->status = RT_CS_MEMORY;
        pub->fault = 1;
        pub->detail = pkey;
        pub->code = pkey;
        pub->pkey = pkey;
        rt_cs_hcopy(pub->msg, sizeof pub->msg,
                    pkey >= 0 ? "memory violation (protection key)" : "memory violation");
        pub->where[0] = 0;
    } else {
        pub->status = RT_CS_PANIC;
        pub->fault = 1;
        pub->detail = 128 + sig;
        pub->code = 128 + sig;
        pub->pkey = -1;
        rt_cs_hcopy(pub->msg, sizeof pub->msg, "fault signal");
        pub->where[0] = 0;
    }
    __atomic_store_n(&pub->state, RT_CS_FAULTING, __ATOMIC_RELEASE);
    /* Rewrite the saved context: RDI = pub, RIP = rt_cell_unwound, RSP aligned
       as a function entry below the setjmp point. sigreturn restores PKRU. */
    *(uint64_t*)((char*)uc + 104) = (uint64_t)(uintptr_t)pub;              /* REG_RDI */
    *(uint64_t*)((char*)uc + 160) = pub->jb[6] - 8;                        /* REG_RSP */
    *(uint64_t*)((char*)uc + 168) = (uint64_t)(uintptr_t)&rt_cell_unwound; /* REG_RIP */
    return 1;
}

/* ---- cancellation (design 11.5): cooperative on the way out, forced if the
   Cell parks again after it was cancelled, so cancellation terminates an
   infinite park. */

static int rt_cell_cancel_pending(void) {
    if (RTC()->id == 0) return 0;
    rt_cellpub* pub = RTC()->pub;
    return pub && __atomic_load_n(&pub->cancel, __ATOMIC_ACQUIRE);
}

__attribute__((noreturn)) static void rt_cell_cancel_unwind(rt_cellpub* pub) {
    pub->status = RT_CS_OK;
    pub->fault = 0;
    pub->detail = 0;
    pub->code = 0;
    pub->pkey = -1;
    pub->addr = 0;
    pub->msg[0] = 0;
    pub->where[0] = 0;
    rt_cell_begin_unwind(pub);
    rt_cell_finish_unwind(pub);
}

static void rt_cell_cancel_point(bool parking) {
    if (RTC()->id == 0) return;
    rt_cellpub* pub = RTC()->pub;
    if (!pub || !__atomic_load_n(&pub->cancel, __ATOMIC_ACQUIRE)) return;
    if (!pub->cancel_seen) {
        pub->cancel_seen = 1;
        rt_cancel(&rt_root);
        if (rt_root.state == RT_PARKED) rt_wake(&rt_root);
        return;
    }
    /* Observation (checkpoint/yield) must still return Cancelled during cleanup. */
    if (parking) rt_cell_cancel_unwind(pub);
}

/* Raised around the helper pool's lock: a fault while it is held escalates.
   Helper threads inherit the Cell's %gs base, so this path checks the tid. */
static void rt_cell_crit_add(int d) {
    if (RTC()->id == 0) return;
    rt_cellpub* pub = RTC()->pub;
    if (!pub) return;
    if ((int32_t)SYS(S_GETTID, 0, 0, 0) != __atomic_load_n(&pub->tid, __ATOMIC_ACQUIRE)) return;
    if (d > 0) __atomic_add_fetch(&pub->crit, 1, __ATOMIC_ACQ_REL);
    else __atomic_sub_fetch(&pub->crit, 1, __ATOMIC_RELEASE);
}

/* Raised around locks that only a Cell's own thread can take (the ring
   directory, arena and wake-slot locks). Helpers never take these locks, so
   no gettid system call or locked instruction is needed: only this thread
   writes pub->crit and its own signal handler reads it. The helper-pool and
   descriptor-table locks keep rt_cell_crit_add with its tid check. */
static void rt_cell_crit_add_self(int d) {
    if (RTC()->id == 0) return;
    rt_cellpub* pub = RTC()->pub;
    if (!pub) return;
    uint32_t v = __atomic_load_n(&pub->crit, __ATOMIC_RELAXED);
    __atomic_store_n(&pub->crit, d > 0 ? v + 1u : v - 1u, __ATOMIC_RELEASE);
}

/* rt_switch hook: the key-0 mirror of the running task's stack guard. */
static void rt_cell_set_stack(char* stk) {
    if (RTC()->id == 0) return;
    rt_cellpub* pub = RTC()->pub;
    if (!pub) return;
    uint64_t v = stk ? (uint64_t)(uintptr_t)stk : pub->root_stk;
    __atomic_store_n(&pub->cur_stk, v, __ATOMIC_RELEASE);
}

/* ---- worker thread entry */

static void rt_cell_thread_setup(rt_cellpub* pub) {
    struct { void* sp; int flags; size_t size; } ss = {pub->altstack, 0, RT_CS_ALTSTACK};
    if (pub->altstack) SYS(S_SIGALTSTACK, &ss, 0, 0);
    /* Block every asynchronous signal; leave the synchronous faults unblocked. */
    uint64_t mask = ~(uint64_t)0;
    mask &= ~((uint64_t)1 << (4 - 1));   /* SIGILL */
    mask &= ~((uint64_t)1 << (7 - 1));   /* SIGBUS */
    mask &= ~((uint64_t)1 << (8 - 1));   /* SIGFPE */
    mask &= ~((uint64_t)1 << (11 - 1));  /* SIGSEGV */
    SYS4(S_RT_SIGPROCMASK, 2, &mask, 0, 8);
}

/* The terminal state store (release) is paired with the joiner's seq-cst
   store of pub->joiner + recheck; see rt_cell_wait_terminal(). */
static void rt_cell_wake_joiner(rt_cellpub* pub) {
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    uint32_t j = __atomic_load_n(&pub->joiner, __ATOMIC_ACQUIRE);
    if (j) rt_wake_raw_cell(j - 1u);
}

/* Publish ENDED/FAULTED with release ordering, then wake both kinds of waiter:
   a joining task in another Cell through that Cell's eventfd, and a parent
   reaping children in its own reclaim through the key-0 state futex (no
   scheduler is available there). */
static void rt_cell_publish_terminal(rt_cellpub* pub, uint32_t state) {
    __atomic_store_n(&pub->state, state, __ATOMIC_RELEASE);
    SYS4(S_FUTEX, &pub->state, K_FUTEX_WAKE_PRIVATE, 0x7fffffff, 0);
    rt_cell_wake_joiner(pub);
}

static void rt_cell_publish_failed(rt_cellpub* pub, int status, int64_t detail,
                                   const char* msg, const char* where) {
    pub->fault = 1;
    pub->unwinding = 1;
    rt_cs_set_fault(pub, status, detail, msg, msg ? 511 : 0, where);
    /* Startup failed before rt_cell_enter: endpoints moved to this slot
       must be closed as a fault before the terminal state is published. */
    if (__atomic_exchange_n(&pub->ep_owned, 0, __ATOMIC_ACQ_REL))
        rt_ring_reclaim(pub->id, 1);
    pub->tid = 0;
    rt_cell_publish_terminal(pub, RT_CS_FAULTED);
}

/* Wait for a launched child to reach ENDED/FAULTED on its own thread. Used
   only during the parent's reclaim, where the scheduler must not run: a key-0
   futex wait on pub->state, paired with rt_cell_publish_terminal's wake. */
static void rt_cell_wait_terminal_futex(rt_cellpub* pub) {
    for (;;) {
        uint32_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
        if (st >= RT_CS_ENDED) return;
        SYS4(S_FUTEX, &pub->state, K_FUTEX_WAIT_PRIVATE, st, 0);
    }
}

/* Shared slot finalizer: the child is terminal (or was never launched and is
   still STARTING). Settle any endpoint ownership, reap the OS thread, free
   the key-0 mappings and staging blob, clear every field, and publish FREE.
   No fault text is printed here (the Handle drop prints for an unjoined fault;
   a parent's reclaim must not). */
static void rt_cell_free_slot(rt_cellpub* pub) {
    rt_cs_settle_endpoint(pub);
    /* Until FREE is published no other live Cell can own this id, so also
       close any ring side or arena slot that a fault in the spawn transfer
       window may have left with this id without an ep_owned marker. */
    rt_ring_reclaim(pub->id, 1);
    if (pub->dyn) {
        int (*joinfn)(unsigned long, void**) =
            (int (*)(unsigned long, void**))rt_n_libc[7];
        if (joinfn && pub->pthread) joinfn((unsigned long)pub->pthread, 0);
    } else {
        /* CLONE_CHILD_CLEARTID wakes with FUTEX_WAKE (shared), not private. */
        for (;;) {
            uint32_t v = __atomic_load_n(&pub->exited, __ATOMIC_ACQUIRE);
            if (!v) break;
            SYS4(S_FUTEX, &pub->exited, 0 /* FUTEX_WAIT */, v, 0);
        }
    }
    if (pub->osstack) SYS(S_MUNMAP, pub->osstack, pub->osstack_size, 0);
    if (pub->altstack) SYS(S_MUNMAP, pub->altstack, RT_CS_ALTSTACK, 0);
    rt_cs_stage_free(pub);
    pub->osstack = 0;
    pub->altstack = 0;
    pub->osstack_size = 0;
    pub->pthread = 0;
    pub->dyn = 0;
    pub->ctx = 0;
    pub->run = 0;
    pub->job_size = 0;
    pub->result_size = 0;
    pub->endpoint_rx = 0;
    pub->endpoint_tx = 0;
    pub->ep_owned = 0;
    pub->tid = 0;
    pub->efd = -1;
    __atomic_store_n(&pub->parent, 0, __ATOMIC_RELEASE);
    pub->key = 0;
    pub->pkru = 0;
    pub->cancel = 0;
    pub->cancel_seen = 0;
    pub->joiner = 0;
    pub->exited = 0;
    pub->crit = 0;
    pub->unwinding = 0;
    pub->joined = 0;
    pub->fault = 0;
    pub->status = 0;
    pub->code = 0;
    pub->pkey = -1;
    pub->detail = 0;
    pub->addr = 0;
    pub->cur_stk = 0;
    pub->root_stk = 0;
    pub->msg[0] = 0;
    pub->where[0] = 0;
    pub->id = 0;
    __atomic_store_n(&pub->state, RT_CS_FREE, __ATOMIC_RELEASE);
}

/* On a Cell's normal end or fault reclaim, before it closes its rings, arena
   or fds: cancel every live child whose parent is this Cell, wait for each
   child's terminal state (the child reaps its own descendants first), and
   free each child slot exactly once. The Cell's own ring and arena mappings
   stay alive until the children have closed their endpoints. */
static void rt_cell_reap_children(rt_cellpub* self) {
    uint32_t pid = self->id;
    if (!pid) return;               /* Cell 0 faults end the process */
    for (uint32_t i = 1; i < RT_CS_SLOTS; i++) {
        rt_cellpub* p = &rt_cellpubs[i];
        uint32_t st = __atomic_load_n(&p->state, __ATOMIC_ACQUIRE);
        if (st == RT_CS_FREE) continue;
        if (__atomic_load_n(&p->parent, __ATOMIC_ACQUIRE) != pid) continue;
        if (p->id != i) continue;
        if (st == RT_CS_STARTING) {
            /* Spawn never published RUNNING: the launch and the RUNNING store
               are one crit window, and a fault inside it escalates, so no
               thread is live for this slot. Recover it without waiting. */
            rt_cell_free_slot(p);
            continue;
        }
        if (st == RT_CS_RUNNING) {
            __atomic_store_n(&p->cancel, 1, __ATOMIC_RELEASE);
            __atomic_thread_fence(__ATOMIC_SEQ_CST);
            rt_wake_cell(i);
        }
        rt_cell_wait_terminal_futex(p);
        rt_cell_free_slot(p);
    }
}

/* The worker's user callback runs on a keyed, guarded root stack. */
#include "cell_stack.inc"

static void rt_cell_body(rt_cellpub* pub) {
    /* The unwind target is set before any runtime call, so a signal fault at
       any point after the thread starts returns through sigreturn here. */
    if (rt_cell_setjmp(pub->jb) == 0) {
        while (__atomic_load_n(&pub->state, __ATOMIC_ACQUIRE) == RT_CS_STARTING) {
            SYS4(S_FUTEX, &pub->state, K_FUTEX_WAIT_PRIVATE, RT_CS_STARTING, 0);
        }
        if (__atomic_load_n(&pub->state, __ATOMIC_ACQUIRE) != RT_CS_RUNNING) {
            rt_cell_publish_failed(pub, RT_CS_PANIC, 12, "worker start cancelled", "runtime");
            return;
        }
        rt_cell_thread_setup(pub);
        rt_cell* ctx = rt_cell_enter(pub->id, pub);
        if (!ctx) {
            rt_cell_publish_failed(pub, RT_CS_PANIC, 2, "out of memory", "runtime");
            return;
        }
        pub->ctx = ctx;
        pub->key = ctx->key;
        ctx->heap.inline_ok = !rt_check;
        rt_wake_ensure_self();
        pub->efd = rt_wake_self_fd();
        pub->root_stk = pub->osstack ? (uint64_t)(uintptr_t)pub->osstack : 0;
        pub->cur_stk = pub->root_stk;
        char* sp = (char*)__builtin_frame_address(0);
        if (pub->osstack) {
            rt_stack_top = (char*)pub->osstack + pub->osstack_size - 64;
            rt_stack_max = pub->osstack_size - RT_CS_OGUARD - 64;
        } else {
            rt_stack_top = sp;
            rt_stack_max = (size_t)8 << 20;
        }
        /* The Job box is rebuilt in this Cell's heap from the key-0 staging
           buffer; the run wrapper consumes it with fromPtr (freeing the box
           and dropping its fields). The returned Pkg box is copied to the
           same staging buffer and freed on this worker. */
        void* jbox = rt_alloc((size_t)pub->job_size);
        if (pub->job_size > 0 && pub->stage)
            memcpy(jbox, pub->stage, (size_t)pub->job_size);
        void* rbox = rt_cell_call(pub->run, jbox);
        if (!rbox) {
            pub->status = RT_CS_PANIC;
            pub->detail = 12;
            pub->code = 12;
            pub->pkey = -1;
            pub->fault = 1;
            rt_cs_copyz(pub->msg, sizeof pub->msg, "empty cell result");
            pub->where[0] = 0;
        } else {
            if (pub->result_size > 0 && pub->stage)
                memcpy(pub->stage, rbox, (size_t)pub->result_size);
            rt_free(rbox);
            pub->status = RT_CS_OK;
            pub->detail = 0;
            pub->code = 0;
            pub->pkey = -1;
            pub->fault = 0;
        }
    }
    /* Reclaim (a normal end, a trap containment or a signal fault). Read the
       context from pub: locals changed after setjmp are not preserved. */
    rt_cell* ctx = pub->ctx;
    pub->unwinding = 1;
    if (pub->status != RT_CS_OK) pub->fault = 1;
    __atomic_store_n(&pub->state, RT_CS_FAULTING, __ATOMIC_RELEASE);
    if (ctx) {
        rt_flush();
        int fault_flag = pub->fault ? 1 : 0;
        rt_cell_reap_children(pub);
        rt_ring_reclaim(pub->id, fault_flag);
        rt_wake_close_self();
        rt_cell_quiesce();
        if (!pub->fault) rt_local_drop_all();
        if (rt_check && !pub->fault && !pub->cancel_seen && rt_live != 0)
            __atomic_add_fetch(&rt_cells_leaked, rt_live, __ATOMIC_ACQ_REL);
        rt_cell_fds_close();
    } else if (__atomic_load_n(&pub->ep_owned, __ATOMIC_ACQUIRE)) {
        /* Startup failed before rt_cell_enter: the endpoints belong to this
           slot, so close them as a fault rather than leaving peers waiting. */
        rt_ring_reclaim(pub->id, 1);
    }
    __atomic_store_n(&pub->ep_owned, 0, __ATOMIC_RELEASE);
    pub->tid = 0;
    pub->efd = -1;
    if (ctx) rt_cell_leave(ctx);
    pub->ctx = 0;
    rt_cell_publish_terminal(pub, pub->fault ? RT_CS_FAULTED : RT_CS_ENDED);
}

static void rt_cell_clone_child(void* p) __asm__("rt_cell_clone_child") __attribute__((noreturn, used));
static void rt_cell_clone_child(void* p) {
    rt_cellpub* pub = (rt_cellpub*)p;
    __atomic_store_n(&pub->tid, (int32_t)SYS(S_GETTID, 0, 0, 0), __ATOMIC_RELEASE);
    rt_cell_body(pub);
    SYS(RT_CS_S_EXIT, 0, 0, 0);            /* exit(2): this thread only */
    for (;;) {}
}

static void* rt_cell_pthread_entry(void* p) {
    rt_cellpub* pub = (rt_cellpub*)p;
    __atomic_store_n(&pub->tid, (int32_t)SYS(S_GETTID, 0, 0, 0), __ATOMIC_RELEASE);
    rt_cell_body(pub);
    return 0;
}

/* ---- ABI */

static rt_cellpub* rt_cell_handle(void* h) {
    uintptr_t u = (uintptr_t)h;
    uintptr_t base = (uintptr_t)&rt_cellpubs[0];
    if (!h || u < base || u >= base + sizeof rt_cellpubs) return 0;
    if ((u - base) % sizeof(rt_cellpub)) return 0;
    rt_cellpub* p = (rt_cellpub*)h;
    uint32_t idx = (uint32_t)((u - base) / sizeof(rt_cellpub));
    if (idx == 0 || idx >= RT_CS_SLOTS) return 0;
    if (__atomic_load_n(&p->id, __ATOMIC_ACQUIRE) != idx) return 0;
    return p;
}

void* lxllib_cell_spawn(void* (*run)(void*), void* job, int64_t side,
                        int64_t job_size, int64_t result_size) {
    if (!run || !job) return 0;
    if (side < 0 || side > 3) return 0;
    if (job_size < 0 || result_size < 0) return 0;
    if (side == 3 && job_size != 24) return 0;
    if (side != 0 && side != 3 && job_size < 16) return 0;
    rt_wake_ensure_self();

    /* Dynamic programs use libc's pthread_create and pthread_join (the
       dynamic linker fills rt_n_libc[3]/[7]); static programs use raw clone
       with CLONE_CHILD_CLEARTID. A libc program missing either hook fails. */
    int use_pthread;
    if (rt_n_libc[3]) {
        if (!rt_n_libc[7]) return 0;
        use_pthread = 1;
    } else if (rt_n_libc[0]) {
        return 0;
    } else {
        use_pthread = 0;
    }

    rt_cellpub* pub = 0;
    uint32_t id = 0;
    for (uint32_t i = 1; i < RT_CS_SLOTS; i++) {
        uint32_t expect = RT_CS_FREE;
        rt_cellpub* p = &rt_cellpubs[i];
        if (__atomic_compare_exchange_n(&p->state, &expect, RT_CS_STARTING, false,
                                        __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
            pub = p;
            id = i;
            break;
        }
    }
    if (!pub) return 0;
    memset((char*)pub + sizeof(uint32_t), 0, sizeof *pub - sizeof(uint32_t));
    pub->id = id;
    __atomic_store_n(&pub->parent, RTC()->id, __ATOMIC_RELEASE);
    pub->pkey = -1;
    pub->run = run;
    pub->job_size = job_size;
    pub->result_size = result_size;

    size_t stage_size = 0;
    if (!rt_cs_stage_map(job_size, result_size, &stage_size)) goto fail;
    void* stage = rt_cs_stage_alloc(stage_size);
    if (!stage) goto fail;
    pub->stage = stage;
    pub->stage_size = stage_size;
    if (job_size > 0) memcpy(stage, job, (size_t)job_size);

    long alt = sys6(S_MMAP, 0, RT_CS_ALTSTACK, 3, 0x22, -1, 0);
    if (rt_cs_is_err(alt)) goto fail;
    pub->altstack = (char*)alt;
    long stk = 0;
    if (!use_pthread) {
        stk = sys6(S_MMAP, 0, RT_CS_OSTACK + RT_CS_OGUARD, 3, 0x4022, -1, 0);
        if (rt_cs_is_err(stk)) goto fail;
        pub->osstack = (char*)stk;
        pub->osstack_size = RT_CS_OSTACK + RT_CS_OGUARD;
        if (SYS(RT_CS_S_MPROTECT, stk, RT_CS_OGUARD, 0) != 0) goto fail;
    }

    /* The endpoint words are the inline Rx/Tx (Job.f is the first 8 bytes, A
       starts at its 8-byte aligned offset): side 1/2 has one at byte 8 and
       side 3 has Rx at byte 8 and Tx at byte 16. Move ring ownership to the
       worker slot before the thread can start. */
    if (side != 0) {
        void* ep = 0;
        memcpy(&ep, (const char*)job + 8, sizeof ep);
        if (!ep) goto fail;
        if (side == 2) pub->endpoint_tx = ep;
        else pub->endpoint_rx = ep;
        if (side == 3) {
            memcpy(&pub->endpoint_tx, (const char*)job + 16, sizeof ep);
            if (!pub->endpoint_tx) goto fail;
        }
        /* Mark ownership before the transfer: a fault between a successful
           transfer and a later store would otherwise orphan the sides under
           the child id. transfer_back treats a failed transfer as a no-op. */
        __atomic_store_n(&pub->ep_owned, 1, __ATOMIC_RELEASE);
        if (!rt_ring_transfer(pub->endpoint_rx, pub->endpoint_tx, pub->parent, id)) goto fail;
    }

    /* Launching the thread and publishing RUNNING are one crit window: a
       synchronous fault inside it escalates instead of leaving a STARTING
       slot with a live thread, so a parent reclaim that sees STARTING knows
       no thread exists and can recover the slot directly. */
    rt_cell_crit_add(1);
    unsigned long all = ~0UL, old = 0;
    SYS4(S_RT_SIGPROCMASK, 2, &all, &old, 8);
    long tid = 0;
    if (use_pthread) {
        typedef unsigned long rt_pthread_t;
        int (*create)(rt_pthread_t*, const void*, void* (*)(void*), void*) =
            (int (*)(rt_pthread_t*, const void*, void* (*)(void*), void*))rt_n_libc[3];
        rt_pthread_t th = 0;
        int rc = create(&th, 0, rt_cell_pthread_entry, pub);
        if (rc != 0) {
            SYS4(S_RT_SIGPROCMASK, 2, &old, 0, 8);
            rt_cell_crit_add(-1);
            goto fail;
        }
        pub->pthread = (uint64_t)th;
        pub->dyn = 1;
    } else {
        char* top = (char*)((uintptr_t)(pub->osstack + pub->osstack_size) & ~(uintptr_t)15);
        tid = rt_cell_clone_call(pub, top, (int*)&pub->tid, (int*)&pub->exited);
        if (rt_cs_is_err(tid)) {
            SYS4(S_RT_SIGPROCMASK, 2, &old, 0, 8);
            rt_cell_crit_add(-1);
            goto fail;
        }
        __atomic_store_n(&pub->tid, (int32_t)tid, __ATOMIC_RELEASE);
    }
    SYS4(S_RT_SIGPROCMASK, 2, &old, 0, 8);
    /* From here on a Cell exists: fork/setenv/chdir are refused (exit 15). */
    __atomic_store_n(&rt_cell_spawned, 1, __ATOMIC_RELEASE);

    __atomic_store_n(&pub->state, RT_CS_RUNNING, __ATOMIC_RELEASE);
    SYS4(S_FUTEX, &pub->state, K_FUTEX_WAKE_PRIVATE, 1, 0);
    rt_cell_crit_add(-1);

    /* Spawn succeeded: the caller's Job box is consumed by the runtime. */
    rt_free(job);
    return (void*)pub;

fail:
    /* Failure leaves both job and its endpoints with the caller. */
    rt_cs_transfer_back(pub);
    rt_cs_stage_free(pub);
    if (pub->osstack) SYS(S_MUNMAP, pub->osstack, pub->osstack_size, 0);
    if (pub->altstack) SYS(S_MUNMAP, pub->altstack, RT_CS_ALTSTACK, 0);
    pub->osstack = 0;
    pub->altstack = 0;
    pub->osstack_size = 0;
    pub->endpoint_rx = 0;
    pub->endpoint_tx = 0;
    pub->ep_owned = 0;
    pub->parent = 0;
    pub->id = 0;
    __atomic_store_n(&pub->state, RT_CS_FREE, __ATOMIC_RELEASE);
    return 0;
}

/* Fallback when this Cell has no eventfd/epoll: park 1 ms at a time so its
   reactor keeps running; a cancelled or expired park falls back to a raw
   1 ms sleep so the loop never busy-spins. */
static void rt_cell_wait_terminal_fallback(rt_cellpub* pub) {
    for (;;) {
        uint32_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
        if (st >= RT_CS_ENDED) return;
        rt_nopark("cells: wait");
        int r = lxllib_task_sleep(1, "cells: wait");
        if (r != 0) {
            struct { int64_t s, ns; } d = {0, 1000000};
            SYS(S_NANOSLEEP, &d, 0, 0);
        }
    }
}

/* Park the calling task until pub reaches ENDED/FAULTED, woken by the target's
   eventfd write or by the periodic same-Cell scan. The joiner flag is stored
   before the terminal recheck with a seq-cst fence, paired with the target's
   state store-release + seq-cst fence + joiner load; exactly one side sees the
   other, so no wakeup is lost around the sleep. */
static void rt_cell_wait_terminal(rt_cellpub* pub) {
    rt_wake_ensure_self();
    if (!rt_wake_self_active()) {
        rt_cell_wait_terminal_fallback(pub);
        return;
    }
    rt_cell* cell = RTC()->self;
    uint32_t me = (uint32_t)RTC()->id + 1u;
    for (;;) {
        uint32_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
        if (st >= RT_CS_ENDED) {
            if (__atomic_load_n(&pub->joiner, __ATOMIC_ACQUIRE) == me)
                __atomic_store_n(&pub->joiner, 0, __ATOMIC_RELEASE);
            return;
        }
        __atomic_store_n(&pub->joiner, me, __ATOMIC_RELAXED);
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
        if (st >= RT_CS_ENDED) {
            if (__atomic_load_n(&pub->joiner, __ATOMIC_ACQUIRE) == me)
                __atomic_store_n(&pub->joiner, 0, __ATOMIC_RELEASE);
            return;
        }
        rt_jwait jw;
        jw.next = cell->jwaits;
        jw.state = &pub->state;
        jw.terminal = RT_CS_ENDED;
        jw.task = rt_cur;
        cell->jwaits = &jw;
        /* Join consumes the handle: a task deadline cannot abandon the worker. */
        rt_park(false, "cells: wait");
        struct rt_jwait** pp = &cell->jwaits;
        while (*pp && *pp != &jw) pp = &(*pp)->next;
        if (*pp == &jw) *pp = jw.next;
        st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
        if (st >= RT_CS_ENDED) {
            if (__atomic_load_n(&pub->joiner, __ATOMIC_ACQUIRE) == me)
                __atomic_store_n(&pub->joiner, 0, __ATOMIC_RELEASE);
            return;
        }
    }
}

void* lxllib_cell_join(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    if (!pub) return 0;
    rt_cell_wait_terminal(pub);
    pub->joined = 1;
    rt_cs_settle_endpoint(pub);
    if (pub->status != RT_CS_OK || pub->cancel_seen || !pub->stage) return 0;
    size_t n = (size_t)pub->result_size;
    void* pkg = rt_alloc(n);
    if (n) memcpy(pkg, pub->stage, n);
    return pkg;
}

int64_t lxllib_cell_status(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    if (!pub) return -1;
    uint32_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
    if (st < RT_CS_ENDED) return -1;
    return (int64_t)pub->status;
}

int64_t lxllib_cell_detail(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    if (!pub) return -1;
    return pub->detail;
}

const char* lxllib_cell_message(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    return pub ? pub->msg : "";
}

const char* lxllib_cell_where(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    return pub ? pub->where : "";
}

int64_t lxllib_cell_address(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    return pub ? (int64_t)pub->addr : 0;
}

/* drop: cancel an unjoined Cell, wait for its end, print an unjoined fault,
   reap the thread (CLONE_CHILD_CLEARTID futex or pthread_join), free the
   stacks and release the slot. */
void lxllib_cell_drop(void* handle) {
    rt_cellpub* pub = rt_cell_handle(handle);
    if (!pub) return;
    uint32_t st = __atomic_load_n(&pub->state, __ATOMIC_ACQUIRE);
    if (st < RT_CS_ENDED) {
        __atomic_store_n(&pub->cancel, 1, __ATOMIC_RELEASE);
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        rt_wake_cell(pub->id);
    }
    rt_cell_wait_terminal(pub);
    rt_cs_settle_endpoint(pub);
    if (!pub->joined && pub->status != RT_CS_OK) {
        eputs("Lexell: Cell "); eputd(pub->id); eputs(": ");
        eputs(pub->msg[0] ? pub->msg : "faulted");
        if (pub->where[0]) { eputs(" at "); eputs(pub->where); }
        eputs(" (not joined)\n");
        eflush();
    }
    rt_cell_free_slot(pub);
}

int64_t lxllib_cell_id(void) { return (int64_t)RTC()->id; }

int64_t lxllib_cell_isolation(void) { return (int64_t)rt_nkeys; }

int64_t lxllib_cell_pin(int64_t cpu) {
    if (cpu < 0 || cpu >= 1024) return 22;   /* EINVAL */
    uint64_t mask[16];
    memset(mask, 0, sizeof mask);
    mask[cpu / 64] = (uint64_t)1 << (cpu % 64);
    long r = SYS(RT_CS_S_SCHED_SETAFFINITY, 0, sizeof mask, mask);
    if (rt_cs_is_err(r)) return -r;
    return r < 0 ? 1 : 0;
}

#endif /* RT_CELLS */
