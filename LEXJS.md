# LexJS

**A clean-room JavaScript engine written in 100% pure Lexell — ~17,000 lines of code, a 1.1 MB standalone CLI, and a single-pass x86-64 JIT that runs 2.5× faster than QuickJS and 1.6× faster than V8 `--jitless` on Octane 2.0.**

LexJS (v3) is built from first principles around modern Linux `x86-64-v3` hardware. Instead of a multi-hundred-thousand-line optimizing SSA compiler, it pairs an AST-less single-pass bytecode compiler with a 4 GB virtual pointer cage, generational garbage collection, hardware-aligned inline caches, and a fast single-pass Tier-1 baseline JIT under strict `W^X` memory protection.

> **In active development.** LexJS v3 currently lives in [`lexjs/`](lexjs/) as a standalone engine passing **17/17 Octane 2.0** and **26/26 SunSpider 1.0.2** benchmarks with zero detected memory leaks (`LXL_CHECK=1`). Migrating [LexWeb](LEXWEB.md)'s DOM and Web API bindings from the legacy `lexweb/js/` v2 engine onto `lexjs/` — and retiring v2 — is the next milestone. See [Current status & limitations](#current-status--limitations).

## What makes it different

- **Fast without a heavyweight optimizing compiler.** On **Octane 2.0 (17/17)**, LexJS scores **11,602** geomean — **2.54× faster than QuickJS** (`4,570`, winning 13/17) and **1.63× faster than V8 `--jitless`** (`7,102`, winning 11/17). On **SunSpider 1.0.2 (26/26)**, LexJS finishes in **186.5 ms** total — **1.98× faster than QuickJS** (`369.4 ms`, winning 22/26), **1.48× faster than V8 `--jitless`** (`275.2 ms`, winning 19/26), and faster than full **V8 JIT** on **9 of 26** tests.
- **Compact, readable codebase.** The entire core engine — NaN-boxed value representation, 4 GB pointer-cage GC, single-pass compiler, bytecode VM, Tier-1 x86-64 JIT, AVX2 assembler, and backtracking RegExp fallback — is **17,162 lines of pure Lexell** across 8 files, compiling to a **1.1 MB** native CLI executable with no C++ or LLVM dependency.
- **Zero-AST single-pass compilation.** JavaScript source compiles directly to 32-bit register+accumulator bytecode in one pass without building an intermediate syntax tree, keeping cold startup and parse latency low.
- **Strict `W^X` & zero-leak verified.** JIT code pages are never simultaneously writable and executable (strict `RW` ↔ `RX` `mprotect` transitions), and the moving generational garbage collector is verified with zero leaks under Lexell's `LXL_CHECK=1` allocator checker even with a 2 KB torture-test Nursery.
- **Built for `x86-64-v3` hardware.** Uses 64-byte cache-line-aligned inline caches, scalar fast paths for monomorphic/2-way sites, 8-way AVX2 SIMD matching for polymorphic sites, and `tzcnt` bitmap sweeps for Old-Gen collection.

## Benchmarks

Measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (18 December 2026). All four engines ran on the same machine with the same unmodified benchmark suites:

- **LexJS v3** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (1.1 MB binary)
- **QuickJS** — Fabrice Bellard's QuickJS (`2026-06-04`, C bytecode interpreter)
- **V8 `--jitless`** — Node.js `v26.14.0` running V8's Ignition bytecode interpreter without JIT
- **V8 JIT** — Node.js `v26.14.0` running V8's full multi-tier optimizing JIT (Sparkplug + Maglev + TurboFan) as the reference ceiling

### Headline summary

| Suite | Metric | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS vs QuickJS | LexJS vs V8 `--jitless` |
|---|---|---:|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher is better) | **11,602** | 4,570 | 7,102 | 95,082 | **2.54× faster** (13/17 wins) | **1.63× faster** (11/17 wins) |
| **SunSpider 1.0.2** (26/26) | Total median ms (lower is better) | **186.5 ms** | 369.4 ms | 275.2 ms | 137.9 ms | **1.98× faster** (22/26 wins) | **1.48× faster** (19/26 wins) |

### Octane 2.0 (17/17 passing — higher score is better)

