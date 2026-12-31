/* Cross-Cell wakeups: one internal eventfd per Cell, in that Cell's epoll set
   (design/cells.md 8.3-8.5 and 11.3/11.5). Included in native/rt.c in the
   cell build only, after cell_ring.inc (for rt_cell_ring and the ring helper
   prototypes) and before cell_worker.inc (which uses the join/cancel hooks).

   The eventfd is a process-wide doorbell for a Cell, not a file descriptor the
   program owns. Its number is published in a key-0 table indexed by Cell id.
   Every access that can write or close it holds the slot's lock across the
   syscall: a waker can never write a descriptor that its Cell has closed and
   the kernel reused for something else. A slot is OPEN only after the eventfd
   has been added to the Cell's epoll set, so an early wakeup is never lost in
   registration; a nonzero eventfd counter stays readable until drained.

   Ring waits (cell_ring.inc) and joins register a record on the waiting task's
   stack in the Cell's rwaits/jwaits lists. While the Cell is awake, its
   scheduler scans those lists (rt_next every 64 switches and before a blocking
   wait), so a same-Cell peer and a local cancellation wake the task directly.
   Just before the Cell sleeps, rt_wake_pre_sleep sets need_wakeup/need_space on
   every still-blocked ring, fences, rechecks every ring, and only then enters
   epoll_wait/io_uring_enter. A remote producer/consumer stores the ring change
   with release ordering, fences (or relies on this Cell's membarrier), tests
   the flag, and writes the waiter Cell's eventfd. That closes the store-buffer
   race without a fence on the hot path where membarrier(PRIVATE_EXPEDITED) is
   available; where it is not, the publisher executes a seq-cst fence before the
   flag test. All ring fields read in the handshake are atomic.

   If epoll or eventfd creation fails, the self slot is FAILED and the old
   bounded polling fallback (rt_ring_wait_step, 1 ms/10 ms) remains in use. */

#ifndef RT_CELL_WAKE_INC
#define RT_CELL_WAKE_INC

#ifndef RT_CELL_TAG
#define RT_CELL_TAG (~(uint64_t)2)
#endif

#define RT_WAKE_CELLS 32u

enum {
    RT_WAKE_FREE = 0,
    RT_WAKE_OPEN = 1,
    RT_WAKE_FAILED = 2,
    RT_WAKE_GONE = 3
};

typedef struct rt_wake_slot {
    /* line 0: slot lifetime and this Cell's waiting mode */
    uint32_t lock;
    uint32_t state;
    int32_t efd;
    uint32_t waiting_receiver;      /* 1: multi-wait poll spin watches wake_seq */
    uint32_t pad[12];
    /* line 1: per-Cell multi-wait doorbell.  Wakers bump wake_seq (release)
       only when the waiter is spinning on this line; the waiting Cell never
       writes it, and waiting_receiver is on the other line. */
    uint64_t wake_seq;
    char door_pad[56];
} __attribute__((aligned(64))) rt_wake_slot;

static rt_wake_slot rt_wake_slots[RT_WAKE_CELLS];
_Static_assert(sizeof(rt_wake_slot) == 128, "wake slot has two cache lines");
_Static_assert(__builtin_offsetof(rt_wake_slot, wake_seq) == 64, "doorbell on its own line");
_Static_assert(__builtin_offsetof(rt_wake_slot, waiting_receiver) / 64 == 0, "waiting mode off doorbell line");

/* ---- membarrier(PRIVATE_EXPEDITED): the asymmetric fence of design 8.3 */

enum { RT_WAKE_S_MEMBARRIER = 324 };
static uint32_t rt_wake_membar_state;   /* 0 unknown, 1 available, 2 fallback */

