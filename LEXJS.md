# LexJS

**A clean-room ES6–ES2023 JavaScript engine written in 100% pure Lexell — ~27,000 lines of code, a 1.5 MB standalone CLI, and a single-pass x86-64 JIT + native RegExp JIT that runs 3.2× faster than QuickJS and 2.1× faster than V8 `--jitless` on Octane 2.0.**

LexJS (v3) is built from first principles around modern Linux `x86-64-v3` hardware. Instead of a multi-hundred-thousand-line optimizing SSA compiler, it pairs an AST-less single-pass bytecode compiler (with lazy top-level function pre-parsing) with a 4 GB virtual pointer cage, generational garbage collection, hardware-aligned inline caches, a single-pass Tier-1 baseline JIT, and a native `x86-64` RegExp JIT under strict `W^X` memory protection.

> **In active development.** LexJS v3 currently lives in [`lexjs/`](lexjs/) as a standalone engine passing **17/17 Octane 2.0**, **26/26 SunSpider 1.0.2**, **231/231 (100%) Speedometer 3.1 production bundles** (parse/compile), and the full ES6–ES2023 test suite with zero detected memory leaks (`LXL_CHECK=1`). Migrating [LexWeb](LEXWEB.md)'s DOM and Web API bindings from the legacy `lexweb/js/` v2 engine onto `lexjs/` is underway on `main`. See [Current status & limitations](#current-status--limitations).

## What makes it different

- **Fast without a heavyweight optimizing compiler.** On **Octane 2.0 (17/17)**, LexJS scores **14,748** geomean — **3.23× faster than QuickJS** (`4,570`, winning **16/17**) and **2.08× faster than V8 `--jitless`** (`7,102`, winning **11/17**). On **SunSpider 1.0.2 (26/26)**, LexJS finishes in **174.2 ms** total — **2.12× faster than QuickJS** (`369.4 ms`, winning **23/26**), **1.58× faster than V8 `--jitless`** (`275.2 ms`, winning **20/26**), and faster than full **V8 JIT** on **10 of 26** tests.
- **Compact, readable codebase.** The entire core engine — NaN-boxed value representation, 4 GB pointer-cage GC, single-pass ES6–ES2023 compiler, bytecode VM, Tier-1 x86-64 JIT, AVX2 assembler, native x86-64 RegExp JIT, and backtracking RegExp fallback — is **27,064 lines of pure Lexell** across 9 files, compiling to a **1.5 MB** native CLI executable with no C++ or LLVM dependency.
- **Zero-AST single-pass compilation with lazy parsing.** JavaScript source compiles directly to 32-bit register+accumulator bytecode in one pass without building an intermediate syntax tree, while cold top-level function bodies are pre-scanned lazily and compiled on first invocation (`CodeLoad` 46,942).
- **Modern ES6–ES2023 JavaScript.** Supports classes (`extends`, `super`, `#private` fields/methods, static blocks), arrow functions, destructuring, template literals, spread/rest, `?.`, `??`, `**`, `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` + microtask queue, `Proxy`/`Reflect`, generators (`function*`/`yield`/`yield*`), `async`/`await`/`for await`, ES modules (`import`/`export`/`import()`/`import.meta`), and the ES6–ES2023 standard library.
- **Strict `W^X` & zero-leak verified.** Both JS and RegExp JIT code pages are never simultaneously writable and executable (strict `RW` ↔ `RX` `mprotect` transitions), and the moving generational garbage collector is verified with zero leaks under Lexell's `LXL_CHECK=1` allocator checker even with a 2 KB torture-test Nursery.
- **Built for `x86-64-v3` hardware.** Uses 64-byte cache-line-aligned inline caches, scalar fast paths for monomorphic/2-way sites, 8-way AVX2 SIMD matching for polymorphic sites, AVX2 `vpcmpeqb`/`vpmovmskb` first-byte scanning in the RegExp JIT, `ARRAY_ALL_PRIM` GC skipping, and `tzcnt` bitmap sweeps for Old-Gen collection.

## Benchmarks

Measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (18 December 2026). All four engines ran on the same machine with the same unmodified benchmark suites:

- **LexJS v3** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (1.5 MB binary, 3-run median)
- **QuickJS** — Fabrice Bellard's QuickJS (`2026-06-04`, C bytecode interpreter)
- **V8 `--jitless`** — Node.js `v26.14.0` running V8's Ignition bytecode interpreter without JIT
- **V8 JIT** — Node.js `v26.14.0` running V8's full multi-tier optimizing JIT (Sparkplug + Maglev + TurboFan) as the reference ceiling

### Headline summary

| Suite | Metric | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS vs QuickJS | LexJS vs V8 `--jitless` |
|---|---|---:|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher is better) | **14,748** | 4,570 | 7,102 | 95,082 | **3.23× faster** (16/17 wins) | **2.08× faster** (11/17 wins) |
| **SunSpider 1.0.2** (26/26) | Total median ms (lower is better) | **174.2 ms** | 369.4 ms | 275.2 ms | 137.9 ms | **2.12× faster** (23/26 wins) | **1.58× faster** (20/26 wins) |

### Octane 2.0 (17/17 passing — higher score is better)

| Benchmark | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS / QuickJS | LexJS / V8 `--jitless` |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **10,615** | 1,806 | 2,598 | 63,840 | **5.88×** | **4.09×** |
| `DeltaBlue` | **10,473** | 1,547 | 2,565 | 150,002 | **6.77×** | **4.08×** |
| `Crypto` | **10,815** | 1,643 | 1,941 | 63,878 | **6.58×** | **5.57×** |
| `RayTrace` | **14,004** | 3,126 | 6,827 | 168,791 | **4.48×** | **2.05×** |
| `EarleyBoyer` | **22,842** | 4,210 | 10,458 | 130,453 | **5.43×** | **2.18×** |
| `RegExp` | **2,331** | 602 | 3,902 | 15,396 | **3.87×** | 0.60× |
| `Splay` | **8,751** | 6,364 | 10,300 | 61,281 | **1.38×** | 0.85× |
| `SplayLatency` | 9,192 | 15,926 | 21,007 | 155,301 | 0.58× | 0.44× |
| `NavierStokes` | **12,342** | 3,161 | 2,756 | 53,815 | **3.90×** | **4.48×** |
| `PdfJS` | **11,762** | 8,195 | 13,630 | 98,632 | **1.44×** | 0.86× |
| `Mandreel` | **6,640** | 1,502 | 1,705 | 86,831 | **4.42×** | **3.89×** |
| `MandreelLatency` | **28,325** | 11,178 | 11,029 | 134,735 | **2.53×** | **2.57×** |
| `Gameboy` | **29,649** | 11,341 | 12,307 | 166,087 | **2.61×** | **2.41×** |
| `CodeLoad` | **46,942** | 25,558 | 62,151 | 62,073 | **1.84×** | 0.76× |
| `Box2D` | **79,926** | 6,191 | 7,088 | 181,274 | **12.91×** | **11.28×** |
| `zlib` | **12,932** | 2,646 | 3,020 | 140,069 | **4.89×** | **4.28×** |
| `Typescript` | **26,085** | 21,714 | 33,007 | 132,267 | **1.20×** | 0.79× |
| **Geomean** | **14,748** | **4,570** | **7,102** | **95,082** | **3.23×** | **2.08×** |

### SunSpider 1.0.2 (26/26 passing — median of 3 runs, lower ms is better)

Tests marked with `★` are faster than full **V8 JIT** as well as QuickJS and V8 `--jitless`:

| Benchmark | LexJS v3 (ms) | QuickJS (ms) | V8 `--jitless` (ms) | V8 JIT (ms) | Speedup vs QuickJS |
|---|---:|---:|---:|---:|---:|
| `3d-cube` | **7.79** | 13.66 | 16.36 | 6.98 | **1.75×** |
| `3d-morph` ★ | **6.61** | 11.12 | 13.99 | 7.49 | **1.68×** |
| `3d-raytrace` | **8.06** | 11.34 | 13.24 | 7.63 | **1.41×** |
| `access-binary-trees` ★ | **1.20** | 7.46 | 4.81 | 5.24 | **6.22×** |
| `access-fannkuch` | **5.48** | 26.95 | 27.77 | 4.98 | **4.92×** |
| `access-nbody` | **5.49** | 11.98 | 14.66 | 5.16 | **2.18×** |
| `access-nsieve` ★ | **2.38** | 13.84 | 8.34 | 5.79 | **5.82×** |
| `bitops-3bit-bits-in-byte` | **0.89** | 6.66 | 5.26 | 0.75 | **7.48×** |
| `bitops-bits-in-byte` | **1.31** | 12.33 | 10.07 | 1.29 | **9.41×** |
| `bitops-bitwise-and` | **2.99** | 7.28 | 10.94 | 1.27 | **2.43×** |
| `bitops-nsieve-bits` ★ | **2.36** | 11.29 | 15.92 | 4.14 | **4.78×** |
| `controlflow-recursive` ★ | **0.54** | 5.20 | 4.93 | 1.12 | **9.63×** |
| `crypto-aes` | **7.20** | 10.90 | 15.92 | 6.95 | **1.51×** |
| `crypto-md5` | **5.20** | 5.60 | 5.29 | 1.79 | **1.08×** |
| `crypto-sha1` ★ | **1.53** | 5.26 | 5.17 | 2.10 | **3.44×** |
| `date-format-tofte` | **8.79** | 19.71 | 8.88 | 7.22 | **2.24×** |
| `date-format-xparb` | 16.74 | 12.52 | 5.04 | 6.50 | 0.75× |
| `math-cordic` ★ | **3.08** | 14.45 | 14.96 | 5.35 | **4.69×** |
| `math-partial-sums` ★ | **5.10** | 7.79 | 10.56 | 9.19 | **1.53×** |
| `math-spectral-norm` | **2.35** | 6.55 | 7.22 | 1.03 | **2.79×** |
| `regexp-dna` | **17.66** | 63.32 | 8.58 | 3.18 | **3.59×** |
| `string-base64` ★ | **4.82** | 10.87 | 6.10 | 6.31 | **2.26×** |
| `string-fasta` ★ | **6.99** | 15.75 | 9.23 | 7.58 | **2.25×** |
| `string-tagcloud` | 18.91 | 18.50 | 12.15 | 8.47 | 0.98× |
| `string-unpack-code` | **21.37** | 30.95 | 13.02 | 12.55 | **1.45×** |
| `string-validate-input` | 9.31 | 8.15 | 6.76 | 7.78 | 0.88× |
| **Total** | **174.2 ms** | **369.4 ms** | **275.2 ms** | **137.9 ms** | **2.12×** |

### Where others are ahead

- **Full V8 JIT (`95,082` Octane geomean, `137.9 ms` SunSpider)** remains ~6.4× faster than LexJS on long-running compute benchmarks because V8 compiles hot loops through multi-tier SSA optimizing compilers (Maglev and TurboFan) with register allocation, loop-invariant code motion, escape analysis, and unboxed floating-point arrays. LexJS currently stops at a single-pass Tier-1 baseline JIT. On short-lived scripts like SunSpider, LexJS's instant compilation beats V8 JIT on **10/26** tests where V8's Tier-2 compiler cannot amortize compile time.
- **Allocation pause latency (`SplayLatency`)**: LexJS beats QuickJS on `Splay` throughput (`8,751 vs 6,364`), while its stop-the-world Major GC pauses still trail QuickJS's reference counting and V8's concurrent/incremental collector on `SplayLatency`.
- **Heavy regular expressions (`RegExp`, `regexp-dna`)**: LexJS's native x86-64 RegExp JIT (`js_regex_jit.lxl`) beats QuickJS by **3.87×** on Octane `RegExp` and **3.59×** on `regexp-dna`, while trailing V8's multi-pass Irregexp compiler on complex alternation/backtracking patterns.

## How it works

LexJS is structured as a short, predictable execution pipeline with no AST and no SSA IR:

```mermaid
flowchart LR
    src["JavaScript Source"] --> comp["Single-Pass Compiler<br/>(js_compile.lxl — no AST, lazy fns)"]
    comp --> bc["32-bit Register + Accumulator<br/>Bytecode & 64B ICs (js_bc.lxl)"]
    bc --> vm["Tier-0 Interpreter<br/>(js_vm.lxl — warms ICs & hotness)"]
    vm -->|"hot function"| jit["Tier-1 Sparkplug-Lite JIT<br/>(js_jit.lxl + x64_v3.lxl)"]
    vm -->|"RegExp"| rejit["Native x86-64 RegExp JIT<br/>(js_regex_jit.lxl — AVX2 scan)"]
    jit -->|"strict W^X RW→RX"| arena["Hot / Cold x86-64 Arena<br/>(scalar + 8-way AVX2 PICs)"]
    vm --- cage["4 GB Pointer Cage & Generational GC<br/>(Cheney Nursery + Bitmap Old Gen)"]
    arena --- cage

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class src cSlate
    class comp,bc cBlue
    class vm cPurple
    class jit,rejit,arena cGreen
    class cage cTeal
```

Key design choices:

1. **Dual-Bank 64-bit NaN-boxing & inline strings (`js_val.lxl`)** — Every JavaScript value fits in 8 bytes: full IEEE-754 `f64` doubles, signed 32-bit integers, booleans/`null`/`undefined`, 0–6 byte inline strings (stored directly inside the 64-bit value with zero heap allocation, including embedded NULs), and 32-bit byte offsets into the 4 GB pointer cage.
2. **4 GB virtual pointer cage & generational GC (`js_cage.lxl`)** — Heap objects live inside a single `MAP_NORESERVE` 4 GB virtual reservation addressed by 32-bit offsets (`[r14 + u32_off]`). Short-lived objects bump-allocate in a Cheney copying Nursery; survivors promote into non-moving **32-byte and 64-byte paired Old-Gen cells** swept via `tzcnt` bitmaps and tracked by a **512-byte card table** write barrier. `SCHEMA_ARRAY` cells carry a 1-bit `ARRAY_ALL_PRIM` flag so GC skips scanning all-numeric arrays, and long string concatenations use iterative lazy ropes.
3. **Hidden classes, polymorphic transitions & scalar/AVX2 inline caches (`js_bc.lxl`, `js_jit.lxl`)** — Object shapes transition through hidden-class schemas (falling back to SwissTable dictionaries for large dynamic maps). Property and method sites hold cache-line-aligned 64-byte `ICDescriptor64` entries: monomorphic and 2-way polymorphic sites compile to compact inline scalar checks, wider polymorphic sites use a single **8-way AVX2 `vpcmpeqd`/`vpmovmskb`** parallel schema match, and megamorphic lookups/stores/transitions hit direct-mapped `megaProp` / `megaMeth` / `megaTrans` caches with zero runtime bridge calls.
4. **Single-pass Tier-1 Sparkplug-Lite JIT & native RegExp JIT (`js_jit.lxl`, `js_regex_jit.lxl`, `x64_v3.lxl`)** — Hot functions compile directly from bytecode to native `x86-64-v3` machine code in one pass with overlapping zero-copy register windows, tiny-leaf inlining, 32-register local `TypeCtx` tracking, 2-instruction immediate superinstruction fusion, shared L1i-resident `ldElemFast`/`stElemFast` stubs for large functions, and a **two-cursor hot/cold code arena**. Regular expressions compile through a native `x86-64` RegExp JIT with AVX2 32-byte/cycle first-byte scanning and 4-byte DWORD literal coalescing, backed by a linear-time DFA and backtracking fallback for complex patterns.

## Codebase & footprint

The standalone CLI binary is **1.5 MB** (`lxlc -O`). The entire core engine is **27,064 LOC** across 9 pure-Lexell source files:

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 232 | Dual-Bank 64-bit NaN-boxed `JsVal` and 0–6B inline strings |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 436 | 32-bit bytecode ISA and 64-byte `ICDescriptor64` layout |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking RegExp AST parser & engine (backreferences & lookarounds) |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 556 | `x86-64-v3` (SSE2 / AVX2 / BMI2) machine-code emitter |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 983 | Native `x86-64` RegExp JIT with AVX2 scanning & W^X code arena |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 2,251 | 4 GB pointer cage, Cheney Nursery, bitmap Major GC, card table, hidden classes, SwissTables, ropes |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 5,746 | Single-pass AST-less ES6–ES2023 compiler with lazy function pre-parsing & ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 6,923 | Single-pass Tier-1 x86-64 JIT, strict `W^X` arena, scalar/AVX2 PICs, leaf inlining, L1i elem stubs |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 9,404 | Tier-0 bytecode interpreter, IC pre-warmer, ES6–ES2023 built-ins, Promises, generators, modules |
| **Core engine total** | **27,064** | **9 pure-Lexell modules** (+ 98 LOC CLI) |