| Benchmark | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS / QuickJS | LexJS / V8 `--jitless` |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **10,319** | 1,806 | 2,598 | 63,840 | **5.71×** | **3.97×** |
| `DeltaBlue` | **9,455** | 1,547 | 2,565 | 150,002 | **6.11×** | **3.69×** |
| `Crypto` | **10,434** | 1,643 | 1,941 | 63,878 | **6.35×** | **5.38×** |
| `RayTrace` | **12,407** | 3,126 | 6,827 | 168,791 | **3.97×** | **1.82×** |
| `EarleyBoyer` | **20,153** | 4,210 | 10,458 | 130,453 | **4.79×** | **1.93×** |
| `RegExp` | **1,291** | 602 | 3,902 | 15,396 | **2.14×** | 0.33× |
| `Splay` | 6,096 | 6,364 | 10,300 | 61,281 | 0.96× | 0.59× |
| `SplayLatency` | 8,143 | 15,926 | 21,007 | 155,301 | 0.51× | 0.39× |
| `NavierStokes` | **10,411** | 3,161 | 2,756 | 53,815 | **3.29×** | **3.78×** |
| `PdfJS` | 7,649 | 8,195 | 13,630 | 98,632 | 0.93× | 0.56× |
| `Mandreel` | **5,140** | 1,502 | 1,705 | 86,831 | **3.42×** | **3.01×** |
| `MandreelLatency` | **25,435** | 11,178 | 11,029 | 134,735 | **2.28×** | **2.31×** |
| `Gameboy` | **28,745** | 11,341 | 12,307 | 166,087 | **2.53×** | **2.34×** |
| `CodeLoad` | 15,416 | 25,558 | 62,151 | 62,073 | 0.60× | 0.25× |
| `Box2D` | **65,345** | 6,191 | 7,088 | 181,274 | **10.55×** | **9.22×** |
| `zlib` | **11,505** | 2,646 | 3,020 | 140,069 | **4.35×** | **3.81×** |
| `Typescript` | **22,102** | 21,714 | 33,007 | 132,267 | **1.02×** | 0.67× |
| **Geomean** | **11,602** | **4,570** | **7,102** | **95,082** | **2.54×** | **1.63×** |

### SunSpider 1.0.2 (26/26 passing — median of 5 runs, lower ms is better)

Tests marked with `★` are faster than full **V8 JIT** as well as QuickJS and V8 `--jitless`:

| Benchmark | LexJS v3 (ms) | QuickJS (ms) | V8 `--jitless` (ms) | V8 JIT (ms) | Speedup vs QuickJS |
|---|---:|---:|---:|---:|---:|
| `3d-cube` | **9.38** | 13.66 | 16.36 | 6.98 | **1.46×** |
| `3d-morph` ★ | **6.76** | 11.12 | 13.99 | 7.49 | **1.64×** |
| `3d-raytrace` | **9.67** | 11.34 | 13.24 | 7.63 | **1.17×** |
| `access-binary-trees` ★ | **1.26** | 7.46 | 4.81 | 5.24 | **5.92×** |
| `access-fannkuch` | **5.47** | 26.95 | 27.77 | 4.98 | **4.93×** |
| `access-nbody` | **6.83** | 11.98 | 14.66 | 5.16 | **1.75×** |
| `access-nsieve` ★ | **2.58** | 13.84 | 8.34 | 5.79 | **5.36×** |
| `bitops-3bit-bits-in-byte` | **1.00** | 6.66 | 5.26 | 0.75 | **6.66×** |
| `bitops-bits-in-byte` | **2.06** | 12.33 | 10.07 | 1.29 | **5.99×** |
| `bitops-bitwise-and` | **3.02** | 7.28 | 10.94 | 1.27 | **2.41×** |
| `bitops-nsieve-bits` ★ | **2.60** | 11.29 | 15.92 | 4.14 | **4.34×** |
| `controlflow-recursive` ★ | **0.57** | 5.20 | 4.93 | 1.12 | **9.12×** |
| `crypto-aes` | **7.87** | 10.90 | 15.92 | 6.95 | **1.39×** |
| `crypto-md5` | 6.36 | 5.60 | 5.29 | 1.79 | 0.88× |
| `crypto-sha1` ★ | **1.93** | 5.26 | 5.17 | 2.10 | **2.73×** |
| `date-format-tofte` | **9.29** | 19.71 | 8.88 | 7.22 | **2.12×** |
| `date-format-xparb` | 16.29 | 12.52 | 5.04 | 6.50 | 0.77× |
| `math-cordic` ★ | **3.69** | 14.45 | 14.96 | 5.35 | **3.92×** |
| `math-partial-sums` ★ | **5.02** | 7.79 | 10.56 | 9.19 | **1.55×** |
| `math-spectral-norm` | **2.34** | 6.55 | 7.22 | 1.03 | **2.80×** |
| `regexp-dna` | **17.93** | 63.32 | 8.58 | 3.18 | **3.53×** |
| `string-base64` ★ | **5.99** | 10.87 | 6.10 | 6.31 | **1.81×** |
| `string-fasta` | **7.88** | 15.75 | 9.23 | 7.58 | **2.00×** |
| `string-tagcloud` | 18.72 | 18.50 | 12.15 | 8.47 | 0.99× |
| `string-unpack-code` | **22.63** | 30.95 | 13.02 | 12.55 | **1.37×** |
| `string-validate-input` | 9.35 | 8.15 | 6.76 | 7.78 | 0.87× |
| **Total** | **186.5 ms** | **369.4 ms** | **275.2 ms** | **137.9 ms** | **1.98×** |