static void rt_wake_membar_init(void) {
    if (__atomic_load_n(&rt_wake_membar_state, __ATOMIC_ACQUIRE)) return;
    uint32_t st = 2;
    i64 q = sys6(RT_WAKE_S_MEMBARRIER, 0, 0, 0, 0, 0, 0);        /* QUERY */
    if (q > 0 && (q & 8)) {                                      /* PRIVATE_EXPEDITED */
        i64 r = sys6(RT_WAKE_S_MEMBARRIER, 16, 0, 0, 0, 0, 0);   /* REGISTER_PRIVATE_EXPEDITED */
        if (r == 0) {
            i64 t = sys6(RT_WAKE_S_MEMBARRIER, 8, 0, 0, 0, 0, 0);
            if (t == 0) st = 1;
        }
    }
    __atomic_store_n(&rt_wake_membar_state, st, __ATOMIC_RELEASE);
}

static inline int rt_wake_prod_fence_needed(void) {
    return __atomic_load_n(&rt_wake_membar_state, __ATOMIC_ACQUIRE) != 1;
}

static inline void rt_wake_membar_call(void) {
    for (;;) {
        i64 r = sys6(RT_WAKE_S_MEMBARRIER, 8, 0, 0, 0, 0, 0);
        if (r == 0) return;
        if (r == -4) continue;                                   /* EINTR */
        /* A registered PRIVATE_EXPEDITED call should not fail. If it ever
           does, stop relying on it; publishers take the seq-cst fence path. */
        __atomic_store_n(&rt_wake_membar_state, 2u, __ATOMIC_RELEASE);
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        return;
    }
}

/* ---- locked key-0 slot lifetime (never write a closed/reused fd) */

static inline void rt_wake_raw_lock(rt_wake_slot* s) {
    while (__atomic_exchange_n(&s->lock, 1u, __ATOMIC_ACQUIRE)) {
        while (__atomic_load_n(&s->lock, __ATOMIC_RELAXED)) __asm__ volatile ("pause");
    }
}

static inline void rt_wake_slot_lock(rt_wake_slot* s) {
    rt_cell_crit_add_self(1);
    rt_wake_raw_lock(s);
}

static inline void rt_wake_slot_unlock(rt_wake_slot* s) {
    __atomic_store_n(&s->lock, 0u, __ATOMIC_RELEASE);
    rt_cell_crit_add_self(-1);
}

/* Terminal publication runs after rt_cell_leave: no GS-relative access. */
static void rt_wake_raw_cell(uint32_t id) {
    if (id >= RT_WAKE_CELLS) return;
    rt_wake_slot* s = &rt_wake_slots[id];
    rt_wake_raw_lock(s);
    if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) == RT_WAKE_OPEN) {
        if (__atomic_load_n(&s->waiting_receiver, __ATOMIC_ACQUIRE)) {
            __atomic_add_fetch(&s->wake_seq, 1u, __ATOMIC_RELEASE);
        } else {
            int fd = __atomic_load_n(&s->efd, __ATOMIC_RELAXED);
            if (fd >= 0) {
                uint64_t one = 1;
                for (;;) {
                    i64 r = SYS(S_WRITE, fd, &one, 8);
                    if (r == -4) continue;                       /* EINTR */
                    break;
                }
            }
        }
    }
    __atomic_store_n(&s->lock, 0u, __ATOMIC_RELEASE);
}

static void rt_wake_cell(uint32_t id) {
    rt_cell_crit_add_self(1);
    rt_wake_raw_cell(id);
    rt_cell_crit_add_self(-1);
}

static void rt_wake_cell_other(uint32_t id) {
    if (id != (uint32_t)RTC()->id) rt_wake_cell(id);
}

/* ---- the running Cell's own eventfd */

static int rt_wake_self_fd(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return -1;
    rt_wake_slot* s = &rt_wake_slots[id];
    if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) != RT_WAKE_OPEN) return -1;
    return __atomic_load_n(&s->efd, __ATOMIC_RELAXED);
}

static bool rt_wake_self_active(void) {
    return rt_wake_self_fd() >= 0;
}

