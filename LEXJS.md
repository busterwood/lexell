# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2025 JavaScript (including `BigInt`, ES2024 `RegExp`, `WeakRef`/`FinalizationRegistry`, `async function*`, and ECMA-402 `Intl`) inside a single **4.4 MB** executable (**101,724 core lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler running full off-thread SSA lowering and codegen across a zero-copy 4-lane concurrent Lexell Cell pool, watchpoint-based code invalidation, a native regular-expression compiler, and a concurrent background x86-64 AVX2 garbage collector (concurrent marking + preclean, string sweeping, and POPCNT Immix sweeping). Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it reaches **68,128** on **Octane 2.0** (**68,128 vs 40,151** for Firefox 140's SpiderMonkey, **1.70× faster**, **+27,977 pts**, **89.5% of V8 JIT** [`76,109`; up to **90.3%** (`68,104 vs 75,392`) in back-to-back runs], winning **14/17** benchmarks against SpiderMonkey including **`Typescript`** and **`Gameboy`** while beating **V8 JIT** on **`MandreelLatency` (185%)**, **`RegExp` (118%)**, **`CodeLoad` (115%)**, and **`RayTrace` (111%)** and reaching **97%** on **`SplayLatency`** and **89%** on **`Richards`**), sweeps **14/14** on **AreWeFastYet** against **SpiderMonkey** (**7.12 ms vs 15.14 ms**, **2.13× faster**, reaching **92.3% of V8 JIT** and beating V8 on `Sieve` (`1.56×`) and `Json` (`1.29×`) while matching `Mandelbrot` and sitting within 3% on `Queens`), beats **Node.js / V8** on **SunSpider 1.0.2** (**148.3 ms vs 151.1 ms**, **1.02× faster**), and runs **18.7× faster than QuickJS** on **Octane 2.0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against SpiderMonkey 140 and V8 JIT at fixed 3.8 GHz across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size, CLI binary size, and clean release build time compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

