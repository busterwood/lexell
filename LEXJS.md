# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.8 MB** executable (**~86,400 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**60,181 vs 51,879**, **+8,302 pts**) and **AreWeFastYet** (**8.58 ms vs 11.64 ms**, **1.36× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**120.1 ms vs 132.3 ms**, **1.10× faster**), and runs **13.0× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **60,181** geomean — **1.16× faster than SpiderMonkey 140** (`51,879`, winning **10/17** benchmarks including `DeltaBlue` **2.87×**, `RayTrace` **2.83×**, `Richards` **1.95×**, `Crypto` **1.51×**, `NavierStokes` **1.37×**, `Mandreel` **1.35×**, `MandreelLatency` **1.31×**, `Box2D` **1.26×**, `SplayLatency` **1.23×**, and `RegExp` **1.08×**), **13.0× faster than QuickJS** (`4,638`, **17/17** wins), and **62% of V8 JIT** (`96,949`, **beating V8 JIT on `MandreelLatency` at 103%**, and reaching **98%** on `RegExp`, **86%** on `CodeLoad`, **81%** on `NavierStokes`, **79%** on `Crypto`, **78%** on `RayTrace`, **68%** on `Richards`, and **65%** on `zlib`).
  - **SunSpider 1.0.2 (26/26):** **120.1 ms** total — **1.10× faster than V8 JIT** (`132.3 ms`, winning **19/26** tests) and **2.94× faster than QuickJS** (`352.6 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.58 ms** geomean — **1.36× faster than SpiderMonkey 140** (`11.64 ms`, winning **12/14** tests), **17.3× faster than QuickJS** (`148.23 ms`), and **1.68×** behind V8 JIT (`5.11 ms`, within **9%** on `Json`).
- **Tiny footprint.** The core engine is **86,418 lines** across 13 pure-Lexell files and compiles to a standalone **3.8 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **15×–22× fewer lines** than V8 (`1.33M–1.94M`), **9× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **38× smaller** than Node.js (`146 MB`).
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

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.8 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **60,181** | 4,638 | 51,879 | 96,949 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **120.1 ms** | 352.6 ms | 82.0 ms | 132.3 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.58 ms** | 148.23 ms | 11.64 ms | 5.11 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **44,096** | 1,850 | 22,618 | 64,518 | **1.95×** | **68%** |
| `DeltaBlue` | **60,934** | 1,574 | 21,197 | 150,921 | **2.87×** | 40% |
| `Crypto` | **50,999** | 1,785 | 33,705 | 64,753 | **1.51×** | **79%** |
| `RayTrace` | **133,272** | 3,202 | 47,090 | 171,455 | **2.83×** | **78%** |
| `EarleyBoyer` | **58,233** | 4,287 | 66,115 | 133,662 | 0.88× | 44% |
| `RegExp` | **15,122** | 625 | 13,938 | 15,471 | **1.08×** | **98%** |
| `Splay` | **32,841** | 6,397 | 35,106 | 62,357 | 0.94× | 53% |
| `SplayLatency` | **80,432** | 16,790 | 65,133 | 157,988 | **1.23×** | 51% |
| `NavierStokes` | **49,269** | 3,049 | 35,913 | 60,547 | **1.37×** | **81%** |
| `PdfJS` | **42,440** | 8,437 | 78,660 | 99,540 | 0.54× | 43% |
| `Mandreel` | **51,256** | 1,424 | 38,066 | 87,526 | **1.35×** | 59% |
| `MandreelLatency` | **138,478** | 11,103 | 106,068 | 134,735 | **1.31×** | **103%** |
| `Gameboy` | **93,424** | 11,778 | 121,970 | 168,848 | 0.77× | 55% |
| `CodeLoad` | **54,828** | 25,498 | 73,157 | 63,539 | 0.75× | **86%** |
| `Box2D` | **98,039** | 6,305 | 77,611 | 180,731 | **1.26×** | 54% |
| `zlib` | **92,728** | 2,642 | 115,158 | 141,758 | 0.81× | **65%** |
| `Typescript` | **60,688** | 21,814 | 97,931 | 137,250 | 0.62× | 44% |
| **Geomean** | **60,181** | **4,638** | **51,879** | **96,949** | **1.16×** | **62%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.80** | 13.64 | 3.24 | 6.83 |
| `3d-morph` | **5.46** | 11.38 | 2.69 | 7.26 |
| `3d-raytrace` | **12.90** | 11.16 | 4.76 | 7.68 |
| `access-binary-trees` | **1.17** | 6.93 | 1.45 | 2.02 |
| `access-fannkuch` | **3.22** | 25.78 | 3.90 | 4.95 |
| `access-nbody` | **1.63** | 11.66 | 1.48 | 5.13 |
| `access-nsieve` | **1.92** | 13.05 | 1.78 | 5.46 |
| `bitops-3bit-bits-in-byte` | **0.69** | 6.35 | 0.51 | 0.76 |
| `bitops-bits-in-byte` | **1.14** | 11.04 | 0.97 | 1.18 |
| `bitops-bitwise-and` | **1.01** | 7.00 | 1.01 | 1.22 |
| `bitops-nsieve-bits` | **4.04** | 10.70 | 2.36 | 4.22 |
| `controlflow-recursive` | **0.77** | 4.64 | 1.00 | 1.13 |
| `crypto-aes` | **6.23** | 10.48 | 3.39 | 6.96 |
| `crypto-md5` | **2.84** | 5.43 | 1.79 | 1.74 |
| `crypto-sha1` | **1.74** | 4.97 | 1.98 | 2.02 |
| `date-format-tofte` | **7.74** | 18.28 | 4.27 | 6.99 |
| `date-format-xparb` | **8.17** | 12.46 | 3.61 | 6.33 |
| `math-cordic` | **1.23** | 14.53 | 1.63 | 5.37 |
| `math-partial-sums` | **5.15** | 7.87 | 2.29 | 8.98 |
| `math-spectral-norm` | **0.81** | 6.30 | 0.74 | 1.03 |
| `regexp-dna` | **3.36** | 59.50 | 6.17 | 2.99 |
| `string-base64` | **4.04** | 9.74 | 2.63 | 6.38 |
| `string-fasta` | **6.08** | 14.81 | 3.09 | 7.53 |
| `string-tagcloud` | **11.61** | 17.55 | 6.45 | 8.12 |
| `string-unpack-code` | **11.51** | 29.68 | 15.55 | 12.41 |
| `string-validate-input` | **4.81** | 7.65 | 3.30 | 7.57 |
| **Total** | **120.1 ms** | **352.6 ms** | **82.0 ms** | **132.3 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.20** | 26.66 | 2.69 | 0.61 | **2.24×** | 1.97× |
| `CD` | **79.95** | 1,446.35 | 98.01 | 44.38 | **1.23×** | 1.80× |
| `DeltaBlue` | **34.25** | 373.10 | 53.94 | 14.91 | **1.57×** | 2.30× |
| `Havlak` | **135.88** | 2,029.62 | 125.55 | 57.28 | 0.92× | 2.37× |
| `Json` | **5.57** | 139.21 | 11.43 | 5.12 | **2.05×** | **1.09×** |
| `List` | **2.64** | 51.09 | 4.09 | 1.91 | **1.55×** | 1.38× |
| `Mandelbrot` | **32.35** | 434.58 | 27.47 | 27.42 | 0.85× | 1.18× |
| `NBody` | **10.55** | 262.12 | 10.75 | 5.74 | **1.02×** | 1.84× |
| `Permute` | **3.39** | 51.64 | 3.80 | 1.79 | **1.12×** | 1.89× |
| `Queens` | **2.47** | 29.67 | 2.49 | 1.12 | **1.01×** | 2.21× |
| `Richards` | **24.03** | 489.12 | 37.03 | 13.36 | **1.54×** | 1.80× |
| `Sieve` | **2.17** | 26.94 | 2.70 | 1.62 | **1.24×** | 1.34× |
| `Storage` | **3.09** | 70.06 | 5.76 | 2.12 | **1.86×** | 1.46× |
| `Towers` | **3.90** | 73.90 | 6.27 | 2.57 | **1.61×** | 1.52× |
| **Geomean** | **8.58 ms** | **148.23 ms** | **11.64 ms** | **5.11 ms** | **1.36×** | **1.68×** |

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
| **LexJS** (`lexjs/*.lxl`) | **86,418** | **13** | **3.8 MB** |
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
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 761 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 877 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,634 | Native `x86-64` GC prefetch-pipelined marking, card scanning, sweeping, and fast refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,353 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,625 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,774 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,480 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,804 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **86,418** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
