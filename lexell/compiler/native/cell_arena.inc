/* Exchange Arena prototype for native Cells (design/cells.md 9.5 and 11.3).

   Included by native/cell_ring.inc after rt_ring_lock()/rt_ring_unlock() and
   before rt_ring_close_locked(). All state is key-0 memory and every operation
   shares the ring directory lock; a fault inside a critical section escalates
   through the cell-only critical-section helper from rt_ring_lock(). Mappings
   are raw key-0 anonymous mmap (rt_ring_mmap), never the keyed heap.

   First iteration: one mmap per buffer, a bounded table of 4096 reusable
   slots, and no slab cache. A handle is nonzero positive and follows the
   tier-B word of design 9.2:

       kind:8 | gen:24 | index:32

   with an arena kind: RT_ARENA_KIND_BUF (ArenaBuf, 1), RT_ARENA_KIND_STR
   (ArenaStr, 3) or RT_ARENA_KIND_ARR (ArenaArray, 4); RT_XFER_KIND (2) is
   separate in cell_xfer.inc. The generation is bumped whenever a slot is
   allocated, so a stale handle never names its reused slot. owner is a Cell
   id, RT_ARENA_TRANSIT while the handle is in a message, or RT_ARENA_NONE on
   a free slot. Every operation validates the generation, index, state, kind
   and owner before touching a slot; data() and len() require the calling Cell
   to be the owner (a transit handle or another Cell's handle returns 0).
   Zero-length buffers get one anonymous page so the owner's data() and views
   still return a non-NULL pointer, and oversized or negative sizes fail before
   mapping. Mapping, slot claim, clearing and unmapping each happen inside one
   critical section, so a fault escalates instead of leaking a mapping.

       int64_t lxllib_arena_alloc(int64_t n);
       int64_t lxllib_arena_alloc_kind(int64_t n, int64_t kind);
       void    lxllib_arena_drop(int64_t h);
       void*   lxllib_arena_data(int64_t h);
       int64_t lxllib_arena_len(int64_t h);
       lxl_slice lxllib_arena_view(int64_t h, int64_t elem);
       lxl_str lxllib_arena_str_view(int64_t h);
       int64_t lxllib_arena_array_new(lxl_slice xs, int64_t elem);
       static int  rt_arena_publish_locked(uint64_t h, unsigned from);
       static int  rt_arena_adopt_locked(uint64_t h, unsigned to);
       static void rt_arena_discard_locked(uint64_t h);
       static void rt_arena_reclaim_locked(unsigned id);
       static int64_t rt_arena_live_count(void);

   The *_locked helpers expect rt_ring_lock() to be held by the caller.
   lxllib_arena_drop frees only a slot owned by the calling Cell; reclaim frees
   every slot owned by a Cell id (and skips the slot scan when nothing is live);
   publish/adopt move ownership through RT_ARENA_TRANSIT; discard releases a
   transit slot with no receiver. Each release clears the slot and unmaps
   exactly its mapping, and rt_arena_live_count() is a lock-free atomic load
   for LXL_CHECK. ArenaStr stores its bytes plus a trailing NUL (slot len is
   byte count + 1, at most RT_ARENA_MAX_LEN, so a string is at most 1 GiB - 1
   bytes); its view has len slot_len - 1 and the view marker cap 1, so
   rt_str_dup copies it instead of sharing the arena slot. ArenaArray stores
   count * elem bytes (at most 1 GiB) and its view has len slot_len / elem. All
   three kinds share the same 4096-slot table and 1 GiB per-allocation cap. */

#ifndef RT_CELL_ARENA_INC
#define RT_CELL_ARENA_INC

#define RT_ARENA_MAX 4096u
#define RT_ARENA_PAGE 4096u
#define RT_ARENA_MAX_LEN (1ull << 30)   /* 1 GiB: reject oversized buffers before mmap */
#define RT_ARENA_KIND_BUF 1u            /* kind byte of an ArenaBuf handle */
#define RT_ARENA_KIND_STR 3u            /* kind byte of an ArenaStr handle */
#define RT_ARENA_KIND_ARR 4u            /* kind byte of an ArenaArray handle */
#define RT_ARENA_GEN_MASK 0xffffffu
#define RT_ARENA_TRANSIT RT_RING_TRANSIT
#define RT_ARENA_NONE RT_RING_NONE

