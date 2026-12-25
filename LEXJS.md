# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.3 MB** executable (**~74,300 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Node.js / V8** on **SunSpider 1.0.2**, beats **Firefox 140's SpiderMonkey** on **AreWeFastYet** (**13 of 14** tests), and runs **8× faster than QuickJS** on **Octane 2.0**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against QuickJS, V8 --jitless, SpiderMonkey 140, and V8 JIT across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size and CLI binary size compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

## Highlights

- **Competitive with major browser engines.** On a single Linux x86-64 machine:
  - **SunSpider 1.0.2 (26/26):** **130.9 ms** total — faster than **V8 JIT** (`135.6 ms`, **18/26** wins), **2.8× faster than QuickJS** (`368.0 ms`), and **2.0× faster than V8 `--jitless`** (`267.9 ms`).
  - **AreWeFastYet (14/14):** **8.24 ms** geomean — **1.43× faster than SpiderMonkey 140** (`11.76 ms`, **13/14** wins), **18.2× faster than QuickJS** (`150.28 ms`), **11.4× faster than V8 `--jitless`** (`93.97 ms`), and **1.59×** behind V8 JIT (`5.17 ms`).
  - **Octane 2.0 (17/17):** **37,234** geomean — **8.0× faster than QuickJS** (`4,631`, **17/17** wins), **5.2× faster than V8 `--jitless`** (`7,175`, **16/17** wins), **76% of SpiderMonkey 140** (`48,948`, winning **5/17** including `DeltaBlue` **2.55×** and `Richards` **2.00×**), and **39% of V8 JIT** (`96,246`, peaking at **68%** on `Richards` and **66%** on `NavierStokes`).
- **Tiny footprint.** The engine is **74,340 lines** across 12 pure-Lexell files and compiles to a standalone **3.3 MB** stripped executable — roughly **10× smaller** than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), **44× smaller** than Node.js (`146 MB`), and **18×–26× fewer lines of code** than V8.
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

