# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2025 JavaScript (including `BigInt`, ES2024 `RegExp`, `WeakRef`/`FinalizationRegistry`, `async function*`, and ECMA-402 `Intl`) inside a single **4.4 MB** executable (**99,431 core lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler running full off-thread SSA lowering and codegen across a zero-copy 4-lane concurrent Lexell Cell pool, a native regular-expression compiler, and a concurrent background x86-64 AVX2 garbage collector (concurrent marking + preclean, string sweeping, and POPCNT Immix sweeping). Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it reaches **64,631** on **Octane 2.0** (**64,631 vs 40,151** for Firefox 140's SpiderMonkey, **1.61× faster**, **+24,480 pts**, **85.3% of V8 JIT**, winning **14/17** benchmarks against SpiderMonkey including **`Typescript`** and **`Gameboy`** while beating **V8 JIT** on **`MandreelLatency` (172%)**, **`RegExp` (118%)**, and **`CodeLoad` (112%)** and reaching **99%** on **`RayTrace`** and **97%** on **`SplayLatency`**), sweeps **14/14** on **AreWeFastYet** against **SpiderMonkey** (**7.68 ms vs 15.14 ms**, **1.97× faster**, reaching **85.3% of V8 JIT** and beating V8 on `Sieve` (`1.55×`) and `Json` (`1.15×`) while matching `Mandelbrot`), beats **Node.js / V8** on **SunSpider 1.0.2** (**148.3 ms vs 151.1 ms**, **1.02× faster**), and runs **17.8× faster than QuickJS** on **Octane 2.0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against SpiderMonkey 140 and V8 JIT at fixed 3.8 GHz across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size and CLI binary size compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