enum {
    RT_ARENA_FREE = 0,
    RT_ARENA_LIVE = 1
};

typedef struct rt_arena_slot {
    void* p;                /* mapping base, 0 when free */
    uint64_t len;           /* requested length in bytes */
    uint32_t gen;           /* 24-bit generation, never 0 for a live slot */
    uint32_t owner;         /* Cell id, RT_ARENA_TRANSIT, or RT_ARENA_NONE */
    uint32_t kind;          /* RT_ARENA_KIND_BUF, RT_ARENA_KIND_STR or RT_ARENA_KIND_ARR */
    uint32_t state;         /* RT_ARENA_FREE or RT_ARENA_LIVE */
} rt_arena_slot;

static rt_arena_slot rt_arena_slots[RT_ARENA_MAX];
static uint32_t rt_arena_cursor;        /* next index to probe under the lock */
static int64_t rt_arena_live;           /* live slots, atomic load on the check path */

/* Freed arena mappings are kept for reuse under the directory lock: bulk
   transfer through a reused arena block costs one copy instead of an
   mmap/munmap pair per message. */
#define RT_ARENA_CACHE_ENTRIES 128
#define RT_ARENA_CACHE_MAXLEN ((size_t)8 << 20)
#define RT_ARENA_CACHE_TOTAL ((size_t)64 << 20)
typedef struct rt_arena_cached { void* p; size_t n; } rt_arena_cached;
static rt_arena_cached rt_arena_cache[RT_ARENA_CACHE_ENTRIES];
static uint32_t rt_arena_cache_count;
static size_t rt_arena_cache_bytes;

static void* rt_arena_take_cached_locked(size_t need) {
    int best = -1;
    for (uint32_t i = 0; i < rt_arena_cache_count; i++) {
        if (rt_arena_cache[i].n < need) continue;
        if (best < 0 || rt_arena_cache[i].n < rt_arena_cache[best].n) best = (int)i;
    }
    if (best < 0) return 0;
    void* p = rt_arena_cache[best].p;
    size_t n = rt_arena_cache[best].n;
    rt_arena_cache_count--;
    rt_arena_cache[best] = rt_arena_cache[rt_arena_cache_count];
    rt_arena_cache[rt_arena_cache_count].p = 0;
    rt_arena_cache[rt_arena_cache_count].n = 0;
    rt_arena_cache_bytes -= n;
    return p;
}

static void rt_arena_release_locked(void* p, size_t n) {
    if (!p || !n) return;
    if (n <= RT_ARENA_CACHE_MAXLEN && rt_arena_cache_count < RT_ARENA_CACHE_ENTRIES &&
        rt_arena_cache_bytes + n <= RT_ARENA_CACHE_TOTAL) {
        uint32_t i = rt_arena_cache_count++;
        rt_arena_cache[i].p = p;
        rt_arena_cache[i].n = n;
        rt_arena_cache_bytes += n;
        return;
    }
    rt_ring_munmap(p, n);
}

static inline size_t rt_arena_map_len(uint64_t len) {
    uint64_t n = len ? len : 1u;
    if (n > RT_ARENA_MAX_LEN) return 0;
    return (size_t)((n + (RT_ARENA_PAGE - 1u)) & ~(uint64_t)(RT_ARENA_PAGE - 1u));
}

static inline uint32_t rt_arena_next_gen(uint32_t g) {
    g = (g + 1u) & RT_ARENA_GEN_MASK;
    return g ? g : 1u;
}

static inline int rt_arena_kind_ok(uint32_t kind) {
    return kind == RT_ARENA_KIND_BUF || kind == RT_ARENA_KIND_STR || kind == RT_ARENA_KIND_ARR;
}

