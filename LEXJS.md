# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.5 MB** executable (**~77,500 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Node.js / V8** on **SunSpider 1.0.2** (**125.0 ms vs 132.5 ms**), beats **Firefox 140's SpiderMonkey** on **AreWeFastYet** (**13 of 14** tests, **1.41× faster**), and runs **8.6× faster than QuickJS** on **Octane 2.0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against QuickJS, SpiderMonkey 140, and V8 JIT across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size and CLI binary size compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine:
  - **SunSpider 1.0.2 (26/26):** **125.0 ms** total — **7.5 ms faster than V8 JIT** (`132.5 ms`, winning **16/26** tests) and **2.85× faster than QuickJS** (`355.7 ms`).
  - **AreWeFastYet (14/14):** **8.24 ms** geomean — **1.41× faster than SpiderMonkey 140** (`11.59 ms`, winning **13/14** tests including `Havlak`), **17.8× faster than QuickJS** (`146.74 ms`), and **1.61×** behind V8 JIT (`5.13 ms`).
  - **Octane 2.0 (17/17):** **39,950** geomean (`40,027` standalone) — **8.58× faster than QuickJS** (`4,655`, **17/17** wins), **77.1% of SpiderMonkey 140** (`51,841`, winning **5/17** including `DeltaBlue` **2.62×** and `Richards` **1.92×**, and hitting **91%** on `RegExp`), and **41.5% of V8 JIT** (`96,261`, peaking at **82%** on `RegExp`, **68%** on `Richards`, **66%** on `Crypto` and `NavierStokes`).
- **Tiny footprint.** The engine is **77,518 lines** across 12 pure-Lexell files and compiles to a standalone **3.5 MB** stripped executable — roughly **16×–17× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **17×–25× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **42× smaller** than Node.js (`146 MB`).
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

