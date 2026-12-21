# Cells worker checks

## Ping-pong

`pingpong.lxl` is the manual 1M round-trip check and local benchmark for a tier-A
int message between Cell 0 and one worker. The worker takes a
`cell.Ports[int, int]` (`rx` for input, `tx` for output) and echoes `seq + 1`;
main verifies every echo and both closed-form checksums (worker `sum 0..n-1`, main
`sum 1..n`), exiting 1 on a mismatch.

Build it the same way:

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" lexell/compiler/out/lxlc -O lexell/tools/cells/pingpong.lxl -o /tmp/cells_pingpong

Arguments are `pingpong [roundtrips] [--pin]` (default 1000000). Without `--pin`
nothing is pinned; use a small count for an unpinned smoke check (shared lock,
leak check on):

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" LXL_CHECK=1 /tmp/cells_pingpong 1000

For the manual 1M round-trip benchmark, `--pin` pins main to CPU 4 with
`cell.pinSelf(4)` and the worker to CPU 5 with `cell.pinSelf(5)` before the timed
loop; take the exclusive bench lock and keep the process on the bench CPUs:

    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_pingpong 1000000 --pin
    flock ~/tpch/.bench.lock taskset -c 4-7 perf stat -e cycles:u /tmp/cells_pingpong 1000000 --pin

It prints the isolation mode, the pin mode, the verified round-trip and worker
checksums, and `elapsed_ns` from `time.monotonicNs()` for local comparison only;
no timing is asserted. The runtime spins a single-task Cell directly on its
ring before parking, and parked ring waits in the adaptive `LXL_SPIN_US`
window (default up to 50 us) before sleeping; `LXL_SPIN_US=0` disables that
window, and a fixed value such as `LXL_SPIN_US=10` uses a fixed window. On a
CPU and hypervisor that pass the startup probe (AMD MONITORX/MWAITX or Intel
WAITPKG), a short pause burst is followed by a cache-line-monitored C0 sleep;
`LXL_MWAIT=0`, `LXL_CPU=v3` or `LXL_CPU=no-mwaitx` force the baseline `PAUSE`
path. The 2026-12-21 fixed-3.8-GHz measurements, C-thread/process comparisons
and host caveats are recorded in `lexell/docs/lang/cells.md` and
`lexell/design/cells.md` section 18.

## Worker check

`worker.lxl` is a small manual correctness check and benchmark for the experimental
Cells worker subset (`lib/cell.lxl`): each repetition creates a plain
`cell.channel[Msg]` carrying plain `value record` payloads, spawns one worker with
its `Rx`, sends `messages` payloads from Cell 0, drops the `Tx` to close the
stream, and joins the worker. The returned payload count and checksum are checked
against a closed-form expectation, so a broken channel or spawn/join path fails
with exit 1.

It lives under `lexell/tools/cells/` rather than `lexell/bench/` because
`same_output.sh` scans `bench/**/*.lxl` as part of the compiler identity corpus;
this program is not in `bench.py` either. Run it directly.

## Build and run

From the repository root, with the compiler built as usual (set `LXL_LIB` if
the compiler binary is outside the tree):

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" lexell/compiler/out/lxlc -O lexell/tools/cells/worker.lxl -o /tmp/cells_worker

For a smoke check (shared bench lock, leak check on), keyed by default and with
`LXL_CELL_KEYS=0` for keyless:

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" LXL_CHECK=1 /tmp/cells_worker 64 2
    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" LXL_CHECK=1 LXL_CELL_KEYS=0 /tmp/cells_worker 64 2

Both print the isolation mode (`keys N` or `no keys`) and
`verified count <messages*reps> checksum <...>`; elapsed nanoseconds are printed
from `time.monotonicNs()` for local comparison only, not as a timing claim.

Arguments are optional: `worker [messages] [reps]` (defaults 200000 and 1). For a
timed local run, take the exclusive bench lock and pin to the bench CPUs:

    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_worker
    flock ~/tpch/.bench.lock taskset -c 4-7 env LXL_CELL_KEYS=0 /tmp/cells_worker

## Two-process OS-pipe reference and 1 MiB pipeline

`process_ref.c` is a standalone C reference that measures the same protocols
between two separate processes over POSIX pipes, for comparison with the Cells
ping-pong, worker and 1 MiB pipeline benchmarks. Build it with gcc:

    gcc -O2 -std=gnu11 -Wall -Wextra -o /tmp/cells_process_ref lexell/tools/cells/process_ref.c