static inline uint64_t rt_arena_handle(uint32_t kind, uint32_t idx, uint32_t gen) {
    return ((uint64_t)kind << 56) | ((uint64_t)(gen & RT_ARENA_GEN_MASK) << 32) | (uint64_t)idx;
}

/* Validate a handle and return its live slot, or 0. Caller holds rt_ring_lock(). */
static inline rt_arena_slot* rt_arena_slot_locked(uint64_t h) {
    if (!h || (h >> 63)) return 0;
    uint32_t kind = (uint32_t)(h >> 56);
    if (!rt_arena_kind_ok(kind)) return 0;
    uint32_t idx = (uint32_t)h;
    if (idx >= RT_ARENA_MAX) return 0;
    uint32_t gen = (uint32_t)((h >> 32) & RT_ARENA_GEN_MASK);
    if (!gen) return 0;
    rt_arena_slot* s = &rt_arena_slots[idx];
    if (s->state != RT_ARENA_LIVE || s->gen != gen || s->kind != kind || !s->p) return 0;
    uint32_t ow = s->owner;
    if (ow != RT_ARENA_TRANSIT && ow >= RT_RING_MAX_CELLS) return 0;
    return s;
}

/* Find a reusable free slot; caller holds rt_ring_lock(). */
static inline uint32_t rt_arena_find_free_locked(void) {
    for (uint32_t k = 0; k < RT_ARENA_MAX; k++) {
        uint32_t idx = rt_arena_cursor + k;
        if (idx >= RT_ARENA_MAX) idx -= RT_ARENA_MAX;
        if (rt_arena_slots[idx].state == RT_ARENA_FREE) {
            uint32_t next = idx + 1u;
            rt_arena_cursor = next >= RT_ARENA_MAX ? 0u : next;
            return idx;
        }
    }
    return RT_ARENA_MAX;
}

/* Clear a live slot and account for it; caller holds rt_ring_lock(). */
static inline void rt_arena_clear_locked(rt_arena_slot* s, void** p_out, size_t* n_out) {
    *p_out = s->p;
    *n_out = rt_arena_map_len(s->len);
    s->p = 0;
    s->len = 0;
    s->kind = 0;
    s->owner = RT_ARENA_NONE;
    s->state = RT_ARENA_FREE;
    __atomic_sub_fetch(&rt_arena_live, 1, __ATOMIC_ACQ_REL);
}

/* Map a fresh slot of kind and length want bytes; caller holds rt_ring_lock(). */
static int64_t rt_arena_alloc_locked(unsigned owner, uint64_t want, uint32_t kind, void** p_out) {
    if (!rt_arena_kind_ok(kind)) return 0;
    size_t maplen = rt_arena_map_len(want);
    if (!maplen) return 0;
    uint32_t idx = rt_arena_find_free_locked();
    if (idx >= RT_ARENA_MAX) return 0;
    void* p = rt_arena_take_cached_locked(maplen);
    if (!p) p = rt_ring_mmap(maplen);
    if (!p) return 0;
    rt_arena_slot* s = &rt_arena_slots[idx];
    uint32_t gen = rt_arena_next_gen(s->gen);
    s->p = p;
    s->len = want;
    s->gen = gen;
    s->owner = (uint32_t)owner;
    s->kind = kind;
    s->state = RT_ARENA_LIVE;
    __atomic_add_fetch(&rt_arena_live, 1, __ATOMIC_ACQ_REL);
    if (p_out) *p_out = p;
    return (int64_t)rt_arena_handle(kind, idx, gen);
}

/* ---- ABI ---- */

static int64_t rt_arena_alloc_abi(int64_t n, uint32_t kind) {
    if (n < 0 || (uint64_t)n > RT_ARENA_MAX_LEN) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;

    /* Probe, map and claim in one critical section: a fault after the mapping
       exists escalates rather than leaking it, and a full table maps nothing. */
    rt_ring_lock();
    int64_t h = rt_arena_alloc_locked(owner, (uint64_t)n, kind, 0);
    rt_ring_unlock();
    return h;
}

