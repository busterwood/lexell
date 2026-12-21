/* Tiered SPSC rings for native Cells (design/cells.md 8).

   Included in native/rt.c after rt_cell/RTC(), sys6, rt_cur, rt_expired(),
   lxllib_task_yield(), lxllib_task_sleep(), rt_alloc()/rt_free() and the
   allocator's block_size()/class_size[]/class_of(). All ring storage and the
   directory are key-0 memory: the directory is static .bss and each ring is a
   raw anonymous mmap, never the keyed heap or the Exchange Arena.

   A slot carries a plain Lexell tier-A payload of at most 64 bytes. The
   compiler limits T and passes its trusted byte size: lxllib_ring_put_plain /
   lxllib_ring_get_into_plain accept a stack pointer/slot (no heap-box class
   check), copy exactly `size` bytes (8/16-byte common cases are simple moves,
   no full-slot zeroing) and never allocate or free. Unboxed arena handles use
   lxllib_ring_put_arena_ptr / lxllib_ring_get_arena_into: the sender's
   owned handle is validated and cleared on success (suppressing its Lexell
   drop), and the receiver writes the one handle into its stack slot. Only
   endpoint rings (and the compatibility arena entry points) keep the boxed
   Pkg[T] protocol: put validates the heap box's allocation class
   (rt_ring_box_ok), copies it into the slot and frees it on success;
   lxllib_ring_get allocates a fresh box for those tiers only.

       void* lxllib_ring_create(int64_t cap, int64_t arena, int64_t epdesc, int64_t xdeep);
       int64_t lxllib_ring_put(void* r, void* box, int64_t wait, int64_t size);
       int64_t lxllib_ring_put_plain(void* r, void* src, int64_t wait, int64_t size);
       int64_t lxllib_ring_put_arena_ptr(void* r, void* src, int64_t wait, int64_t size);
       void* lxllib_ring_get(void* r, int64_t wait);
       int64_t lxllib_ring_get_into_plain(void* r, void* dst, int64_t wait, int64_t size);
       int64_t lxllib_ring_get_arena_into(void* r, void* dst, int64_t wait, int64_t size);
       int64_t lxllib_ring_get_into(void* r, void* dst, int64_t wait, int64_t size);
       int64_t lxllib_x_ring_put(void* r, void* p, int64_t wait);
       int64_t lxllib_x_ring_get(void* r, int64_t wait);
       int64_t lxllib_ring_status(void);
       void lxllib_ring_close(void* r, int64_t tx);
       static void rt_ring_reclaim(unsigned id, int fault);
       static int rt_ring_transfer(void* rx, void* tx, unsigned from, unsigned to);

   Status: 0 ok, 1 full/empty, 2 closed/error, 3 peer fault, 4 cancelled,
   5 timeout. get returns NULL on error and records the status in the current
   Cell's ring_status for lxllib_ring_status(); get_into returns the status
   code directly and records it too. Status is written only on a final
   return, never while yielding. `wait` is a boolean: 0 tries and returns 1
   when full/empty; nonzero parks the calling task cooperatively.
   Cancellation and the task's deadline become 4 and 5.

   Endpoint ownership is a Cell id (or RT_RING_TRANSIT). Each side is in one
   per-Cell owner list, so a Cell end/fault reclaims its sides without scanning
   the directory. rt_ring_transfer moves one or both sides between Cells
   under the directory lock. A ring is unmapped only when both sides are closed
   and its directory slot is reusable with a fresh generation.

   An arena ring (arena != 0) carries exactly one 8-byte opaque handle per
   message: the body of Pkg[ArenaBuf], a value record { h: int }. The flag is
   immutable and lives in pad3 for the ring's lifetime; a plain ring
   (arena == 0, ep_count == 0) keeps the byte-copy path and its lock-free
   metadata unchanged.

   A deep ring (xdeep == 1) is mutually exclusive with arena and endpoint
   rings. Its slot carries a pair, the key-0 transit blob mapping pointer and
   its exact byte length; lxllib_ring_put/get refuse a deep ring, and
   lxllib_x_ring_put/get are its only data path. The ring directory lock spans
   the closed/full recheck, the blob's validation and ownership move, and the
   slot publication or adoption. The transit blob registry lives in
   native/cell_xfer.inc (included below next to cell_arena.inc): one key-0
   mmap per blob in at most 4096 live slots, a generation-checked handle, and
   reclaim of every blob a Cell still owns on its end or fault. A queued blob
   owned by RT_RING_TRANSIT is freed by the carrying ring's Rx close/fault
   drain (rt_x_discard_locked) or adopted and freed by the receiver.

   An endpoint ring (epdesc has count > 0) carries a Pkg[T] value record whose
   fields at ep_off[0..ep_count-1] are direct Tx[U] pointers. The packed
   descriptor has count in bits 0..3 (0..8), then one nibble per field at bits
   4 + 4*i: low three bits are the byte offset / 8 (0..56), the high bit is
   the side (must be 1 for Tx). The layout is compile-time fixed on the ring;
   arena + endpoints is refused. The ring directory lock serializes the whole
   message and endpoint transfer. All endpoint pointers are validated against
   the live directory by pointer equality before any field is dereferenced or
   mutated, so a stale or foreign word is rejected without a fault. Put moves
   every carried Tx side from the sender Cell to RT_RING_TRANSIT before the
   slot becomes visible; get moves them from RT_RING_TRANSIT to the receiver.
   An Rx close/fault drains queued slots and closes each contained transit Tx
   side with the close code, without recursing into that endpoint's Rx queue.

   The Exchange Arena registry (native/cell_arena.inc) owns the slot table and
   exports the four functions called here under rt_ring_dir_lock:
       int  rt_arena_publish_locked(uint64_t h, unsigned from);
       int  rt_arena_adopt_locked(uint64_t h, unsigned to);
       void rt_arena_discard_locked(uint64_t h);
       void rt_arena_reclaim_locked(unsigned id);

   Arena ring invariants:
   - All arena-ring metadata (head/tail, closed recheck, handle transfer) is
     serialized by rt_ring_dir_lock. No trap, allocation or task parking runs
     while that lock is held; a wake is issued after unlock.
   - Publish: under the lock recheck both closed flags, validate the handle's
     owner (from) and move it to transit via rt_arena_publish_locked, copy the
     8-byte handle, then store head with release ordering. The unboxed sender's
     handle is cleared only on success; a boxed sender's box is freed only on
     success.
   - Receive: the unboxed path adopts transit -> to and copies the handle into
     the caller's stack slot without allocating; the boxed compatibility path
     allocates its rt_alloc box before the lock and copies into that. Either
     stores tail with release ordering. A closed Tx still lets the receiver
     drain every handle already queued (Tx close allows drain).
   - Rx close/fault drains all queued handles under the lock, passing each
     published slot's 8-byte handle to rt_arena_discard_locked before tail is
     set to head.
   - rt_ring_reclaim invokes rt_arena_reclaim_locked(id) once at the end, still
     under rt_ring_dir_lock, after closing the Cell's ring sides.
   - Only an arena ring's 8-byte slot payload is a handle. Plain-ring payload
     bytes and other slot bytes are never scanned or interpreted as handles.

   The control block is four cache lines: line 0 is the producer's line (head
   plus its cached tail; the recv waiter's monitor watch word), line 1 is the
   consumer's line (tail plus its cached head; the send waiter's watch word),
   line 2 holds the read-mostly sleep flags, close words and endpoint owners,
   and line 3 is fixed metadata. Keeping each side's writes on its own line
   prevents hardware MONITORX/UMONITOR wakeups from local bookkeeping, and
   avoids false sharing between producer and consumer. cell_wake.inc uses
   need_wakeup and need_space to signal sleeping peers, a bounded pause burst
   plus hardware C0 wait before parking, and a bounded yield/sleep loop as the
   fallback without an eventfd. */

