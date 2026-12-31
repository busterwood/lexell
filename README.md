# Lexell

Lexell is a memory-safe language that compiles in milliseconds and produces small, fast native executables. Like Rust, it rules out the memory errors behind many of the security holes in C and C++ programs, and it does so without a garbage collector. Unlike Rust, the compiler is ~4.8 MB (4.80 MB, or 4.69 MB with `--strip`, or 4.36 MB with `-Os`), rebuilds itself in ~1.62 s, and needs no lifetime annotations.

- **Memory safe, without a garbage collector.** Every value has one owner, and the compiler checks that a borrow never outlives what it borrows, so there is no use after free and no double free. Memory is released as soon as its owner goes away: no collector, no pauses, and a small footprint (2–31 MB peak across 19 of 20 benchmarks, where the JVM takes 43 MB–2.3 GB). Reference counting is there when you ask for it (`rc T`).
- **No nulls, no unchecked memory access.** A value that may be missing is an `Option`, and the compiler makes you handle the missing case. Indexes are bounds-checked, and integer overflow stops the program instead of wrapping silently. There is no pointer arithmetic and no `unsafe` block; the only unchecked code is a call into a C library declared `extern`, which the standard library wraps.
- **No data races, and no shared-memory threads.** A server handles thousands of connections as cooperative tasks on one thread, written as plain sequential code, with no locks, atomics or `async`. For CPU-bound work inside a native Linux x86-64 process, **Cells** are sub-processes within a process: each has its own private heap, task scheduler and event loop, protected by hardware memory-protection keys, and they communicate only through typed, lock-free single-producer/single-consumer ring buffers and a shared Exchange Arena. For multi-core servers and stronger isolation, run separate processes that share nothing, as nginx does, so adding cores adds no locks and no contention (see [concurrency](#concurrency-the-right-tool-for-each-problem)).
- **A quick feedback loop.** Hello world compiles in 26.0 ms, against 52.4 ms for Rust, and the nine benchmark programs in 241.5 ms, against 4.48 s (at fixed 3.8 GHz).
- **Small, fast executables.** The compiler writes Linux executables directly (with experimental Windows x64 cross-compilation via `--target win64`). Hello world is 22 KB, against Rust's 330 KB, and the generated normal (scalar) code is faster than Rust's on 17 of the 19 [benchmarks](#performance) they share (with the remaining two within 7–12%).
- **Built for modern Linux, without legacy baggage.** Rather than targeting decades-old baselines, the native backend assumes Linux `x86-64-v3` (AVX2, BMI2, CRC32C) out of the box with built-in explicit `vector[T]` SIMD types, and the event loop uses `io_uring` natively for sockets and files with an automatic `epoll` fallback on older kernels or restricted containers.

These guarantees come from the language's rules and the compiler's checks. They have not been formally proved, and the compiler is young, so treat it as you would any new toolchain.

Lexell is aimed at command-line tools and database-backed services. It has a built-in 38-digit decimal type and clients for PostgreSQL, SQL Server, Oracle, SQLite and Redis. [LexDB](#lexdb), a SQL database server written in Lexell, is its largest program.

I wanted the quick edit–compile–run loop I remember from Turbo Pascal, with runtime performance competitive with established native toolchains. The [benchmarks](#performance) compare compile time and generated code with Rust, and the regex, JSON, jq, Markdown, decimal and command-line programs with their usual external tools.

**In active development.** The language and library APIs may change. You can try it today from a source checkout.

[Performance](#performance) · [Concurrency](#concurrency-the-right-tool-for-each-problem) · [Quick start](#quick-start) · [LexDB](#lexdb) · [LexWeb](#lexweb) · [LexView](#lexview) · [LexJS](#lexjs) · [LexKernel](#lexkernel) · [LexFS](#lexfs) · [LexDesk](#lexdesk) · [LexPlex](#lexplex) · [LexWatch](#lexwatch) · [Why I built Lexell](#why-i-built-lexell) · [Documentation](#documentation)

## Performance

Measured on an AMD Ryzen 7 8745HS running Linux 7.2 at a fixed 3.8 GHz clock (`cpu-boost off`, [PERFORMANCE.md](PERFORMANCE.md) refreshed 10 December 2026; HTTP sections updated after subsequent HTTP/1.1 and HTTP/3 optimizations; compile-time, compiler binary-size, and LexDB Worker-Cells TPC-H/ClickBench sections refreshed 25 December 2026). Full tables, caveats and reproduction steps are in the [performance report](PERFORMANCE.md) and [LexDB performance](lexell/docs/lexdb/performance.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-compile-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-compile-light.svg">
  <img alt="Lexell vs Rust compile time and executable size at fixed 3.8 GHz" src="lexell/docs/charts/lexell-compile-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-http-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-http-light.svg">
  <img alt="Lexell HTTP/1.1, HTTP/2, and HTTP/3 throughput vs Rust, Go, and Node.js at fixed 3.8 GHz" src="lexell/docs/charts/lexell-http-light.svg">
</picture>

| Area | Headline result (fixed 3.8 GHz) | Details |
|---|---|---|
| Compile time | Hello world in 26.0 ms (2.0× faster than Rust); 9-program suite in 241.5 ms (18.6× faster) | [PERFORMANCE.md](PERFORMANCE.md) |
| Generated code (`-O`, scalar) | Ahead of Rust on **17 of 19** shared normal benchmarks (`alloc` 20×, `matmul` 2.8×, `interp` 1.7×, `bitpack` 1.7× faster; within 7–12% on the remaining 2); ahead of warmed-up Java on 15 of 20 (`bitpack`/`closures` 2.7×, `interp` 2.6×, `alloc` 1.7× faster) | [PERFORMANCE.md](PERFORMANCE.md) |
| Explicit SIMD (`vector[T]`) | Up to 3.65× faster than scalar Lexell; ahead of Rust `unsafe` AVX2 on **2 of 5** (`sieve_vec`, `array_vec`) and within 0–2% on 2 more (`bitpack_vec`, `dot_vec`); ahead of Java Vector API on **3 of 5** (`bitpack_vec`, `sieve_vec`, `array_vec`, within 7% on `dot_vec`/`matmul_vec`) | [PERFORMANCE.md](PERFORMANCE.md) |
| Peak memory | 2–31 MB across 19 of 20 benchmarks (vs. 43 MB–2.3 GB on the JVM) | [PERFORMANCE.md](PERFORMANCE.md) |
| HTTP/1.1, HTTP/2 & HTTP/3 server | Up to 172.7k req/s HTTP/1.1, 245.0k req/s (`h2c`), 228.4k req/s HTTP/2 TLS, and 181.4k req/s pure-Lexell HTTP/3 (QUIC v1) on 1 core — **faster than Go across every case (`1.34–6.50×`), faster than Node.js on HTTP/1.1 (`1.45–1.63×`) and `10 × 10` HTTP/2 (`3.10–3.38×`), and faster than Rust `hyper`/`quinn` across all HTTP/1.1 client counts (`1.05–1.24×`), HTTP/2 `1 × 1`/`10 × 10` (`1.00–1.07×` at `6.0 MB` vs `7.6 MB` TLS RSS), and HTTP/3 `1 × 1`, `1 × 100`, and `10 × 10` (`1.03×`, `1.00×`, `1.08×` at `5.1–5.9 MB` vs `7.5–9.6 MB` RSS)** | [PERFORMANCE.md](PERFORMANCE.md) |
| Pure-Lexell TLS 1.3 (PQ) | **1,355 full `X25519MLKEM768` handshakes/s (`501 µs` client CPU) — 1.10× faster than OpenSSL 4.1.1's 1,234 (`550 µs`)**; **1,590 MB/s bulk 1 GiB GET (`1.15×` curl)**; 73.0k–118.8k keep-alive HTTPS req/s (`4.40×` curl) | [PERFORMANCE.md](PERFORMANCE.md) |
| CLI tools & parsers | Faster than Go's `regexp`, `jq`, `eza`, GNU `grep` (within 7% of `rg` at 0.56× instructions), multi-threaded GNU `sort` (**3.07× faster**), `cmark` on repo Markdown & spec examples, Python/Node JSON, and Go `encoding/xml` on XML serialization/attribute-heavy workloads | [PERFORMANCE.md](PERFORMANCE.md) |
| 38-digit `Decimal` | Faster than .NET `Decimal` on every operation (up to 6.6×) and Java `BigDecimal` on 9 of 10 (up to 5.3×) | [PERFORMANCE.md](PERFORMANCE.md) |
| LexDB vs. PostgreSQL 18 | **1.98–2.31× faster** than 4-core PostgreSQL on TPC-H and ClickBench warm via Worker Cells (**42/43** ClickBench warm faster; **1.10–2.95×** disk-cold), **2.37×** JSONBench (1M) on one core warm (**6.62×** disk-cold), **1.96×** building JSON from tables (geomean; 9/10 level or ahead), **2.69–2.79×** durable updates (`pgbench`), **1.45×** 4-core OLTP reads via 3 replicas | [LEXDB.md](LEXDB.md) · [full report](lexell/docs/lexdb/performance.md) |
| LexJS (JavaScript engine) | **Beats V8 JIT on all 3 JS suites**: **76,394** Octane 2.0 geomean (**100.4%** of V8 JIT, **1.90×** SpiderMonkey 140, **21.0×** QuickJS); **134.1 ms** SunSpider 1.0.2 (**1.13×** faster than V8 JIT, 17/26 wins); **6.43 ms** AreWeFastYet (**1.02×** faster than V8 JIT, **2.35×** SpiderMonkey) in **105,526 LOC** / **4.6 MB** CLI | [LEXJS.md](LEXJS.md) |
| LexWeb (web browser) | **20/20 Speedometer 3.1** (**Score 6.65**, `150.38 ms` geomean at fixed 3.8 GHz vs Chromium 159 V8 `27.13` / `37.36 ms`); ~9–20 MiB reading tabs, **0.00** idle CPU wakeups/s, **~20 MB** total across 5 binaries | [LEXWEB.md](LEXWEB.md) |
| LexFS (post-quantum CoW FS) | Full CNSA 2.0 (ZFS-style Indirect ZIL + 2-vCPU lock-free Crypto Worker Cell: stitched VAES-512/VPCLMULQDQ `AES-256-GCM` + 8-way AVX-512 `SHA-384` + `ML-DSA-87` overlapped behind Barrier 1 + zero-copy `ArenaBuf` `PageCache`) in **14.5K engine LOC** (0 borrow warnings): beats unencrypted C `ext4` on **4 workloads** — `Create 4K+fsync` (`681.4 µs` P50 / `1,351.5 µs` P99, **3.06×** tighter P99), warm `Seq Read 4M` (`11,678` vs `11,283 MB/s`), and `stat()` (`1.2` vs `1.8 µs`), hitting **95.3%** of unencrypted `ext4` cold read (`5,076` MB/s) & **94%** of `ext4` random sync write (`1,497` IOPS); outperforms tuned KVM `btrfs` by **1.06×–2.67×** (**`778.2`** vs `424.3 MB/s` `Seq Write 4M+fsync`, **1.83×**, **29.4×** initial Core v1; `2.40×` `Create 4K+fsync`, `2.67×` `Rand Write 8K+fdatasync`, `1.53×` cold read, `1.63×` `readdir`) with **1.11M IOPS** (`0.7 µs`) random 8K reads; beats bare-metal Linux 7.3 `btrfs` on cold 4M read (**1.84×**) | [LEXFS.md](LEXFS.md#performance-and-benchmarks) |
| lxa coding agent | **25 MB** peak over a real DeepSeek session with 5 subagents at once; **94.5 MB** with 20 subagents each making 60 tool calls (OpenCode 2.4.4: about 410 MB idle) | [LXA.md](LXA.md) |

Where others are ahead: Rust leads on floating-point (`nbody`), byte tokenizing (`tokens`), `matmul_vec` (plus `dot_vec` at +2%), single-connection multiplexed HTTP/2, and HTTP/3 `1×10` (+5%); Java leads on allocation-heavy microbenchmarks (`lists`, `trees`, `strings`), scalar `matmul`, `enum_eval`, and `matmul_vec`/`dot_vec` (+7%); Node.js leads on single-connection `1×100` HTTP/2; PostgreSQL leads on single-process multi-threaded reads and high-concurrency multi-statement read-write transactions. See the linked reports for the full breakdown.

## Concurrency: the right tool for each problem

Lexell has three concurrency tools, each aimed at a different problem. None of them uses a shared-memory threading model, locks, atomic user data or data races:

- **Problem: thousands of connections mostly waiting on I/O.** Solution: **tasks**—cooperative coroutines on one thread, with handlers written as plain sequential code. A task parks at a wait and the event loop runs another task; there is no `async`/`await` and nothing to lock.
- **Problem: CPU-bound work that needs more cores inside one process.** Solution: **Cells**—sub-processes inside one process, each with its own private heap, coroutines and event loop, protected by x86 memory-protection keys and communicating only over typed, lock-free SPSC ring buffers (and a key-0 Exchange Arena for moving large buffers). The compiler forbids shared pointers, borrows, `Shared` handles and closures across the boundary; a stray cross-Cell write faults only the Cell that made it.
- **Problem: a service needs more cores, separate crash domains, or a hard security boundary.** Solution: **processes**—separate address spaces started with `task.workers`, sharing nothing behind a shared listener, with a supervisor that restarts crashed workers.

### Problem: waiting on I/O — solution: tasks on one thread

A Lexell server runs each connection as a lightweight task on one thread, and you write the handler as plain sequential code. When a task waits for a socket, a database reply or a timer, it parks, and the event loop runs another task until the reply arrives. There is no `async` or `await` to write, and a function that waits looks like any other function.

Only one task runs at a time, and a task can only be switched out where it waits. Code between two waits cannot be interrupted, so there are no data races and nothing to lock: no mutexes, no atomics, no lock ordering.

A task parks on I/O and the event loop runs another task on the same thread:

```mermaid
sequenceDiagram
    participant T1 as Task 1 (GET /orders)
    participant EvLoop as Event Loop (1 thread, io_uring)
    participant T2 as Task 2 (GET /orders)
    participant DB as Database Socket

    T1->>EvLoop: c.conn().query(...) — parks on I/O
    EvLoop->>DB: submit async read/write via io_uring
    rect rgba(9, 105, 218, 0.14)
        EvLoop->>T2: resume Task 2 on the same thread
        T2->>EvLoop: send response / wait for next request
    end
    DB-->>EvLoop: io_uring completion ready
    EvLoop->>T1: resume Task 1 with rows — zero locks
```

Tasks hide I/O latency on one core; when the work itself is CPU-bound, use Cells below.

### Problem: computational work — solution: Cells

When the work is CPU-bound—analytical scans, compression, parsing, encoding—a single thread is not enough, but ordinary shared-memory threads would bring back locks, atomic reference counts and data races. **Cells** are Lexell's solution for safe computational concurrency inside one native Linux x86-64 process. A Cell is closer to a sub-process than a thread: it has its own private heap and allocator, its own coroutines on its own event loop, its own lifetime (an owned `Handle`), and its own x86 protection key. The compiler forbids pointers, borrows, `Shared` handles and closures from crossing a Cell boundary, so Cells communicate only by owned messages over typed, lock-free single-producer/single-consumer **ring buffers** (channels), or by moving unique handles to large blocks in a key-0 Exchange Arena. The hardware protection key catches a stray cross-Cell write and faults only the Cell that made it, while each Cell's heap can be allocated without locks or atomics because only its own thread touches it.

```mermaid
flowchart LR
    subgraph c0["Cell 0 — main thread"]
        h0["private heap<br/>coroutines · event loop"]
    end
    subgraph c1["Worker Cell 1 — its own thread"]
        h1["private heap<br/>coroutines · event loop"]
    end
    subgraph c2["Worker Cell 2 — its own thread"]
        h2["private heap<br/>coroutines · event loop"]
    end
    r1[("lock-free<br/>SPSC ring buffers")]
    r2[("lock-free<br/>SPSC ring buffers")]
    h0 <-->|"typed messages"| r1
    r1 <-->|"typed messages"| h1
    h0 <-->|"typed messages"| r2
    r2 <-->|"typed messages"| h2
```

Under the hood, each Cell is a thread with its own heap, coroutines and event loop; a channel is a pair of typed, lock-free SPSC ring buffers (one per direction). The chart compares Cells with ordinary thread/process alternatives:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-cells-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-cells-bench-light.svg">
  <img alt="Cells vs C pthreads and two-process OS pipes: latency in nanoseconds and 1 GiB arena pipeline throughput in GB/s at fixed 3.8 GHz" src="lexell/docs/charts/lexell-cells-bench-light.svg">
</picture>

Cells is 33.7× lower latency than pthread mutex/condvar queues and 35.1× lower than two-process OS pipes on the ping-pong; the hand-written C11 atomic SPSC ring is faster on the two throughput rows, while Cells adds typed payloads, handle ownership and fault containment. Measurements and method are in the [Cells reference](lexell/docs/lang/cells.md).

Workers are ordinary Lexell code—tasks, timers, sockets, files—started by `cell.spawn` with a named function. Cells are experimental and native Linux x86-64 only, with 32 Cell slots and up to 15 protection keys in the current prototype. [LexDB](#lexdb) uses a lazy pool of Worker Cells for analytical scans and checkpoint compression. Server processes remain the model for shared-nothing scale-out and for a boundary that must hold against hostile code. The [concurrency guide](lexell/docs/lang/concurrency.md) explains the model, payloads, lifetimes and limits with diagrams and examples; the [Cells reference](lexell/docs/lang/cells.md) has the API and prototype limits, and the [design record](lexell/design/cells.md) covers the implementation.

### Problem: scale and isolation — solution: processes

A single thread is not a limitation to be fixed later. On a multicore machine, threads that share memory pay for it all the time: in locks, in atomic counters, and in cache lines passed back and forth between cores. Those costs grow as cores are added. The fastest servers avoid them by sharing nothing between cores: nginx runs one process per core, Redis executes commands on one thread, and LMAX matched millions of orders a second on one. A Lexell process pays none of these costs: its tasks share one heap on one thread, reference counts are plain increments, the allocator takes no lock, and nothing waits for another core.

When a server needs more cores across connections, or a robust isolation boundary, run more processes. Each worker has its own event loop, memory and connections, and they share nothing but the database, so adding a core adds capacity without adding a lock. A crash stops one worker, not the server. `task.workers` starts the workers, restarts any that crash and stops them together. What you give up is memory that every core reads and writes, such as one in-process cache for all workers. Keep that state in the database or Redis, where it is shared safely already. Cells fill the gap for CPU-bound work inside one process; processes provide separate address spaces and crash domains.

```mermaid
flowchart TB
    clients["HTTP/1.1, HTTP/2 & HTTP/3 Clients"] --> kernel["Linux Kernel SO_REUSEPORT (:8080)"]
    kernel --> w1
    kernel --> w2
    kernel --> wn

    subgraph w1["Worker 1 (Core 0 — own process)"]
        ev1["Single-threaded io_uring event loop"]
        t1["Lightweight tasks (1 per conn/stream)<br/>Private heap & DB pool — zero locks"]
        ev1 --- t1
    end

    subgraph w2["Worker 2 (Core 1 — own process)"]
        ev2["Single-threaded io_uring event loop"]
        t2["Lightweight tasks (1 per conn/stream)<br/>Private heap & DB pool — zero locks"]
        ev2 --- t2
    end

    subgraph wn["Worker N (Core N-1 — own process)"]
        evn["Single-threaded io_uring event loop"]
        tn["Lightweight tasks (1 per conn/stream)<br/>Private heap & DB pool — zero locks"]
        evn --- tn
    end

    w1 --> extstate["Shared External State<br/>(LexDB / PostgreSQL / Redis)"]
    w2 --> extstate
    wn --> extstate

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class clients cSlate
    class kernel cPurple
    class ev1,ev2,evn cBlue
    class t1,t2,tn cTeal
    class extstate cGreen
    style w1 fill:none,stroke:#0969da,stroke-width:2px
    style w2 fill:none,stroke:#0969da,stroke-width:2px
    style wn fill:none,stroke:#0969da,stroke-width:2px
```

This web server runs that way on four cores:

```lexell
import "httpserver" as http
import "net"
import "postgres"
import "task"

type App = value record { db: postgres.Pool }

// Reads as blocking code. Waiting for a pooled connection or for the reply
// parks this request's task; the event loop serves other requests meanwhile.
fn count(db: &postgres.Pool): Result[int, postgres.Error] {
    var c = try db.acquire()
    let rows = try c.conn().query("SELECT count(*) FROM orders", &[])
    return rows.int(0, 0)
}

fn orders(app: &App, rq: mut &http.Request, w: mut &http.Response): Result[Unit, http.Error] {
    match count(&app.db) {
        Ok(n) { return w.text(&("orders: " + n.toStr() + "\n")) }
        Err(e) {
            w.status(503)
            return w.text(&(e.toStr() + "\n"))
        }
    }
}

fn main() {
    // Four processes, one per core, each with its own event loop, listener and
    // connection pool. They share nothing, so nothing needs a lock.
    let ends = task.workers(4, fn(i: int) {
        let ln = net.listenReusePort("127.0.0.1:8080").unwrap()
        let db = postgres.newPool("host=/tmp port=5433 dbname=lexdb", 8).unwrap()
        var r = http.router[App]()
        r.handle("GET /orders", orders)
        http.serve(ln, App{db: db}, r, http.defaults()).unwrap()
    })
}
```

These designs run through the library and LexDB:

- **HTTP/1.1, HTTP/2, HTTP/3 and HTTPS server.** One task per connection (and per HTTP/2 or HTTP/3 stream), with keep-alive, multiplexing, a pure-Lexell QUIC v1 + QPACK + HTTP/3 stack, graceful shutdown, and shared-nothing worker processes on one port. It outperforms Go's `net/http`, Go's `quic-go/http3`, and Node.js across HTTP/1.1, HTTP/2 and HTTP/3 at a fraction of the memory footprint ([benchmarks](PERFORMANCE.md)).
- **Database clients.** The PostgreSQL, SQL Server, Oracle and Redis clients speak their wire protocols on the event loop, so a query parks only the task that sent it, and their connection pools hand out connections the same way. SQLite has only a blocking C API, so its calls run on a helper thread, which runs only C code, while the task waits.
- **LexDB.** Every session runs as a task on one thread. Commits never yield partway through, so the engine needs no page latches or thread locks, and commits arriving in the same event-loop turn share a single flush to disk. Large analytical scans parallelise across cores with Worker Cells, while OLTP reads scale out via separate read-only replica processes following the master's log. See [LEXDB.md](LEXDB.md) and [LexDB performance](lexell/docs/lexdb/performance.md) for architecture and PostgreSQL 18 benchmarks.

The event loop uses `io_uring` for sockets and files by default and falls back automatically to `epoll` plus a helper pool where `io_uring` is unavailable, with no code changes.

The [concurrency design](lexell/design/concurrency.md) explains the choices, what they cost and what is given up.

## Quick start

On Linux x86-64-v3, install GCC and run the following from the repository root. The first command builds `lxlc` from the checked-in C seed. The second compilation step emits a native executable directly.

```sh
lexell/compiler/build.sh

cat > totals.lxl <<'LXL'
fn main() {
    let subtotal = 19.99m
    let delivery = 4.50m
    println((subtotal + delivery).toStr())
}
LXL

lexell/compiler/out/lxlc totals.lxl --native -o totals
./totals
```

It prints `24.49`. Change `4.50m` to `0.01m`, compile again, and the result is `20.00`. The `m` suffix gives these literals the `Decimal` type.

To see a larger program, build the [jq port](lexell/cmd/README.md#jq) and give it a line of JSON:

```sh
lexell/compiler/out/lxlc lexell/cmd/jq.lxl --native -o lexell-jq
printf '%s\n' '{"order":{"total":24.49}}' | ./lexell-jq '.order.total'
```

This also prints `24.49`. The repository includes [other command-line tools, a Redis CLI and an HTTP server](lexell/cmd/README.md).

## LexDB

[LexDB](LEXDB.md) is a SQL database server written in Lexell, and the largest program in the repository (`193,503` LOC, compiling to a single `11.8 MB` native `-O` executable — `11.2 MB` stripped, `11.13 MB` `.text`). One executable speaks the PostgreSQL, SQL Server and Oracle wire protocols and SQL dialects over the same tables, so `psql`, `sqlcmd`, JDBC and the other usual clients connect unchanged. It runs every session as a task on one thread, with the same no-locks design as Lexell's servers, scales reads across cores with shared-nothing replica processes, parallelizes large analytical scans with Worker Cells, and handles both transactions and analytics in one vectorized pipeline engine.

[LEXDB.md](LEXDB.md) introduces it, with its features and benchmarks against PostgreSQL 18. The [LexDB documentation](lexell/docs/lexdb/README.md) has the SQL references for all three dialects.

## lxa

[lxa](LXA.md) is a terminal coding agent in the style of OpenCode, written in Lexell as one ~5 MB executable (5.3 MB with `-Os`, 4.9 MB with `--strip`). It has subagents you can watch and walk into, a summary view of the work, sessions that resume with their subagents where they were, and history search beyond compaction. It stays under 50 MB in normal use and under 100 MB with twenty subagents at once. [LXA.md](LXA.md) describes it, with its memory measurements.

[LexTerm](LEXTERM.md) is a tabbed, GPU-rendered terminal written in Lexell. It speaks the Kitty keyboard, graphics, text-sizing, notification and progress protocols, runs on Wayland and X11, and uses its own YAML configuration rather than `kitty.conf`. FreeType and HarfBuzz handle normal text; the pure-Lexil `tui_ttf` engine is its fallback renderer.

## sqlsh

[sqlsh](SQLSH.md) is an in-process SQL shell for Linux in one ~1.8 MiB executable (1.65 MiB stripped with `-Os`) with CLI batch (`--watch` supported), raw-mode REPL, and full-screen `--tui` modes. It queries `/proc` (including `diskstats`, `cpuinfo`, `sysctl`, and live `watch_processes(sec [, count])` time-series snapshots), network state (`net.{interfaces,routes,arp}`), filesystems (including `df`, `du`, live Linux `inotify` / `fs.watch`, live `fs.tail`, and `$VAR`/`~/` path expansion), compressed archives & files (`lines`, `grep`, CSV/TSV, JSON/JSONL, YAML, `fs.tar`/`tar_read` with transparent `.gz`/`.zst` streaming), file checksums (`md5`/`sha256`/`file_sha256`), and command outputs using `FROM`-first streaming SQL with flexible `SELECT` placement, CTEs, SQL `LATERAL` joins, SQL:2016 `MATCH_RECOGNIZE` pattern matching, window functions (`OVER`, `WINDOW`, `QUALIFY`), `ROLLUP`/`CUBE`/`GROUPING SETS`, `FILTER`, `DISTINCT ON`, `INTERSECT`/`EXCEPT`, `sparkline()`/`bar()`/stats aggregates, Tab autocomplete, and full SQL/JSON support (`JSON_TABLE`, `JSON_VALUE`/`QUERY`/`EXISTS`, `IS JSON`, `->`/`->>`, JSONPath, and JSON aggregates) instead of text pipelines. [SQLSH.md](SQLSH.md) introduces it with screenshots, and the [sqlsh documentation](lexell/docs/sqlsh/README.md) covers the full syntax, sources, `MATCH_RECOGNIZE`, SQL/JSON, functions, and TUI.

## LexWeb

[LexWeb](LEXWEB.md) is a clean-room, multi-process desktop web browser written from scratch in Lexell and rendered by [LexUI](LEXUI.md) — with no Chromium, Gecko, or WebKit underneath. Powered by [LexJS](LEXJS.md), it passes all **20/20 Speedometer 3.1** workloads (**Score 6.65**, `150.38 ms` geomean at fixed 3.8 GHz vs Chromium 159 V8 `27.13` / `37.36 ms`), keeps memory usage low (~9–20 MiB for lightweight reading tabs, ~20 MB total across all 5 compiled executables, automatic background tab trimming, same-origin tab sharing, and configurable sleeping-tab eviction with zero idle CPU wakeups), isolates each website in a Landlock + seccomp-BPF sandboxed process, and blocks common ads and trackers out of the box. [LEXWEB.md](LEXWEB.md) has screenshots, Speedometer 3.1 results, memory numbers, shortcuts, and build/run instructions.

## LexView

[LexView](LEXVIEW.md) is a clean-slate networked surface compositor and **~68 KiB gzipped WebAssembly + WebGL2 browser shim** compiled from pure Lexell (`lxlc --wasm`), separating spatial application chrome (`LexShell`), zero-build semantic prose (`LexDoc`), and zero-network compute widgets (`.lexw`) over standard `https://` and HTTP `Content-Type` negotiation. It includes a deterministic `O(N)` 4-rule layout engine with automatic Right-to-Left mirroring, Parnas `<Module>` scope salting, a post-layout Frustum Scheduler, lossless 1-to-1 binary TLV wire framing, and a standalone zero-network `.lexw` CAP Theorem partition simulator. [LEXVIEW.md](LEXVIEW.md) has screenshots, bundle sizes, and build/run instructions.

## LexJS

[LexJS](LEXJS.md) is a clean-room ES6–ES2025 JavaScript engine written in 100% pure Lexell (`105,526` core LOC across 15 files, `4.6 MB` standalone CLI) with an AST-less single-pass bytecode compiler, a 4 GB virtual pointer cage with a generational + concurrent background x86-64 AVX2 Major GC, hardware-aligned inline caches, a strict `W^X` two-tier x86-64 JIT (baseline + off-thread 4-lane Cell optimizing compiler with watchpoints, inlining, TBAA, escape elimination, FieldType, and wide register allocation), and a native AVX2 RegExp JIT. At a fixed 3.8 GHz clock (`cpu-boost off`) it **beats V8 JIT across all three JS benchmark suites**: scoring **76,394** on Octane 2.0 (17/17: **100.4%** of V8 JIT, **1.90×** SpiderMonkey 140, **21.0×** QuickJS, beating V8 JIT on 6/17 benchmarks), finishing SunSpider 1.0.2 (26/26) in **134.1 ms** (**1.13×** faster than V8 JIT, winning 17/26), running AreWeFastYet (14/14) in **6.43 ms** (**1.02×** faster than V8 JIT, **2.35×** faster than SpiderMonkey 140), and powering [LexWeb](LEXWEB.md) on **20/20 Speedometer 3.1** (**25.17** steady / **92.7%** of Chromium 159). [LEXJS.md](LEXJS.md) has the full benchmark tables, architecture overview, and reproduction steps.

## LexKernel

[LexKernel](LEXKERNEL.md) is a shared-nothing x86-64 operating system kernel written in Lexell (`74,860` code LOC full / `73,149` code LOC headless server profile, including dual-stack IPv6, WAN TCP CUBIC/SACK/PAWS, `AF_NETLINK`, Elastic Service Core + SMT/L2/CCD/Hybrid topology, lock-free socket migration, and Ring-0 LexWatch SMF telemetry), with zero locks and zero background kernel threads. It scales to 255 NUMA-aware cores with lock-free per-core EEVDF scheduling, applies OS security patches live in ~1 ms without rebooting or dropping connections, isolates kernel faults to a single task, reserves hardware SSD and borrowable Service Core headroom for latency-sensitive requests, and runs unmodified Linux x86-64 binaries (all 8 tested runtimes — `.NET 10`, OpenJDK 21, Go 1.27, Node.js 26, Python 3.14, PostgreSQL 18, Ruby 3.4, and Rust `tokio` — beating Linux 7.3.6 on identical KVM hardware, plus Git and multi-process browser sandboxes with sealed `memfd`, `SOCK_SEQPACKET`/`SCM_RIGHTS`, and `seccomp-bpf`) alongside zero-syscall native Lexell services.

## LexFS

[LexFS](LEXFS.md) is a native, post-quantum, copy-on-write filesystem built from scratch in pure Lexell (`14,485` engine LOC, `16,121` total including `lexfsctl`, clean-room `lexfs-verify`, and `lexfs_fsx`, **0 `--borrow-report` warnings**) for [LexKernel](LEXKERNEL.md) and [LexPlex](LEXPLEX.md). Every dataset runs as a lock-free Ring-3 CoW B+tree shard backed by a persistent Lexell **Crypto Worker Cell** (two-buffer zero-copy `cell.ArenaBuf` over SPSC `cell.channel`) and a zero-copy `ArenaBuf` `PageCache` with always-on CNSA 2.0 security (`ML-KEM-1024` key wrapping, `ML-DSA-87` signed Uberblocks overlapped behind Barrier 1 for `~0 µs` critical-path wait, `HKDF-SHA-384` Epoch DEK, 2-vCPU stitched VAES-512/VPCLMULQDQ `AES-256-GCM`, and 8-way AVX-512 `SHA-384` Merkle pointers), 2-barrier TXG durability + per-dataset chained Inline & Indirect ZIL (`ZIL_OP_WRITE_INDIRECT` with per-`BlockPtr` `SHA-384` replay verification), `orgId`/`teamId` QoS and O(1) quotas, 5% CoW delete slack, online `add`/`drain`/`retire` pool ops, and `128-bit` `FileHandle` syscalls. On 2-vCPU KVM (`benchmarks/bench_lexfs.py`, 3-run median), it beats unencrypted C `ext4` on **4 workloads** (`Create 4K + fsync` `681.4` / `1,351.5 µs` vs `693.0` / `4,131.0 µs`, warm `Seq Read 4M` `11,678` vs `11,283 MB/s`, and `stat()` `1.2` vs `1.8 µs`) while reaching **95.3%** of unencrypted `ext4` cold read (`5,076 MB/s`) and **94%** of `ext4` random sync write (`1,497 IOPS`), outperforms tuned KVM `btrfs` by **1.06×–2.67×** (**`778.2`** vs `424.3 MB/s` `Seq Write 4M + fsync`, **1.83×**, **29.4×** initial Core v1; `2.40×` `Create 4K + fsync`, `2.67×` `Rand Write 8K + fdatasync`, `1.53×` cold read, `1.63×` `readdir`) with **1.11M IOPS** (`0.7 µs`) random 8K reads, and passes a 10,000-point NVMe write-reorder/torn-write crash simulator (including Indirect ZIL torn-block rollback tests) plus 33 Linux kselftest gates. [LEXFS.md](LEXFS.md) covers the design, verification gates, and full benchmark tables.

## LexDesk

[LexDesk](LEXDESK.md) is an **experimental** native tiling desktop for [LexellKernel](LEXKERNEL.md) and the bootable **LexOS** image, with no SDL, Vulkan, X11 or Wayland. (It currently runs as a single root session with no user separation or security boundary.) It renders a 28 px LexBar and workspaces `1–9` directly to `/dev/fb0`, runs PTY terminals (Lexell BusyBox ash) and native LexUI apps such as Taskman, LXA, SQL Studio and Htop, and supports multi-head UEFI GOP and DP MST hot-attach. [LEXDESK.md](LEXDESK.md) has screenshots, keybindings and build/boot instructions.

## LexPlex

[LexPlex](LEXPLEX.md) is a single-binary (`2.4 MB` `-Os --strip` / `16.5 MiB` live KVM RSS) multi-server cluster platform for 3 to 16 servers per cluster that replaces Kubernetes, `etcd`, Docker, CoreDNS, and Envoy. Paired with [LexKernel](LEXKERNEL.md), it provides 2–4 ms automatic hot-standby failover on server power loss with zero lost committed transactions, ~1.7 ms zero-reboot canary OS rollouts with automatic rollback, 4 ms deduplicated Linux container deployments (`444–636 KB` incremental RAM per extra `glibc` container), mandatory post-quantum security (`Ed25519 + ML-DSA-87`, `X25519 + ML-KEM-1024`), and built-in DNS (`*.lex`) with cross-server priority routing.

## LexWatch

[LexWatch](LEXWATCH.md) is hardened, zero-agent observability (`729 KB` `-Os --strip` `BatchBg` collector daemon, `2.1 MB` idle host RSS, `+40.9 KiB` kernel `.text`) built directly into [LexKernel](LEXKERNEL.md), [LexPlex](LEXPLEX.md), and [LexView](LEXVIEW.md) for unmodified Linux ELF binaries and native Lexell services—replacing routine Datadog APM, Sentry, Splunk/Loki, Pyroscope, Grafana, and Alertmanager stacks without per-container sidecars, language SDKs, or `LD_PRELOAD`. It works standalone on `LexKernel` or integrated with `LexPlex`'s hybrid-PQC multi-organisation and multi-team isolation (fail-closed `orgName`/`orgAdmin`/team RBAC, per-`(org, team)` SHAKE256 + AES-256-GCM encrypted `.lwchunk` vaults, and per-tenant log retention quotas). It splits lock-free Ring-0 SMF telemetry rings (`0` `LOCK`/memory-`XCHG` instructions, `0` control-ring drops under a 100k sample flood) from a `BatchBg`-isolated user-space collector providing L4/L7 HTTP & PostgreSQL golden signals with M:N green-thread-safe `WLM` delay attribution, wrapper-stripped `DAE`/`FFDC` crash deduplication with synchronous pipe flushing, pure-Lexell `zstd` columnar logs (`25.9×` compression) with 2 KiB per-chunk trigram Bloom filters (`96%` skip rate, `0%` false negatives), tiered continuous CPU profiling (Ring-0 `%rbp` + one-time `.eh_frame` flat unwind table for `-fomit-frame-pointer` & PIE binaries), an OTLP/Prometheus edge shim with AES-256-GCM dead-man's-switch alerting, and a live [LexView](LEXVIEW.md) WebGL2 triage console. [LEXWATCH.md](LEXWATCH.md) has live WebGL2 screenshots, architecture, and single-command demo instructions.

## Why I built Lexell

I’ve been writing software professionally since the 1990s. I remember how fast Turbo Pascal felt. I followed Niklaus Wirth’s work from Pascal to Oberon because I admired his insistence on simplicity. Years later, Rust got me interested in checked ownership, though on my laptop the toolchain felt larger and slower than I wanted. Then I came across [group borrowing](https://verdagon.dev/blog/valen-group-borrowing) on Hacker News. I wondered whether I could get that quick edit–compile–run loop back in a language with braces, a small compiler and borrow checking without lifetime annotations.

Much of my career has been in developing software for Finance. A lot of the web applications I’ve worked on run a query and turn the result into something useful for the person at the other end. That’s why Lexell has a 38-digit `Decimal` and clients for the databases I’ve worked with. If I read an amount from a database and put it in a report, I want to carry it through as a decimal all the way.

When I worked in CFD/FX trading, I used to enjoy working out where to put the locks. Using Node.js showed me how far an event loop could take an application that spends much of its time waiting for I/O. In Lexell I wanted to write the handler in the order it runs. When a task waits on supported I/O, the event loop can run another task on the same thread. To use more cores, run separate worker processes in the style of nginx. The [concurrency design](lexell/design/concurrency.md) explains how that works and where the trade-offs are.

The current Lexell grew out of an Oberon dialect and an ownership fork called `obo`. It restarted on 2 November 2026, carrying over the ownership model and adding generics, and took the name Lexell on 8 November 2026. The [project history](HISTORY.md) covers both predecessors and the restart.

## What’s in the repository

| Area | What you’ll find |
|---|---|
| Language | Modules, records with methods, generics, structural interfaces (`box I` / `&I`), slices, borrowed and escaping (`box fn`) closures, string interpolation, derived `Serialize`/`Deserialize`, `Option`, `Result`, `Error`, `try`, `match` and destructors. |
| Ownership | Single ownership and checked borrows, for strings too: a `str` is owned and moves, `&str` borrows it, and `clone()` copies it. Reference counting is opt-in: `rc T` is a counted, immutable handle for values you want to share. |
| Compiler | A self-hosted compiler that emits x86-64 ELF directly (plus experimental Windows x64 PE32+ cross-compilation with `--target win64`), with devirtualization for interface values and escaping closures. A C backend shares the same IR for bootstrapping and differential testing. |
| Standard library | Collections (`FastMap`, `SecureMap`, `HashMap`, `Map` interface), composable `io.Read`/`io.Write` streams, time zones, regex, JSON, YAML 1.2, XML 1.0 + Namespaces, CSV/TSV, CommonMark, `zlib`/`zstd` compression, modern crypto, HTTP/1.1, HTTP/2 & HTTP/3 (QUIC v1 + QPACK) servers and clients, TLS, Redis, process spawning and tasks. |
| Data stores | Clients for SQLite, PostgreSQL, SQL Server, Oracle and Redis. PostgreSQL, SQL Server and Oracle use their native wire protocols; Redis speaks RESP2 and RESP3. The SQL clients can decode rows into your own record types in bounded batches. |
| Programs | A jq port, a CommonMark renderer, an HTTP/1.1, HTTP/2 & HTTP/3 (and HTTPS) server and load client, a Redis client and `redis-cli`, `lexdb` and `lexmigrate`, and ports of everyday tools including `grep`, `eza` and `zoxide`. |

See the [database streaming design](lexell/design/db-streaming.md) for an example of binding columns and reading rows into a caller-owned buffer.

## Documentation

| Start here | What it covers |
|---|---|
| [Language specification](lexell/SPEC.md) | Syntax, types, ownership and borrowing, concurrency and runtime behaviour. |
| [Standard library reference](lexell/lib/README.md) | Modules and APIs (including the [XML guide](lexell/docs/lib/xml.md)). |
| [Programs and examples](lexell/cmd/README.md) | How to build and run the programs, with supported behaviour and test instructions. |
| [Database streaming](lexell/design/db-streaming.md) | How typed row mapping and bounded batches work. |
| [Concurrency guide](lexell/docs/lang/concurrency.md) | Tasks, Cells (isolated sub-processes inside one process) and worker processes; diagrams, payload rules and examples. |
| [Cells reference (experimental)](lexell/docs/lang/cells.md) and [design](lexell/design/cells.md) | Native Linux workers: typed channels, Exchange Arena, faults, benchmarks, implementation and protection-key limits. |
| [Concurrency design](lexell/design/concurrency.md) | Tasks, the event loop and worker processes: the choices and trade-offs. |
| [Pure-Lexell TLS & cryptography](lexell/design/crypto-tls.md) | Provenance (Go 1.27 / MIT Fiat-Crypto / BearSSL GHASH), RFC/Wycheproof/x509-limbo/Go/OpenSSL test & interop coverage, and security caveats. |
| [LexDB](LEXDB.md), [documentation](lexell/docs/lexdb/README.md), and [performance](lexell/docs/lexdb/performance.md) | Introduction, shared-nothing design, benchmarks, materialized views, skipping indexes, and SQL references for all three doors. |
| [LexKernel](LEXKERNEL.md) and [deep dives](lexell/docs/lexkernel/verification-and-gates.md) | Zero-reboot live kernel upgrades, task-level fault isolation, end-to-end SLA disk scheduling, user-space IOMMU drivers & `ext4`, and Linux binary compatibility. |
| [LexFS](LEXFS.md) | Native post-quantum CoW filesystem for LexKernel and LexPlex: CNSA 2.0 encryption, 2-barrier durability + chained ZIL, org/team QoS & O(1) quotas, live NVMe pool ops, and KVM vs. Linux `btrfs` benchmarks. |
| [LexDesk](LEXDESK.md) and [technical reference](lexell/lexkernel/docs/LEXDESK.md) | Native tiling desktop on LexellKernel/LexOS: LexBar, workspaces, terminals, launcher, LexUI apps, multi-head GOP and DP MST hot-attach. |
| [LexUI](LEXUI.md) | A graphical toolkit built around a display protocol: one app can run in a local window, in a headless test, or across the network. |
| [LexWeb](LEXWEB.md) | A fast, low-memory, multi-process web browser built from scratch in Lexell with sandboxed tabs, sleeping-tab memory caps, and built-in tracker blocking. |
| [LexView](LEXVIEW.md) | A networked surface compositor (`LexShell`, `LexDoc`, `.lexw`) and ~68 KiB gzipped WebAssembly + WebGL2 shim compiled from Lexell via `lxlc --wasm`. |
| [LexJS](LEXJS.md) | A clean-room ~17K LOC pure-Lexell JavaScript engine with a 4 GB pointer-cage GC, scalar/AVX2 inline caches, and a strict `W^X` Tier-1 x86-64-v3 JIT. |
| [LexPlex](LEXPLEX.md) and [deep dives](lexell/docs/lexplex/failover-and-partitions.md) | Multi-server clustering without Kubernetes: 2–4 ms failover, canary kernel rollouts, `LexCAS` deduplicated containers, and `LexWire` DNS/VIP priority routing. |
| [LexWatch](LEXWATCH.md) | Hardened zero-agent observability for unmodified Linux & Lexell workloads: split lock-free SMF rings (verified live in QEMU/KVM on `LexKernel`), L4/L7 golden signals, multi-resolution encrypted TSDB with 24h seasonal baselines & native WebGL2 GPU charts/sparklines, M:N-safe `WLM` delays, `DAE`/`FFDC` crash inbox, `zstd`+2 KiB Bloom logs, tiered `.eh_frame`/`.so`/JIT profiling, 3–16 node peer federation, OTLP/Prometheus + AES-256-GCM dead-man's-switch, and multi-org/multi-team encrypted vaults. |
| [lxa](LXA.md) and its [design](lexell/design/lxa.md) | The terminal coding agent: features, memory measurements, and how it is built and tested. |
| [LexTerm](LEXTERM.md) and its [design](lexell/design/lexterm.md) | The GPU terminal: Kitty protocols, text rendering, configuration, keys and module layout. |
| [Taskman](TASKMAN.md) | Native LexUI Linux Task Manager: 30-second rolling process telemetry, GPU vector graphs, unprivileged `NETLINK_SOCK_DIAG` network attribution, and systemd cgroup v2 monitoring. |
| [sqlsh](SQLSH.md) | The in-process SQL shell for Linux (`/proc`, filesystem, files, and commands). |
| [Lexell performance](PERFORMANCE.md) and [native versus C](lexell/design/native-vs-c.md) | Language, library, HTTP server, and CLI measurements, caveats, and the two backends. |
| [Windows x64 (experimental)](lexell/design/win64.md) | Experimental `--target win64` PE32+ cross-compilation from Linux, Wine suite status, and known gaps. |
| [Repository guide](lexell/README.md) and [project history](HISTORY.md) | The source tree, test suites and how the project evolved. |

## Status and feedback

The specification is a draft. Record the commit you build from if you want to reproduce an example later. The compiler finds the standard library in the source tree. TLS and cryptography are implemented in pure Lexell with no OpenSSL runtime dependency (see [provenance, test coverage, and security caveats](lexell/design/crypto-tls.md)); some other library features use system libraries, including `libz` and `libzstd` for compression, and `libsqlite3` for SQLite.

If you try Lexell, I’d like to know what you built and where you got stuck. For a bug, include the commit, your platform, a small reproducer and the output you expected. For a library or documentation gap, an example of what you were trying to do is a good place to start.

Contributors can run the quick test suite from the repository root with `lexell/tools/gate.sh quick`. See the [repository guide](lexell/README.md) for the other checks.

## License

Lexell is licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for the full text and [NOTICE](NOTICE) for copyright information. Unless a file says otherwise, the compilers, runtimes, tools, tests and documentation are covered.

Contributions are accepted under the same license. By contributing, you agree that your contribution is licensed under the Apache License, Version 2.0.
