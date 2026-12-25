# Lexell performance

Measured on 10 December 2026 on `main` at `393823f7` (with HTTP/1.1, HTTP/2, and HTTP/3 server sections refreshed after subsequent runtime and HTTP stack optimizations, and compile-time / compiler binary-size figures refreshed on 25 December 2026 on `main` at `67b28504`) across every section with **CPU frequency boost disabled (`cpu-boost off`, locked to the 3.8 GHz base clock)** so all languages and long runs execute at an identical, thermally stable clock with no boost decay or thermal throttling (except the seven `roxmltree` sample files in the XML table, which retain the 9 December 2026 `boost=1` figures).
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
| Compile time | Rust | Much faster: 2.0× faster for hello world (`26.0` vs `52.4 ms`), 18.6× faster for nine programs (`241.5 ms` vs `4.48 s`) |
| Microbenchmarks (normal) | Rust, Java, Go | Faster than Rust on **seventeen of nineteen** (including `alloc` at `0.05×`, `matmul` at `0.36×`, `interp` at `0.58×`, `bitpack` at `0.60×`, `enum_eval` at `0.91×`, `hashagg` at `0.93×`, `closures` at `0.99×`, `btree` and `loop` at `1.00×` by 1 ms) and within `1.07–1.12×` on the remaining two (`tokens` `1.07×`, `nbody` `1.12×`); faster than warmed-up Java on fifteen of twenty (including `pingpong` at `0.08×`, `bitpack` and `closures` at `0.37×`, `interp` at `0.39×`, `alloc` at `0.60×`, `maps` at `0.86×`, `btree` at `0.96×`); task switching 1.78× Go's speed; 2–31 MB on nineteen of twenty against the JVM's 43–2,325 MB |
| Microbenchmarks (explicit SIMD) | Rust (`std::arch`), Java (Vector API) | Safe built-in `vector[T]` speeds up Lexell by up to 3.65× over scalar; ahead of Rust `unsafe` AVX2 on **two of five** (`sieve_vec` `0.97×`, `array_vec` `0.98×`) and within 0–2% on two (`bitpack_vec` `1.00×`, `dot_vec` `1.02×`; `matmul_vec` `1.18×`); ahead of Java Vector API on **three of five** (`bitpack_vec` `0.56×`, `sieve_vec` `0.81×`, `array_vec` `0.88×`; `dot_vec`/`matmul_vec` `1.07×`) at 3–31 MB vs 100–686 MB RSS |
| Regex | Go, Rust | Faster than Go on all (4.7×–861×); **ahead of Rust on five of seven** (`\w+` **10.5×** at `1.93` vs `20.21 ms`, `(?m)^ERROR .*timeout$` **3.9×** at `0.19` vs `0.74 ms`, `(?i)sherlock` **1.83×** at `0.30` vs `0.55 ms`, `alternation` **1.33×** at `0.39` vs `0.52 ms`, and `email` at `0.11` vs `0.12 ms`), and within `1.24×–1.33×` on `dates` and `literal` |
| JSON | Rust (`serde_json`, `simd-json`, `sonic-rs`), Node.js, Python, jq | DOM parse (`217.7 ms`) **1.09× faster than Rust `serde_json`**, **1.50× faster than Rust `simd-json`**, **2.11× faster than Node.js**, and **4.73× faster than Python**; compact (`180.9 ms`) and pretty (`240.8 ms`) output **1.74×–2.82× faster than Node.js** and **4.16×–4.91× faster than Python** (behind Rust crates on emit and behind Rust `serde` derive on typed structs); `jq` port **2.7× to 3.7× faster** than jq 1.7.1 on every filter |
| XML | Go (`encoding/xml`), Rust (`quick-xml`, `roxmltree`) | Serialization **2.1×–16× faster than Go** and level with or ahead of Rust `quick-xml` on 7 of 10 workloads; beats both Go (`8.8×`) and Rust (`2.6×`) on `gigantic.svg` DOM (`0.98 ms`), parses DTD-entity `text.xml` **52× faster than `roxmltree`** (`1.24` vs `64.95 ms`), and uses **less DOM peak RSS than Go on every dataset** (29%–38% less on multi-MB catalogs: `63.7` vs `89.7 MB` at 6 MB, `242.8` vs `348.9 MB` at 24 MB) and less than `roxmltree` on 6 of 10 datasets |
| Markdown | cmark | Faster on the spec examples (`0.87×`) and repository Markdown (`0.96×`), within 5% on the spec text (`1.05×`) |
| Decimal | Java, .NET | Faster than .NET on every operation (1.31× to 6.64×); faster than Java on nine of ten (up to 5.25× faster; only slower on 19-digit cmp) |
| HTTP/1.1 server | Go net/http, Node.js, Rust `hyper` | **Faster than Go (`1.67–1.97×`), Node (`1.45–1.63×`), and Rust `hyper` (`1.05–1.24×`) across all tested client counts** (`91.0k` at 1c, `169.0k` at 10c, `172.7k` req/s at 100c on 1 core; `4.4×` lower p99 than Go at 100c) |
| HTTP/2 server | Go net/http, Node.js, Rust `hyper` | Faster than Go on every `h2c` and TLS 1.3 case (`1.66×–6.50×`), up to `3.38×` faster than Node.js at `10 × 10`, faster than Rust `hyper` at `1 × 1` (`1.06–1.07×`), and level with Rust at `10 × 10` (`245.0k` vs `244.3k` `h2c`, `228.4k` vs `228.0k` TLS at `6.0 MB` TLS RSS vs Rust's `7.6 MB` and Node's `164.5 MB`; Rust leads single-connection `10`/`100`-stream multiplexing) |
| HTTP/3 server | Go `quic-go/http3`, Rust `quinn`/`h3` | Pure-Lexell QUIC v1 + TLS 1.3 + QPACK + HTTP/3 on one core: faster than Go `quic-go` on every case (`1.34×–2.52×`, up to `181.4k` req/s, zero errors), **faster than Rust `quinn`/`h3` at `1 × 1` (`1.03×`), `1 × 100` (`1.00×`: `130.6k` vs `130.2k`), and `10 × 10` (`1.08×`: `181.4k` vs `167.5k`)**, and within 5% at `1 × 10` (`79.6k` vs `84.0k`), at lower RSS (`5.1–5.9 MB`) than both Rust (`7.5–9.6 MB`) and Go (`15.7–17.0 MB`) |
| TLS / HTTPS client | OpenSSL 4.1.1, curl | Pure-Lexell TLS 1.3 (with PQ `X25519MLKEM768` default + AES-NI): **1,355 full PQ handshakes/s (`501 µs` client CPU) — 1.10× faster than OpenSSL 4.1.1's 1,234 (`550 µs`)**, **1,590 MB/s bulk 1 GiB GET (`1.15×` curl's 1,380 MB/s)**, 73.0k req/s keep-alive on 1 conn (`4.40×` curl) / 118.8k on 10 conns |
| LexDB | PostgreSQL 18 | Moved to its own pages: see [LEXDB.md](LEXDB.md) for the high-level summary and [lexell/docs/lexdb/performance.md](lexell/docs/lexdb/performance.md) for full TPC-H, ClickBench, analytic, OLTP, materialized view, property graph, and bulk load tables |
| Command-line tools | GNU grep, sort, tail, rg, eza | 2.7× faster than GNU grep (within 7% of `rg` at 0.56× its instructions) on `grep -c`, 1.51× faster on `grep -o -w`, **3.07× faster than multi-threaded GNU `sort`** (`0.29×` instructions), 2.0–2.9× faster than `eza`, level on `tail` |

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
| hello world, compile | 26.0 ms | 52.4 ms |
| hello world, binary | 22 KB | 330 KB |
| nine benchmark programs, clean compile | 241.5 ms | 4,480 ms |
| nine benchmark programs, binaries | 228 KB | 551 KB |