static int rt_wake_init_self(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return 0;
    rt_wake_slot* s = &rt_wake_slots[id];
    uint32_t st = __atomic_load_n(&s->state, __ATOMIC_ACQUIRE);
    if (st == RT_WAKE_OPEN) return 1;
    if (st == RT_WAKE_FAILED) return 0;
    if (rt_epfd < 0) {
        if (rt_fd_room(0) < 0) goto fail;
    }
    i64 fd = SYS(S_EVENTFD2, 0, K_O_NONBLOCK | K_O_CLOEXEC, 0);
    if (fd < 0) goto fail;
    fd = rt_fd_high(fd);
    if (fd < 0) goto fail;
    struct k_epoll_event ev = {K_EPOLLIN | K_EPOLLET, RT_CELL_TAG};
    if (SYS4(S_EPOLL_CTL, rt_epfd, 1, fd, &ev) < 0) {
        SYS(S_CLOSE, fd, 0, 0);
        goto fail;
    }
    rt_wake_slot_lock(s);
    st = __atomic_load_n(&s->state, __ATOMIC_ACQUIRE);
    if (st == RT_WAKE_OPEN) {
        rt_wake_slot_unlock(s);
        SYS(S_CLOSE, fd, 0, 0);
        return 1;
    }
    __atomic_store_n(&s->efd, (int32_t)fd, __ATOMIC_RELAXED);
    __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELAXED);
    __atomic_store_n(&s->wake_seq, 0ull, __ATOMIC_RELAXED);
    __atomic_store_n(&s->state, RT_WAKE_OPEN, __ATOMIC_RELEASE);
    rt_wake_slot_unlock(s);
    return 1;

fail:
    rt_wake_slot_lock(s);
    __atomic_store_n(&s->efd, -1, __ATOMIC_RELAXED);
    __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELAXED);
    __atomic_store_n(&s->state, RT_WAKE_FAILED, __ATOMIC_RELEASE);
    rt_wake_slot_unlock(s);
    return 0;
}

static void rt_wake_ensure_self(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return;
    uint32_t st = __atomic_load_n(&rt_wake_slots[id].state, __ATOMIC_ACQUIRE);
    if (st == RT_WAKE_OPEN || st == RT_WAKE_FAILED) return;
    (void)rt_wake_init_self();
}

/* On a worker Cell's reclamation. Closing under the slot lock means a waker
   either wrote before the close or sees GONE and does nothing. */
static void rt_wake_close_self(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return;
    rt_wake_slot* s = &rt_wake_slots[id];
    rt_wake_slot_lock(s);
    uint32_t st = __atomic_load_n(&s->state, __ATOMIC_ACQUIRE);
    if (st == RT_WAKE_OPEN) {
        int fd = __atomic_load_n(&s->efd, __ATOMIC_RELAXED);
        __atomic_store_n(&s->efd, -1, __ATOMIC_RELAXED);
        __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELAXED);
        __atomic_store_n(&s->state, RT_WAKE_GONE, __ATOMIC_RELEASE);
        if (fd >= 0) SYS(S_CLOSE, fd, 0, 0);
    } else {
        /* FREE or FAILED: leave the slot reusable by the next Cell with this id. */
        __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELAXED);
        __atomic_store_n(&s->state, RT_WAKE_FREE, __ATOMIC_RELEASE);
    }
    rt_wake_slot_unlock(s);
}

/* Child of fork: the descriptor belongs to the old process's event flow. */
static void rt_wake_after_fork_reset(void) {
    unsigned id = RTC()->id;
    if (id < RT_WAKE_CELLS) {
        rt_wake_slot* s = &rt_wake_slots[id];
        rt_wake_slot_lock(s);
        if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) == RT_WAKE_OPEN) {
            int fd = __atomic_load_n(&s->efd, __ATOMIC_RELAXED);
            __atomic_store_n(&s->efd, -1, __ATOMIC_RELAXED);
            if (fd >= 0) SYS(S_CLOSE, fd, 0, 0);
        }
        __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELAXED);
        __atomic_store_n(&s->wake_seq, 0ull, __ATOMIC_RELAXED);
        __atomic_store_n(&s->state, RT_WAKE_FREE, __ATOMIC_RELEASE);
        rt_wake_slot_unlock(s);
    }
    __atomic_store_n(&rt_wake_membar_state, 0u, __ATOMIC_RELEASE);
    rt_wake_membar_init();
}