> [!NOTE]
> **Fixed 3.8 GHz clock (`cpu-boost off`):** All LexJS, QuickJS, SpiderMonkey 140, and V8 JIT results on this page and in the charts above are measured with CPU turbo boost disabled at a fixed **3.8 GHz** for thermal repeatability (matching [PERFORMANCE.md](PERFORMANCE.md) and [LEXDB.md](LEXDB.md)). Because 3.8 GHz is ~25% below this Ryzen 7 8745HS's ~5.1 GHz boost clock, absolute scores for every engine are ~25% lower than turbo-boost runs (for example, `64,631` Octane at 3.8 GHz corresponds to ~`86,700` with turbo boost enabled, while relative ratios stay unchanged).

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine at a fixed **3.8 GHz** clock (`cpu-boost off`):
  - **Octane 2.0 (17/17):** **64,631** geomean — **1.61× faster than SpiderMonkey 140** (`40,151`, **+24,480 pts**, winning **14/17** benchmarks including `DeltaBlue` **4.27×**, `RayTrace` **3.63×**, `MandreelLatency` **2.41×**, `Richards` **2.38×**, `SplayLatency` **2.18×**, `Mandreel` **2.00×**, `Box2D` **1.69×**, `Crypto` **1.61×**, `Splay` **1.54×**, `EarleyBoyer` **1.37×**, `NavierStokes` **1.36×**, `RegExp` **1.32×**, `Typescript` **1.05×**, and `Gameboy` **1.02×**), **17.8× faster than QuickJS** (`3,641`, **17/17** wins), and **85.3% of V8 JIT** (`75,725`, beating V8 JIT on **`MandreelLatency` (172%)**, **`RegExp` (118%)**, and **`CodeLoad` (112%)**, and reaching **99%** on `RayTrace`, **97%** on `SplayLatency`, **87%** on `Splay`, **85%** on `Richards`, **83%** on `Crypto`, **80%** on `NavierStokes`, **77%** on `Mandreel` and `zlib`, **75%** on `Typescript`, and **72%** on `Gameboy` and `Box2D`).
  - **SunSpider 1.0.2 (26/26):** **148.3 ms** total — **1.02× faster than V8 JIT** (`151.1 ms`, winning **17/26** tests) and **3.05× faster than QuickJS** (`452.3 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **7.68 ms** geomean — **1.97× faster than SpiderMonkey 140** (`15.14 ms`, winning **14/14** tests), **25.5× faster than QuickJS** (`195.73 ms`, **14/14** wins), and **85.3% of V8 JIT** (`6.55 ms`, beating V8 on `Sieve` (`1.36 vs 2.11 ms`, **1.55× faster**) and `Json` (`5.58 vs 6.43 ms`, **1.15× faster**), matching V8 on `Mandelbrot` (`36.00 vs 35.93 ms`), and within **11%** on `Bounce`, **14%** on `Permute`, and **15%** on `Storage`).
- **Tiny footprint.** The core engine is **99,431 lines** across 15 pure-Lexell files (plus an optional 5,406-line `lexjs/intl/` module) and compiles to a standalone **4.4 MB** stripped executable — roughly **12×–13× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **13×–19× fewer lines** than V8 (`1.33M–1.94M`), **8× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **33× smaller** than Node.js (`146 MB`).
- **Broad modern JavaScript support.** Supports ES5 through ES2025 core syntax and built-ins: `let`/`const`, arrow functions, classes (`extends`, `super`, `#private`, static blocks), destructuring, spread/rest, template literals, `?.`, `??`, `**`, `for..of`, `BigInt` + `BigInt64Array`/`BigUint64Array`, `Symbol`, `Map`/`Set`/ephemeron `WeakMap`/`WeakSet`, `WeakRef`/`FinalizationRegistry`, `Promise`/`AggregateError`/`Promise.any`/`Promise.try`, all 13/13 `Proxy`/`Reflect` traps, generators, `async`/`await`, `async function*` + `for await..of`, ES modules, ES2024 `RegExp` (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`), optional hybrid ECMA-402 `Intl` (`dlopen` ICU + pure-Lexell fallback), typed arrays, `ArrayBuffer`/`DataView`, UTF-16 strings, `JSON`, `Date`, `Math`, and `Error` (`cause` + source file/line/column stack traces).
- **Safe by default.** Executable code pages are strictly separated into read-write and read-execute mappings (`W^X`), and the engine passes differential checks against Node.js, fuzz testing, embedding/safety checks, and Lexell's leak detector (`LXL_CHECK=1`).

## Quick start

From the repository root:

```sh
# Build the standalone CLI
mkdir -p lexweb/out
./lexell/compiler/out/lxlc -O lexjs/cli/lexjs_cli.lxl -o lexweb/out/lexjs-cli

# Run inline code or a script file
./lexweb/out/lexjs-cli -e 'const fib = n => n < 2 ? n : fib(n - 1) + fib(n - 2); print(fib(30));'
./lexweb/out/lexjs-cli path/to/script.js

# Useful options
./lexweb/out/lexjs-cli --parse-only path/to/script.js   # syntax check only
./lexweb/out/lexjs-cli --no-jit path/to/script.js       # run in the interpreter
./lexweb/out/lexjs-cli --stats path/to/script.js        # print JIT and GC summary
```

Error messages and stack traces report the source URL/file, line, and column (set `LEXJS_TRACE_ERRORS=1` to print traces for caught exceptions as well).

## Benchmarks

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` at a **fixed 3.8 GHz clock (`cpu-boost off`)** (LexJS updated **30 December 2026**; peers measured **29 December 2026**) via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`4.4 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary (fixed 3.8 GHz)

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **64,631** | 3,641 | 40,151 | 75,725 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **148.3 ms** | 452.3 ms | 101.0 ms | 151.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **7.68 ms** | 195.73 ms | 15.14 ms | 6.55 ms |

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **42,906** | 1,425 | 18,039 | 50,319 | **2.38×** | **85%** |
| `DeltaBlue` | **70,343** | 1,210 | 16,483 | 110,483 | **4.27×** | 64% |
| `Crypto` | **41,563** | 1,310 | 25,806 | 50,242 | **1.61×** | **83%** |
| `RayTrace` | **131,940** | 2,503 | 36,333 | 133,568 | **3.63×** | **99%** |
| `EarleyBoyer` | **71,123** | 3,283 | 51,930 | 108,109 | **1.37×** | 66% |
| `RegExp` | **14,288** | 467 | 10,819 | 12,146 | **1.32×** | **118%** |
| `Splay` | **44,372** | 5,283 | 28,848 | 51,111 | **1.54×** | **87%** |
| `SplayLatency` | **125,149** | 13,894 | 57,372 | 129,589 | **2.18×** | **97%** |
| `NavierStokes` | **37,322** | 2,637 | 27,492 | 46,746 | **1.36×** | **80%** |
| `PdfJS` | **52,545** | 6,575 | 61,577 | 79,352 | 0.85× | 66% |
| `Mandreel` | **52,075** | 1,198 | 26,020 | 67,724 | **2.00×** | 77% |
| `MandreelLatency` | **171,903** | 8,464 | 71,217 | 99,704 | **2.41×** | **172%** |
| `Gameboy` | **93,609** | 8,698 | 92,009 | 129,245 | **1.02×** | 72% |
| `CodeLoad` | **54,156** | 20,164 | 57,099 | 48,272 | 0.95× | **112%** |
| `Box2D` | **99,963** | 4,961 | 59,040 | 139,344 | **1.69×** | 72% |
| `zlib` | **83,460** | 2,045 | 88,281 | 109,076 | 0.95× | 77% |
| `Typescript` | **86,386** | 17,450 | 82,262 | 114,870 | **1.05×** | 75% |
| **Geomean** | **64,631** | **3,641** | **40,151** | **75,725** | **1.61×** | **85%** |

### SunSpider 1.0.2 (26/26 — fixed 3.8 GHz, median ms of 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **13.43** | 16.74 | 4.12 | 7.51 |
| `3d-morph` | **6.33** | 13.64 | 3.37 | 4.88 |
| `3d-raytrace` | **15.16** | 13.45 | 5.27 | 8.59 |
| `access-binary-trees` | **1.48** | 8.82 | 1.72 | 2.25 |
| `access-fannkuch` | **4.08** | 34.06 | 4.41 | 6.09 |
| `access-nbody` | **2.10** | 13.88 | 1.67 | 5.28 |
| `access-nsieve` | **2.41** | 16.80 | 1.99 | 6.89 |
| `bitops-3bit-bits-in-byte` | **0.90** | 7.72 | 0.61 | 0.97 |
| `bitops-bits-in-byte` | **1.48** | 16.12 | 1.18 | 1.49 |
| `bitops-bitwise-and` | **1.31** | 9.17 | 1.28 | 1.54 |
| `bitops-nsieve-bits` | **4.63** | 14.46 | 2.94 | 7.72 |
| `controlflow-recursive` | **1.00** | 5.97 | 1.32 | 1.42 |
| `crypto-aes` | **7.86** | 13.38 | 4.47 | 7.42 |
| `crypto-md5` | **3.63** | 6.80 | 2.20 | 2.03 |
| `crypto-sha1` | **2.22** | 6.10 | 2.36 | 2.40 |
| `date-format-tofte` | **10.02** | 23.29 | 5.50 | 7.69 |
| `date-format-xparb` | **10.35** | 15.57 | 4.66 | 6.72 |
| `math-cordic` | **1.50** | 18.60 | 2.02 | 5.56 |
| `math-partial-sums` | **5.90** | 9.58 | 2.79 | 10.46 |
| `math-spectral-norm` | **1.06** | 7.62 | 0.90 | 1.19 |
| `regexp-dna` | **4.25** | 77.27 | 7.93 | 3.94 |
| `string-base64` | **4.96** | 13.21 | 3.24 | 6.82 |
| `string-fasta` | **7.46** | 18.54 | 3.70 | 8.92 |
| `string-tagcloud` | **14.82** | 23.00 | 7.34 | 10.97 |
| `string-unpack-code` | **14.05** | 38.68 | 19.94 | 14.37 |
| `string-validate-input` | **5.88** | 9.87 | 4.11 | 8.00 |
| **Total** | **148.3 ms** | **452.3 ms** | **101.0 ms** | **151.1 ms** |

### AreWeFastYet (14/14 — ES6, fixed 3.8 GHz, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **0.83** | 33.30 | 3.54 | 0.75 | **4.27×** | **1.11×** |
| `CD` | **80.54** | 1,838.87 | 127.88 | 56.58 | **1.59×** | 1.42× |
| `DeltaBlue` | **24.88** | 481.03 | 68.32 | 17.71 | **2.75×** | 1.40× |
| `Havlak` | **94.12** | 2,790.40 | 170.17 | 71.11 | **1.81×** | 1.32× |
| `Json` | **5.58** | 178.44 | 14.10 | 6.43 | **2.53×** | **0.87×** |
| `List` | **3.48** | 66.06 | 5.30 | 2.52 | **1.52×** | 1.38× |
| `Mandelbrot` | **36.00** | 649.10 | 36.11 | 35.93 | **1.00×** | **1.00×** |
| `NBody` | **9.60** | 356.54 | 14.17 | 7.56 | **1.48×** | 1.27× |
| `Permute` | **2.66** | 67.96 | 4.91 | 2.34 | **1.85×** | **1.14×** |
| `Queens` | **1.98** | 38.48 | 3.25 | 1.44 | **1.64×** | 1.38× |
| `Richards` | **23.43** | 632.76 | 47.84 | 17.15 | **2.04×** | 1.37× |
| `Sieve` | **1.36** | 37.20 | 3.84 | 2.11 | **2.82×** | **0.64×** |
| `Storage` | **3.20** | 90.64 | 7.38 | 2.78 | **2.31×** | **1.15×** |
| `Towers` | **4.42** | 96.79 | 7.63 | 3.36 | **1.73×** | 1.32× |
| **Geomean** | **7.68 ms** | **195.73 ms** | **15.14 ms** | **6.55 ms** | **1.97×** | **1.17×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`101.0 ms` vs `148.3 ms` on LexJS / `151.1 ms` on V8 at 3.8 GHz).
- **Deep numeric & physics loops (`Box2D`, `DeltaBlue`, `Gameboy`)**: Deeper loop-callee inlining and full global register/alias optimization still give V8 a ~2× lead on the heaviest compute benchmarks.

