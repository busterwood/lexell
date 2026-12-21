/* Tier-C transit blobs for native Cells (design/cells.md 9.1-9.4, 11.4).

   Included by native/cell_ring.inc after rt_ring_lock()/rt_ring_unlock() and
   cell_arena.inc, and before rt_ring_close_locked(). One key-0 anonymous mmap
   per blob, a bounded table of 4096 reusable slots, and one generation-checked
   handle per blob, like the Exchange Arena:

       kind:8 | gen:24 | index:32

   with kind RT_XFER_KIND. The blob's bytes are written and read only by its
   owner Cell; while it is queued in a deep ring the slot's owner is
   RT_XFER_TRANSIT. Publish (sender Cell -> transit), adopt (transit ->
   receiver Cell) and discard (drop a transit blob whose message will never be
   received) all validate the registry slot under rt_ring_dir_lock. Reclamation
   frees every blob still owned by a Cell id; queued transit blobs are freed by
   the carrying ring's Rx close/fault drain (rt_x_discard_locked) or adopted
   and later freed by the receiver. No Lexell code runs to release a blob.

   A deep ring's slot carries the blob mapping pointer and its exact length;
   the pointer is looked up in this registry under the directory lock before
   its owner changes. Nothing in the registry or the slot points into a
   private heap.

       int64_t lxllib_x_alloc(int64_t n);
       void    lxllib_x_free(int64_t h);
       void*   lxllib_x_data(int64_t h);
       int64_t lxllib_x_len(int64_t h);
       static int  rt_x_publish_locked(void* p, unsigned from, uint64_t* len_out);
       static int  rt_x_adopt_locked(void* p, uint64_t expected_len, unsigned to, uint64_t* handle_out);
       static void rt_x_discard_locked(void* p);
       static void rt_xfer_reclaim_locked(unsigned id);
       static int64_t rt_x_live_count(void); */

#ifndef RT_CELL_XFER_INC
#define RT_CELL_XFER_INC

#define RT_XFER_MAX 4096u
#define RT_XFER_PAGE 4096u
#define RT_XFER_MAX_LEN (1ull << 30)   /* 1 GiB: reject oversized blobs before mmap */
#define RT_XFER_KIND 2u                /* kind byte of a transit blob handle */
#define RT_XFER_GEN_MASK 0xffffffu
#define RT_XFER_TRANSIT RT_RING_TRANSIT
#define RT_XFER_NONE RT_RING_NONE

enum {
    RT_XFER_FREE = 0,
    RT_XFER_LIVE = 1
};

typedef struct rt_xfer_slot {
    void* p;                /* mapping base, 0 when free */
    uint64_t len;           /* requested length in bytes */
    uint32_t gen;           /* 24-bit generation, never 0 for a live slot */
    uint32_t owner;         /* Cell id, RT_XFER_TRANSIT, or RT_XFER_NONE */
    uint32_t state;         /* RT_XFER_FREE or RT_XFER_LIVE */
    uint32_t pad;
} rt_xfer_slot;

static rt_xfer_slot rt_xfer_slots[RT_XFER_MAX];
static uint32_t rt_xfer_cursor;
static int64_t rt_xfer_live;

/* Freed blobs keep their mappings for reuse: a decode batch sends hundreds of
   transit messages and an mmap/munmap per message costs more than the copy. */
#define RT_XFER_CACHE_ENTRIES 128
#define RT_XFER_CACHE_MAXLEN ((size_t)8 << 20)
#define RT_XFER_CACHE_TOTAL ((size_t)64 << 20)
typedef struct rt_xfer_cached { void* p; size_t n; } rt_xfer_cached;
static rt_xfer_cached rt_xfer_cache[RT_XFER_CACHE_ENTRIES];
static uint32_t rt_xfer_cache_count;
static size_t rt_xfer_cache_bytes;

/* Under rt_ring_lock(). */
static void* rt_xfer_take_cached_locked(size_t need) {
    int best = -1;
    for (uint32_t i = 0; i < rt_xfer_cache_count; i++) {
        if (rt_xfer_cache[i].n < need) continue;
        if (best < 0 || rt_xfer_cache[i].n < rt_xfer_cache[best].n) best = (int)i;
    }
    if (best < 0) return 0;
    void* p = rt_xfer_cache[best].p;
    size_t n = rt_xfer_cache[best].n;
    rt_xfer_cache_count--;
    rt_xfer_cache[best] = rt_xfer_cache[rt_xfer_cache_count];
    rt_xfer_cache[rt_xfer_cache_count].p = 0;
    rt_xfer_cache[rt_xfer_cache_count].n = 0;
    rt_xfer_cache_bytes -= n;
    return p;
}