All results below were measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` on **25 December 2026** via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized with `flock`, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.3 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **V8 `--jitless`** — Node.js `v26.14.0` without JIT
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | V8 `--jitless` | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **37,234** | 4,631 | 7,175 | 48,948 | 96,246 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **130.9 ms** | 368.0 ms | 267.9 ms | 81.7 ms | 135.6 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.24 ms** | 150.28 ms | 93.97 ms | 11.76 ms | 5.17 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | V8 `--jitless` | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Richards` | **44,060** | 1,816 | 2,686 | 22,036 | 64,829 | **2.00×** | **68%** |
| `DeltaBlue` | **53,384** | 1,486 | 2,622 | 20,913 | 145,995 | **2.55×** | 37% |
| `Crypto` | **38,187** | 1,728 | 1,893 | 32,511 | 64,528 | **1.17×** | **59%** |
| `RayTrace` | **70,743** | 3,253 | 6,647 | 43,955 | 171,603 | **1.61×** | 41% |
| `EarleyBoyer` | **52,548** | 4,119 | 10,177 | 60,610 | 130,490 | 0.87× | 40% |
| `RegExp` | **5,845** | 604 | 3,917 | 13,105 | 15,562 | 0.45× | 38% |
| `Splay` | **20,544** | 6,399 | 11,678 | 31,513 | 58,885 | 0.65× | 35% |
| `SplayLatency` | **40,169** | 16,497 | 21,730 | 60,169 | 151,354 | 0.67× | 27% |
| `NavierStokes` | **40,176** | 3,376 | 2,811 | 33,984 | 60,487 | **1.18×** | **66%** |
| `PdfJS` | **23,501** | 8,399 | 13,749 | 74,183 | 99,639 | 0.32× | 24% |
| `Mandreel` | **29,909** | 1,472 | 1,708 | 36,268 | 84,993 | 0.82× | 35% |
| `MandreelLatency` | **60,795** | 11,356 | 11,382 | 97,749 | 138,478 | 0.62× | 44% |
| `Gameboy` | **41,440** | 11,420 | 12,518 | 113,040 | 168,848 | 0.37× | 25% |
| `CodeLoad` | **36,868** | 25,611 | 63,630 | 68,369 | 63,819 | 0.54× | **58%** |
| `Box2D` | **50,474** | 6,373 | 7,122 | 71,897 | 184,715 | 0.70× | 27% |
| `zlib` | **52,695** | 2,686 | 3,041 | 110,256 | 140,584 | 0.48× | 37% |
| `Typescript` | **45,215** | 21,957 | 30,475 | 97,855 | 138,593 | 0.46× | 33% |
| **Geomean** | **37,234** | **4,631** | **7,175** | **48,948** | **96,246** | **0.76×** | **39%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | V8 `--jitless` | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|---:|
| `3d-cube` | **10.37** | 13.24 | 16.21 | 3.25 | 6.88 |
| `3d-morph` | **6.46** | 11.40 | 15.05 | 2.70 | 7.28 |
| `3d-raytrace` | **12.24** | 11.44 | 13.31 | 4.23 | 7.69 |
| `access-binary-trees` | **1.19** | 7.33 | 4.75 | 1.39 | 5.12 |
| `access-fannkuch` | **3.50** | 27.09 | 27.91 | 3.83 | 4.82 |
| `access-nbody` | **2.11** | 12.46 | 14.42 | 1.39 | 5.19 |
| `access-nsieve` | **2.74** | 14.24 | 8.18 | 1.70 | 5.53 |
| `bitops-3bit-bits-in-byte` | **0.69** | 6.40 | 5.38 | 0.52 | 0.73 |
| `bitops-bits-in-byte` | **1.17** | 11.53 | 10.58 | 0.97 | 1.23 |
| `bitops-bitwise-and` | **3.22** | 7.28 | 11.42 | 1.01 | 1.21 |
| `bitops-nsieve-bits` | **4.30** | 11.18 | 16.18 | 2.39 | 4.34 |
| `controlflow-recursive` | **0.77** | 4.96 | 4.89 | 1.01 | 1.12 |
| `crypto-aes` | **6.21** | 11.27 | 14.36 | 3.54 | 6.92 |
| `crypto-md5` | **2.62** | 5.55 | 5.12 | 1.79 | 1.77 |
| `crypto-sha1` | **1.71** | 5.09 | 5.00 | 1.96 | 2.01 |
| `date-format-tofte` | **7.91** | 19.48 | 8.51 | 4.37 | 7.18 |
| `date-format-xparb` | **7.15** | 12.37 | 4.78 | 3.63 | 6.37 |
| `math-cordic` | **1.24** | 14.95 | 13.89 | 1.62 | 5.34 |
| `math-partial-sums` | **5.89** | 7.67 | 9.90 | 2.29 | 8.99 |
| `math-spectral-norm` | **0.75** | 6.38 | 6.97 | 0.74 | 1.06 |
| `regexp-dna` | **5.56** | 62.80 | 5.10 | 6.09 | 3.17 |
| `string-base64` | **6.02** | 10.17 | 5.87 | 2.57 | 6.45 |
| `string-fasta` | **6.74** | 15.27 | 8.98 | 2.99 | 7.35 |
| `string-tagcloud` | **13.87** | 18.69 | 12.15 | 6.28 | 8.16 |
| `string-unpack-code` | **11.77** | 31.65 | 12.21 | 16.08 | 12.05 |
| `string-validate-input` | **4.72** | 8.13 | 6.80 | 3.38 | 7.62 |
| **Total** | **130.9 ms** | **368.0 ms** | **267.9 ms** | **81.7 ms** | **135.6 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | V8 `--jitless` | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.19** | 26.21 | 21.48 | 2.67 | 0.58 | **2.24×** | 2.07× |
| `CD` | **71.09** | 1,400.13 | 867.29 | 98.60 | 44.93 | **1.39×** | 1.58× |
| `DeltaBlue` | **38.32** | 372.66 | 210.36 | 57.64 | 14.19 | **1.50×** | 2.70× |
| `Havlak` | **126.13** | 2,050.79 | 914.92 | 130.06 | 58.89 | **1.03×** | 2.14× |
| `Json` | **5.44** | 137.67 | 73.40 | 10.90 | 5.16 | **2.00×** | **1.05×** |
| `List` | **2.71** | 49.19 | 28.92 | 4.10 | 1.93 | **1.51×** | 1.40× |
| `Mandelbrot` | **28.36** | 445.71 | 328.36 | 28.33 | 28.22 | **1.00×** | **1.00×** |
| `NBody` | **9.91** | 278.92 | 275.78 | 10.82 | 5.78 | **1.09×** | 1.71× |
| `Permute` | **3.38** | 52.92 | 40.21 | 3.86 | 1.81 | **1.14×** | 1.87× |
| `Queens` | **1.89** | 28.46 | 21.62 | 2.66 | 1.12 | **1.41×** | 1.69× |
| `Richards` | **24.19** | 516.52 | 320.97 | 38.50 | 13.52 | **1.59×** | 1.79× |
| `Sieve` | **2.19** | 31.23 | 21.48 | 2.67 | 1.72 | **1.22×** | 1.28× |
| `Storage` | **2.88** | 69.30 | 20.44 | 5.81 | 2.25 | **2.02×** | 1.28× |
| `Towers` | **4.02** | 75.41 | 49.59 | 5.87 | 2.65 | **1.46×** | 1.52× |
| **Geomean** | **8.24 ms** | **150.28 ms** | **93.97 ms** | **11.76 ms** | **5.17 ms** | **1.43×** | **1.59×** |