All results below were measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` on **26 December 2026** via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized with `flock`, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.5 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **39,950** | 4,655 | 51,841 | 96,261 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **125.0 ms** | 355.7 ms | 81.9 ms | 132.5 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.24 ms** | 146.74 ms | 11.59 ms | 5.13 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **43,916** | 1,837 | 22,904 | 64,927 | **1.92×** | **68%** |
| `DeltaBlue` | **53,549** | 1,567 | 20,411 | 150,319 | **2.62×** | 36% |
| `Crypto` | **37,985** | 1,754 | 33,506 | 57,829 | **1.13×** | **66%** |
| `RayTrace` | **71,483** | 3,256 | 47,507 | 171,307 | **1.50×** | 42% |
| `EarleyBoyer` | **52,072** | 4,164 | 66,479 | 133,342 | 0.78× | 39% |
| `RegExp` | **12,728** | 608 | 13,987 | 15,547 | 0.91× | **82%** |
| `Splay` | **20,071** | 6,405 | 35,302 | 60,474 | 0.57× | 33% |
| `SplayLatency` | **39,958** | 16,843 | 65,041 | 154,426 | 0.61× | 26% |
| `NavierStokes` | **40,216** | 3,220 | 35,841 | 60,574 | **1.12×** | **66%** |
| `PdfJS` | **26,090** | 8,500 | 81,604 | 99,937 | 0.32× | 26% |
| `Mandreel` | **31,049** | 1,494 | 37,806 | 86,403 | 0.82× | 36% |
| `MandreelLatency` | **64,743** | 11,078 | 103,858 | 138,478 | 0.62× | 47% |
| `Gameboy` | **45,152** | 11,642 | 121,490 | 168,848 | 0.37× | 27% |
| `CodeLoad` | **37,259** | 25,464 | 73,017 | 64,014 | 0.51× | **58%** |
| `Box2D` | **53,731** | 6,373 | 77,766 | 181,998 | 0.69× | 30% |
| `zlib` | **53,941** | 2,695 | 114,640 | 141,234 | 0.47× | 38% |
| `Typescript` | **48,188** | 21,833 | 97,780 | 138,895 | 0.49× | 35% |
| **Geomean** | **39,950** | **4,655** | **51,841** | **96,261** | **0.77×** | **42%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.47** | 12.63 | 3.24 | 6.80 |
| `3d-morph` | **6.02** | 11.18 | 2.71 | 3.99 |
| `3d-raytrace` | **12.44** | 11.53 | 4.19 | 7.61 |
| `access-binary-trees` | **1.25** | 7.27 | 1.41 | 5.12 |
| `access-fannkuch` | **3.28** | 25.78 | 3.80 | 4.83 |
| `access-nbody` | **1.86** | 11.77 | 1.40 | 5.11 |
| `access-nsieve` | **2.52** | 13.47 | 1.65 | 5.46 |
| `bitops-3bit-bits-in-byte` | **0.75** | 6.41 | 0.52 | 0.75 |
| `bitops-bits-in-byte` | **1.25** | 12.49 | 0.94 | 1.20 |
| `bitops-bitwise-and` | **2.98** | 7.10 | 1.01 | 1.25 |
| `bitops-nsieve-bits` | **3.90** | 11.02 | 2.38 | 4.10 |
| `controlflow-recursive` | **0.77** | 4.74 | 1.01 | 1.08 |
| `crypto-aes` | **6.08** | 10.54 | 3.45 | 7.05 |
| `crypto-md5` | **2.58** | 5.34 | 1.82 | 1.76 |
| `crypto-sha1` | **1.64** | 5.12 | 1.97 | 2.05 |
| `date-format-tofte` | **7.55** | 18.36 | 4.31 | 7.09 |
| `date-format-xparb` | **7.15** | 11.92 | 3.63 | 6.43 |
| `math-cordic` | **1.20** | 14.40 | 1.61 | 5.46 |
| `math-partial-sums` | **6.10** | 7.86 | 2.30 | 9.10 |
| `math-spectral-norm` | **0.77** | 6.35 | 0.74 | 1.09 |
| `regexp-dna` | **4.24** | 59.60 | 6.17 | 3.00 |
| `string-base64` | **4.44** | 9.80 | 2.58 | 6.44 |
| `string-fasta` | **5.64** | 14.95 | 3.02 | 7.45 |
| `string-tagcloud` | **13.15** | 17.76 | 6.63 | 8.13 |
| `string-unpack-code` | **11.99** | 30.27 | 16.13 | 12.46 |
| `string-validate-input` | **4.94** | 7.99 | 3.30 | 7.67 |
| **Total** | **125.0 ms** | **355.7 ms** | **81.9 ms** | **132.5 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.19** | 26.43 | 2.67 | 0.58 | **2.23×** | 2.05× |
| `CD` | **70.49** | 1,414.40 | 99.41 | 44.39 | **1.41×** | 1.59× |
| `DeltaBlue` | **38.17** | 369.11 | 55.31 | 13.86 | **1.45×** | 2.75× |
| `Havlak` | **125.47** | 2,019.89 | 126.12 | 57.19 | **1.01×** | 2.19× |
| `Json` | **5.80** | 137.65 | 10.84 | 5.23 | **1.87×** | **1.11×** |
| `List` | **2.68** | 45.73 | 4.09 | 1.99 | **1.53×** | 1.35× |
| `Mandelbrot` | **28.33** | 421.05 | 27.47 | 27.38 | 0.97× | **1.03×** |
| `NBody` | **9.86** | 253.74 | 10.75 | 5.74 | **1.09×** | 1.72× |
| `Permute` | **3.48** | 53.27 | 3.79 | 1.80 | **1.09×** | 1.93× |
| `Queens` | **1.84** | 30.40 | 2.51 | 1.14 | **1.36×** | 1.61× |
| `Richards` | **22.83** | 516.37 | 36.81 | 13.64 | **1.61×** | 1.67× |
| `Sieve` | **2.20** | 26.30 | 2.66 | 1.62 | **1.21×** | 1.36× |
| `Storage` | **2.91** | 69.76 | 5.95 | 2.18 | **2.05×** | 1.33× |
| `Towers` | **4.05** | 74.68 | 5.89 | 2.62 | **1.45×** | 1.55× |
| **Geomean** | **8.24 ms** | **146.74 ms** | **11.59 ms** | **5.13 ms** | **1.41×** | **1.61×** |

### Where V8 and SpiderMonkey are still faster

- **String- and parser-heavy apps (`PdfJS`, `Typescript`, `CodeLoad`)**: Large JavaScript frontends and PDF lexers spend more time in dynamic object/dictionary updates and string flattening than SpiderMonkey or V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Small arrays currently take two allocations instead of compact inline storage, and garbage collection is incremental on a single thread rather than concurrent.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey warms hot paths quickly from cached inline-cache recipes (`81.9 ms` vs `125.0 ms` on LexJS / `132.5 ms` on V8).
- **Tight numeric & emulator loops (`Gameboy`, `zlib`, `Mandreel`)**: Deeper register allocation and loop optimization give V8 and SpiderMonkey a `2×–3×` edge on very large generated kernels.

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
2. **Two-tier native code generation.** Code starts in the interpreter to warm inline caches, moves quickly to a fast baseline `x86-64` compiler, and promotes hot functions and loops into an optimizing compiler with multi-level inlining, object escape elimination, bounds-check removal, and wide register allocation (`10` general-purpose + `14` floating-point registers). If a runtime assumption changes, execution safely falls back to the interpreter without losing state.
3. **Dedicated regular-expression compiler.** Common patterns compile directly to native `x86-64` code with AVX2 multi-literal scanning and inline match-object allocation, backed by a linear-time matcher and backtracking fallback for features like backreferences and lookarounds.
4. **Compact memory & single incremental GC.** Values fit in 8 bytes (including short strings up to 6 bytes inline with zero allocation). Objects live inside a 4 GB virtual address cage with 32-bit offsets and a single non-copying generational garbage collector (fast hole-ring bump allocation, card-table write barriers, and incremental major collection with native `x86-64` marking and sweeping).

## Codebase & binary size

| Engine | Core source LOC | Files | CLI binary (stripped) |
|---|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **77,518** | **12** | **3.5 MB** |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB |

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 252 | 64-bit boxed values and 0–6 byte inline strings |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking regular-expression engine |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 673 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 717 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 792 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,281 | Native `x86-64` GC marking, card scanning, sweeping, and fast allocation refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 2,652 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 6,587 | 4 GB heap cage, non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,554 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,365 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 17,678 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 28,434 | Optimizing compiler: inlining, escape elimination, register allocation, and codegen |
| **Core total** | **77,518** | **12 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 156 lines) |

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