#ifndef RT_CELL_RING_INC
#define RT_CELL_RING_INC

/* Defined by the worker Cells include; a cancellation point on every wait pass. */
static void rt_cell_cancel_point(bool parking);

#define RT_RING_SLOT_BYTES 64u

typedef struct rt_cell_ring rt_cell_ring;
struct rt_cell_ring {
    /* Hardware MONITORX/UMONITOR watches one 64-byte line for any store.  The
       producer index and its producer-only cached consumer index share line 0
       (head is the recv waiter's watch word); the consumer index and its
       consumer-only cached producer index share line 1 (tail is the send
       waiter's watch word).  The waiter's own fields are not on the watched
       line, so local bookkeeping cannot spuriously trip the monitor.  All
       accesses below use atomics. */
    uint64_t head;                  /* next slot to fill; store-release (producer line) */
    uint64_t ctail;                 /* the producer's cached tail (producer line) */
    char pad0[48];
    uint64_t tail;                  /* next slot to read; store-release (consumer line) */
    uint64_t chead;                 /* the consumer's cached head (consumer line) */
    char pad1[48];
    /* line 2: read-mostly sleep flags, close words and endpoint owners */
    uint32_t need_wakeup;
    uint32_t tx_closed;             /* 1: Tx closed; 2: its Cell faulted */
    uint32_t need_space;
    uint32_t rx_closed;             /* 1: Rx closed; 2: its Cell faulted */
    uint32_t tx_owner;              /* Cell holding the Tx, RT_RING_TRANSIT, or NONE */
    uint32_t rx_owner;              /* Cell holding the Rx, RT_RING_TRANSIT, or NONE */
    char pad2[40];
    /* line 3: fixed at creation */
    uint32_t mask, gen, idx, refs;  /* cap - 1, generation, directory index, open sides */
    uint32_t arena;                 /* 1: arena handle ring, 0: plain payload ring (immutable) */
    uint32_t ep_count;              /* carried Tx endpoint fields (0..8, immutable) */
    uint32_t xdeep;                 /* 1: tier-C transit blob ring (immutable) */
    uint8_t ep_off[8];              /* byte offset of each carried Tx field (multiple of 8) */
    char pad3[28];
    struct rt_cell_ring_slot {
        uint8_t data[RT_RING_SLOT_BYTES];
    } slots[];
};
_Static_assert(sizeof(rt_cell_ring) == 4 * 64, "rt_cell_ring control block is four cache lines");
_Static_assert(__builtin_offsetof(rt_cell_ring, head) == 0, "producer index line is 0");
_Static_assert(__builtin_offsetof(rt_cell_ring, ctail) / 64 == 0, "producer cache shares producer line");
_Static_assert(__builtin_offsetof(rt_cell_ring, tail) == 64, "consumer index line is 1");
_Static_assert(__builtin_offsetof(rt_cell_ring, chead) / 64 == 1, "consumer cache shares consumer line");
_Static_assert(__builtin_offsetof(rt_cell_ring, need_wakeup) / 64 == 2, "flags/owners line is 2");
_Static_assert(sizeof(struct rt_cell_ring_slot) == RT_RING_SLOT_BYTES, "ring slot is one cache line");

#define RT_RING_MAX 1024u           /* directory slots (reused) */
#define RT_RING_MAX_CELLS 256u      /* owner ids with an index list */
#define RT_RING_TRANSIT 0xffffffffu /* in a message or in transfer */
#define RT_RING_NONE 0xfffffffeu    /* no owner (closed side) */
#define RT_RING_SPIN_BURST 256u     /* yields before one short task sleep */

enum {
    RT_RING_OK = 0,
    RT_RING_FULL_EMPTY = 1,
    RT_RING_CLOSED = 2,
    RT_RING_PEER_FAULT = 3,
    RT_RING_CANCELLED = 4,
    RT_RING_TIMEOUT = 5
};

/* native/cell_wake.inc (included after this file): eventfd wake handshake. */
static void rt_wake_ensure_self(void);
static void rt_wake_ring_produce(rt_cell_ring* r);
static void rt_wake_ring_consume(rt_cell_ring* r);
static void rt_wake_scan_current(void);
static int rt_wake_ring_wait(rt_cell_ring* r, int dir, uint32_t* burst);

typedef struct rt_ring_entry {
    rt_cell_ring* ring;
    uint32_t gen;
    uint32_t next[2];               /* tx, rx owner list links; 1-based slot, 0 none */
    uint32_t prev[2];
    uint8_t live;
} rt_ring_entry;

static rt_ring_entry rt_ring_dir[RT_RING_MAX];
static uint32_t rt_ring_tx_head[RT_RING_MAX_CELLS];
static uint32_t rt_ring_rx_head[RT_RING_MAX_CELLS];
static uint32_t rt_ring_dir_lock;
static uint32_t rt_ring_gen_seq = 1;

/* ---- raw key-0 mappings and the directory lock (no libc, no keying) */

static inline void* rt_ring_mmap(size_t n) {
    i64 r = sys6(9, 0, (i64)n, 3, 0x22, -1, 0);   /* PROT_READ|WRITE, MAP_PRIVATE|ANONYMOUS */
    return (r < 0 && r > -4096) ? 0 : (void*)r;
}

static inline void rt_ring_munmap(void* p, size_t n) {
    (void)sys6(11, (i64)p, (i64)n, 0, 0, 0, 0);
}

/* A fault while the directory lock is held has no safe cleanup path, so a Cell's
   fault escalates (rt_cell_crit_add) for the whole hold, including the wait for it. */
