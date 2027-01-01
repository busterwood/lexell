# MPK Cells: several reactors in one process, fenced by protection keys

Status: design record, 2026-12-20 (milestone M1 of the `feat/mpk-cells`
branch, from main at 4b5bd7e6). **Sections 17–18 describe the implemented
native subset and its validation.** Sections 1–16 describe the target design;
sections 2 and 4.3 include the original development measurements. This note
narrows the "no threads" decision of [concurrency.md](concurrency.md) section
0 for the third time, after the helper pool and [parallel.md](parallel.md)'s
`par.map` pool.

**Update 2026-12-21:** `par.map`, `compiler/kernel.lxl` and the runtime par
pool have been retired. Statements below about `par.map` running as a loop in
cell builds, and pre-retirement source line numbers/offsets, describe the
historical state; current user documentation is
[docs/lang/cells.md](../docs/lang/cells.md) and
[docs/lang/concurrency.md](../docs/lang/concurrency.md).

A **Cell** is one OS thread running its own reactor (scopes, futures,
promises, `Shared.with`, timers, its own io_uring or epoll set) over its own
private, non-atomic heap. A process has 1 to 32 Cells; Cell 0 is the program's
main thread. Cells share no private memory: they talk over typed
single-producer, single-consumer rings (`cell.Tx[T]`, `cell.Rx[T]`) and hand
large buffers over through an Exchange Arena. Each Cell's memory carries its
own x86 protection key (MPK), and its thread may touch only its own key and
key 0, so a stray cross-Cell access is a `SIGSEGV` with `SEGV_PKUERR` that ends
that one Cell, not the process.

## 0. Decisions

2026-12-20:

- **A Cell is a process without the PID.** Its tasks, timers, sockets, files
  and heap are its own. A program reaches several cores with Cells inside one
  process (shared address space, rings, an arena for large data) or with
  `task.workers` processes, as before. Cells and `task.workers` do not mix:
  `fork` is refused once a Cell exists (exit 15).
- **Full 64-bit pointers, no reserved register, no SSA.** The five callee-saved
  locals of x64gen (`LOCAL_REGS`, x64gen.lxl:45: rbx, r12-r15) stay locals. A
  coroutine never leaves its Cell, so `rt_ctx_swap` (rt.c:3452) is unchanged.
  This record does not cage pointers (the paused `lexell-cells` branch's 32-bit
  caged design is rejected here).
- **The per-Cell runtime state (`rt_cell`, "CellCtx") is reached through the
  `%gs` segment base, not `%fs`.** This deviates from the request's literal
  "`%fs` TLS" on purpose: in a dynamically linked program libc owns `%fs` (its
  thread control block, errno, its TLS; 5,037 `%fs` uses in this machine's
  `libc.so.6`), and the native runtime has no PT_TLS support at all
  (gen_rtx.py:185 refuses thread-local data). `%gs` is unused by glibc on
  x86-64 (0 uses in `libc.so.6`), works the same in static and dynamic
  programs, is set per thread with `arch_prctl(ARCH_SET_GS)`, and gcc reaches
  it with the `__seg_gs` address space at the same instruction count as an
  absolute address (section 3.2). Section 3.3 weighs the four options.
- **Zero single-thread tax by a second runtime build.** `native/rt.c` is
  compiled twice: as today, and with `-DRT_CELLS`. A program whose instances
  do not include `cell.spawn` links today's runtime and today's code
  generation, and its executable is byte-identical to the base compiler's
  (`cmp`), which is stronger than an equal instruction count. A program that
  spawns links `rtx_cells.lxl`, as a Windows program links `rtx_win.lxl`
  (x64gen.lxl:22, 402, 524-536). `lxlc --cells` forces the cell build on any
  program, for A/B measurement.
- **Inline allocation stays on in every Cell.** The only change cell mode makes
  to generated code: memInline's `mov edx, rt_mheap` (x64gen.lxl:13522, 13556)
  becomes `mov rdx, gs:[RT_CTX_SELF]`, a load in place of an immediate, the
  same instruction count; every offset after it (`RT_HP_*`, x64gen.lxl:56-61)
  stays.
- **Keys.** The cell build allocates every protection key it can (at most 15)
  in `rt_init`, before anything is allocated. Cell `c` uses key
  `keys[c mod K]`, so Cell 0's heap is keyed from its first block and nothing
  is ever retagged; with K ≥ 2, Cells `c` and `c+1` never share a key. Without
  keys (no OSPKE, `pkey_alloc` fails, `LXL_CELL_KEYS=0`) Cells run the same
  without the fence, and `cell.isolation()` says so.
- **One serialized form for all three payload tiers.** Tier A (plain data of at
  most 64 bytes) is copied into the 64-byte slot; tier B (Exchange Arena
  handles) moves an 8-byte handle; tier C (private heap values) is written by
  generated glue into the slot when it fits in 64 bytes and into a key-0
  transit blob otherwise, consuming the sender's value, and rebuilt in the
  receiver's heap. Payloads in rings never point into a private heap, so a dead
  Cell's undelivered messages can be released by anyone without running
  Lexell code.
- **`send` is a built-in constraint, like `copy`.** `cell.spawn[A: send, R:
  send]`, `cell.channel[T: send]`. It is structural: borrows, `ptr`, `box fn`,
  `box I`, `rc`, `task.Shared` and any type with a `drop` method are not
  `send`; the cell library's own handles are. Use after send is ordinary move
  checking.
- **Mutable globals are refused where a Cell can reach them.** The function
  given to `cell.spawn` and everything it can reach may not read or write a
  `var` or `once` global (kernel.lxl's walk with another list of refusals),
  with par.map's exemptions (string literal blocks, hash's key globals).
- **Faults are contained per Cell.** A trap, panic, stack overflow, deadlock or
  `SIGSEGV` in a worker Cell unwinds that Cell's thread to its trampoline
  without running drop glue; the runtime then reclaims the Cell's memory, fds,
  rings and arena slots in bulk and gives the joiner `Err(CellFault...)`. A
  fault in Cell 0 is the process's fault, as today.
- **Structured, like tasks.** A `cell.Handle[R]` is owned. `h.join()` parks
  the calling task until the Cell ends; dropping an unjoined Handle cancels the
  Cell and waits for it. No Cell outlives its Handle, so none outlives `main`.
- **What a cell program gives up.** `par.map` runs as a loop (its pool is not
  in the cell build); signals belong to Cell 0; `task.workers`, `proc.fork`,
  `setenv` and `chdir` are refused after the first spawn; `rcstat`
  instrumentation is refused.
- **The C backend runs Cells as threads without keys.** `--c` keeps working:
  non-cell programs are unchanged; a cell program compiles rt.h with
  `LXL_CELLS`, making its per-Cell statics `_Thread_local`, and contains traps
  with a per-thread `longjmp`. No MPK, no private heaps (libc's malloc), no
  `SEGV_PKUERR` containment there.

## 1. A program

```lxl-frag
import "cell"

type Reply = value record { id: int; sum: int }
type Msg = value closed { Ping(int); Query { id: int; reply: cell.Tx[Reply] }; Stop }

fn serve(rx: cell.Rx[Msg]): int {
    var rx = rx
    var n = 0
    while true {
        match rx.recv() {                       // parks this task only; the Cell runs others
            Ok(m) {
                match m {
                    Msg.Ping(k) { n += k }
                    Msg.Query(id, reply) { var r = reply; r.send(Reply{id: id, sum: n}).unwrap() }
                    Msg.Stop { return n }
                }
            }
            Err(_) { return n }                  // the sender is gone (dropped, or its Cell faulted)
        }
    }
    return n
}

fn main() {
    let cell.Pipe{tx: tx, rx: rx} = cell.channel[Msg](64)
    let h = cell.spawn(serve, rx).unwrap()      // rx moves into Cell 1
    var tx = tx
    tx.send(Msg.Ping(41)).unwrap()
    let cell.Pipe{tx: rtx, rx: rrx} = cell.channel[Reply](1)
    tx.send(Msg.Query{id: 1, reply: rtx}).unwrap()
    var rrx = rrx
    println(rrx.recv().unwrap().sum)            // 41
    tx.send(Msg.Stop).unwrap()
    match h.join() {
        Ok(n) { println(n) }
        Err(f) { println("cell 1 failed: " + f.toStr()) }
    }
}
```

## 2. Machine facts (verified 2026-12-20)

The test was a throwaway C program (glibc and liburing, not checked in); its
output is quoted here. Machine: AMD Ryzen 7 8745HS (Zen 4, 16 hardware
threads), Linux 7.3.6, glibc 2.44, gcc 16.2.1.

| Fact | Result |
|---|---|
| `/proc/cpuinfo` flags | `pku`, `ospke`, `fsgsbase` on all 16 CPUs |
| `pkey_alloc(0, 0)` until it fails | 15 keys (1 to 15), then `ENOSPC` |
| PKRU of a new process | `0x00000000` (every key allowed) |
| PKRU inside a `SIGSEGV` handler | `0x55555554` (init value: key 0 only), whatever the thread had |
| PKRU after `sigreturn` | the interrupted thread's (`0x55555544` for a thread allowed key 1) |
| stray write into another key's page | `SIGSEGV`, `si_code` 4 (`SEGV_PKUERR`), `si_pkey` the page's key, `si_addr` exact; the byte is not written |
| resuming elsewhere | rewriting `uc_mcontext.gregs[REG_RIP]` and `[REG_RSP]` in the handler and returning continues there, with the thread's PKRU restored |
| `read(fd, foreign_key_buf)` / `write(fd, foreign_key_buf)` | `-1 EFAULT` both: the kernel's user copies honour the calling thread's PKRU |
| io_uring read with `IOSQE_ASYNC` (an io-wq worker does it) | into the submitter's own key: 4 bytes read; into another key: `-EFAULT`. io-wq workers carry the PKRU of the thread that created them (the ring's submitter) |
| `%gs` per thread beside glibc | `arch_prctl(ARCH_SET_GS)` in two pthreads; `mov %gs:8` reads each thread's own value before and after libc calls (snprintf, errno via `%fs`); `ARCH_GET_GS` and `rdgsbase` agree |
| `%gs` and `%fs` in `libc.so.6` (`objdump -d`) | 0 and 5,037 instructions |
| `membarrier` | `MEMBARRIER_CMD_PRIVATE_EXPEDITED` supported; about 880 TSC ticks per call with one thread |
| `WRPKRU` | about 33 TSC ticks each (1M calls, alternating values) |
| gcc `__seg_gs` (section 3.2) | `RTC->heap.cur_free[c]` compiles to `movq %gs:24(,%rdi,8), %rax`, the same instruction as `rt_mheap+24(,%rdi,8)` |

The offsets the handler needs: `si_code` 8, `si_addr` 16, `si_pkey` 32 in
`siginfo_t`; `REG_RSP` at 160 and `REG_RIP` at 168 in `ucontext_t`.

## 3. CellCtx: what it holds and how code reaches it

### 3.1 Two halves

Each Cell has a private half, `rt_cell`, mapped with the Cell's key, and a
public half, `rt_cellpub`, in a key-0 table that every thread can read.

```c
/* The private half: %gs:0 of the Cell's thread. Mapped by the Cell's own thread with its key. */
typedef struct rt_cell {
    rt_hp heap;                     /* offset 0: x64gen's RT_HP_OK/CUR/LIVE/FREE unchanged */
    struct rt_cell* self;           /* RT_CTX_SELF: generated code loads the heap's address here */
    struct rt_cellpub* pub;
    /* scheduler (rt.c:1717-1718, 3459-3465) */
    rt_task root; rt_task* cur; rt_task *rq_head, *rq_tail, *dead; rt_shared* with_top;
    char* stk_free; int nstk_free; int64_t ntasks;
    rt_dact* ds; int64_t dn, dcap;  /* drop actions (rt.c:840) */
    char** ctmp; int64_t nctmp, cctmp;
    char* stack_top; size_t stack_max;
    /* timers (rt.c:3566-3569) and the reactor (rt.c:3550-3559, 3676-3682) */
    rt_task** theap; int64_t nheap, cheap; uint64_t tseq; unsigned ticks;
    rt_fdw* fds; int64_t nfds; int epfd; int64_t nreg, nio, nsig, njobs, nring;
    int uring, ring; uint32_t *sqh, *sqt, *cqh, *cqt; uint32_t sqmask, sqn, cqmask, sqlocal;
    struct k_sqe* sqes; struct k_cqe* cqes; bool ur_epoll_armed; int64_t ur_inflight;
    int64_t spin_cur, spin_gaps[RT_SPIN_N]; int spin_ngap; int64_t idle_from;
    int64_t now_cached, wall_sec_cached, wall_sec_mono; uint32_t exp_skips;
    /* the helper pool of this Cell (rt.c:4548-4565, 3565) */
    int pool_lk, pool_seq, pool_idle, npool, pool_spinning, jqn, pool_asleep; bool pool_spins;
    rt_job *jq, *jq_tail, *jdone; rt_cc* ccs;
    /* cross-Cell waits: rings with a parked task, joins */
    struct rt_rwait* rwaits; struct rt_jwait* jwaits;
    /* LXL_CHECK, errno (static builds), the scratch of two-call protocols */
    int64_t live; int errno_v; char errbuf[32]; struct kstat st; char link[4097]; char cwd[4096];
    rt_chunk* hp_free[HP_FREE]; int hp_nfree;
    /* what bulk reclamation needs (11.3) */
    struct rt_region* regions; int64_t nregions, cregions;
    uint64_t* fdown; int64_t nfdown;  /* bitmap of the fds the runtime opened for this Cell */
    /* output */
    size_t olen, elen; int oerr; char ebuf[4096]; char obuf[1 << 16];
} rt_cell;

/* The public half: key 0, one per slot of rt_cellpub[RT_CELLS_MAX], 64-byte aligned. */
typedef struct rt_cellpub {
    uint32_t state;                 /* FREE, STARTING, RUNNING, FAULTING, ENDED, FAULTED (atomic) */
    uint32_t id, key, pkru;
    int32_t tid;                    /* the signal handler finds its Cell by gettid() */
    int efd;                        /* the Cell's eventfd: ring wakeups, joins, cancellation */
    rt_cell* ctx;                   /* the private half (only its own thread dereferences it) */
    uint64_t jb[8];                 /* the trampoline's saved registers and rsp: the unwind target */
    char *osstack, *altstack;       /* key 0; freed by whoever frees the slot */
    uint32_t cancel;                /* set by Handle drop (atomic) */
    uint32_t joiner;                /* the Cell waiting in join, or RT_NONE */
    uint32_t exited;                /* CLONE_CHILD_CLEARTID word (static builds) */
    uint32_t parent;                /* the Cell that spawned it */
    void* arg; void* result;        /* transit blobs (section 9) of A and R */
    int fault, code; uint64_t addr; int pkey;
    char msg[512], where[256];      /* the fault's text, copied in key 0 */
} rt_cellpub;
```

`rt_cellpub` is in the runtime's `.bss` (key 0, `RT_CELLS_MAX` = 32 entries,
about 1 KiB each). The signal handler runs with PKRU `0x55555554` (section 2),
so everything it reads must be key 0: the table and the Cell's altstack.

### 3.2 Access in the cell build

```c
#ifdef RT_CELLS
#define RTC ((__seg_gs rt_cell*)0)          /* the running Cell's private half */
#define RTG(x) (RTC->x)                     /* gs:offsetof(rt_cell, x): one instruction, as an absolute address */
#define RTP() (RTC->self)                   /* a plain pointer, for code that takes rt_hp* or rt_cell* */
#else
#define RTG(x) rt_##x                       /* the statics, exactly as today */
#endif
```

Each per-Cell static of section 5 is declared through one X-macro list: the
normal build expands it to today's statics (same names, same sections, same
bytes), the cell build to fields of `rt_cell`. Code that passes a heap pointer
(`malloc_h(&rt_mheap, ...)`, rt.c:597) gets `&RTP()->heap`, a load where the
normal build has an immediate. gcc 16 compiles the two forms to the same count
of instructions (section 2):

