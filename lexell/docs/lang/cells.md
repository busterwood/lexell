# Cells (experimental)

Cells are experimental native workers for Linux x86-64: separate OS threads in
one process, each with its own Lexell heap and runtime state, protected by x86
protection keys and communicating over typed single-producer/single-consumer
channels. It is useful to think of a Cell as a **sub-process inside one
process**: it has its own heap, task scheduler, event loop and lifetime, shares
no private memory with other Cells, and cannot receive a pointer, borrow or
`Shared` handle from another Cell. This page is the complete reference for the
currently implemented and compiler-checked prototype. The
[concurrency guide](concurrency.md) explains the model, compares Cells with
tasks and processes, and shows payloads, diagrams and worked examples; the
design record is [design/cells.md](../../design/cells.md), and the module is
[lib/cell.lxl](../../lib/cell.lxl).

The cell runtime is selected automatically by a program that reaches the
`cell` library; `--cells` forces it. It requires the native Linux x86-64
backend: `--c`, `--emit-c`, `--emit-c-json`, `--emit-obj`, `--kernel`,
`--wasm` and `--target win64` refuse a cell program. This is an experimental
worker subset, not the full design: it has plain value channels, paired endpoint
arguments, fault containment, the Exchange Arena handles (`ArenaBuf`,
`ArenaStr` and `ArenaArray[T]` over pointer-free plain copy elements of nonzero
size) with zero-copy borrow views, and a tier-C
deep-copy prototype (native Linux x86-64 only). General handles inside deep
payloads, `Rx` endpoints in messages, and the C backend are not implemented
here.

## A worker and a channel

`cell.channel[T](cap)` returns a `Pipe` with one sending `Tx[T]` and one
receiving `Rx[T]`. A worker receives one endpoint as its argument and returns a
plain value through `join`. A message record `T` may also carry direct
`cell.Tx[U]` fields (up to eight, with `U` a sendable channel payload: plain, an
arena handle or a deep-send type), so a request can include the sending side of
its own reply channel. Sending moves those endpoints to the message; the
receiver gets them as owned fields. The endpoint fields must be top level in a
`value record` with plain other fields, total size at most 64 bytes, and no
explicit drop method. An endpoint field cannot itself contain another endpoint
message, and `Rx` fields in messages are not supported in this prototype.

```lxl
import "cell"

type Job = value record { id: int; n: int }

fn consume(rx0: cell.Rx[Job]): int {
    var rx = rx0
    var total = 0
    var open = true
    while open {
        match rx.recv() {
            Ok(j) { total += j.id * j.n }
            Err(e) {
                match e {
                    cell.RecvError.Closed { open = false }
                    else { panic("worker recv failed") }
                }
            }
        }
    }
    return total
}

fn main() {
    let cell.Pipe{tx: ptx, rx: prx} = cell.channel[Job](4)
    let h = cell.spawn(consume, prx).unwrap()
    {
        var tx = ptx
        tx.send(Job{id: 1, n: 10}).unwrap()
        tx.send(Job{id: 2, n: 20}).unwrap()
    }                                         // dropping tx closes the stream
    let total = h.join().unwrap()
    println("total " + total.toStr())
}
// expect: total 50
```

A request can carry its own reply endpoint:

```lxl
import "cell"

type Request = value record { id: int; reply: cell.Tx[int] }

fn worker(rx0: cell.Rx[Request]): int {
    var rx = rx0
    match rx.recv() {
        Ok(req) {
            let Request{id: id, reply: reply0} = move(req)
            var reply = reply0
            reply.send(id * 2).unwrap()
            return id
        }
        Err(_) { return -1 }
    }
}

fn main() {
    let cell.Pipe{tx: reqTx, rx: reqRx} = cell.channel[Request](2)
    let cell.Pipe{tx: replyTx, rx: replyRx} = cell.channel[int](2)
    let h = cell.spawn(worker, reqRx).unwrap()
    {
        var tx = reqTx
        tx.send(Request{id: 7, reply: replyTx}).unwrap()
    }
    var rx = replyRx
    println("reply " + rx.recv().unwrap().toStr())
    println("worker " + h.join().unwrap().toStr())
}
// expect: reply 14
// expect: worker 7
```