/* ---- per-Cell wait records (on the waiting task's stack) */

typedef struct rt_rwait {
    struct rt_rwait* next;
    rt_cell_ring* ring;
    rt_task* task;
    uint8_t dir;                    /* 0: recv (need_wakeup), 1: send (need_space) */
} rt_rwait;

typedef struct rt_jwait {
    struct rt_jwait* next;
    uint32_t* state;
    uint32_t terminal;
    rt_task* task;
} rt_jwait;

static bool rt_wake_has_waits(void) {
    rt_cell* c = RTC()->self;
    return c && (c->rwaits != 0 || c->jwaits != 0);
}

/* A remote publisher may read/write the ring only with atomics; mask is fixed
   at creation. dir 0 (recv): data available or either closed; dir 1 (send):
   room or closed. Kept inline: the polling loop checks this every iteration. */
static inline __attribute__((always_inline)) int
rt_wake_ring_cond(rt_cell_ring* r, uint8_t dir) {
    if (dir == 0) {
        if (rt_ring_ld32_acq(&r->rx_closed)) return 1;
        if (rt_ring_ld32_acq(&r->tx_closed)) return 1;
        uint64_t t = rt_ring_ld64_acq(&r->tail);
        uint64_t h = rt_ring_ld64_acq(&r->head);
        return t != h;
    }
    if (rt_ring_ld32_acq(&r->tx_closed) || rt_ring_ld32_acq(&r->rx_closed)) return 1;
    uint64_t h = rt_ring_ld64_acq(&r->head);
    uint64_t t = rt_ring_ld64_acq(&r->tail);
    return h - t <= r->mask;
}

static void rt_wake_clear_ring_flag(rt_cell_ring* r, int dir) {
    uint32_t* f = dir ? &r->need_space : &r->need_wakeup;
    if (rt_ring_ld32_rlx(f)) rt_ring_xchg32(f, 0);
}

static void rt_wake_clear_flags(void) {
    rt_cell* c = RTC()->self;
    if (!c) return;
    for (struct rt_rwait* w = c->rwaits; w; w = w->next)
        rt_wake_clear_ring_flag(w->ring, w->dir);
}

/* Wake every same-Cell task whose ring/join condition has become true. Safe
   only on the Cell's own thread (the records live on its tasks' stacks). */
static void rt_wake_scan_current(void) {
    rt_cell* c = RTC()->self;
    if (!c) return;
    for (struct rt_rwait* w = c->rwaits; w; w = w->next)
        if (w->task && w->task->state == RT_PARKED && rt_wake_ring_cond(w->ring, w->dir))
            rt_wake(w->task);
    for (struct rt_jwait* j = c->jwaits; j; j = j->next)
        if (j->task && j->task->state == RT_PARKED &&
            __atomic_load_n(j->state, __ATOMIC_ACQUIRE) >= j->terminal)
            rt_wake(j->task);
}

/* Called by the Cell's scheduler immediately before it sleeps. Registers the
   need flags before the recheck; returns 1 if a task was woken and the loop
   must not sleep (the flags are cleared again: the Cell is awake). */
static int rt_wake_pre_sleep(void) {
    rt_cell* c = RTC()->self;
    int any = 0;
    for (struct rt_rwait* w = c->rwaits; w; w = w->next)
        if (w->task && w->task->state == RT_PARKED && rt_wake_ring_cond(w->ring, w->dir)) {
            rt_wake(w->task);
            any = 1;
        }
    for (struct rt_jwait* j = c->jwaits; j; j = j->next)
        if (j->task && j->task->state == RT_PARKED &&
            __atomic_load_n(j->state, __ATOMIC_ACQUIRE) >= j->terminal) {
            rt_wake(j->task);
            any = 1;
        }
    if (any) {
        rt_wake_clear_flags();
        return 1;
    }
    int armed = 0;
    for (struct rt_rwait* w = c->rwaits; w; w = w->next) {
        if (!w->task || w->task->state != RT_PARKED) continue;
        if (w->dir) __atomic_store_n(&w->ring->need_space, 1u, __ATOMIC_RELEASE);
        else __atomic_store_n(&w->ring->need_wakeup, 1u, __ATOMIC_RELEASE);
        armed = 1;
    }
    if (!armed) return 0;
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    if (__atomic_load_n(&rt_wake_membar_state, __ATOMIC_ACQUIRE) == 1)
        rt_wake_membar_call();
    for (struct rt_rwait* w = c->rwaits; w; w = w->next)
        if (w->task && w->task->state == RT_PARKED && rt_wake_ring_cond(w->ring, w->dir)) {
            rt_wake(w->task);
            any = 1;
        }
    if (any) {
        rt_wake_clear_flags();
        return 1;
    }
    return 0;
}

