# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.5 MB** executable (**~85,800 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**58,836 vs 51,879**, **+6,957 pts**) and **AreWeFastYet** (**8.81 ms vs 11.64 ms**, **1.32× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**120.1 ms vs 132.3 ms**, **1.10× faster**), and runs **12.7× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **58,836** geomean — **1.13× faster than SpiderMonkey 140** (`51,879`, winning **11/17** benchmarks including `DeltaBlue` **2.78×**, `RayTrace` **2.74×**, `Richards` **1.97×**, `NavierStokes` **1.37×**, `Mandreel` **1.34×**, `MandreelLatency` **1.31×**, `SplayLatency` **1.27×**, `Box2D` **1.26×**, `Crypto` **1.16×**, `RegExp` **1.04×**, and `Splay` **1.01×**), **12.7× faster than QuickJS** (`4,638`, **17/17** wins), and **61% of V8 JIT** (`96,949`, **beating V8 JIT on `MandreelLatency` at 103%**, and reaching **94%** on `RegExp`, **85%** on `CodeLoad`, **81%** on `NavierStokes`, **75%** on `RayTrace`, **69%** on `Richards`, **66%** on `zlib`, and **60%** on `Crypto`).
  - **SunSpider 1.0.2 (26/26):** **120.1 ms** total — **1.10× faster than V8 JIT** (`132.3 ms`, winning **17/26** tests with 1 tie) and **2.94× faster than QuickJS** (`352.6 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.81 ms** geomean — **1.32× faster than SpiderMonkey 140** (`11.64 ms`, winning **10/14** tests), **16.8× faster than QuickJS** (`148.23 ms`), and **1.72×** behind V8 JIT (`5.11 ms`, within **14%** on `Json`).
- **Tiny footprint.** The core engine is **85,791 lines** across 13 pure-Lexell files and compiles to a standalone **3.5 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **42× smaller** than Node.js (`146 MB`).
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

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` on **27 December 2026** via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.5 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **58,836** | 4,638 | 51,879 | 96,949 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **120.1 ms** | 352.6 ms | 82.0 ms | 132.3 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.81 ms** | 148.23 ms | 11.64 ms | 5.11 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **44,586** | 1,850 | 22,618 | 64,518 | **1.97×** | **69%** |
| `DeltaBlue` | **58,964** | 1,574 | 21,197 | 150,921 | **2.78×** | 39% |
| `Crypto` | **39,005** | 1,785 | 33,705 | 64,753 | **1.16×** | **60%** |
| `RayTrace` | **128,832** | 3,202 | 47,090 | 171,455 | **2.74×** | **75%** |
| `EarleyBoyer` | **57,103** | 4,287 | 66,115 | 133,662 | 0.86× | 43% |
| `RegExp` | **14,532** | 625 | 13,938 | 15,471 | **1.04×** | **94%** |
| `Splay` | **35,286** | 6,397 | 35,106 | 62,357 | **1.01×** | 57% |
| `SplayLatency` | **82,715** | 16,790 | 65,133 | 157,988 | **1.27×** | 52% |
| `NavierStokes` | **49,319** | 3,049 | 35,913 | 60,547 | **1.37×** | **81%** |
| `PdfJS` | **41,224** | 8,437 | 78,660 | 99,540 | 0.52× | 41% |
| `Mandreel` | **50,857** | 1,424 | 38,066 | 87,526 | **1.34×** | 58% |
| `MandreelLatency` | **138,478** | 11,103 | 106,068 | 134,735 | **1.31×** | **103%** |
| `Gameboy` | **90,471** | 11,778 | 121,970 | 168,848 | 0.74× | 54% |
| `CodeLoad` | **54,105** | 25,498 | 73,157 | 63,539 | 0.74× | **85%** |
| `Box2D` | **97,692** | 6,305 | 77,611 | 180,731 | **1.26×** | 54% |
| `zlib` | **92,897** | 2,642 | 115,158 | 141,758 | 0.81× | **66%** |
| `Typescript` | **59,610** | 21,814 | 97,931 | 137,250 | 0.61× | 43% |
| **Geomean** | **58,836** | **4,638** | **51,879** | **96,949** | **1.13×** | **61%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **11.12** | 13.64 | 3.24 | 6.83 |
| `3d-morph` | **5.04** | 11.38 | 2.69 | 7.26 |
| `3d-raytrace` | **12.61** | 11.16 | 4.76 | 7.68 |
| `access-binary-trees` | **1.18** | 6.93 | 1.45 | 2.02 |
| `access-fannkuch` | **3.28** | 25.78 | 3.90 | 4.95 |
| `access-nbody` | **1.94** | 11.66 | 1.48 | 5.13 |
| `access-nsieve` | **1.86** | 13.05 | 1.78 | 5.46 |
| `bitops-3bit-bits-in-byte` | **0.68** | 6.35 | 0.51 | 0.76 |
| `bitops-bits-in-byte` | **1.18** | 11.04 | 0.97 | 1.18 |
| `bitops-bitwise-and` | **1.42** | 7.00 | 1.01 | 1.22 |
| `bitops-nsieve-bits` | **3.52** | 10.70 | 2.36 | 4.22 |
| `controlflow-recursive` | **0.77** | 4.64 | 1.00 | 1.13 |
| `crypto-aes` | **6.73** | 10.48 | 3.39 | 6.96 |
| `crypto-md5` | **2.82** | 5.43 | 1.79 | 1.74 |
| `crypto-sha1` | **1.71** | 4.97 | 1.98 | 2.02 |
| `date-format-tofte` | **7.77** | 18.28 | 4.27 | 6.99 |
| `date-format-xparb` | **8.21** | 12.46 | 3.61 | 6.33 |
| `math-cordic` | **1.13** | 14.53 | 1.63 | 5.37 |
| `math-partial-sums` | **5.04** | 7.87 | 2.29 | 8.98 |
| `math-spectral-norm` | **0.85** | 6.30 | 0.74 | 1.03 |
| `regexp-dna` | **3.56** | 59.50 | 6.17 | 2.99 |
| `string-base64` | **3.92** | 9.74 | 2.63 | 6.38 |
| `string-fasta` | **5.91** | 14.81 | 3.09 | 7.53 |
| `string-tagcloud` | **11.80** | 17.55 | 6.45 | 8.12 |
| `string-unpack-code` | **11.22** | 29.68 | 15.55 | 12.41 |
| `string-validate-input` | **4.81** | 7.65 | 3.30 | 7.57 |
| **Total** | **120.1 ms** | **352.6 ms** | **82.0 ms** | **132.3 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.24** | 26.66 | 2.69 | 0.61 | **2.17×** | 2.03× |
| `CD` | **77.73** | 1,446.35 | 98.01 | 44.38 | **1.26×** | 1.75× |
| `DeltaBlue` | **35.44** | 373.10 | 53.94 | 14.91 | **1.52×** | 2.38× |
| `Havlak` | **134.23** | 2,029.62 | 125.55 | 57.28 | 0.94× | 2.34× |
| `Json` | **5.82** | 139.21 | 11.43 | 5.12 | **1.96×** | **1.14×** |
| `List` | **2.62** | 51.09 | 4.09 | 1.91 | **1.56×** | 1.37× |
| `Mandelbrot` | **32.32** | 434.58 | 27.47 | 27.42 | 0.85× | 1.18× |
| `NBody` | **10.47** | 262.12 | 10.75 | 5.74 | **1.03×** | 1.82× |
| `Permute` | **3.86** | 51.64 | 3.80 | 1.79 | 0.98× | 2.16× |
| `Queens` | **2.53** | 29.67 | 2.49 | 1.12 | 0.98× | 2.26× |
| `Richards` | **24.18** | 489.12 | 37.03 | 13.36 | **1.53×** | 1.81× |
| `Sieve` | **2.11** | 26.94 | 2.70 | 1.62 | **1.28×** | 1.30× |
| `Storage` | **3.62** | 70.06 | 5.76 | 2.12 | **1.59×** | 1.71× |
| `Towers` | **3.93** | 73.90 | 6.27 | 2.57 | **1.60×** | 1.53× |
| **Geomean** | **8.81 ms** | **148.23 ms** | **11.64 ms** | **5.11 ms** | **1.32×** | **1.72×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`82.0 ms` vs `120.1 ms` on LexJS / `132.3 ms` on V8).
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
| **LexJS** (`lexjs/*.lxl`) | **85,791** | **13** | **3.5 MB** |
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
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 760 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 867 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,634 | Native `x86-64` GC prefetch-pipelined marking, card scanning, sweeping, and fast refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,270 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,625 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,357 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,466 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,702 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **85,791** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