### Where V8 and SpiderMonkey are still faster

- **String-heavy apps (`PdfJS`)**: Heavy string concatenation, slicing, and flattening leave room for faster in-place and zero-copy strings.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Small arrays currently take two allocations instead of compact inline storage, and garbage collection is incremental on a single thread rather than concurrent.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very smoothly from cached inline-cache recipes (`81.7 ms` vs `130.9 ms` on LexJS / `135.6 ms` on V8).
- **Complex regular expressions (`RegExp`)**: Both V8 and SpiderMonkey use full backtracking regex compilers (`13.1K–15.6K` on Octane `RegExp` vs `5.8K` on LexJS).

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
3. **Dedicated regular-expression compiler.** Common patterns compile directly to native `x86-64` code with SIMD scanning, backed by a linear-time matcher and backtracking fallback for features like backreferences and lookarounds.
4. **Compact memory & single incremental GC.** Values fit in 8 bytes (including short strings up to 6 bytes inline with zero allocation). Objects live inside a 4 GB virtual address cage with 32-bit offsets and a single non-copying generational garbage collector (fast hole-ring bump allocation, card-table write barriers, and incremental major collection with native `x86-64` marking and sweeping).

## Codebase & binary size

| Engine | Core source LOC | Files | CLI binary (stripped) |
|---|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **74,340** | **12** | **3.3 MB** |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB |
| **SpiderMonkey 140** (`js140`) | — *(not cloned locally)* | — | 35 MB *(+ 36 MB `libmozjs-140.so`)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB |

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 252 | 64-bit boxed values and 0–6 byte inline strings |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking regular-expression engine |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 612 | Bytecode instructions, feedback tracking, and inline caches |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 717 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 792 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,281 | Native `x86-64` GC marking, card scanning, sweeping, and fast allocation refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 1,388 | Native `x86-64` regular-expression compiler |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 6,308 | 4 GB heap cage, non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,554 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,492 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 17,037 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 27,374 | Optimizing compiler: inlining, escape elimination, register allocation, and codegen |
| **Core total** | **74,340** | **12 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 156 lines) |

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
python3 lexweb/benchmarks/run_js_bench.py --suite sunspider --engines lexjs quickjs v8-jitless spidermonkey v8-jit
python3 lexweb/benchmarks/run_js_bench.py --suite awfy --engines lexjs quickjs v8-jitless spidermonkey v8-jit
python3 lexweb/benchmarks/run_js_bench.py --suite octane --engines lexjs quickjs v8-jitless spidermonkey v8-jit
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
