# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.5 MB** executable (**~86,500 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**46,637 vs 40,151**, **+6,486 pts**) and **AreWeFastYet** (**10.59 ms vs 15.14 ms**, **1.43× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**149.4 ms vs 151.1 ms**), and runs **12.8× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **46,637** geomean — **1.16× faster than SpiderMonkey 140** (`40,151`, winning **10/17** benchmarks including `RayTrace` **2.97×**, `DeltaBlue` **2.81×**, `Richards` **2.03×**, `Crypto` **1.52×**, `Mandreel` **1.45×**, `NavierStokes` **1.38×**, `MandreelLatency` **1.35×**, `Box2D` **1.21×**, `SplayLatency` **1.17×**, and `Splay` **1.03×**), **12.8× faster than QuickJS** (`3,641`, **17/17** wins), and **62% of V8 JIT** (`75,725`, reaching **96%** on `MandreelLatency`, **88%** on `RegExp`, **86%** on `CodeLoad`, **81%** on `RayTrace` and `NavierStokes`, **78%** on `Crypto`, **73%** on `Richards`, and **67%** on `zlib`).
  - **SunSpider 1.0.2 (26/26):** **149.4 ms** total — **faster than V8 JIT** (`151.1 ms`, winning **17/26** tests) and **3.03× faster than QuickJS** (`452.3 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **10.59 ms** geomean — **1.43× faster than SpiderMonkey 140** (`15.14 ms`, winning **13/14** tests), **18.5× faster than QuickJS** (`195.73 ms`, **14/14** wins), and **1.62×** behind V8 JIT (`6.55 ms`, within **11%** on `Json` and **13%** on `Mandelbrot`).
- **Tiny footprint.** The core engine is **86,528 lines** across 13 pure-Lexell files and compiles to a standalone **3.5 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **15×–22× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **42× smaller** than Node.js (`146 MB`).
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
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **46,637** | 3,641 | 40,151 | 75,725 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **149.4 ms** | 452.3 ms | 101.0 ms | 151.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **10.59 ms** | 195.73 ms | 15.14 ms | 6.55 ms |

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **36,679** | 1,425 | 18,039 | 50,319 | **2.03×** | **73%** |
| `DeltaBlue` | **46,395** | 1,210 | 16,483 | 110,483 | **2.81×** | 42% |
| `Crypto` | **39,195** | 1,310 | 25,806 | 50,242 | **1.52×** | **78%** |
| `RayTrace` | **108,038** | 2,503 | 36,333 | 133,568 | **2.97×** | **81%** |
| `EarleyBoyer` | **47,487** | 3,283 | 51,930 | 108,109 | 0.91× | 44% |
| `RegExp` | **10,696** | 467 | 10,819 | 12,146 | 0.99× | **88%** |
| `Splay` | **29,589** | 5,283 | 28,848 | 51,111 | **1.03×** | 58% |
| `SplayLatency` | **67,227** | 13,894 | 57,372 | 129,589 | **1.17×** | 52% |
| `NavierStokes` | **37,804** | 2,637 | 27,492 | 46,746 | **1.38×** | **81%** |
| `PdfJS` | **31,200** | 6,575 | 61,577 | 79,352 | 0.51× | 39% |
| `Mandreel` | **37,843** | 1,198 | 26,020 | 67,724 | **1.45×** | 56% |
| `MandreelLatency` | **95,869** | 8,464 | 71,217 | 99,704 | **1.35×** | **96%** |
| `Gameboy` | **69,655** | 8,698 | 92,009 | 129,245 | 0.76× | 54% |
| `CodeLoad` | **41,715** | 20,164 | 57,099 | 48,272 | 0.73× | **86%** |
| `Box2D` | **71,713** | 4,961 | 59,040 | 139,344 | **1.21×** | 51% |
| `zlib` | **73,082** | 2,045 | 88,281 | 109,076 | 0.83× | **67%** |
| `Typescript` | **49,230** | 17,450 | 82,262 | 114,870 | 0.60× | 43% |
| **Geomean** | **46,637** | **3,641** | **40,151** | **75,725** | **1.16×** | **62%** |

### SunSpider 1.0.2 (26/26 — fixed 3.8 GHz, median ms of 3 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **12.99** | 16.74 | 4.12 | 7.51 |
| `3d-morph` | **6.25** | 13.64 | 3.37 | 4.88 |
| `3d-raytrace` | **15.99** | 13.45 | 5.27 | 8.59 |
| `access-binary-trees` | **1.47** | 8.82 | 1.72 | 2.25 |
| `access-fannkuch` | **4.06** | 34.06 | 4.41 | 6.09 |
| `access-nbody` | **2.09** | 13.88 | 1.67 | 5.28 |
| `access-nsieve` | **2.43** | 16.80 | 1.99 | 6.89 |
| `bitops-3bit-bits-in-byte` | **0.88** | 7.72 | 0.61 | 0.97 |
| `bitops-bits-in-byte` | **1.45** | 16.12 | 1.18 | 1.49 |
| `bitops-bitwise-and` | **1.27** | 9.17 | 1.28 | 1.54 |
| `bitops-nsieve-bits` | **4.60** | 14.46 | 2.94 | 7.72 |
| `controlflow-recursive` | **0.96** | 5.97 | 1.32 | 1.42 |
| `crypto-aes` | **7.87** | 13.38 | 4.47 | 7.42 |
| `crypto-md5` | **3.60** | 6.80 | 2.20 | 2.03 |
| `crypto-sha1` | **2.16** | 6.10 | 2.36 | 2.40 |
| `date-format-tofte` | **10.22** | 23.29 | 5.50 | 7.69 |
| `date-format-xparb` | **10.51** | 15.57 | 4.66 | 6.72 |
| `math-cordic` | **1.44** | 18.60 | 2.02 | 5.56 |
| `math-partial-sums` | **6.21** | 9.58 | 2.79 | 10.46 |
| `math-spectral-norm` | **1.07** | 7.62 | 0.90 | 1.19 |
| `regexp-dna` | **4.31** | 77.27 | 7.93 | 3.94 |
| `string-base64` | **4.99** | 13.21 | 3.24 | 6.82 |
| `string-fasta` | **7.67** | 18.54 | 3.70 | 8.92 |
| `string-tagcloud` | **14.89** | 23.00 | 7.34 | 10.97 |
| `string-unpack-code` | **14.06** | 38.68 | 19.94 | 14.37 |
| `string-validate-input` | **5.95** | 9.87 | 4.11 | 8.00 |
| **Total** | **149.4 ms** | **452.3 ms** | **101.0 ms** | **151.1 ms** |

### AreWeFastYet (14/14 — ES6, fixed 3.8 GHz, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.50** | 33.30 | 3.54 | 0.75 | **2.36×** | 2.00× |
| `CD` | **97.40** | 1,838.87 | 127.88 | 56.58 | **1.31×** | 1.72× |
| `DeltaBlue` | **42.99** | 481.03 | 68.32 | 17.71 | **1.59×** | 2.43× |
| `Havlak` | **165.34** | 2,790.40 | 170.17 | 71.11 | **1.03×** | 2.33× |
| `Json` | **7.12** | 178.44 | 14.10 | 6.43 | **1.98×** | **1.11×** |
| `List` | **3.28** | 66.06 | 5.30 | 2.52 | **1.62×** | 1.30× |
| `Mandelbrot` | **40.73** | 649.10 | 36.11 | 35.93 | 0.89× | **1.13×** |
| `NBody` | **12.88** | 356.54 | 14.17 | 7.56 | **1.10×** | 1.70× |
| `Permute` | **4.18** | 67.96 | 4.91 | 2.34 | **1.17×** | 1.79× |
| `Queens` | **3.06** | 38.48 | 3.25 | 1.44 | **1.06×** | 2.12× |
| `Richards` | **29.35** | 632.76 | 47.84 | 17.15 | **1.63×** | 1.71× |
| `Sieve` | **2.61** | 37.20 | 3.84 | 2.11 | **1.47×** | 1.24× |
| `Storage` | **3.70** | 90.64 | 7.38 | 2.78 | **1.99×** | 1.33× |
| `Towers` | **4.82** | 96.79 | 7.63 | 3.36 | **1.58×** | 1.43× |
| **Geomean** | **10.59 ms** | **195.73 ms** | **15.14 ms** | **6.55 ms** | **1.43×** | **1.62×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`101.0 ms` vs `149.4 ms` on LexJS / `151.1 ms` on V8 at 3.8 GHz).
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
| **LexJS** (`lexjs/*.lxl`) | **86,528** | **13** | **3.5 MB** |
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
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,823 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **86,528** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