```
pop_static: movq rt_mheap+24(,%rdi,8), %rax ... addq $1, rt_mheap+16(%rip)
pop_gs:     movq %gs:24(,%rdi,8), %rax      ... addq $1, %gs:16
heap_static: movl $rt_mheap, %eax           heap_gs: movq %gs:1096, %rax
```

No relocation is involved (`%gs:24` is a plain displacement), so gen_rtx.py's
object reader (gen_rtx.py:184-197) needs no change for it.

**Setting it.** A Cell's thread calls `arch_prctl(ARCH_SET_GS, ctx)` once, in
its trampoline, before any runtime code that uses `RTG` runs; Cell 0 calls it
in the cell build's `rt_init`. The kernel keeps the base across context
switches and signal delivery. `WRGSBASE` would avoid the system call where the
kernel enables FSGSBASE (Linux 5.9 and later; `AT_HWCAP2` bit 1), but one
system call per thread start is not worth a second path; nothing reads the
base on a hot path.

**Helper threads.** A Cell's helper threads are created by the Cell's thread,
so they inherit its `%gs` base and PKRU (clone copies both). They never use
`RTG`: `rt_helper` (rt.c:4599) and the jobs it runs make system calls and C
calls only, as today, and receive the Cell's pool as an argument.

### 3.3 The options

| | (a) `%fs` via `arch_prctl` | (b) `%gs` (chosen) | (c) stack-range test like `rt_wme()` | (d) a slot in libc's TCB |
|---|---|---|---|---|
| static programs | works (no libc) | works | works | no libc: no TCB |
| dynamic programs | libc owns `%fs`: impossible | works: libc never uses `%gs` | works | glibc has no public free slot; `pthread_getspecific` is a call |
| cost per access | one segment-relative instruction | one segment-relative instruction | `mov rsp`, subtract a loaded base, compare, branch, then a load of the context (rt.c:322-328): about 5 instructions and a load, per entry point | a call, or private-ABI offsets |
| coroutine stacks | unaffected | unaffected | every stack of a Cell must lie in one reserved, aligned region; Cell 0's main stack is outside it | unaffected |
| inline allocation | load the base: `mov rdx, fs:[self]` | `mov rdx, gs:[self]` | 3 ALU instructions per site | not from generated code |

(a) would need two schemes, `%fs` in static programs and something else in
dynamic ones; (c) is what `par.map` pays (+0.1 to +2.0% instructions on programs
without par.map, parallel.md 6.2) and needs a stack reservation per Cell; (d)
does not exist in a static program. (b) is one scheme everywhere.

**How Cell 0 pays zero.** A program that never spawns links today's runtime
build and today's code: nothing reads `%gs`, nothing calls `arch_prctl`, the
executable is byte-identical. In a cell program Cell 0 is a Cell like the
others: its state is reached through `%gs` at the same instruction count, and
its heap carries a key from the first block.

## 4. Zero tax: two runtime builds, chosen per program

### 4.1 What decides

