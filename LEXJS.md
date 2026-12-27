# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2023 JavaScript inside a single **3.7 MB** executable (**~84,800 lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler, native regular-expression compiler, and automatic garbage collector. It beats **Firefox 140's SpiderMonkey** on both **Octane 2.0** (**55,192 vs 51,919**, **+3,273 pts**) and **AreWeFastYet** (**8.39 ms vs 11.59 ms**, **1.38× faster**), beats **Node.js / V8** on **SunSpider 1.0.2** (**119.2 ms vs 134.9 ms**, **15.7 ms faster**), and runs **11.9× faster than QuickJS** on **Octane 2.0**.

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
  - **Octane 2.0 (17/17):** **55,192** geomean — **1.06× faster than SpiderMonkey 140** (`51,919`, winning **9/17** benchmarks including `DeltaBlue` **2.63×**, `Richards` **2.05×**, `RayTrace` **2.02×**, `NavierStokes` **1.38×**, `SplayLatency` **1.30×**, `Mandreel` **1.19×**, `Crypto` **1.18×**, `Box2D` **1.14×**, and `RegExp` **1.03×**), **11.9× faster than QuickJS** (`4,619`, **17/17** wins), and **56% of V8 JIT** (`98,517`, reaching **93%** on `RegExp`, **86%** on `CodeLoad`, **82%** on `NavierStokes`, **65%** on `zlib`, **61%** on `Crypto`, **58%** on `Richards`, and **56%** on `RayTrace`/`Splay`/`MandreelLatency`).
  - **SunSpider 1.0.2 (26/26):** **119.2 ms** total — **15.7 ms faster than V8 JIT** (`134.9 ms`, winning **17/26** tests) and **2.95× faster than QuickJS** (`352.2 ms`, winning **25/26**).
  - **AreWeFastYet (14/14):** **8.39 ms** geomean — **1.38× faster than SpiderMonkey 140** (`11.59 ms`, winning **12/14** tests), **17.7× faster than QuickJS** (`148.91 ms`), and **1.63×** behind V8 JIT (`5.15 ms`, within **3%** on `Mandelbrot` and **10%** on `Json`).