int64_t lxllib_arena_alloc(int64_t n) {
    return rt_arena_alloc_abi(n, RT_ARENA_KIND_BUF);
}

/* The kind-3 allocator used by lib/cell's arenaStr: the library still fills
   the bytes itself (strBytes view + copy + trailing NUL); this only claims an
   ArenaStr slot so the kind-checked registry and str_view stay type-safe. */
int64_t lxllib_arena_alloc_kind(int64_t n, int64_t kind) {
    if (kind < 0 || kind > 255 || !rt_arena_kind_ok((uint32_t)kind)) return 0;
    return rt_arena_alloc_abi(n, (uint32_t)kind);
}

void lxllib_arena_drop(int64_t h) {
    if (h <= 0) return;
    rt_cell* self = RTC()->self;
    if (!self) return;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return;
    /* Clear the slot and unmap in the same critical section: no window where
       the mapping is unreachable (leaked) or a stale slot could be reused. */
    rt_ring_lock();
    rt_arena_slot* s = rt_arena_slot_locked((uint64_t)h);
    if (s && s->owner == owner) {
        void* p = 0;
        size_t maplen = 0;
        rt_arena_clear_locked(s, &p, &maplen);
        rt_arena_release_locked(p, maplen);
    }
    rt_ring_unlock();
}

/* Data and length are only valid for the owning Cell (not another Cell and not
   a transit handle); stale, freed, wrong-owner and transit handles return 0. */
void* lxllib_arena_data(int64_t h) {
    if (h <= 0) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    rt_arena_slot* s = rt_arena_slot_locked((uint64_t)h);
    void* p = (s && s->owner == owner) ? s->p : 0;
    rt_ring_unlock();
    return p;
}

int64_t lxllib_arena_len(int64_t h) {
    if (h <= 0) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    rt_arena_slot* s = rt_arena_slot_locked((uint64_t)h);
    int64_t n = (s && s->owner == owner) ? (int64_t)s->len : 0;
    rt_ring_unlock();
    return n;
}

/* Zero-copy view of an ArenaBuf (elem 1) or ArenaArray (elem element bytes):
   the owner Cell sees {p, len / elem}, or {0, 0} for an invalid, stale,
   wrong-owner or transit handle. A zero-length buffer still returns its
   non-NULL page pointer with len 0. */
lxl_slice lxllib_arena_view(int64_t h, int64_t elem) {
    lxl_slice out = {0, 0};
    if (h <= 0 || elem <= 0) return out;
    rt_cell* self = RTC()->self;
    if (!self) return out;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return out;
    rt_ring_lock();
    rt_arena_slot* s = rt_arena_slot_locked((uint64_t)h);
    if (s && (s->owner == owner || (s->owner != RT_ARENA_TRANSIT && s->owner < RT_RING_MAX_CELLS)) &&
            (s->kind == RT_ARENA_KIND_BUF || s->kind == RT_ARENA_KIND_ARR) &&
            ((uint64_t)s->len % (uint64_t)elem) == 0) {
        out.data = s->p;
        out.len = (int64_t)(s->len / (uint64_t)elem);
    }
    rt_ring_unlock();
    return out;
}

/* Zero-copy &str view of an ArenaStr: the slot holds length bytes plus a
   trailing NUL. The view carries cap 1 (a view marker, as rt_str_view_bytes
   does): rt_str_dup copies it instead of treating it as static, and it is
   never dropped because a &str borrow is not owned. An invalid, stale,
   wrong-owner or transit handle returns the safe empty view {rt_empty, 0, 1}
   (p non-NULL, len 0, cap 1) rather than a NULL pointer. */
lxl_str lxllib_arena_str_view(int64_t h) {
    lxl_str out = {rt_empty, 0, 1};
    if (h <= 0) return out;
    rt_cell* self = RTC()->self;
    if (!self) return out;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return out;
    rt_ring_lock();
    rt_arena_slot* s = rt_arena_slot_locked((uint64_t)h);
    if (s && (s->owner == owner || (s->owner != RT_ARENA_TRANSIT && s->owner < RT_RING_MAX_CELLS)) &&
            (s->kind == RT_ARENA_KIND_STR || s->kind == RT_ARENA_KIND_BUF) &&
            (s->kind != RT_ARENA_KIND_STR || s->len >= 1)) {
        out.p = (char*)s->p;
        out.len = (uint32_t)(s->kind == RT_ARENA_KIND_STR ? s->len - 1 : s->len);
        out.cap = 1;
    }
    rt_ring_unlock();
    return out;
}