static void rt_wake_drain_self(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return;
    rt_wake_slot* s = &rt_wake_slots[id];
    rt_wake_slot_lock(s);
    if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) == RT_WAKE_OPEN) {
        int fd = __atomic_load_n(&s->efd, __ATOMIC_RELAXED);
        if (fd >= 0) {
            uint64_t v;
            for (;;) {
                i64 r = SYS(S_READ, fd, &v, 8);
                if (r == -4) continue;                           /* EINTR */
                break;
            }
        }
    }
    rt_wake_slot_unlock(s);
}

/* The Cell's epoll event for RT_CELL_TAG: drain the doorbell, clear the
   sleep flags (the Cell is awake again), and wake ready waiters. */
static void rt_wake_on_event(void) {
    rt_wake_drain_self();
    rt_wake_clear_flags();
    rt_wake_scan_current();
}

static void rt_wake_after_block(void) {
    rt_wake_clear_flags();
    rt_wake_scan_current();
}

/* ---- ring publication side (after the head/tail/closed store-release) */

static void rt_wake_ring_flag_slow(uint32_t* flag, uint32_t* owner) {
    if (!rt_ring_xchg32(flag, 0)) return;
    uint32_t ow = rt_ring_ld32_acq(owner);
    if (ow < RT_RING_MAX_CELLS) rt_wake_cell_other(ow);
}

static inline void rt_wake_ring_flag(uint32_t* flag, uint32_t* owner) {
    /* Keep the publisher's store before this flag load for the compiler; the
       seq-cst fence is the hardware half when membarrier is unavailable and
       must precede the load so a missed flag cannot leave the store buffered.
       The common case is an unarmed waiter: one flag load, no call. */
    __atomic_signal_fence(__ATOMIC_SEQ_CST);
    if (rt_wake_prod_fence_needed()) __atomic_thread_fence(__ATOMIC_SEQ_CST);
    if (!rt_ring_ld32_acq(flag)) return;
    rt_wake_ring_flag_slow(flag, owner);
}

static void rt_wake_ring_produce(rt_cell_ring* r) {
    rt_wake_ring_flag(&r->need_wakeup, &r->rx_owner);
}

static void rt_wake_ring_consume(rt_cell_ring* r) {
    rt_wake_ring_flag(&r->need_space, &r->tx_owner);
}

/* ---- blocking ring wait */

/* One hardware wait slice: arm the watched index line, recheck readiness after
   arming, then sleep in C0 until a store, interrupt, or slice timeout.  Out of
   line so the PAUSE fast path and the LXL_MWAIT=0 fallback keep the baseline
   code shape; returns 1 ready, 2 cancelled/expired, 0 keep spinning. */
static int rt_wake_ring_hw_slice(rt_cell_ring* r, uint8_t d, int64_t win)
    __attribute__((noinline));
static int rt_wake_ring_hw_slice(rt_cell_ring* r, uint8_t d, int64_t win) {
    const void* watch = d == 0 ? (const void*)&r->head : (const void*)&r->tail;
    int64_t slice_ns = win < RT_MWAIT_SLICE_NS ? win : RT_MWAIT_SLICE_NS;
    rt_monitor_arm(watch);
    if (rt_wake_ring_cond(r, d)) return 1;
    rt_monitor_wait_c0(rt_mwait_slice_cycles(slice_ns));
    if (rt_wake_ring_cond(r, d)) return 1;
    if (rt_ring_cancel_status()) return 2;
    return 0;
}

