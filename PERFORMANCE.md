# Lexell performance

Measured on 29 November 2026 on `main` (with `FastMap` / `SecureMap` / `HashMap` / `Map` interface, closure specialization, branchless `sortBy` Driftsort, VEX scalar FP, and AVX2 pairwise FP loop fission); the scalar microbenchmarks on 30 November 2026 at `8fa04c0d` (branch-free filter loops, regrouped additions, element-wise float loops in four lanes, and recursions that sum as loops); the JSON section on 1 December 2026 at `c7c2ce59` (pure-Lexell AVX2 `lib/json`, `lib/json_scan`, and `lib/json_num`); and the TLS, HTTP/2, and HTTP/3 sections on 7 December 2026 at `d83f21fc` (pure-Lexell TLS 1.3 + post-quantum `X25519MLKEM768` + CPUID-guarded AES-NI/PCLMULQDQ, zero OpenSSL runtime dependency) with **CPU frequency boost disabled (`cpu-boost off`, locked to the 3.8 GHz base clock)** across every suite so all languages and long runs execute at an identical, thermally stable clock with no boost decay or thermal throttling.
Every number compares Lexell only with external tools.
Lexell's own C backend and earlier builds are not compared.
For LexDB database benchmarks against PostgreSQL 18, see [LEXDB.md](LEXDB.md) and the dedicated [LexDB performance report](lexell/docs/lexdb/performance.md).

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
| Compile time | Rust | Much faster: about 2.2 times for hello world, about 19 times for nine programs |
| Microbenchmarks (normal) | Rust, Java, Go | Faster than Rust on fourteen of nineteen (including `matmul` at `0.26×`, `bitpack` at `0.66×`, `enum_eval` at `0.85×` and `interp` at `0.89×`), level on two (`loop`, `btree`), and within `1.06–1.12×` on the remaining three (`tokens` `1.06×`, `closures` `1.10×`, `nbody` `1.12×`); faster than warmed-up Java on fourteen of twenty (including `pingpong` at `0.25×`, `closures` at `0.39×`, `interp` at `0.40×`, `bitpack` at `0.41×`, `alloc` at `0.60×`, and `maps` and `hashagg` at `0.99×`); task switching about 1.8 times Go's speed; 2–31 MB on nineteen of twenty against the JVM's 50–2,381 MB |
| Microbenchmarks (explicit SIMD) | Rust (`std::arch`), Java (Vector API) | Safe built-in `vector[T]` speeds up Lexell by up to 3.46× over scalar; ahead of Rust `unsafe` AVX2 on `sieve_vec` (`0.98×`), level on `dot_vec` (`1.00×`), within 3–4% on `bitpack_vec` and `array_vec` (`1.03–1.04×`), and `1.23×` on `matmul_vec`; ahead of Java Vector API on `bitpack_vec` (`0.55×`) and `sieve_vec` (`0.72×`) at 3–31 MB vs 144–277 MB RSS |
| Regex | Go, Rust | Faster than Go on all (4.5×–865×); **ahead of Rust on four of seven and level on `email`** (`0.11` vs `0.11 ms`): **10.7× faster on `\w+`** (`1.92` vs `20.48 ms`), **3.7× faster on `(?m)^ERROR .*timeout$`** (`0.20` vs `0.74 ms`), **1.90× faster on `(?i)sherlock`** (`0.29` vs `0.55 ms`), **1.37× faster on `alternation`** (`0.38` vs `0.52 ms`), and within `1.28×–1.33×` on `dates` and `literal` |
| JSON | Rust (`serde_json`, `simd-json`, `sonic-rs`), Node.js, Python, jq | DOM parse (`215.5 ms`) **1.11× faster than Rust `serde_json`**, **1.07× faster than Rust `simd-json`**, **2.12× faster than Node.js**, and **4.63× faster than Python**; compact write (`148.9 ms`) level with `serde_json` (`1.01×`), **1.08× faster than `simd-json`**, and **1.66× faster than Node.js**; pretty write (`191.5 ms`) **1.11× faster than `serde_json`** (behind Rust `sonic-rs` on DOM and behind Rust `serde` derive on typed structs); `jq` port **2.6× to 3.5× faster** than jq 1.7.1 on every filter |
| Markdown | cmark | Faster on the spec examples (`0.88×`), level on repository Markdown (`1.00×`), slightly slower on the spec text (`1.11×`) |
| Decimal | Java, .NET | Faster than .NET on every operation (1.3 to 5.9 times); faster than Java on nine of ten (only slower on 19-digit cmp) |
| HTTP/1.1 server | Go net/http, Node.js | Faster at 1, 10 and 100 clients: 1.5–1.6 times Go's requests a second, 1.3 times Node's (up to 144k req/s on one core at 3.8 GHz, 5.2× lower p99 than Go at 100 clients) |
| HTTP/2 server | Go net/http, Node.js | Faster than both Go (`1.61×–6.86×`) and Node.js (`1.17×–4.04×`) on every `h2c` and TLS 1.3 case (up to 294k req/s `h2c` and 276k req/s pure-Lexell TLS 1.3 on one core at 5.4–5.6 MB RSS vs Node's 156–161 MB) |
| HTTP/3 server | Go `quic-go/http3` | Pure-Lexell QUIC v1 + TLS 1.3 + QPACK + HTTP/3 on one core: faster than Go `quic-go` on every case (`1.24×–1.57×`, up to 119k req/s at 5.2–5.7 MB RSS vs Go's 15.9–16.8 MB, zero errors) |
| TLS / HTTPS client | OpenSSL 4.1.1, curl | Pure-Lexell TLS 1.3 (with PQ `X25519MLKEM768` default + AES-NI): 1,550 MB/s bulk 1 GiB GET (ahead of curl's 1,516 MB/s), 79.1k req/s keep-alive on 1 conn (`5.8×` curl) / 110.4k on 10 conns, 582 full PQ handshakes/s vs OpenSSL's 1,266 |
| LexDB | PostgreSQL 18 | Moved to its own pages: see [LEXDB.md](LEXDB.md) for the high-level summary and [lexell/docs/lexdb/performance.md](lexell/docs/lexdb/performance.md) for full TPC-H, ClickBench, analytic, OLTP, materialized view, property graph, and bulk load tables |
| Command-line tools | GNU grep, sort, tail, rg, eza | 2.6 times faster than GNU grep (half ripgrep's instructions) on `grep -c`, 1.8 times faster on `grep -o -w`, ahead of multi-threaded GNU `sort` (`0.90×` wall, `0.97×` instructions), 1.8–4.9 times faster than `eza`, level on `tail` |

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
| hello world, compile | 23.8 ms | 52.3 ms |
| hello world, binary | 22 KB | 330 KB |
| nine benchmark programs, clean compile | 221.6 ms | 4,240 ms |
| nine benchmark programs, binaries | 219 KB | 551 KB |

The compiler's own self-build takes 889.2 ms at 3.8 GHz (no external reference; compiler binary 3.77 MB at measurement, now 3.26 MB or 3.17 MB with `--strip`).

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
| fib | 715 ms | 1,064 ms | 0.67 | 793 ms | 0.90 |
| loop | 534 ms | 534 ms | 1.00 | 677 ms | 0.79 |
| array | 325 ms | 436 ms | 0.75 | 351 ms | 0.93 |
| sieve | 380 ms | 511 ms | 0.74 | 661 ms | 0.57 |
| alloc | 22 ms | 501 ms | 0.04 | 36 ms | 0.60 |
| strings | 95 ms | 348 ms | 0.27 | 56 ms | 1.69 |
| lists | 94 ms | 605 ms | 0.15 | 73 ms | 1.28 |
| trees | 76 ms | 422 ms | 0.18 | 50 ms | 1.53 |
| tokens | 141 ms | 133 ms | 1.06 | 240 ms | 0.59 |
| maps | 313 ms | 750 ms | 0.42 | 315 ms | 0.99 |
| nbody | 233 ms | 208 ms | 1.12 | 317 ms | 0.74 |
| interp | 169 ms | 190 ms | 0.89 | 424 ms | 0.40 |
| closures | 86 ms | 79 ms | 1.10 | 220 ms | 0.39 |
| matmul | 47 ms | 179 ms | 0.26 | 39 ms | 1.21 |
| pingpong | 246 ms | - | - | 980 ms | 0.25 |
| bitpack | 307 ms | 469 ms | 0.66 | 742 ms | 0.41 |
| btree | 132 ms | 131 ms | 1.00 | 126 ms | 1.04 |
| hashagg | 155 ms | 161 ms | 0.96 | 157 ms | 0.99 |
| varint_csv | 96 ms | 101 ms | 0.95 | 131 ms | 0.73 |
| enum_eval | 153 ms | 179 ms | 0.85 | 143 ms | 1.07 |

Go runs `pingpong` in 440 ms at 3.8 GHz (Lexell / Go 0.56), with its default threads or with one.

`alloc` runs in 22 ms: its records never escape, so neither Lexell nor the JVM allocates them
(`lexell/design/opt-experiments.md`, section 18), while Rust's `Box` does; what is left is the sum,
whose two checked additions `total + i + 2` are one on the accumulator's chain (section 38).

Peak resident memory of the same runs (the Java figure is the JVM's over its warm-up and timed
runs, with its default heap, which may grow to a quarter of RAM):

| program | Lexell | Rust | Java |
|---|---:|---:|---:|
| fib | 2.0 MB | 2.3 MB | 50.3 MB |
| loop | 2.0 MB | 2.3 MB | 50.7 MB |
| array | 9.7 MB | 10.0 MB | 205.8 MB |
| sieve | 12.0 MB | 11.8 MB | 326.8 MB |
| alloc | 2.0 MB | 2.3 MB | 66.9 MB |
| strings | 2.0 MB | 2.7 MB | 546.7 MB |
| lists | 2.0 MB | 2.5 MB | 536.7 MB |
| trees | 6.0 MB | 7.1 MB | 1,339.3 MB |
| tokens | 3.8 MB | 4.7 MB | 553.1 MB |
| maps | 162.7 MB | 207.8 MB | 2,381.0 MB |
| nbody | 2.0 MB | 2.3 MB | 53.0 MB |
| interp | 2.0 MB | 2.3 MB | 53.3 MB |
| closures | 11.5 MB | 21.6 MB | 153.9 MB |
| matmul | 4.0 MB | 5.7 MB | 92.6 MB |
| pingpong | 2.0 MB | - | 542.4 MB |
| bitpack | 31.2 MB | 28.3 MB | 244.9 MB |
| btree | 4.0 MB | 5.3 MB | 90.4 MB |
| hashagg | 27.8 MB | 26.2 MB | 232.8 MB |
| varint_csv | 5.2 MB | 5.2 MB | 401.0 MB |
| enum_eval | 18.0 MB | 17.3 MB | 134.2 MB |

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

In plain scalar code at 3.8 GHz, Lexell leads Rust on `array` (325 vs 436 ms, 0.75×), `sieve` (380 vs 511 ms,
0.74×), and `matmul` (47 vs 179 ms, 0.26×): its element-wise inner loop runs four doubles a pass
(`lvec.lxl`, bit for bit the scalar sums), against Java's auto-vectorised 39 ms. Monomorphized `FastMap`
with vectorized SIMD probing brings `maps` to 313 ms (2.40× faster than Rust's 750 ms and ahead of
warmed-up Java's 315 ms at 163 MB vs 2,381 MB RSS). On `nbody` (233 ms), general triangular pairwise FP
loop fission (`fvec.lxl`) with 4-wide AVX2 `sqrt`/`div` and 3-operand VEX scalar FP puts Lexell 1.36×
ahead of Java (317 ms) and within 12% of Rust (208 ms, `1.12×`, strictly IEEE-754 bit-exact; Rust
unrolls the five bodies and pairs their fields in vectors). On `closures` (86 ms), closure
specialization + inlining (`opt.lxl`), branchless `i32` ping-pong Driftsort (`collections.sortBy`),
short-string `rt_str_cmp`, and constant div/rem strength reduction put Lexell 2.6× ahead of Java's
`List.sort` (220 ms) and within 10% of Rust's `sort_by` (79 ms, `1.10×`). On `interp` (169 ms),
exhaustive closed-enum jump tables, hoisted jump-table bases with threaded `while (1)` dispatch,
inductive bounded loop-state analysis (`loops.lxl`), power-of-2 pointer-add shifts, and indexed
memory-operand folding beat both Rust (190 ms, `0.89×`) and warm Java (424 ms, `0.40×`). `lists`
(94 ms) sums its list in a loop (`linrec.lxl`) rather than by recursion; what is left behind Java's
73 ms is building and freeing the nodes. In `pingpong`, a round trip of two task hand-overs takes
123 ns in Lexell at 3.8 GHz, against 220 ns over Go channels and 490 ns for Java virtual threads.
`tokens` uses `&str` views of the source in all three languages (141 ms vs Rust's 133 ms and Java's
240 ms).

On the five scalar database-kernel benchmarks, Lexell leads both Rust and Java on `bitpack` (307 vs
469 and 742 ms: its filter `d >= lo && d <= hi && q < max` appends to the selection vector with no
branch, `loops.lxl` andIf and the native backend's selIf), `varint_csv` (96 vs 101 and 131 ms) and
`hashagg` (155 vs 161 and 157 ms — branchless `cmov` min/max updates, `cmp [mem], reg`, `RDX` temp
holding, `R11` unlocking, and loop-exit weight discounting), leads Rust on `enum_eval` (153 vs 179 ms;
Java 143 ms), and matches Rust on `btree` (132 vs 131 ms; Java 126 ms).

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
| array_vec | 94 ms | 91 ms | 1.04 | 77 ms | 1.22 | 3.46× faster |
| sieve_vec | 329 ms | 337 ms | 0.98 | 454 ms | 0.72 | 1.16× faster |
| matmul_vec | 54 ms | 44 ms | 1.23 | 48 ms | 1.12 | 1.15× slower |
| bitpack_vec | 209 ms | 204 ms | 1.03 | 381 ms | 0.55 | 1.47× faster |
| dot_vec | 45 ms | 45 ms | 1.00 | 36 ms | 1.26 | - |

Peak resident memory of the explicit-SIMD runs:

| program | Lexell (`vector[T]`) | Rust (`std::arch` AVX2) | Java (Vector API) |
|---|---:|---:|---:|
| array_vec | 9.7 MB | 9.9 MB | 270.9 MB |
| sieve_vec | 12.0 MB | 11.8 MB | 271.7 MB |
| matmul_vec | 4.0 MB | 5.7 MB | 143.9 MB |
| bitpack_vec | 31.2 MB | 28.3 MB | 276.3 MB |
| dot_vec | 3.0 MB | 3.3 MB | 154.4 MB |

Safe `vector[T]` delivers up to 3.46× speedups over scalar Lexell (`array` 325 → 94 ms,
`bitpack` 307 → 209 ms, `sieve` 380 → 329 ms; scalar `matmul`, which `-O` now runs in four lanes
itself, is 47 ms against `matmul_vec`'s 54), and beats or sits within 8% of
Lexell's own C (`gcc -O2`) backend on every workload (`bitpack_vec` 0.66×, `array_vec` 0.97×,
`dot_vec` 1.02×, `sieve_vec` 1.07×, `matmul_vec` 1.08×). Against Rust's `unsafe` `std::arch::x86_64`
intrinsics, Lexell leads on `sieve_vec` (0.98×), matches on `dot_vec` (1.00×), and sits within 3–4%
on `bitpack_vec` (1.03×) and `array_vec` (1.04×); on `matmul_vec` (54 vs 44 ms, 1.23×), single-caller
inlining now inlines `axpy` into the `k` loop with the remaining gap in vector loop scheduling.
Against Java's warmed-up Vector API, Lexell leads on `bitpack_vec` (0.55×) and `sieve_vec` (0.72×),
and trails on `matmul_vec` (1.12×), `array_vec` (1.22×), and `dot_vec` (1.26×), while using
3–31 MB RSS against the JVM's 144–277 MB.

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
| literal `Sherlock Holmes` | 0.12 ms | 0.54 ms | 0.09 ms | 0.22 | 1.33 |
| alternation `Sherlock\|Holmes\|Watson\|Irene` | 0.38 ms | 167.2 ms | 0.52 ms | 0.002 | 0.73 |
| `\w+` | 1.92 ms | 150.5 ms | 20.48 ms | 0.013 | 0.09 |
| `(?i)sherlock` | 0.29 ms | 88.4 ms | 0.55 ms | 0.003 | 0.53 |
| email | 0.11 ms | 95.2 ms | 0.11 ms | 0.001 | 1.00 |
| `(?m)^ERROR .*timeout$` | 0.20 ms | 38.1 ms | 0.74 ms | 0.005 | 0.27 |
| dates `(?P<y>\d{4})-(?P<m>\d{2})-(?P<d>\d{2})` | 1.99 ms | 86.1 ms | 1.56 ms | 0.023 | 1.28 |
| `(a*)*b` on 100 KB | below timer resolution | 4.05 ms | below timer resolution | | |

Against Rust, Lexell leads on **four** patterns — **10.7× faster on `\w+`** (`1.92` vs `20.48 ms`), **3.7× faster on `errors`** (`0.20` vs `0.74 ms`), **1.90× faster on `(?i)sherlock`** (`0.29` vs `0.55 ms`), and **1.37× faster on `alternation`** (`0.38` vs `0.52 ms`) — ties `email` (`0.11` vs `0.11 ms`), and is within `1.28×` on `dates` (`1.99` vs `1.56 ms`) and `0.03 ms` on `literal` (`0.12` vs `0.09 ms`); `(a*)*b` is below timer resolution for both.

Against Rust, Lexell uses AVX2/SSE2 runtime string search (`strFind`, `strFindPair`, `strFindByte`) together with `vector[byte].shuffle` nibble-LUT scanning (`\w+` and 3-byte Slim Teddy for literal alternations), a `vector[byte]` ASCII case-fold literal scanner (`(?i)sherlock`), and anchored one-pass capture extraction over DFA spans (`dates`). The remaining small gap on `dates` (`1.99` vs `1.56 ms`) is per-match capture-slice allocation and linear group-name lookup.

### JSON

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-json-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-json-light.svg">
  <img alt="Lexell JSON library vs Rust serde_json, simd-json, sonic-rs, Node.js, and jq 1.7.1 at fixed 3.8 GHz" src="lexell/docs/charts/lexell-json-light.svg">
</picture>

Rust (`serde_json` 1.0.154, `simd-json` 0.15.1, and `sonic-rs` 0.5.12), Node.js 26.13.1 (V8 `JSON.parse` / `JSON.stringify`), Python 3.14.8 `json`, and jq 1.7.1 are the references.

Measured at fixed 3.8 GHz (`cpu-boost off`, pinned to CPU 4, `LXL_HASH_SEED=42`) on the 80.2 MB generated document from `bench/json/gen_data.py` (182,290 records, 3,827,222 total `qty`). Lexell (`bench/json/json_bench.lxl`, `bench/json/typed_bench.lxl`, `cmd/jq.lxl`) is built natively with `-O`; Rust (`bench/json/rust`) is built with `opt-level = 3`, thin LTO, `codegen-units = 1`, and `target-cpu=x86-64-v3` (matching Lexell's ISA). Library steps are timed in-process after reading the file (best of 5 for Lexell, Rust, and Node.js; best of 3 for Python); `simd-json` mutates its input buffer in place, so its input clone is excluded from timing. Every driver verifies the same record count and `qty` sum; every jq filter's output is sha256-checked against jq 1.7.1.

#### Dynamic DOM (`json.Json` vs Rust, Node.js, and Python)

| step | Lexell (`-O`) | Rust `serde_json` | Rust `simd-json` | Rust `sonic-rs` | Node.js v26 | Python 3.14 | Lexell / `serde_json` | Lexell / `simd-json` | Lexell / `sonic-rs` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| parse (80.2 MB) | 215.5 ms | 238.3 ms | 231.0 ms | 59.8 ms | 456.2 ms | 996.8 ms | **0.90** | **0.93** | 3.60 |
| compact output | 148.9 ms | 147.2 ms | 160.8 ms | 108.8 ms | 247.7 ms | 745.9 ms | 1.01 | **0.93** | 1.37 |
| pretty output | 191.5 ms | 212.4 ms | 175.1 ms | 159.6 ms | 333.6 ms | 782.8 ms | **0.90** | 1.09 | 1.20 |
| query (sum of `qty`) | 108.2 ms | 61.8 ms | 47.4 ms | 35.1 ms | 10.2 ms | 49.0 ms | 1.75 | 2.28 | 3.08 |
| visit (`eachItem`) | 109.0 ms | - | - | - | 10.2 ms | 49.0 ms | - | - | - |

On dynamic DOM work, Lexell's pure-Lexell AVX2 library (`lib/json.lxl`, `lib/json_scan.lxl`, `lib/json_num.lxl`) parses at 372 MB/s (**1.11× faster than Rust `serde_json`**, **1.07× faster than Rust `simd-json`**, **2.12× faster than Node.js**, and **4.63× faster than Python**), writes compact JSON at 538 MB/s (level with `serde_json` at `1.01×`, **1.08× faster than `simd-json`**, **1.66× faster than Node.js**, and **5.01× faster than Python**), and writes pretty JSON **1.11× faster than `serde_json`** and **1.74× faster than Node.js**. It uses safe `vector[byte]` speculative 32-byte string quoting, `vpshufb` whitespace classification, branchless odd-backslash masking, whole-buffer AVX2 UTF-8 pre-validation, O(1) object-shape key matching, and pure-Lexell Schubfach / Eisel-Lemire number conversion. Rust's `sonic-rs` leads on DOM parse (`59.8 ms`) through an arena-allocated, lazy-backed DOM; Lexell's DOM query (`108.2 ms`) still walks per-object hash lookups through `get()` / `eachItem` rather than hidden classes (V8 `10.2 ms`) or typed structs. For database and streaming workloads that do not need a DOM, `lib/json` also exposes zero-DOM AVX2 validation (`validateFast`), path extraction (`extractPathTextInto`), scalar scanning (`eachScalar`), and containment (`rawContains`), which LexDB calls directly.

#### Typed struct serialization (`json.decode` / `json.encode` vs Rust `serde`)

| step (`[]Record`, 182,290 structs) | Lexell (`-O`) | Rust `serde_json` | Rust `sonic-rs` | Lexell / `serde_json` | Lexell / `sonic-rs` |
|---|---:|---:|---:|---:|---:|
| decode | 541.2 ms | 152.2 ms | 129.5 ms | 3.56 | 4.18 |
| encode (compact) | 617.8 ms | 82.3 ms | 86.1 ms | 7.51 | 7.17 |
| encode (pretty) | 670.3 ms | 97.0 ms | 131.5 ms | 6.91 | 5.10 |
| query (sum of `qty`) | 4.3 ms | 3.3 ms | 3.3 ms | 1.31 | 1.30 |

Rust's `#[derive(Serialize, Deserialize)]` macro generates specialized streaming visitors directly for each struct field with no intermediate representation. Lexell's generic `json.decode` and `json.encode` currently route through the library's `Data` intermediate tree (`toData` / `fromData`) before direct `Data <-> []byte` conversion, which accounts for the 3.6×–7.5× gap on typed struct serde; once decoded into `[]Record`, querying the typed slice runs in `4.3 ms` against Rust's `3.3 ms` (`1.31×`).

#### `jq` port (`cmd/jq.lxl` vs jq 1.7.1)

Whole-process wall time, best of 3 at fixed 3.8 GHz, identical sha256 output on every filter:

| filter | Lexell jq (`-O`) | jq 1.7.1 | Lexell / jq 1.7.1 |
|---|---:|---:|---:|
| jq `.` | 811 ms | 2,838 ms | 0.29 |
| jq `-c .` | 733 ms | 2,522 ms | 0.29 |
| jq `length` | 439 ms | 1,299 ms | 0.34 |
| jq `[.[].items[].qty] \| add` | 585 ms | 1,581 ms | 0.37 |
| jq `map(select(...))` | 609 ms | 1,566 ms | 0.39 |
| jq `group_by(.address.city)` | 665 ms | 1,830 ms | 0.36 |

Lexell's jq takes 0.29 to 0.39 times jq 1.7.1's time (**2.6× to 3.5× faster**) with identical output on every filter.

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

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-decimal-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-decimal-light.svg">
  <img alt="Lexell 38-digit Decimal vs .NET System.Decimal and Java BigDecimal at fixed 3.8 GHz" src="lexell/docs/charts/lexell-decimal-light.svg">
</picture>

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
| 1 × 1 | 34,378 | 21,296 | 24,140 | 1.61 | 1.42 |
| 1 × 10 | 89,579 | 43,543 | 72,606 | 2.06 | 1.23 |
| 1 × 100 | 101,423 | 42,857 | 87,035 | 2.37 | 1.17 |
| 10 × 10 | 294,035 | 42,861 | 82,659 | 6.86 | 3.56 |

HTTPS HTTP/2 (pure-Lexell TLS 1.3 ALPN `h2`, post-quantum `X25519MLKEM768` + AES-NI):

| conns × streams | Lexell, req/s | Go, req/s | Node.js, req/s | Lexell / Go | Lexell / Node.js |
|---|---:|---:|---:|---:|---:|
| 1 × 1 | 34,101 | 20,497 | 22,408 | 1.66 | 1.52 |
| 1 × 10 | 91,377 | 40,995 | 61,896 | 2.23 | 1.48 |
| 1 × 100 | 99,892 | 41,537 | 79,662 | 2.40 | 1.25 |
| 10 × 10 | 276,096 | 41,378 | 68,307 | 6.67 | 4.04 |

Latency and server RSS at 10 × 10 (100 concurrent streams):

| at 10 × 10 | Lexell | Go | Node.js |
|---|---:|---:|---:|
| `h2c` latency p50 / p99 | 316 µs / 868 µs | 2,331 µs / 3,695 µs | 939 µs / 7,918 µs |
| `tls` latency p50 / p99 | 344 µs / 849 µs | 2,393 µs / 3,948 µs | 1,218 µs / 7,670 µs |
| `h2c` / `tls` server RSS | 5.4 MB / 5.6 MB | 14.0 MB / 14.6 MB | 155.5 MB / 161.2 MB |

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
| 1 × 1 | 20,620 | 14,859 | 1.39 | 46 µs / 75 µs | 65 µs / 113 µs | 5.2 MB / 15.9 MB |
| 1 × 10 | 87,250 | 62,605 | 1.39 | 106 µs / 288 µs | 146 µs / 448 µs | 5.2 MB / 16.0 MB |
| 1 × 100 | 111,797 | 90,237 | 1.24 | 865 µs / 2,474 µs | 1,038 µs / 1,966 µs | 5.7 MB / 16.3 MB |
| 10 × 10 | 118,855 | 75,646 | 1.57 | 827 µs / 1,628 µs | 1,213 µs / 2,211 µs | 5.7 MB / 16.8 MB |

**Why HTTP/3 throughput differs from HTTP/2 on loopback:** on localhost, HTTP/2 runs over
kernel TCP (zero-copy loopback, 16 KiB TLS records, kernel ACK/congestion handling),
whereas HTTP/3 runs the entire QUIC transport in userspace over UDP with per-packet AEAD,
header protection, loss recovery, and UDP datagram syscalls. That explains why both Lexell
and Go see lower single-stream `1 × 1` throughput on HTTP/3 than on HTTP/2 TLS (20.6k vs
34.1k req/s for Lexell; 14.9k vs 20.5k req/s for Go), and why `10 × 10` peaks at 118.9k req/s
against HTTP/2 TLS's 276.1k req/s (though at `1 × 100`, cooperative response coalescing
puts Lexell HTTP/3 ahead of Lexell HTTP/2 TLS: 111.8k vs 99.9k req/s).
Even without UDP GSO/GRO or `recvmmsg`/`sendmmsg`, Lexell's pure-Lexell QUIC + TLS 1.3 + HTTP/3
server beats Go's `quic-go/http3` on every case at ~34% of the RSS.

### TLS and HTTPS client

`cmd/tls_bench.py` (median of 3 runs at fixed 3.8 GHz, server pinned to CPU 0, client to CPU 2,
ECDSA P-256 certificates, pure-Lexell TLS 1.3 with post-quantum `X25519MLKEM768` enabled by default
and CPUID-guarded AES-NI/PCLMULQDQ, against OpenSSL 4.1.1 `s_server`/`s_time` and `curl`):

| case | Lexell (`--native -O`) | OpenSSL 4.1.1 / `curl` |
|---|---:|---:|
| full TLS 1.3 handshakes/s vs `s_server` | 582 (`1,482 µs` client CPU) | 1,266 (`535 µs` `s_time -new`) |
| GET 1 GiB over HTTPS | 1,550 MB/s (`0.69 s` client CPU) | 1,516 MB/s (`0.41 s` `curl`) |
| keep-alive HTTPS `requests/s`, 1 conn | 79,141 | 13,672 (`curl`, `5.79×`) |
| keep-alive HTTPS `requests/s`, 10 conns | 110,442 | — |

## Commands

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexell-commands-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexell-commands-light.svg">
  <img alt="Lexell command-line tools vs GNU grep, sort, tail, ripgrep, eza, and cmark at fixed 3.8 GHz" src="lexell/docs/charts/lexell-commands-light.svg">
</picture>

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