static inline void rt_ring_lock(void) {
    rt_cell_crit_add_self(1);
    uint32_t c = 0;
    if (__atomic_compare_exchange_n(&rt_ring_dir_lock, &c, 1u, false,
                                    __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
        return;
    while (__atomic_exchange_n(&rt_ring_dir_lock, 1u, __ATOMIC_ACQUIRE)) {
        while (__atomic_load_n(&rt_ring_dir_lock, __ATOMIC_RELAXED))
            __asm__ volatile ("pause");
    }
}

static inline void rt_ring_unlock(void) {
    __atomic_store_n(&rt_ring_dir_lock, 0u, __ATOMIC_RELEASE);
    rt_cell_crit_add_self(-1);
}

/* ---- 64-bit / 32-bit ring atomics (x86 TSO; no locked operations on the message path) */

static inline uint64_t rt_ring_ld64_acq(const uint64_t* p) {
    return __atomic_load_n(p, __ATOMIC_ACQUIRE);
}
static inline uint64_t rt_ring_ld64_rlx(const uint64_t* p) {
    return __atomic_load_n(p, __ATOMIC_RELAXED);
}
static inline void rt_ring_st64_rel(uint64_t* p, uint64_t v) {
    __atomic_store_n(p, v, __ATOMIC_RELEASE);
}
static inline uint32_t rt_ring_ld32_acq(const uint32_t* p) {
    return __atomic_load_n(p, __ATOMIC_ACQUIRE);
}
static inline uint32_t rt_ring_ld32_rlx(const uint32_t* p) {
    return __atomic_load_n(p, __ATOMIC_RELAXED);
}
static inline uint32_t rt_ring_xchg32(uint32_t* p, uint32_t v) {
    return __atomic_exchange_n(p, v, __ATOMIC_ACQ_REL);
}

/* ---- per-Cell owner index (all under the directory lock) */

static void rt_ring_list_add(uint32_t idx, int side, uint32_t cell) {
    uint32_t* head = side ? &rt_ring_rx_head[cell] : &rt_ring_tx_head[cell];
    rt_ring_entry* e = &rt_ring_dir[idx];
    e->prev[side] = 0;
    e->next[side] = *head;
    if (*head) rt_ring_dir[*head - 1].prev[side] = idx + 1;
    *head = idx + 1;
}

static void rt_ring_list_remove(uint32_t idx, int side, uint32_t cell) {
    rt_ring_entry* e = &rt_ring_dir[idx];
    uint32_t* head = side ? &rt_ring_rx_head[cell] : &rt_ring_tx_head[cell];
    if (e->prev[side]) rt_ring_dir[e->prev[side] - 1].next[side] = e->next[side];
    else *head = e->next[side];
    if (e->next[side]) rt_ring_dir[e->next[side] - 1].prev[side] = e->prev[side];
    e->prev[side] = e->next[side] = 0;
}

/* r must be a live endpoint: it holds a ref, so the block cannot be unmapped. */
static int rt_ring_lookup(rt_cell_ring* r, uint32_t* slot_out) {
    if (!r) return 0;
    uint32_t idx = r->idx;
    if (idx >= RT_RING_MAX) return 0;
    rt_ring_entry* e = &rt_ring_dir[idx];
    if (!e->live || e->ring != r || e->gen != r->gen) return 0;
    if (slot_out) *slot_out = idx;
    return 1;
}

/* Validate a candidate endpoint pointer from a message word without dereferencing
   it: only a pointer equal to a live directory entry is accepted. Caller holds
   rt_ring_lock(). */
static int rt_ring_find_ptr_locked(rt_cell_ring* p, uint32_t* slot_out) {
    if (!p) return 0;
    for (uint32_t i = 0; i < RT_RING_MAX; i++) {
        rt_ring_entry* e = &rt_ring_dir[i];
        if (e->live && e->ring == p) {
            if (slot_out) *slot_out = i;
            return 1;
        }
    }
    return 0;
}

static size_t rt_ring_bytes(const rt_cell_ring* r) {
    return sizeof(rt_cell_ring) + ((size_t)r->mask + 1) * sizeof(struct rt_cell_ring_slot);
}

/* Exchange Arena handle registry (design/cells.md 9.3, 9.5, 11.3). Included
   after rt_ring_lock/rt_ring_unlock and before rt_ring_close_locked: the arena
   functions below are called only with rt_ring_dir_lock held. */
#include "cell_arena.inc"
#include "cell_xfer.inc"

/* Close one transit Tx side contained in an endpoint message: mark it closed,
   wake its Rx consumer, drop a ref and unmap the endpoint ring when both sides
   are gone. No recursion into its Rx queue (a Tx-only payload table is acyclic;
   put rejects a self-reference). Caller holds rt_ring_lock(). */
static void rt_ring_close_transit_tx_locked(rt_cell_ring* ep, rt_cell_ring* current,
                                            uint32_t closed_code) {
    if (!ep || ep == current) return;
    uint32_t idx;
    if (!rt_ring_find_ptr_locked(ep, &idx)) return;
    if (rt_ring_ld32_acq(&ep->tx_owner) != RT_RING_TRANSIT) return;
    if (rt_ring_ld32_acq(&ep->tx_closed)) return;
    __atomic_store_n(&ep->tx_owner, RT_RING_NONE, __ATOMIC_RELAXED);
    __atomic_store_n(&ep->tx_closed, closed_code, __ATOMIC_RELEASE);
    rt_wake_ring_produce(ep);
    if (ep->refs <= 1) ep->refs = 0;
    else ep->refs--;
    if (ep->refs) return;
    size_t bytes = rt_ring_bytes(ep);
    rt_ring_entry* e = &rt_ring_dir[idx];
    e->live = 0;
    e->ring = 0;
    e->gen = 0;
    ep->tx_owner = ep->rx_owner = RT_RING_NONE;
    rt_ring_munmap(ep, bytes);
}

/* Close one side under the lock; returns the block to unmap, or 0. */
static rt_cell_ring* rt_ring_close_locked(rt_cell_ring* r, int side, uint32_t closed_code, size_t* bytes) {
    uint32_t idx;
    if (!rt_ring_lookup(r, &idx)) return 0;
    rt_ring_entry* e = &rt_ring_dir[idx];
    uint32_t* closed = side ? &r->rx_closed : &r->tx_closed;
    uint32_t* owner = side ? &r->rx_owner : &r->tx_owner;
    if (rt_ring_ld32_acq(closed)) {
        /* Keep the owner index consistent if a side was already marked closed. */
        uint32_t ow = *owner;
        if (ow < RT_RING_MAX_CELLS) rt_ring_list_remove(idx, side, ow);
        return 0;
    }
    uint32_t ow = *owner;
    if (ow < RT_RING_MAX_CELLS) rt_ring_list_remove(idx, side, ow);
    __atomic_store_n(owner, RT_RING_NONE, __ATOMIC_RELAXED);
    /* Mark the side closed before releasing/discarding its queue, so a producer
       that sees the discarded tail space still observes the close. */
    __atomic_store_n(closed, closed_code, __ATOMIC_RELEASE);
    if (side == 1) {
        /* A closed Rx discards every undelivered slot at once. An arena ring
           releases each queued handle under the lock first; an endpoint ring
           closes each contained transit Tx side. Plain-ring bytes are never
           scanned or interpreted as handles. */
        uint64_t h = rt_ring_ld64_acq(&r->head);
        if (r->xdeep) {
            uint64_t t = rt_ring_ld64_acq(&r->tail);
            while (t != h) {
                void* p = 0;
                memcpy(&p, r->slots[t & r->mask].data, sizeof p);
                rt_x_discard_locked(p);
                t++;
            }
        } else if (r->arena) {
            uint64_t t = rt_ring_ld64_acq(&r->tail);
            while (t != h) {
                uint64_t handle;
                memcpy(&handle, r->slots[t & r->mask].data, sizeof handle);
                rt_arena_discard_locked(handle);
                t++;
            }
        } else if (r->ep_count) {
            uint64_t t = rt_ring_ld64_acq(&r->tail);
            uint32_t count = r->ep_count <= 8u ? r->ep_count : 0u;
            while (t != h) {
                struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
                for (uint32_t i = 0; i < count; i++) {
                    rt_cell_ring* ep = 0;
                    memcpy(&ep, s->data + r->ep_off[i], sizeof ep);
                    rt_ring_close_transit_tx_locked(ep, r, closed_code);
                }
                t++;
            }
        }
        rt_ring_st64_rel(&r->tail, h);
        rt_wake_ring_consume(r);        /* wake a producer parked on a full ring */
    } else {
        /* A closed Tx leaves queued slots for the receiver to drain. */
        rt_wake_ring_produce(r);        /* wake a consumer parked on an empty ring */
    }
    uint32_t refs = r->refs - 1;
    r->refs = refs;
    if (refs) return 0;
    *bytes = rt_ring_bytes(r);
    e->live = 0;
    e->ring = 0;
    e->gen = 0;
    r->tx_owner = r->rx_owner = RT_RING_NONE;
    return r;
}

/* ---- status and payload checks */

/* Recorded only on a final return, never while waiting or yielding. */
static int rt_ring_record_status(int st) {
    if (RTC()->self) RTC()->self->ring_status = st;
    return st;
}

static void* rt_ring_get_error(int st) {
    rt_ring_record_status(st);
    return 0;
}

/* The trusted `size` is sizeof(Pkg[T]); the allocation class check keeps a
   mismatched or oversized box from being overread or copied past 64 bytes.
   Heap classes are 8, 24, 40, 56, 72, ... (16k + 8), so a 64-byte box has
   block_size 72; max_bs is the class of 64 (72), not 64. Used only by the
   boxed arena/endpoint tiers: a plain put receives a stack pointer, whose
   preceding bytes are not a heap header. */
static int rt_ring_box_ok(void* box, int64_t size) {
    if (!box || size < 0 || (uint64_t)size > RT_RING_SLOT_BYTES) return 0;
    size_t bs = block_size(box);
    size_t max_bs = class_size[class_of(RT_RING_SLOT_BYTES)];
    if (bs < (size_t)size) return 0;
    if (max_bs && bs > max_bs) return 0;
    return 1;
}

/* Copy exactly size payload bytes (0..64). The 8- and 16-byte common cases
   are one/two uint64_t moves; no slot padding is zeroed and no byte past size
   is touched. */
static inline void rt_ring_copy_payload(void* dst, const void* src, int64_t size) {
    if (size == 8) {
        uint64_t v;
        memcpy(&v, src, sizeof v);
        memcpy(dst, &v, sizeof v);
        return;
    }
    if (size == 16) {
        uint64_t a, b;
        memcpy(&a, src, sizeof a);
        memcpy(&b, (const char*)src + sizeof a, sizeof b);
        memcpy(dst, &a, sizeof a);
        memcpy((char*)dst + sizeof a, &b, sizeof b);
        return;
    }
    if (size > 0) memcpy(dst, src, (size_t)size);
}

/* Waking local ring/join waiters is only needed when this Cell has any; in
   the single-task Cell benchmark paths both lists are empty. */
static inline void rt_ring_wake_local(void) {
    rt_cell* c = RTC()->self;
    if (c && (c->rwaits || c->jwaits)) rt_wake_scan_current();
}

/* Decode the packed endpoint descriptor at creation. Returns the field count
   0..8, or -1 when the descriptor is malformed (negative, extra high bits,
   count > 8, non-Tx side bit, a bad offset or a duplicate offset). */
static int rt_ring_decode_epdesc(int64_t desc, uint8_t offs[8]) {
    if (desc < 0) return -1;
    if (((uint64_t)desc) >> 36) return -1;
    uint32_t count = (uint32_t)(desc & 0xf);
    if (count > 8) return -1;
    uint32_t used = 0;
    for (uint32_t i = 0; i < count; i++) {
        uint32_t nib = (uint32_t)(((uint64_t)desc >> (4u + 4u * i)) & 0xfu);
        if ((nib & 8u) == 0) return -1;              /* side must be 1 (Tx) */
        uint32_t off8 = nib & 7u;
        uint32_t off = off8 * 8u;
        if (off > RT_RING_SLOT_BYTES - 8u) return -1;
        if (used & (1u << off8)) return -1;          /* duplicate offset */
        used |= 1u << off8;
        offs[i] = (uint8_t)off;
    }
    for (uint32_t i = count; i < 8; i++) offs[i] = 0;
    return (int)count;
}

/* Validate every carried endpoint pointer in a box/slot before any ownership
   mutation. expected_owner is the sender Cell id on put and RT_RING_TRANSIT
   on get. All pointers must be live rings, distinct, not the carrying ring
   itself, with an open Tx side. Caller holds rt_ring_lock(). */
static int rt_ring_ep_collect_locked(rt_cell_ring* r, const uint8_t* data,
                                     uint32_t expected_owner, rt_cell_ring** eps,
                                     uint32_t* idxs) {
    uint32_t count = r->ep_count;
    if (!count || count > 8u) return 0;
    for (uint32_t i = 0; i < count; i++) {
        uint32_t off = r->ep_off[i];
        if (off > RT_RING_SLOT_BYTES - 8u) return 0;
        rt_cell_ring* ep = 0;
        memcpy(&ep, data + off, sizeof ep);
        if (!ep || ep == r) return 0;
        for (uint32_t j = 0; j < i; j++)
            if (eps[j] == ep) return 0;
        uint32_t idx;
        if (!rt_ring_find_ptr_locked(ep, &idx)) return 0;
        if (rt_ring_ld32_acq(&ep->tx_closed)) return 0;
        if (rt_ring_ld32_acq(&ep->tx_owner) != expected_owner) return 0;
        eps[i] = ep;
        idxs[i] = idx;
    }
    return 1;
}

/* ---- cooperative wait */

static int rt_ring_cancel_status(void) {
    rt_cell_cancel_point(false);
    if (rt_cur->cancelled) return RT_RING_CANCELLED;
    if (rt_expired()) return RT_RING_TIMEOUT;
    return RT_RING_OK;
}

/* One pass of a blocking wait: check cancellation, then yield to the Cell's
   other tasks for a bounded burst, and finally a short task sleep. Never an
   unbounded busy spin. Returns 0 to retry, or 4/5. */
static int rt_ring_wait_step(uint32_t* burst) {
    int c = rt_ring_cancel_status();
    if (c) return c;
    int64_t r;
    if (*burst < RT_RING_SPIN_BURST) {
        (*burst)++;
        r = lxllib_task_yield("ring wait");
    } else {
        *burst = 0;
        r = lxllib_task_sleep(1, "ring wait");
    }
    if (r) {
        if (r == 1 || r == RT_RING_CANCELLED) return RT_RING_CANCELLED;
        if (r == 3 || r == RT_RING_TIMEOUT) return RT_RING_TIMEOUT;
    }
    return rt_ring_cancel_status();
}

/* ---- arena handle rings (design/cells.md 9.1 tier B, 9.3, 11.3) */

/* Publish one 8-byte arena handle. The ring lock spans the closed recheck,
   the owner validation/transit switch and the release store of head; wakes and
   source disposal happen after unlock. zero_src is the unboxed tier-B path: the
   source is the caller's owned value, so clear its handle on success to
   suppress the Lexell drop; otherwise src is the boxed Pkg[T] to free. The
   source is not consumed on error. */
static int64_t rt_ring_put_arena(rt_cell_ring* r, void* src, int64_t wait, int zero_src) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_record_status(RT_RING_CLOSED);
    unsigned from = (unsigned)self->id;
    uint64_t handle;
    memcpy(&handle, src, sizeof handle);
    uint32_t burst = 0;
    for (;;) {
        rt_ring_lock();
        uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
        if (own) {
            rt_ring_unlock();
            return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
        if (rx) {
            rt_ring_unlock();
            return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint64_t head = rt_ring_ld64_acq(&r->head);
        uint64_t tail = rt_ring_ld64_acq(&r->tail);
        if (head - tail > (uint64_t)r->mask) {        /* head - tail == mask + 1: full */
            if (!wait) {
                rt_ring_unlock();
                return rt_ring_record_status(RT_RING_FULL_EMPTY);
            }
            rt_ring_unlock();
            int c = rt_wake_ring_wait(r, 1, &burst);
            if (c) return rt_ring_record_status(c);
            continue;
        }
        if (!rt_arena_publish_locked(handle, from)) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        struct rt_cell_ring_slot* s = &r->slots[head & r->mask];
        memcpy(s->data, &handle, sizeof handle);
        rt_ring_st64_rel(&r->head, head + 1);
        rt_ring_unlock();
        rt_wake_ring_produce(r);
        rt_ring_wake_local();
        if (zero_src) {
            uint64_t zero = 0;
            memcpy(src, &zero, sizeof zero);
        } else {
            rt_free(src);
        }
        return RT_RING_OK;
    }
}

/* Receive one 8-byte ArenaBuf handle. The receiver's box is allocated before
   the ring lock; the lock spans the closed recheck, the adopt of the handle
   transit -> this Cell and the release store of tail. Wakes happen after
   unlock. Queued handles drain even after the Tx side has closed. */
static void* rt_ring_get_arena(rt_cell_ring* r, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_get_error(RT_RING_CLOSED);
    unsigned to = (unsigned)self->id;
    uint32_t burst = 0;
    for (;;) {
        /* Peek with atomics: head is released by the producer, tail by this
           consumer or by an Rx close drain. A queued handle triggers an
           allocation before the lock is taken. */
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) return rt_ring_get_error(RT_RING_CLOSED);
        uint64_t t = rt_ring_ld64_acq(&r->tail);
        uint64_t head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            own = rt_ring_ld32_acq(&r->rx_closed);
            if (own) return rt_ring_get_error(RT_RING_CLOSED);
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            if (tx) {
                head = rt_ring_ld64_acq(&r->head);
                if (t == head)
                    return rt_ring_get_error(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            } else if (!wait) {
                return rt_ring_get_error(RT_RING_FULL_EMPTY);
            } else {
                int c = rt_wake_ring_wait(r, 0, &burst);
                if (c) return rt_ring_get_error(c);
                continue;
            }
        }
        void* box = rt_alloc(sizeof(uint64_t));       /* Pkg[ArenaBuf]: one handle */
        rt_ring_lock();
        own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) {
            rt_ring_unlock();
            rt_free(box);
            return rt_ring_get_error(RT_RING_CLOSED);
        }
        t = rt_ring_ld64_acq(&r->tail);
        head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            /* An Rx close drained the slot between the peek and the lock, or
               a peer fault closed the Tx: report the terminal state. */
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            rt_ring_unlock();
            rt_free(box);
            if (tx)
                return rt_ring_get_error(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            continue;
        }
        struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
        uint64_t handle;
        memcpy(&handle, s->data, sizeof handle);
        if (!rt_arena_adopt_locked(handle, to)) {
            rt_ring_unlock();
            rt_free(box);
            return rt_ring_get_error(RT_RING_CLOSED);
        }
        memcpy(box, &handle, sizeof handle);
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_ring_unlock();
        rt_wake_ring_consume(r);
        rt_ring_wake_local();
        return box;
    }
}

/* Unboxed tier-B receive: adopt one 8-byte handle and copy it into the
   caller's stack slot, with no Pkg[T] allocation. Same lock protocol and
   queued-drain behavior as rt_ring_get_arena. */
static int64_t rt_ring_get_arena_into(rt_cell_ring* r, void* dst, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_record_status(RT_RING_CLOSED);
    unsigned to = (unsigned)self->id;
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) return rt_ring_record_status(RT_RING_CLOSED);
        uint64_t t = rt_ring_ld64_acq(&r->tail);
        uint64_t head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            own = rt_ring_ld32_acq(&r->rx_closed);
            if (own) return rt_ring_record_status(RT_RING_CLOSED);
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            if (tx) {
                head = rt_ring_ld64_acq(&r->head);
                if (t == head)
                    return rt_ring_record_status(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            } else if (!wait) {
                return rt_ring_record_status(RT_RING_FULL_EMPTY);
            } else {
                int c = rt_wake_ring_wait(r, 0, &burst);
                if (c) return rt_ring_record_status(c);
                continue;
            }
        }
        rt_ring_lock();
        own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        t = rt_ring_ld64_acq(&r->tail);
        head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            rt_ring_unlock();
            if (tx)
                return rt_ring_record_status(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            continue;
        }
        struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
        uint64_t handle;
        memcpy(&handle, s->data, sizeof handle);
        if (!rt_arena_adopt_locked(handle, to)) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        memcpy(dst, &handle, sizeof handle);
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_ring_unlock();
        rt_wake_ring_consume(r);
        rt_ring_wake_local();
        return RT_RING_OK;
    }
}