### Where others are ahead

- **Full V8 JIT (`95,082` Octane geomean, `137.9 ms` SunSpider)** remains ~8.2× faster than LexJS on long-running compute benchmarks because V8 compiles hot loops through multi-tier SSA optimizing compilers (Maglev and TurboFan) with register allocation, loop-invariant code motion, escape analysis, and unboxed floating-point arrays. LexJS currently stops at a single-pass Tier-1 baseline JIT. On short-lived scripts like SunSpider, LexJS's instant compilation beats V8 JIT on 9/26 tests where V8's Tier-2 compiler cannot amortize compile time.
- **Allocation latency & parse throughput (`SplayLatency`, `CodeLoad`)**: LexJS's stop-the-world Major GC pauses and single-pass parser/compiler still trail QuickJS's reference counting and V8's parallel/incremental collector and lazy parser.
- **Heavy regular expressions (`RegExp`, `regexp-dna`)**: LexJS beats QuickJS by `2.14×` on Octane RegExp and `3.53×` on `regexp-dna` via a linear-time DFA fast path, but trails V8's native JIT-compiled Irregexp engine.

## How it works

LexJS is structured as a short, predictable execution pipeline with no AST and no SSA IR:

```mermaid
flowchart LR
    src["JavaScript Source"] --> comp["Single-Pass Compiler<br/>(js_compile.lxl — no AST)"]
    comp --> bc["32-bit Register + Accumulator<br/>Bytecode & 64B ICs (js_bc.lxl)"]
    bc --> vm["Tier-0 Interpreter<br/>(js_vm.lxl — warms ICs & hotness)"]
    vm -->|"hot function"| jit["Tier-1 Sparkplug-Lite JIT<br/>(js_jit.lxl + x64_v3.lxl)"]
    jit -->|"strict W^X RW→RX"| arena["Hot / Cold x86-64 Arena<br/>(scalar + 8-way AVX2 PICs)"]
    vm --- cage["4 GB Pointer Cage & Generational GC<br/>(2 MiB Cheney Nursery + Bitmap Old Gen)"]
    arena --- cage

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class src cSlate
    class comp,bc cBlue
    class vm cPurple
    class jit,arena cGreen
    class cage cTeal
```

Key design choices:

1. **Dual-Bank 64-bit NaN-boxing & inline strings (`js_val.lxl`)** — Every JavaScript value fits in 8 bytes: full IEEE-754 `f64` doubles, signed 32-bit integers, booleans/`null`/`undefined`, 0–6 byte inline strings (stored directly inside the 64-bit value with zero heap allocation, including embedded NULs), and 32-bit byte offsets into the 4 GB pointer cage.
2. **4 GB virtual pointer cage & generational GC (`js_cage.lxl`)** — Heap objects live inside a single `MAP_NORESERVE` 4 GB virtual reservation addressed by 32-bit offsets (`[r14 + u32_off]`). Short-lived objects bump-allocate in a **2 MiB Cheney copying Nursery**; survivors promote into non-moving **32-byte and 64-byte paired Old-Gen cells** swept via `tzcnt` bitmaps and tracked by a **512-byte card table** write barrier. Long string concatenations use iterative lazy ropes without deep recursion.
3. **Hidden classes & scalar/AVX2 inline caches (`js_bc.lxl`, `js_jit.lxl`)** — Object shapes transition through hidden-class schemas (falling back to SwissTable dictionaries for large dynamic maps). Property and method sites hold cache-line-aligned 64-byte `ICDescriptor64` entries: monomorphic and 2-way polymorphic sites compile to compact inline scalar checks, while wider polymorphic sites use a single **8-way AVX2 `vpcmpeqd`/`vpmovmskb`** parallel schema match.
4. **Single-pass Tier-1 Sparkplug-Lite JIT (`js_jit.lxl`, `x64_v3.lxl`)** — Hot functions compile directly from bytecode to native `x86-64-v3` machine code in one pass. Features include overlapping zero-copy register windows for 5-byte `call rel32` calls, tiny-leaf inlining, 2-instruction immediate superinstruction fusion (such as single-instruction `x | 0` integer coercions), inline typed-array and `Math` fast paths, and a **two-cursor hot/cold code arena** that packs fast loops tightly in L1i while pushing slow stubs to the far end of the buffer.

