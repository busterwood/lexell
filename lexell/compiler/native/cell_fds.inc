/* Runtime-owned file descriptors of a worker Cell (design/cells.md 11.3 step 4).
   Included by rt.c in the cell build only; the normal build compiles none of it.

   Fields used in rt_cell:
     unsigned id;       Cell 0 is 0 (its descriptors die with the process); workers nonzero
     uint64_t* fdown;   candidate bitmap of descriptor numbers this Cell opened (key 0 mmap)
     int64_t nfdown;     bits covered by fdown (always a multiple of 64)
   The bitmap is only a scan list: the truth is the process-wide owner table below, in key 0
   memory. A normal close clears both; reclamation closes a set bit only if the owner table
   still names this Cell, so a number that was closed and reused by another Cell or thread is
   never closed again. The owner table and the table lock are key 0 because every Cell and a
   Cell's helper threads must reach them; fdown is also key 0 so a helper thread running a
   blocking open can record it without touching the Cell's private keyed heap. */
#ifdef RT_CELLS
#define RT_FDOWN_LK_TAKEN 1
#define RT_FDOWN_MAX_FD ((int64_t)1 << 24)       /* at most 16 Mi descriptor numbers */
#define RT_MAP_PRIV_ANON 0x22                    /* MAP_PRIVATE | MAP_ANONYMOUS */
#define RT_S_DUP2 33                             /* declared later in the tasks section */
#define RT_FDOWN_EBADF 9                         /* EBADF: not this Cell's descriptor */

static uint32_t rt_fdown_lk;                     /* process-wide spinlock for both tables */
static uint64_t* rt_fdown_owner;                 /* [fd] -> CellCtx pointer, 0 for none */
static int64_t rt_fdown_cap;                     /* entries in rt_fdown_owner */

