# LexJS

**A clean-room ES6–ES2023 JavaScript engine written in 100% pure Lexell — ~44,200 lines of code, a 2.1 MB standalone CLI, and a two-tier non-SSA x86-64 JIT (Tier-1 baseline + Tier-2 unboxed/AVX2 loop optimizer + native RegExp JIT) that runs 4.0× faster than QuickJS and 2.6× faster than V8 `--jitless` on Octane 2.0.**

LexJS (v3) is built from first principles around modern Linux `x86-64-v3` hardware. Following the same non-SSA philosophy as Lexell's own `lxlc` compiler, it pairs an AST-less single-pass bytecode compiler (with lazy top-level function pre-parsing) with a 4 GB virtual pointer cage, generational garbage collection, hardware-aligned inline caches, a single-pass Tier-1 baseline JIT with value-record scalar replacement and LBBV-style cold-branch stubs, a non-SSA Tier-2 unboxed inner-loop optimizer with forward `Fact`-pass bounds-check elimination and 4-wide AVX2/FMA3 vectorization, and a native `x86-64` RegExp JIT under strict `W^X` memory protection.

> **Status.** LexJS v3 lives in [`lexjs/`](lexjs/) and passes **17/17 Octane 2.0**, **26/26 SunSpider 1.0.2**, **20/20 Speedometer 3.1** (Score **9.37** / `106.74 ms` geomean integrated with [LexWeb](LEXWEB.md)), the full **ES6–ES2023** test suite, and the embedding/GC safety suite with zero detected memory leaks (`LXL_CHECK=1`). See [Current status & limitations](#current-status--limitations).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS v3 codebase size vs QuickJS and V8, plus Octane 2.0 score and SunSpider 1.0.2 total time" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

## What makes it different

- **Fast without an SSA IR.** At a fixed **3.8 GHz** clock (turbo boost off, eliminating thermal variance), LexJS scores **14,180** geomean on **Octane 2.0 (17/17)** — **4.01× faster than QuickJS** (`3,540`, winning **17/17**) and **2.56× faster than V8 `--jitless`** (`5,549`, winning **12/17**), reaching **26.5× QuickJS / 95% of V8 JIT** on `Box2D` (`123,620`) and **6.6× QuickJS / 36% of V8 JIT** on `NavierStokes` (`16,669`). On **SunSpider 1.0.2 (26/26)**, LexJS finishes in **190.3 ms** total — **2.38× faster than QuickJS** (`452.0 ms`, winning **26/26**), **1.77× faster than V8 `--jitless`** (`336.6 ms`, winning **21/26**), and faster than full **V8 JIT** on **8 of 26** tests.
- **Compact, readable codebase.** The entire core engine — NaN-boxed value representation, 4 GB pointer-cage GC, single-pass ES6–ES2023 compiler, bytecode VM, Tier-1 x86-64 JIT, non-SSA Tier-2 unboxed/AVX2 loop optimizer, x86-64-v3/AVX2/FMA3 assembler, native RegExp JIT, backtracking RegExp engine, and JSON parser — is **44,243 lines of pure Lexell** across 11 files, compiling to a **2.1 MB** native CLI executable with no C++ or LLVM dependency.
- **Zero-AST single-pass compilation with lazy parsing.** JavaScript source compiles directly to 32-bit register+accumulator bytecode in one pass without building an intermediate syntax tree, while cold top-level function bodies are pre-scanned lazily and compiled on first invocation (`CodeLoad` 33,532).
- **Non-SSA Tier-2 loop optimizer & 4-wide AVX2/FMA3 vectorization.** Hot inner loops compile directly from bytecode into unboxed `int32`/`float64` x86-64 machine code with register allocation, LICM array/invariant hoisting, bytecode-level `FlatLoop` inlining, a forward `Fact` pass for preheader bounds-check & overflow elimination, and a transactional straight-line 4-wide AVX2 + FMA3 vectorizer (`NavierStokes` +63%, `Float64Array` & dense JS `Array` kernels).
- **Adaptive semi-space nursery GC.** The 16 MiB nursery is split into two 8 MiB semi-spaces with a pause-friendly **1.5 MiB** default budget (adaptively growing to **2 MiB** when survival is low). Moderate-survival young objects are copied once into the to-space and aged before promotion, while very low/high-survival workloads take a fast one-space full-promotion path; closures, environments, TypedArrays, ArrayBuffers, and schema prototypes are pretenured so LexJS fast paths never see nursery-resident versions. Old→nursery card edges stay remembered across aging, the Major-GC threshold scales with `maxHeapBytes`, and all-primitive arrays skip transitive scanning.
- **Cached string hashing.** Heap strings and interned symbols cache their FNV-1a byte hash in `HeapString.hash` / `Heap.symHashes` on first use, resetting on rope flatten, slot reuse, and sweep. This removes repeated full-string hashing for `Map`/`Set` keys and dense property/string workloads.
- **Modern ES6–ES2023 JavaScript & UTF-16 strings.** Supports classes (`extends`, `super`, `#private` fields/methods, static blocks), arrow functions, destructuring, template literals, spread/rest, `?.`, `??`, `**`, `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` + microtask queue, `Proxy`/`Reflect`, generators (`function*`/`yield`/`yield*`), `async`/`await`/`for await`, ES modules (`import`/`export`/`import()`/`import.meta`), opt-in UTF-16 `HSTR_UTF8` strings with an O(1) cursor cache, and the ES6–ES2023 standard library.
- **Strict `W^X` & zero-leak verified.** Both JS and RegExp JIT code pages are never simultaneously writable and executable (strict `RW` ↔ `RX` `mprotect` transitions), and the moving generational garbage collector is verified with zero leaks under Lexell's `LXL_CHECK=1` allocator checker even with a 2 KB torture-test Nursery.

## Benchmarks

Measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` at a **fixed 3.8 GHz clock** (CPU turbo boost disabled to eliminate thermal throttling variance) via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (19 December 2026). All four engines ran on the same machine at the same fixed clock with the same unmodified benchmark suites:

- **LexJS v3** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (2.1 MB binary / 2.0 MB stripped, 3-run median)
- **QuickJS** — Fabrice Bellard's QuickJS (`2026-06-04`, C bytecode interpreter)
- **V8 `--jitless`** — Node.js `v26.14.0` running V8's Ignition bytecode interpreter without JIT
- **V8 JIT** — Node.js `v26.14.0` running V8's full multi-tier optimizing JIT (Sparkplug + Maglev + TurboFan) as the reference ceiling

> **Engine revision note.** The reference table was recorded on 19 December 2026. The adaptive semi-space Nursery/GC pacing and cached string-hash work merged afterward were verified at the same fixed 3.8 GHz clock; they reduce GC collections/minor-GC time (e.g. `PdfJS` minor collections ~63→~50) and improve `Splay` (~+10% in a 3-round pinned-core comparison), while suite-level Octane and SunSpider totals remain within the machine's ~1–2% run-to-run noise.

### Headline summary (fixed 3.8 GHz)

| Suite | Metric | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS vs QuickJS | LexJS vs V8 `--jitless` |
|---|---|---:|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher is better) | **14,180** | 3,540 | 5,549 | 72,523 | **4.01× faster** (17/17 wins) | **2.56× faster** (12/17 wins) |
| **SunSpider 1.0.2** (26/26) | Total median ms (lower is better) | **190.3 ms** | 452.0 ms | 336.6 ms | 154.4 ms | **2.38× faster** (26/26 wins) | **1.77× faster** (21/26 wins) |

### Octane 2.0 (17/17 passing — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS v3 | QuickJS | V8 `--jitless` | V8 JIT | LexJS / QuickJS | LexJS / V8 `--jitless` |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **13,821** | 1,399 | 2,019 | 50,793 | **9.88×** | **6.85×** |
| `DeltaBlue` | **8,708** | 1,189 | 2,067 | 106,543 | **7.32×** | **4.21×** |
| `Crypto` | **11,116** | 1,304 | 1,562 | 49,890 | **8.52×** | **7.12×** |
| `RayTrace` | **13,046** | 2,471 | 5,055 | 130,460 | **5.28×** | **2.58×** |
| `EarleyBoyer` | **17,356** | 3,247 | 7,881 | 93,734 | **5.35×** | **2.20×** |
| `RegExp` | **1,193** | 447 | 2,875 | 11,670 | **2.67×** | 0.41× |
| `Splay` | **5,802** | 4,849 | 9,046 | 47,900 | **1.20×** | 0.64× |
| `SplayLatency` | **17,351** | 12,756 | 18,237 | 121,432 | **1.36×** | 0.95× |
| `NavierStokes` | **16,669** | 2,542 | 2,169 | 46,801 | **6.56×** | **7.69×** |
| `PdfJS` | **7,535** | 6,223 | 10,438 | 74,552 | **1.21×** | 0.72× |
| `Mandreel` | **7,568** | 1,169 | 1,311 | 65,383 | **6.47×** | **5.77×** |
| `MandreelLatency` | **28,816** | 9,015 | 8,595 | 89,021 | **3.20×** | **3.35×** |
| `Gameboy` | **29,482** | 8,705 | 9,508 | 127,035 | **3.39×** | **3.10×** |
| `CodeLoad` | **33,532** | 19,161 | 47,489 | 48,056 | **1.75×** | 0.71× |
| `Box2D` | **123,620** | 4,661 | 5,290 | 129,584 | **26.52×** | **23.37×** |
| `zlib` | **10,575** | 2,067 | 2,351 | 108,149 | **5.12×** | **4.50×** |
| `Typescript` | **29,420** | 16,711 | 25,430 | 109,072 | **1.76×** | **1.16×** |
| **Geomean** | **14,180** | **3,540** | **5,549** | **72,523** | **4.01×** | **2.56×** |

### SunSpider 1.0.2 (26/26 passing — fixed 3.8 GHz, median of 3 runs, lower ms is better)

Tests marked with `★` are faster than full **V8 JIT** as well as QuickJS and V8 `--jitless`:

| Benchmark | LexJS v3 (ms) | QuickJS (ms) | V8 `--jitless` (ms) | V8 JIT (ms) | Speedup vs QuickJS |
|---|---:|---:|---:|---:|---:|
| `3d-cube` | **9.99** | 16.61 | 20.18 | 7.54 | **1.66×** |
| `3d-morph` | **8.27** | 13.85 | 16.89 | 7.96 | **1.67×** |
| `3d-raytrace` | **10.88** | 13.08 | 16.16 | 8.61 | **1.20×** |
| `access-binary-trees` ★ | **1.31** | 8.88 | 5.79 | 2.26 | **6.76×** |
| `access-fannkuch` | **6.70** | 33.24 | 34.92 | 6.09 | **4.96×** |
| `access-nbody` ★ | **4.20** | 15.62 | 17.70 | 5.30 | **3.72×** |
| `access-nsieve` ★ | **4.13** | 17.00 | 10.26 | 6.89 | **4.12×** |
| `bitops-3bit-bits-in-byte` | **1.21** | 8.13 | 6.66 | 0.94 | **6.71×** |
| `bitops-bits-in-byte` ★ | **1.50** | 12.90 | 13.27 | 1.51 | **8.60×** |
| `bitops-bitwise-and` | **3.66** | 7.93 | 13.66 | 1.54 | **2.17×** |
| `bitops-nsieve-bits` ★ | **2.78** | 12.92 | 20.45 | 7.88 | **4.65×** |
| `controlflow-recursive` ★ | **0.79** | 6.02 | 6.25 | 1.38 | **7.63×** |
| `crypto-aes` | **9.79** | 13.53 | 14.55 | 7.40 | **1.38×** |
| `crypto-md5` | **4.48** | 6.47 | 6.58 | 2.04 | **1.44×** |
| `crypto-sha1` | **2.69** | 6.54 | 6.73 | 2.41 | **2.43×** |
| `date-format-tofte` | **11.54** | 25.06 | 11.14 | 7.71 | **2.17×** |
| `date-format-xparb` | **11.97** | 15.20 | 6.25 | 7.20 | **1.27×** |
| `math-cordic` ★ | **2.83** | 17.99 | 16.71 | 6.02 | **6.35×** |
| `math-partial-sums` ★ | **5.84** | 9.64 | 12.75 | 10.80 | **1.65×** |
| `math-spectral-norm` | **1.66** | 7.62 | 8.64 | 1.22 | **4.58×** |
| `regexp-dna` | **7.36** | 79.63 | 9.87 | 3.98 | **10.82×** |
| `string-base64` | **7.70** | 12.40 | 7.73 | 6.91 | **1.61×** |
| `string-fasta` | **10.95** | 19.50 | 11.72 | 8.10 | **1.78×** |
| `string-tagcloud` | **21.91** | 23.27 | 14.65 | 9.98 | **1.06×** |
| `string-unpack-code` | **27.01** | 39.04 | 18.92 | 14.43 | **1.45×** |
| `string-validate-input` | **9.15** | 9.97 | 8.18 | 8.31 | **1.09×** |
| **Total** | **190.3 ms** | **452.0 ms** | **336.6 ms** | **154.4 ms** | **2.38×** |

### Where others are ahead

- **Full V8 JIT (`72,523` Octane geomean, `154.4 ms` SunSpider)** remains ~5.1× faster than LexJS on Octane because V8 applies whole-function sea-of-nodes SSA optimization, interprocedural escape analysis, and concurrent/incremental GC across millions of lines of C++. LexJS narrows that gap substantially on numeric/physics kernels (`Box2D` **95%** of V8 JIT, `NavierStokes` **36%**, `MandreelLatency` **32%**) and beats V8 JIT on **8/26** short-lived SunSpider scripts where instant compilation wins.
- **Heavy regular expressions (`RegExp`, `regexp-dna`)**: LexJS's native x86-64 RegExp JIT (`js_regex_jit.lxl`) beats QuickJS by **2.67×** on Octane `RegExp` and **10.82×** on `regexp-dna`, while trailing V8's multi-pass Irregexp compiler on complex backtracking/alternation patterns.
- **Allocation-heavy & string/date microbenchmarks (`Splay`, `PdfJS`, `date-format-xparb`, `string-unpack-code`)**: Incremental Old-Gen GC tuning keeps `SplayLatency` ahead of QuickJS (`17,351` vs `12,756`, close to V8 `--jitless` `18,237`), and inline caches for properties of built-in function objects (`Date.dayNames`, `String.fromCharCode`), short-string and inherited-method `obj[key]` lookups, and pooled rope slots took `date-format-xparb` from `23.07 ms` to `11.97 ms` (now ahead of QuickJS) and `string-base64` from `12.01 ms` to `7.70 ms`. V8's generational/concurrent collector and flat-string fast paths remain ahead on `Splay` throughput, `date-format-xparb`, and `string-unpack-code`.

## How it works

LexJS is structured as a short, predictable two-tier execution pipeline with **no AST and no SSA IR**:

```mermaid
flowchart LR
    src["JavaScript Source"] --> comp["Single-Pass Compiler<br/>(js_compile.lxl — no AST, lazy fns)"]
    comp --> bc["32-bit Register + Accumulator<br/>Bytecode & 64B ICs (js_bc.lxl)"]
    bc --> vm["Tier-0 Interpreter<br/>(js_vm.lxl — warms ICs & hotness)"]
    vm -->|"hot function"| jit["Tier-1 Sparkplug-Lite JIT<br/>(js_jit.lxl — VRSR, inlining, LBBV stubs)"]
    jit -->|"hot inner loop"| t2["Tier-2 Non-SSA Loop JIT<br/>(js_t2_loop.lxl — Fact-BCE, LICM, AVX2/FMA3)"]
    vm -->|"RegExp"| rejit["Native x86-64 RegExp JIT<br/>(js_regex_jit.lxl — AVX2 scan)"]
    t2 -->|"strict W^X RW→RX"| arena["Hot / Cold x86-64 Arena<br/>(scalar + 8-way AVX2 PICs)"]
    jit --> arena
    vm --- cage["4 GB Pointer Cage & Generational GC<br/>(Adaptive Semi-Space Nursery + Bitmap Old Gen + Cached String Hashes)"]
    arena --- cage

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class src cSlate
    class comp,bc cBlue
    class vm cPurple
    class jit,t2,rejit,arena cGreen
    class cage cTeal
```

Key design choices:

1. **Dual-Bank 64-bit NaN-boxing & inline/UTF-16 strings (`js_val.lxl`, `js_cage.lxl`)** — Every JavaScript value fits in 8 bytes: full IEEE-754 `f64` doubles, signed 32-bit integers, booleans/`null`/`undefined`, 0–6 byte inline strings (stored directly inside the 64-bit value with zero heap allocation, including embedded NULs), and 32-bit byte offsets into the 4 GB pointer cage. Heap strings support fast ASCII/raw-Latin-1 and opt-in UTF-16 `HSTR_UTF8` indexing with an O(1) cursor cache, plus lazily cached FNV-1a hashes for heap strings and interned symbols.
2. **4 GB virtual pointer cage & adaptive generational GC (`js_cage.lxl`)** — Heap objects live inside a single `MAP_NORESERVE` 4 GB virtual reservation addressed by 32-bit offsets (`[r14 + u32_off]`). Short-lived objects bump-allocate in a semi-space Nursery (two 8 MiB halves; adaptive 1.5–2 MiB active budget): moderate-survival infants are copied to to-space and aged once, then promoted; high/low-survival collections use the fast one-space full-promotion path. Pretenured closures/environments/TypedArrays/ArrayBuffers/prototypes stay out of the Nursery so JIT fast paths remain available, and Old→Nursery card edges are re-dirtied when survivors remain. Survivors promote into non-moving **32-byte and 64-byte paired Old-Gen cells** swept via `tzcnt` bitmaps and tracked by a **512-byte card table** write barrier; Major-GC thresholds scale with `maxHeapBytes` (1–4 MiB-old-cell floor). Large TypedArrays (`>= 1024` elements) allocate directly in Old Gen, `SCHEMA_ARRAY` cells carry `ARRAY_ALL_PRIM` so GC skips all-numeric arrays (and no longer queues them for transitive scanning), long string concatenations use iterative lazy ropes, and overflow/drain card scans use unrolled inline user-object fast paths.
3. **Hidden classes, own-method ICs & scalar/AVX2 polymorphic caches (`js_bc.lxl`, `js_jit.lxl`)** — Object shapes transition through hidden-class schemas (falling back to SwissTable dictionaries for large dynamic maps, with structured 512-prop companion bags on closures). Property and method sites hold cache-line-aligned 64-byte `ICDescriptor64` entries: monomorphic, own-method (`IC_FLAG_METH_OWN`), and 2–4-way polymorphic sites compile to compact inline scalar checks, wider polymorphic sites use a single **8-way AVX2 `vpcmpeqd`/`vpmovmskb`** parallel schema match, and megamorphic lookups/stores/transitions hit direct-mapped `megaProp` / `megaMeth` / `megaTrans` caches with zero runtime bridge calls.
4. **Single-pass Tier-1 Sparkplug-Lite JIT with VRSR & LBBV cold-branch stubs (`js_jit.lxl`)** — Hot functions compile directly from bytecode to native `x86-64-v3` machine code in one pass with overlapping zero-copy register windows, depth-2 mid-size method/direct inlining, `Class.create()` direct constructor forwarding, final-shape `OP_NEW_CALL` leaf constructor inlining, **Value-Record Scalar Replacement (VRSR)** (eliminating short-lived vector/color allocations into GC-traced stack slots), 256-slot `TypeCtx` + `R12` shape-CSE, LBBV-style cold-branch stubs, and a **two-cursor hot/cold code arena**.
5. **Non-SSA Tier-2 Optimizing Loop JIT (`js_t2_loop.lxl`, `x64_v3.lxl`)** — Pure hot inner loops compile directly from bytecode (with `FlatLoop` bytecode-level inlining of monomorphic methods, direct calls, and hardware `Math.*` intrinsics) into register-allocated unboxed `int32`/`float64` x86-64 machine code with LICM hoisting of arrays/TypedArrays/properties/globals, a forward linear **`Fact` pass** (64-bit preheader trip-count proofs, overflow-free `UnitIv` increments, grouped bounds-check elimination, preheader dense-array kind hoisting, and `movsd+ucomisd` FP loads), and a **transactional 4-wide AVX2 + FMA3 straight-line vectorizer** with runtime alias checks and exact atomic deoptimization back to Tier-1.
6. **Native x86-64 RegExp JIT (`js_regex_jit.lxl`, `js_regex_bt.lxl`)** — Compiles regular expressions to native `x86-64` code with AVX2 32-byte/cycle first-byte scanning and 4-byte DWORD literal coalescing, backed by a linear-time DFA and backtracking fallback for backreferences and lookarounds.

## Codebase & footprint

The standalone CLI binary is **2.1 MB** (`2.0 MB` stripped, `lxlc -O`) compared to **2.9 MB** stripped for QuickJS (`qjs`) and **146 MB** for Node.js `v26.14.0` (V8 + ICU + libuv). Across source lines of code (excluding tests and third-party dependencies):

| Engine | Core source LOC | Files | Relative size | Octane 2.0 (3.8 GHz) | Octane / 1K LOC |
|---|---:|---:|---:|---:|---:|
| **LexJS v3** (`lexjs/*.lxl`, 2-tier JIT + RegExp JIT) | **44,243** | **11** | **1.0×** | **14,180** | **320** |
| **QuickJS** (`2026-06-04`, core `.c`/`.h`, no JIT) | 82,256 *(133,771 w/ `intl/`)* | 15 | 1.9× *(3.0×)* | 3,540 | 43 |
| **V8** (`src/` + `include/`, x64 JS-only, excl. `wasm/` & other arches) | 1,334,748 | 2,912 | 30.2× | 5,549 (`--jitless`) / 72,523 (JIT) | 4.2 / 54 |
| **V8** (`src/` + `include/`, all targets + WebAssembly) | 1,936,216 | 3,410 | 43.8× | 5,549 (`--jitless`) / 72,523 (JIT) | 2.9 / 37 |

For scale, V8's `src/regexp/` subsystem alone (**50,225 LOC**) is larger than the entire LexJS v3 engine (**44,243 LOC**), `src/maglev/` alone is **124,732 LOC** (`2.8×`), and `src/compiler/` alone is **356,628 LOC** (`8.1×`).

### LexJS v3 module breakdown (**44,243 LOC** across 11 pure-Lexell files)

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 248 | Dual-Bank 64-bit NaN-boxed `JsVal` and 0–6B inline strings |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 436 | Fast native `JSON.parse` / `JSON.stringify` implementation |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 519 | 32-bit bytecode ISA and 64-byte `ICDescriptor64` layout |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking RegExp AST parser & engine (backreferences & lookarounds) |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 691 | `x86-64-v3` (SSE2 / AVX2 / FMA3 / BMI2) machine-code emitter |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 1,133 | Native `x86-64` RegExp JIT with AVX2 scanning & `W^X` code arena |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 4,011 | 4 GB pointer cage, adaptive semi-space Nursery + aging/tenuring, bitmap Major GC, card table, cached string hashes, hidden classes, SwissTables, UTF-16/ropes |
| [`lexjs/js_t2_loop.lxl`](lexjs/js_t2_loop.lxl) | 5,167 | Non-SSA Tier-2 unboxed loop JIT: LICM, `FlatLoop` inlining, `Fact`-pass BCE, 4-wide AVX2/FMA3 vectorizer |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 6,790 | Single-pass AST-less ES6–ES2023 compiler with lazy function pre-parsing & ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 11,529 | Tier-1 x86-64 JIT, strict `W^X` arena, scalar/AVX2 PICs, depth-2 inlining, VRSR, LBBV cold stubs |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 13,304 | Tier-0 bytecode interpreter, IC pre-warmer, ES6–ES2023 built-ins, O(1) Map/Set, Promises, generators, modules |
| **Core engine total** | **44,243** | **11 pure-Lexell modules** (+ 118 LOC CLI) |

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
./lexjs/out/lexjs-cli --t2-trace path/to/script.js    # inspect Tier-2 loop & AVX2 vectorization stats
```

### Diagnostics

- VM-generated errors (`TypeError`, `RangeError`, `SyntaxError`, …) are real `Error` objects with `name`, `message` and `stack`.
- Function headers record their source URL and 1-based line/column, so `Error.stack` (for `new Error(...)`, VM errors and stack overflows) and uncaught error messages report frames such as:
  ```
  at innerDiag (https://app.example.test/static/app.js:12:3)
  at outerDiag (https://app.example.test/static/app.js:17:3)
  ```
- Classic web scripts use the current `<script src>` URL (CAS-cached bytecode keeps line/column and is tagged with the evaluating script URL); ES modules use their module URL; standalone `eval` uses `<eval>`.
- Set `LEXJS_TRACE_ERRORS=1` to print a stack trace to stderr when an exception is **caught** by page code (otherwise swallowed errors only appear as the page reports them). Embedders can also set `vm.traceErrors = true`; the last trace is kept in `vm.lastTrace`.

### Run the verification & GC stress suites

```sh
# ES6-ES2023 suite: syntax, classes, Symbol/Map/Set/Promise/Proxy, generators, async/await, ES modules, Speedometer 3.1 regressions
./lexell/compiler/out/lxlc -O -o lexjs/out/test_es6 lexjs/tests/test_es6.lxl
LXL_CHECK=1 ./lexjs/out/test_es6

# Milestone 1: NaN-boxing, 4 GB cage, moving Nursery GC, Old-Gen bitmap sweep, ropes
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m1 lexjs/tests/test_v3_m1.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m1

# Milestone 2: Tier-0 bytecode compiler, closures, prototypes, exceptions
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m2 lexjs/tests/test_v3_m2.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m2

# Milestone 3: Tier-1 JIT, Tier-2 loop JIT, VRSR, Fact-BCE & AVX2/FMA3 vectorization, 2 KB Nursery GC torture test, string hash caching, aging/adaptive nursery tests
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_m3 lexjs/tests/test_v3_m3.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_m3

# Embedding & safety suite: host objects, DOM hooks, re-entrant JIT, quota, ArrayBuffer GC, OOM
./lexell/compiler/out/lxlc -O -o lexjs/out/test_v3_embed lexjs/tests/test_v3_embed.lxl
LXL_CHECK=1 ./lexjs/out/test_v3_embed
```

### Reproduce the public benchmarks

```sh
# Fetch SunSpider 1.0.2, Octane 2.0, and QuickJS (one-time)
./lexweb/benchmarks/fetch_suites.sh

# Build lexweb/out/lexjs-cli and run all 4 engines (disable CPU boost for reproducible fixed-clock runs)
mkdir -p lexweb/out
./lexell/compiler/out/lxlc -O -o lexweb/out/lexjs-cli lexjs/cli/lexjs_cli.lxl
python3 lexweb/benchmarks/run_js_bench.py --suite all --engines lexjs quickjs v8-jitless v8-jit --runs 3
```

## Current status & limitations

- **Platform requirement.** LexJS targets **Linux `x86-64-v3`** (CPUs with AVX2/FMA3/BMI2, roughly Intel Haswell 2013 / AMD Excavator 2015 or newer) and uses Linux `mmap`/`mprotect` for its 4 GB virtual cage and `W^X` JIT arenas.
- **ECMAScript coverage.** Full ES5 through ES2023 core syntax & standard library: `let`/`const`, arrow functions, destructuring, template literals, spread/rest, `?.`, `??`, `**`, classes (`extends`, `super`, `#private`, static blocks), `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` + microtasks, `Proxy`/`Reflect`, generators (`function*`/`yield`/`yield*`), `async`/`await`/`for await`, ES modules (`import`/`export`/`import()`/`import.meta`), `TypedArray`/`ArrayBuffer`/`DataView`, UTF-16 strings, `RegExp` (JIT + DFA + backtracking), `JSON`, `Date`, `Math`, `Error`. Remaining gaps include `BigInt`, full `Intl` collation/formatting, `WeakRef`/`FinalizationRegistry`, and `SharedArrayBuffer`/`Atomics`.
- **LexWeb browser integration.** LexJS v3 powers [LexWeb](LEXWEB.md) and passes **20/20 Speedometer 3.1** workloads at **Score 9.37** (`106.74 ms` geomean, `2.09×` of Chromium V8 `--jitless`), backed by O(1) GC-safe `Map`/`Set`/`WeakMap`/`WeakSet` hashing and Tier-1 inline `typeof`/`===`/`Object.is`/`Array.isArray` fast paths.
- **No SSA IR or concurrent GC.** Hot numeric loops are optimized through the non-SSA Tier-2 loop JIT (with Fact-BCE and 4-wide AVX2/FMA3 vectorization), while whole-function SSA optimizations and concurrent/incremental Old-Gen marking remain future work.

## More documentation

- [LexWeb](LEXWEB.md) — the clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
