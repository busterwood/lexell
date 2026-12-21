/* Boxed plain-payload SPSC rings for native Cells (design/cells.md 8).

   Included in native/rt.c after rt_cell/RTC(), sys6, rt_cur, rt_expired(),
   lxllib_task_yield(), lxllib_task_sleep(), rt_alloc()/rt_free() and the
   allocator's block_size()/class_size[]/class_of(). All ring storage and the
   directory are key-0 memory: the directory is static .bss and each ring is a
   raw anonymous mmap, never the keyed heap or the Exchange Arena.

   A slot carries a plain Lexell Pkg[T] payload of at most 64 bytes. The
   compiler limits T; put also receives its trusted byte size and checks it
   against the box's allocation class, zeroes the slot padding and copies only
   those bytes. put consumes the box with rt_free only on success; get returns
   a fresh Pkg[T] box from rt_alloc with the whole 64-byte slot initialized.

       void* lxllib_ring_create(int64_t cap, int64_t arena);
       int64_t lxllib_ring_put(void* r, void* box, int64_t wait, int64_t size);
       void* lxllib_ring_get(void* r, int64_t wait);
       int64_t lxllib_ring_status(void);
       void lxllib_ring_close(void* r, int64_t tx);
       static void rt_ring_reclaim(unsigned id, int fault);
       static int rt_ring_transfer(void* rx, void* tx, unsigned from, unsigned to);

   Status: 0 ok, 1 full/empty, 2 closed/error, 3 peer fault, 4 cancelled,
   5 timeout. get returns NULL on error and records the status in the current
   Cell's ring_status for lxllib_ring_status(); it is written only on a final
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
   immutable and lives in pad4 for the ring's lifetime; a plain ring
   (arena == 0) keeps the byte-copy path and its lock-free metadata unchanged.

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
     owner (from) and move it to transit via rt_arena_publish_locked, zero the
     slot, copy the 8-byte handle, then store head with release ordering. The
     sender's box is freed only on success.
   - Receive: allocate the receiver rt_alloc box before taking the lock; under
     the lock adopt the handle transit -> to via rt_arena_adopt_locked, copy it
     into the box and store tail with release ordering. A closed Tx still lets
     the receiver drain every handle already queued (Tx close allows drain).
   - Rx close/fault drains all queued handles under the lock, passing each
     published slot's 8-byte handle to rt_arena_discard_locked before tail is
     set to head.
   - rt_ring_reclaim invokes rt_arena_reclaim_locked(id) once at the end, still
     under rt_ring_dir_lock, after closing the Cell's ring sides.
   - Only an arena ring's 8-byte slot payload is a handle. Plain-ring payload
     bytes and other slot bytes are never scanned or interpreted as handles.

   cell_wake.inc uses need_wakeup and need_space to signal sleeping peers.
   A bounded yield/sleep loop is the fallback without an eventfd. */

#ifndef RT_CELL_RING_INC
#define RT_CELL_RING_INC

/* Defined by the worker Cells include; a cancellation point on every wait pass. */
static void rt_cell_cancel_point(bool parking);

#define RT_RING_SLOT_BYTES 64u

typedef struct rt_cell_ring rt_cell_ring;
struct rt_cell_ring {
    /* line 0: written by the producer only */
    uint64_t head;                  /* next slot to fill; store-release */
    uint64_t ctail;                 /* the producer's cached tail */
    uint32_t tx_owner;              /* Cell holding the Tx, RT_RING_TRANSIT, or NONE */
    uint32_t tx_closed;             /* 1: Tx closed; 2: its Cell faulted */
    char pad0[40];
    /* line 1: written by the consumer only */
    uint64_t tail;                  /* next slot to read; store-release */
    uint64_t chead;                 /* the consumer's cached head */
    uint32_t rx_owner;              /* Cell holding the Rx, RT_RING_TRANSIT, or NONE */
    uint32_t rx_closed;             /* 1: Rx closed; 2: its Cell faulted */
    char pad1[40];
    /* line 2: set by the consumer before it waits, cleared by the producer */
    uint32_t need_wakeup;
    char pad2[60];
    /* line 3: the same for a producer waiting on a full ring */
    uint32_t need_space;
    char pad3[60];
    /* line 4: fixed at creation */
    uint32_t mask, gen, idx, refs;  /* cap - 1, generation, directory index, open sides */
    uint32_t arena;                 /* 1: arena handle ring, 0: plain payload ring (immutable) */
    char pad4[44];
    struct rt_cell_ring_slot {
        uint8_t data[RT_RING_SLOT_BYTES];
    } slots[];
};
_Static_assert(sizeof(rt_cell_ring) == 5 * 64, "rt_cell_ring control block is five cache lines");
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
    rt_cell_crit_add(1);
    while (__atomic_exchange_n(&rt_ring_dir_lock, 1u, __ATOMIC_ACQUIRE)) {
        __asm__ volatile ("pause");
    }
}

