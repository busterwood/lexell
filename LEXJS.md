# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.5 MB** executable (**~86,700 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**47,299 vs 40,151**, **+7,148 pts**) and **AreWeFastYet** (**10.56 ms vs 15.14 ms**, **1.43× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**145.2 ms vs 151.1 ms**, **1.04× faster**), and runs **13.0× faster than QuickJS** on **Octane 2.0**.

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

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine at a fixed **3.8 GHz** clock (`cpu-boost off`):
  - **Octane 2.0 (17/17):** **47,299** geomean — **1.18× faster than SpiderMonkey 140** (`40,151`, winning **11/17** benchmarks including `RayTrace` **3.02×**, `DeltaBlue` **2.87×**, `Richards` **1.98×**, `Crypto` **1.52×**, `Mandreel` **1.45×**, `NavierStokes` **1.38×**, `MandreelLatency` **1.35×**, `Box2D` **1.22×**, `SplayLatency` **1.22×**, `Splay` **1.05×**, and `RegExp` **1.04×**), **13.0× faster than QuickJS** (`3,641`, **17/17** wins), and **62.5% of V8 JIT** (`75,725`, reaching **96%** on `MandreelLatency`, **93%** on `RegExp`, **88%** on `CodeLoad`, **82%** on `RayTrace`, **81%** on `NavierStokes`, **78%** on `Crypto`, **71%** on `Richards`, and **67%** on `zlib`).
  - **SunSpider 1.0.2 (26/26):** **145.2 ms** total — **1.04× faster than V8 JIT** (`151.1 ms`, winning **17/26** tests) and **3.12× faster than QuickJS** (`452.3 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **10.56 ms** geomean — **1.43× faster than SpiderMonkey 140** (`15.14 ms`, winning **13/14** tests), **18.5× faster than QuickJS** (`195.73 ms`, **14/14** wins), and **1.61×** behind V8 JIT (`6.55 ms`, within **9%** on `Json` and **13%** on `Mandelbrot`).
- **Tiny footprint.** The core engine is **86,660 lines** across 13 pure-Lexell files and compiles to a standalone **3.5 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **15×–22× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **42× smaller** than Node.js (`146 MB`).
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

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` at a **fixed 3.8 GHz clock (`cpu-boost off`)** on **27 December 2026** via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.5 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary (fixed 3.8 GHz)

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **47,299** | 3,641 | 40,151 | 75,725 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **145.2 ms** | 452.3 ms | 101.0 ms | 151.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **10.56 ms** | 195.73 ms | 15.14 ms | 6.55 ms |

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **35,733** | 1,425 | 18,039 | 50,319 | **1.98×** | **71%** |
| `DeltaBlue` | **47,228** | 1,210 | 16,483 | 110,483 | **2.87×** | 43% |
| `Crypto` | **39,143** | 1,310 | 25,806 | 50,242 | **1.52×** | **78%** |
| `RayTrace` | **109,592** | 2,503 | 36,333 | 133,568 | **3.02×** | **82%** |
| `EarleyBoyer` | **51,253** | 3,283 | 51,930 | 108,109 | 0.99× | 47% |
| `RegExp` | **11,240** | 467 | 10,819 | 12,146 | **1.04×** | **93%** |
| `Splay` | **30,315** | 5,283 | 28,848 | 51,111 | **1.05×** | 59% |
| `SplayLatency` | **70,064** | 13,894 | 57,372 | 129,589 | **1.22×** | 54% |
| `NavierStokes` | **37,877** | 2,637 | 27,492 | 46,746 | **1.38×** | **81%** |
| `PdfJS` | **31,796** | 6,575 | 61,577 | 79,352 | 0.52× | 40% |
| `Mandreel` | **37,843** | 1,198 | 26,020 | 67,724 | **1.45×** | 56% |
| `MandreelLatency` | **95,869** | 8,464 | 71,217 | 99,704 | **1.35×** | **96%** |
| `Gameboy` | **70,206** | 8,698 | 92,009 | 129,245 | 0.76× | 54% |
| `CodeLoad` | **42,373** | 20,164 | 57,099 | 48,272 | 0.74× | **88%** |
| `Box2D` | **72,040** | 4,961 | 59,040 | 139,344 | **1.22×** | 52% |
| `zlib` | **72,769** | 2,045 | 88,281 | 109,076 | 0.82× | **67%** |
| `Typescript` | **49,173** | 17,450 | 82,262 | 114,870 | 0.60× | 43% |
| **Geomean** | **47,299** | **3,641** | **40,151** | **75,725** | **1.18×** | **62%** |

### SunSpider 1.0.2 (26/26 — fixed 3.8 GHz, median ms of 3 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **12.82** | 16.74 | 4.12 | 7.51 |
| `3d-morph` | **6.07** | 13.64 | 3.37 | 4.88 |
| `3d-raytrace` | **15.33** | 13.45 | 5.27 | 8.59 |
| `access-binary-trees` | **1.45** | 8.82 | 1.72 | 2.25 |
| `access-fannkuch` | **4.13** | 34.06 | 4.41 | 6.09 |
| `access-nbody` | **2.03** | 13.88 | 1.67 | 5.28 |
| `access-nsieve` | **2.38** | 16.80 | 1.99 | 6.89 |
| `bitops-3bit-bits-in-byte` | **0.85** | 7.72 | 0.61 | 0.97 |
| `bitops-bits-in-byte` | **1.42** | 16.12 | 1.18 | 1.49 |
| `bitops-bitwise-and` | **1.27** | 9.17 | 1.28 | 1.54 |
| `bitops-nsieve-bits` | **4.55** | 14.46 | 2.94 | 7.72 |
| `controlflow-recursive` | **0.95** | 5.97 | 1.32 | 1.42 |
| `crypto-aes` | **7.77** | 13.38 | 4.47 | 7.42 |
| `crypto-md5` | **3.48** | 6.80 | 2.20 | 2.03 |
| `crypto-sha1` | **2.13** | 6.10 | 2.36 | 2.40 |
| `date-format-tofte` | **9.70** | 23.29 | 5.50 | 7.69 |
| `date-format-xparb` | **10.06** | 15.57 | 4.66 | 6.72 |
| `math-cordic` | **1.45** | 18.60 | 2.02 | 5.56 |
| `math-partial-sums` | **6.03** | 9.58 | 2.79 | 10.46 |
| `math-spectral-norm` | **1.01** | 7.62 | 0.90 | 1.19 |
| `regexp-dna` | **4.26** | 77.27 | 7.93 | 3.94 |
| `string-base64` | **4.90** | 13.21 | 3.24 | 6.82 |
| `string-fasta` | **7.28** | 18.54 | 3.70 | 8.92 |
| `string-tagcloud` | **14.32** | 23.00 | 7.34 | 10.97 |
| `string-unpack-code` | **13.69** | 38.68 | 19.94 | 14.37 |
| `string-validate-input` | **5.86** | 9.87 | 4.11 | 8.00 |
| **Total** | **145.2 ms** | **452.3 ms** | **101.0 ms** | **151.1 ms** |

### AreWeFastYet (14/14 — ES6, fixed 3.8 GHz, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.49** | 33.30 | 3.54 | 0.75 | **2.38×** | 1.99× |
| `CD` | **95.19** | 1,838.87 | 127.88 | 56.58 | **1.34×** | 1.68× |
| `DeltaBlue` | **42.75** | 481.03 | 68.32 | 17.71 | **1.60×** | 2.41× |
| `Havlak` | **162.34** | 2,790.40 | 170.17 | 71.11 | **1.05×** | 2.28× |
| `Json` | **6.99** | 178.44 | 14.10 | 6.43 | **2.02×** | **1.09×** |
| `List` | **3.29** | 66.06 | 5.30 | 2.52 | **1.61×** | 1.31× |
| `Mandelbrot` | **40.54** | 649.10 | 36.11 | 35.93 | 0.89× | **1.13×** |
| `NBody` | **12.78** | 356.54 | 14.17 | 7.56 | **1.11×** | 1.69× |
| `Permute` | **4.21** | 67.96 | 4.91 | 2.34 | **1.17×** | 1.80× |
| `Queens` | **3.07** | 38.48 | 3.25 | 1.44 | **1.06×** | 2.13× |
| `Richards` | **29.05** | 632.76 | 47.84 | 17.15 | **1.65×** | 1.69× |
| `Sieve` | **2.63** | 37.20 | 3.84 | 2.11 | **1.46×** | 1.25× |
| `Storage` | **3.85** | 90.64 | 7.38 | 2.78 | **1.92×** | 1.38× |
| `Towers` | **4.82** | 96.79 | 7.63 | 3.36 | **1.58×** | 1.43× |
| **Geomean** | **10.56 ms** | **195.73 ms** | **15.14 ms** | **6.55 ms** | **1.43×** | **1.61×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`101.0 ms` vs `145.2 ms` on LexJS / `151.1 ms` on V8 at 3.8 GHz).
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
| **LexJS** (`lexjs/*.lxl`) | **86,660** | **13** | **3.5 MB** |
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
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 794 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 877 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,634 | Native `x86-64` GC prefetch-pipelined marking, card scanning, sweeping, and fast refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,388 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,641 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,273 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,756 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,476 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,955 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **86,660** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