static void rt_fdown_lock(void) {
    rt_cell_crit_add(1);
    uint32_t c = 0;
    if (__atomic_compare_exchange_n(&rt_fdown_lk, &c, RT_FDOWN_LK_TAKEN, false, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
        return;
    while (__atomic_exchange_n(&rt_fdown_lk, RT_FDOWN_LK_TAKEN, __ATOMIC_ACQUIRE) != 0)
        while (__atomic_load_n(&rt_fdown_lk, __ATOMIC_RELAXED)) __builtin_ia32_pause();
}
static void rt_fdown_unlock(void) {
    __atomic_store_n(&rt_fdown_lk, 0, __ATOMIC_RELEASE);
    rt_cell_crit_add(-1);
}
static int64_t rt_fdown_pages(int64_t n) { return (n + 4095) & ~(int64_t)4095; }
static bool rt_fdown_map(int64_t n, void** out) {
    i64 m = sys6(S_MMAP, 0, n, 3, RT_MAP_PRIV_ANON, -1, 0);
    if (m < 0 && m > -4096) m = 0;
    if (!m) return false;
    *out = (void*)m;
    return true;
}

/* Make rt_fdown_owner cover fd; lock held. Grows by doubling and keeps the old entries. */
static bool rt_fdown_own_room(int64_t fd) {
    if (fd < 0 || fd > RT_FDOWN_MAX_FD) return false;
    if (fd < rt_fdown_cap) return true;
    int64_t cap = rt_fdown_cap ? rt_fdown_cap : 64;
    while (cap <= fd) cap *= 2;
    int64_t bytes = cap * (int64_t)sizeof(uint64_t);
    void* p;
    if (!rt_fdown_map(rt_fdown_pages(bytes), &p)) return false;
    if (rt_fdown_owner) {
        memcpy(p, rt_fdown_owner, (size_t)(rt_fdown_cap * (int64_t)sizeof(uint64_t)));
        SYS(S_MUNMAP, rt_fdown_owner, rt_fdown_pages(rt_fdown_cap * (int64_t)sizeof(uint64_t)), 0);
    }
    __atomic_store_n(&rt_fdown_owner, (uint64_t*)p, __ATOMIC_RELEASE);
    __atomic_store_n(&rt_fdown_cap, cap, __ATOMIC_RELEASE);
    return true;
}

/* Set fd's candidate bit in ctx; lock held. */
static bool rt_fdown_bit_add(rt_cell* ctx, int64_t fd) {
    if (fd < 0 || fd > RT_FDOWN_MAX_FD) return false;
    if (ctx->fdown && fd < ctx->nfdown) {
        ctx->fdown[fd >> 6] |= (uint64_t)1 << (fd & 63);
        return true;
    }
    int64_t bits = ctx->fdown && ctx->nfdown ? ctx->nfdown : 1024;
    while (bits <= fd) bits *= 2;
    int64_t oldbytes = (ctx->fdown ? ctx->nfdown / 64 : 0) * (int64_t)sizeof(uint64_t);
    int64_t newbytes = (bits / 64) * (int64_t)sizeof(uint64_t);
    void* p;
    if (!rt_fdown_map(rt_fdown_pages(newbytes), &p)) return false;
    if (ctx->fdown) {
        memcpy(p, ctx->fdown, (size_t)oldbytes);
        SYS(S_MUNMAP, ctx->fdown, rt_fdown_pages(oldbytes), 0);
    }
    ctx->fdown = (uint64_t*)p;
    ctx->nfdown = bits;
    ctx->fdown[fd >> 6] |= (uint64_t)1 << (fd & 63);
    return true;
}

/* The owner table entry for fd; lock held. An entry is 0 for untracked descriptors: Cell 0's
   (the process's, including stdio), the runtime's own high-numbered descriptors, and ones a C
   library opened. */
static uint64_t rt_fdown_owner_of(int64_t fd) {
    if (fd < 0 || fd >= rt_fdown_cap) return 0;
    return __atomic_load_n(&rt_fdown_owner[fd], __ATOMIC_RELAXED);
}

/* Record that fd is a runtime-opened descriptor owned by the running Cell. Call after the
   creating syscall succeeded, before returning it to the program. Cell 0 is not tracked: its
   descriptors are the process's and a fault in Cell 0 ends every thread. A descriptor already
   registered to another Cell is left with that owner and bit (marking never steals another
   Cell's registration); reclamation checks the entry against its Cell before closing, so a
   stale candidate bit is harmless. */
static void rt_cell_fd_mark(int64_t fd) {
    if (fd < 0 || fd > RT_FDOWN_MAX_FD) return;
    rt_cell* ctx = RTC()->self;
    if (!ctx || ctx->id == 0) return;
    uint64_t self = (uint64_t)(uintptr_t)ctx;
    rt_fdown_lock();
    if (rt_fdown_own_room(fd)) {
        uint64_t old = rt_fdown_owner_of(fd);
        if ((old == 0 || old == self) && rt_fdown_bit_add(ctx, fd))
            __atomic_store_n(&rt_fdown_owner[fd], self, __ATOMIC_RELEASE);
    }
    rt_fdown_unlock();
}

/* Whether an untracked fd may be one libc opened for a worker: in a dynamically linked program
   the program's own extern open, socketpair and so on are libc's, which mark nothing, so the
   worker that opened such a descriptor must be able to close it. Never stdio, nor the numbers
   the runtime keeps its own descriptors at. */
static i64 rt_fd_base(void);
static bool rt_fd_foreign(int64_t fd) { return rt_n_libc[0] && fd > 2 && fd < rt_fd_base(); }

/* Close fd for the running Cell: clear its ownership and candidate bit, then close while the
   table lock is held so a concurrent reclamation or another close cannot race the number's
   reuse. A Cell can close only descriptors it owns: Cell 0 owns untracked descriptors, and a
   worker owns the marked descriptors the runtime opened for it. Closing another Cell's
   descriptor, or a worker closing an untracked one (stdio, the runtime's epoll/eventfd; but
   see rt_fd_foreign), fails with EBADF and leaves it open and owned. Returns the raw syscall result
   (callers wrap it in sysret where they need errno). */
static i64 rt_cell_fd_close(int64_t fd) {
    rt_cell* ctx = RTC()->self;
    bool worker = ctx && ctx->id != 0;
    uint64_t self = ctx ? (uint64_t)(uintptr_t)ctx : 0;
    if (fd < 0) return -(i64)RT_FDOWN_EBADF;
    if (!worker && !__atomic_load_n(&rt_fdown_cap, __ATOMIC_ACQUIRE))
        return SYS(S_CLOSE, fd, 0, 0);
    rt_fdown_lock();
    uint64_t own = rt_fdown_owner_of(fd);
    if ((own != 0 && own != self) || (own == 0 && worker && !rt_fd_foreign(fd))) {
        rt_fdown_unlock();
        return -(i64)RT_FDOWN_EBADF;
    }
    if (own != 0) {
        __atomic_store_n(&rt_fdown_owner[fd], 0, __ATOMIC_RELEASE);
        if (ctx->fdown && fd < ctx->nfdown)
            ctx->fdown[fd >> 6] &= ~((uint64_t)1 << (fd & 63));
    }
    i64 r = SYS(S_CLOSE, fd, 0, 0);
    rt_fdown_unlock();
    return r;
}

/* Reclamation's close of one candidate: close only if the owner table still names ctx. The
   entry is cleared before the kernel close, under the same lock, so a number that was reused
   by another Cell after a normal close (or a stale candidate bit) is left alone. */
static void rt_cell_fd_close_owned(rt_cell* ctx, int64_t fd) {
    if (fd < 0 || fd > RT_FDOWN_MAX_FD) return;
    rt_fdown_lock();
    if (fd < rt_fdown_cap && rt_fdown_owner[fd] == (uint64_t)(uintptr_t)ctx) {
        __atomic_store_n(&rt_fdown_owner[fd], 0, __ATOMIC_RELEASE);
        SYS(S_CLOSE, fd, 0, 0);
    }
    rt_fdown_unlock();
}

/* dup2 wrapper: the kernel closes newfd and makes it a copy of oldfd. dup2 is allowed only
   between descriptors the calling Cell already owns (or, for Cell 0, untracked ones): newfd
   must not belong to another worker, and a worker may not target an untracked descriptor
   (stdio, the runtime's high-numbered epoll/eventfd/signalfd, a C library's) or duplicate
   one. Refusing before the syscall with EBADF leaves every descriptor and its owner entry
   untouched; on success the number keeps the same owner (or stays untracked), and the lock
   keeps a concurrent mark or reclamation from interleaving with the replacement. */
static i64 rt_cell_fd_dup2(int64_t oldfd, int64_t newfd) {
    rt_cell* ctx = RTC()->self;
    bool worker = ctx && ctx->id != 0;
    uint64_t self = ctx ? (uint64_t)(uintptr_t)ctx : 0;
    if (oldfd < 0 || newfd < 0) return -(i64)RT_FDOWN_EBADF;
    if (!worker && !__atomic_load_n(&rt_fdown_cap, __ATOMIC_ACQUIRE))
        return SYS(RT_S_DUP2, oldfd, newfd, 0);
    rt_fdown_lock();
    uint64_t oo = rt_fdown_owner_of(oldfd);
    uint64_t no = rt_fdown_owner_of(newfd);
    if ((oo != 0 && oo != self) || (no != 0 && no != self) ||
        (worker && (oo != self || no != self))) {
        rt_fdown_unlock();
        return -(i64)RT_FDOWN_EBADF;
    }
    i64 r = SYS(RT_S_DUP2, oldfd, newfd, 0);
    rt_fdown_unlock();
    return r;
}

/* Reclamation step 4 (design/cells.md 11.3): close every runtime-opened descriptor of the
   running worker Cell. Runs on the Cell's own thread after its helpers have quiesced, so no
   mark can race the scan. Idempotent: the scan list is detached first. Stdio, descriptors a C
   library opened, and the runtime's own epoll set, helper-pool eventfd and io_uring ring are
   never marked and so are not touched here. */
__attribute__((used)) static void rt_cell_fds_close(void) {
    rt_cell* ctx = RTC()->self;
    if (!ctx || ctx->id == 0) return;
    uint64_t* bm = ctx->fdown;
    int64_t bits = ctx->nfdown;
    ctx->fdown = 0;
    ctx->nfdown = 0;
    if (!bm) return;
    for (int64_t i = 0; i < bits / 64; i++) {
        uint64_t w = bm[i];
        while (w) {
            int b = __builtin_ctzll(w);
            w &= w - 1;
            rt_cell_fd_close_owned(ctx, i * 64 + b);
        }
    }
    SYS(S_MUNMAP, bm, rt_fdown_pages((bits / 64) * (int64_t)sizeof(uint64_t)), 0);
}
#endif