`cell.id()` is `0` for main (Cell 0) and positive for each worker.
`cell.pinSelf(cpu)` pins the calling Cell's thread to a CPU with
`sched_setaffinity`, returning `Err(CellError.System(errno))` when the system
call fails.

## Starting a worker

`cell.spawn(f, arg)` starts a Cell, returns an owned `Handle[R]`, and fails
with `Err(CellError.Spawn)` when the runtime returns no handle.

- `f` must be a syntactically named Lexell function with a body, called
  directly as `cell.spawn(f, arg)`. A closure, a function value, a parameter or
  a local holding a function is refused, as is using `cell.spawn` itself as a
  function value. The compiler reports the error at the call.
- The argument `A` can be plain, a `cell.Tx[T]` or `cell.Rx[T]`, or a
  `cell.Ports[I, O]` containing one input `rx: Rx[I]` and one output
  `tx: Tx[O]`. For example, give a worker the receiving end of a request
  channel and the sending end of a reply channel. The inner payload of an
  `Rx[T]`, `Tx[T]` or `Ports[I, O]` may be any sendable channel payload
  (plain, an arena handle, endpoint message or deep-send type). A direct spawn
  argument that is neither an endpoint nor `Ports`, and the result `R`, must
  still be plain. Endpoint records cannot be returned as `R` or nested in
  another record, array or closed type; `Rx` fields in messages are not
  supported yet.
- On a fault or normal end, a worker also cancels and reaps any live cells it
  spawned before its own resources are reclaimed. Nested cells share the same
  32 process-wide slots.
- Moving an endpoint into `spawn` transfers ownership of that ring side to the
  worker Cell. The worker binds it to a mutable local (for example
  `var rx = rx0`) and drops it to close its side.
- The worker function and everything it can reach may not read or write a
  module `var` or `once` global. This is checked by the compiler at the
  `cell.spawn` call, and the error names the chain of calls and the global.
  `const` tables, string literal blocks and `hash`'s key globals are exempt.
  The library module [`percell`](../../lib/percell.lxl) provides values and
  integer slots private to each Cell (with drop cleanup at Cell end) for
  porting code that used module globals (the browser's CSS/JS caches, library
  open-handle counters and active-VM state use it).
  The same walk refuses Cell-0 process state: signals, `task.workers`/fork,
  `setenv`/`unsetenv`/`chdir`, and the user database.
- Any Cell may start another Cell (nested Cells) as long as a slot is free.
  There are 32 Cell slots in all, shared by Cell 0 and every worker; `spawn`
  returns `Err(CellError.Spawn)` when no slot or thread can be started. A
  worker's `join` and dropped `Handle` work on its own reactor. When a Cell
  ends or faults, it cancels and waits for live children before closing its
  own rings and other resources; a child's result is discarded. Cancellation
  is cooperative, so a child that never parks or checks cancellation can keep
  its parent's cleanup waiting. Do not make a parent wait on a Handle owned
  by its own child.

## Values that cross

A channel payload is one of four kinds:

- **Plain inline data** of at most **64 bytes**: integers, `float`, `bool`,
  `Unit`, `Decimal`, `vector[T]`, fixed arrays `[N]T` of plain values, and
  `value record` or `value closed` types whose fields are all plain and that
  have no `drop` method. A `value closed` type is plain only when every
  variant's fields are plain.
