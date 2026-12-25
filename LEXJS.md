# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.3 MB** executable (**~74,500 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It matches **Node.js / V8** on **SunSpider 1.0.2** (**17/26** individual wins), beats **Firefox 140's SpiderMonkey** on **AreWeFastYet** (**12 of 14** tests), and runs **8.1× faster than QuickJS** on **Octane 2.0**.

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
  - **SunSpider 1.0.2 (26/26):** **134.5 ms** total — essentially tied with **V8 JIT** (`133.0 ms`, `1.01×`, winning **17/26** tests) and **2.75× faster than QuickJS** (`370.0 ms`).
  - **AreWeFastYet (14/14):** **8.60 ms** geomean — **1.38× faster than SpiderMonkey 140** (`11.82 ms`, winning **12/14** tests), **17.3× faster than QuickJS** (`149.11 ms`), and **1.63×** behind V8 JIT (`5.27 ms`).
  - **Octane 2.0 (17/17):** **37,811** geomean — **8.06× faster than QuickJS** (`4,689`, **17/17** wins), **75.7% of SpiderMonkey 140** (`49,967`, winning **5/17** including `DeltaBlue` **2.74×** and `Richards` **2.03×**), and **39.7% of V8 JIT** (`95,167`, peaking at **70%** on `Richards` and **67%** on `NavierStokes`).