/* ---- deep-copy blob rings (design/cells.md 9.1 tier C) */

/* Publish one transit blob pointer: under the directory lock the closed/full
   recheck, the pointer's validation as a blobs owned by this Cell, the move of
   ownership to RT_RING_TRANSIT, the slot (pointer and length) and the release
   store of head are one transaction. On failure the blob stays owned by this
   Cell (the library frees it and returns the original value). Wakes happen
   after unlock. */
static int64_t rt_ring_put_deep(rt_cell_ring* r, void* p, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_record_status(RT_RING_CLOSED);
    unsigned from = (unsigned)self->id;
    if (from >= RT_RING_MAX_CELLS) return rt_ring_record_status(RT_RING_CLOSED);
    uint32_t burst = 0;
    for (;;) {
        rt_ring_lock();
        uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
        if (own) {
            rt_ring_unlock();
            return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
        if (rx) {
            rt_ring_unlock();
            return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint64_t head = rt_ring_ld64_acq(&r->head);
        uint64_t tail = rt_ring_ld64_acq(&r->tail);
        if (head - tail > (uint64_t)r->mask) {
            if (!wait) {
                rt_ring_unlock();
                return rt_ring_record_status(RT_RING_FULL_EMPTY);
            }
            rt_ring_unlock();
            int c = rt_wake_ring_wait(r, 1, &burst);
            if (c) return rt_ring_record_status(c);
            continue;
        }
        uint64_t len = 0;
        if (!rt_x_publish_locked(p, from, &len)) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        struct rt_cell_ring_slot* s = &r->slots[head & r->mask];
        memset(s->data, 0, RT_RING_SLOT_BYTES);
        memcpy(s->data, &p, sizeof p);
        memcpy(s->data + sizeof p, &len, sizeof len);
        rt_ring_st64_rel(&r->head, head + 1);
        rt_ring_unlock();
        rt_wake_ring_produce(r);
        rt_ring_wake_local();
        return RT_RING_OK;
    }
}

/* Receive one transit blob pointer. The lock spans the closed recheck, the
   validation of the slot's pointer and length, the adoption transit -> this
   Cell and the release store of tail. Returns the blob handle (nonzero), or 0
   with the status recorded in the Cell's ring_status. Queued blobs drain even
   after the Tx side has closed. */
static int64_t rt_ring_get_deep(rt_cell_ring* r, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) {
        rt_ring_record_status(RT_RING_CLOSED);
        return 0;
    }
    unsigned to = (unsigned)self->id;
    if (to >= RT_RING_MAX_CELLS) {
        rt_ring_record_status(RT_RING_CLOSED);
        return 0;
    }
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) {
            rt_ring_record_status(RT_RING_CLOSED);
            return 0;
        }
        uint64_t t = rt_ring_ld64_acq(&r->tail);
        uint64_t head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            own = rt_ring_ld32_acq(&r->rx_closed);
            if (own) {
                rt_ring_record_status(RT_RING_CLOSED);
                return 0;
            }
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            if (tx) {
                head = rt_ring_ld64_acq(&r->head);
                if (t == head) {
                    rt_ring_record_status(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
                    return 0;
                }
            } else if (!wait) {
                rt_ring_record_status(RT_RING_FULL_EMPTY);
                return 0;
            } else {
                int c = rt_wake_ring_wait(r, 0, &burst);
                if (c) {
                    rt_ring_record_status(c);
                    return 0;
                }
                continue;
            }
        }
        rt_ring_lock();
        own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) {
            rt_ring_unlock();
            rt_ring_record_status(RT_RING_CLOSED);
            return 0;
        }
        t = rt_ring_ld64_acq(&r->tail);
        head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            rt_ring_unlock();
            if (tx) {
                rt_ring_record_status(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
                return 0;
            }
            continue;
        }
        struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
        void* p = 0;
        uint64_t len = 0;
        memcpy(&p, s->data, sizeof p);
        memcpy(&len, s->data + sizeof p, sizeof len);
        uint64_t h = 0;
        if (!rt_x_adopt_locked(p, len, to, &h)) {
            rt_ring_unlock();
            rt_ring_record_status(RT_RING_CLOSED);
            return 0;
        }
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_ring_unlock();
        rt_wake_ring_consume(r);
        rt_ring_wake_local();
        return (int64_t)h;
    }
}