/* Under rt_ring_lock(). */
static void rt_xfer_release_locked(void* p, size_t n) {
    if (!p || !n) return;
    if (n <= RT_XFER_CACHE_MAXLEN && rt_xfer_cache_count < RT_XFER_CACHE_ENTRIES &&
        rt_xfer_cache_bytes + n <= RT_XFER_CACHE_TOTAL) {
        uint32_t i = rt_xfer_cache_count++;
        rt_xfer_cache[i].p = p;
        rt_xfer_cache[i].n = n;
        rt_xfer_cache_bytes += n;
        return;
    }
    rt_ring_munmap(p, n);
}

static inline size_t rt_xfer_map_len(uint64_t len) {
    uint64_t n = len ? len : 1u;
    if (n > RT_XFER_MAX_LEN) return 0;
    return (size_t)((n + (RT_XFER_PAGE - 1u)) & ~(uint64_t)(RT_XFER_PAGE - 1u));
}

static inline uint32_t rt_xfer_next_gen(uint32_t g) {
    g = (g + 1u) & RT_XFER_GEN_MASK;
    return g ? g : 1u;
}

static inline uint64_t rt_xfer_handle(uint32_t idx, uint32_t gen) {
    return ((uint64_t)RT_XFER_KIND << 56) | ((uint64_t)(gen & RT_XFER_GEN_MASK) << 32) | (uint64_t)idx;
}

static inline rt_xfer_slot* rt_xfer_slot_locked(uint64_t h) {
    if (!h || (h >> 63)) return 0;
    if ((uint32_t)(h >> 56) != RT_XFER_KIND) return 0;
    uint32_t idx = (uint32_t)h;
    if (idx >= RT_XFER_MAX) return 0;
    uint32_t gen = (uint32_t)((h >> 32) & RT_XFER_GEN_MASK);
    if (!gen) return 0;
    rt_xfer_slot* s = &rt_xfer_slots[idx];
    if (s->state != RT_XFER_LIVE || s->gen != gen || !s->p) return 0;
    uint32_t ow = s->owner;
    if (ow != RT_XFER_TRANSIT && ow >= RT_RING_MAX_CELLS) return 0;
    return s;
}

/* Find a live slot by its unique mapping pointer; caller holds rt_ring_lock(). */
static inline uint32_t rt_xfer_index_by_ptr_locked(void* p) {
    if (!p || __atomic_load_n(&rt_xfer_live, __ATOMIC_ACQUIRE) == 0) return RT_XFER_MAX;
    for (uint32_t i = 0; i < RT_XFER_MAX; i++) {
        rt_xfer_slot* s = &rt_xfer_slots[i];
        if (s->state == RT_XFER_LIVE && s->p == p) return i;
    }
    return RT_XFER_MAX;
}

static inline uint32_t rt_xfer_find_free_locked(void) {
    for (uint32_t k = 0; k < RT_XFER_MAX; k++) {
        uint32_t idx = rt_xfer_cursor + k;
        if (idx >= RT_XFER_MAX) idx -= RT_XFER_MAX;
        if (rt_xfer_slots[idx].state == RT_XFER_FREE) {
            uint32_t next = idx + 1u;
            rt_xfer_cursor = next >= RT_XFER_MAX ? 0u : next;
            return idx;
        }
    }
    return RT_XFER_MAX;
}

static inline void rt_xfer_clear_locked(rt_xfer_slot* s, void** p_out, size_t* n_out) {
    *p_out = s->p;
    *n_out = rt_xfer_map_len(s->len);
    s->p = 0;
    s->len = 0;
    s->owner = RT_XFER_NONE;
    s->state = RT_XFER_FREE;
    __atomic_sub_fetch(&rt_xfer_live, 1, __ATOMIC_ACQ_REL);
}

/* ---- ABI */

int64_t lxllib_x_alloc(int64_t n) {
    if (n < 0 || (uint64_t)n > RT_XFER_MAX_LEN) return 0;
    uint64_t want = (uint64_t)n;
    size_t maplen = rt_xfer_map_len(want);
    if (!maplen) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    uint32_t idx = rt_xfer_find_free_locked();
    if (idx >= RT_XFER_MAX) {
        rt_ring_unlock();
        return 0;
    }
    void* p = rt_xfer_take_cached_locked(maplen);
    if (!p) p = rt_ring_mmap(maplen);
    if (!p) {
        rt_ring_unlock();
        return 0;
    }
    rt_xfer_slot* s = &rt_xfer_slots[idx];
    uint32_t gen = rt_xfer_next_gen(s->gen);
    s->p = p;
    s->len = want;
    s->gen = gen;
    s->owner = (uint32_t)owner;
    s->state = RT_XFER_LIVE;
    __atomic_add_fetch(&rt_xfer_live, 1, __ATOMIC_ACQ_REL);
    rt_ring_unlock();
    return (int64_t)rt_xfer_handle(idx, gen);
}

