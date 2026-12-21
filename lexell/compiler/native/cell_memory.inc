/* Cell memory: protection keys, the keyed mapping registry, and bulk reclaim (design/cells.md
   7 and 11.3). Included by native/rt.c in the cell build only (-DRT_CELLS), after rt_cell and
   rt_cell_defaults (or a prototype for it), RTC() and the SYS helpers, and before the worker
   module. struct rt_cellpub is opaque here: rt_cell_enter stores the pointer (NULL for Cell 0;
   the worker module attaches Cell 0's public half later) and never dereferences it.

   Every mapping belonging to a Cell (rt_cell itself, heap chunks and large blocks, the large-block
   pool, coroutine stacks, io_uring SQ/CQ rings, aligned allocations) carries the Cell's key and
   is recorded in rt_cell.regions, so a faulted Cell can be reclaimed with munmap alone. Worker
   OS stacks, their altstacks and transit blobs are key 0 and are NOT recorded; they use sys_mmap
   or sys6(S_MMAP, ...) directly. The Cell's own OS stack and Cell 0's static altstack are key 0
   too. THP heap chunks are keyed by sys_mmap_thp after it trims the over-mapping (7.2). */

#define RT_CM_PAGE 4096u
/* Keys 1..14 at most: key 0 is always enabled and key 15 stays unused with AD=1 in every PKRU
   value (rt_pkru_for_key), so PKRU != 0 and Zen's XINUSE[PKRU] state is never cleared to zero
   across sigreturn XRSTOR.  Signal altstacks and worker OS stacks are key 0 (mapped directly,
   not through the keyed allocator), and the kernel enters every handler with key 0 enabled. */
#define RT_CM_KEYS_MAX 14
#define RT_CM_ARCH_SET_GS 0x1001
/* Linux pkey syscalls (x86-64); local so rt.c's syscall enum need not change. */
#define RT_CM_S_PKEY_MPROTECT 329
#define RT_CM_S_PKEY_ALLOC 330
#define RT_CM_S_PKEY_FREE 331
/* The kernel's initial PKRU in a signal handler: key 0 enabled (AD=0), every other key AD=1,
   WD=0 (including key 15, which is never allocated). */
#define RT_CM_PKRU_KEY0 0x55555554u

static int rt_keys[RT_CM_KEYS_MAX];
static int rt_nkeys;                    /* keys held: 0 means no fence (fallback) */
/* Cell 0's PKRU, in key-0 memory, set by rt_cell_enter(0, ...). rt_segv reads it after the
   kernel reset PKRU to key 0 only, before touching Cell 0's keyed rt_cell fields. */
static uint32_t rt_main_pkru;

/* getenv is defined later in rt.c; this declaration is compatible with that definition. */
char* getenv(const char* name);
static void rt_cell_defaults(rt_cell* ctx);

static inline size_t rt_cm_page_up(size_t n) {
    if (n > ~(size_t)0 - (RT_CM_PAGE - 1)) return 0;
    return (n + (RT_CM_PAGE - 1)) & ~(size_t)(RT_CM_PAGE - 1);
}

/* ---- PKRU --------------------------------------------------------------------------------- */

/* PKRU for a Cell holding key (1..RT_CM_KEYS_MAX = 14): key 0 and the Cell's key enabled
   (AD=0, WD=0); every other key, key 15 included, keeps AD=1.  Any key outside 1..14 is left
   untouched so key 0 stays enabled and key 15 keeps AD=1 (PKRU is never 0). */
static inline uint32_t rt_pkru_for_key(int key) {
    if (key < 1 || key > RT_CM_KEYS_MAX) return RT_CM_PKRU_KEY0;
    return RT_CM_PKRU_KEY0 & ~(3u << (2 * key));
}

/* WRPKRU. Only call when OSPKE was found and a key is held (rt_nkeys > 0). */
static inline void rt_pkru_write(uint32_t v) {
    uint32_t eax = v;
    __asm__ volatile(".byte 0x0f, 0x01, 0xef" : : "a"(eax), "c"(0), "d"(0) : "memory");
}