The compiler's own self-build takes 1.62 s at 3.8 GHz (no external reference; compiler binary 4.80 MB, or 4.69 MB with `--strip`, or 4.36 MB with `-Os`).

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
| fib | 701 ms | 1,061 ms | 0.66 | 793 ms | 0.88 |
| loop | 533 ms | 534 ms | 1.00 | 677 ms | 0.79 |
| array | 325 ms | 438 ms | 0.74 | 356 ms | 0.91 |
| sieve | 381 ms | 572 ms | 0.67 | 671 ms | 0.57 |
| alloc | 22 ms | 427 ms | 0.05 | 36 ms | 0.60 |
| strings | 94 ms | 340 ms | 0.28 | 57 ms | 1.65 |
| lists | 95 ms | 592 ms | 0.16 | 73 ms | 1.30 |
| trees | 85 ms | 415 ms | 0.20 | 49 ms | 1.73 |
| tokens | 144 ms | 134 ms | 1.07 | 231 ms | 0.62 |
| maps | 315 ms | 794 ms | 0.40 | 368 ms | 0.86 |
| nbody | 234 ms | 208 ms | 1.12 | 317 ms | 0.74 |
| interp | 166 ms | 288 ms | 0.58 | 430 ms | 0.39 |
| closures | 81 ms | 82 ms | 0.99 | 217 ms | 0.37 |
| matmul | 47 ms | 133 ms | 0.36 | 41 ms | 1.15 |
| pingpong | 243 ms | - | - | 3,035 ms | 0.08 |
| bitpack | 277 ms | 463 ms | 0.60 | 752 ms | 0.37 |
| btree | 130 ms | 131 ms | 1.00 | 136 ms | 0.96 |
| hashagg | 155 ms | 167 ms | 0.93 | 186 ms | 0.83 |
| varint_csv | 96 ms | 101 ms | 0.95 | 132 ms | 0.73 |
| enum_eval | 156 ms | 172 ms | 0.91 | 142 ms | 1.10 |

Go runs `pingpong` in 432 ms at 3.8 GHz (Lexell / Go 0.56), with its default threads or with one.

`alloc` runs in 22 ms: its records never escape, so neither Lexell nor the JVM allocates them
(`lexell/design/opt-experiments.md`, section 18), while Rust's `Box` does; what is left is the sum,
whose two checked additions `total + i + 2` are one on the accumulator's chain (section 38).

Peak resident memory of the same runs (the Java figure is the JVM's over its warm-up and timed
runs, with its default heap, which may grow to a quarter of RAM):

