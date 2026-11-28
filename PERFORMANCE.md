# Lexell performance

Measured on 28 November 2026 on `main` (with `FastMap` / `SecureMap` / `HashMap` / `Map` interface) with **CPU frequency boost disabled (`cpu-boost off`, locked to the 3.8 GHz base clock)** across every suite so all languages and long runs execute at an identical, thermally stable clock with no boost decay or thermal throttling.
Every number compares Lexell only with external tools.
Lexell's own C backend and earlier builds are not compared.
For detailed per-query database methodology, query-by-query tables, and architecture notes, see [LEXDB.md](LEXDB.md), the [LexDB performance report](lexell/docs/lexdb/performance.md), and [Property graphs in LexDB](lexell/docs/lexdb/property-graphs.md).

Host: AMD Ryzen 7 8745HS (8 cores, 16 threads, boost off: fixed 3.8 GHz), 46 GB RAM, Linux 7.2 (Arch).
Versions: rustc and cargo 1.99.1, Go 1.27.3, Node.js 26.13.1, Java 21.0.13, .NET SDK 10.0.113, Python 3.14.8,
cmark 0.31.2, jq 1.7.1 (built from its tarball with `-O2`) and jq 1.8.2 from the system,
GNU grep, sort and tail, ripgrep, and eza 0.23.5 from the system.

Method: **fixed 3.8 GHz clock** (`/sys/devices/system/cpu/cpufreq/boost = 0`, `scaling_max_freq = 3801000` kHz, restored after each run via `cpu-boost`). Absolute wall times and throughputs reflect 3.8 GHz rather than ~4.97 GHz peak turbo, making cross-language ratios free of thermal drift. Wall times are best of N; instruction counts are user-mode
`perf stat` instructions, the stable figure. Benchmark processes are pinned
(server CPUs 0-3, client CPUs 4-7 and 12-15). Lexell runs with
`LXL_HASH_SEED=42`. One benchmark ran at a time.

## Summary