Its subcommands are `process_ref pingpong [roundtrips]` (default 1000000),
`process_ref worker [messages] [reps]` (defaults 200000 and 1), and
`process_ref pipe [chunks] [chunk_bytes]` (defaults 1024 and 1048576). Each
verifies all counts and checksums and exits nonzero on a mismatch; bad
arguments exit 2. The output lines are `isolation none`, `processes 2`, a
`verified ...` line and `elapsed_ns`, like the Cells tools. `pingpong` uses two
OS pipes with one `int64_t` message in flight (one write and one read syscall
per message, full read/write loops handling partials and EINTR), pins the
parent to CPU 4 and the child to CPU 5, and returns the child's final checksum
after the timed loop. `worker` forks one child per rep, writes one 16-byte
record per `write` syscall and reads the child's count/checksum summary; it
does not pin internally. Both compare the Cell-to-Cell path with two processes
over OS pipes at one write syscall per message. For the comparison, run both
`worker.lxl` and `process_ref worker` under `taskset -c 4,5`, and keep the
ping-pong and pipe processes on the bench CPUs:

    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_process_ref pingpong 1000000
    flock ~/tpch/.bench.lock taskset -c 4,5 /tmp/cells_worker
    flock ~/tpch/.bench.lock taskset -c 4,5 /tmp/cells_process_ref worker
    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_process_ref pipe

`process_ref pipe` is the OS-pipe reference for the 1 MiB pipeline workload:
a parent writer on CPU 4 streams `chunks` buffers of `chunk_bytes` bytes over
one pipe to a child reader on CPU 5, which verifies sample bytes and sends a
done byte on a summary pipe before the parent stops its timer.

`pipe.lxl` is the Cells benchmark for the design AC6 1 MiB `ArenaBuf` pipeline.
It forms a three-Cell ring, Cell 0 (main, CPU 4) -> Cell 1 (CPU 5) -> Cell 2
(CPU 6) -> Cell 0, using three `cell.channel[cell.ArenaBuf]` channels of
capacity 16. The window is W = 8 preallocated 1 MiB `ArenaBuf`s filled with a
0x5a pattern with every 4096th byte set to `i / 4096`; all W buffers are sent
into the ring, then WARMUP = 8 cycles receive one returned buffer from Cell 2
and immediately send it back to Cell 1 so both relays are started and pinned.
The timed region runs `pipe [chunks]` cycles of that receive-and-return step
(default 1024; chunks must be positive and at most 8000000000 so the
throughput product fits in int64). Afterwards the remaining W buffers are
drained, checked against the CRC32C from `hash.crc32c`, and released; Cell 1's
input is closed, both relays are joined, and their counts must equal
W + WARMUP + chunks. It exits 1 on a validation failure and 2 on bad
arguments. It is a manual benchmark outside `bench/` and the `same_output.sh`
identity corpus (`tools/` is not scanned).

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" lexell/compiler/out/lxlc -O lexell/tools/cells/pipe.lxl -o /tmp/cells_ipc_pipe
    flock -s ~/tpch/.bench.lock env LXL_CHECK=1 /tmp/cells_ipc_pipe 20
    flock -s ~/tpch/.bench.lock env LXL_CHECK=1 LXL_CELL_KEYS=0 /tmp/cells_ipc_pipe 20
    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_ipc_pipe

The output lines are `isolation <...>`, `pipe cells 3 buffers 8 chunk_bytes
1048576 chunks <n> warmup <w>`, `pipe counts true crc true`, `elapsed_ns
<...>` and `gbps_milli <...>`. `gbps_milli` is
`chunks * 1048576 * 1000 / elapsed_ns`, so `gbps_milli / 1000` is decimal GB/s
at 1e9 bytes per second for the logical payload bytes (the handle moves around
the ring; the data stays in the arena). Elapsed nanoseconds and throughput are
printed for local comparison only; no timing is asserted here.

## In-process pthread reference

`thread_ref.c` is a standalone C reference that runs the same ping-pong, worker
and 1 MiB pipeline workloads between pthreads in one process, comparing Cells
with traditional C threads communicating through a bounded queue. Build it with
gcc:

    gcc -O2 -std=gnu11 -pthread -Wall -Wextra -o /tmp/cells_thread_ref lexell/tools/cells/thread_ref.c

Its subcommands and optional arguments match the other references:
`thread_ref pingpong [roundtrips]` (default 1000000),
`thread_ref worker [messages] [reps]` (defaults 200000 and 1), and
`thread_ref pipe [chunks] [chunk_bytes]` (defaults 1024 and 1048576). Each
takes `--mutex` or `--atomic` after the subcommand or its arguments; the
default is `--mutex`. Every run verifies all counts/checksums (and, for `pipe`,
every byte of every returned buffer), exiting 0 on success, 1 on a mismatch or
thread error and 2 on bad arguments. Output lines are `isolation none`,
`threads 2` (or 3 for `pipe`), `mechanism mutex|atomic`, `verified ...` and
`elapsed_ns`; `pipe` also prints `gbps_milli` as in `pipe.lxl`.

