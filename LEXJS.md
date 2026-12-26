# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.7 MB** executable (**~84,700 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**53,353 vs 51,486**, **+1,867 pts**) and **AreWeFastYet** (**8.42 ms vs 11.74 ms**, **1.39× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**117.7 ms vs 130.7 ms**), and runs **11.6× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **53,353** geomean — **1.04× faster than SpiderMonkey 140** (`51,486`, winning **9/17** benchmarks including `DeltaBlue` **2.51×**, `Richards` **1.91×**, `RayTrace` **1.78×**, `NavierStokes` **1.37×**, `SplayLatency` **1.28×**, `Mandreel` **1.24×**, `Crypto` **1.11×**, `Box2D` **1.06×**, and `RegExp` **1.04×**), **11.6× faster than QuickJS** (`4,588`, **17/17** wins), and **55% of V8 JIT** (`96,424`, reaching **93%** on `RegExp`, **86%** on `CodeLoad`, **82%** on `NavierStokes`, **66%** on `Richards`, **63%** on `MandreelLatency`, and **62%** on `zlib`).
  - **SunSpider 1.0.2 (26/26):** **117.7 ms** total — **13.0 ms faster than V8 JIT** (`130.7 ms`, winning **17/26** tests) and **3.04× faster than QuickJS** (`357.2 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.42 ms** geomean — **1.39× faster than SpiderMonkey 140** (`11.74 ms`, winning **11/14** tests), **17.5× faster than QuickJS** (`147.71 ms`), and **1.63×** behind V8 JIT (`5.17 ms`, matching V8 on `Json` and `Mandelbrot`).
- **Tiny footprint.** The core engine is **84,660 lines** across 13 pure-Lexell files and compiles to a standalone **3.7 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **9.5× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **39× smaller** than Node.js (`146 MB`).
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

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.7 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **53,353** | 4,588 | 51,486 | 96,424 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **117.7 ms** | 357.2 ms | 81.4 ms | 130.7 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.42 ms** | 147.71 ms | 11.74 ms | 5.17 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **43,033** | 1,832 | 22,562 | 64,977 | **1.91×** | **66%** |
| `DeltaBlue` | **52,881** | 1,560 | 21,105 | 141,777 | **2.51×** | 37% |
| `Crypto` | **37,177** | 1,554 | 33,373 | 64,269 | **1.11×** | **58%** |
| `RayTrace` | **83,915** | 3,176 | 47,211 | 174,933 | **1.78×** | 48% |
| `EarleyBoyer` | **53,718** | 4,221 | 65,724 | 131,307 | 0.82× | 41% |
| `RegExp` | **14,470** | 606 | 13,924 | 15,531 | **1.04×** | **93%** |
| `Splay` | **34,520** | 6,285 | 34,699 | 61,713 | 0.99× | **56%** |
| `SplayLatency` | **82,540** | 16,552 | 64,353 | 156,454 | **1.28×** | 53% |
| `NavierStokes` | **49,022** | 3,188 | 35,805 | 60,130 | **1.37×** | **82%** |
| `PdfJS` | **39,330** | 8,477 | 81,442 | 99,937 | 0.48× | 39% |
| `Mandreel` | **46,663** | 1,409 | 37,622 | 86,317 | **1.24×** | 54% |
| `MandreelLatency` | **84,495** | 11,408 | 99,704 | 134,735 | 0.85× | **63%** |
| `Gameboy` | **87,973** | 11,705 | 121,610 | 166,745 | 0.72× | 53% |
| `CodeLoad` | **54,701** | 25,514 | 73,261 | 63,367 | 0.75× | **86%** |
| `Box2D` | **82,035** | 6,275 | 77,302 | 182,359 | **1.06×** | 45% |
| `zlib` | **87,875** | 2,666 | 113,617 | 140,714 | 0.77× | **62%** |
| `Typescript` | **55,461** | 21,688 | 95,653 | 139,350 | 0.58× | 40% |
| **Geomean** | **53,353** | **4,588** | **51,486** | **96,424** | **1.04×** | **55%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.71** | 13.39 | 3.31 | 7.03 |
| `3d-morph` | **4.84** | 11.50 | 2.66 | 7.30 |
| `3d-raytrace` | **12.23** | 11.43 | 4.12 | 7.81 |
| `access-binary-trees` | **1.20** | 7.12 | 1.41 | 2.03 |
| `access-fannkuch` | **2.88** | 26.02 | 3.74 | 4.83 |
| `access-nbody` | **1.83** | 11.75 | 1.40 | 5.08 |
| `access-nsieve` | **1.80** | 13.11 | 1.72 | 5.48 |
| `bitops-3bit-bits-in-byte` | **0.68** | 6.95 | 0.51 | 0.75 |
| `bitops-bits-in-byte` | **1.12** | 11.89 | 0.95 | 1.19 |
| `bitops-bitwise-and` | **1.10** | 7.08 | 1.01 | 1.22 |
| `bitops-nsieve-bits` | **3.83** | 11.12 | 2.37 | 4.25 |
| `controlflow-recursive` | **0.76** | 4.78 | 1.01 | 1.08 |
| `crypto-aes` | **6.64** | 10.69 | 3.42 | 6.88 |
| `crypto-md5` | **2.62** | 5.54 | 1.86 | 1.72 |
| `crypto-sha1` | **1.56** | 5.08 | 1.99 | 2.01 |
| `date-format-tofte` | **7.54** | 18.27 | 4.24 | 7.17 |
| `date-format-xparb` | **7.23** | 12.12 | 3.65 | 6.28 |
| `math-cordic` | **1.13** | 14.66 | 1.61 | 5.36 |
| `math-partial-sums` | **4.87** | 7.90 | 2.28 | 8.89 |
| `math-spectral-norm` | **0.76** | 5.88 | 0.74 | 1.03 |
| `regexp-dna` | **3.43** | 59.01 | 6.14 | 3.00 |
| `string-base64` | **4.31** | 10.44 | 2.56 | 3.58 |
| `string-fasta` | **5.93** | 15.02 | 3.04 | 7.43 |
| `string-tagcloud` | **11.55** | 17.89 | 6.62 | 9.38 |
| `string-unpack-code` | **12.40** | 30.54 | 15.66 | 12.18 |
| `string-validate-input` | **4.70** | 8.10 | 3.34 | 7.74 |
| **Total** | **117.7 ms** | **357.2 ms** | **81.4 ms** | **130.7 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.19** | 26.21 | 2.82 | 0.57 | **2.37×** | 2.08× |
| `CD` | **70.72** | 1,424.03 | 100.21 | 44.42 | **1.42×** | 1.59× |
| `DeltaBlue` | **33.38** | 368.39 | 52.16 | 14.05 | **1.56×** | 2.38× |
| `Havlak` | **128.35** | 2,065.32 | 127.84 | 58.59 | 1.00× | 2.19× |
| `Json` | **5.37** | 139.17 | 11.26 | 5.34 | **2.10×** | **1.01×** |
| `List` | **2.71** | 49.97 | 4.11 | 2.01 | **1.51×** | 1.35× |
| `Mandelbrot` | **28.53** | 427.25 | 28.32 | 27.44 | 0.99× | **1.04×** |
| `NBody` | **10.16** | 276.72 | 11.26 | 6.01 | **1.11×** | 1.69× |
| `Permute` | **3.92** | 48.58 | 3.82 | 1.83 | 0.97× | 2.14× |
| `Queens` | **2.11** | 30.41 | 2.48 | 1.11 | **1.18×** | 1.90× |
| `Richards` | **24.53** | 491.12 | 37.24 | 13.87 | **1.52×** | 1.77× |
| `Sieve` | **2.15** | 26.86 | 2.80 | 1.67 | **1.30×** | 1.29× |
| `Storage` | **3.39** | 69.60 | 5.78 | 2.14 | **1.71×** | 1.59× |
| `Towers` | **3.98** | 74.31 | 5.94 | 2.60 | **1.49×** | 1.53× |
| **Geomean** | **8.42 ms** | **147.71 ms** | **11.74 ms** | **5.17 ms** | **1.39×** | **1.63×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`81.4 ms` vs `117.7 ms` on LexJS / `130.7 ms` on V8).
- **Deep numeric & physics loops (`Box2D`, `DeltaBlue`, `Gameboy`)**: Deeper loop-callee inlining, large-object field specialization, and full global alias analysis still give V8 a ~2× lead on the heaviest compute benchmarks.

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
2. **Two-tier native code generation.** Code starts in the interpreter to warm inline caches, moves quickly to a fast baseline `x86-64` compiler, and promotes hot functions and loops into an optimizing compiler with multi-level inlining, object escape elimination, allocation folding, unboxed floating-point field specialization, bounds-check elimination, and wide register allocation. If a runtime assumption changes, execution safely falls back to the interpreter without losing state.
3. **Dedicated regular-expression compiler.** Common patterns compile directly to native `x86-64` code with AVX2 multi-literal scanning and inline match-object allocation, backed by a linear-time matcher and backtracking fallback for features like backreferences and lookarounds.
4. **Compact memory & single adaptive incremental GC.** Values fit in 8 bytes (including short strings up to 6 bytes inline with zero allocation). Objects live inside a 4 GB virtual address cage with 32-bit offsets and a single non-copying generational garbage collector (fast bump allocation, adaptive high-survival minor-GC bypass, extensible string builders, card-table write barriers, and incremental major collection with native `x86-64` marking and sweeping).

## Codebase & binary size

| Engine | Core source LOC | Files | CLI binary (stripped) |
|---|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **84,660** | **13** | **3.7 MB** |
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
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 832 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,594 | Native `x86-64` GC marking, card scanning, sweeping, and fast allocation refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,270 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,413 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,946 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,264 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,472 | Optimizing compiler: inlining, escape & allocation opts, register allocation, and codegen |
| **Core total** | **84,660** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