> [!NOTE]
> **Fixed 3.8 GHz clock (`cpu-boost off`):** All LexJS, QuickJS, SpiderMonkey 140, and V8 JIT results on this page and in the charts above are measured with CPU turbo boost disabled at a fixed **3.8 GHz** for thermal repeatability (matching [PERFORMANCE.md](PERFORMANCE.md) and [LEXDB.md](LEXDB.md)). Because 3.8 GHz is ~25% below this Ryzen 7 8745HS's ~5.1 GHz boost clock, absolute scores for every engine are ~25% lower than turbo-boost runs (for example, `68,128` Octane at 3.8 GHz corresponds to ~`91,400` with turbo boost enabled, while relative ratios stay unchanged).

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine at a fixed **3.8 GHz** clock (`cpu-boost off`):
  - **Octane 2.0 (17/17):** **68,128** geomean (peak **68,221** in standalone interleaved runs) — **1.70× faster than SpiderMonkey 140** (`40,151`, **+27,977 pts**, winning **14/17** benchmarks including `DeltaBlue` **5.19×**, `RayTrace` **4.07×**, `MandreelLatency` **2.59×**, `Richards` **2.51×**, `SplayLatency` **2.22×**, `Mandreel` **2.04×**, `Box2D` **1.89×**, `Crypto` **1.67×**, `Splay` **1.56×**, `NavierStokes` **1.43×**, `EarleyBoyer` **1.41×**, `RegExp` **1.32×**, `Typescript` **1.08×**, and `Gameboy` **1.02×**), **18.7× faster than QuickJS** (`3,641`, **17/17** wins), and **89.5% of V8 JIT** (`76,109`; up to **90.3%** [`68,104 vs 75,392`] in back-to-back runs, beating V8 JIT on **`MandreelLatency` (185%)**, **`RegExp` (118%)**, **`CodeLoad` (115%)**, and **`RayTrace` (111%)**, and reaching **97%** on `SplayLatency`, **89%** on `Richards`, **88%** on `Splay`, **86%** on `Crypto`, **84%** on `NavierStokes`, **80%** on `Mandreel`, **79%** on `Box2D` and `zlib`, and **77%** on `Typescript`).
  - **SunSpider 1.0.2 (26/26):** **148.3 ms** total — **1.02× faster than V8 JIT** (`151.1 ms`, winning **17/26** tests) and **3.05× faster than QuickJS** (`452.3 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **7.12 ms** geomean — **2.13× faster than SpiderMonkey 140** (`15.14 ms`, winning **14/14** tests), **27.5× faster than QuickJS** (`195.73 ms`, **14/14** wins), and **92.3% of V8 JIT** (`6.57 ms`, beating V8 on `Sieve` (`1.36 vs 2.13 ms`, **1.56× faster**) and `Json` (`5.03 vs 6.51 ms`, **1.29× faster**), matching `Mandelbrot` (`35.97 vs 35.97 ms`), and sitting within **3%** on `Queens` (`1.52 vs 1.47 ms`), **9%** on `Permute`, and **10%** on `Storage`).
- **Tiny footprint & sub-4-second clean builds.** The core engine is **101,724 lines** across 15 pure-Lexell files (plus an optional 5,406-line `lexjs/intl/` module), compiles from scratch to a standalone **4.4 MB** stripped executable in **3.89 s** with `-O` (**2.23 s** without `-O`, single-threaded `lxlc`, ~27K–47K LOC/s, zero C++/LLVM/Rust/Ninja toolchain — even the full headless LexWeb browser + LexJS + Speedometer harness builds in **6.61 s** with `-O`), and is roughly **12×–13× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **13×–19× fewer lines** than V8 (`1.33M–1.94M`), **8× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **33× smaller** than Node.js (`146 MB`).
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

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` at a **fixed 3.8 GHz clock (`cpu-boost off`)** (LexJS & V8 updated **31 December 2026**; QuickJS & SpiderMonkey measured **29 December 2026**) via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`4.4 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary (fixed 3.8 GHz)

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **68,128** | 3,641 | 40,151 | 76,109 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **148.3 ms** | 452.3 ms | 101.0 ms | 151.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **7.12 ms** | 195.73 ms | 15.14 ms | 6.57 ms |

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **45,190** | 1,425 | 18,039 | 50,842 | **2.51×** | **89%** |
| `DeltaBlue` | **85,543** | 1,210 | 16,483 | 117,333 | **5.19×** | 73% |
| `Crypto` | **43,188** | 1,310 | 25,806 | 50,257 | **1.67×** | **86%** |
| `RayTrace` | **147,702** | 2,503 | 36,333 | 133,050 | **4.07×** | **111%** |
| `EarleyBoyer` | **73,055** | 3,283 | 51,930 | 108,477 | **1.41×** | 67% |
| `RegExp` | **14,322** | 467 | 10,819 | 12,122 | **1.32×** | **118%** |
| `Splay` | **45,048** | 5,283 | 28,848 | 51,445 | **1.56×** | **88%** |
| `SplayLatency` | **127,242** | 13,894 | 57,372 | 130,515 | **2.22×** | **97%** |
| `NavierStokes` | **39,326** | 2,637 | 27,492 | 46,746 | **1.43×** | **84%** |
| `PdfJS` | **56,859** | 6,575 | 61,577 | 78,895 | 0.92× | 72% |
| `Mandreel` | **53,066** | 1,198 | 26,020 | 66,267 | **2.04×** | **80%** |
| `MandreelLatency` | **184,637** | 8,464 | 71,217 | 99,704 | **2.59×** | **185%** |
| `Gameboy` | **93,980** | 8,698 | 92,009 | 130,141 | **1.02×** | 72% |
| `CodeLoad` | **56,197** | 20,164 | 57,099 | 48,666 | 0.98× | **115%** |
| `Box2D` | **111,581** | 4,961 | 59,040 | 140,971 | **1.89×** | 79% |
| `zlib` | **86,190** | 2,045 | 88,281 | 108,920 | 0.98× | 79% |
| `Typescript` | **89,165** | 17,450 | 82,262 | 115,599 | **1.08×** | 77% |
| **Geomean** | **68,128** | **3,641** | **40,151** | **76,109** | **1.70×** | **89.5%** |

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
| `Bounce` | **1.05** | 33.30 | 3.54 | 0.78 | **3.37×** | 1.35× |
| `CD` | **68.54** | 1,838.87 | 127.88 | 56.92 | **1.87×** | 1.20× |
| `DeltaBlue` | **21.61** | 481.03 | 68.32 | 17.41 | **3.16×** | 1.24× |
| `Havlak` | **85.85** | 2,790.40 | 170.17 | 70.77 | **1.98×** | 1.21× |
| `Json` | **5.03** | 178.44 | 14.10 | 6.51 | **2.80×** | **0.77×** |
| `List` | **2.94** | 66.06 | 5.30 | 2.50 | **1.80×** | 1.18× |
| `Mandelbrot` | **35.97** | 649.10 | 36.11 | 35.97 | **1.00×** | **1.00×** |
| `NBody` | **9.54** | 356.54 | 14.17 | 7.51 | **1.49×** | 1.27× |
| `Permute` | **2.53** | 67.96 | 4.91 | 2.33 | **1.94×** | **1.09×** |
| `Queens` | **1.52** | 38.48 | 3.25 | 1.47 | **2.14×** | **1.03×** |
| `Richards` | **20.62** | 632.76 | 47.84 | 17.24 | **2.32×** | 1.20× |
| `Sieve` | **1.36** | 37.20 | 3.84 | 2.13 | **2.82×** | **0.64×** |
| `Storage` | **2.98** | 90.64 | 7.38 | 2.72 | **2.48×** | **1.10×** |
| `Towers` | **3.92** | 96.79 | 7.63 | 3.38 | **1.95×** | 1.16× |
| **Geomean** | **7.12 ms** | **195.73 ms** | **15.14 ms** | **6.57 ms** | **2.13×** | **1.08×** |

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

## Codebase, binary size & build speed

| Engine | Core source LOC | Files | CLI binary (stripped) | Clean release build |
|---|---:|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **101,724** *(107,130 w/ `intl/`)* | **15** *(+4 `intl/`)* | **4.4 MB** | **3.89 s** *(`2.23 s` no `-O`, 1 core)* |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB | — *(not timed locally)* |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* | ~5–10+ min *(all cores, est.\*)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB | ~5–15+ min *(all cores, est.\*)* |

\*LexJS build times were measured locally from a clean single-threaded `lxlc` invocation with no incremental cache (Ryzen 7 8745HS; full `bench-speedometer3` browser + JS engine + Speedometer harness builds in **6.61 s** with `-O`, **4.34 s** without `-O`). Note that `-O` actually produces a **smaller** binary (`4.6 MB` unstripped, `4.4 MB` stripped) due to inlining and dead-check elimination. SpiderMonkey/V8 figures reflect typical documented clean release compile ranges on modern 8–16 core CPUs (excluding dependency setup and V8's 10–15 GB `fetch v8` / `gclient sync`; SpiderMonkey requires Clang + Rust/Cargo + Python + `cbindgen` + ICU, V8 requires `depot_tools` + LLVM + Ninja + `mksnapshot`).

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_l2_bg.lxl`](lexjs/js_l2_bg.lxl) | 280 | Zero-copy 4-lane concurrent background L2 compiler pool via Lexell Cells (`cell.ArenaBuf`) |
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 285 | 64-bit boxed values, 0–6 byte inline strings, and inline 47-bit SmallBigInt |
| [`lexjs/js_xray.lxl`](lexjs/js_xray.lxl) | 320 | Zero-overhead JIT profiling maps (`perf`/`jitdump`), IR summaries, and GC diagnostics |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 561 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 874 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 903 | Bytecode instructions, feedback tracking, immutable `CompiledScript` cache, and IC metadata |
| [`lexjs/js_bigint.lxl`](lexjs/js_bigint.lxl) | 1,086 | ES2020 `BigInt` arithmetic, Knuth D division, and `BigInt64Array`/`BigUint64Array` |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 1,499 | ES2024 backtracking `RegExp` engine (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`) |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 3,431 | Native `x86-64` AVX2 concurrent background Major GC marker/precleaner, string & POPCNT Immix sweeper, dict/splice/assign kernels |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,472 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,705 | Single-pass ES6–ES2025 compiler, ES modules, and cross-VM bytecode caching |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 9,861 | 4 GB heap cage, non-copying generational + concurrent Major GC, FieldType tracking, ephemerons, shapes, and strings |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 12,810 | Baseline `x86-64` compiler, AVX2 PICs, watchpoint invalidation, direct DOM/native/getter fast paths, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 19,531 | Bytecode interpreter, deoptimization fallback, and ES6–ES2025 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 39,106 | Optimizing compiler: off-thread SSA lowering, watchpoints, closure/array-iter inlining, self-TCO, FieldType, SR, regalloc, and codegen |
| **Core total** | **101,724** | **15 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl) 182 lines; optional [`lexjs/intl/`](lexjs/intl/) 5,406 lines) |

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
- **Browser integration:** Powers [LexWeb](LEXWEB.md), passing **13/13** web smoke tests, **163/163** Web API checks, and **20/20** Speedometer 3.1 workloads (**24.39** steady [peak **24.69**] / **23.48** warm / **15.75** cold at fixed 3.8 GHz — **90% of Chromium 159**).

## More documentation

- [LexWeb](LEXWEB.md) — clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
