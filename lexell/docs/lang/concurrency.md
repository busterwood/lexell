# Concurrent code: tasks, Cells and processes

Lexell has three ways to run work concurrently, and none of them uses a lock or
allows a shared-memory data race:

- **Tasks** are cooperative coroutines inside one Cell (one OS thread). They
  park at waits (`task.sleep`, sockets, blocking C calls, channels) and their
  Cell's event loop runs another task. Most servers are built this way.
- **Cells** are **sub-processes inside one process**. On native Linux x86-64,
  each Cell is an OS thread with its own private heap, task scheduler and event
  loop, isolated by hardware memory-protection keys (PKU/MPK). Cells share no
  private memory: they exchange owned messages over typed single-producer/
  single-consumer queues and large buffers through a key-0 Exchange Arena. Use
  Cells for CPU-bound work in one process.
- **Processes** (`task.workers`) are separate address spaces. They share nothing
  and are supervised by the parent process. Use them for multi-core servers and
  for a boundary that must hold against hostile code.

| | Tasks | Cells | Processes (`task.workers`) |
|---|---|---|---|
| Unit | cooperative coroutine | OS thread with its own reactor, heap and tasks | OS process |
| Private memory | one Cell heap, shared by its tasks | one heap per Cell | one address space per process |
| Communication | calls, `Promise`/`Future`, `Shared.with` | typed SPSC channels; Exchange Arena; deep-send values | inherited sockets/listeners, databases, IPC; fork copies memory |
| CPU parallelism | no (one thread) | yes, native Linux x86-64 | yes |
| Isolation on failure | a fault in main ends the process; tasks cancel cooperatively | a worker fault is contained in that Cell (`CellFault`) | contained in that process; the supervisor can restart it |
| Cost and limits | tiny, many tasks | thread + heap/stack; at most 32 Cells and up to 15 protection keys in the prototype | heavier, separate address space |
| Use for | I/O concurrency, servers | CPU-bound work and pipelines in one process | multi-core servers, strong isolation |