## How it works

```mermaid
flowchart LR
    src["JavaScript Source"] --> comp["Compiler<br/>(single-pass bytecode)"]
    comp --> vm["Interpreter<br/>(warms types & caches)"]
    vm -->|"warm code"| t1["Fast Baseline Compiler<br/>(native x86-64)"]
    t1 -->|"hot code"| t2["Optimizing Compiler<br/>(inlining, register alloc)"]
    vm -->|"RegExp"| re["Native RegExp Compiler<br/>(x86-64 + AVX2)"]
    t1 --> gc["4 GB Pointer Cage &<br/>Incremental Non-Copying GC"]
    t2 --> gc
    re --> gc

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class src cSlate
    class comp cBlue
    class vm cPurple
    class t1,t2,re cGreen
    class gc cTeal
```

1. **Direct bytecode compilation.** JavaScript source compiles straight to compact bytecode in a single pass, deferring cold function bodies until they are first called.
2. **Two-tier native code generation.** Code starts in the interpreter to warm inline caches, moves quickly to a fast baseline `x86-64` compiler, and promotes hot functions and loops into an optimizing compiler with multi-level & bounded-loop inlining, object escape elimination, allocation folding, field-offset alias analysis, unboxed numeric field specialization (up to 256 slots), bounds-check elimination, and wide register allocation. If a runtime assumption changes, execution safely falls back to the interpreter without losing state.
3. **Dedicated regular-expression compiler.** Common patterns compile directly to native `x86-64` code with AVX2 multi-literal scanning and inline match-object allocation, backed by a linear-time matcher and backtracking fallback for features like backreferences and lookarounds.
4. **Compact memory & single adaptive incremental GC.** Values fit in 8 bytes (including short strings up to 6 bytes inline with zero allocation). Objects live inside a 4 GB virtual address cage with 32-bit offsets and a single non-copying generational garbage collector (fast bump allocation, adaptive high-survival minor-GC bypass, extensible string builders, card-table write barriers, and incremental major collection with native `x86-64` prefetch-pipelined marking and sweeping).