/* ---- endpoint rings (design/cells.md 9.1, AC3 reply endpoints) */

/* Put one Pkg[T] carrying direct Tx endpoint fields. Under the ring lock the
   closed/full recheck, descriptor-size check, validation of every carried Tx
   side (live, distinct, not this ring, open, owned by this Cell), the atomic
   move of all of them to RT_RING_TRANSIT, the slot copy and the head release
   are one transaction. Any refusal before mutation leaves every owner as it
   was and the box owned by the caller. Wakes and the box free run after unlock. */
static int64_t rt_ring_put_endpoint(rt_cell_ring* r, void* box, int64_t wait, int64_t size) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_record_status(RT_RING_CLOSED);
    unsigned from = (unsigned)self->id;
    if (from >= RT_RING_MAX_CELLS) return rt_ring_record_status(RT_RING_CLOSED);
    uint32_t burst = 0;
    for (;;) {
        rt_ring_lock();
        uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
        if (own) {
            rt_ring_unlock();
            return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
        if (rx) {
            rt_ring_unlock();
            return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        uint64_t head = rt_ring_ld64_acq(&r->head);
        uint64_t tail = rt_ring_ld64_acq(&r->tail);
        if (head - tail > (uint64_t)r->mask) {
            if (!wait) {
                rt_ring_unlock();
                return rt_ring_record_status(RT_RING_FULL_EMPTY);
            }
            rt_ring_unlock();
            int c = rt_wake_ring_wait(r, 1, &burst);
            if (c) return rt_ring_record_status(c);
            continue;
        }
        uint32_t count = r->ep_count;
        if (!count || count > 8u) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        int fits = 1;
        for (uint32_t i = 0; i < count; i++) {
            uint32_t off = r->ep_off[i];
            if (off > RT_RING_SLOT_BYTES - 8u ||
                (uint64_t)off + 8u > (uint64_t)size) {
                fits = 0;
                break;
            }
        }
        if (!fits) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        rt_cell_ring* eps[8];
        uint32_t idxs[8];
        if (!rt_ring_ep_collect_locked(r, (const uint8_t*)box, from, eps, idxs)) {
            rt_ring_unlock();
            return rt_ring_record_status(RT_RING_CLOSED);
        }
        for (uint32_t i = 0; i < count; i++) {
            rt_ring_list_remove(idxs[i], 0, from);
            __atomic_store_n(&eps[i]->tx_owner, RT_RING_TRANSIT, __ATOMIC_RELEASE);
        }
        struct rt_cell_ring_slot* s = &r->slots[head & r->mask];
        memset(s->data, 0, RT_RING_SLOT_BYTES);
        if (size) memcpy(s->data, box, (size_t)size);
        rt_ring_st64_rel(&r->head, head + 1);
        rt_ring_unlock();
        rt_wake_ring_produce(r);
        rt_ring_wake_local();
        rt_free(box);
        return RT_RING_OK;
    }
}

/* Receive one Pkg[T] carrying direct Tx endpoint fields. The receiver's 64-byte
   box is allocated before the lock. Under the lock the slot is revalidated,
   every endpoint side is validated live/open/TRANSIT/distinct, then all are
   moved to this Cell id (owner index added), copied to the box and tail is
   released. Queued messages drain after Tx close. On error the box is freed
   after unlock and the status is recorded. */
static void* rt_ring_get_endpoint(rt_cell_ring* r, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_get_error(RT_RING_CLOSED);
    unsigned to = (unsigned)self->id;
    if (to >= RT_RING_MAX_CELLS) return rt_ring_get_error(RT_RING_CLOSED);
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) return rt_ring_get_error(RT_RING_CLOSED);
        uint64_t t = rt_ring_ld64_acq(&r->tail);
        uint64_t head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            own = rt_ring_ld32_acq(&r->rx_closed);
            if (own) return rt_ring_get_error(RT_RING_CLOSED);
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            if (tx) {
                head = rt_ring_ld64_acq(&r->head);
                if (t == head)
                    return rt_ring_get_error(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            } else if (!wait) {
                return rt_ring_get_error(RT_RING_FULL_EMPTY);
            } else {
                int c = rt_wake_ring_wait(r, 0, &burst);
                if (c) return rt_ring_get_error(c);
                continue;
            }
        }
        void* box = rt_alloc(RT_RING_SLOT_BYTES);
        rt_ring_lock();
        own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) {
            rt_ring_unlock();
            rt_free(box);
            return rt_ring_get_error(RT_RING_CLOSED);
        }
        t = rt_ring_ld64_acq(&r->tail);
        head = rt_ring_ld64_acq(&r->head);
        if (t == head) {
            uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
            rt_ring_unlock();
            rt_free(box);
            if (tx)
                return rt_ring_get_error(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            continue;
        }
        struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
        rt_cell_ring* eps[8];
        uint32_t idxs[8];
        if (!rt_ring_ep_collect_locked(r, s->data, RT_RING_TRANSIT, eps, idxs)) {
            rt_ring_unlock();
            rt_free(box);
            return rt_ring_get_error(RT_RING_CLOSED);
        }
        uint32_t count = r->ep_count;
        for (uint32_t i = 0; i < count; i++) {
            __atomic_store_n(&eps[i]->tx_owner, to, __ATOMIC_RELEASE);
            rt_ring_list_add(idxs[i], 0, to);
        }
        memset(box, 0, RT_RING_SLOT_BYTES);
        memcpy(box, s->data, RT_RING_SLOT_BYTES);
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_ring_unlock();
        rt_wake_ring_consume(r);
        rt_ring_wake_local();
        return box;
    }
}

