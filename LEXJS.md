# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2025 JavaScript (including `BigInt`, ES2024 `RegExp`, `WeakRef`/`FinalizationRegistry`, `async function*`, and ECMA-402 `Intl`) inside a single **4.5 MB** executable (**104,740 core lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler running full off-thread SSA lowering and codegen across a zero-copy 4-lane concurrent Lexell Cell pool, watchpoint-based code invalidation, a native regular-expression compiler, and a concurrent background x86-64 AVX2 garbage collector (concurrent marking + preclean, string sweeping, and POPCNT Immix sweeping). Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it reaches **72,194** on **Octane 2.0** (**72,194 vs 40,151** for Firefox 140's SpiderMonkey, **1.80× faster**, **+32,043 pts**, **94.9% of V8 JIT** [`76,109`], winning **15/17** benchmarks against SpiderMonkey while beating **V8 JIT** on **5/17** benchmarks — **`MandreelLatency` (200%)**, **`RegExp` (120%)**, **`RayTrace` (116%)**, **`CodeLoad` (113%)**, and **`SplayLatency` (107%)** — and reaching **95%** on **`Splay`**, **94%** on **`Richards`**, **91%** on **`Crypto`**, and **88%** on **`Mandreel`**), sweeps **14/14** on **AreWeFastYet** against **SpiderMonkey** (**6.72 ms vs 15.14 ms**, **2.25× faster**, reaching **97.8% of V8 JIT** and beating V8 on `Sieve` (`1.58×`), `Json` (`1.33×`), `Storage` (`1.01×`), and `Mandelbrot` (`1.00×`) while tying `Queens`), beats **Node.js / V8** on **SunSpider 1.0.2** (**132.0 ms vs 151.1 ms**, **1.14× faster**), and runs **19.8× faster than QuickJS** on **Octane 2.0**.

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
> **Fixed 3.8 GHz clock (`cpu-boost off`):** All LexJS, QuickJS, SpiderMonkey 140, and V8 JIT results on this page and in the charts above are measured with CPU turbo boost disabled at a fixed **3.8 GHz** for thermal repeatability (matching [PERFORMANCE.md](PERFORMANCE.md) and [LEXDB.md](LEXDB.md)). Because 3.8 GHz is ~25% below this Ryzen 7 8745HS's ~5.1 GHz boost clock, absolute scores for every engine are ~25% lower than turbo-boost runs (for example, `72,194` Octane at 3.8 GHz corresponds to ~`97,000` with turbo boost enabled, while relative ratios stay unchanged).

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine at a fixed **3.8 GHz** clock (`cpu-boost off`):
  - **Octane 2.0 (17/17):** **72,194** geomean — **1.80× faster than SpiderMonkey 140** (`40,151`, **+32,043 pts**, winning **15/17** benchmarks including `DeltaBlue` **5.46×**, `RayTrace` **4.25×**, `MandreelLatency` **2.80×**, `Richards` **2.64×**, `SplayLatency` **2.44×**, `Mandreel` **2.25×**, `Box2D` **1.96×**, `Crypto` **1.78×**, `Splay` **1.69×**, `EarleyBoyer` **1.67×**, `NavierStokes` **1.42×**, `RegExp` **1.35×**, `Gameboy` **1.14×**, `Typescript` **1.09×**, and `zlib` **1.04×**), **19.8× faster than QuickJS** (`3,641`, **17/17** wins), and **94.9% of V8 JIT** (`76,109`, beating V8 JIT on **5/17** benchmarks — **`MandreelLatency` (200%)**, **`RegExp` (120%)**, **`RayTrace` (116%)**, **`CodeLoad` (113%)**, and **`SplayLatency` (107%)** — and reaching **95%** on `Splay`, **94%** on `Richards`, **91%** on `Crypto`, **88%** on `Mandreel`, **84%** on `NavierStokes` and `zlib`, **82%** on `Box2D`, **80%** on `EarleyBoyer` and `Gameboy`, and **77%** on `DeltaBlue`, `PdfJS`, and `Typescript`).
  - **SunSpider 1.0.2 (26/26):** **132.0 ms** total — **1.14× faster than V8 JIT** (`151.1 ms`, winning **17/26** tests) and **3.43× faster than QuickJS** (`452.3 ms`, winning **26/26**).
  - **AreWeFastYet (14/14):** **6.72 ms** geomean — **2.25× faster than SpiderMonkey 140** (`15.14 ms`, winning **14/14** tests), **29.1× faster than QuickJS** (`195.73 ms`, **14/14** wins), and **97.8% of V8 JIT** (`6.57 ms`, beating V8 on `Sieve` (`1.35 vs 2.13 ms`, **1.58× faster**), `Json` (`4.91 vs 6.51 ms`, **1.33× faster**), `Storage` (`2.68 vs 2.72 ms`), and `Mandelbrot` (`35.87 vs 35.97 ms`), tying `Queens` (`1.47 vs 1.47 ms`), and sitting within **3%** on `List`, **4%** on `Permute`, and **5%** on `NBody`).
