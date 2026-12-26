# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.7 MB** executable (**~84,500 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**48,219 vs 48,008**) and **AreWeFastYet** (**14 of 14** tests, **1.41× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**114.8 ms vs 132.9 ms**), and runs **11.0× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **48,219** geomean — **faster than SpiderMonkey 140** (`48,008`, winning `DeltaBlue` **2.61×**, `Richards` **1.99×**, `RayTrace` **1.82×**, `NavierStokes` **1.38×**, `Mandreel` **1.24×**, and `Crypto` **1.16×**), **10.95× faster than QuickJS** (`4,405`, **17/17** wins), and **50% of V8 JIT** (`96,426`, reaching **82%** on `RegExp` and `CodeLoad`, **78%** on `NavierStokes`, **67%** on `Richards`, and **59%** on `zlib`).
  - **SunSpider 1.0.2 (26/26):** **114.8 ms** total — **18.1 ms faster than V8 JIT** (`132.9 ms`, winning **18/26** tests) and **3.10× faster than QuickJS** (`355.8 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.60 ms** geomean — **1.41× faster than SpiderMonkey 140** (`12.13 ms`, winning **14/14** tests), **17.9× faster than QuickJS** (`153.90 ms`), and **1.62×** behind V8 JIT (`5.32 ms`, beating V8 on `Mandelbrot` and matching it on `Json`).
- **Tiny footprint.** The core engine is **84,516 lines** across 13 pure-Lexell files and compiles to a standalone **3.7 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **9.5× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **39× smaller** than Node.js (`146 MB`).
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
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **48,219** | 4,405 | 48,008 | 96,426 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **114.8 ms** | 355.8 ms | 81.5 ms | 132.9 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.60 ms** | 153.90 ms | 12.13 ms | 5.32 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **42,843** | 1,746 | 21,531 | 64,161 | **1.99×** | **67%** |
| `DeltaBlue` | **52,855** | 1,491 | 20,232 | 149,552 | **2.61×** | 35% |
| `Crypto` | **36,961** | 1,617 | 31,842 | 64,350 | **1.16×** | **57%** |
| `RayTrace` | **80,585** | 3,062 | 44,207 | 169,383 | **1.82×** | 48% |
| `EarleyBoyer` | **48,159** | 3,914 | 53,661 | 132,646 | 0.90× | 36% |
| `RegExp` | **12,728** | 618 | 13,118 | 15,531 | 0.97× | **82%** |
| `Splay` | **24,610** | 6,041 | 30,869 | 60,988 | 0.80× | 40% |
| `SplayLatency` | **54,550** | 15,664 | 56,730 | 155,213 | 0.96× | 35% |
| `NavierStokes` | **46,996** | 2,890 | 34,030 | 60,635 | **1.38×** | **78%** |
| `PdfJS` | **36,268** | 8,020 | 70,242 | 99,441 | 0.52× | 36% |
| `Mandreel` | **43,502** | 1,384 | 35,171 | 85,331 | **1.24×** | 51% |
| `MandreelLatency` | **75,533** | 10,652 | 90,640 | 138,478 | 0.83× | **55%** |
| `Gameboy` | **80,928** | 11,130 | 111,700 | 167,743 | 0.72× | 48% |
| `CodeLoad` | **51,883** | 24,751 | 70,730 | 63,395 | 0.73× | **82%** |
| `Box2D` | **75,365** | 6,048 | 77,226 | 182,902 | 0.98× | 41% |
| `zlib` | **83,097** | 2,585 | 114,468 | 141,234 | 0.73× | **59%** |
| `Typescript` | **50,378** | 20,381 | 95,012 | 134,927 | 0.53× | 37% |
| **Geomean** | **48,219** | **4,405** | **48,008** | **96,426** | **1.00×** | **50%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.79** | 13.00 | 3.26 | 6.92 |
| `3d-morph` | **4.67** | 10.81 | 2.70 | 7.33 |
| `3d-raytrace` | **11.81** | 10.88 | 4.16 | 7.67 |
| `access-binary-trees` | **1.15** | 7.14 | 1.45 | 2.22 |
| `access-fannkuch` | **2.81** | 25.14 | 3.81 | 4.81 |
| `access-nbody` | **2.08** | 11.72 | 1.37 | 5.12 |
| `access-nsieve` | **1.83** | 13.47 | 1.71 | 5.41 |
| `bitops-3bit-bits-in-byte` | **0.72** | 6.61 | 0.51 | 0.76 |
| `bitops-bits-in-byte` | **1.19** | 11.29 | 0.96 | 1.18 |
| `bitops-bitwise-and` | **1.15** | 7.27 | 1.04 | 1.22 |
| `bitops-nsieve-bits` | **3.51** | 10.50 | 2.43 | 4.16 |
| `controlflow-recursive` | **0.79** | 5.21 | 1.03 | 1.10 |
| `crypto-aes` | **6.49** | 10.98 | 3.45 | 6.82 |
| `crypto-md5` | **2.62** | 5.74 | 1.77 | 1.72 |
| `crypto-sha1` | **1.55** | 5.53 | 1.96 | 2.03 |
| `date-format-tofte` | **7.52** | 18.55 | 4.47 | 7.11 |
| `date-format-xparb` | **7.60** | 11.82 | 3.65 | 6.27 |
| `math-cordic` | **1.17** | 14.38 | 1.62 | 5.46 |
| `math-partial-sums` | **4.46** | 7.87 | 2.34 | 9.05 |
| `math-spectral-norm` | **0.77** | 6.32 | 0.74 | 1.01 |
| `regexp-dna` | **3.33** | 61.15 | 6.13 | 3.25 |
| `string-base64` | **4.29** | 10.50 | 2.57 | 6.50 |
| `string-fasta` | **5.63** | 14.74 | 3.24 | 7.39 |
| `string-tagcloud` | **10.97** | 17.62 | 6.35 | 8.48 |
| `string-unpack-code` | **11.26** | 29.87 | 15.52 | 12.18 |
| `string-validate-input` | **4.68** | 7.73 | 3.29 | 7.71 |
| **Total** | **114.8 ms** | **355.8 ms** | **81.5 ms** | **132.9 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.19** | 26.00 | 2.82 | 0.57 | **2.36×** | 2.09× |
| `CD` | **71.85** | 1,420.61 | 102.89 | 45.02 | **1.43×** | 1.60× |
| `DeltaBlue` | **37.20** | 373.67 | 59.20 | 15.62 | **1.59×** | 2.38× |
| `Havlak` | **130.24** | 2,072.85 | 139.76 | 64.99 | **1.07×** | 2.00× |
| `Json` | **5.44** | 138.50 | 11.58 | 5.35 | **2.13×** | **1.02×** |
| `List` | **2.68** | 47.98 | 4.32 | 2.03 | **1.61×** | 1.32× |
| `Mandelbrot` | **28.29** | 520.25 | 28.80 | 28.63 | **1.02×** | **0.99×** |
| `NBody` | **10.07** | 262.52 | 11.36 | 6.04 | **1.13×** | 1.67× |
| `Permute` | **3.87** | 54.33 | 3.97 | 1.87 | **1.02×** | 2.07× |
| `Queens` | **2.10** | 29.96 | 2.63 | 1.15 | **1.25×** | 1.83× |
| `Richards` | **24.18** | 512.45 | 38.85 | 13.71 | **1.61×** | 1.76× |
| `Sieve` | **2.08** | 34.12 | 2.76 | 1.66 | **1.32×** | 1.26× |
| `Storage` | **3.46** | 74.00 | 5.73 | 2.25 | **1.65×** | 1.54× |
| `Towers` | **4.95** | 76.48 | 5.93 | 2.68 | **1.20×** | 1.85× |
| **Geomean** | **8.60 ms** | **153.90 ms** | **12.13 ms** | **5.32 ms** | **1.41×** | **1.62×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`81.5 ms` vs `114.8 ms` on LexJS / `132.9 ms` on V8).
- **Deep numeric & physics loops (`Box2D`, `DeltaBlue`, `Gameboy`)**: Deeper loop-callee inlining, nested-object field contracts, and full global alias analysis still give V8 a ~2× lead on the heaviest compute benchmarks.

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
4. **Compact memory & single incremental GC.** Values fit in 8 bytes (including short strings up to 6 bytes inline with zero allocation). Objects live inside a 4 GB virtual address cage with 32-bit offsets and a single non-copying generational garbage collector (fast bump allocation, extensible string builders, card-table write barriers, and incremental major collection with native `x86-64` marking and sweeping).

## Codebase & binary size

| Engine | Core source LOC | Files | CLI binary (stripped) |
|---|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **84,516** | **13** | **3.7 MB** |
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
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 757 | Bytecode instructions, feedback tracking, and inline-cache metadata |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 832 | `x86-64-v3` machine-code assembler |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,594 | Native `x86-64` GC marking, card scanning, sweeping, and fast allocation refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,270 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,335 | 4 GB heap cage, non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,926 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,264 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,428 | Optimizing compiler: inlining, escape & allocation opts, register allocation, and codegen |
| **Core total** | **84,516** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