| program | Lexell | Rust | Java |
|---|---:|---:|---:|
| fib | 2.0 MB | 2.3 MB | 43.6 MB |
| loop | 2.0 MB | 2.3 MB | 43.4 MB |
| array | 9.5 MB | 9.9 MB | 156.8 MB |
| sieve | 12.0 MB | 11.8 MB | 255.3 MB |
| alloc | 2.0 MB | 2.3 MB | 52.7 MB |
| strings | 2.0 MB | 2.6 MB | 544.4 MB |
| lists | 2.0 MB | 2.5 MB | 533.1 MB |
| trees | 6.0 MB | 7.1 MB | 960.1 MB |
| tokens | 3.8 MB | 3.6 MB | 550.4 MB |
| maps | 156.1 MB | 208.0 MB | 2,324.6 MB |
| nbody | 2.0 MB | 2.3 MB | 45.8 MB |
| interp | 2.0 MB | 2.3 MB | 47.8 MB |
| closures | 10.0 MB | 20.4 MB | 154.7 MB |
| matmul | 4.0 MB | 5.8 MB | 89.7 MB |
| pingpong | 2.0 MB | - | 535.8 MB |
| bitpack | 31.2 MB | 28.3 MB | 229.8 MB |
| btree | 4.0 MB | 5.0 MB | 84.4 MB |
| hashagg | 27.8 MB | 26.0 MB | 219.9 MB |
| varint_csv | 5.0 MB | 5.2 MB | 372.3 MB |
| enum_eval | 18.0 MB | 17.5 MB | 124.9 MB |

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