/* The key number for a Cell id, or 0 when keys are off. Cell c uses keys[c mod K], so Cells 0
   to K-1 have distinct keys and Cells c and c+1 never share one while K >= 2. */
static inline int rt_key_for_cell(unsigned id) {
    return rt_nkeys > 0 ? rt_keys[id % (unsigned)rt_nkeys] : 0;
}

/* A signal handler enters with PKRU = 0x55555554 (key 0 only). Worker Cell faults never call
   this: they rewrite the saved context and sigreturn restores the interrupted PKRU. Cell 0's
   rt_segv calls it, guarded by "worker lookup returned false" and "gettid() == rt_main_tid",
   before reading keyed rt_cell fields (rt_cur, rt_stack_*). rt_main_pkru is in key-0 memory.
   No memory is touched here and no lock is taken. */
static void rt_sig_pkru_restore(void) {
    if (rt_nkeys > 0 && rt_main_pkru) rt_pkru_write(rt_main_pkru);
}

/* ---- keys --------------------------------------------------------------------------------- */

/* HW_MPK covers OSPKE plus the live pkey_alloc/pkey_free probe in rt_hw_init, so no-mpk,
   LXL_CPU=v3, a KVM-masked OSPKE or a seccomp filter all leave the key pool empty (fallback). */
static void rt_keys_init(void) {
    rt_nkeys = 0;
    if (!(rt_hw_caps & RT_HW_BIT(HW_MPK))) return;
    int want = RT_CM_KEYS_MAX;
    const char* e = getenv("LXL_CELL_KEYS");
    if (e && *e) {
        while (*e == ' ' || (*e >= '\t' && *e <= '\r')) e++;
        int neg = *e == '-';
        if (*e == '-' || *e == '+') e++;
        long v = 0;
        int any = 0;
        while (*e >= '0' && *e <= '9') {
            any = 1;
            if (v < 1000000) v = v * 10 + (*e - '0');
            e++;
        }
        want = any ? (int)(neg ? -v : v) : 0;
    }
    if (want < 0) want = 0;
    if (want > RT_CM_KEYS_MAX) want = RT_CM_KEYS_MAX;
    for (int i = 0; i < want; i++) {
        i64 r = SYS(RT_CM_S_PKEY_ALLOC, 0, 0, 0);      /* pkey_alloc(0, 0) */
        if (r <= 0) break;                             /* ENOSYS/EINVAL/ENOSPC */
        if (r > RT_CM_KEYS_MAX) {                      /* never hold key 15: it keeps AD=1 */
            SYS(RT_CM_S_PKEY_FREE, r, 0, 0);
            break;
        }
        rt_keys[i] = (int)r;
        rt_nkeys++;
    }
}

/* ---- the region registry ------------------------------------------------------------------ */

/* One keyed mapping. The array is itself a keyed private mapping (not listed in itself): it is
   unmapped after the entries and before the rt_cell, so bulk reclamation can iterate it safely
   even though the mappings it lists include the Cell's heap. */
struct rt_region {
    void* p;
    size_t n;
};

static inline rt_cell* rt_cm_cur(void) { return RTC()->self; }

static inline i64 rt_pkey_mprotect(void* p, size_t n, int prot, int key) {
    return SYS4(RT_CM_S_PKEY_MPROTECT, (i64)(uintptr_t)p, (i64)n, prot, key);
}

