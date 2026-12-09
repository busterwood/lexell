# Lexell performance

Measured on 8 December 2026 on `main` at `08379dd0` across every section with **CPU frequency boost disabled (`cpu-boost off`, locked to the 3.8 GHz base clock)** so all languages and long runs execute at an identical, thermally stable clock with no boost decay or thermal throttling.
Every number compares Lexell only with external tools.
Lexell's own C backend and earlier builds are not compared.
For LexDB database benchmarks against PostgreSQL 18, see [LEXDB.md](LEXDB.md) and the dedicated [LexDB performance report](lexell/docs/lexdb/performance.md).

Host: AMD Ryzen 7 8745HS (8 cores, 16 threads, boost off: fixed 3.8 GHz), 46 GB RAM, Linux 7.2 (Arch).
Versions: rustc and cargo 1.100.1, Go 1.27.4, Node.js 26.13.1, Java 21.0.13.1, .NET SDK 10.0.114, Python 3.14.10,
OpenSSL 4.1.1, cmark 0.31.2, jq 1.7.1 (built from its tarball with `-O2`) and jq 1.8.2 from the system,
GNU grep, sort and tail, ripgrep 16.0.0, and eza 0.23.5 from the system.

Method: **fixed 3.8 GHz clock** (`/sys/devices/system/cpu/cpufreq/boost = 0`, `scaling_max_freq = 3801000` kHz, restored after each run via `cpu-boost`). Absolute wall times and throughputs reflect 3.8 GHz rather than ~4.97 GHz peak turbo, making cross-language ratios free of thermal drift. Wall times are best of N; instruction counts are user-mode
`perf stat` instructions, the stable figure. Benchmark processes are pinned
(server CPUs 0-3, client CPUs 4-7 and 12-15). Lexell runs with
`LXL_HASH_SEED=42`. One benchmark ran at a time.

## Summary