The two queue mechanisms store messages inline in queue slots, never allocating
an object per message:

- `--mutex`: canonical bounded ring queues protected by one `pthread_mutex_t`
  with `not_empty` and `not_full` condition variables; closing broadcasts both
  condition variables and draining stops only when the queue is closed and
  empty.
- `--atomic`: lock-free C11 `<stdatomic.h>` single-producer/single-consumer
  rings with power-of-two capacity, inline slots and acquire/release head/tail
  publication; waits spin with `pause` and fall back to `sched_yield` after a
  bounded spin count. Close publishes a release flag that the consumer
  re-checks after observing an empty ring.

`pingpong` uses two int64 queues with one sequence number in flight, pinning
main to CPU 4 and the worker to CPU 5 and readying both at a
`pthread_barrier_t` before the timer. `worker` creates one consumer pthread per
repetition (main CPU 4, consumer CPU 5) with a capacity-64 queue of 16-byte
`Msg` records and includes queue init, thread creation, sends, close, join and
verification in the timer. `pipe` mirrors `pipe.lxl`'s three-thread ring (main
CPU 4, relay1 CPU 5, relay2 CPU 6), handing pointers to W = 8 preallocated
buffers around three capacity-16 queues, with WARMUP = 8 cycles before the
timer, a NULL sentinel to stop the relays, and pattern verification outside the
timer; the pointer handoff matches the Cells `ArenaBuf` zero-copy semantics.
Elapsed nanoseconds and throughput are printed for local comparison only; no
timing is asserted here.

Smoke runs (shared bench lock):

    flock -s ~/tpch/.bench.lock /tmp/cells_thread_ref pingpong 1000
    flock -s ~/tpch/.bench.lock /tmp/cells_thread_ref pingpong 1000 --atomic
    flock -s ~/tpch/.bench.lock /tmp/cells_thread_ref worker 1000 2 --atomic
    flock -s ~/tpch/.bench.lock /tmp/cells_thread_ref pipe 20 --atomic

For local comparisons, take the exclusive bench lock and keep the process on
the bench CPUs (the process pins its threads internally to CPUs 4-6):

    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_thread_ref pingpong 1000000
    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_thread_ref worker
    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_thread_ref pipe
    flock ~/tpch/.bench.lock taskset -c 4-7 /tmp/cells_thread_ref pingpong 1000000 --atomic

## Extended correctness checks

`mesh.lxl` connects Cell 0 and seven workers in a directed ring. Each Cell
checks work from 128 tasks. The program verifies 1,024 message hops with
plain payloads; it does not test transferring reply endpoints in messages.

`reuse.lxl [rounds]` fills all 31 worker slots, waits for all workers to
report ready, sends work and verifies each response and join. It checks
`/proc/self/fd`, normalized mapping count and mapped bytes after each round
against a warmed-up baseline. The default is 1,000 checked rounds plus two
warmups. This is a static Linux test; pthread stack caching can change the
mapping baseline for dynamically linked programs.

    for name in mesh reuse; do
        flock -s ~/tpch/.bench.lock lexell/compiler/out/lxlc -O lexell/tools/cells/$name.lxl -o /tmp/cells_$name
        flock -s ~/tpch/.bench.lock env LXL_CHECK=1 /tmp/cells_$name
        flock -s ~/tpch/.bench.lock env LXL_CHECK=1 LXL_CELL_KEYS=0 LXL_URING=0 /tmp/cells_$name
    done

`reply.lxl [requests]` connects Cell 0 and seven workers, each receiving a
`cell.Ports[Request, Reply]` whose `Request` carries a fresh `cell.Tx[Reply]`
endpoint for its own answer. Cell 0 dispatches `requests` round-robin (default
128, range 1..1000), verifies every per-request reply and each worker's final
`Reply`, and checks the closed-form totals (`sum(2*i+1) = n*n`); no timing is
measured or asserted. Each in-flight request holds one reply ring until read,
so 1000 stays under the runtime's 1024-ring limit.

    flock -s ~/tpch/.bench.lock env LXL_LIB="$PWD/lexell/lib" lexell/compiler/out/lxlc -O lexell/tools/cells/reply.lxl -o /tmp/cells_reply
    flock -s ~/tpch/.bench.lock env LXL_CHECK=1 /tmp/cells_reply
    flock -s ~/tpch/.bench.lock env LXL_CHECK=1 LXL_CELL_KEYS=0 LXL_URING=0 /tmp/cells_reply 37