| Area | Against | Result (fixed 3.8 GHz) |
|---|---|---|
| Compile time | Rust | Much faster: about 2.4 times for hello world, about 19 times for nine programs |
| Microbenchmarks (normal) | Rust, Java, Go | Faster than Rust on eleven of nineteen, level on two (`loop`, `btree`); faster than warmed-up Java on eleven of twenty (including `maps` at `0.93×`), level on one (`nbody`); task switching about 1.8 times Go's speed; 2–31 MB on nineteen of twenty against the JVM's 51 MB–2.26 GB |
| Microbenchmarks (explicit SIMD) | Rust (`std::arch`), Java (Vector API) | Safe built-in `vector[T]` speeds up Lexell by up to 3.02× over scalar; ahead of Rust `unsafe` AVX2 on `sieve_vec` (`0.96×`), level on `dot_vec` (`1.00×`), within 1–3% on `bitpack_vec` and `array_vec` (`1.01–1.03×`), and `1.19×` on `matmul_vec`; ahead of Java Vector API on `bitpack_vec` (`0.59×`) and `sieve_vec` (`0.87×`) and level on `matmul_vec` (`1.00×`) at 3–31 MB vs 100–690 MB RSS |
| Regex | Go, Rust | Faster than Go on all; slower than Rust on six of seven, 3.9 times faster on `(?m)^ERROR .*timeout$` |
| JSON | Python, jq | 3.2 times faster than Python to parse and 1.7 times faster to write, slower to query; 2.0 to 3.3 times faster than jq 1.7.1 on every filter |
| Markdown | cmark | Faster on the spec examples (`0.88×`), level on repository Markdown (`1.00×`), slightly slower on the spec text (`1.11×`) |
| Decimal | Java, .NET | Faster than .NET on every operation (1.3 to 5.9 times); faster than Java on nine of ten (only slower on 19-digit cmp) |
| HTTP/1.1 server | Go net/http, Node.js | Faster at 1, 10 and 100 clients: 1.5–1.6 times Go's requests a second, 1.3 times Node's (up to 144k req/s on one core at 3.8 GHz, 5.2× lower p99 than Go at 100 clients) |
| HTTP/2 server | Go net/http, Node.js | Faster than Go on every `h2c` and TLS case (1.65× to 6.05×); 2.7× faster than Node.js at `10 × 10` (up to 243k req/s `h2c` and 203k req/s TLS 1.3 on one core at 7.3–13.0 MB RSS vs Node's 155–163 MB), slightly behind Node's `nghttp2` on single-connection `1 × 100` |
| HTTP/3 server | Go `quic-go/http3` | Pure-Lexell QUIC v1 + QPACK + HTTP/3 on one core: faster than Go `quic-go` on every case (1.27× to 1.53×, up to 115k req/s at 12–13 MB RSS vs Go's 21–22 MB, zero errors) |
| LexDB | PostgreSQL 18, DuckDB + DuckPGQ, Kùzu, Neo4j | See [below](#lexdb): **2.93× faster** on TPC-H SF1 warm (`3.15 s` vs `9.23 s`, `3.34×` less CPU) and **3.19×** disk-cold (`12.48 s` vs `39.86 s`); **2.68× faster** on ClickBench 1M warm (`4.25 s` vs `11.40 s`, **43/43**) and **1.15×** disk-cold (`18.97 s` vs `21.83 s`, **26/43**); **2.48–2.69× faster** `pgbench` updates (`0.42 ms` p50), **475–480k/s** 3-replica selects; **487.6 ms** Social Graph 11q (`11.6×` PG1, `1.97×` DuckPGQ, `2.80×` Kùzu) |
| Command-line tools | GNU grep, sort, tail, rg, eza | 2.6 times faster than GNU grep (half ripgrep's instructions) on `grep -c`, 1.8 times faster on `grep -o -w`, ahead of multi-threaded GNU `sort` (`0.90×` wall, `0.97×` instructions), 1.8–4.9 times faster than `eza`, level on `tail` |

## Compile time

Rust (rustc with cargo) is the reference here: it is the compiled-language toolchain that the microbenchmark ports use.

From `bench/compile.py -n 3` at fixed 3.8 GHz. The Rust toolchain sizes are missing: the sizing
step fails on a broken system symlink.

| case | Lexell | Rust |
|---|---:|---:|
| hello world, compile | 24.1 ms | 58.6 ms |
| hello world, binary | 22 KB | 330 KB |
| nine benchmark programs, clean compile | 221.7 ms | 4,300 ms |
| nine benchmark programs, binaries | 219 KB | 551 KB |

The compiler's own self-build takes 864.1 ms at 3.8 GHz (no external reference; compiler binary 3.61 MB).

## Microbenchmarks

Rust is the reference: the ports in `bench/rust` are built with `opt-level = 3`, thin LTO and one codegen unit, the strongest mainstream native reference for the same work.
Java is the managed-runtime reference: the ports in `bench/java/Bench.java` run on OpenJDK 21.0.13
(default tiered C1/C2), one JVM per program, timed inside the JVM as the best of 5 runs after a
warm-up run, so the JIT has compiled the hot code and JVM startup is not counted, with a 64 MB
thread stack (`-Xss64m`) for the 10,000-deep recursion of `lists`. Arithmetic
that Lexell checks for overflow uses `Math.addExact` and `multiplyExact` in Java.

Twenty programs written in plain, non-vectorized code in every language, native `-O`, wall time,
best of 5 at fixed 3.8 GHz (`bench/bench.py --opt -n 5`): `fib`, `loop`, `array`, `sieve`, `alloc`, `strings`,
`lists`, `trees`, `tokens`, `maps`, `nbody` (floating point), `interp` (a stack machine: an enum
with payloads run by a match), `closures` (stable sorts with comparator closures and calls through
an array of functions), `matmul` (a 400 x 400 product over arrays of rows), `pingpong` (two tasks
handing a counter back and forth 2,000,000 times), `bitpack` (columnar bit-packed integer decode,
filter and multiply-sum), `btree` (in-memory order-32 B-tree inserts, splits, lookups and range
scans), `hashagg` (open-addressing columnar hash aggregation with COUNT/SUM/MIN/MAX), `varint_csv`
(delimited text parsing and LEB128 varint encoding) and `enum_eval` (boxed closed-type SQL
expression AST evaluation over columnar batches). None of the twenty benchmark programs uses
explicit SIMD (`vector[T]`, `std::arch`, or `jdk.incubator.vector`); explicit-SIMD comparisons live
in their own section below so all three languages use their vector APIs side by side. Standard
library collections (`FastMap`, Rust's `std::collections::HashMap`, and `java.util.HashMap`)
use their own internal implementations: Rust's `HashMap` uses `hashbrown` with SwissTable SIMD
probing and default SipHash, Java's `HashMap` uses non-cryptographic `String.hashCode()`, and
Lexell's `FastMap` is insertion-ordered with monomorphized FxHash, `u32` index slots, and
8-wide SIMD probing (`SecureMap` provides keyed SipHash-1-3 for untrusted input), so for `maps`
the comparison is of the same operations and keys, not the same data structure. `pingpong` has no
Rust port (Rust's lightweight tasks are an async runtime crate, and the ports use none); its Go port
uses goroutines and channels, its Java port virtual threads and a `SynchronousQueue`. Every port
prints the same checksum.

| program | Lexell | Rust | Lexell / Rust | Java (warm) | Lexell / Java |
|---|---:|---:|---:|---:|---:|
| fib | 705 ms | 1,065 ms | 0.66 | 793 ms | 0.89 |
| loop | 534 ms | 534 ms | 1.00 | 677 ms | 0.79 |
| array | 326 ms | 436 ms | 0.75 | 351 ms | 0.93 |
| sieve | 379 ms | 510 ms | 0.74 | 662 ms | 0.57 |
| alloc | 43 ms | 505 ms | 0.09 | 36 ms | 1.20 |
| strings | 94 ms | 349 ms | 0.27 | 57 ms | 1.65 |
| lists | 109 ms | 594 ms | 0.18 | 73 ms | 1.49 |
| trees | 76 ms | 421 ms | 0.18 | 48 ms | 1.59 |
| tokens | 140 ms | 132 ms | 1.06 | 240 ms | 0.58 |
| maps | 305 ms | 718 ms | 0.42 | 327 ms | 0.93 |
| nbody | 316 ms | 208 ms | 1.52 | 317 ms | 1.00 |
| interp | 244 ms | 190 ms | 1.28 | 439 ms | 0.56 |
| closures | 131 ms | 77 ms | 1.69 | 150 ms | 0.87 |
| matmul | 112 ms | 179 ms | 0.62 | 38 ms | 2.94 |
| pingpong | 244 ms | - | - | 7,013 ms | 0.03 |
| bitpack | 511 ms | 480 ms | 1.06 | 757 ms | 0.67 |
| btree | 138 ms | 137 ms | 1.01 | 128 ms | 1.08 |
| hashagg | 195 ms | 169 ms | 1.16 | 176 ms | 1.11 |
| varint_csv | 101 ms | 105 ms | 0.96 | 138 ms | 0.73 |
| enum_eval | 154 ms | 184 ms | 0.84 | 149 ms | 1.03 |

Go runs `pingpong` in 437 ms at 3.8 GHz (Lexell / Go 0.56), with its default threads or with one.

`alloc` runs about 43 ms: its records never escape, so neither Lexell nor the JVM
allocates them (`lexell/design/opt-experiments.md`, section 18), while Rust's `Box` does.

Peak resident memory of the same runs (the Java figure is the JVM's over its warm-up and timed
runs, with its default heap, which may grow to a quarter of RAM):

| program | Lexell | Rust | Java |
|---|---:|---:|---:|
| fib | 2.0 MB | 2.3 MB | 50.8 MB |
| loop | 2.0 MB | 2.3 MB | 50.6 MB |
| array | 9.7 MB | 10.1 MB | 205.7 MB |
| sieve | 12.0 MB | 11.7 MB | 327.1 MB |
| alloc | 2.0 MB | 2.4 MB | 64.7 MB |
| strings | 2.0 MB | 2.8 MB | 545.8 MB |
| lists | 2.1 MB | 2.6 MB | 536.5 MB |
| trees | 6.0 MB | 7.2 MB | 1,363.3 MB |
| tokens | 3.8 MB | 4.6 MB | 551.9 MB |
| maps | 162.8 MB | 207.7 MB | 2,263.4 MB |
| nbody | 2.0 MB | 2.2 MB | 52.7 MB |
| interp | 2.0 MB | 2.4 MB | 53.6 MB |
| closures | 13.0 MB | 21.4 MB | 120.8 MB |
| matmul | 4.0 MB | 5.7 MB | 92.6 MB |
| pingpong | 2.0 MB | - | 539.7 MB |
| bitpack | 31.2 MB | 28.3 MB | 243.9 MB |
| btree | 4.0 MB | 5.1 MB | 91.5 MB |
| hashagg | 27.8 MB | 26.2 MB | 233.5 MB |
| varint_csv | 5.2 MB | 5.1 MB | 520.1 MB |
| enum_eval | 18.0 MB | 17.4 MB | 106.0 MB |

Java's speed here does not depend on that memory. With its heap capped at 64 MB (`-Xmx64m`),
`lists`, `strings` and `trees` run at a peak of 86 to 105 MB; at 16 MB they
run 10 to 45% slower. Where Java leads on the allocation-heavy programs (`lists`, `trees`,
`strings`), the work is per object: the JVM allocates by bumping a pointer and its
young-generation collector spends its time only on live objects, so short-lived objects cost
nothing to free, whereas Lexell frees each node when its owner is dropped. Lexell's nodes are no
larger: an `Option` of a box is a pointer, so its `lists` and `trees` nodes are 16 and 24 bytes
with their headers, against Java's 24.

In plain scalar code at 3.8 GHz, Lexell leads Rust on `array` (326 vs 436 ms, 0.75×), `sieve` (379 vs 510 ms,
0.74×), and `matmul` (112 vs 179 ms, 0.62×; Java's C2 JIT auto-vectorises the inner float loop to
38 ms). Monomorphized `FastMap` with vectorized SIMD probing brings `maps` to 305 ms (2.35× faster than Rust's
718 ms and ahead of warmed-up Java's 327 ms at 163 MB vs 2.26 GB RSS). On `nbody` (316 ms), Lexell matches
Java (317 ms) and trails Rust (208 ms), where LLVM unrolls and vectorises the pairwise force loop.
Rust's `sort_by` leads on `closures` (77 vs 131 ms), while Lexell is ahead of Java's
`List.sort` (150 ms). `interp` (244 ms) is 1.80× faster than Java (439 ms) and trails Rust (190 ms).
In `pingpong`, a round trip of two task hand-overs takes 122 ns in Lexell at 3.8 GHz, against 219 ns
over Go channels and 3,507 ns for Java virtual threads. `tokens` uses `&str` views of the source in
all three languages (140 ms vs Rust's 132 ms and Java's 240 ms).

On the five scalar database-kernel benchmarks, Lexell leads both Rust and Java on `varint_csv`
(101 vs 105 and 138 ms), leads Rust on `enum_eval` (154 vs 184 ms; Java 149 ms), matches Rust on
`btree` (138 vs 137 ms; Java 128 ms), leads Java while trailing Rust on `bitpack` (511 vs 480 and
757 ms), and trails both on `hashagg` (195 vs 169 and 176 ms).

### Explicit SIMD microbenchmarks

When explicit vector code is allowed, all three languages use their explicit 256-bit AVX2 SIMD APIs
on the exact same kernels at fixed 3.8 GHz (`bench/simd_bench.py --opt -n 5`):

- **Lexell** (`bench/simd/*_vec.lxl`): built-in, memory-safe, bounds-checked `vector[T]` (no `unsafe`).
- **Rust** (`bench/rust/src/main.rs`, `*_vec` subcommands): `std::arch::x86_64` AVX2/FMA intrinsics
  (`unsafe` with raw pointers; `std::simd` remains nightly-only on `rustc 1.99.1`).
- **Java** (`bench/java/SimdBench.java`): OpenJDK 21's `jdk.incubator.vector` Vector API (memory-safe,
  `--add-modules jdk.incubator.vector`, warmed up, with inner vector loops factored into static
  methods so HotSpot C2 unboxes every vector register).

Five workloads: `array_vec` (4-wide `i64` add + sum over 1M × 800), `sieve_vec` (32-wide `u8`
non-zero bitmask counting over 10M × 30), `matmul_vec` (2×4-wide `f64` FMA `axpy` over 400×400 × 5),
`bitpack_vec` (columnar decode + 8-wide `i32` predicate filter and masked multiply-sum over 1M × 60),
and `dot_vec` (4×4-wide `f64` FMA dot product over 65,536 × 4,000). Every port prints the exact same
checksum.

| program | Lexell (`vector[T]`) | Rust (`std::arch` AVX2) | Lexell / Rust | Java (Vector API, warm) | Lexell / Java | vs scalar Lexell |
|---|---:|---:|---:|---:|---:|---:|
| array_vec | 108 ms | 105 ms | 1.03 | 97 ms | 1.12 | 3.02× faster |
| sieve_vec | 370 ms | 386 ms | 0.96 | 428 ms | 0.87 | 1.02× faster |
| matmul_vec | 57 ms | 48 ms | 1.19 | 57 ms | 1.00 | 1.96× faster |
| bitpack_vec | 213 ms | 210 ms | 1.01 | 358 ms | 0.59 | 2.40× faster |
| dot_vec | 46 ms | 46 ms | 1.00 | 39 ms | 1.18 | - |

Peak resident memory of the explicit-SIMD runs:

| program | Lexell (`vector[T]`) | Rust (`std::arch` AVX2) | Java (Vector API) |
|---|---:|---:|---:|
| array_vec | 9.5 MB | 9.9 MB | 238.4 MB |
| sieve_vec | 12.0 MB | 11.9 MB | 365.9 MB |
| matmul_vec | 4.0 MB | 5.8 MB | 99.8 MB |
| bitpack_vec | 31.1 MB | 28.3 MB | 690.3 MB |
| dot_vec | 3.0 MB | 3.2 MB | 109.9 MB |

Safe `vector[T]` delivers up to 3.02× speedups over scalar Lexell (`array` 326 → 108 ms,
`bitpack` 511 → 213 ms, `matmul` 112 → 57 ms, `sieve` 379 → 370 ms), and beats or sits within 8% of
Lexell's own C (`gcc -O2`) backend on every workload (`bitpack_vec` 0.65×, `dot_vec` 0.97×,
`array_vec` 0.98×, `matmul_vec` 1.07×, `sieve_vec` 1.08×). Against Rust's `unsafe` `std::arch::x86_64`
intrinsics, Lexell leads on `sieve_vec` (0.96×), matches on `dot_vec` (1.00×), and sits within 1–3%
on `bitpack_vec` (1.01×) and `array_vec` (1.03×); on `matmul_vec` (57 vs 48 ms, 1.19×), the remaining
gap is that LLVM inlines `axpy` into the `k` loop across the 800,000 calls while Lexell's inliner
keeps `axpy` out of line. Against Java's warmed-up Vector API, Lexell leads on `bitpack_vec` (0.59×)
and `sieve_vec` (0.87×), matches on `matmul_vec` (1.00×), and trails on `array_vec` (1.12×) and
`dot_vec` (1.18×), while using 3–31 MB RSS against the JVM's 100–690 MB.

## Applications

### Regex

Go's `regexp` is the reference because Lexell's regex library is a port of it (`lib/regex.lxl`), with the same algorithms and semantics. Rust's `regex` crate is the other mature engine, and the one ripgrep uses.

Lexell's regex is deliberately much smaller than Rust's. Lines of code, without
comments, blank lines or generated Unicode tables:

| implementation | lines of code |
|---|---:|
| Lexell (`regex.lxl`, `regex_syntax.lxl`, `regex_dfa.lxl`) | 5,809 |
| Rust `regex` 1.12.3, `regex-syntax` 0.8.10, `regex-automata` 0.4.14 (inline unit tests included) | 50,536 |
| `aho-corasick` and `memchr`, used by `regex` by default for literal search | 20,770 |

`bench/regex/bench.py` at fixed 3.8 GHz, a 3.2 MB corpus; match counts agree across Lexell,
Go, Rust and ripgrep. Times are as the script prints them, best of 5 runs of 5
searches. The Rust column is the `regex` crate 1.12.3 from `Cargo.lock`, built
with the same target flags as the other Rust ports (`opt-level = 3`,
`target-cpu=x86-64-v3`).

| pattern | Lexell | Go regexp | Rust regex | Lexell / Go | Lexell / Rust |
|---|---:|---:|---:|---:|---:|
| literal `Sherlock Holmes` | 0.12 ms | 0.54 ms | 0.09 ms | 0.22 | 1.33 |
| alternation `Sherlock\|Holmes\|Watson\|Irene` | 0.73 ms | 172.0 ms | 0.53 ms | 0.004 | 1.38 |
| `\w+` | 24.8 ms | 160.8 ms | 21.0 ms | 0.15 | 1.18 |
| `(?i)sherlock` | 0.68 ms | 93.9 ms | 0.55 ms | 0.007 | 1.24 |
| email | 0.12 ms | 98.8 ms | 0.11 ms | 0.001 | 1.09 |
| `(?m)^ERROR .*timeout$` | 0.19 ms | 38.6 ms | 0.74 ms | 0.005 | 0.26 |
| dates `(?P<y>\d{4})-(?P<m>\d{2})-(?P<d>\d{2})` | 2.78 ms | 88.7 ms | 1.61 ms | 0.031 | 1.73 |
| `(a*)*b` on 100 KB | below timer resolution | 4.05 ms | below timer resolution | | |

Against Rust, `email` (0.12 vs 0.11 ms) and `literal` (0.12 vs 0.09 ms) are within 0.03 ms,
Lexell is 3.89× faster on `errors` (0.19 vs 0.74 ms), and Rust's `regex` crate leads on the remaining
four patterns; `(a*)*b` is below timer resolution for both.

Against Rust, the remaining gap on alternation, `(?i)sherlock` and `dates` is on
the library side: Lexell uses AVX2/SSE2 runtime string search (`strFind`, `strFindPair`, `strFindByte`),
while Rust's `regex` crate adds multi-literal Teddy prefilters and specialized capture DFAs.

### JSON

Python's `json` module and jq 1.7.1 are the common tools for parsing and filtering JSON.

`bench/json/bench.py --no-c --jq <jq 1.7.1>` at fixed 3.8 GHz, an 80.2 MB generated document. Library times are
best of 3, in-process; jq times are whole-process wall time, best of 3. Each
driver's output is identical (sha256 checked).

| step | Lexell | Reference | Lexell / reference |
|---|---:|---:|---:|
| parse | 351 ms | Python json 1,130 ms | 0.31 |
| compact output | 451 ms | Python json 783 ms | 0.58 |
| pretty output | 507 ms | Python json 861 ms | 0.59 |
| query (sum of qty) | 139 ms | Python json 54 ms | 2.59 |
| visit (eachItem) | 152 ms | Python json 54 ms | 2.84 |
| jq `.` | 940 ms | jq 1.7.1 3,080 ms | 0.31 |
| jq `-c .` | 820 ms | jq 1.7.1 2,710 ms | 0.30 |
| jq `length` | 510 ms | jq 1.7.1 1,390 ms | 0.37 |
| jq `[.[].items[].qty] \| add` | 640 ms | jq 1.7.1 1,710 ms | 0.37 |
| jq `map(select(...))` | 710 ms | jq 1.7.1 1,690 ms | 0.42 |
| jq `group_by(.address.city)` | 1,000 ms | jq 1.7.1 2,040 ms | 0.49 |

The jq times are rounded to 10 ms by the script. Lexell's jq takes 0.30 to 0.49
times jq 1.7.1's time (2.0 to 3.3× faster), with identical output on every filter. The query and
visit steps read values through `get()` and `eachItem`, which borrow, so they copy nothing.

### Markdown

cmark is the reference CommonMark implementation in C.

`tests/markdown.py --perf` at fixed 3.8 GHz, against cmark 0.31.2, wall time, best of 3.
The perf mode checks no output.

| input | Lexell | cmark | Lexell / cmark |
|---|---:|---:|---:|
| spec text, 49 times (10.0 MB) | 145 ms | 131 ms | 1.11 |
| repository Markdown, 2 times (15.5 MB) | 223 ms | 224 ms | 1.00 |
| spec examples, 643 times (10.0 MB) | 402 ms | 455 ms | 0.88 |

### Decimal

Java `BigDecimal` and .NET `System.Decimal` are the standard decimal types in those languages.

`bench/decimal/compare/run.sh` at fixed 3.8 GHz: the Lexell benchmarks (`decbench.lxl`, `decbench-big.lxl`,
native `-O`), the Java harness, and the .NET harness, nanoseconds per operation, on CPU 2.
Java is OpenJDK 21.0.13; .NET is SDK 10.0.113 (runtime 10.0.13), targeting net10.0.
The .NET harness has no 37- and 38-digit cases.

| operation | Lexell | .NET System.Decimal | Java BigDecimal | Lexell / .NET | Lexell / Java |
|---|---:|---:|---:|---:|---:|
| add, 19 digits | 10.1 ns | 14.3 ns | 18.2 ns | 0.70 | 0.55 |
| mul, 6 by 6 digits | 11.2 ns | 14.5 ns | 13.4 ns | 0.78 | 0.84 |
| div, 12 by 6, scale 2 | 14.3 ns | 84.1 ns | 15.6 ns | 0.17 | 0.92 |
| parse, 20 digits | 42.3 ns | 115.8 ns | 149.6 ns | 0.37 | 0.28 |
| format, 19 digits | 55.5 ns | 100.8 ns | 59.3 ns | 0.55 | 0.94 |
| cmp, 19 digits | 2.8 ns | 4.5 ns | 2.0 ns | 0.61 | 1.40 |
| add, 37 digits | 10.9 ns | not in harness | 19.8 ns | | 0.55 |
| mul, 19 digits | 17.4 ns | not in harness | 24.9 ns | | 0.70 |
| parse, 38 digits | 60.5 ns | not in harness | 274.6 ns | | 0.22 |
| format, 38 digits | 91.6 ns | not in harness | 319.3 ns | | 0.29 |

The outputs are not verified against each other. The harnesses print different
checksums for most cases, so those cases cannot be compared. The format cases print
the same checksum in Lexell and Java (the 19-digit format case also in .NET).

### HTTP/1.1 server

Go's `net/http` and Node.js's `http` module are the references: plain servers
that answer `GET /` with the same body as Lexell's `cmd/httpd.lxl` (native).
Each runs on one core at fixed 3.8 GHz: the Go server with `GOMAXPROCS=1`, Node in its single
process. The load client is `cmd/httpload.lxl`: one HTTP/1.1 keep-alive
connection per client, one request at a time, for 5 seconds each. Run by
`cmd/http_gate.py --servers native,go,node --conns 1,10,100 --seconds 5 --idle 10000`,
with 10,000 idle connections held open for the memory figures. The server is on
CPU 0 and the load client on CPU 1, the gate's pinning, not the CPU ranges above.

| clients | Lexell, req/s | Go, req/s | Node.js, req/s | Lexell / Go | Lexell / Node.js |
|---:|---:|---:|---:|---:|---:|
| 1 | 86,825 | 55,522 | 65,632 | 1.56 | 1.32 |
| 10 | 143,945 | 92,681 | 108,955 | 1.55 | 1.32 |
| 100 | 139,319 | 90,779 | 109,332 | 1.53 | 1.27 |

| at 100 clients | Lexell | Go | Node.js |
|---|---:|---:|---:|
| latency p50 | 697 µs | 1,039 µs | 893 µs |
| latency p99 | 731 µs | 3,805 µs | 1,114 µs |
| memory per idle connection | 19.6 KB | 20.6 KB | 13.9 KB |
| server RSS before the idle connections | 7.5 MB | 8.4 MB | 52.4 MB |
| server RSS after the load | 202 MB | 343 MB | 224 MB |

### HTTP/2 server

Go's `net/http` (built-in HTTP/2) and Node.js's `http2` module (nghttp2 + OpenSSL) are the
references: each answers `GET /` with `"hello, world\n"` (`text/plain`) on one core at fixed 3.8 GHz (CPU 0;
Lexell native `-O`, Go `GOMAXPROCS=1`, Node.js single process). A neutral Go HTTP/2 load
client runs on CPUs 4–7 and 12–15 (`GOMAXPROCS=8`) for 5 seconds per case, with `C`
connections and `S` concurrent multiplexed streams per connection (`CxS`), verifying
HTTP/2 status 200 and body length 13 on every reply (zero errors across all runs). Run by
`cmd/http2_bench.py --servers lexell,go,node --modes h2c,tls --cases 1x1,1x10,1x100,10x10 --seconds 5`.

Cleartext HTTP/2 prior knowledge (`h2c`):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Lexell / Go | Lexell / Node.js |
|---|---:|---:|---:|---:|---:|
| 1 × 1 | 32,477 | 19,659 | 22,795 | 1.65 | 1.42 |
| 1 × 10 | 71,431 | 40,055 | 75,476 | 1.78 | 0.95 |
| 1 × 100 | 80,261 | 40,724 | 93,859 | 1.97 | 0.86 |
| 10 × 10 | 243,087 | 40,170 | 88,444 | 6.05 | 2.75 |

HTTPS HTTP/2 (TLS 1.3 ALPN `h2`):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Lexell / Go | Lexell / Node.js |
|---|---:|---:|---:|---:|---:|
| 1 × 1 | 31,283 | 18,453 | 21,338 | 1.70 | 1.47 |
| 1 × 10 | 75,691 | 37,776 | 63,556 | 2.00 | 1.19 |
| 1 × 100 | 81,680 | 40,056 | 87,340 | 2.04 | 0.94 |
| 10 × 10 | 202,617 | 38,222 | 74,847 | 5.30 | 2.71 |

Latency and server RSS at 10 × 10 (100 concurrent streams):

| at 10 × 10 | Lexell | Go | Node.js |
|---|---:|---:|---:|
| `h2c` latency p50 / p99 | 381 µs / 1,013 µs | 2,478 µs / 3,916 µs | 891 µs / 7,481 µs |
| `tls` latency p50 / p99 | 471 µs / 979 µs | 2,583 µs / 4,501 µs | 1,115 µs / 7,070 µs |
| `h2c` / `tls` server RSS | 7.3 MB / 13.0 MB | 16.6 MB / 17.2 MB | 155 MB / 163 MB |

### HTTP/3 server

Go's `quic-go/http3` (the QUIC + HTTP/3 stack used by Caddy and Traefik) is the reference:
each server answers `GET /` with `"hello, world\n"` (`text/plain`) over QUIC v1 + TLS 1.3
on one core at fixed 3.8 GHz (CPU 0; Lexell native `-O`, Go `GOMAXPROCS=1`). A neutral Go `quic-go/http3`
load client runs on CPUs 4–7 and 12–15 (`GOMAXPROCS=8`) for 5 seconds per case, with `C`
connections and `S` concurrent multiplexed streams per connection (`CxS`), verifying
HTTP/3 status 200 and body length 13 on every reply (zero errors across all runs). Run by
`cmd/http3_bench.py --servers lexell,go --cases 1x1,1x10,1x100,10x10 --seconds 5`.

| conns × streams | Lexell, req/s | Go `quic-go`, req/s | Lexell / Go | Lexell p50 / p99 | Go p50 / p99 | Lexell / Go RSS |
|---|---:|---:|---:|---:|---:|---:|
| 1 × 1 | 19,281 | 13,969 | 1.38 | 49 µs / 77 µs | 68 µs / 125 µs | 12.0 MB / 21.4 MB |
| 1 × 10 | 81,670 | 61,389 | 1.33 | 115 µs / 298 µs | 148 µs / 458 µs | 12.1 MB / 21.4 MB |
| 1 × 100 | 115,225 | 90,946 | 1.27 | 841 µs / 2,352 µs | 1,022 µs / 1,988 µs | 12.6 MB / 21.6 MB |
| 10 × 10 | 113,617 | 74,212 | 1.53 | 869 µs / 1,659 µs | 1,238 µs / 2,265 µs | 13.0 MB / 21.3 MB |

**Why HTTP/3 throughput differs from HTTP/2 on loopback:** on localhost, HTTP/2 runs over
kernel TCP (zero-copy loopback, 16 KiB TLS records, kernel ACK/congestion handling),
whereas HTTP/3 runs the entire QUIC transport in userspace over UDP with per-packet AEAD,
header protection, loss recovery, and UDP datagram syscalls. That explains why both Lexell
and Go see lower single-stream `1 × 1` throughput on HTTP/3 than on HTTP/2 TLS (19.3k vs
31.3k req/s for Lexell; 14.0k vs 18.5k req/s for Go), and why `10 × 10` peaks at 113.6k req/s
against HTTP/2 TLS's 202.6k req/s (though at `1 × 100`, cooperative response coalescing
puts Lexell HTTP/3 well ahead of Lexell HTTP/2 TLS: 115.2k vs 81.7k req/s).
Even without UDP GSO/GRO or `recvmmsg`/`sendmmsg`, Lexell's pure-Lexell QUIC + HTTP/3
server beats Go's `quic-go/http3` on every case at ~58% of the RSS.

## LexDB

[LexDB](LEXDB.md) is Lexell's single-binary transactional + analytical database server speaking PostgreSQL (`pgwire`), SQL Server (`TDS`), and Oracle (`TNS`) protocols over one shared-nothing `io_uring` core and columnar copy-on-write B+tree engine.

Both LexDB and **PostgreSQL 18.6** run durable (`fsync` + synchronous commit) at fixed **3.8 GHz** (`cpu-boost off`, `LXL_HASH_SEED=42`), pinned to the same four physical cores (`0–3`, SMT siblings idle; PG parallel queries capped at 4 processes) with clients on CPUs `4–7` and `12–15`. Full query-by-query tables live in [lexell/docs/lexdb/performance.md](lexell/docs/lexdb/performance.md) and [lexell/docs/lexdb/property-graphs.md](lexell/docs/lexdb/property-graphs.md).

### Warm analytics, OLTP, materialized views, and bulk loads

| Workload (fixed 3.8 GHz) | LexDB | Reference (PostgreSQL 18.6 unless noted) | LexDB vs reference |
|---|---:|---:|---|
| **TPC-H SF1** (22 queries, 4 cores via `par.map`) | **3,148.3 ms** *(4,642.0 ms CPU)* | 9,228.9 ms (4 proc) *(15,502.5 ms 1c CPU)* | **2.93× faster** (`0.47` geomean, **18/22** faster); **3.34× less CPU** (`0.35` geomean) |
| **ClickBench 1M** (43 queries, 105 cols, 4 cores) | **4,250.9 ms** *(6,378.9 ms CPU)* | 11,400.7 ms (4 proc) *(23,118.7 ms 1c CPU)* | **2.68× faster** (**43/43** faster, `0.44` geomean); **3.62× less CPU** (`0.25` geomean) |
| **ClickBench 1M + 8 MVs** (unmodified queries, 1 core) | **0.46–139.75 ms** *(21 rewritten)* | 22,080.6 ms (1c) / 11,400.7 ms (4p) | **0.03** geomean on 21 rewritten (`0.11` across all 43); live 1 / 100 INSERT: **4.29 / 9.89 ms** |
| **ClickBench + 3 skipping indexes** (`q19` / `q22`) | **8.77 / 40.34 ms** | 57.3 / 82.9 ms (LexDB baseline) | **6.53×** (`q19` `UserID` Bloom) & **2.05×** (`q22` `Title` `ngrambf`); `q20`/`q21`/`q23` `92.3–94.0 ms` |
| **35 Analytic Queries** (1M rows, 4 cores) | **3,249 ms** *(0.35× 1c CPU)* | 4,770 ms (4 proc) | **1.70× faster** geomean wall (`0.59` PG4, **32/35** level/ahead; `0.35` vs PG1 **35/35**); +4 MVs: `0.32` geomean vs PG4 |
| **Selective star-schema joins** (`J1`–`J6`, 1 core) | **0.70–78.15 ms** | 0.18–77.06 ms (1c) / 0.18–48.90 ms (4p) | **2.56×** geomean vs PG1 / **1.43×** vs PG4; `J6` **0.70 ms** (**35.1×** PG4) |
| **Materialized view maintenance** (1M rows, 1 row) | **0.45–0.50 ms** (`FAST`) | 58.9–360.2 ms (`REFRESH`) | **118–735× faster** incremental updates; hot-key `realtime`: **23,367 commits/s** |
| **Durable updates** (`pgbench`, 1 / 8 / 32 clients) | **3,979 / 18,087 / 66,677/s** | 1,605 / 6,720 / 25,044/s | **2.48–2.69× faster**; commit latency **0.42 ms** p50 / **0.67–0.68 ms** p99 (8c) |
| **Point selects** (`pgbench`, 1c; 32c w/ 3 replicas) | **82,842/s** *(1c)*; **474.6–479.8k/s** *(3 rep)* | 64,291/s *(1c)*; 321,258/s *(4p)* | **1.29×** at 1c; **1.48–1.49×** with 3 replicas (`6.23–6.30 µs` vs `12.40 µs` CPU/op); mixed lag **0.17–0.20 ms** p50 |
| **`sysbench` OLTP** (1M rows, `SERIALIZABLE` & `READ COMMITTED`) | **74.8k/s** 1c select; **431.3k/s** 3-rep 32c; **58.1k/s** non-idx upd | 65.1k/s 1c; 334.1k/s 32c; 23.0k/s upd | **1.29×** 3-rep reads; **2.53–3.17×** non-indexed & **1.59–2.91×** indexed updates |
| **Bulk `\copy` loads** (5 cases, 1M–10M rows) | **0.30–3.18 s** | 0.71–8.01 s | **1.27–2.53× faster** across all 5 cases (`225–2,104 MB` peak RSS) |

### Property graphs (`GRAPH_TABLE` SQL/PGQ, 1 core / 1 thread)

| Suite | LexDB | PG 18 (1c) | DuckDB 2.0 + DuckPGQ | Kùzu 0.11.3 | Neo4j 5.26 CE | Result |
|---|---:|---:|---:|---:|---:|---|
| **Social-graph 11q** (`100k` V / `1.1M` E) | **487.6 ms** | 5,660.5 ms | 962.2 ms | 1,367.4 ms | — | **#1 overall**: **1.97×** DuckPGQ (`2.97×` geomean), **2.80×** Kùzu (`5.68×` geomean), **11.61×** PG1 (`7.57×` geomean) |
| **LDBC LSQB SF0.1** (`432k` V / `2.1M` E) | 551.4 ms | 3,934.0 ms *(8/9)* | **242.9 ms** *(+PK/FK)* | 3,945.0 ms | 7,600.9 ms | **#2 overall, #1 disk-backed** (`Q6` **12.1 ms** — #1 of all 5) |
| **LDBC LSQB SF1** (`4.0M` V / `22.2M` E) | 8,633.5 ms | 98,095 ms *(8/9)* | **4,563.7 ms** *(+PK/FK)* | 104,964 ms | 156,045 ms | **#2 overall, #1 disk-backed**: **12.16×** Kùzu, **18.07×** Neo4j; `Q6` **122.9 ms** (#1 of all 5, **4.63×** DuckPGQ+FK) |

### True disk-cold NVMe benchmarks (`sync` + `drop_caches=3` before every query trial)

| Cold suite (fixed 3.8 GHz) | LexDB (warm → cold) | PG 18.6 cold | LexDB / PG cold | Highlights |
|---|---:|---:|---:|---|
| **TPC-H SF1** (22 queries, 4c vs 4p) | `3.15 s` → **12.48 s** | 39.86 s | **0.31** (**3.19× faster**, **18/22**) | `q20` **355.5 vs 5,943.7 ms** (**16.7×**), `q17` **153.0 vs 1,562.2 ms** (**10.2×**), `q18` **455.8 vs 3,890.0 ms** (**8.5×**) |
| **ClickBench 1M** (43 queries, 4c vs 4p) | `4.25 s` → **18.97 s** | 21.83 s | **0.87** (**1.15× faster**, **26/43**) | Parallel 1–2 MiB slab `io_uring` read-ahead + `par.map` page decode + lazy `cdir`: **26/43** faster cold (`q28` **2.78×**, `q32` **2.13×**) |
| **ClickBench + 3 skipping indexes** (`q19`–`q23`, 4c) | `341–566 ms` → `720–1,149 ms` | — | — | Lazy per-queried-column companion B+tree loading cuts skip-index cold penalty nearly in half (`720–1,149 ms`) |
| **Social Graph 11q** (`G1`–`G11`, 1c) | `487.6 ms` → **875.8 ms** | 8,150.6 ms | **0.11** (**9.31× faster**, **11/11**) | `G10` **20.5 vs 1,404.4 ms** (**68.5×**), `G11` **69.0 vs 1,662.5 ms** (**24.1×**), `G9` **261.1 vs 2,279.1 ms** (**8.7×**) |
| **Star-schema joins** (`J1`–`J6`, 1c) | `0.70–78.15 ms` → `153.2–196.3 ms` | 5.9–70.0 ms *(PG4)* | 2.23–25.8× | Cold run still pays first-touch `fact_sales` companion skipping-index tree load floor (~`153 ms`) |

## Commands

GNU grep, sort and tail, ripgrep (`rg`), and eza are the common tools for the same jobs.

The programs in `lexell/cmd`, built with `-O`, against the system tools at fixed 3.8 GHz. Wall time is
measured around each process (including `perf stat` wrapper), best of 5 interleaved rounds, with
`LC_ALL=C TZ=UTC` pinned to CPUs 4–7 and 12–15, stdout written to a temporary file. Instruction
counts are user-mode. GNU sort runs several threads.

| case | Lexell | Reference | Lexell / reference |
|---|---:|---:|---:|
| grep `-c omega`, 100 MB, wall | 28.6 ms | GNU grep 74.5 ms (rg 26.7 ms) | 0.38 (1.07 vs rg) |
| grep `-c omega`, instructions | 110 M | GNU grep 275 M (rg 204 M) | 0.40 (0.54 vs rg) |
| grep `-o -w eta`, 100 MB, wall | 93.0 ms | GNU grep 171.5 ms | 0.54 |
| grep `-o -w eta`, instructions | 1,224 M | GNU grep 1,731 M | 0.71 |
| sort, 100 MB, wall | 215.7 ms | GNU sort 240.3 ms | 0.90 |
| sort, instructions | 2,323 M | GNU sort 2,398 M | 0.97 |
| tail `-n 5`, 100 MB file, wall | 9.6 ms | GNU tail 9.5 ms | 1.01 (level) |
| eza `-T /usr/share`, wall | 233 ms | eza 0.23.5 1,147 ms | 0.20 |
| eza `-T /usr/share`, instructions | 875 M | eza 0.23.5 3,040 M | 0.29 |
| eza `-l /usr/lib`, wall | 29.8 ms | eza 0.23.5 54.4 ms | 0.55 |
| eza `-l /usr/lib`, instructions | 89.7 M | eza 0.23.5 187.0 M | 0.48 |

## Not measured

- **Rust toolchain sizes** in the compile table: the sizing step fails on a
  broken system symlink.
- **Plain C references** for the microbenchmarks are in the run's log but not in the table above.
- **HTTP client, tasks and database streaming.** Each needs its own
  references and runs.