## Codebase & binary size

| Engine | Core source LOC | Files | CLI binary (stripped) |
|---|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **99,431** *(104,837 w/ `intl/`)* | **15** *(+4 `intl/`)* | **4.4 MB** |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB |

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_l2_bg.lxl`](lexjs/js_l2_bg.lxl) | 280 | Zero-copy 4-lane concurrent background L2 compiler pool via Lexell Cells (`cell.ArenaBuf`) |
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 285 | 64-bit boxed values, 0–6 byte inline strings, and inline 47-bit SmallBigInt |
| [`lexjs/js_xray.lxl`](lexjs/js_xray.lxl) | 320 | Zero-overhead JIT profiling maps (`perf`/`jitdump`), IR summaries, and GC diagnostics |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 561 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 873 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 903 | Bytecode instructions, feedback tracking, immutable `CompiledScript` cache, and IC metadata |
| [`lexjs/js_bigint.lxl`](lexjs/js_bigint.lxl) | 1,086 | ES2020 `BigInt` arithmetic, Knuth D division, and `BigInt64Array`/`BigUint64Array` |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 1,499 | ES2024 backtracking `RegExp` engine (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`) |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 3,431 | Native `x86-64` AVX2 concurrent background Major GC marker/precleaner, string & POPCNT Immix sweeper, dict/splice/assign kernels |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,472 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,663 | Single-pass ES6–ES2025 compiler, ES modules, and cross-VM bytecode caching |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 9,787 | 4 GB heap cage, non-copying generational + concurrent Major GC, FieldType tracking, ephemerons, shapes, and strings |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 12,179 | Baseline `x86-64` compiler, AVX2 PICs, direct DOM/native/getter fast paths, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 19,458 | Bytecode interpreter, deoptimization fallback, and ES6–ES2025 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 37,634 | Optimizing compiler: off-thread SSA lowering, closure/array-iter inlining, self-TCO, FieldType, SR, regalloc, and codegen |
| **Core total** | **99,431** | **15 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl) 182 lines; optional [`lexjs/intl/`](lexjs/intl/) 5,406 lines) |