static inline void rt_ring_unlock(void) {
    __atomic_store_n(&rt_ring_dir_lock, 0u, __ATOMIC_RELEASE);
    rt_cell_crit_add(-1);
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

static size_t rt_ring_bytes(const rt_cell_ring* r) {
    return sizeof(rt_cell_ring) + ((size_t)r->mask + 1) * sizeof(struct rt_cell_ring_slot);
}

/* Exchange Arena handle registry (design/cells.md 9.3, 9.5, 11.3). Included
   after rt_ring_lock/rt_ring_unlock and before rt_ring_close_locked: the arena
   functions below are called only with rt_ring_dir_lock held. */
#include "cell_arena.inc"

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
           releases each queued handle under the lock first; only the 8-byte
           handle payload is inspected, never plain-ring bytes. */
        uint64_t h = rt_ring_ld64_acq(&r->head);
        if (r->arena) {
            uint64_t t = rt_ring_ld64_acq(&r->tail);
            while (t != h) {
                uint64_t handle;
                memcpy(&handle, r->slots[t & r->mask].data, sizeof handle);
                rt_arena_discard_locked(handle);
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
   block_size 72; max_bs is the class of 64 (72), not 64. */
static int rt_ring_box_ok(void* box, int64_t size) {
    if (!box || size < 0 || (uint64_t)size > RT_RING_SLOT_BYTES) return 0;
    size_t bs = block_size(box);
    size_t max_bs = class_size[class_of(RT_RING_SLOT_BYTES)];
    if (bs < (size_t)size) return 0;
    if (max_bs && bs > max_bs) return 0;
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

/* Publish one 8-byte ArenaBuf handle. The ring lock spans the closed recheck,
   the owner validation/transit switch and the release store of head; wakes and
   the sender's box free happen after unlock. The box is not consumed on error. */
static int64_t rt_ring_put_arena(rt_cell_ring* r, void* box, int64_t wait) {
    rt_cell* self = RTC()->self;
    if (!self) return rt_ring_record_status(RT_RING_CLOSED);
    unsigned from = (unsigned)self->id;
    uint64_t handle;
    memcpy(&handle, box, sizeof handle);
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
        memset(s->data, 0, RT_RING_SLOT_BYTES);
        memcpy(s->data, &handle, sizeof handle);
        rt_ring_st64_rel(&r->head, head + 1);
        rt_ring_unlock();
        rt_wake_ring_produce(r);
        rt_wake_scan_current();
        rt_free(box);
        return rt_ring_record_status(RT_RING_OK);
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
        void* box = rt_alloc(RT_RING_SLOT_BYTES);     /* before the lock: rt_alloc can trap */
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
        memset(box, 0, RT_RING_SLOT_BYTES);
        memcpy(box, &handle, sizeof handle);
        rt_ring_st64_rel(&r->tail, t + 1);
        rt_ring_unlock();
        rt_wake_ring_consume(r);
        rt_wake_scan_current();
        rt_ring_record_status(RT_RING_OK);
        return box;
    }
}

/* ---- the API */

void* lxllib_ring_create(int64_t cap, int64_t arena) {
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
    if (!rt_ring_box_ok(box, size)) return rt_ring_record_status(RT_RING_CLOSED);
    if (r->arena) {
        /* An arena ring carries exactly one 8-byte opaque handle. */
        if (size != (int64_t)sizeof(uint64_t)) return rt_ring_record_status(RT_RING_CLOSED);
        return rt_ring_put_arena(r, box, wait);
    }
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
    memset(s->data, 0, RT_RING_SLOT_BYTES);
    if (size) memcpy(s->data, box, (size_t)size);
    rt_ring_st64_rel(&r->head, h + 1);
    rt_wake_ring_produce(r);
    rt_wake_scan_current();
    rt_free(box);
    return rt_ring_record_status(RT_RING_OK);
}

void* lxllib_ring_get(void* rp, int64_t wait) {
    rt_cell_ring* r = (rt_cell_ring*)rp;
    if (!r) return rt_ring_get_error(RT_RING_CLOSED);
    if (r->arena) return rt_ring_get_arena(r, wait);
    uint64_t t = rt_ring_ld64_rlx(&r->tail);
    uint64_t chead = r->chead;
    uint32_t burst = 0;
    for (;;) {
        uint32_t own = rt_ring_ld32_acq(&r->rx_closed);
        if (own) return rt_ring_get_error(RT_RING_CLOSED);
        if (t == chead) {
            chead = rt_ring_ld64_acq(&r->head);
            r->chead = chead;
        }
        if (t != chead) {                                /* drain queued values even after close */
            struct rt_cell_ring_slot* s = &r->slots[t & r->mask];
            void* box = rt_alloc(RT_RING_SLOT_BYTES);
            memcpy(box, s->data, RT_RING_SLOT_BYTES);
            rt_ring_st64_rel(&r->tail, t + 1);
            rt_wake_ring_consume(r);
            rt_wake_scan_current();
            rt_ring_record_status(RT_RING_OK);
            return box;
        }
        uint32_t tx = rt_ring_ld32_acq(&r->tx_closed);
        if (tx) {
            /* Seen closed: reload head (ordered by the close's release) to drain
               anything queued before the close, then report closed/peer fault. */
            chead = rt_ring_ld64_acq(&r->head);
            r->chead = chead;
            if (t != chead) continue;
            return rt_ring_get_error(tx == 2 ? RT_RING_PEER_FAULT : RT_RING_CLOSED);
        }
        if (!wait) return rt_ring_get_error(RT_RING_FULL_EMPTY);
        int c = rt_wake_ring_wait(r, 0, &burst);
        if (c) return rt_ring_get_error(c);
    }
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
    rt_wake_scan_current();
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