/* A Cell with no other runnable task, I/O, jobs or in-flight io_uring op can wait on the
   peer's index directly before parking. The caller has already found the ring
   empty/full; the watched word is the producer index (recv) or consumer index
   (send) on its own cache line, so no local ring bookkeeping can trip the
   monitor.  A short PAUSE burst preserves prompt-reply latency; a longer wait
   takes an out-of-line hardware C0 slice.  Without hardware waits (or with
   LXL_MWAIT=0) it runs the baseline PAUSE loop only. */
static inline __attribute__((always_inline)) int
rt_wake_ring_spin_try(rt_cell_ring* r, int dir) {
    rt_cell* cell = RTC()->self;
    if (!cell || rt_rq_head || rt_nio || rt_nsig || rt_njobs || rt_ur_inflight > 0) return 0;
    int64_t win = rt_spin_effective_ns();
    if (win <= 0) return 0;
    int64_t end = 0;
    /* Timers or a task deadline need the clock before the first spin round;
       the common ping-pong/stream path has neither and reads it only if the
       first 32 iterations do not see the peer index change (avoiding two vDSO
       calls per round trip). */
    if (rt_nheap || rt_cur->deadline != RT_NEVER) {
        int64_t now = rt_mono();
        if (rt_nheap) {
            int64_t rem = rt_heap[0]->wake_at - now;
            if (rem <= 0) return 0;
            if (rem < win) win = rem;
        }
        int64_t dl = rt_cur->deadline;
        if (dl != RT_NEVER) {
            int64_t rem = dl - now;
            if (rem <= 0) return 0;
            if (rem < win) win = rem;
        }
        end = now + win;
    }
    uint8_t d = (uint8_t)(dir ? 1 : 0);
    uint64_t fixed = d == 0 ? rt_ring_ld64_rlx(&r->tail) : rt_ring_ld64_rlx(&r->head);
    uint64_t mask = r->mask;
    for (;;) {
        /* Short PAUSE burst preserves the latency of prompt peer replies; a
           longer wait then sleeps in C0 on the watched index line. */
        for (uint32_t k = 32u; k != 0; k--) {
            if (d == 0) {
                if (rt_ring_ld64_acq(&r->head) != fixed) return 1;
            } else {
                if (fixed - rt_ring_ld64_acq(&r->tail) <= mask) return 1;
            }
            __builtin_ia32_pause();
        }
        if (rt_wake_ring_cond(r, d)) return 1;
        if (rt_ring_cancel_status()) return 0;
        int64_t now = rt_mono();
        if (!end) end = now + win;
        else if (now >= end) return 0;
        if (!rt_mwait_kind) continue;
        int hw = rt_wake_ring_hw_slice(r, d, win);
        if (hw == 1) return 1;
        if (hw == 2) return 0;
    }
}

static int rt_wake_ring_wait_park(rt_cell_ring* r, int dir, uint32_t* burst)
    __attribute__((noinline));
static int rt_wake_ring_wait_park(rt_cell_ring* r, int dir, uint32_t* burst) {
    rt_wake_ensure_self();
    if (!rt_wake_self_active()) return rt_ring_wait_step(burst);
    int c = rt_ring_cancel_status();
    if (c) return c;
    rt_cell* cell = RTC()->self;
    if (!cell) return rt_ring_wait_step(burst);
    rt_rwait w;
    w.next = cell->rwaits;
    w.ring = r;
    w.task = rt_cur;
    w.dir = (uint8_t)(dir ? 1 : 0);
    cell->rwaits = &w;
    int why = rt_park_until(true, rt_cur->deadline, "ring wait");
    rt_wake_clear_ring_flag(r, w.dir);
    struct rt_rwait** pp = &cell->rwaits;
    while (*pp && *pp != &w) pp = &(*pp)->next;
    if (*pp == &w) *pp = w.next;
    rt_wake_clear_flags();
    /* The scheduler may already have delivered the first cancellation. Do not
       turn it into a second cancellation point before the caller sees it. */
    if (why == RT_WCANCEL) return RT_RING_CANCELLED;
    if (why == RT_WTIMEOUT) return RT_RING_TIMEOUT;
    return rt_ring_cancel_status();
}