## Build, run, and benchmark

From the repository root:

```sh
# 1. Build the standalone LexJS v3 CLI (-O)
mkdir -p lexjs/out
./lexell/compiler/out/lxlc -O -o lexjs/out/lexjs-cli lexjs/cli/lexjs_cli.lxl

# 2. Run inline JavaScript, script files, or parse-only checks
./lexjs/out/lexjs-cli -e 'const fib = n => n < 2 ? n : fib(n-1) + fib(n-2); print(fib(30));'
./lexjs/out/lexjs-cli path/to/script.js
./lexjs/out/lexjs-cli --no-jit path/to/script.js      # force Tier-0 interpreter only
./lexjs/out/lexjs-cli --parse-only path/to/bundle.js  # compile-only syntax verification
```

### Run the verification & GC stress suites

```sh
# ES6-ES2023 suite: syntax, classes, Symbol/Map/Set/Promise/Proxy, generators, async/await, ES modules
./lexell/compiler/out/lxlc -O -o lexjs/out/test_es6 lexjs/tests/test_es6.lxl
LXL_CHECK=1 ./lexjs/out/test_es6

# Milestone 1: NaN-boxing, 4 GB cage, moving Nursery GC, Old-Gen bitmap sweep, ropes
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m1 lexjs/tests/test_v3_m1.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m1

# Milestone 2: Tier-0 bytecode compiler, closures, prototypes, exceptions
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m2 lexjs/tests/test_v3_m2.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m2

# Milestone 3: Tier-1 JIT, AVX2 PICs, 2 KB Nursery GC torture test, leak check
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m3 lexjs/tests/test_v3_m3.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m3
```

### Reproduce the public benchmarks

```sh
# Fetch SunSpider 1.0.2, Octane 2.0, and QuickJS (one-time)
./lexweb/benchmarks/fetch_suites.sh

# Build lexweb/out/lexjs-cli and run all 4 engines
mkdir -p lexweb/out
./lexell/compiler/out/lxlc -O -o lexweb/out/lexjs-cli lexjs/cli/lexjs_cli.lxl
python3 lexweb/benchmarks/run_js_bench.py
```

## Current status & limitations

- **Platform requirement.** LexJS targets **Linux `x86-64-v3`** (CPUs with AVX2/BMI2, roughly Intel Haswell 2013 / AMD Excavator 2015 or newer) and uses Linux `mmap`/`mprotect` for its 4 GB virtual cage and `W^X` JIT arenas.
- **ECMAScript coverage.** Full ES5 through ES2023 core syntax & standard library: `let`/`const`, arrow functions, destructuring, template literals, spread/rest, `?.`, `??`, `**`, classes (`extends`, `super`, `#private`, static blocks), `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` + microtasks, `Proxy`/`Reflect`, generators (`function*`/`yield`/`yield*`), `async`/`await`/`for await`, ES modules (`import`/`export`/`import()`/`import.meta`), `TypedArray`/`ArrayBuffer`/`DataView`, `RegExp` (JIT + DFA + backtracking), `JSON`, `Date`, `Math`, `Error`. Remaining gaps include `BigInt`, full `Intl` collation/formatting, `WeakRef`/`FinalizationRegistry`, and `SharedArrayBuffer`/`Atomics`.
- **LexWeb browser integration.** LexJS v3 runs as a standalone engine in `lexjs/` while DOM and Web API bindings are being migrated onto `lexjs/` on `main`.
- **No Tier-2 optimizing JIT yet.** Long-running numeric kernels and allocation-latency benchmarks (`SplayLatency`) are bounded by the single-pass baseline JIT and stop-the-world Major GC.

## More documentation

- [LexWeb](LEXWEB.md) — the clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