emit records the instances of `cell.spawn` it makes (an `ir.cellSpawns` map,
as it records `par.map`'s instances in `parMaps`, emit.lxl:2187, ir.lxl:255).
emit instantiates only what `main` can reach, so the map is empty for a
program that cannot spawn. After emit:

- **Empty, and no `--cells`:** nothing changes. x64gen links `rtx.lxl`'s
  sections and generates exactly today's code; cgen emits exactly today's C.
- **Not empty, or `--cells`:** a cell program. x64gen sets `g.cells`, takes its
  runtime sections, relocations and symbols from `rtx_cells.lxl` (the
  `rtSec*`/`rtRel*`/`rtSym*` accessors, x64gen.lxl:524-536, gain a third arm
  beside `g.win`), and memInline's base load changes (section 6). cgen writes
  `#define LXL_CELLS 1` before rt.h (section 13).

### 4.2 The second build

- `gen_rtx.py` runs gcc twice on `native/rt.c` with the same `CFLAGS`
  (gen_rtx.py:33), the second time with `-DRT_CELLS`, and writes `rtx.lxl` as
  now and `rtx_cells.lxl` beside it. Its first output must stay byte-identical
  when only cell code changed: an M2 gate diffs it.
- The cell build compiles out the par pool (rt.c:5759-6085) and every
  `rt_par_span` test folds to false; `par.map` runs its loop
  (`lxllib_par_run`'s `rt_npar < 0` branch, rt.c:6024).
- `rtx_cells.lxl` repeats sections that are the same in both builds (most of
  the runtime: strings, floats, decimal, libm). M2 stores it whole; storing
  shared sections once (by content hash) is an M4 item if the compiler's size
  or build time minds.

### 4.3 Measurement protocol

The baselines at 4b5bd7e6, `-O`, `LXL_HASH_SEED=1`, `instructions:u`: fib
8,236,406,884; array 7,212,027,168; strings 1,829,202,459; trees
1,250,925,748; the compiler's self-build 10,094,640,515. Re-measured here for
fib (8,236,406,737) and trees (1,250,925,637): runs of the same binary differ
by about 150 instructions (the environment's size), so "0%" means within that.

1. **Identity first.** Build `lexell/bench/{fib,array,strings,trees,alloc,
   lists,maps}.lxl` with `-O` by the base compiler (4b5bd7e6) and the new one;
   `cmp` each pair. Then every `fn main` program that `tools/same_output.sh`
   lists, built natively by both, `cmp` (the script compares `--emit-c` today;
   M2 adds a native mode). Any difference in a program without `cell.spawn` is
   a failure.
2. **Counts.** For each bench, 5 interleaved runs of each build:
   `LXL_HASH_SEED=1 flock ~/tpch/.bench.lock taskset -c 4-7 perf stat -x, -e
   instructions:u ./prog`. With identical binaries the counts agree to the
   noise above.
3. **Self-build.** Both compilers compile the same input, a frozen copy of the
   4b5bd7e6 compiler sources (`git worktree add /tmp/lxl-base 4b5bd7e6`):
   `LXL_HASH_SEED=1 flock ~/tpch/.bench.lock taskset -c 4-7 perf stat -e
   instructions:u $LXLC /tmp/lxl-base/lexell/compiler/main.lxl -o /tmp/sb`.
   This measures the compiler as a non-cell program (its own runtime, its own
   code); the new compiler's extra work for a program without Cells is one
   test of an empty map, so the budget is ±0.01%. The tree's own self-build
   (the new compiler compiling the new sources) is reported too; it grows with
   the source and is not a tax.
4. **Atomics.** `objdump -d` of fib shows 2 `lock` instructions today, both in
   the runtime's remote-free path (`heap_drain_remote` and the CAS of
   `free_h` inlined into `rt_free`, rt.c:628-631, 642), none in `rt_str_dup`
   or `rt_str_drop` (rt.c:1871-1872: strings have no counts). Checked with the
   function map (`LXL_NATIVE_MAP`); the other matches of `%gs`/`%fs` in
   `objdump -d` output are read-only data in the text segment. The count must
   stay 2 for fib, and 0 inside `rt_str_dup`/`rt_str_drop` in both builds.
5. **The cell build's own cost** (not a tax on non-cell programs, but
   reported): alloc, lists, trees, strings, maps and a task-heavy bench built
   with `--cells`, against the normal build: instructions and cycles, pinned,
   5 interleaved rounds. Budget: +1% instructions, +3% cycles.

## 5. Every mutable static of the runtime

From `nm` of `rt.o` built with gen_rtx.py's flags: 140 data and bss symbols
(function-local statics included; `math.c` has none). The table was built by
a throwaway script from the `nm` output that failed on any unclassified
symbol. Classes:

- **Cell**: a field of `rt_cell` in the cell build, reached with `RTG`.
- **Init**: written before the first spawn (by `rt_init`, or forced by the
  first spawn), read-only after.
- **C0**: reachable only from Cell 0. The cell walk (10.3) refuses the Lexell
  entry points that reach it from a worker Cell's function; the cell build's
  runtime traps (exit 15 as a `CellFault.Panicked`) when one is called on a
  worker Cell anyway.
- **RO**: never written.
- **Absent**: not compiled into the cell build.
- **Sync**: process-wide and synchronized. No existing static is Sync; the
  new shared state is listed after the table.

| Statics: rt.c line (rt.h line) | Class | Where it goes, and why |
|---|---|---|
| `rt_mheap` 291 | **Cell** | the heap: `rt_cell.heap` at offset 0 (x64gen's RT_HP_* unchanged); Cell 0's `rt_cell` is mapped with Cell 0's key in `rt_init`, so the cell build has no `rt_mheap` symbol |
| `hp_free` 302, `hp_nfree` 303 | **Cell** | the retired-chunk cache: a chunk is reused only by the Cell whose key it carries |
| `class_size` 243, `class_tab` 246 | **Init** | `heap_init`, called by the cell build's `rt_init` before anything allocates |
| `rt_heap_slow` 585 | **Init** | false after `rt_init`; only the par pool sets it again today (rt.c:6038), and the cell build has no pool |
| `rt_check` 586 (h 60), `rt_thp_adv` 361, `rt_argc` 699 (h 61), `rt_argv` 700 (h 62), `rt_at_random` 1076, `rt_vdso_cg` 964, `rt_n_libc` 49 | **Init** | `rt_init` (LXL_CHECK, LXL_THP, argv, AT_RANDOM, the vDSO); the dynamic linker fills `rt_n_libc` |
| `rt_environ` 701, `env_owned` 910 | **Init** | setenv/unsetenv only before the first spawn (exit 15 after; refused from a worker Cell's function by the cell walk); every `LXL_*` variable the runtime reads lazily is read by the cell build's `rt_init` instead |
| `k` 1078 (h 1353), `got` 1079 (h 1354), `cached` 1112, 1325 (h 1385, 1598) | **Init** | the hash key (`lxllib_hash_key`) and the SHA-NI/AES-NI probes: forced by the first spawn, as `rt_par_start` forces the key (rt.c:5985) |
| `rt_spin_ns` 3787, `rt_spin_adapt` 3788, `rt_trim_on` 3812, `rt_trim_delay` 3813, `trim_on` 3896 | **Init** | the loop's knobs from the environment (LXL_SPIN_US, LXL_TRIM, LXL_TRIM_MS; `trim_on` is local to `rt_poll`) |
| `rt_main_tid` 1722, `rt_loop_pid` 1723 (h 188) | **Init** | Cell 0's tid and the loop's pid; `fork` is refused once a Cell exists, so neither changes; worker tids are in `rt_cellpub` |
| `rt_errno_v` 50 | **Cell** | errno of a static build; a dynamic build uses libc's `__errno_location` (rt.c:51), which is per pthread, and Cell threads are pthreads there |
| `rt_live` 697 (h 59) | **Cell** | LXL_CHECK's count; a Cell that ends normally adds what it still holds to the new `rt_cells_leaked`; a faulted Cell's count is discarded with its heap (11.4) |
| `rt_obuf` 702 (h 63), `rt_olen` 703 (h 64), `rt_oerr` 714 (h 69) | **Cell** | the stdout buffer, flushed when full, when the Cell is about to sleep in `rt_poll`, at its end and at a fault |
| `ebuf` 727, `elen` 728 | **Cell** | the stderr message buffer: one `write(2)` per message, so two Cells' messages never mix |
| `rt_ds` 840 (h 107), `rt_dn` 841 (h 108), `rt_dcap` 841 (h 108) | **Cell** | drop actions, swapped per task by `rt_switch` (rt.c:3508) as today |
| `rt_ctmp` 2420 (h 819), `rt_nctmp` 2421 (h 820), `rt_cctmp` 2421 (h 820) | **Cell** | the C string copies of a call, swapped per task |
| `rt_cempty` 2433 (h 833), `rt_empty` 1852 (h 305) | **RO** | never written (`rt_cdata`'s empty buffer, the empty string's byte) |
| `errbuf` 3151, `lxl_st` 3261 (h 1182), `lxllib_link` 3297 (h 1233), `buf` 3407 (h 1962) | **Cell** | two-call protocols and returned buffers: `strerror`'s unknown-error text, `lxl_stat`/`lxl_stat_field`, `lxllib_readlink`/`_text`, `lxl_getcwd` |
| `rt_root` 1717 (h 180), `rt_cur` 1718 (h 181) | **Cell** | the root task (Cell 0: main's stack; a worker: a keyed coroutine stack) and the running task |
| `rt_stack_top` 1720 (h 185), `rt_stack_max` 1721 (h 186) | **Cell** | the root stack's bounds (`rt_segv`'s overflow test, `task.stackLeft`) |
| `alt` 1791 (h 253) | **C0** | Cell 0's alternate signal stack (key 0); each worker gets its own key-0 altstack, recorded in `rt_cellpub` |
| `rt_end_fn` 1823 (h 272), `rt_rc_report` 66, `done` 68, `rt_ended` 63 (h 67) | **C0** | the process's end: global drops, rcstat's report and its once flag, `rt_ended`; Cell 0 reaches them after every Handle is dropped, so no worker Cell is alive |
| `rt_now_cached` 3386 (h 1940), `rt_exp_skips` 3387 (h 1941), `rt_wall_sec_cached` 3388 (h 1942), `rt_wall_sec_mono` 3388 (h 1942) | **Cell** | clock caches (`rt_mono`, `lxllib_clock_coarse_sec`) |
| `rt_rq_head` 3459 (h 1983), `rt_rq_tail` 3459 (h 1983), `rt_dead` 3460 (h 1984), `rt_with_top` 3462 (h 1987), `rt_stk_free` 3463 (h 1988), `rt_nstk_free` 3464 (h 1989), `rt_ntasks` 3465 (h 1990) | **Cell** | the scheduler: run queue, finished task, the open `with`, stack free list, started tasks |
| `rt_fds` 3550 (h 2094), `rt_nfds` 3551 (h 2095), `rt_epfd` 3552 (h 2096), `rt_nreg` 3553 (h 2097), `rt_nio` 3557 (h 2101), `rt_nsig` 3558 (h 2102), `rt_njobs` 3559 (h 2103) | **Cell** | the reactor: the Cell's own epoll set and fd interest table (fd numbers are process-wide, interest is per Cell) |
| `rt_heap` 3566 (h 2108), `rt_nheap` 3567 (h 2109), `rt_cheap` 3567 (h 2109), `rt_tseq` 3568 (h 2110), `rt_ticks` 3569 (h 2111) | **Cell** | the timer heap |
| `rt_uring` 3676, `rt_ring` 3677, `rt_sqh` 3678, `rt_sqt` 3678, `rt_cqh` 3678, `rt_cqt` 3678, `rt_sqmask` 3679, `rt_sqn` 3679, `rt_cqmask` 3679, `rt_sqlocal` 3679, `rt_sqes` 3680, `rt_cqes` 3681, `rt_ur_epoll_armed` 3682 | **Cell** | io_uring: one ring per Cell, made on the Cell's own thread, so `SINGLE_ISSUER` and `DEFER_TASKRUN` (rt.c:3724) still hold |
| `rt_spin_cur` 3789, `rt_spin_gaps` 3792, `rt_spin_ngap` 3793, `rt_idle_from` 3814 | **Cell** | the adaptive polling window and the idle trim |
| `rt_pool_lk` 4548, `rt_pool_seq` 4549, `rt_jq` 4550 (h 2710), `rt_jq_tail` 4550 (h 2710), `rt_jdone` 4551 (h 2711), `rt_pool_idle` 4552 (h 2712), `rt_pool_efd` 4553 (h 2713), `rt_npool` 4554 (h 2714), `rt_pool_spins` 4563 (h 2723), `rt_pool_spinning` 4564 (h 2724), `rt_jqn` 4565 (h 2725), `rt_pool_asleep` 3565 (h 2107) | **Cell** | the helper pool: one per Cell, started lazily by it, shared only between the Cell and its own helpers and synchronized as today (the futex lock, atomics on `jdone`, `pool_spinning`, `pool_asleep`); its eventfd is the Cell's `efd` |
| `rt_ccs` 4706 (h 2843) | **Cell** | `task.onCancelCall` registrations of the Cell's tasks |
| `rt_sigfd` 4749 (h 2962), `rt_sig_watched` 4750 (h 2963), `rt_sig_pending` 4751 (h 2964), `rt_sigws` 4754 (h 2967), `rt_cregs` 4824 (h 3048), `rt_sig_root` 4825 (h 3049), `rt_sig_checked` 4826 (h 3050), `rt_sig_inbox` 4859 (h 3087), `rt_root_sig` 1825 (h 274) | **C0** | signals: the signalfd, watches, inbox, root cancellation, `task.cancellable` regions, `checkpoint`'s read; worker Cell threads start with every asynchronous signal blocked, so the process's signals reach Cell 0's signalfd |
| `rt_sup_old` 5094 (h 3334), `rt_worker_base` 5095 (h 3335), `rt_worker_parent` 5096 (h 3336), `rt_wmarks` 5659 (h 3939), `rt_nwmarks` 5660 (h 3940), `rt_wself` 5660 (h 3940) | **C0** | `task.workers`: fork, refused once a Cell exists (exit 15, as for the helper pool at rt.c:5109) |
| `rt_pw_res` 6531, `rt_pw_line` 6532, `rt_pw_fd` 6624, `rt_pw_ebuf` 6625, `rt_pw_epos` 6626, `rt_pw_elen` 6626, `rt_pw_fb_idx` 6627 | **C0** | the user database (rt.c:6518): static parse state |
| `rt_par_base` 319, `rt_par_span` 320, `rt_npar` 321, `rt_par_hooks` 346, `rt_pq` 5804, `rt_pq_tail` 5804, `rt_par_seq` 5805, `rt_par_tags` 5806, `rt_npjobs` 3560 | **Absent** | the par pool; `par.map` runs as a loop in a cell program |
| `rt_rcs` 6090, `rt_rcs_site` 6113 | **Absent** | rcstat's counters; lxlc refuses `LXL_RCSTAT` for a cell program |

rt.h's statics are the same list (the `h` lines above) plus these, which have
no rt.c twin:

| rt.h static (line) | Class in `LXL_CELLS` |
|---|---|
| `rt_statics` 324 (strStatic's list for leak checkers) | **Cell** (`_Thread_local`) |
| `rt_from` 1985 (the task resumed from) | **Cell** |
| `rt_root_lo` 2037 (ASan only) | **Cell** |
| `rt_main_thr` 187 | **Init** |
| `rt_pool_mu`, `rt_pool_cv` 2708-2709 | **Cell** (one pool per Cell, like rt.c) |

**The new shared state**, all key 0 and all **Sync**:

| New | Mechanism |
|---|---|
| `rt_cellpub[32]` | a slot is claimed with a CAS of `state` from FREE; fields are written by the slot's Cell, read by others after an acquire of `state` |
| `rt_keys[15]`, `rt_nkeys` | Init (`rt_init`) |
| the ring directory and ring memory (section 8) | free list under a spinlock (rare: ring creation refills per-Cell caches); ring fields by the SPSC protocol |
| the Exchange Arena and transit blobs (section 9) | a slot table with a lock-free free list (64-bit CAS of index and tag), per-Cell caches |
| `rt_cells_leaked`, `rt_x_live` | atomic adds; Cell 0 reports them at the end (11.4) |
| `rt_spawned` | set once by the first spawn: from then on fork, setenv and chdir trap |
| `rt_membarrier_ok` | Init (first spawn registers `PRIVATE_EXPEDITED`) |

## 6. Inline allocation in a cell program

Today generated code pops and pushes the main heap's free lists inline
(x64gen.lxl:13510-13573; design/opt-experiments.md 19: lists -20.1%, trees
-14.2% instructions), on `rt_mheap` by absolute address. A worker Cell running
the same code must use its own heap.

**Chosen: the same sequence on a loaded base.** In cell mode the one
instruction `movRSym(RDX, g.symRt("rt_mheap"), 0)` becomes `mov rdx,
gs:[RT_CTX_SELF]` (`65 48 8B 14 25 disp32`), and everything after it is
unchanged: `inline_ok` at `[rdx+RT_HP_OK]`, the class list at
`[rdx+RT_HP_FREE+8c]`, `cur_live` at `[rdx+RT_HP_LIVE]`. `RT_CTX_SELF` is a new
constant beside `RT_HP_*`, held by a `_Static_assert` in rt.c as the others are
(rt.c:292-296). Each Cell's `heap.inline_ok` is `!rt_check`, so every Cell,
Cell 0 included, allocates inline. Dynamically linked programs keep calling the
`rt_alloc_c*` thunks (x64gen.lxl:13535-13545, rt.c:816-834), which in the cell
build read the heap through `%gs`.

x64.lxl gains one encoding: a 64-bit load from a `gs`-prefixed absolute 32-bit
displacement (SIB with no base and no index). The free path's `xor`/`shr`
chunk test and the class test are unchanged.

| | instructions per inline alloc | extra loads | change to x64gen |
|---|---|---|---|
| today (`mov edx, imm32`) | n | 0 | — |
| chosen (`mov rdx, gs:[self]`) | n | 1 (L1-resident line of `rt_cell`) | one instruction at two sites, one encoding |
| `gs:`-prefixed operands throughout, no base register | n - 1 | 0 | every memory operand of both sequences takes a segment prefix |
| inline off in cell mode, call `rt_alloc_miss` | about n + 40 | — | none, but +16 to +25% instructions on alloc-heavy code |

The third form saves the load but touches every operand of both sequences; it
is kept for M4 if M2's measurement shows the load in cycles.

**How M2 measures it.** `lists`, `trees`, `alloc` and `strings` built with
`--cells` against the normal build (protocol 4.3, step 5), and `tests/run/
native_inline_alloc` (opt-experiments.md 19's test) run as a cell program in
Cell 0 and in a worker Cell, with LXL_CHECK on and off.

## 7. Protection keys

### 7.1 Allocation

In the cell build's `rt_init`, before the first `mmap` of the heap:

1. CPUID leaf 7, `ECX` bit 4 (OSPKE). Without it, K = 0.
2. `pkey_alloc(0, 0)` (system call 330) until it fails or `LXL_CELL_KEYS`
   (default 15) keys are held: `rt_keys[0..K)`. `ENOSYS` (kernels before 4.9),
   `EINVAL` (keys disabled) or `ENOSPC` at the first call means K = 0. The
   kernel may hold one key for execute-only memory, so K can be 14.
3. Cell 0 takes `rt_keys[0]` and runs `WRPKRU(pkru(rt_keys[0]))`, where
   `pkru(k) = 0x55555554 & ~(1 << 2k)` (access disabled for every key but 0 and
   k; write-disable bits clear). From here Cell 0 cannot touch another Cell's
   memory, and nothing yet exists outside key 0 and its own key.

Cell `c` uses key `rt_keys[c mod K]`: Cells 0 to K-1 have distinct keys, and
above that the keys repeat with period K, so `c` and `c+1` never share one
while K ≥ 2. With K = 1 every Cell shares the one key (the fence is then
between Cells and key 0 only); `cell.isolation()` returns `Keys(1)` and the
M2 tests that need two keys exit 77. `pkey_free` (331) is never called: the
keys live as long as the process.

### 7.2 What has which key

| Memory | Key |
|---|---|
| program and runtime `.text`, `.rodata`, `.data`, `.bss` (Lexell globals, string literals, `rt_cellpub`) | 0 |
| a Cell's `rt_cell` (mapped by its own thread), heap chunks, large blocks, the large-block pool, coroutine stacks, its io_uring SQ/CQ mappings | the Cell's |
| a worker Cell's OS thread stack (runs only the trampoline and reclamation) and its altstack | 0 |
| rings, the Exchange Arena, transit blobs | 0 |
| the vDSO and vvar | 0 |
| memory C libraries allocate (libc's malloc in a dynamic program) | 0 |

Every runtime mapping of a Cell goes through `rt_mmap_keyed(n)`: `mmap`, then
`pkey_mprotect(p, n, PROT_READ | PROT_WRITE, key)` (system call 329), and the
region is recorded in `rt_cell.regions` (11.3). THP chunks (rt.c:365-374) are
keyed after the trim of the over-mapping, before `MADV_HUGEPAGE`; `mremap` of a
large block (rt.c:683) and `MADV_DONTNEED` keep a mapping's key. A coroutine
stack is keyed once when it is mapped (rt.c:3484); stacks are reused from the
Cell's free list.

The altstack must be key 0 because the handler runs with PKRU `0x55555554`
(section 2) and uses it as its stack.

### 7.3 Signals

- A worker Cell's thread starts with every signal blocked (as the par pool's
  are, rt.c:6007-6016) and unblocks only the synchronous faults: `SIGSEGV`,
  `SIGBUS`, `SIGFPE`, `SIGILL`. Process-directed signals therefore go to Cell
  0, whose signalfd handles them as today.
- The `SIGSEGV` handler (`rt_segv`, rt.c:1724) is installed once, by Cell 0.
  In the cell build it first finds its Cell: `gettid()` against
  `rt_cellpub[i].tid` (a helper thread inherits its Cell's `%gs` base, so the
  base cannot tell a helper from its Cell). It reads only key-0 memory, so it
  never needs `WRPKRU`.
- Not a Cell thread (a helper running C code): today's behaviour, the default
  action. Cell 0: today's behaviour (stack overflow is exit 4; any other fault,
  including a `SEGV_PKUERR` from Cell 0, prints `Lexell: memory violation
  (protection key N) at 0x...` and re-raises: the process dies of `SIGSEGV`).
  A worker Cell: section 11.
- `sigreturn` restores the interrupted thread's PKRU from the signal frame
  (verified), so the unwind target runs with the Cell's rights.

### 7.4 System calls, io_uring, helpers

- The kernel's copies to and from user memory honour the calling thread's PKRU
  (`EFAULT` on a foreign key, section 2). A Cell holds pointers only to its own
  memory and to key 0, so every system call it makes is legal; a cross-Cell
  pointer can only come from unsafe code, and then the call fails with
  `EFAULT` rather than corrupting.
- io_uring: each Cell's ring is made by its own thread after its `WRPKRU`, so
  its io-wq workers carry its PKRU (verified with `IOSQE_ASYNC`). Cell 0's PKRU
  is set in `rt_init`, before any ring exists.
- Helper threads are created by their Cell's thread (`rt_pool_start`,
  rt.c:4644, run on that Cell) and inherit its PKRU: a blocking C call may
  write the Cell's buffers, and no other Cell's.
- `par.map` has no pool in a cell program, so no worker needs a foreign key.

### 7.5 Fallback and risks of the fence itself

Without keys, everything above runs except `pkey_mprotect` and `WRPKRU`. A
stray write into another Cell's memory then corrupts it silently; a fault at an
unmapped address is still contained (`MemoryViolation` with `pkey` -1).

`WRPKRU` is an unprivileged instruction: MPK is a fence against bugs, not a
sandbox against hostile code. Generated code never emits it; the runtime
emits it once per Cell thread (trampoline) and in Cell 0's `rt_init`. Key 0
is shared by everyone: rings, the arena, `rt_cellpub`, globals, libc's heap.

## 8. Rings

### 8.1 Layout

A ring is a key-0 block from the ring directory: a control block of four
cache lines, then `cap` slots of 64 bytes (`cap` a power of two, at least 2).
The implemented control block (`native/cell_ring.inc`) puts the producer's
fields on line 0 (`head` and its cached `ctail`) and the consumer's fields on
line 1 (`tail` and its cached `chead`). The monitored index of each direction
therefore sits on a line that only its own side writes: a recv waiter watches
line 0's `head`, a send waiter watches line 1's `tail`, and the waiter's own
cache and sleep bookkeeping cannot spuriously trip the monitor. Line 2 holds
the read-mostly sleep flags, close words and endpoint owners; line 3 is
immutable metadata. All accesses to the hot indexes and close words use
atomics; an aligned 8-byte store cannot tear.

```c
typedef struct rt_cell_ring {
    /* line 0: producer fields; recv waiters monitor head */
    uint64_t head;              /* next slot to fill; store-release */
    uint64_t ctail;             /* the producer's cached copy of tail */
    char pad0[48];
    /* line 1: consumer fields; send waiters monitor tail */
    uint64_t tail;              /* next slot to read; store-release */
    uint64_t chead;             /* the consumer's cached copy of head */
    char pad1[48];
    /* line 2: read-mostly sleep flags, close words and endpoint owners */
    uint32_t need_wakeup;
    uint32_t tx_closed;         /* 1: Tx dropped; 2: its Cell faulted */
    uint32_t need_space;
    uint32_t rx_closed;         /* 1: Rx dropped; 2: its Cell faulted */
    uint32_t tx_owner;          /* Cell holding the Tx, RT_TRANSIT, or NONE */
    uint32_t rx_owner;          /* Cell holding the Rx, RT_TRANSIT, or NONE */
    char pad2[40];
    /* line 3: fixed at creation */
    uint32_t mask, gen, idx, refs;  /* cap - 1, generation, directory index, open sides */
    uint32_t arena, ep_count, xdeep;
    uint8_t ep_off[8];
    char pad3[28];
    /* followed by cap slots of 64 bytes, one cache line each, no slot header */
} rt_cell_ring;
```

### 8.2 Ordering

x86 is TSO: store-release and load-acquire are plain moves with compiler
barriers; nothing on the message path is `lock`-prefixed.

- **send:** check `tx_closed` and `rx_closed` on their read-mostly lines, then
  `h = head`; if `h - ctail > mask`, reload `ctail = tail` (acquire); still
  full: spin/park (8.4) or `Full`. Fill `slots[h & mask]`, then
  `head = h + 1` (release). Then `if (need_wakeup && xchg(&need_wakeup, 0))
  write(rt_cellpub[rx_owner].efd, 1)`: the load is a read of a line the
  consumer rarely writes; the `xchg` and the system call happen only when the
  consumer's Cell sleeps. A plain send with room never touches line 1 (the
  consumer's `tail`/`chead` line), so the producer line simply moves
  producer -> consumer once per message.
- **recv:** check `rx_closed` (own, read-mostly); `t = tail`; if `t == chead`,
  reload `chead = head` (acquire); still empty: if `tx_closed`, end of stream;
  else spin/park. Read the slot, then `tail = t + 1` (release). Then the mirror
  test of `need_space` for a parked producer.

### 8.3 Sleeping without a lost wakeup

The race is the store-buffer one: the producer stores `head` and loads
`need_wakeup` (still 0); the consumer stores `need_wakeup = 1` and loads
`head` (still old); both miss. A full fence on every send would close it at
about 20-30 cycles a message. Instead the fence is asymmetric:

- The consumer's Cell, about to block in `epoll_wait`/`io_uring_enter` with
  tasks parked on rings, sets `need_wakeup = 1` on each such ring
  (`need_space` for parked senders), calls `membarrier(MEMBARRIER_CMD_
  PRIVATE_EXPEDITED)` (registered at the first spawn), then checks each ring
  again; if any is ready it clears its flags and does not sleep.
- `membarrier` makes every running thread of the process execute a full
  barrier before it returns, so the producer's `head` store is visible to the
  recheck unless the producer's later load of `need_wakeup` happens after the
  consumer's store, in which case the producer sees 1 and writes the eventfd.
- Cost: about 880 TSC ticks with one thread (section 2), more with IPIs to the
  CPUs running other threads of the process, paid only on the way to sleep,
  which costs a system call anyway. Where `membarrier` is unavailable, the
  cell build falls back to `mfence` after the `head` store on every send.

### 8.4 Parking only the calling task

- Before parking, a Cell with no other runnable task, I/O, jobs or in-flight
  io_uring op (`rt_ur_inflight == 0`) waits directly on the peer index for the
  adaptive/fixed `LXL_SPIN_US` window
  (`rt_wake_ring_wait`): recv waits for `head != tail`, send for
  `head - tail <= mask`. A short 32-iteration `pause` burst preserves the
  low-latency prompt-reply path; if the peer has not answered, an out-of-line
  hardware slice arms `MONITORX`/`UMONITOR` on the watched index line,
  rechecks readiness after arming, and sleeps in C0 with `MWAITX` (EAX `0xF0`
  C0 sub-state, ECX `2`, EBX cycle timeout) or `UMWAIT` (EDI `1` C0.1 state,
  EDX:EAX `rdtsc + timeout`) until a store, interrupt, or a bounded (10 us)
  slice timeout. The clock is read lazily after the first burst, so a prompt
  ping-pong response costs no vDSO call. Close state, cancellation/deadline
  and a task's timers are rechecked after each burst/slice; a spin miss falls
  back to the cooperative park below. `LXL_MWAIT=0`, `LXL_CPU=v3` and
  `LXL_CPU=no-mwaitx` force the baseline `pause` loop.
- Hardware waits are enabled only after a two-level startup probe (CPUID plus
  a 100-cycle live wait under a temporary SIGILL handler, rejected when it
  traps or takes more than 1,500 TSC ticks) and are disabled when live Cells
  outnumber the process's affinity CPUs (unless `LXL_SPIN_US` was explicitly
  set): the effective window clamps to 1 us so parked Cells yield logical CPUs
  to runnable siblings instead of holding `TASK_RUNNING` in `pause`/C0.
- A task that finds its ring empty (recv) or full (send) records `(ring, task,
  direction)` in its Cell's `rwaits`, increments `nring`, and parks
  (`rt_park_until`, rt.c:3936, cancellable, with the task's deadline). Other
  tasks of the Cell run.
- `rt_next` (rt.c:3929) already looks at the loop every 64 switches when there
  is I/O, timers or jobs; `nring` joins that condition, and the look checks
  every ring in `rwaits` (`head != tail` or a close) with no system call.
- When nothing is runnable, `rt_poll` (rt.c:3832) polls before sleeping as it
  does for sockets (rt.c:3880-3894): the condition `rt_nio` gains `nring`, so
  two Cells passing messages back and forth spin on each other's rings inside
  the adaptive window (default up to 50 µs) and make no system call while
  traffic flows. A single parked ring wait watches that ring's index line
  directly; multiple ring/join waits watch the Cell's per-Cell doorbell
  `wake_seq` line (isolated from `waiting_receiver`), with ring sleep flags
  armed and a membarrier/fence before each arm; remote wakers bump `wake_seq`
  instead of writing the eventfd while the Cell spins, then fall back to the
  eventfd before it sleeps. At the minimum adaptive window a spin-found gap is
  recorded without an extra clock read. Only then does 8.3's sleep protocol
  run.
- The deadlock test (rt.c:3857) counts `nring` as a wait: a Cell parked on a
  ring is waiting for another Cell. A cycle of Cells waiting on each other is
  not detected (section 16).
- The Cell's eventfd is in its epoll set from its start (tag `RT_CELL_TAG`,
  like `RT_POOL_TAG`, rt.c:3561); its readiness makes the loop scan `rwaits`,
  `jwaits` and the cancel flag.

### 8.5 Moving endpoints and closing

- An endpoint is moved by sending it (it is `send`, 10.1). Serializing writes
  its handle and sets `tx_owner` or `rx_owner` to `RT_TRANSIT`; rebuilding it
  in the receiver sets the owner to the receiving Cell. The message's own
  release/acquire orders this, and the old owner never touches the endpoint
  again (it was moved). The consumer's eventfd is found through `rx_owner` at
  wake time, so a producer wakes whoever holds the `Rx` now.
- Dropping a `Tx` sets `tx_closed = 1` (release) and wakes a parked consumer;
  dropping an `Rx` sets `rx_closed = 1`, releases every undelivered message
  (9.3) and wakes a parked producer, whose sends then fail with
  `SendError.Closed(v)` (the value is returned: the closed test comes before
  serialization). The endpoint that brings `refs` to 0 returns the block to the
  directory.

## 9. Payloads

### 9.1 Three tiers, one form

| Tier | Types | What crosses | Cost |
|---|---|---|---|
| A | `isPod(T)` (check.lxl:553) and `send`, at most 64 bytes: ints, floats, `value record`/`value closed` of plain data | the bytes, `memcpy` into the slot | no glue, no allocation |
| B | `cell.ArenaBuf`, `ArenaStr`, `ArenaArray[T]` (top level only; nested inside a tier-C value is rejected) | an 8-byte handle; the data stays where it is | owner field switched; same data pointer in every Cell |
| C | everything else that is `send`: `str`, `[]T`, boxed records, closed types, `Tx`/`Rx` inside values | the serialized form: in the slot when it is at most 64 bytes, else a key-0 transit blob | a size pass, one write pass that also frees the sender's parts, one rebuild in the receiver's heap |

`isPod` alone is not enough for tier A: it counts borrows, slices, `&fn` and
`ptr` as plain data (check.lxl:563-564); the `send` rule (10.1) removes them.

### 9.2 The serialized form

Little-endian, every item 8-byte aligned:

- plain-data parts (scalars, plain value records): their bytes;
- `str`: `u32 len`, `u32 0`, the bytes, padded to 8. A `str` whose bytes are
  in the executable image (a literal, cap 0) is written as a pointer with the
  top bit of `len` set and arrives with cap 0, uncopied. Any other cap-0
  `str` (`strStatic`'s, rt.c:1875, whose bytes are in the sender's keyed heap)
  is copied like an owned one;
- `[]T` and `[N]T`: `u64 len`, then the elements;
- a record (boxed or value): its fields in order; a box arrives as a new box;
- a closed type: `u32 tag`, `u32 0`, then the variant's fields;
- `Tx`, `Rx`, `ArenaBuf`, `ArenaStr`, `ArenaArray`: one handle word `kind:8 |
  gen:24 | index:32`.

### 9.3 Handles in flight

The runtime must release a message nobody will receive (an `Rx` dropped with
messages queued, a faulted receiver) without type information and without
running Lexell code on a thread that does not own it. Payloads hold no private
pointers, so only handles need releasing:

- an inline slot's `hmap` bit i says that data word i is a handle;
- a transit blob starts with a header: total length, the count of handles and
  their offsets.

`rt_x_release(word)` closes an endpoint (its side of the ring, recursively
releasing that ring's queue when its `refs` reaches 0) or frees an arena slot.
Both are lock-free operations on key-0 memory, legal on any thread.

### 9.4 The glue

Three glue kinds join `GLUE_NAMES` (emit.lxl:35), made on demand by `glueFn`
(emit.lxl:1686) only when lib/cell's intrinsics need them, so a program without
Cells makes none:

- `G_XSIZE` (t): the exact size of t's serialized form and its handle count;
  plain-data arrays are `len * sizeof`.
- `G_XPUT` (t, writer): writes the form and consumes the value: each owned heap
  part is freed as it is written (`rt_str_drop`, `rt_free` of a box,
  `rt_arr_free`), handles are written and not dropped (their ownership moves).
  It is drop glue (emit.lxl:1290) and clone glue's walk (`cloneBody`,
  emit.lxl:567: arrays loop, records by field, closed types by a switch on the
  tag) in one pass.
- `G_XGET` (t, reader): builds the value in the receiving Cell's heap
  (`rt_alloc`, `rt_arr_new`, `rt_str_of`), adopting handles (`rt_x_adopt`:
  owner := this Cell).

The glue is C text through emit's builder, as every glue is, so both back ends
use it. `cell.send[T]` lowers by tier: A to `rt_ring_put(r, &v, sizeof(T))`;
B and C to `G_XSIZE`, then the slot or a blob, then `G_XPUT`. `recv` mirrors
it. The `Serialize` derive (toData/fromData glue) is not reused: it is an
opt-in text format with its own allocation, and it would neither move handles
nor consume the source.

### 9.5 The Exchange Arena

- One key-0 reservation (`MAP_NORESERVE`), carved into slabs per power-of-two
  class from 64 bytes to 512 KiB. Larger buffers are their own mappings (THP
  aligned at 2 MiB and above), unmapped on free.
- A slot table of `{ptr, len, gen u32, owner u16, class u8, state u8}`, with a
  lock-free free list (a 64-bit CAS of `index:32 | tag:32`). Each Cell keeps a
  small cache of free blocks per class in its `rt_cell`, so allocating and
  freeing are not atomic in the common case.
- `ArenaBuf` holds `{handle, ptr, len}`. `b.bytes()` and `b.bytesMut()` are
  views of key-0 memory: zero cost, legal in any Cell. Sending one moves the
  handle; `owner` goes to `RT_TRANSIT` and then to the receiver. A buffer is
  freed by whichever Cell drops it.
- Transit blobs are arena blocks with owner `RT_TRANSIT`, so reclamation and
  leak accounting treat them like any arena block.
- The arena is isolated by ownership typing only: it is key 0, writable by
  every Cell. The exception is a frozen buffer, which is read-only to all
  ([cells-arena.md](cells-arena.md)).

## 10. What may cross, and what a Cell may reach

### 10.1 `send`

`send` is a built-in constraint, parsed where `copy` and `borrow` are
(syntax.lxl:1179), held in a `send` flag of the type parameter beside `copy`,
and checked where type arguments meet constraints (sema.lxl:1795-1815, whose
message for `copy` is `X is not a copy type (type parameter T needs copy)`).
`isSend(t)`:

| Type | send? | Why (the message's reason) |
|---|---|---|
| ints, floats, `bool`, `byte`, `Decimal`, vectors | yes | plain data |
| `str` | yes | owned; copied into the receiver's heap |
| `ptr` | no | "a raw pointer may point into this Cell's memory" |
| `&T`, `mut &T`, `&[T]`, `&str`, `&fn(...)` | no | "a borrow cannot leave its Cell" |
| `fn(...)` (a plain function) | yes | code is shared and never changes |
| `box fn(...)`, `box I` | no | "its captures or concrete type are not known here" |
| `[]T`, `[N]T` | if T is | |
| `rc T`, `task.Shared[T]` (sema's `pg.rc`, `pg.shared`, sema.lxl:305-307) | no | "a counted handle: its count is not atomic" |
| a type with a `drop` method | no | "its drop may release a resource of this Cell (a socket in its reactor, a C handle)" |
| `cell.Tx`, `cell.Rx`, `cell.ArenaBuf`, `cell.ArenaStr`, `cell.ArenaArray[T]` (with a pointer-free plain copy element of nonzero size) | yes | lang items of lib/cell (SPEC 15), handled by the runtime |
| `cell.Handle[R]` | no (for now) | section 16, Q6 |
| any other record or closed type | if every field (after substitution) is | the message names the field: `Msg is not send: field reply of variant Query is &Reply, a borrow` |
| a type parameter `U` | if `U: send` | "type parameter U needs send" |

`task.Future`, `Promise`, `Scope`, `Weak`, `Handoff` and `net.Conn`/`Listener`
fall out by the `ptr` and `drop` rules (lib/task.lxl:77-100, lib/net.lxl:65-74,
398, 642). A generic function that forwards a value into a channel declares
its parameter `send`, as it would declare `copy`.

**Use after send** needs nothing new: `send(v: T)` and `spawn(f, arg: A)` take
their values by move, and check.lxl's move checking rejects a later use with
its usual message.

### 10.2 Errors at compile time (AC2)

```lxl-frag
import "cell"
fn show(s: &str): int { return len(s) }
fn main() {
    let p = cell.channel[&str](4)     // error: &str is not send: a borrow cannot leave its Cell (type parameter T needs send)
}
```

Each refusal gets a test under `tests/error/` with its words and `// line:`.

### 10.3 Globals and what else a Cell's function may reach

A module `var` (static, or initialized on first use, SPEC 5.2) and a `once`
global exist once in the program's key-0 data. Two Cells touching one race; a
`once`'s value lives in the heap of the Cell that set it, which another Cell
cannot even read.

**Rule: the function given to `cell.spawn`, and everything it can reach, may
not read or write a `var` or `once` global.** The check is kernel.lxl's walk
(kernel.lxl:255-308) over the IR after emit, generalized by a table of what
each walk refuses: roots are the `f` arguments of `ir.cellSpawns` (found as
`findRoots` finds `par.map`'s, kernel.lxl:201-220), calls through function
values follow every address-taken function of the type (concurrency.md Q9's
rule), breadth first so the chain is the shortest. Exempt as for `par.map`:
`const` tables, string literal blocks, hash.lxl's four key globals
(`kglobals`, emit.lxl:2411); the first spawn derives the hash key before any
Cell runs.

Refused runtime entry points and externs, beside globals:

| Refused from a worker Cell's function | Why |
|---|---|
| signals: `lxllib_sig_*`, `lxllib_creg_*` | dispositions and the signalfd are Cell 0's |
| `lxllib_workers_*`, `lxllib_proc_fork` | fork with threads |
| `setenv`, `unsetenv`, `chdir` | process state (also exit 15 on Cell 0 after the first spawn) |
| the user database (`getpwnam` and friends) | static parse state |

Allowed: tasks, scopes, `Shared`, `rc`, timers, `net`, `fs`, `io`, `proc.spawn`
(fork then exec with raw system calls only), `println`, `Map` and hashing,
`par.map` (as a loop), spawning more Cells, rings, the arena, and externs (C
libraries whose handles stay in one Cell: SQLite, libpq and OpenSSL keep no
hidden global state per handle; a C library that does is the program's
problem, as with threads in C).

The error, at the `cell.spawn` call:

```
server.lxl:40: cell.spawn: the Cell's function can reach the global DATE_SEC
    worker             server.lxl:52
    httpserver.serve   httpserver.lxl:812
    -> the global DATE_SEC (httpserver.lxl:3377): one copy, shared by every Cell
```

**Update 2026-12-22 (LexWeb migration, [lexweb-cells.md](lexweb-cells.md)).**
`cellcheck` now allows an indirect call whose type has *zero* address-taken
functions in the whole program: no value of that type can be constructed (a
named function, trampoline or closure would mark it), so the call is dead;
when a callback of the type exists it is followed as before. Modules can move
mutable state into the runtime's per-Cell local slots through
`lib/percell.lxl` (`with`/`take`/`put`/integer slots, dropped at Cell end)
instead of removing caches or passing a context everywhere.

**Why refusal, not a copy per Cell.** Refusal is sound, small, and reuses a
tested pass; the message names what to change. Per-Cell globals change what a
global means (`postgres.CONNS` would count one Cell's connections), need lazy
initializers to run once per Cell and drops at each Cell's end, and need every
global access in a cell program to go through `%gs`. They remain possible later
(a global access would be one `gs:`-relative instruction) if programs want
them. The cost now: the library has 25 `var`/`once` globals in 13 modules
(`grep '^var \|^once ' lib/*.lxl`); `httpserver`'s date caches
(httpserver.lxl:3377-3381), `crypto_ecc`'s lazy tables (crypto_ecc.lxl:521-522,
2812-2813) and the `OPEN`/`CONNS` counters of postgres, sqlite, sqlserver,
oracle and tls keep those modules out of worker Cells until they move into
their own state (M4).

## 11. Faults

### 11.1 Catching them

- **Lexell traps** in a worker Cell: `rt_trap` (rt.c:763), `rt_trap_fl`,
  `rt_panic` (rt.c:2932), out of memory, exit 13 (park in `with`), exit 14
  (deadlock, rt.c:3857) and `rt_exit` (rt.c:1841). In the cell build each tests
  `RTG(pub)->id != 0` first (the place where today's code tests
  `rt_par_span`), copies code, message and location into `rt_cellpub`, and
  jumps to the unwind target (`rt_cell_unwind(pub)`: restore `pub->jb`'s
  registers and `rsp`, return 1 from the trampoline's `rt_cell_setjmp`).
- **`SIGSEGV`/`SIGBUS`** on a worker Cell's thread: the handler (7.3) records
  `si_addr`, `si_code` and, for `SEGV_PKUERR` (4), `si_pkey`; a fault in the
  guard page of the running task's stack (`rt_cur->stk`, rt.c:1730) is a stack
  overflow. It then rewrites the saved context: `REG_RIP` = `rt_cell_unwound`,
  `REG_RDI` = the Cell's `rt_cellpub`, `REG_RSP` = `pub->jb`'s `rsp`, and
  returns. `sigreturn` restores the Cell's PKRU and signal mask and leaves the
  altstack (a `longjmp` out of the handler would leave the altstack marked in
  use); `rt_cell_unwound` calls `rt_cell_unwind(pub)`.
- **Escalation.** A fault while the Cell's thread is already unwinding or
  reclaiming, or while it holds its helper pool's lock (a `crit` counter in
  `rt_cellpub`, raised around `rt_pool_lock`), ends the process with the
  default action: the Cell's own state cannot be trusted to clean up.

No drop glue runs: the Cell's heap is about to disappear whole, and its drops
could touch the memory that faulted.

### 11.2 `CellFault`

| Cause | Variant |
|---|---|
| `SEGV_PKUERR`, or a fault at an unmapped address | `MemoryViolation{addr, pkey}` (`pkey` -1 when not a key fault) |
| `rt_trap`, `rt_panic`, out of memory, exit 13 | `Panicked{code, msg, where}` |
| guard page | `StackOverflow` |
| every task parked, nothing to wait for | `Deadlock{where}` |
| `rt_exit(code)` (`os.quit`, a `never` function's exit) | `Exited(code)` |

`Panicked` carries `code` beside `msg` and `where` (the request named
`Panicked{msg, where}`): Lexell's exit codes say what kind of trap it was
(10 overflow, 3 conversion, 2 memory, 12 panic). A joined fault is a value and
prints nothing; a fault found when an unjoined Handle is dropped is printed on
stderr (`Lexell: Cell 3: index out of range at w.lxl:12 (not joined)`), so no
fault is silent.

### 11.3 Reclamation

On the Cell's OS stack, after the unwind (or after the root task returns, for a
normal end, in which case steps 2-6 find nothing left):

1. `state = FAULTING`; flush the Cell's stdout buffer (what it printed before
   the fault appears, as a trap flushes today).
2. Cancel the Cells it spawned (`pub->parent` links) and wait for each to end
   (a plain loop on its own eventfd: there is no reactor any more); discard
   their results with `rt_x_release`.
3. Quiesce the kernel: synchronously cancel and await all in-flight io_uring
   ops with `io_uring_register(IORING_REGISTER_SYNC_CANCEL)` using
   `IORING_ASYNC_CANCEL_ALL | IORING_ASYNC_CANCEL_ANY` (timeout `{-1, -1}`,
   looping while `r > 0` with `IORING_ENTER_GETEVENTS` flushes; falling back
   to `IORING_OP_ASYNC_CANCEL` with `ALL | ANY` and draining `ur_inflight` if
   `io_uring_register` is unavailable), then unmap the SQE and SQ/CQ ring
   mappings before closing `rt_ring` so `f_count` drops to 0 immediately (the
   kernel may write a buffer until its op completes); wait until the Cell's
   helpers have finished their jobs (`njobs`), stop and join them, then close
   `rt_pool_efd` and `rt_epfd`.
4. Close every fd in `fdown`: the runtime marks the program fds it opens for
   the Cell (open, socket, accept, pipe, pidfd, etc.) and clears them on
   close; internal runtime descriptors (`epfd`, `pool_efd`, `wake_efd`,
   `sigfd`, `rt_ring`) are never marked in `fdown` and are closed directly in
   step 3 / `rt_wake_close_self`. Fds a C library opened are not known and
   stay open. A program's own `extern "c" close` is the runtime's in a
   dynamically linked cell program too (x64gen's `cellRtGuarded`): libc's would
   leave the number marked, and this step would close it again after another
   Cell had reused it. There a worker may also close an unmarked number libc
   opened for it, but not stdio or the runtime's own (`rt_fd_foreign`).
5. Rings: in the ring directory, every ring with `rx_owner == c` gets
   `rx_closed = 2`, its queue released and its producer woken; every ring with
   `tx_owner == c` gets `tx_closed = 2` and its consumer woken (its receives
   then fail with `RecvError.PeerFaulted` once drained).
6. The arena: every slot with `owner == c` is freed.
7. Unmap every region in `rt_cell.regions` (chunks, large blocks, the pool,
   coroutine stacks, the ring's SQ/CQ mappings), the `rt_cell` itself last,
   reading the table from it as it goes.
8. `state = FAULTED` (or `ENDED`), release; wake the joiner (its Cell's
   eventfd, when `pub->joiner` is set).
9. The thread ends. Dynamic programs: return from the pthread start routine
   (the thread is detached; libc frees its stack). Static programs: `exit`
   (system call 60), with `CLONE_CHILD_CLEARTID` on `pub->exited`; whoever
   frees the slot (the join, or the Handle's drop) waits on that futex word
   before unmapping the OS stack and the altstack.

### 11.4 `LXL_CHECK`

- Each Cell counts its own objects (`rt_cell.live`, inline allocation off under
  LXL_CHECK as today). A deep copy frees in the sender and allocates in the
  receiver, so each side balances.
- A Cell that ends normally must hold nothing: its count is added to
  `rt_cells_leaked`. A faulted Cell's count is discarded, because step 7
  returned its memory: a reclaimed Cell leaks 0 objects.
- Arena blocks and transit blobs are counted in `rt_x_live` (atomic).
- `rt_finish` (rt.c:1827) on Cell 0 reports `rt_live + rt_cells_leaked +
  rt_x_live` and exits 5 when it is not 0.

### 11.5 Cell 0, `main`, and Handles

- A fault in Cell 0 is the process's: today's traps and exits, `exit_group`
  ends every thread. Worker Cells' unflushed output is lost then, as a C
  program's threads' is.
- `h.join()` parks the calling task (cancellable, with its deadline) until the
  Cell's state is `ENDED` or `FAULTED`, then rebuilds `R` from the result blob
  or the fault from `rt_cellpub`, and frees the slot.
- Dropping an unjoined Handle sets `pub->cancel` and writes the Cell's
  eventfd; the Cell's loop cancels its root task (`rt_cancel(&root)`,
  rt.c:3952), which unwinds with its drops at its next park; the dropping task
  parks until the Cell has ended, discards the result and prints an unjoined
  fault. A Cell that never parks keeps its dropper waiting, as a task that
  never parks keeps a scope waiting.
- `main` returns only after its Handles are dropped, so `rt_finish` runs with
  no worker Cell alive.

## 12. `lib/cell.lxl`

```lxl-frag
pub type Handle[R] = record { c: ptr }       // owned; drop cancels the Cell and waits for its end
pub type Tx[T] = record { r: ptr }           // owned, one per ring; drop closes the sending side
pub type Rx[T] = record { r: ptr }
pub type Pipe[T] = record { pub tx: Tx[T]; pub rx: Rx[T] }    // channel's result, as task.Handoff

pub type CellError = value closed { TooMany(int); NoMemory; System(int) }
pub type CellFault = closed {
    MemoryViolation { addr: int; pkey: int }
    Panicked { code: int; msg: str; where: str }
    StackOverflow
    Deadlock { where: str }
    Exited(int)
}
pub type SendError[T] = closed { Closed(T); Full(T); Cancelled(T); Timeout(T) }
pub type RecvError = value closed { Closed; PeerFaulted; Cancelled; Timeout }
pub type Isolation = value closed { Keys(int); NoKeys }

pub fn spawn[A: send, R: send](f: fn(A): R, arg: A, w: Where): Result[Handle[R], CellError]
pub fn (var h: Handle[R]) join(w: Where): Result[R, CellFault]
pub fn channel[T: send](cap: int): Pipe[T]
pub fn (t: mut &Tx[T]) send(v: T, w: Where): Result[Unit, SendError[T]]    // parks while full
pub fn (t: mut &Tx[T]) trySend(v: T): Result[Unit, SendError[T]]
pub fn (r: mut &Rx[T]) recv(w: Where): Result[T, RecvError]                // parks while empty
pub fn (r: mut &Rx[T]) tryRecv(): Result[Option[T], RecvError]
pub fn id(): int                              // this Cell's number, 0 for main
pub fn isolation(): Isolation
pub fn pinSelf(cpu: int): Result[Unit, CellError]     // sched_setaffinity of this Cell's thread

pub type ArenaBuf = record { h: u64; p: ptr; n: int }
pub fn arenaBuf(n: int): Result[ArenaBuf, CellError]
pub fn (b: &ArenaBuf) bytes(): &[byte]
pub fn arenaStr(s: &str): Result[ArenaStr, CellError]
pub fn (s: &ArenaStr) str(): &str
pub fn arenaArray[T: copy](xs: &[T]): Result[ArenaArray[T], CellError]    // T: pointer-free plain copy, nonzero size
pub fn (a: &ArenaArray[T]) items(): &[T]
```

Every function that can park takes the caller's `Where` last (SPEC 15), as
lib/task.lxl's do. Errors are closed types; no tuples (`Pipe` is a named record,
as `task.Handoff` is, lib/task.lxl:87-90); read-only strings are `&str`. The
mutable view of an `ArenaBuf` (`bytesMut`) and the views' lifetimes follow
whatever SPEC 10 allows for a method returning a borrow of its receiver; M3
settles the exact form, with a library-only intrinsic that views `n` bytes at a
`ptr` (as par's `rawAt` is library-only, parallel.md 6.1). For tests only:
`cell.keyOf(addr: int): int` (the key of the region holding `addr` in this
Cell, or -1) and `cell.addrOf` helpers.

## 13. The C backend

- A non-cell program's C is unchanged (the M2 and M3 gates run
  `tools/same_output.sh`).
- A cell program's C starts with `#define LXL_CELLS 1`. rt.h then declares each
  **Cell** static of section 5 `_Thread_local` (`#define RT_TLS
  _Thread_local`; empty otherwise), starts Cells with `pthread_create`, and has
  the same rings, arena and serialized form (the glue is shared through emit).
  gen_rt.py regenerates `rt.lxl` after rt.h changes.
- No keys: `cell.isolation()` is `NoKeys`. The Lexell heap is libc's malloc,
  which is thread-safe, so there is no per-Cell heap and no inline allocation.
- Traps in a worker Cell `longjmp` to a `_Thread_local` `jmp_buf` in the
  trampoline. The Cell's malloc'd objects cannot be found in bulk, so they
  leak; its `_Thread_local` count is discarded, which keeps `LXL_CHECK` at 0.
  Rings, arena slots and fds are reclaimed as in 11.3. `SIGSEGV` is not
  contained: the process dies.
- Tests that need keys check `cell.isolation()` and exit 77 (reported as
  skipped, tests/README.md) when there are none, so one test file serves both
  back ends and both key settings.
- A bonus: ThreadSanitizer sees the C backend's threads and the rings'
  `__atomic` operations, which checks the ring protocol independently.

## 14. Tests and benchmarks, by acceptance criterion

| AC | Test or bench | Checks |
|---|---|---|
| AC2 | `tests/error/cell_send_borrow.lxl` (`&str`), `cell_send_ref` (`&T`), `cell_send_ptr`, `cell_send_shared` (`task.Shared`), `cell_send_rc`, `cell_send_drop_type`, `cell_send_boxfn`, `cell_use_after_send`, `cell_global_var`, `cell_global_once`, `cell_global_indirect` (reached through a function value) | `// error:` words and `// line:`; the message names the type or the chain |
| AC3 | `lib/tests/run/cell_mesh.lxl`: 8 Cells, each with 128 tasks; every task sends `Ping`s and `Query`s carrying a fresh `Tx[Reply]` to the other Cells and answers its own; Cell 0 joins all and prints totals | deterministic totals; `LXL_CHECK=1` exit 0; also under `LXL_URING=0` and `LXL_CELL_KEYS=0`; one PID (`/proc/self/task` has 8 + helpers) |
| AC4 | `cell_arena_pipeline.lxl`: a 1 MiB `ArenaBuf` filled in Cell 1, sent 1→2→3, CRC32C (`hash.crc32c`) checked in Cell 3, the data address reported by each Cell | the three addresses are equal; the CRC matches; no leak |
| AC4 | `cell_deep_copy.lxl`: a boxed record holding `[]str` sent 1→2 | Cell 2 reports different addresses from Cell 1's, and `cell.keyOf(addr) == ` Cell 2's key for each (native, with keys; exit 77 otherwise); contents equal |
| AC5 | `cell_mpk_fault.lxl`: Cell 2 allocates a buffer and sends its address (an `int`) to Cell 1; Cell 1 writes one byte there through `ffi` (unsafe); Cell 2 waits for Cell 1's fault, checks its byte, keeps serving a ring with Cell 0 | `join` of Cell 1 gives `MemoryViolation{addr, pkey}` with Cell 2's key; Cell 2's byte unchanged; Cell 2 finishes normally; `LXL_CHECK=1` exit 0; exit 77 without two keys |
| AC5 (more) | `cell_fault_trap.lxl` (index out of range, overflow, panic), `cell_fault_stack.lxl`, `cell_fault_deadlock.lxl`, `cell_fault_exit.lxl`, `cell_unjoined_fault.lxl` (stderr line), `cell_fault_reclaim.lxl` (a faulted Cell that held sockets, files, rings, arena buffers, child Cells: fds closed (`/proc/self/fd` count), peers see `PeerFaulted`, no leak) | the variants of 11.2 |
| AC6 | `bench/cells_pingpong.lxl`: 1M round trips of a tier-A message between two Cells pinned with `cell.pinSelf` to CPUs 4 and 5 | ns per message (wall), cycles per message (`perf stat -e cycles:u`), under `flock ~/tpch/.bench.lock taskset -c 4-7` |
| AC6 | `bench/cells_pipe.lxl`: 1 MiB `ArenaBuf`s through a 3-Cell pipeline against the same bytes through an OS pipe between two processes | GB/s both ways |
| AC6 | protocol 4.3 | identical binaries, equal counts, lock count 2 for fib |

Also, in M2: 32 Cells started and joined in a loop 1,000 times (slot reuse,
no fd or mapping growth); a Cell spawning Cells; `task.workers` and `setenv`
after the first spawn (exit 15); `par.map` inside a Cell (loop results);
output of Cells flushed at their end.

## 15. Milestones

Every milestone ends with: `python3 lexell/compiler/gen_rtx.py` after any
`native/rt.c` change (and a check that `rtx.lxl` did not change unless the
normal build was meant to), `python3 lexell/compiler/gen_rt.py` after any rt.h
change, `lexell/compiler/reseed.sh` and `python3 lexell/tools/seed_check.py`
after any compiler change, `lexell/tools/gate.sh quick`, and for M3 and M4
`gate.sh full`. All builds and tests under `flock -s ~/tpch/.bench.lock`, all
timings under `flock ~/tpch/.bench.lock taskset -c 4-7`.

### M2: Cells run, alone and fenced

- `native/rt.c`: the X-macro list and `RTG`; `rt_cell`, `rt_cellpub`; the cell
  build's `rt_init` (keys, Cell 0's `rt_cell`, `%gs`, env snapshot); keyed
  mappings and the region table; per-Cell heap, scheduler, reactor, timers,
  io_uring, helper pool, output; the Cell eventfd; `lxllib_cell_spawn`,
  `_join`, `_drop`, `_id`, `_isolation`, `_pin`; the trampoline, unwinding
  (11.1) and reclamation (11.3, without arena and tier-C parts); the handler
  (7.3); traps on worker Cells; exit 15 refusals; tier-A rings
  (`lxllib_ring_*`: create, put, get, park, close) with 8.3's sleep protocol.
- `gen_rtx.py`: the second build and `rtx_cells.lxl`.
- `x64gen.lxl`: `g.cells`, the `rtx_cells` arm of the accessors, memInline's
  base load; `x64.lxl`: the `gs:` load encoding; `main.lxl`: `--cells`, the
  `LXL_RCSTAT` refusal; `emit.lxl`, `ir.lxl`: `cellSpawns`.
- `lib/cell.lxl`: spawn, join, Handle, CellFault, CellError, Isolation, and
  `channel[T: copy]` (tier A only; `copy` stands in for `send` until M3).
- Gates: protocol 4.3 steps 1-4 (identity, counts, self-build, lock count) and
  step 5 reported; AC5 and its siblings; AC3 with tier-A messages; the M2 list
  at the end of section 14; `LXL_CELL_KEYS=0` and `LXL_URING=0` runs; this
  record's "as built" section.

### M3: the language and the payloads

- `syntax.lxl`, `sema.lxl`: the `send` constraint and `isSend` with its
  messages; lib/cell's lang items.
- `kernel.lxl` (or a sibling `cellcheck.lxl` sharing its walk): the cell walk
  of 10.3 and its error.
- `emit.lxl`: `G_XSIZE`, `G_XPUT`, `G_XGET`; tier selection for
  `send`/`recv`/`spawn`/`join`.
- `native/rt.c`: the Exchange Arena, transit blobs, handle release and
  adoption, tier B/C slots, reclamation steps 5-6 in full; rt.h: `LXL_CELLS`
  (section 13).
- `lib/cell.lxl`: `channel[T: send]`, the arena types, tier C;
  `SPEC.md`: a Cells section in 16 and the `send` constraint where `copy` is
  specified; `docs/lang/concurrency.md`: a Cells section whose examples
  `doc_check.py` compiles; AGENTS.md's table if the page warrants it.
- Gates: AC2, AC3 (with `Tx[Reply]` in messages), AC4, both back ends (key
  checks native only); `tests/run_prev.py --native` against the M2 compiler.

### M4: speed and the evidence

- AC6's benches and table; a profile of the ping-pong path; `membarrier`
  against `mfence`-per-send, A/B; the spin window for rings.
- If M2's step-5 numbers ask for it: the `gs:`-operand inline form (section
  6), storing shared runtime sections once.
- The library census of 10.3: move `httpserver`'s date caches into the
  server's state and make `crypto_ecc`'s tables constants or per-context, so
  `cmd/httpd.lxl` can run one server per Cell; measure it against
  `task.workers`.
- This record's measured section.

## 16. Risks and open questions

**Open, for the orchestrator to decide:**

1. **`%gs` instead of the requested `%fs`** (section 3.3). Recommended: `%gs`.
2. **Mutable globals refused, not made per Cell** (10.3). Recommended:
   refuse now; per-Cell globals stay possible later.
3. **`rt_exit` in a worker Cell is contained** (`CellFault.Exited`), not a
   process exit. The alternative keeps `os.quit` meaning "end the program"
   everywhere.
4. **`Panicked` carries `code`** besides `msg` and `where`.
5. **Types with a `drop` method are not `send`**, which keeps `net.Conn` from
   moving between Cells: the accept-and-hand-off server pattern needs a
   transfer protocol (deregister from the sender's reactor, register in the
   receiver's), which is M4 or later; `net.listenReusePort` per Cell works now.
6. **`cell.Handle` is not `send`** in M3 (moving the joiner role is possible:
   `pub->joiner` is rewritten on adoption).
7. **`par.map` is a loop in cell programs.** Bringing the pool back needs a
   per-Cell pool or workers that adopt the caller's PKRU and `%gs`.
8. **All 15 keys are taken at start** by a cell program, leaving none for a C
   library that uses pkeys; `LXL_CELL_KEYS=n` takes fewer.

**Risks:**

- MPK fences only private memory. Key 0 holds rings, the arena, `rt_cellpub`,
  globals and libc's heap; a stray write there crosses Cells undetected.
- Beyond K Cells keys repeat; Cells `c` and `c+K` are not fenced from each
  other.
- A helper stuck in a C call forever keeps its Cell's reclamation (11.3 step
  3), and so its joiner, waiting.
- A fault inside the runtime while a Cell holds a lock other threads need
  escalates to a process exit; the `crit` counter covers the pool lock only,
  and an audit of every lock-holding section is part of M2.
- A cycle of Cells waiting on each other's rings is not detected (the deadlock
  test is per Cell).
- Worker Cells' stdout lines interleave with Cell 0's at buffer granularity, and
  a flush larger than `PIPE_BUF` may split a line; tests print from Cell 0.
- `membarrier` sends IPIs to every CPU running a thread of the process; with 32
  busy Cells sleeping often this may cost more than per-send fences (M4
  measures both).
- io-wq workers take the PKRU of the thread that creates them; that holds by
  construction (each ring is set up by its Cell's thread after `WRPKRU`) and
  was verified on 7.3, not on older kernels.
- C resources of a faulted Cell (SQLite handles, libc allocations, fds a
  library opened) leak.
- `rtx_cells.lxl` roughly doubles the runtime data compiled into lxlc (rtx.lxl
  is 7,121 lines) until shared sections are stored once.
- The dynamic build creates Cell threads with libc's `pthread_create`
  (`rt_n_libc[3]`, rt.c:49) and needs `pthread_detach` and a stack-size
  attribute: new imports, in cell programs only.

## 17. As built: experimental worker subset

Updated 2026-12-21; the design above stands. A worker subset is now implemented
(`lib/cell.lxl`, `docs/lang/cells.md`, `native/cell_*.inc`), not yet fully
accepted.

- **`--cells` is experimental.** Native Linux x64 only (also inferred when a
  program reaches `cell`); `--c`, `--emit-c`, `--emit-c-json`, `--emit-obj`,
  `--kernel`, `--wasm` and `--target win64` reject it, and `LXL_RCSTAT` is
  refused. Cell 0 keeps `rt_cell` (`heap` at 0, `self` at offset 1096 as
  asserted in `native/rt.c`), reached through `%gs`.
- **Cell 0 plus up to 31 workers, including nested Cells.** `cell.spawn`
  returns an owned `Handle`, `join` yields its `Result[R, CellFault]`,
  dropping an unjoined `Handle` cancels cooperatively; `cell.id` and `pinSelf`
  exist. Any Cell can spawn within the shared 32 slots. Workers have per-Cell
  keyed heap/state (`cell_memory.inc`), worker stacks (`cell_stack.inc`) and
  raw clone or dynamic pthread threads (`cell_worker.inc`). On a Cell's normal
  end or fault reclamation, `rt_cell_reap_children` cancels live children,
  waits on their terminal state through a key-0 futex (no scheduler), and
  frees their slots through the shared finalizer before closing its own rings,
  arena and fds. A child that never observes cancellation can still hold the
  parent's reclamation waiting; a fault in the tiny launch critical section
  escalates to process default action.
- **Exchange Arena handles (prototype).** `cell.ArenaBuf`, `cell.ArenaStr`
  and `cell.ArenaArray[T]` (T a pointer-free plain copy type of nonzero size)
  are owned handles (`{ h: int }`, private, with drop). `cell.arenaBuf(n)`,
  `cell.arenaStr(s)` and `cell.arenaArray[T](xs)` allocate key-0 mmaps tracked
  by one shared 4096-slot, generation-checked registry (`cell_arena.inc`);
  allocation, ownership transfer through channel queues, release and
  reclamation use the ring directory lock. `arenaBuf` holds at most 1 GiB,
  `arenaStr` allocates `len(s) + 1` bytes (at most 1 GiB - 1 bytes of string,
  because of the trailing NUL), and `arenaArray` allocates
  `count * sizeof(T)` bytes (at most 1 GiB; a zero-length slice is valid). The
  slot records a kind and handles encode `kind:8 | gen:24 | index:32`: buffer
  kind 1, string kind 3, array kind 4 (`RT_XFER_KIND=2` is the separate transit
  blob registry in `cell_xfer.inc`); validation requires the handle kind to be
  an arena kind and match the slot kind (`rt_arena_alloc_locked` also checks
  the kind), while publish/adopt/discard/reclaim are kind-agnostic. `arenaStr`
  allocates a kind-3 slot with the library's `arenaAllocKind` helper and
  copies the bytes itself from a `strBytes` view (`copyIn` + trailing NUL, no
  heap copy), preserving embedded NULs and exact length. Views and allocation
  are compiler-only builtins in `lib/cell.lxl` lowered to `lxllib_arena_view`,
  `lxllib_arena_str_view` and `lxllib_arena_array_new`, declared only in
  `native/lxlrt_cells.h` (appended to `rtx_cells.lxl`'s HEADER; ordinary
  `rtx.lxl` is byte-identical): `b.bytes()`/`b.bytesMut()` and `a.items()`
  return zero-copy slices (after the compile-time pointer-free plain copy and
  nonzero-size check on T), `s.str()` returns a `&str` view with the cap-1 copy
  marker (so `clone()` and concatenation make owned copies rather than aliasing
  the arena slot; an invalid runtime handle returns the safe empty view
  `{rt_empty, 0, 1}`), and `arenaArray` copies `count * elem` bytes into a
  kind-4 slot inside the ring-lock critical section (so a fault during the copy
  escalates rather than leaking). Concrete `ArenaArray[T]` elements are
  validated at every payload/arena classification point (`cellPayloadTri`/
  `cellPayloadWhy`, `cellEpInnerWhy`, `cellArenaCheckWhy`, `cellArenaValue`,
  views and allocation); `ptr`, `str`, functions/closures, drop types,
  boxes/interfaces, `Unit`/empty records and records or fixed arrays containing
  a pointer are rejected, while unresolved type parameters stay deferred to
  concretion. The returned borrows are rooted at the handle's variable, so the
  borrow checker freezes mutation and moves while a view lives and allows a
  helper to return a view of its handle parameter; a clone of a slice view
  keeps that root. An arena ring carries only the 8-byte handle and validates
  publishing/adoption against ownership; closing an Rx or faulting a Cell
  discards or reclaims queued and owned handles of every kind. Arena channel
  send/receive use a stack-slot fast path (`lxllib_ring_put_arena_ptr` /
  `lxllib_ring_get_arena_into`): the runtime validates and publishes the
  sender's handle, clears it on success so the Lexell drop is a no-op, and
  writes the adopted handle into the receiver's 8-byte stack slot without a
  `Pkg[T]` heap box; only endpoint messages retain the boxed protocol. This
  prototype has one live mmap per block and no slab cache; freed mappings are
  kept in a bounded reuse cache, and there is no explicit FFI pinning. `ArenaBuf.freeze()` gives a read-only, counted `FrozenBuf` ([cells-arena.md](cells-arena.md)). Compiler
  checks admit the canonical handles at the top-level channel element,
  Rx/Tx/Ports element positions, and the `U` of an endpoint message's
  `cell.Tx[U]` field; nested arena handles inside tier-C deep values remain
  rejected.
- **Endpoint messages (Tx-only prototype).** A channel payload `T` can be a
  `value record` with top-level canonical `cell.Tx[U]` fields (`U` a sendable
  channel payload: plain, an arena handle (`ArenaBuf`, `ArenaStr`,
  `ArenaArray[T]` with a valid pointer-free plain copy element) or a deep-send
  type; no explicit drop, up to 8 fields,
  total ≤64 bytes). The compiler computes field offsets into a
  packed descriptor passed to ring creation; direct/self endpoint-message
  types and `Rx` fields are rejected. Ring ownership moves carried `Tx` sides
  sender → `RT_RING_TRANSIT` on send and transit → receiver on receive under
  the directory lock. An Rx close/fault closes contained transit `Tx` sides
  with the close/fault code and wakes their consumers; sender reclamation
  leaves transit endpoints in peers' queued messages. The other endpoint
  fields remain plain. This unlocks AC3-style request/reply (`Ping`/`Query`
  carrying `Tx[Reply]`), with a deep reply payload now allowed.
- **Tier-C deep-copy prototype.** Native Linux x64 only, like the rest of this
  subset. A channel payload, `Rx[T]`/`Tx[T]` or `Ports[I, O]` inner payload, or
  an endpoint `Tx[U]` inner payload may now be a deep-send type: `str`, `[]T`,
  `[N]T` of deep-send types, and value or boxed records and closed types
  without a `drop` method whose fields are deep-send; a plain payload larger
  than 64 bytes also takes this tier. `ptr`, borrows, slices, function types,
  closures, `box`/`box fn`, interfaces, `rc`/`task.Shared`, types with `drop`
  and nested cell handles (`Tx`, `Rx`, `Ports`, `ArenaBuf`, `ArenaStr`,
  `ArenaArray`, `Handle`, `Pipe`) are rejected. Direct spawn arguments that are not endpoints and spawn
  results remain plain; ownership moves only at the top level, never through
  a handle nested inside a deep value.
  - **Codec.** `emit.lxl` generates `G_XSIZE`, `G_XPUT` and `G_XGET` glue
    (`cellXSize`/`cellXPut`/`cellXGet` in `lib/cell.lxl`). The form is
    pointer-free and 8-byte aligned: scalars are copied in native x86-64 byte
    order and zero-padded to 8 bytes, `str` is a `u64` length plus bytes and
    padding, `[]T`/`[N]T` are a `u64` length plus elements, records are their
    fields in order, and closed types are a `u64` tag plus the variant's
    fields (a niche variant's tag is written explicitly). Boxed records and
    closed types arrive as fresh boxes and owned arrays/strings are rebuilt in
    the receiver's heap. Decode bounds-checks every read and traps on a
    malformed or truncated blob (contained as a Cell fault). This is a native
    x86-64 prototype layout, not a portable wire format.
  - **Ring and transit blobs.** `lxllib_ring_create(cap, arena, epdesc, xdeep)`
    takes a fourth deep flag (mutually exclusive with arena and endpoint
    modes). A deep ring's slot carries a pair, the blob's key-0 mapping
    pointer and its exact length; `lxllib_ring_put/get` refuse a deep ring and
    `lxllib_x_ring_put/get` are its data path, with the closed/full recheck,
    blob validation/ownership move and slot publication or adoption under the
    ring directory lock. `native/cell_xfer.inc` owns a 4096-slot,
    generation-checked transit blob registry: one key-0 mmap per blob, up to
    1 GiB each, with freed mappings reused from a bounded cache. Publish moves
    owner → `RT_RING_TRANSIT`; adopt moves transit
    → receiver Cell; an Rx close/fault drains queued blobs via
    `rt_x_discard_locked`; a Cell's end or fault reclaims blobs it still owns
    via `rt_xfer_reclaim_locked`. No Lexell code runs to release a blob. The
    prototype looks a blob up by scanning the registry under the ring
    directory lock.
  - **Semantics.** A deep send serializes the value into a fresh blob, then
    publishes it. On success the sender's value is consumed (dropped after
    the write) and the receiver decodes fresh heap values and frees the blob.
    On `Full`, `Closed`, `Cancelled` or `Timeout` the blob is freed and the
    original value is returned intact, because the codec only reads it. A blob
    allocation failure (registry full or mmap failure) panics. A fault while
    decoding leaves the adopted blob owned by the faulting Cell so fault
    reclaim frees it without running Lexell drop code.
- **SPSC channels.** `cell.channel[T](cap)` gives top-level `Tx[T]`/`Rx[T]`
  endpoints; at most 1024 live rings, cap rounded to a power of two, at least
  2 and at most `1 << 28`; `send`/`recv` park cooperatively, `trySend`/
  `tryRecv` do not. Dropping closes a side; peer faults surface as
  `Closed`/`PeerFaulted`; rings and directory are key-0 memory (`cell_ring.inc`).
  The control block is four cache lines: the producer line (`head`/`ctail`),
  the consumer line (`tail`/`chead`), read-mostly flags/close/owners, and
  fixed metadata. Plain sends/receives call small `*_plain` entry points; a
  single-task Cell pauses briefly and then waits on the peer index with a
  lazy clock check before parking. Ring directory/wake-slot critical sections
  use a Cell-thread-only crit counter (no `gettid`), while
  the helper-pool and descriptor-table locks keep the tid-checked path.
- **Fault containment and keys.** Up to 14 keys are allocated (`id % n`,
  keeping key 15 unused with AD=1 so PKRU is never 0 on Zen), or
  `NoKeys` with `LXL_CELL_KEYS=0`; worker faults are `MemoryViolation`,
  `Panicked`, `StackOverflow`, `Deadlock` or `Exited`. A fault in a helper,
  in a critical section or during reclamation can still end the process.
  Reclamation quiesces io_uring and helpers before closing marked runtime fds
  (`cell_fds.inc`), reclaiming rings/arena slots and unmapping keyed mappings.
- **Reactor wakeups.** `cell_wake.inc` uses one eventfd per participating
  Cell. The scheduler arms `need_wakeup`/`need_space` and rechecks the ring
  before blocking, with private expedited membarrier or symmetric fences.
  Same-Cell tasks use local readiness scans. Join and cancellation also wake
  the reactor; bounded polling remains the fallback if eventfd setup fails.
  On hardware-wait-capable CPUs a single-wait spin watches the ring index line
  and a multi-wait spin watches the per-Cell `wake_seq` doorbell line (lined
  apart from `waiting_receiver`); wakers bump `wake_seq` instead of the
  eventfd while `waiting_receiver` is set, then revert to eventfd wakeups
  before the Cell blocks.
- **Documented caveats (current subset).** Workers use per-Cell `io_uring` by
  default (with synchronous `IORING_REGISTER_SYNC_CANCEL` quiescence and
  automatic `epoll` fallback, or `LXL_URING=0`); no join timeout and no
  join cycles; nested spawn is allowed; inline channel boxes are at most 64
  bytes (deep-send payloads have no inline size limit); spawn takes a plain
  value, one top-level `Tx[T]`/`Rx[T]` endpoint whose `T` is a sendable
  channel payload, or a `Ports[I, O]` pair (Rx then Tx) with sendable `I`
  and `O`, and a syntactically named function, not closures/function values
  or arbitrary nested endpoints; the result `R` remains plain. Endpoint
  messages carry `Tx` only (no `Rx`, nested endpoint records or value-closed
  variants). The tier-C deep-copy prototype is native x86-64 only, rejects
  nested handles inside deep payloads, has no exposed address/`keyOf` AC4
  verification yet, uses a native x86-64 prototype form (not a portable wire
  format), allows at most 4096 live transit blobs process-wide (one key-0 mmap
  each, up to 1 GiB each), panics on blob allocation failure, and scans the
  blob registry under the ring directory lock. There is no WAL, persistence
  or recovery in this subset; raw `ffi`/C bypasses the fence and keys are not a
  security boundary.
  The worker quiesces and closes its io_uring ring (unmapping its SQ/CQ/SQE
  rings before closing the fd), joins its helpers and closes its epoll and
  helper eventfd separately from tracked descriptors, before reclaiming rings
  and arena slots. Stdio and C-library resources are not tracked.
- **`par.map` is serial** in the cell build and ignores `LXL_PAR`. `gen_rtx.py`
  still generates both runtimes; `rtx_cells.lxl` repeats shared sections (4.2).

## 18. Measured coverage vs pending acceptance

- **Worker fixtures:** `tests/compiler/cells` runs inferred native builds at
  default and `-O`, checked and unchecked, plus a keyless epoll run. Negative
  cases check the diagnostic, including shadow library modules, indirect
  calls and use after move. The two foreign-write fixtures use real unsafe
  FFI stores when at least two keys are available and skip the store otherwise.
- **Stress:** 768 optimized runs across wakeup, reuse, sibling MPK, descriptor
  reclamation and peer panic fixtures passed with keys 0/1/2/15 and both
  allocator modes. The four `ports_` run fixtures (ping-pong, three-worker
  pipeline, same-ring pair and peer fault) passed 3,840 runs across static
  and dynamic linkage, both optimization and allocator modes, the same four
  key counts and default/disabled io_uring. These are correctness checks, not
  timings. `tools/cells/` holds manual checks and benchmark commands.
- **Integrated checks:** the `gate.sh quick` passed all 12 steps after the
  endpoint-message changes too (429 s, 986 conformance, 136 compiler,
  537 library, 78 doc examples, 977 native comparisons at three settings,
  Windows, native/C self-build, kernel). The ordinary generated `rtx.lxl`
  stayed byte-identical to the baseline. Arena fixtures cover the 1 MiB address/CRC
  pipeline, failed send returns, closed-receiver discard, worker fault
  reclamation, zero length, bounds, slot exhaustion, peer-close/fault
  races, use-after-move and ownership/forgery/extern rejection. The 1 MiB
  pipeline passed with 0, 1, 2 and 15 keys; the 4096-slot exhaustion fixture
  passed checked, and the peer-close/panic stress passed 20 consecutive runs
  with leaks checked. The six-way fixture matrix includes default and `-O`,
  checked and unchecked, plus keys-off/`LXL_URING=0`.
- **Manual acceptance checks:** `tools/cells/mesh.lxl` passed with 8 Cells,
  128 tasks each and 1,024 tier-A hops (not the full transferable-reply AC3);
  `tools/cells/reuse.lxl` completed 1,000 rounds of all 31 workers with
  stable fds and mappings; `tools/cells/pingpong.lxl` passed smoke runs with
  0, 2 and 15 keys.
- **Endpoint messages:** `epmsg_*` fixtures cover Ping/Ports request/reply,
  multiple endpoints, `ArenaBuf` replies, failed-send endpoint return, generic
  layout, ownership/rejection diagnostics, Rx-close discard, Tx-close drain,
  reply-held worker panic (`PeerFaulted` on the reply Rx), and sender panic
  with queued requests. `tools/cells/reply.lxl` dispatches 128 requests through
  seven workers with a fresh `Tx[Reply]` in each request and checks totals.
  Positive fixtures passed the six-way matrix, and the four fault/close
  fixtures plus `reply.lxl` passed default/`-O`, checked/unchecked and keyless
  epoll runs; the endpoint fault/close paths also passed 180 repeated checked
  runs across key counts 0/2/15, and `reply.lxl 1000` passed three checked
  rounds at the 1024-ring boundary. Ordinary `rtx.lxl` remains byte-identical;
  seven benchmark binaries and a frozen self-build match the 4b5bd7e6
  baseline compiler. `fault_mixed_reclaim.lxl` faults a worker holding a
  file, listening socket, both port rings, an arena buffer and a blocked child,
  checking stable fds over repeated rounds, arena reuse and all 31 slots.
- **Deep-copy channels:** 28 `deep_*` fixtures (12 positive, 16 rejection
  diagnostics) plus `epmsg_deep_reply.lxl` cover the tier-C prototype. The
  positive fixtures exercise records/arrays/closed types, nested and generic
  heap values, a recursive boxed node list, niche `Option[BoxedClosed]`,
  aliases (field and channel), empty strings/arrays, `Unit`, wide integer
  types, bool and float, closed variants with and without fields, heap-owned
  strings, multi-page blobs (a 90,000-byte string and a 10,000-element
  `[]int`), mutation isolation, failed sends returning the original value
  (`Full`/`Closed`/`Timeout`), sender/receiver fault reclaim, queued close
  drain, deep `Rx`/`Tx`/`Ports` spawn arguments, an endpoint `Tx[U]` with a
  deep reply, a blocked deep send waking as `Closed` with its value intact,
  a blocked deep receive cancelled by dropping its Handle, and 500 blocking
  sends/receives with checksum 250000. The six new fixtures (`deep_edges`,
  `deep_wake`, `deep_large`, `deep_heap_strings`, `deep_blocked_close`,
  `deep_cancel`) passed default and `-O` builds under the default
  environment, `LXL_CHECK=1`, key counts 0/2/15 and `LXL_URING=0` (72 runs);
  the three wake/blocked/cancel fixtures also passed 20 repeated checked runs
  each with keys=2. The whole `tests/compiler/run_tests.py cells` suite
  passed (193 fixtures); `doc_check.py docs/lang/cells.md` passed its 2
  examples. The deep fixtures are native x86-64 only like the rest of the
  subset.
- **Arena views, strings and arrays:** 44 new `arena_*`/`epmsg_arena_kinds`
  fixtures cover `ArenaBuf` `bytes()`/`bytesMut()` (read, write, zero length,
  helper-returned view, worker view, live-view mutation/move rejection),
  `ArenaStr` (content, empty, embedded NUL, a 9,000-byte string, retained
  `clone()`/concatenation after drop and slot reuse, cross-Cell send,
  failed-send handle return, drop), `ArenaArray[int]`, `bool`, `u16` and a copy
  value record containing a fixed array (layouts, zero length, cross-Cell
  send), cloned-view live and move checks, `Ports[ArenaStr, ArenaArray[int]]`,
  endpoint `Tx[U]` replies for both kinds, fault/Rx-close reclaim of owned,
  queued and discarded handles, the shared 4096-slot table with a mixed
  `ArenaBuf`/`ArenaStr`/`ArenaArray` exhaustion and reuse check, and 34
  rejection diagnostics (private `h` forge/field/pattern/drop, clone, copy,
  `ArenaArray[str]` copy constraint, `ArenaArray[ptr]`, record-with-pointer
  and `Unit` element policy including channel rejection, direct spawn
  argument/result, nested record/array/`Option` handles, cloned-view moves,
  and a user `ArenaStr` lookalike not trusted). The new positive fixtures
  passed default and `-O` builds under `LXL_CHECK=0`, `LXL_CHECK=1`, and
  `LXL_CHECK=1 LXL_CELL_KEYS=0 LXL_URING=0` in
  `tests/compiler/run_tests.py cells` (237 root fixtures in total), plus
  targeted default and `-O` `LXL_CELL_KEYS=2` runs; `doc_check.py
  docs/lang/cells.md` passed its 3 examples and ordinary `rtx.lxl` remained
  byte-identical (sha256 `b58209e5...`).
- **Nested Cells:** five `nested_spawn_*` fixtures cover plain and Ports
  children, three levels (48 sequential Cells), parent-fault reclamation of a
  blocked child followed by all 31 slots, and the 32-slot limit/free/reuse;
  static and dynamic pthread probes and repeated triple-depth fault probes
  passed. Do not read this as full M2 or nested-join cycle support.
- **Ring spin window and local benchmarks (2026-12-21):** `rt_poll` now lets
  parked ring and join waits use the adaptive `LXL_SPIN_US` window (design
  8.4), scans ring waits directly each iteration, and skips epoll/io_uring
  polling when only ring waits are parked; `rt_spin_note` has a cell-only
  fast path at the 10 us minimum window. On this Ryzen 7 8745HS host at a
  fixed 3.8 GHz (`bench/tpch/cpu-boost off`: boost=0, `scaling_max_freq`
  3,801,000 kHz, governor/EPP performance; restored to boost=1 afterwards),
  exclusive `~/tpch/.bench.lock`, `taskset -c 4-7`, native `-O`, 1M round
  trips of `tools/cells/pingpong.lxl --pin` took 2.514-2.691 s before the
  change (median 2.654 s, 2.654 us/roundtrip); the final adaptive build took
  302.0-309.9 ms (median 303.9 ms, 303.9 ns/roundtrip, 8.7x lower median
  latency), a fixed `LXL_SPIN_US=10` took 257.5-270.2 ms (median 261.0 ms,
  261 ns), and `LXL_SPIN_US=0` on the final build took 2.672-2.885 s. With
  `LXL_CELL_KEYS=0` adaptive ping-pong took 304.3-311.1 ms (median 310.7
  ms). `tools/cells/worker.lxl 200000 5` (1M messages) improved from
  116.0-121.0 ms (median 117.3 ms, 117 ns/message) to 69.0-72.5 ms (median
  71.5 ms, 71.5 ns/message, 1.6x), and 66.7-71.3 ms keyless. Interleaved
  `perf stat -e cycles:u,instructions:u` over 1M ping-pong round trips
  reported 2.24-2.30B user cycles and 3.01-3.08B user instructions after
  the change, versus 3.34-3.49B cycles and 2.24-2.31B instructions before;
  spinning trades extra user instructions for avoiding sleeps, and
  `cycles:u` excludes sleeping threads' kernel time. Worker 1M messages
  measured 533-549M cycles and 538-544M instructions after, versus
  467-492M cycles and 486-498M instructions before (`perf stat` added wall
  overhead, so wall figures come from the plain runs). The shared host load
  average was 1.1-1.5 during these fixed-clock runs; interleaved A/B ratios
  were consistent. Checked (`LXL_CHECK=1`) runs passed for ping-pong across
  keys 0/2/15 and `LXL_SPIN_US=0/10`, 10 repeated keyed-2 ping-pong runs,
  worker, mesh and `reply.lxl 1000`; the post-change quick gate passed all
  12 steps (427 s, seed fixed point 14,217,851 bytes, 237 cells fixtures,
  986 conformance, 537 library, 79 doc examples, 977 native comparisons at
  three settings). `perf_event_paranoid=2` limits call-graph recording;
  before the spin change, `perf record -e instructions:u` sampled
  `lxllib_ring_get`, `rt_wake_ring_flag`, `rt_poll`, `cell_ringSend`,
  `rt_free` and `lxllib_ring_put`. Ordinary `rtx.lxl` stayed byte-identical
  (sha256 `b58209e5...`). The full transferable-reply AC3 mesh remains open.
- **Two-process context comparisons (fixed 3.8 GHz, 2026-12-21):**
  `tools/cells/process_ref.c` (built with gcc `-O2`, POSIX pipes, one
  write/read syscall per message) runs the same protocols between two
  separate processes as the Cells ping-pong and worker tools, and supplies
  the OS-pipe reference for the 1 MiB pipeline. The design AC6 pipe workload
  is implemented as `tools/cells/pipe.lxl` (Cell 0/1/2 ring, W = 8
  preallocated 1 MiB `ArenaBuf`s, 8 warmup cycles, CRC checked after the
  timed loop); it lives under `tools/cells/` because `bench/**/*.lxl` is the
  compiler identity corpus. On the same fixed-3.8 GHz host, exclusive bench
  lock, interleaved runs:
  * ping-pong, 1M round trips, `taskset -c 4-7`, both sides pinned CPU 4/5:
    Cells 307.6-356.1 ms (median 316.8 ms, 316.8 ns/roundtrip) versus two
    processes 6.135-6.375 s (median 6.255 s, 6.255 us/roundtrip), 19.7x
    lower latency for Cells.
  * worker, 1M messages (`200000 5`), `taskset -c 4,5`, no internal pinning:
    Cells 70.22-72.84 ms (median 70.35 ms, 70.3 ns/message) versus two
    processes 484.6-517.1 ms (median 496.9 ms, 496.9 ns/message), 7.1x
    faster for Cells.
  * 1 MiB pipeline, 1024 chunks (1 GiB logical payload): three-Cell ring
    (Cell 0/1/2 on CPUs 4/5/6) 1.513-2.084 ms (median 1.684 ms, 637.4 GB/s)
    versus two-process OS pipe (`process_ref pipe 1024 1048576`, writer/reader
    on CPUs 4/5) 335.9-390.4 ms (median 365.1 ms, 2.941 GB/s), 217x higher
    logical payload throughput for Cells. The Cells figure moves 8-byte arena
    handles without copying the 1 MiB bytes; the OS pipe copies every byte
    through the kernel. Load average was 2.08-2.11; all counts, checksums and
    CRCs verified and CPU boost was restored to 1 afterwards.
- **Unboxed Tier-A ring fast path (2026-12-21):** `ringSend`/`ringRecv` now
  pass stack `ValSlot`s (via lib-only plain-value `rawAddr`/`rawAt`) and
  `lxllib_ring_get_into`; the runtime plain put/get paths copy only the
  payload size (one `uint64_t` move when size is 8), do no slot `memset` and
  no `rt_alloc`/`rt_free`. Arena/endpoint boxed helpers and deep transit
  blobs are unchanged. The earlier fixed-clock and two-process bullets above
  record pre-unboxed Cells builds. On the same fixed-3.8 GHz setup
  (`cpu-boost off`, `scaling_max_freq` 3,801,000 kHz, exclusive lock,
  `taskset -c 4-7`, load average 0.9-1.2):
  * ping-pong 1M `--pin`: before median 301.9 ms (300.6-336.8, 301.9
    ns/roundtrip), after adaptive median 292.5 ms (292.2-293.2, 292.5
    ns/roundtrip, 3.2% lower); keyless 292.9 ms median; fixed
    `LXL_SPIN_US=10` before median 264.6 ms, after 239.1 ms (10.7% lower).
  * worker `200000 5` (1M messages): before median 69.45 ms (65.95-69.57,
    69.5 ns/message), after median 46.99 ms (43.50-48.94, 47.0 ns/message,
    1.48x); keyless 44.55 ms median.
  * Interleaved `perf stat -e cycles:u,instructions:u`: ping-pong after
    2.159-2.160B cycles and 2.809-2.812B instructions versus before
    2.248-2.258B cycles and 3.018-3.023B instructions; worker after
    320-323M cycles and 492-500M instructions versus before 484-503M cycles
    and 512-528M instructions.
  * `perf record -e instructions:u` profiles have no `rt_alloc` or `rt_free`
    samples: ping-pong top symbols are `rt_wake_ring_ready.isra.0`,
    `__vdso_clock_gettime`, `lxllib_ring_get_into`, `f10_cell_Tx_send`,
    `lxllib_ring_put`, `rt_poll`; worker top symbols are `f9_cell_Tx_send`,
    `lxllib_ring_get_into`, `lxllib_ring_put`, `f7_worker_consume`,
    `f28_cell_ringRecv`, `f24_cell_Rx_recv`.
  * `LXL_NATIVE_IR` and `LXL_NATIVE_MAP` + `objdump -d` for `ringSend` and
    `ringRecv` on int, small value record and small value closed payloads:
    zero `rt_alloc`/`rt_free` calls (all 49 plain instances in the
    `plain_unboxed` IR matrix); boxed helpers retain them only for
    arena/endpoint/deep tiers.
  * The post-change `gate.sh quick` passed all 12 steps (329 s, seed fixed
    point 14,224,088 bytes, 238 cells fixtures; the cell matrix runs every
    positive fixture under `LXL_CHECK=1` with default and `-O`); repeated
    checked ping-pong/worker and `plain_unboxed` keys 0/2/15 stress passed.
    All three generators were run: `rtx.lxl` stayed byte-identical
    (`b58209e5...`), `rtx_cells.lxl` changed (`6af54e7e...`), `rt.lxl` was
    already current; `rtx_win.lxl` was restored after local mingw symbol
    churn with no Windows source change. The 56-byte plain-limit wording in
    this note was reconciled to 64 bytes.
- **In-process C pthread references (fixed 3.8 GHz, 2026-12-21):**
  `tools/cells/thread_ref.c` runs the same three workloads between pthreads in
  one process, using either canonical `pthread_mutex_t` + `pthread_cond_t`
  bounded queues (`--mutex`, default) or lock-free C11 atomic SPSC rings with
  inline slots and pause spinning (`--atomic`); message queues hold values
  inline (no per-message heap allocation), and the pipe variant passes
  pointers to 8 preallocated 1 MiB buffers around a 3-thread ring. Both
  mechanisms passed ASan/UBSan/TSan smoke and repeated correctness runs.
  Fixed-3.8 GHz (`cpu-boost off`, max 3,801,000 kHz, exclusive lock, load
  average 1.1-1.3; Cells and thread_ref pinned CPUs 4/5/6, OS pipe reference
  in the same session):
  * ping-pong 1M `--pin` (`taskset -c 4-7`): Cells median 292.7 ms (292.7
    ns/roundtrip); C mutex+condvar median 6.160 s (6160 ns/roundtrip); C
    atomic SPSC median 224.1 ms (224.1 ns/roundtrip); two-process OS pipes
    median 6.110 s (6110 ns/roundtrip). Cells is 21.0x lower latency than
    mutex threads and 20.9x lower than OS pipes, and 1.31x slower than the
    hand-written atomic spin ring.
  * worker 1M messages (`200000 5`, `taskset -c 4,5`): Cells median 46.59 ms
    (46.6 ns/message); C mutex median 107.42 ms (107.4 ns/message); C atomic
    median 34.04 ms (34.0 ns/message); OS pipes median 498.34 ms (498.3
    ns/message). Cells is 2.31x faster than mutex threads, 10.7x faster than
    OS pipes, and 1.37x slower than the atomic spin ring.
  * 1 MiB pipe, 1024 chunks (1 GiB logical, `taskset -c 4-7`): Cells 3-Cell
    ring median 1.533 ms = 700.6 GB/s; C mutex pointer-ring median 1.381 ms =
    777.3 GB/s; C atomic pointer-ring median 0.116 ms = 9.30 TB/s; two-process
    OS pipe median 335.3 ms = 3.203 GB/s. Cells is 219x faster than the OS
    pipe, 1.11x behind C mutex here, and 13.3x behind the raw atomic pointer
    ring. The C pipe references pass raw pointers with no ownership checks;
    the Cells pipe payload is still the boxed Tier-B `ArenaBuf` path with the
    ring directory lock, a candidate for a later fast path.
- **Runtime performance tuning (fixed 3.8 GHz, 2026-12-21):** the Cells
  runtime and `lib/cell.lxl` were tuned after the tier-A/arena prototypes:
  * The ring control block is now four cache lines. Line 0 packs
    `head`, `tail`, `ctail` and `chead` (one line transfer per direction when a
    full ring exchanges both indexes, instead of two isolated lines
    ping-ponging); lines 1 and 2 hold the sleep flags plus the producer/consumer
    close words (read-mostly, written only for sleep/close); line 3 is fixed
    metadata. `rt_ring_lock` uses a CAS fast path + TTAS backoff, and
    Cell-thread-only locks (ring directory, arena and wake slots) use
    `rt_cell_crit_add_self` (no `gettid`, no locked RMW) while the helper-pool
    and descriptor-table locks retain `rt_cell_crit_add`'s tid check.
  * A single-task Cell with no runnable local task, I/O, jobs or io_uring spins
    directly before parking: one acquire load of the peer index plus `pause`
    per iteration, checking close/cancellation/deadline every 32 iterations and
    reading the clock lazily after the first 32 (only then every 32). The poll
    spin note also skips its extra clock read at the minimum adaptive window.
  * Plain send/receive use small specialized runtime entries
    (`lxllib_ring_put_plain`, `lxllib_ring_get_into_plain`) with 16-byte copy
    fast path and no success-path ring-status store; `Tx.send`/`Rx.recv`
    dispatch non-plain tiers through out-of-line helpers so the hot wrapper and
    stack frame stay small.
  * Arena channel handles now use a stack-slot path
    (`lxllib_ring_put_arena_ptr`, `lxllib_ring_get_arena_into`): the runtime
    validates/publishes the sender's handle and clears its 8-byte source on
    success (suppressing the Lexell drop), and writes the adopted handle into
    the receiver's 8-byte stack slot; no `Pkg[T]` box is allocated or freed for
    arena sends/receives. Endpoint messages and the boxed compatibility entry
    points remain unchanged.
  * `tests/compiler/cells/deep_fault_cleanup.lxl` queued its three messages
    before spawning the faulting worker: the faster worker could receive the
    first message and close the Rx before a later `trySend`, making that send
    legitimately fail `Closed`. The corrected fixture passed 2,000 parallel
    checked runs at `-P 32`.
  Two interleaved fixed-clock sessions (`cpu-boost off`, boost=0,
  `scaling_max_freq` 3,801,000 kHz, ~3.766 GHz current, governor performance,
  exclusive `~/tpch/.bench.lock`, `taskset -c 4-7`; worker `taskset -c 4,5`;
  load average 1.8-5.5) gave these medians/ranges (Cells/C 10 runs except the
  slow mutex/OS-pipe pingpong rows, 6):
  * ping-pong 1M `--pin`: before 292.9 ms (291.2-295.7, 292.9 ns/roundtrip);
    after adaptive 182.7 ms (180.9-214.5; 9 of 10 runs 180.9-186.0, 182.7
    ns/roundtrip, 1.60x lower); fixed `LXL_SPIN_US=10` 181.5 ms; keyless
    `LXL_CELL_KEYS=0` 182.5 ms.
  * worker `200000 5` (1M messages): before 45.44 ms (42.2-47.5, 45.4
    ns/message); after 42.03 ms (40.0-44.3 typical, 35.3 low outlier, 42.0
    ns/message); keyless 39.44 ms median. The worker is memory-bound across
    two cores, so its wall gain (1.08x) is smaller than ping-pong while its
    instruction count falls 1.81x (514.2M -> 284.3M).
  * 1 MiB pipeline, 1024 chunks (1 GiB logical): before 708.4 GB/s (1.516 ms);
    after unboxed arena handles 1898.7 GB/s (0.566 ms, 2.68x).
  * Same-session C references: ping-pong C mutex 6162 ms, C atomic SPSC
    225.7 ms, two-process OS pipes 6420.7 ms; worker 108.9 ms / 32.90 ms /
    504.7 ms; pipeline 775.0 GB/s / 8.51 TB/s / 3.034 GB/s. Cells is now
    1.24x faster than the atomic SPSC ping-pong (33.7x lower latency than
    mutex threads, 35.1x lower than pipes), 2.59x faster than mutex threads and
    12.0x faster than pipes in the worker stream (1.28x behind atomic), and
    2.45x faster than the C mutex pointer ring and 626x faster than the OS pipe
    in the pipeline (4.48x behind the raw atomic pointer ring; the Cells arena
    path still takes the ring directory lock and checks ownership).
  * `perf stat -e cycles:u,instructions:u` medians: ping-pong 2.196B cycles /
    2.790B instructions before vs 1.375B / 823.3M after; worker 339.4M / 514.2M
    before vs 302.5M / 284.3M after. `perf record -e instructions:u` profiles
    of the final binaries show no `rt_alloc` or `rt_free` samples: ping-pong
    is dominated by `rt_wake_ring_wait`, `cell.Rx.recv`, `cell.Tx.send`,
    `rt_ring_get_into_slow` and `lxllib_ring_get_into_plain`; worker by
    `lxllib_ring_put_plain`, `lxllib_ring_get_into_plain`, `cell.Rx.recv`,
    `cell.Tx.send` and the consumer loop; the pipeline by
    `lxllib_ring_get_arena_into`, `rt_ring_put_arena`, `rt_ring_lock.part.0`
    and `rt_wake_ring_wait`.
  * Validation: the final `gate.sh quick` passed all 12 steps (335 s, seed
    fixed point 14,248,808 bytes, 986 conformance, 537 library, 79 doc
    examples, 977 native comparisons at three settings, 521 win64, kernel
    stage 1, native self-build); cell fixtures ran under `LXL_CHECK=1`,
    including the new arena unboxed paths and targeted keys 0/2/15,
    `LXL_SPIN_US=0/10` and `LXL_URING=0` checks. `gen_rtx.py` regenerated
    `rtx_cells.lxl` (sha256 `1d456ccd...`); ordinary `rtx.lxl` stayed
    byte-identical (`b58209e5...`), `gen_rt.py --check` passed, `rt.lxl` was
    already current, and `rtx_win.lxl` was not regenerated because no Windows
    source changed.
- **Hardware cache-line waits and over-subscription guard (2026-12-21):**
  `native/rt.c` now probes `CPUID.7H:ECX[5]` (Intel WAITPKG) and
  `CPUID.80000001H:ECX[29]` (AMD MWAITX) at startup, then executes a
  100-cycle `MONITORX`/`UMONITOR` + `MWAITX`/`UMWAIT` wait on an aligned stack
  line under a temporary `SIGILL` handler that is restored immediately; `#UD`
  or >1,500 TSC ticks leaves the baseline `PAUSE` path in place. `LXL_MWAIT=0`,
  `LXL_CPU=v3` and `LXL_CPU=no-mwaitx` force the fallback. The raw encodings
  are `.byte` sequences (`MWAITX` EAX `0xF0`/ECX `2`/EBX slice; `UMWAIT` EDI
  `1` and EDX:EAX deadline), so the x86-64-v3 build keeps no unguarded
  instructions.
  * `rt_active_cells` (incremented by `rt_cell_enter`, decremented by
    `rt_cell_leave`) is compared with `rt_ncpus` from `sched_getaffinity`;
    unless `LXL_SPIN_US` was explicitly set, an over-subscribed process clamps
    the effective spin window to 1 us in direct ring waits, `rt_poll`, and the
    helper-pool pause spins.
  * Ring lines are separated into producer (`head`/`ctail`) and consumer
    (`tail`/`chead`) lines with flags/owners on line 2 and metadata on line 3;
    `rt_wake_slot` is two 64-byte lines with `waiting_receiver` on line 0 and
    `wake_seq` on line 1 (static-asserted). Direct ring spin and `rt_poll`
    use the mandatory arm -> recheck -> C0-wait sequence after a short
    prompt-reply pause burst; `rt_poll` watches one ring index for a single
    wait and the doorbell for multiple ring/join waits, rearming ring flags
    with membarrier/fence before each multi-wait arm via a non-inlined helper
    so the pause fallback keeps its baseline code shape.
  * `tests/compiler/cells/spin_multiwait.lxl` adds two sibling Cell 0 tasks
    waiting on different rings plus two worker echo Cells; the fixture matrix
    now runs every fixture with `LXL_MWAIT=0` and the new fixture also with
    `LXL_MWAIT=1`, `LXL_CPU=v3` and `LXL_CPU=no-mwaitx`. The fixture passed 20
    repeated default checked runs, 20 over-subscribed (`taskset -c 4,5`)
    checked runs, and the full Cells fixture matrix passed under both the
    default and `LXL_MWAIT=0` environments.
  * Fixed 3.8 GHz (`boost=0`, `scaling_max_freq` 3,801,000 kHz, exclusive
    bench lock, interleaved 10-run plain timings, 3-run `perf stat`, load
    average 0.57): ping-pong 1M `--pin` base 181.93 ms (180.24-213.05) ->
    hardware wait **161.57 ms** (160.13-161.90), `LXL_MWAIT=0` 161.71 ms;
    worker `200000 5` base 41.51 ms (38.96-45.74) -> 43.30 ms (40.66-46.58),
    fallback 43.64 ms; 1 MiB pipe base 1917.4 GB/s (0.560 ms) -> 1820.2 GB/s
    (0.590 ms), fallback 1831.0 GB/s (0.586 ms); delayed-peer
    (`LXL_SPIN_US=1000`) hardware 4.71M cycles / 12.25M instructions vs
    fallback 8.73M / 12.87M. `perf stat` medians: ping-pong 1.353B cycles /
    823.1M instructions before vs 1.198B / 825.4M hardware and 1.198B / 825.2M
    fallback; worker 299.3M / 264.8M before vs 320.5M / 297.6M hardware and
    316.5M / 297.2M fallback. The split monitored lines gain 11% on ping-pong
    and cost about 4% on the worker stream's full-ring exchange; the C0 sleep
    cuts delayed-wait cycles 46% while the probe and opt-out preserve the
    baseline on CPUs without usable waits.
  * Validation: `gen_rt.py --check` passed; `gen_rtx.py` regenerated
    `rtx_cells.lxl` (sha256 `16c5ba3b...`); ordinary `rtx.lxl` stayed
    byte-identical (`b58209e5...`); `seed/lxlc.c` reached a fixed point
    (stage 2 == stage 3 == seed, 14,279,212 bytes) and `seed_check.py`
    rebuilt `out/lxlc` from it. The final `gate.sh quick` passed all 12 steps
    in 335 s (986 conformance, 537 library, 79 doc examples, 977 native
    comparisons at three settings, 521 win64 conformance, kernel stage 1,
    native self-build); the Cells matrix ran all fixtures with `LXL_CHECK=1`,
    `LXL_MWAIT=0` fallback and the additional `spin_multiwait` opt-out
    variants, and the fixture's default/over-subscribed stress runs passed
    40 checked repetitions.
- **Still open:** full acceptance of M2; full AC3 scale (the 8-Cell 128-task
  mesh uses tier-A messages; `reply.lxl` covers request/reply endpoints
  without that task mesh); the remaining AC4 pieces (address/`keyOf`
  assertions on deep copies and general handles inside deep payloads); the
  full gate; and the remaining measurements of section 4.3 (the cell-build
  own-cost matrix and the membarrier/fence A/B).
