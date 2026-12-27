# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.8 MB** executable (**~85,700 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**54,389 vs 51,899**, **+2,490 pts**) and **AreWeFastYet** (**8.30 ms vs 11.65 ms**, **1.40× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**117.8 ms vs 135.1 ms**, **17.3 ms faster**), and runs **11.7× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **54,389** geomean — **1.05× faster than SpiderMonkey 140** (`51,899`, winning **9/17** benchmarks including `DeltaBlue` **2.64×**, `Richards` **2.04×**, `RayTrace` **1.80×**, `NavierStokes` **1.37×**, `SplayLatency` **1.29×**, `Mandreel` **1.24×**, `Crypto` **1.17×**, `Box2D` **1.06×**, and `RegExp` **1.03×**), **11.7× faster than QuickJS** (`4,649`, **17/17** wins), and **56% of V8 JIT** (`97,031`, reaching **93%** on `RegExp`, **91%** on `NavierStokes`, **86%** on `CodeLoad`, **72%** on `Richards`, **62%** on `zlib`, and **60%** on `Crypto`).
  - **SunSpider 1.0.2 (26/26):** **117.8 ms** total — **17.3 ms faster than V8 JIT** (`135.1 ms`, winning **17/26** tests) and **3.00× faster than QuickJS** (`353.9 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.30 ms** geomean — **1.40× faster than SpiderMonkey 140** (`11.65 ms`, winning **11/14** tests), **17.8× faster than QuickJS** (`147.92 ms`), and **1.62×** behind V8 JIT (`5.13 ms`, within **3%** on `Mandelbrot` and **6%** on `Json`).
- **Tiny footprint.** The core engine is **85,727 lines** across 13 pure-Lexell files and compiles to a standalone **3.8 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **9× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **38× smaller** than Node.js (`146 MB`).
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
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **54,389** | 4,649 | 51,899 | 97,031 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **117.8 ms** | 353.9 ms | 81.2 ms | 135.1 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.30 ms** | 147.92 ms | 11.65 ms | 5.13 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **46,104** | 1,837 | 22,614 | 64,320 | **2.04×** | **72%** |
| `DeltaBlue` | **56,266** | 1,551 | 21,336 | 151,681 | **2.64×** | 37% |
| `Crypto` | **39,475** | 1,822 | 33,675 | 65,346 | **1.17×** | **60%** |
| `RayTrace` | **84,581** | 3,243 | 47,063 | 176,635 | **1.80×** | 48% |
| `EarleyBoyer` | **55,036** | 4,283 | 66,139 | 130,582 | 0.83× | 42% |
| `RegExp` | **14,532** | 625 | 14,064 | 15,653 | **1.03×** | **93%** |
| `Splay` | **34,917** | 6,456 | 34,976 | 61,909 | 1.00× | 56% |
| `SplayLatency` | **83,624** | 16,855 | 64,841 | 155,920 | **1.29×** | 54% |
| `NavierStokes` | **49,368** | 3,011 | 35,918 | 54,260 | **1.37×** | **91%** |
| `PdfJS` | **40,738** | 8,322 | 80,757 | 101,652 | 0.50× | 40% |
| `Mandreel` | **46,941** | 1,420 | 37,880 | 86,745 | **1.24×** | 54% |
| `MandreelLatency` | **81,725** | 11,730 | 103,858 | 142,434 | 0.79× | 57% |
| `Gameboy` | **87,973** | 11,460 | 121,730 | 170,025 | 0.72× | 52% |
| `CodeLoad` | **54,994** | 25,729 | 73,221 | 63,756 | 0.75× | **86%** |
| `Box2D` | **82,331** | 6,269 | 77,534 | 184,888 | **1.06×** | 45% |
| `zlib` | **88,281** | 2,677 | 114,899 | 142,286 | 0.77× | **62%** |
| `Typescript` | **58,116** | 21,829 | 98,384 | 138,744 | 0.59× | 42% |
| **Geomean** | **54,389** | **4,649** | **51,899** | **97,031** | **1.05×** | **56%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.92** | 12.84 | 3.26 | 6.95 |
| `3d-morph` | **4.66** | 11.11 | 2.72 | 7.27 |
| `3d-raytrace` | **12.44** | 10.85 | 4.12 | 7.62 |
| `access-binary-trees` | **1.19** | 6.90 | 1.39 | 5.08 |
| `access-fannkuch` | **2.81** | 25.70 | 3.77 | 4.82 |
| `access-nbody` | **1.81** | 11.74 | 1.37 | 5.11 |
| `access-nsieve` | **1.83** | 13.77 | 1.78 | 5.43 |
| `bitops-3bit-bits-in-byte` | **0.73** | 6.21 | 0.51 | 0.74 |
| `bitops-bits-in-byte` | **1.18** | 11.88 | 0.94 | 1.16 |
| `bitops-bitwise-and` | **1.21** | 6.79 | 1.01 | 1.20 |
| `bitops-nsieve-bits` | **3.50** | 10.18 | 2.38 | 4.12 |
| `controlflow-recursive` | **0.79** | 4.91 | 1.00 | 1.10 |
| `crypto-aes` | **6.18** | 10.69 | 3.80 | 6.82 |
| `crypto-md5` | **2.70** | 5.38 | 1.80 | 1.71 |
| `crypto-sha1` | **1.63** | 5.35 | 1.96 | 2.07 |
| `date-format-tofte` | **7.82** | 18.76 | 4.22 | 7.05 |
| `date-format-xparb` | **8.29** | 11.94 | 3.66 | 6.43 |
| `math-cordic` | **1.12** | 14.31 | 1.62 | 5.30 |
| `math-partial-sums` | **4.55** | 7.76 | 2.31 | 8.78 |
| `math-spectral-norm` | **0.78** | 5.96 | 0.75 | 1.01 |
| `regexp-dna` | **3.62** | 60.55 | 6.09 | 3.44 |
| `string-base64` | **4.14** | 10.10 | 2.58 | 6.41 |
| `string-fasta` | **5.95** | 14.64 | 2.96 | 7.43 |
| `string-tagcloud` | **11.15** | 17.72 | 6.36 | 8.13 |
| `string-unpack-code` | **11.86** | 29.90 | 15.42 | 12.25 |
| `string-validate-input` | **4.93** | 7.95 | 3.42 | 7.66 |
| **Total** | **117.8 ms** | **353.9 ms** | **81.2 ms** | **135.1 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.15** | 25.88 | 2.72 | 0.60 | **2.37×** | 1.91× |
| `CD` | **72.45** | 1,434.75 | 98.40 | 44.44 | **1.36×** | 1.63× |
| `DeltaBlue` | **36.20** | 375.97 | 54.99 | 14.63 | **1.52×** | 2.47× |
| `Havlak` | **127.17** | 2,050.09 | 126.46 | 58.62 | 0.99× | 2.17× |
| `Json` | **5.37** | 140.36 | 10.99 | 5.06 | **2.05×** | 1.06× |
| `List` | **2.51** | 47.24 | 4.06 | 1.97 | **1.62×** | 1.28× |
| `Mandelbrot` | **28.28** | 440.53 | 27.47 | 27.46 | 0.97× | **1.03×** |
| `NBody` | **9.70** | 278.38 | 10.86 | 5.86 | **1.12×** | 1.66× |
| `Permute` | **3.88** | 52.94 | 3.80 | 1.79 | 0.98× | 2.17× |
| `Queens` | **2.10** | 29.36 | 2.51 | 1.12 | **1.20×** | 1.88× |
| `Richards` | **23.09** | 494.34 | 37.98 | 13.25 | **1.64×** | 1.74× |
| `Sieve` | **2.12** | 24.63 | 2.78 | 1.61 | **1.31×** | 1.31× |
| `Storage` | **3.48** | 69.80 | 5.74 | 2.15 | **1.65×** | 1.62× |
| `Towers` | **3.73** | 78.09 | 5.88 | 2.62 | **1.58×** | 1.42× |
| **Geomean** | **8.30 ms** | **147.92 ms** | **11.65 ms** | **5.13 ms** | **1.40×** | **1.62×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`81.2 ms` vs `117.8 ms` on LexJS / `135.1 ms` on V8).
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
| **LexJS** (`lexjs/*.lxl`) | **85,727** | **13** | **3.8 MB** |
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
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 848 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,613 | Native `x86-64` GC prefetch-pipelined marking, card scanning, sweeping, and fast refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,270 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,591 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,237 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,264 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 32,035 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **85,727** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