- **Tiny footprint & ~4-second clean builds.** The core engine is **104,740 lines** across 15 pure-Lexell files (plus an optional 5,406-line `lexjs/intl/` module), compiles from scratch to a standalone **4.5 MB** stripped executable in **4.15 s** with `-O` (**2.42 s** without `-O`, single-threaded `lxlc`, ~25K–43K LOC/s, zero C++/LLVM/Rust/Ninja toolchain — even the full headless LexWeb browser + LexJS + Speedometer harness builds in **6.92 s** with `-O`), and is roughly **12×–13× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **13×–19× fewer lines** than V8 (`1.33M–1.94M`), **8× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **32× smaller** than Node.js (`146 MB`).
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

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`4.5 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary (fixed 3.8 GHz)

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **72,194** | 3,641 | 40,151 | 76,109 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **132.0 ms** | 452.3 ms | 101.0 ms | 151.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **6.72 ms** | 195.73 ms | 15.14 ms | 6.57 ms |

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **47,689** | 1,425 | 18,039 | 50,842 | **2.64×** | **94%** |
| `DeltaBlue` | **90,066** | 1,210 | 16,483 | 117,333 | **5.46×** | 77% |
| `Crypto` | **45,846** | 1,310 | 25,806 | 50,257 | **1.78×** | **91%** |
| `RayTrace` | **154,584** | 2,503 | 36,333 | 133,050 | **4.25×** | **116%** |
| `EarleyBoyer` | **86,703** | 3,283 | 51,930 | 108,477 | **1.67×** | **80%** |
| `RegExp` | **14,594** | 467 | 10,819 | 12,122 | **1.35×** | **120%** |
| `Splay` | **48,658** | 5,283 | 28,848 | 51,445 | **1.69×** | **95%** |
| `SplayLatency` | **140,200** | 13,894 | 57,372 | 130,515 | **2.44×** | **107%** |
| `NavierStokes` | **39,060** | 2,637 | 27,492 | 46,746 | **1.42×** | **84%** |
| `PdfJS` | **60,387** | 6,575 | 61,577 | 78,895 | 0.98× | 77% |
| `Mandreel` | **58,618** | 1,198 | 26,020 | 66,267 | **2.25×** | **88%** |
| `MandreelLatency` | **199,408** | 8,464 | 71,217 | 99,704 | **2.80×** | **200%** |
| `Gameboy` | **104,526** | 8,698 | 92,009 | 130,141 | **1.14×** | **80%** |
| `CodeLoad` | **54,852** | 20,164 | 57,099 | 48,666 | 0.96× | **113%** |
| `Box2D` | **115,487** | 4,961 | 59,040 | 140,971 | **1.96×** | **82%** |
| `zlib` | **91,781** | 2,045 | 88,281 | 108,920 | **1.04×** | **84%** |
| `Typescript` | **89,290** | 17,450 | 82,262 | 115,599 | **1.09×** | 77% |
| **Geomean** | **72,194** | **3,641** | **40,151** | **76,109** | **1.80×** | **94.9%** |

### SunSpider 1.0.2 (26/26 — fixed 3.8 GHz, median ms of 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **6.81** | 16.74 | 4.12 | 7.51 |
| `3d-morph` | **4.23** | 13.64 | 3.37 | 4.88 |
| `3d-raytrace` | **8.88** | 13.45 | 5.27 | 8.59 |
| `access-binary-trees` | **1.67** | 8.82 | 1.72 | 2.25 |
| `access-fannkuch` | **3.93** | 34.06 | 4.41 | 6.09 |
| `access-nbody` | **2.56** | 13.88 | 1.67 | 5.28 |
| `access-nsieve` | **2.73** | 16.80 | 1.99 | 6.89 |
| `bitops-3bit-bits-in-byte` | **1.08** | 7.72 | 0.61 | 0.97 |
| `bitops-bits-in-byte` | **1.65** | 16.12 | 1.18 | 1.49 |
| `bitops-bitwise-and` | **1.09** | 9.17 | 1.28 | 1.54 |
| `bitops-nsieve-bits` | **4.94** | 14.46 | 2.94 | 7.72 |
| `controlflow-recursive` | **1.17** | 5.97 | 1.32 | 1.42 |
| `crypto-aes` | **6.34** | 13.38 | 4.47 | 7.42 |
| `crypto-md5` | **2.84** | 6.80 | 2.20 | 2.03 |
| `crypto-sha1` | **2.32** | 6.10 | 2.36 | 2.40 |
| `date-format-tofte` | **8.16** | 23.29 | 5.50 | 7.69 |
| `date-format-xparb` | **10.10** | 15.57 | 4.66 | 6.72 |
| `math-cordic` | **1.58** | 18.60 | 2.02 | 5.56 |
| `math-partial-sums` | **4.49** | 9.58 | 2.79 | 10.46 |
| `math-spectral-norm` | **1.31** | 7.62 | 0.90 | 1.19 |
| `regexp-dna` | **4.20** | 77.27 | 7.93 | 3.94 |
| `string-base64` | **6.00** | 13.21 | 3.24 | 6.82 |
| `string-fasta` | **7.52** | 18.54 | 3.70 | 8.92 |
| `string-tagcloud` | **17.47** | 23.00 | 7.34 | 10.97 |
| `string-unpack-code` | **13.14** | 38.68 | 19.94 | 14.37 |
| `string-validate-input` | **5.79** | 9.87 | 4.11 | 8.00 |
| **Total** | **132.0 ms** | **452.3 ms** | **101.0 ms** | **151.1 ms** |

### AreWeFastYet (14/14 — ES6, fixed 3.8 GHz, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.05** | 33.30 | 3.54 | 0.78 | **3.37×** | 1.35× |
| `CD` | **62.78** | 1,838.87 | 127.88 | 56.92 | **2.04×** | 1.10× |
| `DeltaBlue` | **20.82** | 481.03 | 68.32 | 17.41 | **3.28×** | 1.20× |
| `Havlak` | **81.03** | 2,790.40 | 170.17 | 70.77 | **2.10×** | 1.14× |
| `Json` | **4.91** | 178.44 | 14.10 | 6.51 | **2.87×** | **0.75×** |
| `List` | **2.57** | 66.06 | 5.30 | 2.50 | **2.06×** | **1.03×** |
| `Mandelbrot` | **35.87** | 649.10 | 36.11 | 35.97 | **1.01×** | **1.00×** |
| `NBody` | **7.88** | 356.54 | 14.17 | 7.51 | **1.80×** | **1.05×** |
| `Permute` | **2.43** | 67.96 | 4.91 | 2.33 | **2.02×** | **1.04×** |
| `Queens` | **1.47** | 38.48 | 3.25 | 1.47 | **2.21×** | **1.00×** |
| `Richards` | **19.77** | 632.76 | 47.84 | 17.24 | **2.42×** | 1.15× |
| `Sieve` | **1.35** | 37.20 | 3.84 | 2.13 | **2.84×** | **0.63×** |
| `Storage` | **2.68** | 90.64 | 7.38 | 2.72 | **2.75×** | **0.99×** |
| `Towers` | **3.72** | 96.79 | 7.63 | 3.38 | **2.05×** | 1.10× |
| **Geomean** | **6.72 ms** | **195.73 ms** | **15.14 ms** | **6.57 ms** | **2.25×** | **1.02×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against V8.
- **Large allocation-heavy graphs (`Havlak`)**: Multi-worker parallel young-generation scavenging and pointer-compacting evacuation still give V8 a small edge over LexJS's single-threaded minor GC + concurrent background Major GC.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`101.0 ms` vs `132.0 ms` on LexJS / `151.1 ms` on V8 at 3.8 GHz).
- **Deep numeric & physics loops (`Box2D`, `DeltaBlue`, `Gameboy`)**: Deeper loop-callee inlining and full global register/alias optimization still give V8 a ~20–25% lead on the heaviest compute benchmarks.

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
| **LexJS** (`lexjs/*.lxl`) | **104,740** *(110,146 w/ `intl/`)* | **15** *(+4 `intl/`)* | **4.5 MB** | **4.15 s** *(`2.42 s` no `-O`, 1 core)* |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB | — *(not timed locally)* |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* | ~5–10+ min *(all cores, est.\*)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB | ~5–15+ min *(all cores, est.\*)* |

\*LexJS build times were measured locally from a clean single-threaded `lxlc` invocation with no incremental cache (Ryzen 7 8745HS; full `bench-speedometer3` browser + JS engine + Speedometer harness builds in **6.92 s** with `-O`). Note that `-O` actually produces a **smaller** binary (`4.7 MB` unstripped, `4.5 MB` stripped) due to inlining and dead-check elimination. SpiderMonkey/V8 figures reflect typical documented clean release compile ranges on modern 8–16 core CPUs (excluding dependency setup and V8's 10–15 GB `fetch v8` / `gclient sync`; SpiderMonkey requires Clang + Rust/Cargo + Python + `cbindgen` + ICU, V8 requires `depot_tools` + LLVM + Ninja + `mksnapshot`).

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_l2_bg.lxl`](lexjs/js_l2_bg.lxl) | 280 | Zero-copy 4-lane concurrent background L2 compiler pool via Lexell Cells (`cell.ArenaBuf`) |
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 285 | 64-bit boxed values, 0–6 byte inline strings, and inline 47-bit SmallBigInt |
| [`lexjs/js_xray.lxl`](lexjs/js_xray.lxl) | 320 | Zero-overhead JIT profiling maps (`perf`/`jitdump`), IR summaries, and GC diagnostics |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 561 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 903 | Bytecode instructions, feedback tracking, immutable `CompiledScript` cache, and IC metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 903 | `x86-64-v3` machine-code assembler (pure VEX scalar/AVX2 FP + BMI2) |
| [`lexjs/js_bigint.lxl`](lexjs/js_bigint.lxl) | 1,086 | ES2020 `BigInt` arithmetic, Knuth D division, and `BigInt64Array`/`BigUint64Array` |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 1,499 | ES2024 backtracking `RegExp` engine (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`) |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 3,455 | Native `x86-64` AVX2 concurrent background Major GC marker/precleaner, string & POPCNT Immix sweeper, dict/splice/assign kernels |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,479 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,705 | Single-pass ES6–ES2025 compiler, ES modules, and cross-VM bytecode caching |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 9,873 | 4 GB heap cage, non-copying generational + concurrent Major GC, FieldType tracking, ephemerons, shapes, and strings |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 13,012 | Baseline `x86-64` compiler, AVX2 PICs, watchpoint invalidation, direct DOM/native/getter fast paths, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 19,536 | Bytecode interpreter, deoptimization fallback, and ES6–ES2025 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 41,843 | Optimizing compiler: off-thread SSA lowering, watchpoints, closure/array-iter inlining, self-TCO, FieldType, SR, regalloc, and codegen |
| **Core total** | **104,740** | **15 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl) 182 lines; optional [`lexjs/intl/`](lexjs/intl/) 5,406 lines) |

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
- **Browser integration:** Powers [LexWeb](LEXWEB.md), passing **13/13** web smoke tests, **163/163** Web API checks, and **20/20** Speedometer 3.1 workloads (**24.96** steady / **23.65** warm / **17.25** cold at fixed 3.8 GHz — **91.9% of Chromium 159**).

## More documentation

- [LexWeb](LEXWEB.md) — clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