- **An Exchange Arena handle**: `cell.ArenaBuf`, `cell.ArenaStr` or
  `cell.ArenaArray[T]`, where `T` is a pointer-free plain copy type of nonzero
  size (see [Large buffers](#large-buffers)).
- **An endpoint message record**: a `value record` of at most 64 bytes with
  top-level `cell.Tx[U]` fields as described above.
- **A deep-send type** (tier C): `str`, `[]T`, fixed arrays `[N]T` of
  deep-send types, and `value` or boxed `record` and `closed` types without a
  `drop` method whose fields are deep-send. Deep-send types have no 64-byte
  limit; a plain value larger than 64 bytes also uses this tier.

A deep send serializes the value pointer-free into a key-0 transit blob. On
success it consumes the sender's value and the receiver decodes fresh heap
values in its own Cell; the sender's original value stays intact when the send
fails with `Full`, `Closed`, `Cancelled` or `Timeout` (returned inside the
error). Rejected in a deep payload are `ptr`, any borrow or slice, function
types, closures, `box`/`box fn`, interfaces, `rc`/`task.Shared`, types with
`drop`, and nested cell handles (`cell.Tx`, `cell.Rx`, `cell.Ports`,
`cell.ArenaBuf`, `cell.ArenaStr`, `cell.ArenaArray`, `cell.Handle`,
`cell.Pipe`). A type parameter is allowed
until it is concretized, then checked.

The 64-byte limit does not apply to plain spawn arguments or results.
Endpoint message inner `U` may be any sendable payload (including a deep-send
type), while the other fields of an endpoint message stay plain.

## Channels, capacity and closing

A channel is a single-producer/single-consumer ring. `send(v)` parks the
calling task while the ring is full, and `recv()` parks it while the ring is
empty; other tasks in that Cell keep running. `trySend(v)` and `tryRecv()`
never park: they return `SendError.Full(v)` and `Ok(None)` respectively.

- Capacity `cap` must be at least 1. The runtime rounds it up to a power of two
  and never below 2, with a maximum accepted capacity of `1 << 28`
  (268,435,456). A capacity below 1 or above that bound fails, and
  `cell.channel` panics with `cell.channel: cannot create a channel of capacity
  ...`. At most 1024 live rings are supported; creating one when the directory
  is full or when allocation fails also panics. `cell.channel` returns a
  `Pipe`, not a `Result`.
- Dropping a `Tx` closes its sending side: the receiver drains messages
  already queued, then `recv()` gives `Err(RecvError.Closed)`.
- Dropping an `Rx` closes its receiving side: the next `send` gives
  `Err(SendError.Closed(v))`, with `v` returned. `SendError.Full(v)`,
  `Cancelled(v)` and `Timeout(v)` also return the value.
- If a peer Cell faults, its ring sides are closed. A receiver drains what is
  queued and then sees `Err(RecvError.PeerFaulted)`; a sender sees
  `Err(SendError.Closed(v))`.

## Large buffers

Three owned handles share the Exchange Arena, a key-0 area for values that
cross Cells without copying:

- `cell.arenaBuf(n)` allocates `n` bytes (at most 1 GiB) and returns
  `Result[ArenaBuf, CellError]`.
- `cell.arenaStr(s)` copies the bytes of `s` (embedded NULs and exact length
  kept) plus a trailing NUL and returns `Result[ArenaStr, CellError]`. The block
  holds `len(s) + 1` bytes, so the string is at most 1 GiB - 1 bytes.
  `cell.arenaStrAlloc(n)` allocates an `ArenaStr` of `n` content bytes without
  filling it for bulk data copied in slices with `copyAt(at, src)`.
- `cell.arenaArray[T](xs)` copies the elements of `xs` and returns
  `Result[ArenaArray[T], CellError]`. The block holds `count * sizeof(T)` bytes
  (at most 1 GiB). The element type must be a pointer-free plain copy type of
  nonzero size: `ptr` (including a record or fixed array containing one), `str`,
  functions and closures, types with a `drop` method, boxes and interfaces, and
  zero-sized types such as `Unit` or empty value records are refused.

- `b.freeze()` turns an `ArenaBuf` into a `cell.FrozenBuf`: read-only for good,
  and shared. It consumes `b`, so no mutable view remains, and the memory's
  protection is changed, so even a write through `ffi` faults.

The first three are unique private handles (with a private `h: int` field and a
`drop` method). `n < 0` is a panic; allocation failure, a full 4096-slot table
or an oversize request is `Err(CellError.NoMemory)`. An arena handle can cross a
`cell.channel[T]`, be the `I` or `O` of a `cell.Ports[I, O]` handed to a
worker, or be the `U` of a `cell.Tx[U]` field in an endpoint message. It cannot
be a spawn argument directly, a nested field, a plain message field or a join
result. Sending moves the handle and switches its owner; the bytes stay at the
same key-0 address in every Cell. A failed `Full`, `Closed`, `Cancelled` or
`Timeout` send returns the handle intact. Dropping the owner frees the block.

A `FrozenBuf` crosses in the same places, but it has no owner. Each handle is
one hold on the buffer: `f.share()` makes another, a send moves the handle's hold
to the receiving Cell, and a drop releases it. The last release frees the block,
whichever Cell does it, so the Cell that made the buffer may drop its handle, or
end, while others read on. A faulted Cell's holds are released, as are those in
messages nobody will receive. Use it when several Cells read the same bytes:

```lxl-frag
var b = cell.arenaBuf(n).unwrap()
b.fill(byte(1))
let f = b.freeze()
for i in 0..len(txs) { txs[i].send(f.share()).unwrap() }
```
Dropping an `Rx` discards handles queued on that channel, and a faulted worker
releases the handles it owned or held in a queued message.

The methods are:

- `ArenaBuf`: `size()`, `get(i)`, `set(i, v)`, `fill(v)`, `crc32c()`,
  `address()`, `bytes(): &[byte]`, `bytesMut(): mut &[byte]`,
  `intsMut(): mut &[int]`, `i128sMut(): mut &[i128]` and `copyAt(at, src)`.
  `address()` is a numeric address for identity checks, not a pointer.
  `freeze(): FrozenBuf` consumes the buffer.
- `FrozenBuf`: `size()`, `bytes(): &[byte]`, `ints(): &[int]`,
  `i128s(): &[i128]`, `str(): &str` and `share(): FrozenBuf`.
- `ArenaStr`: `str(): &str`, a zero-copy view of the stored bytes whose length
  excludes the trailing NUL; `copyAt(at, src)` fills content bytes allocated by
  `cell.arenaStrAlloc(n)`.
- `ArenaArray[T]`: `items(): &[T]`, a zero-copy slice of the stored elements.

The views are borrows of the owning handle: while a `bytes()`/`bytesMut()`,
`str()` or `items()` view lives, the handle cannot be mutably borrowed or
moved, and a view may be returned from a helper function whose parameter is a
borrow of the handle. `bytesMut()` writes through to the block. A zero-length
buffer or array is valid and gives an empty view. `get`/`set` bounds-check;
using a released handle in `get`/`set` panics, and `bytes()`, `bytesMut()`,
`str()` and `items()` panic on a released handle. A `clone()` or
concatenation of a `str()` view is an owned copy, not an alias of the arena
block; cloning a `bytes()`/`items()` view keeps the same borrow of the handle,
so the handle stays frozen while the clone lives. A handle type is never
accepted inside a deep-send value.

```lxl
import "cell"

fn main() {
    var b = cell.arenaBuf(4).unwrap()
    b.set(0, byte(7))
    {
        let v = b.bytes()
        println("buf " + len(v).toStr() + " " + v[0].toStr())
    }
    {
        let mv = b.bytesMut()
        mv[1] = byte(9)
    }
    let s = cell.arenaStr("arena text").unwrap()
    var xs: []int = [3, 4, 5]
    let a = cell.arenaArray[int](&xs).unwrap()
    println(s.str().clone() + " " + b.get(1).toStr() + " " + a.items()[2].toStr())
}
// expect: buf 4 7
// expect: arena text 9 5
```

The prototype tracks at most 4096 live arena slots process-wide shared by the
three kinds (one mapping each: `arenaBuf` and `arenaArray` at most 1 GiB,
`arenaStr` at most 1 GiB - 1 bytes of string because of its trailing NUL) and
uses no slab cache. It does not support FFI retention of a block while it is
sent or dropped.

## Joins, faults and cancellation

`h.join()` consumes the `Handle`, waits for the Cell to end, and gives
`Ok(R)` or `Err(CellFault)`. `CellFault` is a closed type:

| Fault | Meaning |
|---|---|
| `MemoryViolation { addr; pkey }` | a protection-key fault (`pkey` is the key) or a fault at an unmapped address (`pkey` is `-1`) |
| `Panicked { code; msg; where }` | a trap or `panic`, with the exit code, message and source location |
| `StackOverflow` | the Cell hit its stack guard page |
| `Deadlock { where }` | every task in the Cell is parked with nothing to wake it |
| `Exited(code)` | the Cell called `exit`/`os.quit`; the exit is contained to that Cell |

A worker fault ends that Cell, not the process: the Cell's mappings are
reclaimed and its runtime descriptors and ring sides are closed. Drop methods
do not run for a faulted Cell. A fault in Cell 0 (main) is the process's fault,
as usual.

Dropping an unjoined `Handle` requests cancellation and waits for the Cell to
end, discarding the result; a fault found this way is printed on stderr
(`Lexell: Cell N: ... (not joined)`). Cancellation is cooperative: the Cell's
root task runs until its next parking operation, where waits return
`Err(Cancelled)`, drops run, and the Cell ends. If it parks again after being
cancelled, the runtime forces its unwind. A Cell that never parks does not
observe cancellation, so dropping its `Handle` keeps waiting, as a task that
never parks keeps its scope waiting. On a cancelled task, a parking `send` and
`recv` return `SendError.Cancelled(v)` and `RecvError.Cancelled`; a task
deadline (`task.within`) gives `SendError.Timeout(v)` and `RecvError.Timeout`.
`join` itself is not abandoned partway through.

## Isolation, `LXL_CELL_KEYS=0`, and limits

`cell.isolation()` reports the process's fence as `Isolation.Keys(n)` or
`Isolation.NoKeys`. With protection keys available, the runtime allocates up
to 14 keys (leaving key 15 unused) and assigns each Cell a key by `id % n` (so
Cells share a key when there are more Cells than keys). A worker writing memory
protected by a different key faults with `SEGV_PKUERR`. Its `join` reports
`MemoryViolation` with the fault address and the key that protected it. Workers
sharing a key are not fenced from each other. Each Cell (including workers)
uses its own `io_uring` ring for socket reads and concurrent positioned file
I/O, with automatic fallback to `epoll` and its helper pool (or `LXL_URING=0`).

**This is not a security boundary.** Key 0 and the runtime's shared state
(rings, globals and the C library heap) are reachable by every Cell,
and unsafe `ffi`/C code can bypass the fence. Treat protection keys as fault
containment for accidental cross-Cell writes, not as a sandbox; use separate
processes when the boundary must hold against hostile code.

If the CPU or kernel lacks OSPKE, if key allocation fails, or when the program
is started with `LXL_CELL_KEYS=0`, no keys are allocated:
`cell.isolation()` returns `NoKeys`, Cells still run and channels still work,
but cross-Cell writes are no longer trapped (`pkey` is `-1` on a memory fault).
Faults in Cell 0, on helper threads, while holding runtime locks or during
fault cleanup can still terminate the process. The C backend does not yet
support Cells.

There is no persistence, write-ahead log, checkpoint or crash recovery in this
layer: a faulted Cell's memory is reclaimed and lost, and nothing restarts it.
Keep durable state in your own storage and handle failures at the application
level. The full design's additional pieces, including `Rx` fields inside
messages and the C backend, are not part of this subset. The tier-C deep-copy
prototype has its own limits: at most 4096
live transit blobs process-wide (one key-0 mmap each, up to 1 GiB each; freed
mappings are reused from a bounded cache), its
serialized form is native x86-64 byte order and layout rather than a portable
wire format, nested handles inside deep payloads are refused, and no
address/`keyOf` AC4 verification is exposed yet. A blob allocation failure
panics, and blob lookup scans the registry under the ring directory lock.

## Benchmarks at fixed 3.8 GHz

The manual benchmark tools live in
[`lexell/tools/cells/`](../../tools/cells/README.md): `pingpong.lxl`,
`worker.lxl` and `pipe.lxl`, the in-process C pthread reference
`thread_ref.c` (`--mutex` pthread mutex/condvar queues and `--atomic` C11
atomic SPSC rings) and the two-process POSIX-pipe reference
`process_ref.c`. Every run verifies its checksums, counts or buffer pattern.
The numbers below were measured on 2026-12-21 on an AMD Ryzen 7 8745HS with
native `-O` builds, CPU boost off (`lexell/bench/tpch/cpu-boost off`,
`boost=0`, `scaling_max_freq` 3,801,000 kHz, restored to 1 afterwards), the
exclusive `~/tpch/.bench.lock`, and `taskset -c 4-7` (worker runs on
`taskset -c 4,5`). Cells and the C thread references pin their threads to
CPUs 4, 5 and 6. Medians are from two interleaved fixed-clock sessions on a
shared host (load average roughly 1.8-5.5); the slow mutex and OS-pipe
ping-pong rows have 6 runs, the other Cells and C rows have 10, so treat
them as local comparisons, not guaranteed timings. Full history and command
lines are in [`design/cells.md`](../../design/cells.md) section 18 and the
tools README.

### Optimization progression

| Workload | Before ring spin window | After ring spin window | After unboxing Tier-A | After runtime tuning |
|---|---:|---:|---:|---:|
| ping-pong, 1M round trips (`--pin`) | 2.654 s median (2.514-2.691), 2.654 us/roundtrip | adaptive 303.9 ms (302.0-309.9), 303.9 ns/roundtrip; fixed `LXL_SPIN_US=10` 261.0 ms | adaptive 292.5 ms (292.2-293.2), 292.5 ns/roundtrip; fixed `LXL_SPIN_US=10` 239.1 ms | **182.7 ms median (180.9-186.0 typical), 182.7 ns/roundtrip**; fixed `LXL_SPIN_US=10` 181.5 ms; keyless 182.5 ms |
| worker, 1M messages (`200000 5`) | 117.3 ms median (116.0-121.0), 117 ns/message | 71.5 ms median (69.0-72.5), 71.5 ns/message | 46.99 ms median (43.50-48.94), 47.0 ns/message | **42.03 ms median (40.0-44.3 typical), 42.0 ns/message**; keyless 39.44 ms |

The ring's four-cache-line control block separates the producer's line
(`head` and cached `ctail`) from the consumer's line (`tail` and cached
`chead`), with sleep flags, close words and owners on line 2 and immutable
metadata on line 3. The monitored index therefore sits on a line only its own
side writes, so hardware cache-line monitoring cannot be tripped by local
bookkeeping. A single-task Cell waits directly on the peer index inside the
adaptive/fixed `LXL_SPIN_US` window, reading the clock lazily after the first
32 iterations, before parking. Plain send/receive call small specialized
runtime entries, `Tx.send`/`Rx.recv` dispatch the non-plain tiers out of line,
and copy 8/16-byte payloads with direct moves. Plain values still allocate and
free nothing on the success path; `SendError` is built only on failure.

Arena channel handles now use an unboxed 8-byte stack slot too: the runtime
validates and publishes the sender's handle, clears it on success so the
Lexell drop is a no-op, and writes the adopted handle into the receiver's
stack slot, with no `Pkg[T]` heap box. On the same fixed-clock setup the 1 MiB
pipeline improved from 708.4 GB/s (1.516 ms) to **1898.7 GB/s (0.566 ms)**,
2.68x higher logical throughput; endpoint messages retain the boxed protocol.

### Compared with C threads and processes

All rows use the same protocols and payloads: a 1M-round-trip `int` ping-pong,
1M 16-byte `Msg` records in the worker stream, and 1024 x 1 MiB buffers (1 GiB
logical payload) around a three-thread/Cell ring. The C mutex mode is a
canonical `pthread_mutex_t` + `pthread_cond_t` bounded queue; the C atomic mode
is a hand-written lock-free C11 SPSC ring with inline slots and `pause`
spinning; both store messages inline with no per-message heap allocation. The
two-process mode uses POSIX pipes with one `write`/`read` syscall per message
(or one copied chunk for the pipeline).

| Workload (fixed 3.8 GHz) | Cells | C pthreads: mutex+condvar | C pthreads: atomic SPSC | Two processes: OS pipes |
|---|---:|---:|---:|---:|
| ping-pong, 1M round trips | **182.7 ms** (182.7 ns/roundtrip) | 6.162 s (6162 ns/roundtrip) | 225.7 ms (225.7 ns/roundtrip) | 6.421 s (6421 ns/roundtrip) |
| worker, 1M messages (`200000 5`) | **42.03 ms** (42.0 ns/message) | 108.91 ms (108.9 ns/message) | 32.90 ms (32.9 ns/message) | 504.75 ms (504.7 ns/message) |
| 1 MiB pipeline, 1024 chunks (1 GiB logical) | **1898.7 GB/s** (0.566 ms) | 775.0 GB/s (1.386 ms) | 8.51 TB/s (0.126 ms) | 3.034 GB/s (353.9 ms) |

Cells is 33.7x lower latency than mutex/condvar threads and 35.1x lower than
two-process pipes in ping-pong, 2.59x faster than mutex threads and 12.0x
faster than OS pipes in the worker stream, and 2.45x faster than the C mutex
pointer ring and 626x faster than the OS pipe in the 1 MiB pipeline. Cells is
also 1.24x lower latency than the hand-written atomic SPSC ring on ping-pong;
the atomic spin ring remains the toughest in-process baseline in the worker
stream (Cells is 1.28x slower there) and in the raw pointer pipeline (4.48x
fast). The C pipe references pass untracked pointers around the ring, while
Cells validates handle ownership and can contain faults; the arena pipeline
still serializes handle transfer with the ring directory lock.

### Performance counters

`perf stat -e cycles:u,instructions:u` at fixed 3.8 GHz, before versus after
the runtime tuning (medians over the interleaved runs):

| Workload | Before cycles:u / instructions:u | After cycles:u / instructions:u |
|---|---:|---:|
| ping-pong, 1M round trips | 2.196B / 2.790B | 1.375B / 823.3M |
| worker, 1M messages | 339.4M / 514.2M | 302.5M / 284.3M |

`perf record -e instructions:u` profiles of the final binaries show no
`rt_alloc` or `rt_free` samples. Ping-pong is dominated by
`rt_wake_ring_wait`, `cell.Rx.recv`, `cell.Tx.send`,
`rt_ring_get_into_slow`, `lxllib_ring_get_into_plain` and the ping-pong main
loop; the worker stream by `lxllib_ring_put_plain`,
`lxllib_ring_get_into_plain`, `cell.Rx.recv`, `cell.Tx.send` and the consumer
loop; the 1 MiB pipeline (whose timed loop is small compared with its CRC
checks) by `lxllib_ring_get_arena_into`, `rt_ring_put_arena`,
`rt_ring_lock.part.0` and `rt_wake_ring_wait`. `perf stat` adds wall-clock
overhead, so the timing tables above come from plain runs.

### Hardware cache-line waits and over-subscription

On the same fixed-3.8-GHz setup (AMD Ryzen 7 8745HS, boost off,
`scaling_max_freq` 3,801,000 kHz, load average 0.57, interleaved 10-run plain
timings and 3-run `perf stat` medians), the runtime probes CPUID and a
100-cycle live wait at startup. When AMD `MONITORX`/`MWAITX` (or Intel
`UMONITOR`/`UMWAIT`/`TPAUSE`) passes the probe, a prompt-reply 32-iteration
`pause` burst is followed by an out-of-line C0 sleep on the watched index line
(or the per-Cell `wake_seq` doorbell for multi-wait reactors). `LXL_MWAIT=0`,
`LXL_CPU=v3` and `LXL_CPU=no-mwaitx` select the `pause` fallback; when live
Cells outnumber the affinity CPUs (unless `LXL_SPIN_US` is explicitly set),
the effective spin window clamps to 1 us.

| Workload (fixed 3.8 GHz) | Previous runtime | Hardware-wait runtime | `LXL_MWAIT=0` fallback |
|---|---:|---:|---:|
| ping-pong, 1M round trips | 181.93 ms median (180.24-213.05) | **161.57 ms** (160.13-161.90) | 161.71 ms (160.39-162.64) |
| worker, 1M messages (`200000 5`) | 41.51 ms median (38.96-45.74) | 43.30 ms (40.66-46.58) | 43.64 ms (40.18-45.60) |
| 1 MiB pipeline, 1024 chunks | 1917.4 GB/s (0.560 ms) | 1820.2 GB/s (0.590 ms) | 1831.0 GB/s (0.586 ms) |
| delayed-peer wait, `LXL_SPIN_US=1000` | — | **4.71M cycles / 12.25M instr** | 8.73M cycles / 12.87M instr |

`perf stat` medians for the same binaries: ping-pong 1.353B cycles / 823.1M
instructions before versus 1.198B / 825.4M with hardware waits and 1.198B /
825.2M with `LXL_MWAIT=0`; worker 299.3M / 264.8M before versus 320.5M /
297.6M hardware and 316.5M / 297.2M fallback. The split monitored ring lines
account for ping-pong's 11% latency drop; the worker stream's full-ring
exchange pays one extra cache-line transfer (about 4% wall), while the
hardware C0 sleep cuts the delayed-peer wait's user cycles by 46%. The startup
probe rejects trapping/expensive hypervisor waits, and the fixture matrix runs
every Cells test with both hardware waits and `LXL_MWAIT=0`; the
`spin_multiwait` fixture also covers `LXL_MWAIT=1`, `LXL_CPU=v3` and
`LXL_CPU=no-mwaitx`.