/* ---- the API */

void* lxllib_ring_create(int64_t cap, int64_t arena, int64_t epdesc, int64_t xdeep) {
    uint8_t ep_off[8];
    int epc = rt_ring_decode_epdesc(epdesc, ep_off);
    if (epc < 0) return 0;
    if (xdeep < 0 || xdeep > 1) return 0;
    if (arena && epc) return 0;             /* arena and endpoint messages do not mix */
    if (xdeep && (arena || epc)) return 0;  /* deep blobs do not mix with arena or endpoint messages */
    if (cap < 1) return 0;
    uint64_t want = (uint64_t)cap;
    if (want > (1u << 28)) return 0;
    uint64_t c = 1;
    while (c < want) c <<= 1;
    if (c < 2) c = 2;                       /* design 8.1: cap a power of two, at least 2 */
    if (c > (1u << 28)) return 0;
    if (!RTC()->self || (uint32_t)RTC()->self->id >= RT_RING_MAX_CELLS) return 0;
    uint32_t owner = (uint32_t)RTC()->self->id;
    rt_wake_ensure_self();
    size_t n = sizeof(rt_cell_ring) + (size_t)c * sizeof(struct rt_cell_ring_slot);
    if (n < sizeof(rt_cell_ring)) return 0;
    rt_cell_ring* r = (rt_cell_ring*)rt_ring_mmap(n);
    if (!r) return 0;
    r->head = r->tail = r->ctail = r->chead = 0;
    r->mask = (uint32_t)(c - 1);
    r->refs = 2;
    r->tx_owner = owner;
    r->rx_owner = owner;
    r->tx_closed = r->rx_closed = 0;
    r->need_wakeup = r->need_space = 0;
    r->arena = arena ? 1u : 0u;              /* immutable after creation (pad4) */
    r->ep_count = (uint32_t)epc;
    r->xdeep = xdeep ? 1u : 0u;
    for (uint32_t i = 0; i < 8; i++) r->ep_off[i] = ep_off[i];
    memset(r->pad3, 0, sizeof r->pad3);

    rt_ring_lock();
    uint32_t idx = RT_RING_MAX;
    for (uint32_t i = 0; i < RT_RING_MAX; i++) {
        if (!rt_ring_dir[i].live) { idx = i; break; }
    }
    if (idx == RT_RING_MAX) {
        rt_ring_unlock();
        rt_ring_munmap(r, n);
        return 0;
    }
    uint32_t gen = rt_ring_gen_seq++;
    if (!gen) gen = rt_ring_gen_seq++;
    r->idx = idx;
    r->gen = gen;
    rt_ring_entry* e = &rt_ring_dir[idx];
    e->ring = r;
    e->gen = gen;
    e->live = 1;
    e->next[0] = e->prev[0] = e->next[1] = e->prev[1] = 0;
    rt_ring_list_add(idx, 0, owner);
    rt_ring_list_add(idx, 1, owner);
    rt_ring_unlock();
    return r;
}