## Codebase & footprint

The standalone CLI binary is **1.1 MB** (`lxlc -O`). The entire core engine is **17,162 LOC** across 8 pure-Lexell source files:

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 232 | Dual-Bank 64-bit NaN-boxed `JsVal` and 0–6B inline strings |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 376 | 32-bit bytecode ISA and 64-byte `ICDescriptor64` layout |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 526 | `x86-64-v3` (SSE2 / AVX2 / BMI2) machine-code emitter |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking RegExp engine (for backreferences & lookarounds; linear-time DFA handles common patterns) |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 2,083 | 4 GB pointer cage, Cheney Nursery, bitmap Major GC, card table, hidden-class schemas, SwissTables, ropes |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 2,763 | Single-pass AST-less recursive-descent JS compiler |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 4,798 | Tier-0 bytecode interpreter, IC pre-warmer, ECMAScript built-ins |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 5,852 | Single-pass Tier-1 x86-64 JIT, strict `W^X` arena, scalar/AVX2 PICs, leaf inlining |
| **Core engine total** | **17,162** | **8 pure-Lexell modules** |

## Build, run, and benchmark

From the repository root:

```sh
# 1. Build the standalone LexJS v3 CLI (-O)
mkdir -p lexjs/out
./lexell/compiler/out/lxlc -O -o lexjs/out/lexjs-cli lexjs/cli/lexjs_cli.lxl

# 2. Run inline JavaScript or script files
./lexjs/out/lexjs-cli -e 'function fib(n){return n<2?n:fib(n-1)+fib(n-2);} print(fib(30));'
./lexjs/out/lexjs-cli path/to/script.js
./lexjs/out/lexjs-cli --no-jit path/to/script.js   # force Tier-0 interpreter only
```

### Run the verification & GC stress suites

```sh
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

# Build lexweb/out/lexjs-cli (uses lexjs/) and run all 4 engines
mkdir -p lexweb/out
./lexell/compiler/out/lxlc -O -o lexweb/out/lexjs-cli lexweb/benchmarks/lexjs_cli.lxl
python3 lexweb/benchmarks/run_js_bench.py
```

## Current status & limitations

- **Platform requirement.** LexJS targets **Linux `x86-64-v3`** (CPUs with AVX2/BMI2, roughly Intel Haswell 2013 / AMD Excavator 2015 or newer) and uses Linux `mmap`/`mprotect` for its 4 GB virtual cage and `W^X` JIT arena.
- **ECMAScript coverage.** Full ES5 core plus common ES6+ features used across real-world benchmarks (`let`/`const`, arrow functions, classes, TypedArrays, `ArrayBuffer`/`DataView`, `Map`/`Set`, `RegExp` with DFA + backtracking fallback, `JSON`, `Date`, `Math`, `Error`, exceptions, closures, prototypes, getters/setters). Newer language features such as `async`/`await`, generators, `Proxy`/`Reflect`, `BigInt`, ES modules, and full `Intl` are not yet wired into v3.
- **LexWeb browser integration.** LexJS v3 currently runs as a standalone engine in `lexjs/`. The [LexWeb](LEXWEB.md) browser still uses the older `lexweb/js/` v2 engine while the ~14K LOC of Web/DOM API bindings (`web_api.lxl`, Canvas, WebCrypto, IndexedDB, CSSOM) are migrated onto `lexjs/`, after which the legacy v2 engine will be removed.
- **No Tier-2 optimizing JIT yet.** Long-running numeric kernels and allocation-latency benchmarks (`SplayLatency`) are bounded by the single-pass baseline JIT and stop-the-world Major GC.

## More documentation

- [LexWeb](LEXWEB.md) — the clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