void lxllib_x_free(int64_t h) {
    if (h <= 0) return;
    rt_cell* self = RTC()->self;
    if (!self) return;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return;
    rt_ring_lock();
    rt_xfer_slot* s = rt_xfer_slot_locked((uint64_t)h);
    if (s && s->owner == owner) {
        void* p = 0;
        size_t maplen = 0;
        rt_xfer_clear_locked(s, &p, &maplen);
        rt_xfer_release_locked(p, maplen);
    }
    rt_ring_unlock();
}

/* Data and length are valid only for the owning Cell (not transit and not
   another Cell); stale, freed, wrong-owner and transit handles return 0. */
void* lxllib_x_data(int64_t h) {
    if (h <= 0) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    rt_xfer_slot* s = rt_xfer_slot_locked((uint64_t)h);
    void* p = (s && s->owner == owner) ? s->p : 0;
    rt_ring_unlock();
    return p;
}

int64_t lxllib_x_len(int64_t h) {
    if (h <= 0) return 0;
    rt_cell* self = RTC()->self;
    if (!self) return 0;
    unsigned owner = self->id;
    if (owner >= RT_RING_MAX_CELLS) return 0;
    rt_ring_lock();
    rt_xfer_slot* s = rt_xfer_slot_locked((uint64_t)h);
    int64_t n = (s && s->owner == owner) ? (int64_t)s->len : 0;
    rt_ring_unlock();
    return n;
}

/* ---- ownership transitions and release, under rt_ring_dir_lock */

static int rt_x_publish_locked(void* p, unsigned from, uint64_t* len_out) __attribute__((unused));
static int rt_x_publish_locked(void* p, unsigned from, uint64_t* len_out) {
    if (from >= RT_RING_MAX_CELLS) return 0;
    uint32_t idx = rt_xfer_index_by_ptr_locked(p);
    if (idx >= RT_XFER_MAX) return 0;
    rt_xfer_slot* s = &rt_xfer_slots[idx];
    if (s->owner != from) return 0;
    s->owner = RT_XFER_TRANSIT;
    if (len_out) *len_out = s->len;
    return 1;
}

static int rt_x_adopt_locked(void* p, uint64_t expected_len, unsigned to,
                             uint64_t* handle_out) __attribute__((unused));
static int rt_x_adopt_locked(void* p, uint64_t expected_len, unsigned to, uint64_t* handle_out) {
    if (to >= RT_RING_MAX_CELLS) return 0;
    uint32_t idx = rt_xfer_index_by_ptr_locked(p);
    if (idx >= RT_XFER_MAX) return 0;
    rt_xfer_slot* s = &rt_xfer_slots[idx];
    if (s->owner != RT_XFER_TRANSIT || s->len != expected_len) return 0;
    s->owner = (uint32_t)to;
    if (handle_out) *handle_out = rt_xfer_handle(idx, s->gen);
    return 1;
}

static void rt_x_discard_locked(void* p) __attribute__((unused));
static void rt_x_discard_locked(void* p) {
    uint32_t idx = rt_xfer_index_by_ptr_locked(p);
    if (idx >= RT_XFER_MAX) return;
    rt_xfer_slot* s = &rt_xfer_slots[idx];
    if (s->owner != RT_XFER_TRANSIT) return;
    void* mp = 0;
    size_t maplen = 0;
    rt_xfer_clear_locked(s, &mp, &maplen);
    rt_xfer_release_locked(mp, maplen);
}

/* Free every blob still owned by Cell id (normal end or fault reclaim). */
static void rt_xfer_reclaim_locked(unsigned id) __attribute__((unused));
static void rt_xfer_reclaim_locked(unsigned id) {
    if (id >= RT_RING_MAX_CELLS) return;
    if (__atomic_load_n(&rt_xfer_live, __ATOMIC_ACQUIRE) == 0) return;
    for (uint32_t i = 0; i < RT_XFER_MAX; i++) {
        rt_xfer_slot* s = &rt_xfer_slots[i];
        if (s->state != RT_XFER_LIVE || s->owner != (uint32_t)id) continue;
        void* p = 0;
        size_t maplen = 0;
        rt_xfer_clear_locked(s, &p, &maplen);
        rt_xfer_release_locked(p, maplen);
    }
}

/* Lock-free live-blob count for LXL_CHECK (rt_finish). */
static int64_t rt_x_live_count(void) __attribute__((unused));
static int64_t rt_x_live_count(void) {
    return __atomic_load_n(&rt_xfer_live, __ATOMIC_ACQUIRE);
}

#endif /* RT_CELL_XFER_INC */