static int rt_region_add(rt_cell* ctx, void* p, size_t n) {
    if (!ctx || !p || !n) return 0;
    if (ctx->nregions == ctx->cregions) {
        size_t ncap = ctx->cregions ? ctx->cregions * 2 : 32;
        if (ncap < ctx->cregions || ncap > ~(size_t)0 / sizeof(struct rt_region)) return 0;
        size_t mapn = rt_cm_page_up(ncap * sizeof(struct rt_region));
        if (!mapn) return 0;
        i64 r = sys6(S_MMAP, 0, (i64)mapn, 3, 0x22, -1, 0);
        if (r < 0 && r > -4096) return 0;
        struct rt_region* nr = (struct rt_region*)r;
        if (ctx->key) {
            if (rt_pkey_mprotect(nr, mapn, 3, ctx->key) != 0) {
                SYS(S_MUNMAP, nr, mapn, 0);
                return 0;
            }
        }
        if (ctx->regions) {
            memcpy(nr, ctx->regions, ctx->nregions * sizeof(struct rt_region));
            size_t oldn = rt_cm_page_up(ctx->cregions * sizeof(struct rt_region));
            SYS(S_MUNMAP, ctx->regions, oldn, 0);
        }
        ctx->regions = nr;
        ctx->cregions = ncap;
    }
    ctx->regions[ctx->nregions].p = p;
    ctx->regions[ctx->nregions].n = n;
    ctx->nregions++;
    return 1;
}

static inline void rt_region_move(rt_cell* ctx, void* oldp, void* newp, size_t newn) {
    if (!ctx || !oldp) return;
    if (ctx->regions) {
        for (size_t i = 0; i < ctx->nregions; i++) {
            if (ctx->regions[i].p == oldp) {
                ctx->regions[i].p = newp;
                ctx->regions[i].n = newn;
                return;
            }
        }
    }
    sys_exit(15);                 /* mremap must only operate on a registered mapping */
}

/* Key an existing mapping for ctx and record it. Used by sys_mmap_thp after its trim. */
static int rt_key_region(rt_cell* ctx, void* p, size_t n) {
    if (!ctx || !p || !n) return 0;
    size_t mapn = rt_cm_page_up(n);
    if (!mapn) return 0;
    if (ctx->key && rt_pkey_mprotect(p, mapn, 3, ctx->key) != 0) return 0;
    return rt_region_add(ctx, p, mapn);
}

/* ---- keyed mappings ----------------------------------------------------------------------- */

/* mmap, pkey_mprotect to ctx's key (when keys are held), and record in ctx->regions. Returns 0
   on failure with nothing left mapped or recorded. The length recorded and protected is page
   rounded, as the kernel maps it. */
static void* rt_mmap_keyed_ctx(rt_cell* ctx, size_t n, int prot, int flags, int fd, i64 off) {
    if (!ctx || !n) return 0;
    size_t mapn = rt_cm_page_up(n);
    if (!mapn) return 0;
    i64 r = sys6(S_MMAP, 0, (i64)n, prot, flags, fd, off);
    if (r < 0 && r > -4096) return 0;
    void* p = (void*)r;
    if (!rt_key_region(ctx, p, n)) {
        SYS(S_MUNMAP, p, mapn, 0);
        return 0;
    }
    return p;
}

static void* rt_mmap_keyed(size_t n) {
    return rt_mmap_keyed_ctx(rt_cm_cur(), n, 3, 0x22, -1, 0);
}
static void* rt_mmap_keyed_flags(size_t n, int prot, int flags, int fd, i64 off) {
    return rt_mmap_keyed_ctx(rt_cm_cur(), n, prot, flags, fd, off);
}

/* Remove the ownership record first. Never issue a second munmap for a stale address:
   it may already have been reused by another Cell. */
static void rt_munmap_keyed(void* p, size_t n) {
    rt_cell* ctx = rt_cm_cur();
    for (size_t i = 0; i < ctx->nregions; i++) {
        if (ctx->regions[i].p != p) continue;
        if (ctx->regions[i].n != rt_cm_page_up(n)) sys_exit(15);
        ctx->regions[i] = ctx->regions[--ctx->nregions];
        SYS(S_MUNMAP, p, n, 0);
        return;
    }
    sys_exit(15);
}

/* mremap a keyed large block: the key stays with the mapping (MREMAP_MAYMOVE); update the
   registry's base and length when the kernel moves it. */