- **Tiny footprint.** The core engine is **84,840 lines** across 13 pure-Lexell files and compiles to a standalone **3.7 MB** stripped executable — roughly **14×–16× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **16×–23× fewer lines** than V8 (`1.33M–1.94M`), **9× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **39× smaller** than Node.js (`146 MB`).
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

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`3.7 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **55,192** | 4,619 | 51,919 | 98,517 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **119.2 ms** | 352.2 ms | 82.5 ms | 134.9 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.39 ms** | 148.91 ms | 11.59 ms | 5.15 ms |

### Octane 2.0 (17/17 — higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **46,659** | 1,825 | 22,749 | 81,120 | **2.05×** | 58% |
| `DeltaBlue` | **56,465** | 1,504 | 21,449 | 149,506 | **2.63×** | 38% |
| `Crypto` | **39,660** | 1,767 | 33,613 | 64,907 | **1.18×** | **61%** |
| `RayTrace` | **95,015** | 3,205 | 47,016 | 170,863 | **2.02×** | 56% |
| `EarleyBoyer` | **59,076** | 4,251 | 65,994 | 131,348 | 0.90× | 45% |
| `RegExp` | **14,532** | 601 | 14,064 | 15,562 | **1.03×** | **93%** |
| `Splay` | **34,870** | 6,479 | 34,935 | 62,161 | 1.00× | 56% |
| `SplayLatency` | **83,522** | 16,856 | 64,474 | 158,079 | **1.30×** | 53% |
| `NavierStokes` | **49,566** | 3,475 | 35,913 | 60,547 | **1.38×** | **82%** |
| `PdfJS` | **42,313** | 8,453 | 79,907 | 99,937 | 0.53× | 42% |
| `Mandreel` | **44,952** | 1,353 | 37,917 | 87,004 | **1.19×** | 52% |
| `MandreelLatency` | **79,130** | 10,675 | 106,068 | 142,434 | 0.75× | 56% |
| `Gameboy` | **89,381** | 11,440 | 120,565 | 169,351 | 0.74× | 53% |
| `CodeLoad` | **55,493** | 25,750 | 73,639 | 64,296 | 0.75× | **86%** |
| `Box2D` | **88,290** | 6,305 | 77,226 | 182,542 | **1.14×** | 48% |
| `zlib` | **91,124** | 2,644 | 115,594 | 140,973 | 0.79× | **65%** |
| `Typescript` | **55,365** | 21,965 | 98,157 | 136,662 | 0.56× | 41% |
| **Geomean** | **55,192** | **4,619** | **51,919** | **98,517** | **1.06×** | **56%** |

### SunSpider 1.0.2 (26/26 — median ms of up to 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **10.89** | 12.85 | 3.29 | 6.78 |
| `3d-morph` | **4.69** | 10.92 | 2.69 | 7.24 |
| `3d-raytrace` | **12.31** | 11.20 | 4.15 | 7.59 |
| `access-binary-trees` | **1.18** | 7.28 | 1.39 | 4.99 |
| `access-fannkuch` | **3.05** | 25.52 | 3.76 | 4.84 |
| `access-nbody` | **1.59** | 11.61 | 1.37 | 5.13 |
| `access-nsieve` | **1.93** | 13.27 | 1.77 | 5.44 |
| `bitops-3bit-bits-in-byte` | **0.94** | 6.33 | 0.51 | 0.74 |
| `bitops-bits-in-byte` | **1.46** | 11.06 | 0.95 | 1.19 |
| `bitops-bitwise-and` | **1.11** | 7.07 | 1.01 | 1.26 |
| `bitops-nsieve-bits` | **3.89** | 10.27 | 2.37 | 4.07 |
| `controlflow-recursive` | **0.78** | 4.82 | 1.05 | 1.09 |
| `crypto-aes` | **6.19** | 10.66 | 3.42 | 6.85 |
| `crypto-md5` | **3.05** | 5.50 | 1.78 | 1.72 |
| `crypto-sha1` | **1.89** | 5.34 | 1.96 | 2.00 |
| `date-format-tofte` | **8.00** | 18.44 | 4.40 | 7.02 |
| `date-format-xparb` | **8.57** | 12.16 | 3.75 | 6.38 |
| `math-cordic` | **1.23** | 14.35 | 1.64 | 5.38 |
| `math-partial-sums` | **4.89** | 7.53 | 2.32 | 9.12 |
| `math-spectral-norm` | **0.80** | 6.28 | 0.76 | 1.04 |
| `regexp-dna` | **3.51** | 59.03 | 6.11 | 2.99 |
| `string-base64` | **3.91** | 9.74 | 2.55 | 6.50 |
| `string-fasta` | **5.59** | 14.86 | 2.98 | 7.46 |
| `string-tagcloud` | **11.51** | 17.75 | 6.93 | 8.28 |
| `string-unpack-code` | **11.27** | 30.53 | 16.15 | 12.17 |
| `string-validate-input` | **4.98** | 7.83 | 3.39 | 7.60 |
| **Total** | **119.2 ms** | **352.2 ms** | **82.5 ms** | **134.9 ms** |

### AreWeFastYet (14/14 — ES6, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **1.14** | 26.12 | 2.68 | 0.58 | **2.35×** | 1.96× |
| `CD` | **74.35** | 1,426.51 | 97.93 | 44.99 | **1.32×** | 1.65× |
| `DeltaBlue` | **34.35** | 376.78 | 52.58 | 14.91 | **1.53×** | 2.30× |
| `Havlak` | **131.73** | 2,033.27 | 125.73 | 58.29 | 0.95× | 2.26× |
| `Json` | **5.55** | 139.48 | 10.73 | 5.06 | **1.94×** | 1.10× |
| `List` | **2.53** | 49.42 | 4.09 | 1.93 | **1.62×** | 1.31× |
| `Mandelbrot` | **28.32** | 434.17 | 27.50 | 27.37 | 0.97× | **1.03×** |
| `NBody` | **10.02** | 252.64 | 10.83 | 5.75 | **1.08×** | 1.74× |
| `Permute` | **3.81** | 51.51 | 3.97 | 1.83 | **1.04×** | 2.08× |
| `Queens` | **2.36** | 29.88 | 2.58 | 1.10 | **1.09×** | 2.14× |
| `Richards` | **22.62** | 490.70 | 37.41 | 13.49 | **1.65×** | 1.68× |
| `Sieve` | **2.07** | 32.11 | 2.67 | 1.62 | **1.29×** | 1.28× |
| `Storage` | **3.49** | 69.29 | 5.71 | 2.33 | **1.64×** | 1.50× |
| `Towers` | **3.79** | 72.67 | 5.96 | 2.60 | **1.57×** | 1.46× |
| **Geomean** | **8.39 ms** | **148.91 ms** | **11.59 ms** | **5.15 ms** | **1.38×** | **1.63×** |

### Where V8 and SpiderMonkey are still ahead

- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against SpiderMonkey and V8.
- **Large memory-intensive trees (`Splay`, `SplayLatency`, `Havlak`)**: Garbage collection runs incrementally on a single thread rather than concurrently across background threads.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`82.5 ms` vs `119.2 ms` on LexJS / `134.9 ms` on V8).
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
| **LexJS** (`lexjs/*.lxl`) | **84,840** | **13** | **3.7 MB** |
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
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 7,643 | 4 GB heap cage, adaptive non-copying generational GC, shapes, dictionaries, and strings |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 8,244 | Single-pass ES6–ES2023 compiler and ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,277 | Baseline `x86-64` compiler, inline caches, and runtime bridges |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 18,303 | Bytecode interpreter, deoptimization fallback, and ES6–ES2023 standard library |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 31,017 | Optimizing compiler: inlining, TBAA, escape & alloc opts, register allocation, and codegen |
| **Core total** | **84,840** | **13 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl), 180 lines) |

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