## Verification & reproducing benchmarks

```sh
# Run the core test suites with Lexell's leak detector
for t in test_es6 test_v3_m1 test_v3_m2 test_v3_m3 test_v3_embed; do
    ./lexell/compiler/out/lxlc -O lexjs/tests/$t.lxl -o /tmp/$t && LXL_CHECK=1 /tmp/$t
done

# Differential checks against Node.js and random loop fuzzing
bash lexjs/tests/diff/run.sh lexweb/out/lexjs-cli
bash lexjs/tests/fuzz/run.sh lexweb/out/lexjs-cli 1 500

# Run the public benchmark suites (SunSpider, AreWeFastYet, Octane)
python3 lexweb/benchmarks/run_js_bench.py --suite sunspider --engines lexjs quickjs spidermonkey v8-jit
python3 lexweb/benchmarks/run_js_bench.py --suite awfy --engines lexjs quickjs spidermonkey v8-jit
python3 lexweb/benchmarks/run_js_bench.py --suite octane --engines lexjs quickjs spidermonkey v8-jit
```

## Requirements & current gaps

- **Platform:** Linux `x86-64-v3` (Intel Haswell / AMD Excavator or newer, with AVX2/FMA3/BMI2).
- **Remaining language gaps:** `SharedArrayBuffer`/`Atomics` and WebAssembly.
- **Browser integration:** Powers [LexWeb](LEXWEB.md), passing **13/13** web smoke tests, **163/163** Web API checks, and **20/20** Speedometer 3.1 workloads (**21.54** steady / **20.74** warm / **14.16** cold at fixed 3.8 GHz).

## More documentation

- [LexWeb](LEXWEB.md) — clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