static int rt_wake_ring_wait(rt_cell_ring* r, int dir, uint32_t* burst) {
    if (rt_wake_ring_cond(r, (uint8_t)(dir ? 1 : 0))) return RT_RING_OK;
    int c = rt_ring_cancel_status();
    if (c) return c;
    if (rt_wake_ring_spin_try(r, dir)) return RT_RING_OK;
    return rt_wake_ring_wait_park(r, dir, burst);
}

/* ---- rt_poll hardware-wait spin: single ring watch vs multi-wait doorbell ---- */

/* Choose the cache line monitored by rt_poll's reactor spin.  A single parked
   ring wait watches that ring's producer/consumer index directly.  Two or
   more waits (or a join plus a ring wait) watch the Cell's doorbell wake_seq;
   remote wakers bump it instead of writing the eventfd while the Cell is
   spinning.  Returns 0 when there is nothing to monitor. */
static void* rt_wake_poll_spin_begin(void) {
    rt_cell* c = RTC()->self;
    if (!c) return 0;
    struct rt_rwait* w = c->rwaits;
    if (w && !w->next && !c->jwaits && w->task && w->task->state == RT_PARKED) {
        rt_cell_ring* r = w->ring;
        return w->dir ? (void*)&r->tail : (void*)&r->head;
    }
    if (!w && !c->jwaits) return 0;
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return 0;
    rt_wake_slot* s = &rt_wake_slots[id];
    if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) != RT_WAKE_OPEN) return 0;
    __atomic_store_n(&s->waiting_receiver, 1u, __ATOMIC_RELEASE);
    return (void*)&s->wake_seq;
}

/* Called before each monitor arm when the watch is the multi-wait doorbell:
   arm every ring sleep flag so a producer/consumer signals via wake_seq, then
   fence (membarrier where registered) before arming and rechecking.  Single
   ring watches need no flag handshake because the watched index itself is the
   producer/consumer store. */
static void* rt_wake_poll_spin_prepare(void) {
    rt_cell* c = RTC()->self;
    if (!c) return 0;
    struct rt_rwait* w = c->rwaits;
    if (w && !w->next && !c->jwaits && w->task && w->task->state == RT_PARKED) {
        rt_cell_ring* r = w->ring;
        return w->dir ? (void*)&r->tail : (void*)&r->head;
    }
    if (!w && !c->jwaits) return 0;
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return 0;
    int rearmed = 0;
    for (; w; w = w->next) {
        if (!w->task || w->task->state != RT_PARKED) continue;
        uint32_t* f = w->dir ? &w->ring->need_space : &w->ring->need_wakeup;
        if (!rt_ring_ld32_rlx(f)) {
            __atomic_store_n(f, 1u, __ATOMIC_RELEASE);
            rearmed = 1;
        }
    }
    if (rearmed) {
        __atomic_thread_fence(__ATOMIC_SEQ_CST);
        if (__atomic_load_n(&rt_wake_membar_state, __ATOMIC_ACQUIRE) == 1)
            rt_wake_membar_call();
    }
    rt_wake_slot* s = &rt_wake_slots[id];
    if (__atomic_load_n(&s->state, __ATOMIC_ACQUIRE) != RT_WAKE_OPEN) return 0;
    return (void*)&s->wake_seq;
}

/* Leave spin mode before rt_poll proceeds to the sleep handshake: any waker
   after this store writes the eventfd instead of bumping wake_seq. */
static void rt_wake_poll_spin_end(void) {
    unsigned id = RTC()->id;
    if (id >= RT_WAKE_CELLS) return;
    rt_wake_slot* s = &rt_wake_slots[id];
    if (__atomic_load_n(&s->waiting_receiver, __ATOMIC_ACQUIRE))
        __atomic_store_n(&s->waiting_receiver, 0u, __ATOMIC_RELEASE);
}

#endif /* RT_CELL_WAKE_INC */