- **Tiny footprint.** The engine is **74,542 lines** across 12 pure-Lexell files and compiles to a standalone **3.3 MB** stripped executable — roughly **16×–18× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **18×–26× fewer lines** than V8 (`1.33M–1.94M`), **10× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **44× smaller** than Node.js (`146 MB`).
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
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **37,811** | 4,689 | 49,967 | 95,167 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **134.5 ms** | 370.0 ms | 84.4 ms | 133.0 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.60 ms** | 149.11 ms | 11.82 ms | 5.27 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **44,473** | 1,844 | 21,901 | 63,282 | **2.03×** | **70%** |
| `DeltaBlue` | **53,523** | 1,572 | 19,505 | 147,040 | **2.74×** | 36% |
| `Crypto` | **38,102** | 1,768 | 32,804 | 64,266 | **1.16×** | **59%** |
| `RayTrace` | **70,669** | 3,166 | 44,577 | 169,901 | **1.59×** | 42% |
| `EarleyBoyer` | **52,118** | 4,253 | 60,858 | 125,266 | 0.86× | 42% |
| `RegExp` | **5,840** | 673 | 13,493 | 15,380 | 0.43× | 38% |
| `Splay` | **20,405** | 6,391 | 32,857 | 58,005 | 0.62× | 35% |
| `SplayLatency` | **40,418** | 16,570 | 62,603 | 148,002 | 0.65× | 27% |
| `NavierStokes` | **40,688** | 3,282 | 35,509 | 60,871 | **1.15×** | **67%** |
| `PdfJS` | **23,964** | 8,261 | 76,719 | 94,513 | 0.31× | 25% |
| `Mandreel` | **31,539** | 1,579 | 37,260 | 86,573 | 0.85× | 36% |
| `MandreelLatency` | **64,743** | 11,128 | 103,858 | 138,478 | 0.62× | 47% |
| `Gameboy` | **42,725** | 11,530 | 120,205 | 167,743 | 0.36× | 25% |
| `CodeLoad` | **37,192** | 25,584 | 70,103 | 63,860 | 0.53× | **58%** |
| `Box2D` | **52,593** | 6,367 | 77,146 | 179,825 | 0.68× | 29% |
| `zlib` | **53,246** | 2,688 | 112,612 | 140,584 | 0.47× | 38% |
| `Typescript` | **46,298** | 21,615 | 92,664 | 137,250 | 0.50× | 34% |
| **Geomean** | **37,811** | **4,689** | **49,967** | **95,167** | **0.76×** | **40%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.95** | 13.65 | 3.71 | 6.88 |
| `3d-morph` | **6.29** | 11.50 | 2.77 | 7.31 |
| `3d-raytrace` | **12.80** | 11.57 | 4.28 | 7.56 |
| `access-binary-trees` | **1.35** | 7.28 | 1.42 | 1.92 |
| `access-fannkuch` | **3.48** | 26.68 | 3.80 | 4.98 |
| `access-nbody` | **1.90** | 12.20 | 1.37 | 5.14 |
| `access-nsieve` | **2.85** | 13.67 | 1.77 | 6.56 |
| `bitops-3bit-bits-in-byte` | **0.70** | 6.62 | 0.52 | 0.77 |
| `bitops-bits-in-byte` | **1.10** | 11.73 | 1.00 | 1.21 |
| `bitops-bitwise-and` | **4.04** | 6.99 | 1.04 | 1.25 |
| `bitops-nsieve-bits` | **4.06** | 10.87 | 2.45 | 5.71 |
| `controlflow-recursive` | **0.78** | 4.84 | 1.03 | 1.12 |
| `crypto-aes` | **6.79** | 11.50 | 3.62 | 6.88 |
| `crypto-md5` | **2.68** | 5.72 | 1.89 | 1.77 |
| `crypto-sha1` | **1.90** | 5.55 | 1.97 | 2.11 |
| `date-format-tofte` | **8.43** | 18.97 | 4.40 | 7.27 |
| `date-format-xparb` | **7.34** | 12.51 | 3.76 | 6.41 |
| `math-cordic` | **1.21** | 14.87 | 1.66 | 5.41 |
| `math-partial-sums` | **6.19** | 8.25 | 2.46 | 5.82 |
| `math-spectral-norm` | **0.75** | 6.50 | 0.87 | 1.04 |
| `regexp-dna` | **4.83** | 64.31 | 6.42 | 3.10 |
| `string-base64` | **5.80** | 10.43 | 2.65 | 6.48 |
| `string-fasta` | **6.75** | 15.36 | 3.10 | 7.66 |
| `string-tagcloud` | **14.60** | 18.33 | 6.65 | 8.48 |
| `string-unpack-code` | **12.21** | 31.30 | 16.25 | 12.42 |
| `string-validate-input` | **4.74** | 8.84 | 3.49 | 7.75 |
| **Total** | **134.5 ms** | **370.0 ms** | **84.4 ms** | **133.0 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.25** | 27.51 | 2.81 | 0.60 | **2.25×** | 2.10× |
| `CD` | **73.60** | 1,407.46 | 98.92 | 44.03 | **1.34×** | 1.67× |
| `DeltaBlue` | **41.89** | 369.49 | 52.59 | 14.40 | **1.26×** | 2.91× |
| `Havlak` | **140.55** | 2,055.14 | 128.46 | 58.29 | 0.91× | 2.41× |
| `Json` | **5.65** | 138.34 | 11.20 | 5.30 | **1.98×** | **1.07×** |
| `List` | **2.80** | 46.24 | 4.11 | 2.49 | **1.47×** | **1.12×** |
| `Mandelbrot` | **29.55** | 430.00 | 28.17 | 27.42 | 0.95× | **1.08×** |
| `NBody` | **10.36** | 252.30 | 10.80 | 5.97 | **1.04×** | 1.73× |
| `Permute` | **3.51** | 50.76 | 4.02 | 1.81 | **1.15×** | 1.94× |
| `Queens` | **1.92** | 30.63 | 2.64 | 1.17 | **1.38×** | 1.64× |
| `Richards` | **24.01** | 512.19 | 36.85 | 13.47 | **1.53×** | 1.78× |
| `Sieve` | **2.18** | 31.97 | 2.82 | 1.61 | **1.29×** | 1.35× |
| `Storage` | **3.11** | 69.95 | 5.81 | 2.16 | **1.87×** | 1.44× |
| `Towers` | **4.19** | 73.96 | 6.18 | 2.73 | **1.48×** | 1.53× |
| **Geomean** | **8.60 ms** | **149.11 ms** | **11.82 ms** | **5.27 ms** | **1.38×** | **1.63×** |

### Where V8 and SpiderMonkey are still faster

- **String-heavy apps (`PdfJS`)**: Heavy string concatenation, slicing, and flattening leave room for faster in-place and zero-copy strings.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Small arrays currently take two allocations instead of compact inline storage, and garbage collection is incremental on a single thread rather than concurrent.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very smoothly from cached inline-cache recipes (`84.4 ms` vs `134.5 ms` on LexJS / `133.0 ms` on V8).
- **Complex regular expressions (`RegExp`)**: Both V8 and SpiderMonkey use full backtracking regex compilers (`13.5K–15.4K` on Octane `RegExp` vs `5.8K` on LexJS).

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
| **LexJS** (`lexjs/*.lxl`) | **74,542** | **12** | **3.3 MB** |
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
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 1,388 | Native `x86-64` regular-expression compiler |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 6,308 | 4 GB heap cage, non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,554 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,476 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 17,128 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 27,440 | Optimizing compiler: inlining, escape elimination, register allocation, and codegen |
| **Core total** | **74,542** | **12 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 156 lines) |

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