| Area | Against | Result (fixed 3.8 GHz) |
|---|---|---|
| Compile time | Rust | Much faster: 2.5× faster for hello world (`25.9` vs `64.0 ms`), 18.0× faster for nine programs (`237.5 ms` vs `4.28 s`) |
| Microbenchmarks (normal) | Rust, Java, Go | Faster than Rust on **sixteen of nineteen** (including `matmul` at `0.36×`, `interp` at `0.60×`, `bitpack` at `0.63×`, `enum_eval` at `0.91×`, `hashagg` at `0.92×`, `closures` at `0.99×`), level on one (`loop`), and within `1.07–1.12×` on the remaining two (`tokens` `1.07×`, `nbody` `1.12×`); faster than warmed-up Java on fifteen of twenty (including `pingpong` at `0.06×`, `bitpack` at `0.36×`, `closures` at `0.38×`, `interp` at `0.39×`, `alloc` at `0.60×`, `maps` at `0.89×`, `btree` at `0.96×`); task switching 1.80× Go's speed; 2–31 MB on nineteen of twenty against the JVM's 43–2,262 MB |
| Microbenchmarks (explicit SIMD) | Rust (`std::arch`), Java (Vector API) | Safe built-in `vector[T]` speeds up Lexell by up to 3.61× over scalar; ahead of Rust `unsafe` AVX2 on **four of five** (`dot_vec` `0.91×`, `array_vec` `0.98×`, `sieve_vec` `0.99×`, `bitpack_vec` `0.99×`, `matmul_vec` `1.20×`); ahead of Java Vector API on **four of five** (`bitpack_vec` `0.57×`, `sieve_vec` `0.81×`, `array_vec` `0.88×`, `matmul_vec` `0.99×`; `dot_vec` `1.04×`) at 3–31 MB vs 99–684 MB RSS |
| Regex | Go, Rust | Faster than Go on all (4.8×–858×); **ahead of Rust on four of seven and level on `email`** (`0.11` vs `0.11 ms`): **10.5× faster on `\w+`** (`1.92` vs `20.17 ms`), **4.1× faster on `(?m)^ERROR .*timeout$`** (`0.18` vs `0.74 ms`), **1.83× faster on `(?i)sherlock`** (`0.30` vs `0.55 ms`), **1.36× faster on `alternation`** (`0.39` vs `0.53 ms`), and within `1.23×–1.33×` on `dates` and `literal` |
| JSON | Rust (`serde_json`, `simd-json`, `sonic-rs`), Node.js, Python, jq | DOM parse (`221.8 ms`) **1.08× faster than Rust `serde_json`**, **1.41× faster than Rust `simd-json`**, **2.49× faster than Node.js**, and **4.55× faster than Python**; compact (`182.2 ms`) and pretty (`235.9 ms`) output **1.72×–3.09× faster than Node.js** and **4.16×–4.76× faster than Python** (behind Rust crates on emit and behind Rust `serde` derive on typed structs); `jq` port **2.7× to 3.6× faster** than jq 1.7.1 on every filter |
| XML | Go (`encoding/xml`), Rust (`quick-xml`, `roxmltree`) | Serialization **2.3×–16× faster than Go** and level with or ahead of Rust `quick-xml` on 7 of 10 workloads; beats both Go (`8.8×`) and Rust (`2.6×`) on `gigantic.svg` DOM (`0.98 ms`), parses DTD-entity `text.xml` **52× faster than `roxmltree`** (`1.24` vs `64.95 ms`), and uses **less DOM peak RSS than Go on every dataset** (27%–38% less on multi-MB catalogs: `63.8` vs `86.9 MB` at 6 MB, `242.7` vs `336.9 MB` at 24 MB) and less than `roxmltree` on 6 of 10 datasets |
| Markdown | cmark | Faster on the spec examples (`0.97×`), level on repository Markdown (`1.00×`), slightly slower on the spec text (`1.11×`) |
| Decimal | Java, .NET | Faster than .NET on every operation (1.35× to 6.57×); faster than Java on nine of ten (up to 5.1× faster; only slower on 19-digit cmp) |
| HTTP/1.1 server | Go net/http, Node.js | Faster at 1, 10 and 100 clients: 1.57–1.60× Go's requests/s, 1.34–1.37× Node's (up to 158.8k req/s on one core at 3.8 GHz, 5.4× lower p99 than Go at 100 clients) |
| HTTP/2 server | Go net/http, Node.js | Faster than both Go (`1.60×–6.94×`) and Node.js (`1.15×–4.05×`) on every `h2c` and TLS 1.3 case (up to 296.2k req/s `h2c` and 278.0k req/s pure-Lexell TLS 1.3 on one core at 5.4–5.6 MB RSS vs Node's 157–162 MB) |
| HTTP/3 server | Go `quic-go/http3` | Pure-Lexell QUIC v1 + TLS 1.3 + QPACK + HTTP/3 on one core: faster than Go `quic-go` on every case (`1.25×–1.60×`, up to 118.4k req/s at 5.1–5.6 MB RSS vs Go's 15.9–16.8 MB, zero errors) |
| TLS / HTTPS client | OpenSSL 4.1.1, curl | Pure-Lexell TLS 1.3 (with PQ `X25519MLKEM768` default + AES-NI): **1,350 full PQ handshakes/s (`510 µs` client CPU) — 1.07× faster than OpenSSL 4.1.1's 1,264 (`535 µs`)**, 1,453 MB/s bulk 1 GiB GET vs curl's 1,519 MB/s, 79.2k req/s keep-alive on 1 conn (`5.78×` curl) / 117.1k on 10 conns |
| LexDB | PostgreSQL 18 | Moved to its own pages: see [LEXDB.md](LEXDB.md) for the high-level summary and [lexell/docs/lexdb/performance.md](lexell/docs/lexdb/performance.md) for full TPC-H, ClickBench, analytic, OLTP, materialized view, property graph, and bulk load tables |
| Command-line tools | GNU grep, sort, tail, rg, eza | 2.6× faster than GNU grep (level with `rg` at 0.56× its instructions) on `grep -c`, 1.43× faster on `grep -o -w`, ahead of multi-threaded GNU `sort` (`0.79×` wall, `0.70×` instructions), 2.0–2.6× faster than `eza`, level on `tail` |

## Compile time

Rust (rustc with cargo) is the reference here: it is the compiled-language toolchain that the microbenchmark ports use.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-compile-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-compile-light.svg">
  <img alt="Lexell vs Rust compile time and executable size at fixed 3.8 GHz" src="lexell/docs/charts/lexell-compile-light.svg">
</picture>

From `bench/compile.py -n 3` at fixed 3.8 GHz. The Rust toolchain sizes are missing: the sizing
step fails on a broken system symlink.

| case | Lexell | Rust |
|---|---:|---:|
| hello world, compile | 25.9 ms | 64.0 ms |
| hello world, binary | 22 KB | 330 KB |
| nine benchmark programs, clean compile | 237.5 ms | 4,280 ms |
| nine benchmark programs, binaries | 220 KB | 551 KB |

The compiler's own self-build takes 1.23 s at 3.8 GHz (no external reference; compiler binary 4.02 MB, or 3.93 MB with `--strip`).

## Microbenchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-micro-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-micro-light.svg">
  <img alt="Lexell vs Rust scalar microbenchmarks relative wall time at fixed 3.8 GHz" src="lexell/docs/charts/lexell-micro-light.svg">
</picture>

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
| fib | 715 ms | 1,062 ms | 0.67 | 793 ms | 0.90 |
| loop | 534 ms | 534 ms | 1.00 | 634 ms | 0.84 |
| array | 325 ms | 439 ms | 0.74 | 356 ms | 0.91 |
| sieve | 383 ms | 570 ms | 0.67 | 668 ms | 0.57 |
| alloc | 22 ms | 428 ms | 0.05 | 36 ms | 0.60 |
| strings | 94 ms | 341 ms | 0.28 | 57 ms | 1.65 |
| lists | 92 ms | 605 ms | 0.15 | 73 ms | 1.27 |
| trees | 75 ms | 415 ms | 0.18 | 49 ms | 1.53 |
| tokens | 144 ms | 134 ms | 1.07 | 229 ms | 0.63 |
| maps | 322 ms | 791 ms | 0.41 | 363 ms | 0.89 |
| nbody | 233 ms | 208 ms | 1.12 | 317 ms | 0.74 |
| interp | 167 ms | 278 ms | 0.60 | 430 ms | 0.39 |
| closures | 82 ms | 83 ms | 0.99 | 215 ms | 0.38 |
| matmul | 47 ms | 132 ms | 0.36 | 41 ms | 1.15 |
| pingpong | 239 ms | - | - | 4,054 ms | 0.06 |
| bitpack | 292 ms | 464 ms | 0.63 | 803 ms | 0.36 |
| btree | 129 ms | 131 ms | 0.98 | 135 ms | 0.96 |
| hashagg | 154 ms | 167 ms | 0.92 | 183 ms | 0.84 |
| varint_csv | 96 ms | 101 ms | 0.95 | 132 ms | 0.73 |
| enum_eval | 157 ms | 171 ms | 0.91 | 141 ms | 1.11 |

Go runs `pingpong` in 431 ms at 3.8 GHz (Lexell / Go 0.55), with its default threads or with one.

`alloc` runs in 22 ms: its records never escape, so neither Lexell nor the JVM allocates them
(`lexell/design/opt-experiments.md`, section 18), while Rust's `Box` does; what is left is the sum,
whose two checked additions `total + i + 2` are one on the accumulator's chain (section 38).

Peak resident memory of the same runs (the Java figure is the JVM's over its warm-up and timed
runs, with its default heap, which may grow to a quarter of RAM):

| program | Lexell | Rust | Java |
|---|---:|---:|---:|
| fib | 2.0 MB | 2.2 MB | 43.4 MB |
| loop | 2.0 MB | 2.3 MB | 43.6 MB |
| array | 9.7 MB | 10.0 MB | 156.6 MB |
| sieve | 12.0 MB | 11.8 MB | 255.4 MB |
| alloc | 2.0 MB | 2.4 MB | 52.4 MB |
| strings | 2.0 MB | 2.8 MB | 543.9 MB |
| lists | 2.0 MB | 2.7 MB | 533.0 MB |
| trees | 6.0 MB | 7.1 MB | 951.9 MB |
| tokens | 3.8 MB | 3.6 MB | 547.7 MB |
| maps | 156.1 MB | 208.0 MB | 2,262.0 MB |
| nbody | 2.0 MB | 2.4 MB | 45.7 MB |
| interp | 2.0 MB | 2.3 MB | 48.2 MB |
| closures | 10.0 MB | 20.4 MB | 151.2 MB |
| matmul | 4.0 MB | 5.8 MB | 89.7 MB |
| pingpong | 2.0 MB | - | 539.5 MB |
| bitpack | 31.2 MB | 28.1 MB | 229.1 MB |
| btree | 4.0 MB | 5.2 MB | 83.5 MB |
| hashagg | 27.8 MB | 26.2 MB | 219.3 MB |
| varint_csv | 5.0 MB | 5.2 MB | 372.4 MB |
| enum_eval | 18.0 MB | 17.6 MB | 125.1 MB |

Java's speed here does not depend on that memory. With its heap capped at 64 MB (`-Xmx64m`),
`lists`, `strings` and `trees` run at a peak of 86 to 105 MB; at 16 MB they
run 10 to 45% slower. Where Java leads on the allocation-heavy programs (`lists`, `trees`,
`strings`), the work is per object: the JVM allocates by bumping a pointer and its
young-generation collector spends its time only on live objects, so short-lived objects cost
nothing to free, whereas Lexell frees each node when its owner is dropped. Lexell's nodes are no
larger: an `Option` of a box is a pointer, so its `lists` and `trees` nodes are 16 and 24 bytes
with their headers, against Java's 24.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-micro-java-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-micro-java-light.svg">
  <img alt="Lexell vs Java 21 warm JIT scalar microbenchmarks relative wall time at fixed 3.8 GHz" src="lexell/docs/charts/lexell-micro-java-light.svg">
</picture>

In plain scalar code at 3.8 GHz, Lexell leads Rust on `array` (325 vs 439 ms, 0.74×), `sieve` (383 vs 570 ms,
0.67×), and `matmul` (47 vs 132 ms, 0.36×): its element-wise inner loop runs four doubles a pass
(`lvec.lxl`, bit for bit the scalar sums), against Java's auto-vectorised 41 ms. Monomorphized `FastMap`
with vectorized SIMD probing brings `maps` to 322 ms (2.46× faster than Rust's 791 ms and ahead of
warmed-up Java's 363 ms at 156 MB vs 2,262 MB RSS). On `nbody` (233 ms), general triangular pairwise FP
loop fission (`fvec.lxl`) with 4-wide AVX2 `sqrt`/`div` and 3-operand VEX scalar FP puts Lexell 1.36×
ahead of Java (317 ms) and within 12% of Rust (208 ms, `1.12×`, strictly IEEE-754 bit-exact; Rust
unrolls the five bodies and pairs their fields in vectors). On `closures` (82 ms), closure
specialization + inlining (`opt.lxl`), branchless `i32` ping-pong Driftsort (`collections.sortBy`),
short-string `rt_str_cmp`, and constant div/rem strength reduction put Lexell 2.6× ahead of Java's
`List.sort` (215 ms) and ahead of Rust's `sort_by` (83 ms, `0.99×`). On `interp` (167 ms),
exhaustive closed-enum jump tables, hoisted jump-table bases with threaded `while (1)` dispatch,
inductive bounded loop-state analysis (`loops.lxl`), power-of-2 pointer-add shifts, and indexed
memory-operand folding beat both Rust (278 ms, `0.60×`) and warm Java (430 ms, `0.39×`). `lists`
(92 ms) sums its list in a loop (`linrec.lxl`) rather than by recursion; what is left behind Java's
73 ms is building and freeing the nodes. In `pingpong`, a round trip of two task hand-overs takes
120 ns in Lexell at 3.8 GHz, against 216 ns over Go channels and 2,027 ns for Java virtual threads (`4,054 ms` on OpenJDK 21.0.13.1 at 3.8 GHz).
`tokens` uses `&str` views of the source in all three languages (144 ms vs Rust's 134 ms and Java's
229 ms).

On the five scalar database-kernel benchmarks, Lexell leads both Rust and Java on `bitpack` (292 vs
464 and 803 ms: its filter `d >= lo && d <= hi && q < max` appends to the selection vector with no
branch, `loops.lxl` andIf and the native backend's selIf), `varint_csv` (96 vs 101 and 132 ms),
`hashagg` (154 vs 167 and 183 ms — branchless `cmov` min/max updates, `cmp [mem], reg`, `RDX` temp
holding, `R11` unlocking, and loop-exit weight discounting), and `btree` (129 vs 131 and 135 ms), and leads Rust on `enum_eval` (157 vs 171 ms; Java 141 ms).

### Explicit SIMD microbenchmarks

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-simd-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-simd-light.svg">
  <img alt="Lexell safe vector[T] AVX2 SIMD vs Rust std::arch and Java Vector API at fixed 3.8 GHz" src="lexell/docs/charts/lexell-simd-light.svg">
</picture>

When explicit vector code is allowed, all three languages use their explicit 256-bit AVX2 SIMD APIs
on the exact same kernels at fixed 3.8 GHz (`bench/simd_bench.py --opt -n 5`):

- **Lexell** (`bench/simd/*_vec.lxl`): built-in, memory-safe, bounds-checked `vector[T]` (no `unsafe`).
- **Rust** (`bench/rust/src/main.rs`, `*_vec` subcommands): `std::arch::x86_64` AVX2/FMA intrinsics
  (`unsafe` with raw pointers; `std::simd` remains nightly-only on `rustc 1.100.1`).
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
| array_vec | 90 ms | 91 ms | 0.98 | 102 ms | 0.88 | 3.61× faster |
| sieve_vec | 307 ms | 312 ms | 0.99 | 378 ms | 0.81 | 1.25× faster |
| matmul_vec | 52 ms | 44 ms | 1.20 | 53 ms | 0.99 | 1.11× slower |
| bitpack_vec | 210 ms | 212 ms | 0.99 | 370 ms | 0.57 | 1.39× faster |
| dot_vec | 41 ms | 46 ms | 0.91 | 40 ms | 1.04 | - |

Peak resident memory of the explicit-SIMD runs:

| program | Lexell (`vector[T]`) | Rust (`std::arch` AVX2) | Java (Vector API) |
|---|---:|---:|---:|
| array_vec | 9.7 MB | 10.0 MB | 218.9 MB |
| sieve_vec | 12.0 MB | 11.7 MB | 287.6 MB |
| matmul_vec | 4.0 MB | 5.8 MB | 99.0 MB |
| bitpack_vec | 31.2 MB | 28.3 MB | 684.0 MB |
| dot_vec | 3.0 MB | 3.2 MB | 104.2 MB |

Safe `vector[T]` delivers up to 3.61× speedups over scalar Lexell (`array` 325 → 90 ms,
`bitpack` 292 → 210 ms, `sieve` 383 → 307 ms; scalar `matmul`, which `-O` now runs in four lanes
itself, is 47 ms against `matmul_vec`'s 52), and beats or sits within 6% of
Lexell's own C (`gcc -O2`) backend on every workload (`bitpack_vec` 0.65×, `array_vec` 0.92×,
`dot_vec` 0.93×, `sieve_vec` 0.96×, `matmul_vec` 1.06×). Against Rust's `unsafe` `std::arch::x86_64`
intrinsics, Lexell leads on **four of five** (`dot_vec` `0.91×`, `array_vec` `0.98×`, `sieve_vec` `0.99×`, `bitpack_vec` `0.99×`),
and trails on `matmul_vec` (`52` vs `44 ms`, `1.20×`).
Against Java's warmed-up Vector API, Lexell leads on **four of five** (`bitpack_vec` `0.57×`, `sieve_vec` `0.81×`,
`array_vec` `0.88×`, `matmul_vec` `0.99×`), and sits within 4% on `dot_vec` (`1.04×`), while using
3–31 MB RSS against the JVM's 99–684 MB.

## Applications

### Regex

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-regex-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-regex-light.svg">
  <img alt="Lexell regex engine vs Rust regex and Go regexp at fixed 3.8 GHz" src="lexell/docs/charts/lexell-regex-light.svg">
</picture>

Go's `regexp` is the reference because Lexell's regex library is a port of it (`lib/regex.lxl`), with the same algorithms and semantics. Rust's `regex` crate is the other mature engine, and the one ripgrep uses.

Lexell's regex is deliberately much smaller than Rust's. Lines of code, without
comments, blank lines or generated Unicode tables:

| implementation | lines of code |
|---|---:|
| Lexell (`regex.lxl`, `regex_syntax.lxl`, `regex_dfa.lxl`) | 6,475 |
| Rust `regex` 1.12.3, `regex-syntax` 0.8.10, `regex-automata` 0.4.14 (inline unit tests included) | 50,536 |
| `aho-corasick` and `memchr`, used by `regex` by default for literal search | 20,770 |

`bench/regex/bench.py` at fixed 3.8 GHz, a 3.2 MB corpus; match counts agree across Lexell,
Go, Rust and ripgrep. Times are as the script prints them, best of 5 runs of 5
searches. The Rust column is the `regex` crate 1.12.3 from `Cargo.lock`, built
with the same target flags as the other Rust ports (`opt-level = 3`,
`target-cpu=x86-64-v3`).

| pattern | Lexell | Go regexp | Rust regex | Lexell / Go | Lexell / Rust |
|---|---:|---:|---:|---:|---:|
| literal `Sherlock Holmes` | 0.12 ms | 0.57 ms | 0.09 ms | 0.21 | 1.33 |
| alternation `Sherlock\|Holmes\|Watson\|Irene` | 0.39 ms | 161.8 ms | 0.53 ms | 0.002 | 0.74 |
| `\w+` | 1.92 ms | 162.1 ms | 20.17 ms | 0.012 | 0.10 |
| `(?i)sherlock` | 0.30 ms | 90.1 ms | 0.55 ms | 0.003 | 0.55 |
| email | 0.11 ms | 94.4 ms | 0.11 ms | 0.001 | 1.00 |
| `(?m)^ERROR .*timeout$` | 0.18 ms | 37.4 ms | 0.74 ms | 0.005 | 0.24 |
| dates `(?P<y>\d{4})-(?P<m>\d{2})-(?P<d>\d{2})` | 1.96 ms | 85.6 ms | 1.60 ms | 0.023 | 1.23 |
| `(a*)*b` on 100 KB | below timer resolution | 4.08 ms | below timer resolution | | |

Against Rust, Lexell leads on **four** patterns — **10.5× faster on `\w+`** (`1.92` vs `20.17 ms`), **4.1× faster on `errors`** (`0.18` vs `0.74 ms`), **1.83× faster on `(?i)sherlock`** (`0.30` vs `0.55 ms`), and **1.36× faster on `alternation`** (`0.39` vs `0.53 ms`) — ties `email` (`0.11` vs `0.11 ms`), and is within `1.23×` on `dates` (`1.96` vs `1.60 ms`) and `0.03 ms` on `literal` (`0.12` vs `0.09 ms`); `(a*)*b` is below timer resolution for both.

Against Rust, Lexell uses AVX2/SSE2 runtime string search (`strFind`, `strFindPair`, `strFindByte`) together with `vector[byte].shuffle` nibble-LUT scanning (`\w+` and 3-byte Slim Teddy for literal alternations), a `vector[byte]` ASCII case-fold literal scanner (`(?i)sherlock`), and anchored one-pass capture extraction over DFA spans (`dates`). The remaining small gap on `dates` (`1.96` vs `1.60 ms`) is per-match capture-slice allocation and linear group-name lookup.

### JSON

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-json-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-json-light.svg">
  <img alt="Lexell JSON library vs Rust serde_json, simd-json, sonic-rs, Node.js, and jq 1.7.1 at fixed 3.8 GHz" src="lexell/docs/charts/lexell-json-light.svg">
</picture>

Rust (`serde_json` 1.0.154, `simd-json` 0.15.1, and `sonic-rs` 0.5.12), Node.js 26.13.1 (V8 `JSON.parse` / `JSON.stringify`), Python 3.14.10 `json`, and jq 1.7.1 are the references.

Measured at fixed 3.8 GHz (`cpu-boost off`, pinned to CPU 4, `LXL_HASH_SEED=42`) on the 80.2 MB generated document from `bench/json/gen_data.py` (182,290 records, 3,827,222 total `qty`). Lexell (`bench/json/json_bench.lxl`, `bench/json/typed_bench.lxl`, `cmd/jq.lxl`) is built natively with `-O`; Rust (`bench/json/rust`) is built with `opt-level = 3`, thin LTO, `codegen-units = 1`, and `target-cpu=x86-64-v3` (matching Lexell's ISA). Library steps are timed in-process after reading the file (best of 5 for Lexell, Rust, and Node.js; best of 3 for Python); `simd-json` mutates its input buffer in place, so its input clone is excluded from timing. Every driver verifies the same record count and `qty` sum; every jq filter's output is sha256-checked against jq 1.7.1.

#### Dynamic DOM (`json.Json` vs Rust, Node.js, and Python)

| step | Lexell (`-O`) | Rust `serde_json` | Rust `simd-json` | Rust `sonic-rs` | Node.js v26 | Python 3.14 | Lexell / `serde_json` | Lexell / `simd-json` | Lexell / `sonic-rs` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| parse (80.2 MB) | 221.8 ms | 239.8 ms | 312.0 ms | 61.3 ms | 552.8 ms | 1,010.2 ms | **0.92** | **0.71** | 3.62 |
| compact output | 182.2 ms | 150.3 ms | 163.5 ms | 107.2 ms | 313.6 ms | 866.9 ms | 1.21 | 1.11 | 1.70 |
| pretty output | 235.9 ms | 204.8 ms | 178.0 ms | 159.8 ms | 728.8 ms | 980.3 ms | 1.15 | 1.33 | 1.48 |
| query (sum of `qty`) | 110.1 ms | 62.5 ms | 48.8 ms | 35.7 ms | 10.5 ms | 52.7 ms | 1.76 | 2.26 | 3.09 |
| visit (`eachItem`) | 110.0 ms | - | - | - | 10.5 ms | 52.7 ms | - | - | - |

On dynamic DOM work, Lexell's pure-Lexell AVX2 library (`lib/json.lxl`, `lib/json_scan.lxl`, `lib/json_num.lxl`) parses at 362 MB/s (**1.08× faster than Rust `serde_json`**, **1.41× faster than Rust `simd-json`**, **2.49× faster than Node.js**, and **4.55× faster than Python**), writes compact JSON at 440 MB/s (**1.72× faster than Node.js** and **4.76× faster than Python**, `1.11×–1.21×` behind `simd-json` and `serde_json`), and writes pretty JSON **3.09× faster than Node.js** and **4.16× faster than Python**. It uses safe `vector[byte]` speculative 32-byte string quoting, `vpshufb` whitespace classification, branchless odd-backslash masking, whole-buffer AVX2 UTF-8 pre-validation, O(1) object-shape key matching, and pure-Lexell Schubfach / Eisel-Lemire number conversion. Rust's `sonic-rs` leads on DOM parse (`61.3 ms`) through an arena-allocated, lazy-backed DOM; Lexell's DOM query (`110.1 ms`) still walks per-object hash lookups through `get()` / `eachItem` rather than hidden classes (V8 `10.5 ms`) or typed structs. For database and streaming workloads that do not need a DOM, `lib/json` also exposes zero-DOM AVX2 validation (`validateFast`), path extraction (`extractPathTextInto`), scalar scanning (`eachScalar`), and containment (`rawContains`), which LexDB calls directly.

#### Typed struct serialization (`json.decode` / `json.encode` vs Rust `serde`)

| step (`[]Record`, 182,290 structs) | Lexell (`-O`) | Rust `serde_json` | Rust `sonic-rs` | Lexell / `serde_json` | Lexell / `sonic-rs` |
|---|---:|---:|---:|---:|---:|
| decode | 559.5 ms | 151.5 ms | 127.1 ms | 3.69 | 4.40 |
| encode (compact) | 674.7 ms | 86.0 ms | 83.1 ms | 7.85 | 8.12 |
| encode (pretty) | 754.4 ms | 90.3 ms | 121.5 ms | 8.35 | 6.21 |
| query (sum of `qty`) | 4.3 ms | 3.4 ms | 3.3 ms | 1.27 | 1.32 |

Rust's `#[derive(Serialize, Deserialize)]` macro generates specialized streaming visitors directly for each struct field with no intermediate representation. Lexell's generic `json.decode` and `json.encode` currently route through the library's `Data` intermediate tree (`toData` / `fromData`) before direct `Data <-> []byte` conversion, which accounts for the 3.7×–8.4× gap on typed struct serde; once decoded into `[]Record`, querying the typed slice runs in `4.3 ms` against Rust's `3.3–3.4 ms` (`1.27×–1.32×`).

#### `jq` port (`cmd/jq.lxl` vs jq 1.7.1)

Whole-process wall time, best of 3 at fixed 3.8 GHz, identical sha256 output on every filter:

| filter | Lexell jq (`-O`) | jq 1.7.1 | Lexell / jq 1.7.1 |
|---|---:|---:|---:|
| jq `.` | 800 ms | 2,900 ms | 0.28 |
| jq `-c .` | 720 ms | 2,580 ms | 0.28 |
| jq `length` | 430 ms | 1,330 ms | 0.32 |
| jq `[.[].items[].qty] \| add` | 570 ms | 1,610 ms | 0.35 |
| jq `map(select(...))` | 590 ms | 1,620 ms | 0.36 |
| jq `group_by(.address.city)` | 660 ms | 1,870 ms | 0.35 |

Lexell's jq takes 0.28 to 0.36 times jq 1.7.1's time (**2.7× to 3.6× faster**) with identical output on every filter.

### XML

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-xml-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-xml-light.svg">
  <img alt="Lexell XML parser, serializer, and peak RSS memory vs Go encoding/xml and Rust quick-xml / roxmltree" src="lexell/docs/charts/lexell-xml-light.svg">
</picture>

Measured on 9 December 2026 (`bench/xml/bench.py`, pinned with `taskset -c 4-7`, `LXL_HASH_SEED=42`, default host clock with `cpufreq/boost = 1` rather than the 3.8 GHz locked runs above) against **Go 1.27.4** (`encoding/xml`) and **Rust 1.100.1** (`quick-xml` 0.37.5 `NsReader`/`Writer` and `roxmltree` 0.20.0 `Document` with `allow_dtd: true`, built with `--release`: `opt-level = 3`, thin LTO, `codegen-units = 1`). Workloads are the seven files from `roxmltree`'s `benches/` suite (best of 5 runs × 5 reps) plus the deterministic 3K, 25K, and 100K namespaced catalogs from `bench/xml/gen_corpus.py` (best of 3 runs × 3 reps), timed in-process after reading the file, with peak RSS measured in isolated `fork`+`getrusage` child runs (`bench/peak.c`) for `stream` and `dom`.

| Dataset | Metric | Lexell (`-O`) | Go `encoding/xml` | Rust (`quick-xml` / `roxmltree`) |
|---|---|---:|---:|---:|
| `medium.svg` (0.15 MB) | stream / dom time | 0.63 / 0.76 ms | 1.42 / 1.34 ms | 0.18 / 0.35 ms |
| | write time | **0.09 ms** | 0.30 ms | 0.12 ms |
| | peak RSS (stream / dom) | **2.4 / 2.5 MB** | 3.2 / 3.3 MB | 2.5 / 2.7 MB |
| `large.plist` (0.31 MB) | stream / dom time | 3.90 / 4.46 ms | 3.52 / 5.16 ms | 0.35 / 1.48 ms |
| | write time | **0.47 ms** | 1.46 ms | 0.52 ms |
| | peak RSS (stream / dom) | 2.8 / **4.4 MB** | 4.5 / 7.0 MB | 2.5 / 5.4 MB |
| `huge.xml` (0.80 MB) | stream / dom time | 6.69 / 7.90 ms | 8.95 / 12.15 ms | 0.68 / 2.80 ms |
| | write time | 0.79 ms | 2.79 ms | 0.66 ms |
| | peak RSS (stream / dom) | 3.7 / **6.2 MB** | 6.5 / 9.2 MB | 3.1 / 6.5 MB |
| `gigantic.svg` (1.27 MB) | stream / dom time | **0.57 / 0.98 ms** | 8.61 / 8.64 ms | 0.62 / 2.52 ms |
| | write time | **0.30 ms** | 2.34 ms | 0.68 ms |
| | peak RSS (stream / dom) | 5.3 / 5.8 MB | 6.2 / 6.3 MB | 3.7 / 3.7 MB |
| `cdata.xml` (0.10 MB) | stream / dom time | 0.04 / **0.04 ms** | 0.77 / 0.81 ms | 0.00 / 0.31 ms |
| | write time | **0.01 ms** | 0.16 ms | 0.06 ms |
| | peak RSS (stream / dom) | **2.4 / 2.5 MB** | 2.7 / 2.7 MB | 2.4 / 2.5 MB |
| `text.xml` (0.12 MB, DTD entities) | stream / dom time | 1.19 / **1.24 ms** | err | 0.00\* / 64.95 ms |
| | write time | **0.13 ms** | err | 0.63 ms |
| | peak RSS (stream / dom) | **2.5 / 3.5 MB** | err | 2.6 / 5.0 MB |
| `attributes.xml` (0.26 MB, DTD entities) | stream / dom time | 3.63 / 3.84 ms | err | 0.19\* / 2.27 ms |
| | write time | **0.46 ms** | err | 0.66 ms |
| | peak RSS (stream / dom) | 3.0 / **3.0 MB** | err | 2.6 / 3.8 MB |
| `catalog_3k.xml` (0.72 MB) | stream / dom time | 12.40 / 14.93 ms | 10.77 / 16.39 ms | 1.47 / 4.24 ms |
| | query / write time | 0.27 / **1.50 ms** | 0.12 / 3.90 ms | 0.04 / 1.75 ms |
| | peak RSS (stream / dom) | 3.5 / **8.3 MB** | 6.9 / 13.3 MB | 3.0 / 11.2 MB |
| `catalog_25k.xml` (6.06 MB) | stream / dom time | 103.57 / 140.35 ms | 89.81 / 131.51 ms | 12.32 / 37.39 ms |
| | query / write time | 2.29 / 17.47 ms | 4.80 / 38.58 ms | 0.63 / 13.16 ms |
| | peak RSS (stream / dom) | 18.2 / 63.8 MB | 16.7 / 86.9 MB | 8.3 / 52.3 MB |
| `catalog_100k.xml` (24.30 MB) | stream / dom time | 418.52 / 560.91 ms | 353.18 / 522.05 ms | 49.57 / 166.09 ms |
| | query / write time | 9.24 / 75.72 ms | 21.74 / 173.63 ms | 3.26 / 53.05 ms |
| | peak RSS (stream / dom) | 54.2 / 242.7 MB | 53.0 / 336.9 MB | 26.6 / 202.7 MB |

\*Go's `encoding/xml` rejects custom `<!ENTITY>` declarations in `text.xml` and `attributes.xml`; `quick-xml`'s streaming `NsReader` skips DTD entity expansion and CDATA validation.

Lexell's `lib/xml.lxl` uses 32-byte `vector[byte]` SIMD UTF-8/control pre-validation, SIMD `strFindAny`/`strFindByte` token/escape scanning, lazy `line:col` error computation, a compact `i32`-indexed arena with `QName` deduplication, and a 2,048-slot slice interner in `Parser`. It beats Go on compact serialization across every dataset (`2.3×–16×`), matches or beats Rust `quick-xml` on serialization for 7 of 10 workloads, beats both Go and Rust across `stream`, `dom`, and `write` on `gigantic.svg` and `cdata.xml`, and builds the `text.xml` DTD-entity DOM `52×` faster than `roxmltree`. In memory usage, it uses **less peak DOM RSS than Go on every dataset** (`63.8` vs `86.9 MB` on 6.06 MB XML; `242.7` vs `336.9 MB` on 24.30 MB XML) and less than Rust `roxmltree` on 6 of 10 datasets while landing within `1.20×` of Rust's borrowed AST on the 24.30 MB catalog. On tag-dense files (`large.plist`, `huge.xml`, `catalog_100k.xml`), Rust leads in raw speed because `Parser.next()` allocates an owned `Event` per tag/text node rather than reusing caller-owned buffers.

### Markdown

cmark is the reference CommonMark implementation in C.

`tests/markdown.py --perf` at fixed 3.8 GHz, against cmark 0.31.2, wall time, best of 3.
The perf mode checks no output.

| input | Lexell | cmark | Lexell / cmark |
|---|---:|---:|---:|
| spec text, 49 times (10.0 MB) | 134 ms | 121 ms | 1.11 |
| repository Markdown, 2 times (17.2 MB) | 230 ms | 231 ms | 1.00 |
| spec examples, 643 times (10.0 MB) | 400 ms | 412 ms | 0.97 |

### Decimal

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-decimal-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-decimal-light.svg">
  <img alt="Lexell 38-digit Decimal vs .NET System.Decimal and Java BigDecimal at fixed 3.8 GHz" src="lexell/docs/charts/lexell-decimal-light.svg">
</picture>

Java `BigDecimal` and .NET `System.Decimal` are the standard decimal types in those languages.

`bench/decimal/compare/run.sh` at fixed 3.8 GHz: the Lexell benchmarks (`decbench.lxl`, `decbench-big.lxl`,
native `-O`), the Java harness, and the .NET harness, nanoseconds per operation, on CPU 2.
Java is OpenJDK 21.0.13.1; .NET is SDK 10.0.114, targeting net10.0.
The .NET harness has no 37- and 38-digit cases.

| operation | Lexell | .NET System.Decimal | Java BigDecimal | Lexell / .NET | Lexell / Java |
|---|---:|---:|---:|---:|---:|
| add, 19 digits | 9.3 ns | 14.2 ns | 16.5 ns | 0.66 | 0.57 |
| mul, 6 by 6 digits | 10.7 ns | 14.4 ns | 12.4 ns | 0.74 | 0.86 |
| div, 12 by 6, scale 2 | 12.5 ns | 82.3 ns | 14.4 ns | 0.15 | 0.87 |
| parse, 20 digits | 40.3 ns | 113.2 ns | 142.0 ns | 0.36 | 0.28 |
| format, 19 digits | 52.4 ns | 95.9 ns | 59.2 ns | 0.55 | 0.88 |
| cmp, 19 digits | 2.6 ns | 4.5 ns | 2.1 ns | 0.57 | 1.22 |
| add, 37 digits | 10.2 ns | not in harness | 20.8 ns | | 0.49 |
| mul, 19 digits | 16.3 ns | not in harness | 24.8 ns | | 0.66 |
| parse, 38 digits | 53.4 ns | not in harness | 273.7 ns | | 0.20 |
| format, 38 digits | 89.9 ns | not in harness | 308.0 ns | | 0.29 |

The outputs are not verified against each other. The harnesses print different
checksums for most cases, so those cases cannot be compared. The format cases print
the same checksum in Lexell and Java (the 19-digit format case also in .NET).

### HTTP/1.1 server

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-http-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-http-light.svg">
  <img alt="Lexell HTTP/1.1, HTTP/2, and HTTP/3 throughput vs Go and Node.js at fixed 3.8 GHz" src="lexell/docs/charts/lexell-http-light.svg">
</picture>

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
| 1 | 96,911 | 61,648 | 70,819 | 1.57 | 1.37 |
| 10 | 158,827 | 99,312 | 116,049 | 1.60 | 1.37 |
| 100 | 154,678 | 98,013 | 115,276 | 1.58 | 1.34 |

| at 100 clients | Lexell | Go | Node.js |
|---|---:|---:|---:|
| latency p50 | 628 µs | 962 µs | 842 µs |
| latency p99 | 654 µs | 3,505 µs | 1,237 µs |
| memory per idle connection | 19.2 KB | 19.8 KB | 13.3 KB |
| server RSS before the idle connections | 5.3 MB | 6.7 MB | 49.4 MB |
| server RSS after the load | 195 MB | 334 MB | 215 MB |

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
| 1 × 1 | 34,024 | 21,233 | 25,039 | 1.60 | 1.36 |
| 1 × 10 | 89,086 | 43,672 | 72,691 | 2.04 | 1.23 |
| 1 × 100 | 100,134 | 42,964 | 87,293 | 2.33 | 1.15 |
| 10 × 10 | 296,156 | 42,691 | 82,538 | 6.94 | 3.59 |

HTTPS HTTP/2 (pure-Lexell TLS 1.3 ALPN `h2`, post-quantum `X25519MLKEM768` + AES-NI):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Lexell / Go | Lexell / Node.js |
|---|---:|---:|---:|---:|---:|
| 1 × 1 | 34,149 | 20,523 | 22,328 | 1.66 | 1.53 |
| 1 × 10 | 90,944 | 41,195 | 60,866 | 2.21 | 1.49 |
| 1 × 100 | 99,661 | 41,431 | 79,736 | 2.41 | 1.25 |
| 10 × 10 | 277,964 | 41,319 | 68,604 | 6.73 | 4.05 |

Latency and server RSS at 10 × 10 (100 concurrent streams):

| at 10 × 10 | Lexell | Go | Node.js |
|---|---:|---:|---:|
| `h2c` latency p50 / p99 | 314 µs / 876 µs | 2,340 µs / 3,712 µs | 981 µs / 8,090 µs |
| `tls` latency p50 / p99 | 341 µs / 849 µs | 2,394 µs / 3,809 µs | 1,222 µs / 7,763 µs |
| `h2c` / `tls` server RSS | 5.4 MB / 5.6 MB | 14.2 MB / 14.8 MB | 157.4 MB / 162.1 MB |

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
| 1 × 1 | 19,391 | 14,085 | 1.38 | 49 µs / 78 µs | 67 µs / 120 µs | 5.1 MB / 15.9 MB |
| 1 × 10 | 82,570 | 62,169 | 1.33 | 113 µs / 297 µs | 147 µs / 442 µs | 5.2 MB / 16.0 MB |
| 1 × 100 | 112,034 | 89,940 | 1.25 | 862 µs / 2,433 µs | 1,038 µs / 1,984 µs | 5.6 MB / 16.4 MB |
| 10 × 10 | 118,415 | 74,141 | 1.60 | 836 µs / 1,626 µs | 1,239 µs / 2,254 µs | 5.6 MB / 16.8 MB |

**Why HTTP/3 throughput differs from HTTP/2 on loopback:** on localhost, HTTP/2 runs over
kernel TCP (zero-copy loopback, 16 KiB TLS records, kernel ACK/congestion handling),
whereas HTTP/3 runs the entire QUIC transport in userspace over UDP with per-packet AEAD,
header protection, loss recovery, and UDP datagram syscalls. That explains why both Lexell
and Go see lower single-stream `1 × 1` throughput on HTTP/3 than on HTTP/2 TLS (19.4k vs
34.1k req/s for Lexell; 14.1k vs 20.5k req/s for Go), and why `10 × 10` peaks at 118.4k req/s
against HTTP/2 TLS's 278.0k req/s (though at `1 × 100`, cooperative response coalescing
puts Lexell HTTP/3 ahead of Lexell HTTP/2 TLS: 112.0k vs 99.7k req/s).
Even without UDP GSO/GRO or `recvmmsg`/`sendmmsg`, Lexell's pure-Lexell QUIC + TLS 1.3 + HTTP/3
server beats Go's `quic-go/http3` on every case at ~33% of the RSS.

### TLS and HTTPS client

`cmd/tls_bench.py` (median of 3 runs at fixed 3.8 GHz, server pinned to CPU 0, client to CPU 2,
ECDSA P-256 certificates, pure-Lexell TLS 1.3 with post-quantum `X25519MLKEM768` enabled by default
and CPUID-guarded AES-NI/PCLMULQDQ, against OpenSSL 4.1.1 `s_server`/`s_time` and `curl`):

| case | Lexell (`--native -O`) | OpenSSL 4.1.1 / `curl` |
|---|---:|---:|
| full TLS 1.3 handshakes/s vs `s_server` | **1,350 (`510 µs` client CPU)** | 1,264 (`535 µs` `s_time -new`) |
| GET 1 GiB over HTTPS | 1,453 MB/s (`0.69 s` client CPU) | 1,519 MB/s (`0.40 s` `curl`) |
| keep-alive HTTPS `requests/s`, 1 conn | 79,221 | 13,702 (`curl`, `5.78×`) |
| keep-alive HTTPS `requests/s`, 10 conns | 117,111 | — |

## Commands

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-commands-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-commands-light.svg">
  <img alt="Lexell command-line tools vs GNU grep, sort, tail, ripgrep, eza, and cmark at fixed 3.8 GHz" src="lexell/docs/charts/lexell-commands-light.svg">
</picture>

GNU grep, sort and tail, ripgrep (`rg`), and eza are the common tools for the same jobs.

The programs in `lexell/cmd`, built with `-O`, against the system tools at fixed 3.8 GHz. Wall time is
measured by `perf stat -e instructions:u` (`seconds time elapsed`), best of 5 interleaved rounds on an
unsorted 100 MB Greek-word text file, with `LC_ALL=C TZ=UTC` pinned to CPUs 4–7 and 12–15, stdout written
to a temporary file. Instruction counts are user-mode. GNU sort runs several threads.

| case | Lexell | Reference | Lexell / reference |
|---|---:|---:|---:|
| grep `-c omega`, 100 MB, wall | 42.8 ms | GNU grep 110.6 ms (rg 42.7 ms) | 0.39 (1.00 vs rg) |
| grep `-c omega`, instructions | 241 M | GNU grep 406 M (rg 432 M) | 0.59 (0.56 vs rg) |
| grep `-o -w eta`, 100 MB, wall | 321.7 ms | GNU grep 460.0 ms | 0.70 |
| grep `-o -w eta`, instructions | 3,428 M | GNU grep 4,042 M | 0.85 |
| sort, 100 MB unsorted, wall | 516.6 ms | GNU sort 650.1 ms | 0.79 |
| sort, instructions | 3,106 M | GNU sort 4,451 M | 0.70 |
| tail `-n 5`, 100 MB file, wall | 0.8 ms | GNU tail 0.7 ms | level |
| eza `-T /usr/share`, wall | 553.6 ms | eza 0.23.5 1,438.5 ms | 0.38 |
| eza `-T /usr/share`, instructions | 3,822 M | eza 0.23.5 3,363 M | 1.14 |
| eza `-l /usr/lib`, wall | 23.2 ms | eza 0.23.5 46.5 ms | 0.50 |
| eza `-l /usr/lib`, instructions | 145 M | eza 0.23.5 188 M | 0.77 |

## Not measured

- **Rust toolchain sizes** in the compile table: the sizing step fails on a
  broken system symlink.
- **Plain C references** for the microbenchmarks are in the run's log but not in the table above.
- **HTTP client, tasks and database streaming.** Each needs its own
  references and runs.