Tasks are covered first below; the [Cells](#cells-sub-processes-in-one-process)
section explains the sub-process model, payload rules, lifetimes and limits;
[Several processes](#several-processes) covers `task.workers`. For a complete
request/reply example and every API detail, see [cells.md](cells.md); for the
design record, see [design/cells.md](../../design/cells.md) and
[design/concurrency.md](../../design/concurrency.md). [idioms.md](idioms.md)
sections 9 and 10 show the common patterns. The rules are
[SPEC.md](../../SPEC.md) 16 and 12; the API is
`python3 lexell/tools/libapi.py task` (also `net`, `cell`).

## The model

A task runs until it parks: at `wait`, `task.all`, `task.any`, `task.yield()`,
`task.sleep(ms)`, a `net` call that would block, a blocking extern,
and the end of a scope. The next runnable task then runs, first in first out. A
task that never parks keeps every other task and socket waiting: call
`task.yield()` in a long loop. `main` is the first task. Each task has its own
256 KiB stack (overflow is exit 4); `task.stackLeft()` gives the bytes the
running task has left, for code that recurses as deep as its input (a parser, a
tree walk) to stop with an error of its own first.

## Scopes, tasks and cancellation

`task.scope(f)` runs a closure with a `Scope` and returns when every task
started on it has finished; `task.scoped(f)` is the same for an `f` with a
result. `s.start(fn, arg)` gives a `Future[T]`; `s.spawn(fn, arg)` gives
nothing. A started task first runs when its starter parks. The task function is
a plain `fn(A): T`, `arg` is moved in, and a function with no result is
rejected (`type parameter T cannot be inferred as no result`): return `0`. A
closure cannot move a captured variable into a task, so make the value inside
the scope's closure.

- `f.wait()` and `f.waitFor(ms)` park and give `Result[T, Cancelled]`
  (`Cancelled`, `Abandoned` or `Timeout`). `task.all(fs)` gives the results in
  order; `task.any(fs)` the first to finish, and cancels the rest.
- A `Future` is owned. Dropping it cancels its task, and the scope still waits
  for it. Cancellation is cooperative: the task runs on until it next parks,
  then every wait (`yield` and `sleep` too) gives `Err(Cancelled)` and every
  `net` call fails with `ECANCELED`. Its drops always run. Cancelling a task
  cancels the scopes it has open, and a task started by a cancelled one starts
  cancelled. `task.cancelled()` asks. Ending a scope cannot be cancelled.

```lxl
import "task"

type Guard = record { name: str }

fn (g: mut &Guard) drop() { println("drop " + g.name) }

fn nap(ms: int): int {
    let g = Guard{name: "nap " + ms.toStr()}
    match task.sleep(ms) {
        Ok(_) { return ms }
        Err(_) { return -1 }                  // woken by a cancellation
    }
}

fn main() {
    let first = task.scoped(fn(s: mut &task.Scope): int {
        var fs: []task.Future[int] = []
        append(mut &fs, s.start(nap, 5000))
        append(mut &fs, s.start(nap, 10))
        return task.any(fs).unwrap()          // the loser is cancelled, and any waits for it
    })
    println("first " + first.toStr())
}
// expect: drop nap 10
// expect: drop nap 5000
// expect: first 10
```

## Promises, timers and deadlines

A `Promise[T]` is a future completed by hand: `task.promise[T]()` gives a
`Handoff` with both ends, `complete` never parks, and a promise dropped without
`complete` gives its future `Err(Abandoned)`. `task.within(ms, f)` gives the
calls in `f`, and in the tasks started during it, a deadline: once it passes,
each call that can park returns `Err(Timeout)` (`ETIMEDOUT` for `net`). The
earlier of nested deadlines wins, and the deadline ends with `f`. Timers fire in
the order of their times.

```lxl
import "task"

fn producer(p: task.Promise[str]): int {
    task.yield()
    p.complete("ready")
    return 0
}

fn say(ms: int): int {
    task.sleep(ms)
    println("woke " + ms.toStr())
    return 0
}

fn main() {
    task.scope(fn(s: mut &task.Scope) {
        let task.Handoff{promise: p, future: f} = task.promise[str]()
        s.spawn(producer, p)
        println(f.waitFor(2000).unwrap())
        s.spawn(say, 150)
        s.spawn(say, 50)
        s.spawn(say, 100)
    })
    let r = task.within(30, fn(): Result[Unit, task.Cancelled] { return task.sleep(5000) })
    println(r.unwrapErr().toStr())
}
// expect: ready
// expect: woke 50
// expect: woke 100
// expect: woke 150
// expect: timeout
```

## Shared state: `Shared`, `with`, `Weak`

`task.shared(v)` makes a counted handle, `sh.share()` another, and a handle
passed to a task is moved. The only access is `sh.with(fn(x: mut &T) { ... })`.
No other task runs during `with`, so it is not a lock, and nothing in it may
park: `yield`, `wait`, `sleep`, a `net` call or a blocking extern there
stops the program with exit 13, whether or not it would have parked, and so does
a `with` on a value whose `with` is open (`with` on different values may nest).
`sh.weak()` makes a `Weak[T]` that does not keep the value, and `w.upgrade()`
gives `Some(Shared[T])` while a handle exists. Use it for a pointer back to an
owner, because handles that form a cycle are refused.

```lxl
import "task"

type Parent = record { name: str }
type Child = record { parent: task.Weak[Parent] }

fn release(p: task.Shared[Parent]) {}            // the last strong handle: dropped here

fn main() {
    let p = task.shared(Parent{name: "root"})
    let c = Child{parent: p.weak()}
    match c.parent.upgrade() {                   // Some while a strong handle lives
        Some(sp) { sp.with(fn(x: mut &Parent) { println(x.name) }) }
        None {}
    }
    release(p)
    println(c.parent.upgrade().isSome())
}
// expect: root
// expect: false
```

## Sockets

`net.listen(addr)` (port 0 picks a free port, `localAddr()` tells which),
`accept`, `net.connect`, `read`, `write` and `writeStr` park the task until the
socket is ready. `closeWrite` ends the sending side, and `read` gives `Ok(0)` at
the end of the stream. A write to a closed peer is an error, never `SIGPIPE`.
Unix sockets, `listenReusePort`, name lookup and the `...For` variants that
ignore cancellation (for cleanup) are in `libapi.py net`.

```lxl
import "net"
import "task"

fn serve(ln: net.Listener): int {
    let c = ln.accept().unwrap()             // parks until the client connects
    var buf = array(64, byte(0))
    let n = c.read(mut &buf).unwrap()        // parks until bytes arrive
    c.writeStr("echo: " + strFromBytes(&buf[0..n])).unwrap()
    return n
}

fn main() {
    task.scope(fn(s: mut &task.Scope) {
        let ln = net.listen("127.0.0.1:0").unwrap()
        let addr = ln.localAddr()
        let srv = s.start(serve, ln)         // the listener moves into the server task
        let c = net.connect(&addr).unwrap()  // main is a task too: it parks, the server runs
        c.writeStr("ping").unwrap()
        var buf = array(64, byte(0))
        let n = c.read(mut &buf).unwrap()
        println(strFromBytes(&buf[0..n]))
        println(srv.wait().unwrap())
    })
}
// expect: echo: ping
// expect: 4
```

## Blocking C calls and the helper pool

An extern marked `blocking` ([c-interop.md](c-interop.md)) parks its task while
the C function runs on a helper thread, so other tasks go on. When no other task
could run, it runs at once on the program's thread. `LXL_HELPERS=n` sets the pool
(default 4, at most 64; `0` runs every call on the program's thread), and calls
beyond it queue first in first out. `errno` is the task's. A blocking call is not
a cancellation point: the task waits for it, unless it registered
`task.onCancelCall(f, arg)` with an `f` the C library documents as safe to call
meanwhile (`lib/sqlite.lxl` registers `sqlite3_interrupt`).

## Cells: sub-processes in one process

A Cell is what you get if you take a small process and put it inside an
ordinary Lexell process. It has its own heap and allocator, its own task queue
and event loop, its own output buffers, its own runtime state and its own
lifetime. You start it with `cell.spawn`, wait for it with `join`, or cancel it
by dropping its `Handle`. What it does not have is shared mutable memory.

This is not "threads with channels" in the usual sense. A Cell's heap is
private and its allocator is not synchronized; its tasks are ordinary
cooperative Lexell tasks, and it never needs a lock or an atomic count in user
state. The compiler forbids a pointer, borrow, `rc`, `task.Shared` handle,
function value or closure from crossing a boundary, and the hardware enforces
the heap boundary: on native Linux x86-64, each Cell's heap pages carry a
protection key (PKU/MPK), and a stray access from one Cell into another Cell's
heap traps inside the accessing Cell as a `MemoryViolation` instead of
corrupting the other Cell. A Cell cannot reach another Cell's heap; data moves
only through messages and key-0 blocks whose handles it owns.

It is useful to picture a Cell as a sub-process: it has its own memory,
scheduler, timers, runtime-tracked descriptors and lifecycle, but it lives in
the same address space as the other Cells, so queues are fast and a large
immutable block can be handed over without copying. The price is explicit
communication—moving ownership, copying a message, or handing over an arena
block.

```mermaid
flowchart TB
    subgraph proc["One Lexell process — one address space"]
        subgraph c0["Cell 0 (main)"]
            m0["own heap, tasks, event loop"]
        end
        subgraph c1["Worker Cell 1"]
            m1["own heap, tasks, event loop"]
        end
        subgraph c2["Worker Cell 2"]
            m2["own heap, tasks, event loop"]
        end
        q[("typed SPSC channels<br/>owned messages")]
        a[("Exchange Arena<br/>key-0 bytes, unique handles")]
        m0 -->|"Tx / Rx"| q
        q -->|"Tx / Rx"| m1
        q -->|"Tx / Rx"| m2
        m0 -.->|"move handle"| a
        a -.->|"zero-copy view"| m1
        a -.->|"zero-copy view"| m2
    end
    pku["x86 protection keys (PKU/MPK)<br/>each Cell's heap has its own key; a stray cross-Cell access faults only that Cell"]
    pku -.- m0
    pku -.- m1
    pku -.- m2
```

### Performance

Cells is designed to make safe computational concurrency cheap: a typed
message takes tens of nanoseconds, and a large arena block moves without
copying its bytes. The chart compares Cells with the same workloads implemented
using C pthreads—a mutex/condvar bounded queue and a hand-written C11 atomic
SPSC ring—and two processes over POSIX pipes, all at fixed 3.8 GHz:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexell-cells-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexell-cells-bench-light.svg">
  <img alt="Cells vs C pthreads and two-process OS pipes: latency in nanoseconds and 1 GiB arena pipeline throughput in GB/s at fixed 3.8 GHz" src="../charts/lexell-cells-bench-light.svg">
</picture>

Latency is in nanoseconds (1 µs = 1,000 ns), so lower is better; throughput is
in GB/s, so higher is better:

| Workload (fixed 3.8 GHz) | Cells | C pthreads: mutex + condvar | C pthreads: atomic SPSC ring | Two processes: OS pipes |
|---|---:|---:|---:|---:|
| 1M int ping-pong round trips (ns each) | **183 ns** | 6,162 ns | 226 ns | 6,421 ns |
| 1M 16-byte messages (ns each) | **42 ns** | 109 ns | 33 ns | 505 ns |
| 1 GiB arena pipeline, 1024 × 1 MiB (GB/s) | **1,899 GB/s** | 775 GB/s | 8,510 GB/s | 3.0 GB/s |

Cells is 33.7× lower latency than pthread mutex/condvar queues and 35.1× lower
than two-process OS pipes on the ping-pong; the hand-written C11 atomic SPSC
ring is faster on the throughput rows, while Cells adds typed payloads, handle
ownership and fault containment. Measurements and method are in the
[Cells reference](cells.md#benchmarks-at-fixed-38-ghz) and the
[benchmark tools](../../tools/cells/README.md).

### What a Cell owns and how it starts

Cell 0 is the main thread (`cell.id() == 0`). A worker Cell has a positive id.
Each Cell has its own Lexell heap, scheduler and task queue, timers, output
buffers and the descriptors the runtime opened for it. Cells may create nested
Cells while a slot is free; all share the process-wide limit of **32 Cell slots**
(Cell 0 plus at most 31 workers). The Cell runtime is selected automatically
when a program reaches `cell`, or with `--cells`; it requires the native Linux
x86-64 backend.

`cell.spawn(f, arg)` starts a Cell whose root task runs `f(arg)`. It returns
an owned `cell.Handle[R]`; `cell.pinSelf(cpu)` pins the calling Cell's thread
to a CPU. `f` must be a syntactically named Lexell function
with a body—not a closure, function value or parameter—so the compiler can
check everything it can reach. `arg` is a plain value, one channel endpoint
(`cell.Tx[T]` or `cell.Rx[T]`), or a `cell.Ports[I, O]` pair carrying one
input and one output endpoint; the result `R` is plain. For a long-lived
worker, pass `cell.Ports[I, O]` and keep the matching ends in Cell 0:

```mermaid
flowchart LR
    c0["Cell 0: caller"]
    w["Worker Cell"]
    req[("request ring<br/>Tx[Job] → Rx[Job]")]
    rep[("reply ring<br/>Tx[Reply] → Rx[Reply]")]
    c0 -->|"send Job"| req
    req -->|"recv Job"| w
    w -->|"send Reply"| rep
    rep -->|"recv Reply"| c0
```

`cell.channel[T](cap)` returns a `cell.Pipe` with one `Tx[T]` and one
`Rx[T]`. Capacity is rounded up to a power of two, at least 2, at most
`1 << 28`; there may be at most 1024 live rings per process. `send(v)` parks
the calling *task* while the ring is full, and `recv()` parks it while the ring
is empty; the Cell's other tasks keep running. `trySend` and `tryRecv` never
park. A channel is single-producer/single-consumer: use one channel per
direction, or an endpoint message (below) to carry a per-request reply channel.
Dropping a `Tx` closes that side after queued messages are drained; dropping
an `Rx` makes the peer's next send fail with `SendError.Closed(v)`, returning
the value. If the peer Cell faults, its ring sides close: the receiver drains
what is queued and then sees `RecvError.PeerFaulted`.

### What may cross a Cell boundary

Messages are owned. The compiler's `send` rules check every channel payload
and spawn argument, so a pointer or borrow into a Cell's heap can never be
stored in another Cell's data. There are four payload kinds:

| Kind | Examples | What happens on send |
|---|---|---|
| **A: plain** | ints, floats, `bool`, `Decimal`, `vector[T]`, fixed arrays of plain values, `value record`/`value closed` of plain fields, at most 64 bytes | bytes are copied into the ring slot; no heap pointer crosses |
| **B: arena handle** | `cell.ArenaBuf`, `cell.ArenaStr`, `cell.ArenaArray[T]` | the unique handle moves; the bytes stay at the same key-0 address and the receiver gets a zero-copy borrow view |
| **Endpoint message** | a `value record` of at most 64 bytes with top-level `cell.Tx[U]` fields (up to 8), other fields plain | the `Tx` endpoints move with the message; this is the request/reply pattern |
| **C: deep-send** | `str`, `[]T`, fixed arrays, value/boxed records and closed types without a `drop` method whose fields are deep-send; any plain value larger than 64 bytes | serialized pointer-free into a key-0 transit blob, consuming the sender's value; the receiver rebuilds fresh values in its own heap |

```mermaid
flowchart LR
    s["Sender Cell<br/>value in private heap"]
    r["Receiver Cell<br/>owned value in its heap"]
    arena[("Exchange Arena<br/>key-0 memory")]
    s -->|"tier A: plain, at most 64 bytes<br/>bytes copied into ring slot"| r
    s -->|"tier B: ArenaBuf / ArenaStr / ArenaArray<br/>handle moves; bytes stay put"| arena
    arena -->|"zero-copy borrowed view"| r
    s -->|"tier C: deep-send str / []T / record<br/>serialize to blob, rebuild on receive"| r
```

A deep-send payload rejects `ptr`, borrows and slices, function and closure
types, `box fn`, interfaces, `rc`/`task.Shared`, types with a `drop` method,
and nested Cell handles (`Tx`, `Rx`, `Ports`, `ArenaBuf`, `ArenaStr`,
`ArenaArray`, `Handle`, `Pipe`). A failed send (`Full`, `Closed`, `Cancelled`
or `Timeout`) returns the original value intact. Endpoint messages carry `Tx`
fields only; `Rx` fields in messages are not supported in the current
prototype. The full rules are in [cells.md](cells.md).

### Moving large data without copying: the Exchange Arena

For large or repeated data, copying through tier C is wasteful. The Exchange
Arena is a key-0 area—writable by every Cell—whose blocks are reached only
through unique, owned handles:

- `cell.arenaBuf(n)` — `n` bytes (at most 1 GiB), with `size`, `get`, `set`,
  `fill`, `crc32c`, `bytes(): &[byte]` and `bytesMut(): mut &[byte]`.
- `cell.arenaStr(s)` — owned UTF-8/byte string bytes plus a trailing NUL;
  `str(): &str` is a zero-copy view.
- `cell.arenaArray[T](xs)` — a contiguous array of a pointer-free plain copy
  type `T` of nonzero size; `items(): &[T]` is a zero-copy slice.

A handle is a `value record` with a private handle field and a `drop` method.
Sending one moves ownership; the data stays at the same address and every Cell
sees the same bytes. The borrow views freeze the handle while they live, and a
dropped or released handle is not usable. Allocation failure, a full 4096-slot
arena table or an oversize block is `Err(CellError.NoMemory)`; negative sizes
panic. In this prototype there is no slab cache and no shared read-only
handle: one handle has one owner at a time, and there is no clone/broadcast
API. If several workers need the same immutable bytes, give each a disjoint
block (as LexDB does by splitting a leaf slab by span) or copy the data into
each worker. Passing an arena handle as a channel payload, as the `I`/`O` of a `Ports`
pair, or as the `U` of a `Tx` endpoint transfers ownership; a failed send
returns the handle.

Because the arena is key 0, it is deliberately accessible to every Cell. Its
isolation comes from ownership and the type system, not from protection keys;
a Cell can read or write any arena block whose handle it owns. The protection
keys guard each Cell's private heap.

### Lifetimes, faults and cancellation

A `Handle[R]` is owned. `h.join()` consumes it, waits for the Cell to end, and
returns `Ok(R)` or `Err(CellFault)`. Dropping an unjoined handle requests
cancellation and waits for the Cell to end, discarding its result; a fault
found that way is printed on stderr. `CellFault` distinguishes:

- `MemoryViolation { addr; pkey }` — a protection-key or unmapped-memory fault;
- `Panicked { code; msg; where }` — a trap or panic, with exit code, message and
  source location;
- `StackOverflow`, `Deadlock { where }`, and `Exited(code)` — including
  `exit`/`os.quit` contained to that Cell.

A fault ends that Cell, not the process: the runtime reclaims its heap
mappings, rings and arena handles, closes its tracked descriptors, and lets
the joiner see the fault. Drop methods do not run in a faulted Cell. A fault
in Cell 0 is the process's fault, as usual. Cancellation is cooperative: the
Cell's root task runs until its next parking wait, where waits return
`Err(Cancelled)`, drops run, and the Cell ends; a Cell that never parks
cannot observe cancellation. Nested children are cancelled and reaped when
their parent ends or faults. `join` itself is not abandoned partway through.

```mermaid
stateDiagram-v2
    [*] --> Running: cell.spawn(f, arg)
    Running --> Ended: root task returns
    Running --> Cancelling: Handle dropped
    Cancelling --> Ended: next parking wait unwinds
    Running --> Faulted: panic, trap, bad write, deadlock or exit
    Ended --> Reclaimed: join returns Ok(result)
    Faulted --> Reclaimed: join returns Err(CellFault)
    Reclaimed --> [*]
```

There is no persistence, write-ahead log or automatic restart in this layer: a
faulted Cell's state is reclaimed and lost. Keep durable state in your own
storage and decide at the application level whether to retry or replace a
worker.

### Compiler and runtime checks

The compiler enforces the Cell model at the `cell.spawn` call:

- The worker function and everything it can reach may not read or write a
  module `var` or `once` global (only `const` tables, string literal blocks and
  `hash`'s key globals are exempt). Globals live in Cell 0's heap or key-0 data
  and would race or be unreachable. Pass state in messages instead.
- The same walk refuses Cell-0 process state from a worker: signals, `fork`/
  `task.workers`, `setenv`/`unsetenv`/`chdir`, and the user database. An
  indirect call whose target is not known is refused; calls through function
  values follow every function of that type whose address is taken, plus
  known trampolines.
- `send` and `spawn` type arguments are checked structurally: no `ptr`,
  borrows, slices, `&fn`, `box fn`, interfaces, `rc`, `task.Shared`, types with
  `drop`, or nested Cell handles where they are not allowed. The error names
  the offending field.
- `cell.spawn` derives the process hash key before any worker runs. Workers
  inherit the code and read-only constants, not Cell 0's heap.

A trap in a worker is contained as a `CellFault` rather than unwinding into
the parent. `LXL_CHECK=1` checks each Cell's own object count and the
process-wide arena/transit counts independently, so a leaked object in a
worker is still a leak. `cell.isolation()` reports `Isolation.Keys(n)` or
`Isolation.NoKeys` for the process's fence. `LXL_CELL_KEYS=0` (or a CPU/kernel
without OSPKE) disables the protection-key fence: Cells and channels still
work, but `cell.isolation()` reports `NoKeys` and a cross-Cell write is no
longer trapped. With keys available, up to 15 keys are allocated and Cell `c`
uses `keys[c % n]`, so Cells sharing a key are not fenced from each other.

Cells are **not a security boundary**. Key 0, the runtime rings, the arena and
the C library heap are reachable by every Cell, and unsafe `ffi`/C code can
bypass the fence. Treat protection keys as fault containment for accidental
cross-Cell writes, not as sandboxing; use separate processes when the boundary
must hold against hostile code. The worker subset is experimental: native
Linux x86-64 only (`--c`, `--emit-c`, `--emit-c-json`, `--emit-obj`, `--kernel`,
`--wasm` and `--target win64` refuse a Cell program); workers are currently
epoll-only; it has 32 Cell slots, up to 15 keys, at most 1024 rings, 4096 live
arena slots and 4096 live transit blobs; it has no shared read-only arena handle,
broadcast channel, `select`, `Rx` endpoints in messages, or cross-Cell
durability. Some prototype limits are detailed in [cells.md](cells.md); the
benchmark comparisons and protection-key machine facts are in
[design/cells.md](../../design/cells.md).

### Using Cells

Use Cells when the work is CPU-bound and belongs in one process:

- Split work into coarse chunks (a batch of rows, a range of pages, a large
  immutable buffer), not one message per row or element. Message overhead is
  tens of nanoseconds; copying dominates if you send many small messages.
- Create a small pool of long-lived workers once, keep both channel ends alive,
  and send batches to them. A lazy pool that starts only when the workload is
  large enough keeps single-threaded and small-database paths at zero extra
  threads. LexDB does this with a process-wide Worker Cell pool shared by
  storage and query work; its `LXL_WORKERS` setting (default `min(CPUs - 1,
  31)`, `0`/`1` inline) is a LexDB convention, not part of `cell.lxl`.
- Keep workers free of shared globals; pass configuration, tables and job
  descriptors as message data or arena blocks. Use `cell.ArenaStr` or
  `cell.ArenaBuf` when one worker needs a large immutable block without a
  copy; split the block into per-worker spans if several workers need parts of
  it.
- Prefer plain values and small records for control messages, and deep-send
  records when convenience matters more than one extra copy. For a persistent
  worker, use `cell.Ports[I, O]` so requests and replies reuse the same ring.
- Handle `CellFault` and `CellError` at the level that owns the work. A failed
  worker is isolated, but its state is gone; fall back to serial work or start
  a replacement if the job is idempotent.

This complete example starts one persistent worker Cell, sends four jobs over
`cell.Ports[Job, Reply]`, receives the replies in order, closes the request
channel, and joins the worker:

```lxl
import "cell"

type Job = value record { lo: int; hi: int }
type Reply = value record { sum: int }

fn sumRange(lo: int, hi: int): int {
    var s = 0
    for i in lo..hi { s += i }
    return s
}

fn worker(ports0: cell.Ports[Job, Reply]): int {
    let cell.Ports{rx: rx0, tx: tx0} = move(ports0)
    var rx = rx0
    var tx = tx0
    var served = 0
    while true {
        match rx.recv() {
            Ok(j) {
                tx.send(Reply{sum: sumRange(j.lo, j.hi)}).unwrap()
                served += 1
            }
            Err(_) { return served }                 // the request Tx was dropped
        }
    }
    return served
}

fn main() {
    let cell.Pipe{tx: tx0, rx: rx0} = cell.channel[Job](4)
    let cell.Pipe{tx: rtx, rx: rrx0} = cell.channel[Reply](4)
    let h = cell.spawn(worker, cell.Ports[Job, Reply]{rx: rx0, tx: rtx}).unwrap()
    var rrx = rrx0
    var total = 0
    {
        var tx = tx0
        for i in 0..4 {
            tx.send(Job{lo: i * 10, hi: i * 10 + 10}).unwrap()
            total += rrx.recv().unwrap().sum
        }
    }                                                // dropping tx closes the worker's input
    println(total.toStr() + " " + h.join().unwrap().toStr())
}
// expect: 780 4
```

For an arena block that moves through Cells without copying its bytes:

```lxl
import "cell"

fn main() {
    var b = cell.arenaBuf(4).unwrap()
    b.set(0, byte(7))
    let s = cell.arenaStr("arena text").unwrap()
    var xs: []int = [3, 4, 5]
    let a = cell.arenaArray[int](&xs).unwrap()
    println(b.get(0).toStr() + " " + s.str().clone() + " " + a.items()[2].toStr())
}
// expect: 7 arena text 5
```

`cell.spawn`, channels, endpoint messages and the Exchange Arena cover the
current native prototype; see [cells.md](cells.md) for every variant, error
type and prototype limitation, and [lib/cell.lxl](../../lib/cell.lxl) for the
API signatures.

## Signals

No Lexell code runs in a signal handler. A signal means one of three things,
and each has its own form (design/signals.md):

| The signal says | Signals | Use |
|---|---|---|
| stop what you are doing | `SIGINT`, `SIGTERM`, `SIGHUP`, `SIGQUIT` | `task.cancelOn(sigs)` (the whole program) or `task.cancellable(sigs, f)` (only `f`): cancellation, drops do the cleanup |
| something you started has finished | `SIGCHLD`, `SIGALRM` | nothing: `proc.Child.wait`, `proc.adopt(pid).wait()`, `task.sleep`, `task.within` |
| do this, the world changed | `SIGUSR1`, `SIGWINCH`, `SIGHUP` as reload, `SIGTSTP` | an inbox: `task.signals(sigs)`, then `recv`, `tryRecv`, or `io.poll(fds, ms, inbox.mask())` |

A mask is 64 bits (`io.poll`'s `sigMask` is a `u64`), so any signal from 1
to 64 that a program may handle works, the real-time signals (SIGRTMIN to
SIGRTMAX: 34 to 64 under glibc) included; `SIGKILL`, `SIGSTOP` and the
faults are a panic. A signal has one owner (an inbox or `cancelOn`): asking
for it again is a panic from `signals`/`cancelOn`, and
`Err(SignalError.Busy(sig))` from `trySignals`/`tryCancelOn`, which take
nothing when they fail and report `Unwatchable(sig)` or `System(errno)`
instead of panicking.

After `cancelOn`, every wait gives `Err(Cancelled)` and main unwinds; when it
returns, the process dies of the signal, as a C program would, unless it ends
with `os.quit(code)`. A loop that never parks calls `task.checkpoint()`.

```lxl
import "task"
import "os"

extern "c" fn kill(pid: i32, sig: i32): i32

fn main() {
    let r = task.cancellable(&[task.SIGINT], fn(): int {
        let k = kill(i32(os.pid()), i32(task.SIGINT))   // as if Ctrl-C were pressed
        var n = 0
        while task.checkpoint().isOk() { n += 1 }       // a calculation that never parks
        return n
    })
    match r {
        Ok(_) { println("finished") }
        Err(i) { println("interrupted by " + intToStr(i.sig)) }
    }
    let inbox = task.signals(&[task.SIGUSR1])
    let k = kill(i32(os.pid()), i32(task.SIGUSR1))
    println("got " + intToStr(inbox.recv().unwrap()))
}
// expect: interrupted by 2
// expect: got 10
```

`task.ignore(sig)` and `task.defaultAction(sig)` set dispositions;
`task.disposition(sig)` reads one (`Default`, `Ignore` or `Caught`) and
`task.isIgnored(sig)` asks whether it is SIG_IGN, e.g. inherited from a
shell's `&` job. `task.stopSelf()` stops the process (a full-screen program
restores the terminal first). A program that forks itself calls
`proc.prepareExec()` in the child before exec, and waits for it with
`proc.adopt(pid)`.

## The event loop

The native backend reads sockets and positioned file I/O through io_uring.
`LXL_URING=0`, or a kernel without it, gives epoll and the helper pool instead;
only CPU time and latency change (the gate runs the library tests both ways).
Before sleeping with tasks waiting for I/O the loop polls: `LXL_SPIN_US=N` polls
a fixed N microseconds, `0` never, `aN` adapts up to N (the default adapts up
to 50).

## Stops

| Exit | Meaning | Look for |
|---:|---|---|
| 13 | a park inside `Shared.with`, or a nested `with` on one value | the message names the `with` and the call |
| 14 | deadlock: every task is parked, no socket is waited on, no timer is pending | a promise nobody completes, tasks waiting for each other; the line is the call that found nothing to run |
| 15 | `task.workers` could not fork safely: a helper pool has started or a Cell has been spawned, another task exists, or the loop holds a socket or signal watch | call `workers` first in `main`; make the listener before it |

```lxl
import "task"

fn main() {
    let task.Handoff{promise: p, future: f} = task.promise[int]()
    println("waiting")
    println(f.wait().unwrap())            // p is alive and nobody will complete it
}
// expect: waiting
// exit: 14
```

A task parked in `sleep` or on a socket is not a deadlock, nor is a program
with a signal bound to cancellation (`cancelOn`, `cancellable`): it waits for
the signal.

## Several processes

`task.workers(n, f)` forks `n` processes and runs `f(i)` in process `i`. The
caller supervises them and runs no task: it restarts a crashed worker with a
backoff, gives up after too many crashes (`Err(GaveUp)`), and drains on
`SIGTERM`. `task.workersWith` takes a `WorkerPolicy`, `task.terminated()` waits
for the request to stop, and `task.workerReady()` marks a worker started.
Workers share no memory. Make a listener before the call to share one accept
queue (`let ln = net.listen(addr)`, then `task.workers(4, fn(i: int) { serve(&ln, i) })`).
`cmd/httpd.lxl` is the worked example; SPEC 16 has the signal functions and the
supervisor's rules.

Processes and Cells solve different parts of scaling. Processes give a separate
address space, an independent crash domain and a supervisor that can restart a
worker; Cells give cheap typed queues and zero-copy large-buffer handoff inside
one process, with hardware fault containment for accidental cross-Cell writes.
You cannot mix them after a Cell exists: `task.workers` refuses to fork once a
Cell has been spawned (exit 15), so create worker processes before spawning any
Cell. Use processes for a boundary that must hold against hostile code or for
scale-out behind a shared listener; use Cells for CPU-bound work inside one
process.
