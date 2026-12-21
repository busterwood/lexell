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
no timing is asserted. The runtime spins parked ring waits in the adaptive
`LXL_SPIN_US` window (default up to 50 us) before sleeping; `LXL_SPIN_US=0`
disables that window, and a fixed value such as `LXL_SPIN_US=10` uses a fixed
window. The 2026-12-21 A/B measurements, worker figures and host caveats are
recorded in `lexell/design/cells.md` section 18.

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