static i64 rt_mremap_keyed(void* oldp, size_t oldn, size_t newn) {
    i64 r = sys6(S_MREMAP, (i64)oldp, (i64)oldn, (i64)newn, 1, 0, 0);   /* MREMAP_MAYMOVE */
    if (r < 0 && r > -4096) return r;
    size_t mapn = rt_cm_page_up(newn);
    rt_region_move(rt_cm_cur(), oldp, (void*)r, mapn ? mapn : newn);
    return r;
}

/* ---- Cell enter and leave ---------------------------------------------------------------- */

/* Allocate and key a Cell context, publish its %gs base and PKRU, and call rt_cell_defaults
   (which initialises the state fields other than the identity and registry). Cell 0 calls this
   in rt_init with pub NULL (the worker module attaches its public half later); a worker's
   trampoline calls it on its own thread before any runtime code. struct rt_cellpub stays opaque.
   Returns 0 (leaving gs, PKRU and mappings untouched) when the mapping or pkeymprotect fails. */
static rt_cell* rt_cell_enter(unsigned id, struct rt_cellpub* pub) {
    size_t mapn = rt_cm_page_up(sizeof(rt_cell));
    if (!mapn) return 0;
    i64 r = sys6(S_MMAP, 0, (i64)mapn, 3, 0x22, -1, 0);
    if (r < 0 && r > -4096) return 0;
    rt_cell* ctx = (rt_cell*)r;
    int key = rt_key_for_cell(id);
    uint32_t pkru = key ? rt_pkru_for_key(key) : 0;
    ctx->self = ctx;
    ctx->id = id;
    ctx->key = key;
    ctx->pub = pub;
    ctx->regions = 0;
    ctx->nregions = 0;
    ctx->cregions = 0;
    if (key && rt_pkey_mprotect(ctx, mapn, 3, key) != 0) {
        SYS(S_MUNMAP, ctx, mapn, 0);
        return 0;
    }
    if (SYS4(S_ARCH_PRCTL, RT_CM_ARCH_SET_GS, (i64)(uintptr_t)ctx, 0, 0) != 0) {
        SYS(S_MUNMAP, ctx, mapn, 0);
        return 0;
    }
    if (key) rt_pkru_write(pkru);
    if (id == 0) rt_main_pkru = pkru;          /* key-0 state for Cell 0's rt_segv */
    rt_cell_defaults(ctx);
    __atomic_add_fetch(&rt_active_cells, 1, __ATOMIC_RELAXED);
    return ctx;
}

/* Bulk reclaim (design/cells.md 11.3 step 7): unmap every keyed region, then the region table,
   then the rt_cell itself last; clear %gs and leave the thread on key 0 only. Must run on the
   Cell's own OS stack (not on a keyed coroutine stack), after the runtime has quiesced the
   kernel and closed fds/rings. Key-0 mappings (worker OS stack, altstack, transit blobs) are
   not here: the slot owner frees them. */
static void rt_cell_leave(rt_cell* ctx) {
    if (!ctx) return;
    struct rt_region* rs = ctx->regions;
    size_t n = ctx->nregions;
    size_t cap = ctx->cregions;
    int had_keys = rt_nkeys > 0;
    size_t ctxmap = rt_cm_page_up(sizeof(rt_cell));
    __atomic_sub_fetch(&rt_active_cells, 1, __ATOMIC_RELAXED);
    SYS4(S_ARCH_PRCTL, RT_CM_ARCH_SET_GS, 0, 0, 0);       /* no more %gs:0 accesses */
    if (rs) {
        for (size_t i = 0; i < n; i++)
            if (rs[i].p) SYS(S_MUNMAP, rs[i].p, rs[i].n, 0);
        size_t tmap = cap ? rt_cm_page_up(cap * sizeof(struct rt_region)) : 0;
        if (tmap) SYS(S_MUNMAP, rs, tmap, 0);
    }
    if (ctxmap) SYS(S_MUNMAP, ctx, ctxmap, 0);
    if (had_keys) rt_pkru_write(RT_CM_PKRU_KEY0);        /* key 0 only for thread teardown */
}