int64_t lxllib_ring_put(void* rp, void* box, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r) return rt_ring_record_status(RT_RING_CLOSED);
    if (!box || size < 0 || (uint64_t)size > RT_RING_SLOT_BYTES) return rt_ring_record_status(RT_RING_CLOSED);
    if (r->xdeep) return rt_ring_record_status(RT_RING_CLOSED);
    if (r->arena) {
        /* An arena ring carries exactly one 8-byte opaque handle in a heap box. */
        if (size != (int64_t)sizeof(uint64_t)) return rt_ring_record_status(RT_RING_CLOSED);
        if (!rt_ring_box_ok(box, size)) return rt_ring_record_status(RT_RING_CLOSED);
        return rt_ring_put_arena(r, box, wait, 0);
    }
    if (r->ep_count) {
        if (!rt_ring_box_ok(box, size)) return rt_ring_record_status(RT_RING_CLOSED);
        return rt_ring_put_endpoint(r, box, wait, size);
    }
    /* Plain tier A: box may be a stack pointer (the caller's value), so no heap
       class check and no free; copy exactly size bytes into the slot. */
    uint64_t h = rt_ring_ld64_rlx(&r->head);
    uint64_t ctail = r->ctail;
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
        if (own) return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
        if (rx) return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        if (h - ctail <= r->mask) break;                 /* h - ctail <= cap - 1: room */
        ctail = rt_ring_ld64_acq(&r->tail);
        r->ctail = ctail;
        if (h - ctail <= r->mask) {
            /* A closed Rx may have just discarded its queue: closed wins. */
            uint32_t rx2 = rt_ring_ld32_acq(&r->rx_closed);
            if (rx2) return rt_ring_record_status(rx2 == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            break;
        }
        if (!wait) return rt_ring_record_status(RT_RING_FULL_EMPTY);
        int c = rt_wake_ring_wait(r, 1, &burst);
        if (c) return rt_ring_record_status(c);
    }
    struct rt_cell_ring_slot* s = &r->slots[h & r->mask];
    rt_ring_copy_payload(s->data, box, size);
    rt_ring_st64_rel(&r->head, h + 1);
    rt_wake_ring_produce(r);
    rt_ring_wake_local();
    return RT_RING_OK;
}

/* Boxed receive for arena and endpoint rings only (plain rings use
   lxllib_ring_get_into). Returns a fresh Pkg[T] box, or NULL on error with
   ring_status set. */
void* lxllib_ring_get(void* rp, int64_t wait) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r) return rt_ring_get_error(RT_RING_CLOSED);
    if (r->xdeep) return rt_ring_get_error(RT_RING_CLOSED);
    if (r->arena) return rt_ring_get_arena(r, wait);
    if (r->ep_count) return rt_ring_get_endpoint(r, wait);
    return rt_ring_get_error(RT_RING_CLOSED);
}

int64_t lxllib_ring_put_arena_ptr(void* rp, void* src, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !src || size != (int64_t)sizeof(uint64_t) || !r->arena)
        return rt_ring_record_status(RT_RING_CLOSED);
    return rt_ring_put_arena(r, src, wait, 1);
}

int64_t lxllib_ring_get_arena_into(void* rp, void* dst, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !dst || size != (int64_t)sizeof(uint64_t) || !r->arena)
        return rt_ring_record_status(RT_RING_CLOSED);
    return rt_ring_get_arena_into(r, dst, wait);
}

/* Plain tier-A compute fast paths. The boxed arena/endpoint/deep code stays
   in lxllib_ring_put / lxllib_ring_get; plain send/recv calls these small
   entry points directly, so the common in-order send/receive executes without
   the large dispatcher prologue or any boxed-tier branches. */

static int64_t rt_ring_put_plain_wait(rt_cell_ring* r, const void* box, int64_t wait,
                                       int64_t size) __attribute__((noinline));
static int64_t rt_ring_put_plain_wait(rt_cell_ring* r, const void* box, int64_t wait,
                                       int64_t size) {
    uint64_t h = rt_ring_ld64_rlx(&r->head);
    uint64_t ctail = r->ctail;
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
        if (own) return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
        if (rx) return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        if (h - ctail <= r->mask) break;
        ctail = rt_ring_ld64_acq(&r->tail);
        r->ctail = ctail;
        if (h - ctail <= r->mask) {
            uint32_t rx2 = rt_ring_ld32_acq(&r->rx_closed);
            if (rx2) return rt_ring_record_status(rx2 == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
            break;
        }
        if (!wait) return rt_ring_record_status(RT_RING_FULL_EMPTY);
        int c = rt_wake_ring_wait(r, 1, &burst);
        if (c) return rt_ring_record_status(c);
    }
    struct rt_cell_ring_slot* s = &r->slots[h & r->mask];
    rt_ring_copy_payload(s->data, box, size);
    rt_ring_st64_rel(&r->head, h + 1);
    rt_wake_ring_produce(r);
    rt_ring_wake_local();
    return RT_RING_OK;
}