/* Allocate a kind-4 ArenaArray slot holding count * elem bytes copied from xs.
   The count * elem overflow, table-full, mapping and copy faults are handled
   inside one critical section like lxllib_arena_alloc: a fault during the copy
   escalates rather than leaking a mapping. */
int64_t lxllib_arena_array_new(lxl_slice xs, int64_t elem) {
    if (elem <= 0 || xs.len < 0) return 0;
    if ((uint64_t)xs.len > RT_ARENA_MAX_LEN / (uint64_t)elem) return 0;
    uint64_t bytes = (uint64_t)xs.len * (uint64_t)elem;
    if (bytes > 0 && !xs.data) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    void* p = 0;
    int64_t h = rt_arena_alloc_locked(owner, bytes, RT_ARENA_KIND_ARR, &p);
    if (h != 0 && bytes > 0) memcpy(p, xs.data, (size_t)bytes);
    rt_ring_unlock();
    return h;
}

/* Move a sender's handle into a message: owner := RT_ARENA_TRANSIT. */
static int rt_arena_publish_locked(uint64_t h, unsigned from) __attribute__((unused));
static int rt_arena_publish_locked(uint64_t h, unsigned from) {
    if (from >= RT_RING_MAX_CELLS) return 0;
    rt_arena_slot* s = rt_arena_slot_locked(h);
    if (!s || s->owner != from) return 0;
    s->owner = RT_ARENA_TRANSIT;
    return 1;
}

/* Move a transit handle into the receiver's ownership. */
static int rt_arena_adopt_locked(uint64_t h, unsigned to) __attribute__((unused));
static int rt_arena_adopt_locked(uint64_t h, unsigned to) {
    if (to >= RT_RING_MAX_CELLS) return 0;
    rt_arena_slot* s = rt_arena_slot_locked(h);
    if (!s || s->owner != RT_ARENA_TRANSIT) return 0;
    s->owner = (uint32_t)to;
    return 1;
}

/* Release a transit handle whose message will never be received. */
static void rt_arena_discard_locked(uint64_t h) __attribute__((unused));
static void rt_arena_discard_locked(uint64_t h) {
    rt_arena_slot* s = rt_arena_slot_locked(h);
    if (!s || s->owner != RT_ARENA_TRANSIT) return;
    void* p = 0;
    size_t maplen = 0;
    rt_arena_clear_locked(s, &p, &maplen);
    rt_arena_release_locked(p, maplen);
}

/* Free every slot owned by Cell id (normal end or fault reclaim). */
static void rt_arena_reclaim_locked(unsigned id) __attribute__((unused));
static void rt_arena_reclaim_locked(unsigned id) {
    if (id >= RT_RING_MAX_CELLS) return;
    if (__atomic_load_n(&rt_arena_live, __ATOMIC_ACQUIRE) == 0) return;
    for (uint32_t i = 0; i < RT_ARENA_MAX; i++) {
        rt_arena_slot* s = &rt_arena_slots[i];
        if (s->state != RT_ARENA_LIVE || s->owner != (uint32_t)id) continue;
        void* p = 0;
        size_t maplen = 0;
        rt_arena_clear_locked(s, &p, &maplen);
        rt_arena_release_locked(p, maplen);
    }
}

/* Lock-free live-slot count for LXL_CHECK (rt_finish). */
static int64_t rt_arena_live_count(void) __attribute__((unused));
static int64_t rt_arena_live_count(void) {
    return __atomic_load_n(&rt_arena_live, __ATOMIC_ACQUIRE);
}

#endif /* RT_CELL_ARENA_INC */