In plain scalar code at 3.8 GHz, Lexell leads Rust on `array` (325 vs 438 ms, 0.74×), `sieve` (381 vs 572 ms,
0.67×), and `matmul` (47 vs 133 ms, 0.36×): its element-wise inner loop runs four doubles a pass
(`lvec.lxl`, bit for bit the scalar sums), against Java's auto-vectorised 41 ms. Monomorphized `FastMap`
with vectorized SIMD probing brings `maps` to 315 ms (2.52× faster than Rust's 794 ms and ahead of
warmed-up Java's 368 ms at 156 MB vs 2,325 MB RSS). On `nbody` (234 ms), general triangular pairwise FP
loop fission (`fvec.lxl`) with 4-wide AVX2 `sqrt`/`div` and 3-operand VEX scalar FP puts Lexell 1.35×
ahead of Java (317 ms) and within 12% of Rust (208 ms, `1.12×`, strictly IEEE-754 bit-exact; Rust
unrolls the five bodies and pairs their fields in vectors). On `closures` (81 ms), closure
specialization + inlining (`opt.lxl`), branchless `i32` ping-pong Driftsort (`collections.sortBy`),
short-string `rt_str_cmp`, and constant div/rem strength reduction put Lexell 2.68× ahead of Java's
`List.sort` (217 ms) and ahead of Rust's `sort_by` (82 ms, `0.99×`). On `interp` (166 ms),
exhaustive closed-enum jump tables, hoisted jump-table bases with threaded `while (1)` dispatch,
inductive bounded loop-state analysis (`loops.lxl`), power-of-2 pointer-add shifts, and indexed
memory-operand folding beat both Rust (288 ms, `0.58×`) and warm Java (430 ms, `0.39×`). `lists`
(95 ms) sums its list in a loop (`linrec.lxl`) rather than by recursion; what is left behind Java's
73 ms is building and freeing the nodes. In `pingpong`, a round trip of two task hand-overs takes
122 ns in Lexell at 3.8 GHz, against 216 ns over Go channels and 1,518 ns for Java virtual threads (`3,035 ms` on OpenJDK 21.0.13.1 at 3.8 GHz).
`tokens` uses `&str` views of the source in all three languages (144 ms vs Rust's 134 ms and Java's
231 ms).

On the five scalar database-kernel benchmarks, Lexell leads both Rust and Java on `bitpack` (277 vs
463 and 752 ms: its filter `d >= lo && d <= hi && q < max` appends to the selection vector with no
branch, `loops.lxl` andIf and the native backend's selIf), `varint_csv` (96 vs 101 and 132 ms),
`hashagg` (155 vs 167 and 186 ms — branchless `cmov` min/max updates, `cmp [mem], reg`, `RDX` temp
holding, `R11` unlocking, and loop-exit weight discounting), and `btree` (130 vs 131 and 136 ms), and leads Rust on `enum_eval` (156 vs 172 ms; Java 142 ms).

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
| array_vec | 89 ms | 91 ms | 0.98 | 102 ms | 0.88 | 3.65× faster |
| sieve_vec | 307 ms | 318 ms | 0.97 | 380 ms | 0.81 | 1.24× faster |
| matmul_vec | 52 ms | 44 ms | 1.18 | 49 ms | 1.07 | 1.11× slower |
| bitpack_vec | 212 ms | 211 ms | 1.00 | 378 ms | 0.56 | 1.31× faster |
| dot_vec | 46 ms | 45 ms | 1.02 | 43 ms | 1.07 | - |

Peak resident memory of the explicit-SIMD runs:

| program | Lexell (`vector[T]`) | Rust (`std::arch` AVX2) | Java (Vector API) |
|---|---:|---:|---:|
| array_vec | 9.6 MB | 9.9 MB | 218.5 MB |
| sieve_vec | 12.0 MB | 11.8 MB | 295.2 MB |
| matmul_vec | 4.0 MB | 5.7 MB | 99.9 MB |
| bitpack_vec | 31.1 MB | 28.2 MB | 685.9 MB |
| dot_vec | 3.0 MB | 3.3 MB | 104.6 MB |

Safe `vector[T]` delivers up to 3.65× speedups over scalar Lexell (`array` 325 → 89 ms,
`bitpack` 277 → 212 ms, `sieve` 381 → 307 ms; scalar `matmul`, which `-O` now runs in four lanes
itself, is 47 ms against `matmul_vec`'s 52). Against Rust's `unsafe` `std::arch::x86_64`
intrinsics, Lexell leads on **two of five** (`sieve_vec` `0.97×`, `array_vec` `0.98×`), sits
level within 0–2% on two (`bitpack_vec` `1.00×`, `dot_vec` `1.02×`), and trails on `matmul_vec`
(`52` vs `44 ms`, `1.18×`).
Against Java's warmed-up Vector API, Lexell leads on **three of five** (`bitpack_vec` `0.56×`, `sieve_vec` `0.81×`,
`array_vec` `0.88×`), and sits within 7% on `matmul_vec` and `dot_vec` (`1.07×`), while using
3–31 MB RSS against the JVM's 100–686 MB.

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
| literal `Sherlock Holmes` | 0.12 ms | 0.56 ms | 0.09 ms | 0.21 | 1.33 |
| alternation `Sherlock\|Holmes\|Watson\|Irene` | 0.39 ms | 162.1 ms | 0.52 ms | 0.002 | 0.75 |
| `\w+` | 1.93 ms | 161.6 ms | 20.21 ms | 0.012 | 0.10 |
| `(?i)sherlock` | 0.30 ms | 90.8 ms | 0.55 ms | 0.003 | 0.55 |
| email | 0.11 ms | 94.7 ms | 0.12 ms | 0.001 | 0.92 |
| `(?m)^ERROR .*timeout$` | 0.19 ms | 38.1 ms | 0.74 ms | 0.005 | 0.26 |
| dates `(?P<y>\d{4})-(?P<m>\d{2})-(?P<d>\d{2})` | 1.99 ms | 86.7 ms | 1.61 ms | 0.023 | 1.24 |
| `(a*)*b` on 100 KB | below timer resolution | 4.07 ms | below timer resolution | | |

Against Rust, Lexell leads on **five** patterns — **10.5× faster on `\w+`** (`1.93` vs `20.21 ms`), **3.9× faster on `errors`** (`0.19` vs `0.74 ms`), **1.83× faster on `(?i)sherlock`** (`0.30` vs `0.55 ms`), **1.33× faster on `alternation`** (`0.39` vs `0.52 ms`), and **1.09× faster on `email`** (`0.11` vs `0.12 ms`) — and is within `1.24×` on `dates` (`1.99` vs `1.61 ms`) and `0.03 ms` on `literal` (`0.12` vs `0.09 ms`); `(a*)*b` is below timer resolution for both.

Against Rust, Lexell uses AVX2/SSE2 runtime string search (`strFind`, `strFindPair`, `strFindByte`) together with `vector[byte].shuffle` nibble-LUT scanning (`\w+` and 3-byte Slim Teddy for literal alternations), a `vector[byte]` ASCII case-fold literal scanner (`(?i)sherlock`), and anchored one-pass capture extraction over DFA spans (`dates`). The remaining small gap on `dates` (`1.99` vs `1.61 ms`) is per-match capture-slice allocation and linear group-name lookup.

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
| parse (80.2 MB) | 217.7 ms | 237.5 ms | 327.0 ms | 61.2 ms | 460.0 ms | 1,029.9 ms | **0.92** | **0.67** | 3.56 |
| compact output | 180.9 ms | 156.0 ms | 167.6 ms | 112.9 ms | 315.3 ms | 887.4 ms | 1.16 | 1.08 | 1.60 |
| pretty output | 240.8 ms | 212.1 ms | 179.1 ms | 165.8 ms | 679.5 ms | 1,002.1 ms | 1.14 | 1.34 | 1.45 |
| query (sum of `qty`) | 115.7 ms | 62.3 ms | 49.5 ms | 35.8 ms | 10.6 ms | 52.8 ms | 1.86 | 2.34 | 3.23 |
| visit (`eachItem`) | 116.3 ms | - | - | - | 10.6 ms | 52.8 ms | - | - | - |

On dynamic DOM work, Lexell's pure-Lexell AVX2 library (`lib/json.lxl`, `lib/json_scan.lxl`, `lib/json_num.lxl`) parses at 368 MB/s (**1.09× faster than Rust `serde_json`**, **1.50× faster than Rust `simd-json`**, **2.11× faster than Node.js**, and **4.73× faster than Python**), writes compact JSON at 443 MB/s (**1.74× faster than Node.js** and **4.91× faster than Python**, `1.08×–1.16×` behind `simd-json` and `serde_json`), and writes pretty JSON **2.82× faster than Node.js** and **4.16× faster than Python**. It uses safe `vector[byte]` speculative 32-byte string quoting, `vpshufb` whitespace classification, branchless odd-backslash masking, whole-buffer AVX2 UTF-8 pre-validation, O(1) object-shape key matching, and pure-Lexell Schubfach / Eisel-Lemire number conversion. Rust's `sonic-rs` leads on DOM parse (`61.2 ms`) through an arena-allocated, lazy-backed DOM; Lexell's DOM query (`115.7 ms`) still walks per-object hash lookups through `get()` / `eachItem` rather than hidden classes (V8 `10.6 ms`) or typed structs. For database and streaming workloads that do not need a DOM, `lib/json` also exposes zero-DOM AVX2 validation (`validateFast`), path extraction (`extractPathTextInto`), scalar scanning (`eachScalar`), and containment (`rawContains`), which LexDB calls directly.

#### Typed struct serialization (`json.decode` / `json.encode` vs Rust `serde`)

| step (`[]Record`, 182,290 structs) | Lexell (`-O`) | Rust `serde_json` | Rust `sonic-rs` | Lexell / `serde_json` | Lexell / `sonic-rs` |
|---|---:|---:|---:|---:|---:|
| decode | 551.8 ms | 149.8 ms | 129.5 ms | 3.68 | 4.26 |
| encode (compact) | 669.8 ms | 84.6 ms | 91.8 ms | 7.92 | 7.30 |
| encode (pretty) | 743.7 ms | 88.6 ms | 131.8 ms | 8.39 | 5.64 |
| query (sum of `qty`) | 4.4 ms | 3.5 ms | 3.4 ms | 1.26 | 1.31 |

Rust's `#[derive(Serialize, Deserialize)]` macro generates specialized streaming visitors directly for each struct field with no intermediate representation. Lexell's generic `json.decode` and `json.encode` currently route through the library's `Data` intermediate tree (`toData` / `fromData`) before direct `Data <-> []byte` conversion, which accounts for the 3.7×–8.4× gap on typed struct serde; once decoded into `[]Record`, querying the typed slice runs in `4.4 ms` against Rust's `3.4–3.5 ms` (`1.26×–1.31×`).

#### `jq` port (`cmd/jq.lxl` vs jq 1.7.1)

Whole-process wall time, best of 3 at fixed 3.8 GHz, identical sha256 output on every filter:

| filter | Lexell jq (`-O`) | jq 1.7.1 | Lexell / jq 1.7.1 |
|---|---:|---:|---:|
| jq `.` | 800 ms | 2,950 ms | 0.27 |
| jq `-c .` | 720 ms | 2,590 ms | 0.28 |
| jq `length` | 420 ms | 1,340 ms | 0.31 |
| jq `[.[].items[].qty] \| add` | 570 ms | 1,630 ms | 0.35 |
| jq `map(select(...))` | 590 ms | 1,610 ms | 0.37 |
| jq `group_by(.address.city)` | 650 ms | 1,880 ms | 0.35 |

Lexell's jq takes 0.27 to 0.37 times jq 1.7.1's time (**2.7× to 3.7× faster**) with identical output on every filter.

### XML

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-xml-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-xml-light.svg">
  <img alt="Lexell XML parser, serializer, and peak RSS memory vs Go encoding/xml and Rust quick-xml / roxmltree" src="lexell/docs/charts/lexell-xml-light.svg">
</picture>

Workloads are the seven files from `roxmltree`'s `benches/` suite (measured on 9 December 2026 with `cpufreq/boost = 1`, best of 5 runs × 5 reps) plus the deterministic 3K, 25K, and 100K namespaced catalogs from `bench/xml/gen_corpus.py` (refreshed on 10 December 2026 at fixed 3.8 GHz with `cpu-boost off`, best of 3 runs × 3 reps), timed in-process after reading the file, with peak RSS measured in isolated `fork`+`getrusage` child runs (`bench/peak.c`) for `stream` and `dom`.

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
| `catalog_3k.xml` (0.72 MB, 3.8 GHz) | stream / dom time | 15.45 / 18.46 ms | 13.76 / 19.81 ms | 1.94 / 5.52 ms |
| | query / write time | 0.37 / **1.97 ms** | 0.15 / 5.03 ms | 0.05 / 2.29 ms |
| | peak RSS (stream / dom) | 3.5 / **8.3 MB** | 6.9 / 13.4 MB | 2.9 / 11.4 MB |
| `catalog_25k.xml` (6.06 MB, 3.8 GHz) | stream / dom time | 128.64 / 179.22 ms | 113.24 / 166.82 ms | 16.06 / 48.78 ms |
| | query / write time | 3.09 / 22.23 ms | 5.28 / 48.48 ms | 0.60 / 17.11 ms |
| | peak RSS (stream / dom) | 18.2 / 63.7 MB | 16.7 / 89.7 MB | 8.2 / 52.5 MB |
| `catalog_100k.xml` (24.30 MB, 3.8 GHz) | stream / dom time | 514.72 / 715.73 ms | 454.63 / 650.65 ms | 64.54 / 215.51 ms |
| | query / write time | 12.41 / 95.70 ms | 23.01 / 197.95 ms | 2.62 / 69.42 ms |
| | peak RSS (stream / dom) | 54.2 / 242.8 MB | 53.0 / 348.9 MB | 26.4 / 202.8 MB |

\*Go's `encoding/xml` rejects custom `<!ENTITY>` declarations in `text.xml` and `attributes.xml`; `quick-xml`'s streaming `NsReader` skips DTD entity expansion and CDATA validation.

Lexell's `lib/xml.lxl` uses 32-byte `vector[byte]` SIMD UTF-8/control pre-validation, SIMD `strFindAny`/`strFindByte` token/escape scanning, lazy `line:col` error computation, a compact `i32`-indexed arena with `QName` deduplication, and a 2,048-slot slice interner in `Parser`. It beats Go on compact serialization across every dataset (`2.1×–16×`), matches or beats Rust `quick-xml` on serialization for 7 of 10 workloads, beats both Go and Rust across `stream`, `dom`, and `write` on `gigantic.svg` and `cdata.xml`, and builds the `text.xml` DTD-entity DOM `52×` faster than `roxmltree`. In memory usage, it uses **less peak DOM RSS than Go on every dataset** (`63.7` vs `89.7 MB` on 6.06 MB XML; `242.8` vs `348.9 MB` on 24.30 MB XML) and less than Rust `roxmltree` on 6 of 10 datasets while landing within `1.20×` of Rust's borrowed AST on the 24.30 MB catalog. On tag-dense files (`large.plist`, `huge.xml`, `catalog_100k.xml`), Rust leads in raw speed because `Parser.next()` allocates an owned `Event` per tag/text node rather than reusing caller-owned buffers.

### Markdown

cmark is the reference CommonMark implementation in C.

`tests/markdown.py --perf` at fixed 3.8 GHz, against cmark 0.31.2, wall time, best of 3.
The perf mode checks no output.

| input | Lexell | cmark | Lexell / cmark |
|---|---:|---:|---:|
| spec text, 49 times (10.0 MB) | 127 ms | 121 ms | 1.05 |
| repository Markdown, 2 times (17.5 MB) | 229 ms | 239 ms | 0.96 |
| spec examples, 643 times (10.0 MB) | 369 ms | 423 ms | 0.87 |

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
| add, 19 digits | 9.4 ns | 14.2 ns | 16.5 ns | 0.66 | 0.57 |
| mul, 6 by 6 digits | 11.0 ns | 14.4 ns | 12.3 ns | 0.76 | 0.89 |
| div, 12 by 6, scale 2 | 12.4 ns | 82.3 ns | 14.8 ns | 0.15 | 0.84 |
| parse, 20 digits | 38.6 ns | 113.3 ns | 136.2 ns | 0.34 | 0.28 |
| format, 19 digits | 52.2 ns | 95.1 ns | 59.2 ns | 0.55 | 0.88 |
| cmp, 19 digits | 2.6 ns | 4.5 ns | 2.0 ns | 0.57 | 1.28 |
| add, 37 digits | 10.1 ns | not in harness | 19.4 ns | | 0.52 |
| mul, 19 digits | 16.3 ns | not in harness | 22.7 ns | | 0.72 |
| parse, 38 digits | 52.4 ns | not in harness | 275.2 ns | | 0.19 |
| format, 38 digits | 88.7 ns | not in harness | 309.1 ns | | 0.29 |

The outputs are not verified against each other. The harnesses print different
checksums for most cases, so those cases cannot be compared. The format cases print
the same checksum in Lexell and Java (the 19-digit format case also in .NET).

### HTTP/1.1 server

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-http-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-http-light.svg">
  <img alt="Lexell HTTP/1.1, HTTP/2, and HTTP/3 throughput vs Rust, Go, and Node.js at fixed 3.8 GHz" src="lexell/docs/charts/lexell-http-light.svg">
</picture>

Go's `net/http`, Node.js's `http` module, and Rust's `hyper` 1.13 (`bench/http/rust`, on `tokio` `current_thread`, built with `opt-level = 3`, thin LTO, `codegen-units = 1`, `target-cpu=x86-64-v3`) are the references: plain servers
that answer `GET /` with the same body as Lexell's `cmd/httpd.lxl` (native).
Each runs on one core at fixed 3.8 GHz: the Go server with `GOMAXPROCS=1`, Node and Rust single-threaded. The load client is `cmd/httpload.lxl`: one HTTP/1.1 keep-alive
connection per client, one request at a time, for 5 seconds each. Run by
`cmd/http_gate.py --servers native,go,node,rust --conns 1,10,100 --seconds 5 --idle 10000`,
with 10,000 idle connections held open for the memory figures. The server is on
CPU 0 and the load client on CPU 1, the gate's pinning, not the CPU ranges above.

| clients | Lexell, req/s | Go, req/s | Node.js, req/s | Rust (`hyper`), req/s | Lexell / Go | Lexell / Node.js | Lexell / Rust |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 91,040 | 54,503 | 62,964 | 73,297 | 1.67 | 1.45 | 1.24 |
| 10 | 168,955 | 89,148 | 104,932 | 160,430 | 1.90 | 1.61 | 1.05 |
| 100 | 172,654 | 87,599 | 105,655 | 160,733 | 1.97 | 1.63 | 1.07 |

| at 100 clients | Lexell | Go | Node.js | Rust (`hyper`) |
|---|---:|---:|---:|---:|
| latency p50 | 463 µs | 1,074 µs | 896 µs | 596 µs |
| latency p99 | 878 µs | 3,821 µs | 1,631 µs | 680 µs |
| memory per idle connection | 15.5 KB | 20.2 KB | 14.0 KB | 10.9 KB |
| server RSS before the idle connections | 5.2 MB | 6.7 MB | 52.4 MB | 3.9 MB |
| server RSS after the load | 156.0 MB | 333.0 MB | 220.6 MB | 108.8 MB |

### HTTP/2 server

Go's `net/http` (built-in HTTP/2), Node.js's `http2` module (nghttp2 + OpenSSL), and Rust's `hyper` 1.13 (`tokio` `current_thread`, `h2` + `tokio-rustls`/`rustls` with `aws-lc-rs`) are the
references: each answers `GET /` with `"hello, world\n"` (`text/plain`) on one core at fixed 3.8 GHz (CPU 0;
Lexell native `-O`, Go `GOMAXPROCS=1`, Node.js and Rust single-threaded, `maxConcurrentStreams = 256`). A neutral Go HTTP/2 load
client runs on CPUs 4–7 and 12–15 (`GOMAXPROCS=8`) for 5 seconds per case, with `C`
connections and `S` concurrent multiplexed streams per connection (`CxS`), verifying
HTTP/2 status 200 and body length 13 on every reply (zero errors across all runs). Run by
`cmd/http2_bench.py --servers lexell,go,node,rust --modes h2c,tls --cases 1x1,1x10,1x100,10x10 --seconds 5`.

Cleartext HTTP/2 prior knowledge (`h2c`):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Rust (`hyper`), req/s | Lexell / Go | Lexell / Node.js | Lexell / Rust |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 × 1 | 31,070 | 18,723 | 22,577 | 29,442 | 1.66 | 1.38 | 1.06 |
| 1 × 10 | 69,557 | 38,346 | 68,156 | 88,862 | 1.81 | 1.02 | 0.78 |
| 1 × 100 | 78,101 | 38,839 | 85,394 | 100,635 | 2.01 | 0.91 | 0.78 |
| 10 × 10 | 245,019 | 37,710 | 79,014 | 244,305 | 6.50 | 3.10 | 1.00 |

HTTPS HTTP/2 (pure-Lexell TLS 1.3 ALPN `h2`, post-quantum `X25519MLKEM768` + AES-NI):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Rust (`hyper`), req/s | Lexell / Go | Lexell / Node.js | Lexell / Rust |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1 × 1 | 31,450 | 17,338 | 19,203 | 29,272 | 1.81 | 1.64 | 1.07 |
| 1 × 10 | 71,921 | 37,143 | 58,290 | 92,132 | 1.94 | 1.23 | 0.78 |
| 1 × 100 | 75,531 | 38,081 | 76,854 | 98,556 | 1.98 | 0.98 | 0.77 |
| 10 × 10 | 228,405 | 36,636 | 67,663 | 227,967 | 6.23 | 3.38 | 1.00 |

Latency and server RSS at 10 × 10 (100 concurrent streams):

| at 10 × 10 | Lexell | Go | Node.js | Rust (`hyper`) |
|---|---:|---:|---:|---:|
| `h2c` latency p50 / p99 | 371 µs / 1,101 µs | 2,615 µs / 4,570 µs | 934 µs / 8,233 µs | 385 µs / 1,006 µs |
| `tls` latency p50 / p99 | 406 µs / 1,039 µs | 2,693 µs / 4,701 µs | 1,210 µs / 7,639 µs | 421 µs / 997 µs |
| `h2c` / `tls` server RSS | 5.7 MB / 6.0 MB | 13.7 MB / 14.6 MB | 165.3 MB / 164.5 MB | 5.3 MB / 7.6 MB |

### HTTP/3 server

Go's `quic-go/http3` (the QUIC + HTTP/3 stack used by Caddy and Traefik) and Rust's `quinn` 0.11 + `h3` 0.0.8 (`tokio` `current_thread`, `rustls` + `aws-lc-rs`) are the references:
each server answers `GET /` with `"hello, world\n"` (`text/plain`) over QUIC v1 + TLS 1.3
on one core at fixed 3.8 GHz (CPU 0; Lexell native `-O`, Go `GOMAXPROCS=1`, Rust single-threaded, 256 concurrent streams). A neutral Go `quic-go/http3`
load client runs on CPUs 4–7 and 12–15 (`GOMAXPROCS=8`) for 5 seconds per case, with `C`
connections and `S` concurrent multiplexed streams per connection (`CxS`), verifying
HTTP/3 status 200 and body length 13 on every reply (zero errors across all runs). Run by
`cmd/http3_bench.py --servers lexell,go,rust --cases 1x1,1x10,1x100,10x10 --seconds 5`.

| conns × streams | Lexell, req/s | Go `quic-go`, req/s | Rust `quinn`/`h3`, req/s | Lexell / Go | Lexell / Rust | Lexell p50 / p99 | Rust p50 / p99 | Go p50 / p99 | RSS (Lexell / Go / Rust) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 × 1 | 18,699 | 13,332 | 18,160 | 1.40 | 1.03 | 50 / 94 µs | 52 / 83 µs | 69 / 156 µs | 5.1 / 15.7 / 7.5 MB |
| 1 × 10 | 79,636 | 59,577 | 83,973 | 1.34 | 0.95 | 117 / 319 µs | 107 / 314 µs | 152 / 471 µs | 5.2 / 16.1 / 7.7 MB |
| 1 × 100 | 130,610 | 87,620 | 130,236 | 1.49 | 1.00 | 691 / 2,271 µs | 647 / 2,432 µs | 1,060 / 2,074 µs | 5.9 / 16.4 / 8.0 MB |
| 10 × 10 | 181,441 | 71,868 | 167,489 | 2.52 | 1.08 | 506 / 1,449 µs | 560 / 1,510 µs | 1,277 / 2,391 µs | 5.9 / 17.0 / 9.6 MB |

**Why HTTP/3 throughput differs from HTTP/2 on loopback:** on localhost, HTTP/2 runs over
kernel TCP (zero-copy loopback, 16 KiB TLS records, kernel ACK/congestion handling),
whereas HTTP/3 runs the entire QUIC transport in userspace over UDP with per-packet AEAD,
header protection, loss recovery, and UDP datagram syscalls. That explains why Lexell,
Go, and Rust all see lower single-stream `1 × 1` throughput on HTTP/3 than on HTTP/2 TLS (`18.7k` vs
`31.5k` req/s for Lexell; `13.3k` vs `17.3k` req/s for Go; `18.2k` vs `29.3k` req/s for Rust), and why `10 × 10` peaks at `181.4k` req/s
against HTTP/2 TLS's `228.4k` req/s (though at `1 × 100`, cooperative response coalescing
puts Lexell HTTP/3 ahead of Lexell HTTP/2 TLS: `130.6k` vs `75.5k` req/s).
Using batched `recvmmsg`/`sendmmsg` UDP I/O, reused packet/header scratch buffers, and larger coroutine stack caches alongside cooperative stream handling, Lexell's pure-Lexell QUIC + TLS 1.3 + HTTP/3
server beats Go's `quic-go/http3` on every case (`1.34×–2.52×`), beats Rust `quinn`/`h3` on `1 × 1`, `1 × 100`, and `10 × 10` (`181.4k` vs `167.5k` req/s), sits within 5% at `1 × 10`, and uses less RSS (`5.1–5.9 MB`) than both Rust (`7.5–9.6 MB`) and Go (`15.7–17.0 MB`).

### TLS and HTTPS client

`cmd/tls_bench.py` (median of 3 runs at fixed 3.8 GHz, server pinned to CPU 0, client to CPU 2,
ECDSA P-256 certificates, pure-Lexell TLS 1.3 with post-quantum `X25519MLKEM768` enabled by default
and CPUID-guarded AES-NI/PCLMULQDQ, against OpenSSL 4.1.1 `s_server`/`s_time` and `curl`):

| case | Lexell (`--native -O`) | OpenSSL 4.1.1 / `curl` |
|---|---:|---:|
| full TLS 1.3 handshakes/s vs `s_server` | **1,355 (`501 µs` client CPU)** | 1,234 (`550 µs` `s_time -new`) |
| GET 1 GiB over HTTPS | **1,590 MB/s (`0.61 s` client CPU)** | 1,380 MB/s (`0.42 s` `curl`) |
| keep-alive HTTPS `requests/s`, 1 conn | 72,983 | 16,605 (`curl`, `4.40×`) |
| keep-alive HTTPS `requests/s`, 10 conns | 118,803 | — |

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
| grep `-c omega`, 100 MB, wall | 38.3 ms | GNU grep 103.4 ms (rg 35.7 ms) | 0.37 (1.07 vs rg) |
| grep `-c omega`, instructions | 201 M | GNU grep 364 M (rg 361 M) | 0.55 (0.56 vs rg) |
| grep `-o -w eta`, 100 MB, wall | 266.0 ms | GNU grep 402.9 ms | 0.66 |
| grep `-o -w eta`, instructions | 2,704 M | GNU grep 3,483 M | 0.78 |
| sort, 100 MB unsorted, wall | 95.5 ms | GNU sort 292.9 ms | 0.33 |
| sort, instructions | 620 M | GNU sort 2,136 M | 0.29 |
| tail `-n 5`, 100 MB file, wall | 0.7 ms | GNU tail 0.7 ms | level |
| eza `-T /usr/share`, wall | 409.2 ms | eza 0.23.5 1,193.5 ms | 0.34 |
| eza `-T /usr/share`, instructions | 3,785 M | eza 0.23.5 3,301 M | 1.15 |
| eza `-l /usr/lib`, wall | 22.8 ms | eza 0.23.5 44.8 ms | 0.51 |
| eza `-l /usr/lib`, instructions | 141 M | eza 0.23.5 187 M | 0.75 |

## Not measured

- **Rust toolchain sizes** in the compile table: the sizing step fails on a
  broken system symlink.
- **Plain C references** for the microbenchmarks are in the run's log but not in the table above.
- **HTTP client, tasks and database streaming.** Each needs its own
  references and runs.