int64_t lxllib_ring_put_plain(void* rp, void* box, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !box || size < 0 || (uint64_t)size > RT_RING_SLOT_BYTES)
        return rt_ring_record_status(RT_RING_CLOSED);
    uint32_t own = rt_ring_ld32_acq(&r->tx_closed);
    if (own) return rt_ring_record_status(own == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
    uint32_t rx = rt_ring_ld32_acq(&r->rx_closed);
    if (rx) return rt_ring_record_status(rx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
    uint64_t h = rt_ring_ld64_rlx(&r->head);
    uint64_t ctail = r->ctail;
    if (h - ctail > r->mask) return rt_ring_put_plain_wait(r, box, wait, size);
    struct rt_cell_ring_slot* s = &r->slots[h & r->mask];
    rt_ring_copy_payload(s->data, box, size);
    rt_ring_st64_rel(&r->head, h + 1);
    rt_wake_ring_produce(r);
    rt_ring_wake_local();
    return RT_RING_OK;
}

static int64_t rt_ring_get_into_slow(rt_cell_ring* r, void* dst, int64_t wait,
                                      int64_t size, uint64_t t, uint64_t chead)
    __attribute__((noinline));
static int64_t rt_ring_get_into_slow(rt_cell_ring* r, void* dst, int64_t wait,
                                      int64_t size, uint64_t t, uint64_t chead) {
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) return rt_ring_record_status(RT_RING_CLOSED);
        if (t == chead) {
            chead = rt_ring_ld64_acq(&r->head);
            r->chead = chead;
        }
        if (t != chead) {                                /* drain queued values even after close */
            struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
            rt_ring_copy_payload(dst, s->data, size);
            rt_ring_st64_rel(&r->tail, t + 1);
            rt_wake_ring_consume(r);
            rt_ring_wake_local();
            return RT_RING_OK;
        }
        uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
        if (tx) {
            /* Seen closed: reload head (ordered by the close's release) to drain
               anything queued before the close, then report closed/peer fault. */
            chead = rt_ring_ld64_acq(&r->head);
            r->chead = chead;
            if (t != chead) continue;
            return rt_ring_record_status(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        if (!wait) return rt_ring_record_status(RT_RING_FULL_EMPTY);
        int c = rt_wake_ring_wait(r, 0, &burst);
        if (c) return rt_ring_record_status(c);
    }
}

/* Plain tier-A receive into the caller's stack slot: copy exactly size bytes
   from the slot (one uint64_t move when size == 8), advance tail, wake/scan.
   Returns status 0 ok, 1 empty, 2 closed, 3 peer fault, 4 cancelled,
   5 timeout (also recorded in the Cell's ring_status on errors). No allocation. */
int64_t lxllib_ring_get_into_plain(void* rp, void* dst, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !dst || size < 0 || (uint64_t)size > RT_RING_SLOT_BYTES)
        return rt_ring_record_status(RT_RING_CLOSED);
    uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
    if (own) return rt_ring_record_status(RT_RING_CLOSED);
    uint64_t t = rt_ring_ld64_rlx(&r->tail);
    uint64_t chead = r->chead;
    if (t == chead) {
        chead = rt_ring_ld64_acq(&r->head);
        r->chead = chead;
    }
    if (t != chead) {
        struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
        rt_ring_copy_payload(dst, s->data, size);
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_wake_ring_consume(r);
        rt_ring_wake_local();
        return RT_RING_OK;
    }
    return rt_ring_get_into_slow(r, dst, wait, size, t, chead);
}

/* Compatibility entry point for the plain get_into ABI. */
int64_t lxllib_ring_get_into(void* rp, void* dst, int64_t wait, int64_t size) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || r->xdeep || r->arena || r->ep_count)
        return rt_ring_record_status(RT_RING_CLOSED);
    return lxllib_ring_get_into_plain(rp, dst, wait, size);
}

/* Deep-copy blob ring API: the library allocates a key-0 blob, writes the
   serialized value into it and passes its data pointer (the slot stores the
   pointer and length). On success the blob moves to transit; on failure it
   stays owned by the sender Cell. get returns the adopted blob handle (0 on
   error with ring_status set). */
int64_t lxllib_x_ring_put(void* rp, void* p, int64_t wait) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !r->xdeep || !p) return rt_ring_record_status(RT_RING_CLOSED);
    return rt_ring_put_deep(r, p, wait);
}

int64_t lxllib_x_ring_get(void* rp, int64_t wait) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r || !r->xdeep) {
        rt_ring_record_status(RT_RING_CLOSED);
        return 0;
    }
    return rt_ring_get_deep(r, wait);
}

int64_t lxllib_ring_status(void) {
    return (int64_t)RTC()->self->ring_status;
}

void lxllib_ring_close(void* rp, int64_t tx) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r) return;
    int side = tx ? 0 : 1;                              /* 0 = Tx, 1 = Rx */
    size_t bytes = 0;
    rt_ring_lock();
    rt_cell_ring* free_r = rt_ring_close_locked(r, side, 1, &bytes);
    rt_ring_unlock();
    rt_ring_wake_local();
    if (free_r) rt_ring_munmap(free_r, bytes);
}

/* Close every endpoint owned by Cell id: normal end with fault == 0, a fault
   with fault != 0 (peers drain what was queued, then see a peer fault). */
static void rt_ring_reclaim(unsigned id, int fault) __attribute__((unused));
static void rt_ring_reclaim(unsigned id, int fault) {
    if (id >= RT_RING_MAX_CELLS) return;
    uint32_t code = fault ? 2 : 1;
    rt_ring_lock();
    for (int side = 0; side < 2; side++) {
        uint32_t* head = side ? &rt_ring_rx_head[id] : &rt_ring_tx_head[id];
        while (*head) {
            uint32_t idx = *head - 1;
            rt_ring_entry* e = &rt_ring_dir[idx];
            rt_cell_ring* r = e->ring;
            if (!r || !e->live) { *head = 0; break; }
            size_t bytes = 0;
            rt_cell_ring* free_r = rt_ring_close_locked(r, side, code, &bytes);
            if (free_r) rt_ring_munmap(free_r, bytes);
            else if (*head == idx + 1) rt_ring_list_remove(idx, side, id);
        }
    }
    /* After every ring side owned by this worker is closed (and its Rx queues
       drained), free the arena slots still owned by the worker itself. Called
       once per worker, under the same ring lock. */
    rt_arena_reclaim_locked(id);
    rt_xfer_reclaim_locked(id);
    rt_ring_unlock();
}

/* A spawn transfers one or both sides as a unit. Check both before moving
   either. A Ports pair may contain opposite sides of the same ring. */
static int rt_ring_transfer(void* rx, void* tx, unsigned from, unsigned to) {
    if (from >= RT_RING_MAX_CELLS || to >= RT_RING_MAX_CELLS) return 0;
    rt_cell_ring* rings[2] = {tx, rx};
    uint32_t idx[2];
    rt_ring_lock();
    for (int side = 0; side < 2; side++) {
        rt_cell_ring* r = rings[side];
        if (!r) continue;
        if (!rt_ring_lookup(r, &idx[side]) ||
            rt_ring_ld32_acq(side ? &r->rx_closed : &r->tx_closed) ||
            rt_ring_ld32_acq(side ? &r->rx_owner : &r->tx_owner) != from) {
            rt_ring_unlock();
            return 0;
        }
    }
    for (int side = 0; side < 2; side++) {
        rt_cell_ring* r = rings[side];
        if (!r) continue;
        rt_ring_list_remove(idx[side], side, from);
        __atomic_store_n(side ? &r->rx_owner : &r->tx_owner, to, __ATOMIC_RELEASE);
        rt_ring_list_add(idx[side], side, to);
    }
    rt_ring_unlock();
    return 1;
}

#endif /* RT_CELL_RING_INC */
