# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.4 MB** executable (**~85,300 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**53,281 vs 51,737**, **+1,544 pts**) and **AreWeFastYet** (**8.38 ms vs 11.61 ms**, **1.39× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**115.9 ms vs 135.8 ms**, **19.9 ms faster**), and runs **11.6× faster than QuickJS** on **Octane 2.0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against SpiderMonkey 140 and V8 JIT across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size and CLI binary size compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine:
  - **Octane 2.0 (17/17):** **53,281** geomean — **1.03× faster than SpiderMonkey 140** (`51,737`, winning **9/17** benchmarks including `DeltaBlue` **2.51×**, `Richards` **1.93×**, `RayTrace` **1.80×**, `NavierStokes` **1.37×**, `Mandreel` **1.25×**, `SplayLatency` **1.24×**, `Crypto` **1.15×**, `Box2D` **1.04×**, and `RegExp` **1.03×**), **11.6× faster than QuickJS** (`4,592`, **17/17** wins), and **55% of V8 JIT** (`96,547`, reaching **92%** on `RegExp`, **88%** on `CodeLoad`, **82%** on `NavierStokes`, **69%** on `Richards`, **62%** on `zlib`, and **60%** on `Crypto`).
  - **SunSpider 1.0.2 (26/26):** **115.9 ms** total — **19.9 ms faster than V8 JIT** (`135.8 ms`, winning **19/26** tests) and **3.06× faster than QuickJS** (`354.7 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.38 ms** geomean — **1.39× faster than SpiderMonkey 140** (`11.61 ms`, winning **11/14** tests), **17.8× faster than QuickJS** (`149.38 ms`), and **1.62×** behind V8 JIT (`5.18 ms`, beating V8 on `Json` and matching it on `Mandelbrot`).
- **Tiny footprint.** The core engine is **85,264 lines** across 13 pure-Lexell files and compiles to a standalone **3.4 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **43× smaller** than Node.js (`146 MB`).
- **Broad modern JavaScript support.** Supports ES5 through ES2023 core syntax and built-ins: `let`/`const`, arrow functions, classes (`extends`, `super`, `#private`, static blocks), destructuring, spread/rest, template literals, `?.`, `??`, `**`, `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` and microtasks, `Proxy`/`Reflect`, generators, `async`/`await`, ES modules, typed arrays, `ArrayBuffer`/`DataView`, UTF-16 strings, `RegExp`, `JSON`, `Date`, `Math`, and `Error` with source file/line/column stack traces.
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

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` on **26 December 2026** via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.4 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **53,281** | 4,592 | 51,737 | 96,547 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **115.9 ms** | 354.7 ms | 82.1 ms | 135.8 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.38 ms** | 149.38 ms | 11.61 ms | 5.18 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **44,113** | 1,830 | 22,812 | 63,914 | **1.93×** | **69%** |
| `DeltaBlue` | **53,417** | 1,572 | 21,316 | 151,139 | **2.51×** | 35% |
| `Crypto` | **38,508** | 1,553 | 33,394 | 64,672 | **1.15×** | **60%** |
| `RayTrace` | **83,471** | 3,240 | 46,471 | 171,011 | **1.80×** | 49% |
| `EarleyBoyer` | **54,391** | 4,114 | 65,888 | 131,420 | 0.83× | 41% |
| `RegExp` | **14,336** | 623 | 13,883 | 15,500 | **1.03×** | **92%** |
| `Splay` | **32,988** | 6,421 | 35,424 | 61,591 | 0.93× | 54% |
| `SplayLatency` | **80,033** | 16,359 | 64,779 | 156,276 | **1.24×** | 51% |
| `NavierStokes` | **49,319** | 3,506 | 35,913 | 60,399 | **1.37×** | **82%** |
| `PdfJS` | **40,218** | 8,122 | 79,748 | 99,224 | 0.50× | 41% |
| `Mandreel` | **46,524** | 1,463 | 37,224 | 86,573 | **1.25×** | 54% |
| `MandreelLatency` | **80,406** | 11,702 | 106,068 | 138,478 | 0.76× | **58%** |
| `Gameboy` | **86,752** | 10,963 | 120,806 | 167,743 | 0.72× | 52% |
| `CodeLoad` | **55,191** | 24,627 | 73,448 | 62,428 | 0.75× | **88%** |
| `Box2D` | **80,405** | 6,081 | 76,992 | 181,093 | **1.04×** | 44% |
| `zlib` | **87,323** | 2,630 | 113,786 | 141,234 | 0.77× | **62%** |
| `Typescript` | **57,799** | 21,874 | 97,931 | 136,516 | 0.59× | 42% |
| **Geomean** | **53,281** | **4,592** | **51,737** | **96,547** | **1.03×** | **55%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.61** | 13.12 | 3.23 | 6.84 |
| `3d-morph` | **4.91** | 11.05 | 2.65 | 7.66 |
| `3d-raytrace` | **12.33** | 10.89 | 4.12 | 7.53 |
| `access-binary-trees` | **1.21** | 7.01 | 1.42 | 5.20 |
| `access-fannkuch` | **2.85** | 25.55 | 3.77 | 4.82 |
| `access-nbody` | **1.80** | 11.73 | 1.38 | 5.07 |
| `access-nsieve` | **1.94** | 12.98 | 1.80 | 5.56 |
| `bitops-3bit-bits-in-byte` | **0.68** | 6.75 | 0.57 | 0.74 |
| `bitops-bits-in-byte` | **1.12** | 11.56 | 0.95 | 1.20 |
| `bitops-bitwise-and` | **1.10** | 7.45 | 1.01 | 1.21 |
| `bitops-nsieve-bits` | **3.41** | 10.75 | 2.34 | 4.36 |
| `controlflow-recursive` | **0.76** | 4.95 | 1.01 | 1.11 |
| `crypto-aes` | **6.50** | 10.82 | 3.47 | 6.76 |
| `crypto-md5` | **2.77** | 5.63 | 1.86 | 1.71 |
| `crypto-sha1` | **1.64** | 5.19 | 1.99 | 2.00 |
| `date-format-tofte` | **7.60** | 19.10 | 4.30 | 7.13 |
| `date-format-xparb` | **7.22** | 11.66 | 3.75 | 6.25 |
| `math-cordic` | **1.14** | 14.39 | 1.67 | 5.34 |
| `math-partial-sums` | **4.52** | 7.58 | 2.34 | 9.04 |
| `math-spectral-norm` | **0.79** | 5.99 | 0.75 | 1.00 |
| `regexp-dna` | **3.27** | 59.06 | 6.43 | 3.12 |
| `string-base64` | **4.03** | 9.78 | 2.69 | 6.38 |
| `string-fasta` | **5.91** | 15.84 | 3.00 | 7.49 |
| `string-tagcloud` | **11.40** | 18.20 | 6.37 | 8.32 |
| `string-unpack-code` | **11.57** | 29.71 | 15.88 | 12.24 |
| `string-validate-input` | **4.80** | 7.96 | 3.32 | 7.66 |
| **Total** | **115.9 ms** | **354.7 ms** | **82.1 ms** | **135.8 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.18** | 27.10 | 2.71 | 0.58 | **2.31×** | 2.04× |
| `CD` | **72.53** | 1,489.72 | 98.71 | 44.82 | **1.36×** | 1.62× |
| `DeltaBlue` | **35.21** | 399.93 | 53.83 | 14.93 | **1.53×** | 2.36× |
| `Havlak` | **128.59** | 2,056.17 | 127.39 | 57.86 | 0.99× | 2.22× |
| `Json` | **5.39** | 138.65 | 10.78 | 5.44 | **2.00×** | **0.99×** |
| `List` | **2.54** | 46.97 | 4.12 | 1.99 | **1.62×** | 1.27× |
| `Mandelbrot` | **28.27** | 445.46 | 27.47 | 27.38 | 0.97× | **1.03×** |
| `NBody` | **9.80** | 251.12 | 10.93 | 5.77 | **1.12×** | 1.70× |
| `Permute` | **3.92** | 50.81 | 3.88 | 1.84 | 0.99× | 2.14× |
| `Queens` | **2.12** | 29.51 | 2.48 | 1.13 | **1.17×** | 1.87× |
| `Richards` | **22.89** | 499.05 | 37.47 | 13.49 | **1.64×** | 1.70× |
| `Sieve` | **2.04** | 26.54 | 2.68 | 1.64 | **1.31×** | 1.24× |
| `Storage` | **3.61** | 69.93 | 5.78 | 2.16 | **1.60×** | 1.67× |
| `Towers` | **4.12** | 81.99 | 5.96 | 2.64 | **1.45×** | 1.56× |
| **Geomean** | **8.38 ms** | **149.38 ms** | **11.61 ms** | **5.18 ms** | **1.39×** | **1.62×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`82.1 ms` vs `115.9 ms` on LexJS / `135.8 ms` on V8).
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
| **LexJS** (`lexjs/*.lxl`) | **85,264** | **13** | **3.4 MB** |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB |

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 252 | 64-bit boxed values and 0–6 byte inline strings |
| [`lexjs/js_xray.lxl`](lexjs/js_xray.lxl) | 320 | Zero-overhead JIT profiling maps (`perf`/`jitdump`), IR summaries, and GC diagnostics |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 577 | Backtracking regular-expression engine |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 717 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 759 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 838 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,613 | Native `x86-64` GC prefetch-pipelined marking, card scanning, sweeping, and fast refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,270 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,534 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,069 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,264 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,807 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **85,264** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
- **Remaining language gaps:** `BigInt`, full `Intl` locale collation/formatting, `WeakRef`/`FinalizationRegistry`, and `SharedArrayBuffer`/`Atomics`.
- **Browser integration:** Powers [LexWeb](LEXWEB.md), passing **13/13** web smoke tests, **163/163** Web API checks, and **20/20** Speedometer 3.1 workloads.

## More documentation

- [LexWeb](LEXWEB.md) — clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
