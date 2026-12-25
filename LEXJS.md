# LexJS

**A clean-room ES6–ES2023 JavaScript engine written in 100% pure Lexell — ~74,100 lines of code, a 3.3 MB standalone CLI, and a two-tier optimizing x86-64 JIT (Tier-1 baseline + Tier-2 SSA/sea-of-nodes compiler with nested-frame inlining & Sticky-Immix GC + native RegExp JIT) that beats full V8 JIT on SunSpider 1.0.2 (`0.95×`) and the 28-Oracle suite (`0.99×`), runs 8.0× faster than QuickJS and 5.1× faster than V8 `--jitless` on Octane 2.0 (`37,030` / `38.4%` of V8 JIT), and 17.3× faster than QuickJS on AreWeFastYet.**

LexJS (v5) is built from first principles around modern Linux `x86-64-v3` hardware. It pairs an AST-less single-pass bytecode compiler (with lazy top-level function pre-parsing) with a 4 GB virtual pointer cage, a **single Sticky-Immix non-copying generational garbage collector** (incremental tri-color Major GC with native x86-64 FIFO prefetch marking and an L1i hole-ring fast refill stub), hardware-aligned inline caches, a single-pass Tier-1 baseline JIT, a **Tier-2 optimizing SSA JIT** (dual-entry register-passing ABI, depth 1–3 nested-frame general CFG inlining, cross-frame `VirtualObj` scalar replacement, backward-scan register allocation with 5 callee-saved GPRs + 14 XMMs, `ToInt32` wrapping-add, bounds-check elimination, and cold-branch caller-save splitting), and a native `x86-64` RegExp JIT — all under strict dual-mapped `memfd_create` **`W^X`** (`0` `mprotect` calls in both L2 and GC x64 emitters).

> **Status.** LexJS v5 lives in [`lexjs/`](lexjs/) and passes **17/17 Octane 2.0**, **26/26 SunSpider 1.0.2**, **14/14 AreWeFastYet**, **28/28 unified C+V8+LexJS oracles** (exact checksums), **20/20 Speedometer 3.1** (integrated with [LexWeb](LEXWEB.md)), the full **ES6–ES2023** test suite, **32/32** differential checks vs Node.js, **500/500** fuzz loops (`bad=0`), and the embedding/GC safety suite with zero detected memory leaks (`LXL_CHECK=1`). See [Current status & limitations](#current-status--limitations).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS v5 codebase size vs QuickJS and V8, plus Octane 2.0, SunSpider 1.0.2, and AreWeFastYet results" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

## What makes it different

- **Beats V8 JIT on SunSpider & 28-Oracle; reaches 38.4% of V8 JIT on Octane.** Measured on **25 December 2026** (all runs serialized via `flock`), LexJS v5 scores **37,030** geomean on **Octane 2.0 (17/17)** — **8.04× faster than QuickJS** (`4,606`, winning **17/17**), **5.14× faster than V8 `--jitless`** (`7,209`, winning **16/17**), and **38.4% of full V8 JIT** (`96,388`), peaking at **68.4% of V8 JIT** on `Richards` (`43,976`), **66.7%** on `NavierStokes` (`40,068`), **58.6%** on `Crypto` (`37,584`), and **58.4%** on `CodeLoad` (`37,086`). On **SunSpider 1.0.2 (26/26)**, LexJS finishes in **131.7 ms** — **faster than full V8 JIT** (`138.7 ms`, **18/26 wins**), **2.70× faster than QuickJS** (`355.5 ms`, **25/26 wins**), and **2.03× faster than V8 `--jitless`** (`267.3 ms`, **22/26 wins**). On **AreWeFastYet (14/14)**, LexJS hits **8.55 ms** geomean (**17.29× QuickJS**, **11.04× V8 `--jitless`**, **1.59× V8 JIT** — matching V8 on `Mandelbrot` `1.03×` and `Json` `1.05×`).
- **2.7× faster than LexJS v3 while staying 18× smaller than V8.** Upgrading from LexJS v3 (`13,713` Octane, `190.7 ms` SunSpider) to LexJS v5 (`37,030` Octane, `131.7 ms` SunSpider) delivered **+170% on Octane** (`Richards` 3.4×, `DeltaBlue` 3.9×, `Box2D` 4.8×, `zlib` 4.4×, `Mandreel` 3.9×, `RegExp` 4.3×, `Splay` 3.2×, `PdfJS` 3.1×) and **−31% on SunSpider**, then deleted the legacy Tier-2 loop optimizer (`js_t2_loop.lxl`, −6,825 LOC) and legacy semi-space copying nursery (−3,627 LOC) to converge on a clean two-tier architecture of **74,078 core LOC** across 12 pure-Lexell modules (**3.3 MB** stripped CLI).
- **Two-tier JIT with Nested-Frame General SSA Inlining & Cross-Frame Scalar Replacement.** Hot functions promote via OSR or dual-entry register-passing ABI into LexJS v5's declarative table-driven L2 SSA optimizer (`js_l2.lxl`). Acyclic multi-block callees (with arbitrary forward branches, property writes, `this`, and nested mono/2–3-way poly calls) inline **1–3 levels deep** (`L2InlineFrame` snapshot chains + `Vm.execNestedDeopt`, zero Tier-1 return-trampoline hacks). Escape analysis runs across inlined frame boundaries so shared `VirtualObj` allocations eliminate completely into registers/stack slots while preserving exact `===` identity and mutations on GC-safe deoptimization.
- **Backward-scan register allocation with 5 callee-saved GPRs + 14 XMMs.** An O(N) backward-scan allocator assigns across **all 10 free GPRs** (`RSI`, `RDI`, `R13`, `R12`, `RBP` callee-saved; `R8`, `R9`, `RCX`, `RDX`, `RAX` caller-saved) and **14 XMMs** (`XMM2..XMM15`), with cold-branch caller-save splitting, `ToInt32` wrapping-add lowering, compare-branch fusion, and zero-bail `L2_LD_PROP_COLD` / `L2_TYPEOF` / `L2_IN` / `L2_INSTANCEOF` paths.
- **Single Sticky-Immix Non-Copying Nursery + Incremental Tri-Color Major GC.** All young objects bump-allocate in `IMMIX_BASE..IMMIX_END` (`512 MiB` virtual `MAP_NORESERVE`, 32 KiB blocks × 256 B lines) with a shared ~25-instruction L1i **hole-ring fast refill stub** (`copied=0, promoted=0`). Sticky Minor GC traces dirty 512 B cards via AVX2 zero-skip without copying or rewriting pointers; Incremental Major GC uses dual Major bitmaps, mid-nursery pre-cleaning, and a **native x86-64 FIFO mark drain with 8-ahead `prefetcht0`** (`Splay` max sticky pause `1 ms`, max remark pause `0 ms`).
- **Strict `W^X` (zero `mprotect` in L2/GC) & zero-leak verified.** L2 JIT, GC x64 helpers, and the L1i hole-ring stub use dual-mapped `memfd_create` `RW`/`RX` arenas (`0` `mprotect` calls in both `js_l2.lxl` and `js_gc_x64.lxl`), and every milestone is verified under `LXL_CHECK=1`, `32/32` differential tests, `500/500` fuzz loops, and exact V8 `Box2D` physics parity (`B2D n=52 sx=-110.028578 sy=246.553788`).

## Benchmarks

Measured on an **AMD Ryzen 7 8745HS** running Linux `x86_64` via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (25 December 2026, serialized with `flock`). All four engines ran on the same machine with the same unmodified benchmark suites:

- **LexJS v5** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (3.4 MB binary / 3.3 MB stripped, commit `91ed4bcf` / Wave 9)
- **QuickJS** — Fabrice Bellard's QuickJS (`2026-06-04`, C bytecode interpreter)
- **V8 `--jitless`** — Node.js `v26.14.0` running V8's Ignition bytecode interpreter without JIT
- **V8 JIT** — Node.js `v26.14.0` running V8's full multi-tier optimizing JIT (Sparkplug + Maglev + TurboFan) as the reference ceiling

### Headline summary

| Suite | Metric | LexJS v5 | QuickJS | V8 `--jitless` | V8 JIT | vs QuickJS | vs V8 `--jitless` | vs V8 JIT |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **37,030** | 4,606 | 7,209 | 96,388 | **8.04× faster** (17/17) | **5.14× faster** (16/17) | **38.4%** |
| **SunSpider 1.0.2** (26/26) | Total median ms (lower ↓) | **131.7 ms** | 355.5 ms | 267.3 ms | 138.7 ms | **2.70× faster** (25/26) | **2.03× faster** (22/26) | **0.95× (faster!)** |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **8.55 ms** | 147.85 ms | 94.40 ms | 5.37 ms | **17.29× faster** (14/14) | **11.04× faster** (14/14) | **1.59×** |
| **28-Oracle** (28/28 exact) | Geomean vs V8 / C (lower ↓) | — | — | — | — | — | — | **0.99× V8 / 2.80× C** |

### Octane 2.0 (17/17 passing — higher score is better)

| Benchmark | LexJS v5 | QuickJS | V8 `--jitless` | V8 JIT | LexJS / QuickJS | LexJS / V8 `--jitless` | % of V8 JIT |
|---|---:|---:|---:|---:|---:|---:|---:|
| `Richards` | **43,976** | 1,841 | 2,641 | 64,338 | **23.89×** | **16.65×** | **68.4%** |
| `DeltaBlue` | **52,154** | 1,559 | 2,638 | 147,926 | **33.45×** | **19.77×** | 35.3% |
| `Crypto` | **37,584** | 1,751 | 2,013 | 64,179 | **21.46×** | **18.67×** | **58.6%** |
| `RayTrace` | **69,633** | 3,233 | 6,974 | 168,865 | **21.54×** | **9.98×** | 41.2% |
| `EarleyBoyer` | **51,242** | 4,183 | 10,590 | 134,225 | **12.25×** | **4.84×** | 38.2% |
| `RegExp` | **5,694** | 601 | 3,953 | 15,410 | **9.47×** | **1.44×** | 37.0% |
| `Splay` | **19,803** | 6,364 | 11,694 | 61,852 | **3.11×** | **1.69×** | 32.0% |
| `SplayLatency` | **38,776** | 16,394 | 21,773 | 154,513 | **2.37×** | **1.78×** | 25.1% |
| `NavierStokes` | **40,068** | 2,876 | 2,762 | 60,102 | **13.93×** | **14.51×** | **66.7%** |
| `PdfJS` | **22,609** | 8,477 | 13,762 | 99,738 | **2.67×** | **1.64×** | 22.7% |
| `Mandreel` | **31,140** | 1,496 | 1,557 | 85,246 | **20.82×** | **20.00×** | 36.5% |
| `MandreelLatency` | **63,104** | 11,356 | 11,054 | 138,478 | **5.56×** | **5.71×** | **45.6%** |
| `Gameboy` | **41,978** | 11,312 | 12,471 | 166,745 | **3.71×** | **3.37×** | 25.2% |
| `CodeLoad` | **37,086** | 25,564 | 62,793 | 63,475 | **1.45×** | 0.59× | **58.4%** |
| `Box2D` | **51,253** | 6,342 | 7,258 | 180,912 | **8.08×** | **7.06×** | 28.3% |
| `zlib` | **53,061** | 2,674 | 2,964 | 140,197 | **19.84×** | **17.90×** | 37.8% |
| `Typescript` | **45,668** | 21,856 | 33,378 | 138,143 | **2.09×** | **1.37×** | 33.1% |
| **Geomean** | **37,030** | **4,606** | **7,209** | **96,388** | **8.04×** | **5.14×** | **38.4%** |

*(Exact `Box2D` physics parity vs V8 verified on every commit: `B2D n=52 sx=-110.028578 sy=246.553788`.)*

### SunSpider 1.0.2 (26/26 passing — median of up to 5 runs, lower ms is better)

Tests marked with `★` are faster than full **V8 JIT** (**18/26 wins**):

| Benchmark | LexJS v5 (ms) | QuickJS (ms) | V8 `--jitless` (ms) | V8 JIT (ms) | Speedup vs QuickJS |
|---|---:|---:|---:|---:|---:|
| `3d-cube` | **10.40** | 13.22 | 15.92 | 6.97 | **1.27×** |
| `3d-morph` ★ | **6.65** | 10.78 | 14.34 | 7.61 | **1.62×** |
| `3d-raytrace` | **12.27** | 10.84 | 13.02 | 7.81 | 0.88× |
| `access-binary-trees` ★ | **1.21** | 7.21 | 4.74 | 5.18 | **5.96×** |
| `access-fannkuch` ★ | **3.52** | 24.81 | 26.70 | 5.04 | **7.05×** |
| `access-nbody` ★ | **1.90** | 11.77 | 14.72 | 5.17 | **6.19×** |
| `access-nsieve` ★ | **2.94** | 13.27 | 7.95 | 6.50 | **4.51×** |
| `bitops-3bit-bits-in-byte` ★ | **0.69** | 6.39 | 5.23 | 0.77 | **9.26×** |
| `bitops-bits-in-byte` ★ | **1.11** | 11.71 | 9.70 | 1.23 | **10.55×** |
| `bitops-bitwise-and` | **3.11** | 7.26 | 10.63 | 1.28 | **2.33×** |
| `bitops-nsieve-bits` ★ | **3.97** | 11.10 | 16.11 | 4.19 | **2.80×** |
| `controlflow-recursive` ★ | **0.78** | 4.68 | 4.73 | 1.14 | **6.00×** |
| `crypto-aes` ★ | **6.20** | 10.39 | 14.94 | 6.89 | **1.68×** |
| `crypto-md5` | **2.90** | 5.51 | 5.32 | 1.75 | **1.90×** |
| `crypto-sha1` ★ | **1.79** | 5.22 | 4.99 | 2.06 | **2.92×** |
| `date-format-tofte` | **8.08** | 19.23 | 8.79 | 6.99 | **2.38×** |
| `date-format-xparb` | **7.45** | 12.10 | 4.78 | 6.31 | **1.62×** |
| `math-cordic` ★ | **1.22** | 15.03 | 13.39 | 5.42 | **12.32×** |
| `math-partial-sums` ★ | **6.30** | 7.86 | 10.34 | 9.00 | **1.25×** |
| `math-spectral-norm` ★ | **0.76** | 6.26 | 6.68 | 1.05 | **8.24×** |
| `regexp-dna` | **4.64** | 60.17 | 5.13 | 3.01 | **12.97×** |
| `string-base64` ★ | **6.19** | 10.37 | 6.04 | 6.54 | **1.68×** |
| `string-fasta` ★ | **6.77** | 15.10 | 8.91 | 7.59 | **2.23×** |
| `string-tagcloud` | **13.80** | 17.54 | 12.07 | 8.87 | **1.27×** |
| `string-unpack-code` ★ | **12.10** | 29.64 | 15.50 | 12.25 | **2.45×** |
| `string-validate-input` ★ | **4.97** | 8.04 | 6.63 | 8.07 | **1.62×** |
| **Total** | **131.7 ms** | **355.5 ms** | **267.3 ms** | **138.7 ms** | **2.70×** |

### AreWeFastYet (14/14 passing — ES6, median ms of 7 iters after 3 warmup, lower is better)

| Benchmark | LexJS v5 (ms) | QuickJS (ms) | V8 `--jitless` (ms) | V8 JIT (ms) | LexJS / V8 JIT |
|---|---:|---:|---:|---:|---:|
| `Bounce` | **1.28** | 27.48 | 22.25 | 0.59 | 2.16× |
| `CD` | **72.15** | 1,414.78 | 854.58 | 46.38 | 1.56× |
| `DeltaBlue` | **44.36** | 375.73 | 204.94 | 16.28 | 2.73× |
| `Havlak` | **137.97** | 2,057.07 | 911.58 | 64.54 | 2.14× |
| `Json` | **5.45** | 137.91 | 73.55 | 5.19 | **1.05×** |
| `List` | **2.80** | 50.72 | 30.40 | 2.02 | 1.39× |
| `Mandelbrot` | **29.53** | 420.08 | 358.05 | 28.63 | **1.03×** |
| `NBody` | **10.41** | 257.60 | 270.10 | 6.07 | 1.71× |
| `Permute` | **3.44** | 53.21 | 39.60 | 1.84 | 1.86× |
| `Queens` | **1.98** | 30.22 | 21.78 | 1.17 | 1.70× |
| `Richards` | **24.15** | 520.19 | 315.53 | 13.95 | 1.73× |
| `Sieve` | **2.15** | 23.76 | 20.72 | 1.76 | 1.22× |
| `Storage` | **2.92** | 71.35 | 20.09 | 2.27 | 1.29× |
| `Towers` | **4.10** | 73.91 | 51.28 | 2.62 | 1.57× |
| **Geomean** | **8.55 ms** | **147.85 ms** | **94.40 ms** | **5.37 ms** | **1.59×** |

### Where V8 JIT is still ahead

- **`PdfJS` (`22.7%` V8), `Gameboy` (`25.2%`), `SplayLatency` (`25.1%`), `Box2D` (`28.3%`), `Splay` (`32.0%`), `Typescript` (`33.1%`)**: `perf` shows `PdfJS` still spends ~62% of cycles in string flattening/rope churn and runtime helpers (`Heap_flattenStr` ~4.7%). `Splay` / `Havlak` allocate two heap objects per small `[0..9]` array (vs compact inline storage and pointer compression in V8), and `Box2D` / `DeltaBlue` / `Gameboy` still leave headroom for loop-carrying general SSA inlining and concurrent marking.
- **Complex RegExp (`Octane RegExp` `37.0%` V8, `regexp-dna` `4.64 vs 3.01 ms`)**: LexJS's native x86-64 RegExp JIT beats QuickJS by **9.47×** on Octane `RegExp` and **12.97×** on `regexp-dna`, while complex backtracking patterns still fall back to the Lexell VM matcher.

## How it works

LexJS v5 uses a clean two-tier execution pipeline backed by a single **Sticky-Immix** non-copying generational garbage collector:

```mermaid
flowchart LR
    src["JavaScript Source"] --> comp["Single-Pass Compiler<br/>(js_compile.lxl — no AST, lazy fns)"]
    comp --> bc["32-bit Register + Accumulator<br/>Bytecode, FeedbackVector & 64B ICs"]
    bc --> vm["Tier-0 Interpreter<br/>(js_vm.lxl — warms ICs & execNestedDeopt)"]
    vm -->|"hot function"| jit["Tier-1 Baseline JIT<br/>(js_jit.lxl — dual-mapped W^X, L1i helpers)"]
    jit -->|"OSR / tier-up (reg ABI)"| l2["Tier-2 SSA Optimizing JIT<br/>(js_l2.lxl — nested inlining, cross-frame SR, 5+14 regs)"]
    vm -->|"RegExp"| rejit["Native x86-64 RegExp JIT<br/>(js_regex_jit.lxl — AVX2 scan)"]
    l2 -->|"strict W^X memfd"| arena["Hot / Cold x86-64 Arena<br/>(scalar + 8-way AVX2 PICs)"]
    jit --> arena
    vm --- cage["4 GB Pointer Cage & Sticky-Immix GC<br/>(js_cage.lxl + js_gc_x64.lxl — FIFO prefetch, L1i hole-ring)"]
    arena --- cage

    classDef cSlate fill:#334155,stroke:#1e293b,color:#ffffff
    classDef cBlue fill:#0969da,stroke:#0550ae,color:#ffffff
    classDef cPurple fill:#6d28d9,stroke:#5b21b6,color:#ffffff
    classDef cTeal fill:#0f766e,stroke:#115e59,color:#ffffff
    classDef cGreen fill:#1a7f37,stroke:#116329,color:#ffffff
    class src cSlate
    class comp,bc cBlue
    class vm cPurple
    class jit,l2,rejit,arena cGreen
    class cage cTeal
```

Key design choices:

1. **Dual-Bank 64-bit NaN-boxing & inline/UTF-16/tail-append strings (`js_val.lxl`, `js_cage.lxl`)** — Every JavaScript value fits in 8 bytes: full IEEE-754 `f64`, signed 32-bit `i32`, booleans/`null`/`undefined`, 0–6 byte inline strings (including embedded NULs), and 32-bit byte offsets into the 4 GB pointer cage. Heap strings support cached ASCII and UTF-16 `u16` flat buffers, right-to-left direct-to-`strDataArena` rope flattening, immutable-snapshot O(1) tail-append string building, and lazily cached FNV-1a hashes.
2. **4 GB pointer cage & single Sticky-Immix GC (`js_cage.lxl`, `js_gc_x64.lxl`)** — Young objects bump-allocate in `IMMIX_BASE..IMMIX_END` (`512 MiB` virtual `MAP_NORESERVE`, 32 KiB blocks × 256 B lines, 512 B card-aligned holes) using a shared ~25-instruction L1i **hole-ring fast refill stub** (`copied=0, promoted=0`). Sticky Minor GC traces dirty 512 B cards via AVX2 zero-skip with zero copying or pointer rewriting; Incremental Major GC uses dual Major bitmaps, mid-nursery pre-cleaning, and a native x86-64 **FIFO mark drain with 8-ahead `prefetcht0`** and `O(1)` `qHead` bail handling. Old-Gen (`OLD_CELL_BASE..OLD_VAR_BASE`) holds built-ins, prototypes, and large allocations swept by `tzcnt` bitmaps; `OLD_VAR_BASE` uses segregated free-lists.
3. **Hidden classes, unified monotonic `FeedbackVector` & AVX2 PICs (`js_bc.lxl`, `js_jit.lxl`)** — Shapes transition through hidden classes (with SwissTable dictionary fallback and 24-probe inline fast paths). Per-PC `FeedbackVector` entries track monotonic IC state and ping-pong-proof deopt bits (`FB_DEOPT_SEEN`/`FB_DEOPT_SPEC`), preventing recompile storms. Monomorphic/polymorphic sites use inline scalar or 8-way AVX2 `vpcmpeqd`/`vpmovmskb` matches; megamorphic sites hit direct-mapped `megaProp`/`megaMeth`/`megaTrans` caches and a shared outlined `L2_LD_PROP_COLD` stub.
4. **Tier-1 baseline JIT + dual-entry Tier-2 SSA optimizer (`js_jit.lxl`, `js_l2.lxl`)** — Tier-1 compiles quickly and warms feedback; hot functions and loops promote via Tier-1→L2 OSR or dual-entry register-passing ABI into L2's declarative table-driven SSA IR (`MAX_L2_OP = 136`). Key passes: **depth 1–3 nested-frame general CFG inlining** (`L2InlineFrame` snapshot chains + `Vm.execNestedDeopt`), **cross-frame `VirtualObj` scalar replacement**, `ToInt32` wrapping-add lowering, bounds-check elimination, GVN/LICM, compare-branch fusion, hoisted `for..of` dense-array iterators, cold-branch caller-save splitting, and O(N) backward-scan register allocation across **5 callee-saved GPRs (`RSI`, `RDI`, `R13`, `R12`, `RBP`) + 5 caller-saved GPRs + 14 XMMs (`XMM2..XMM15`)**.
5. **Native x86-64 RegExp JIT (`js_regex_jit.lxl`, `js_regex_bt.lxl`)** — Compiles regular expressions to native `x86-64` code with alternation/anchor support, 6-byte AVX2 scanning, and `reTestFast`/`reExecFast`/`reReplaceFast` stubs, backed by a linear-time DFA and backtracking fallback.

## Codebase & footprint

The standalone CLI binary is **3.4 MB** (**3.3 MB** stripped, `lxlc -O`) compared to **2.9 MB** stripped for QuickJS (`qjs`) and **146 MB** for Node.js `v26.14.0` (V8 + ICU + libuv). Across source lines of code (excluding tests and third-party dependencies):

| Engine | Core source LOC | Files | Relative size | Octane 2.0 | Octane / 1K LOC |
|---|---:|---:|---:|---:|---:|
| **LexJS v5** (`lexjs/*.lxl`, 2-tier SSA JIT + Immix GC + RegExp JIT) | **74,078** | **12** | **1.0×** | **37,030** | **500** |
| **QuickJS** (`2026-06-04`, core `.c`/`.h`, no JIT) | 82,256 *(133,771 w/ `intl/`)* | 15 | 1.1× *(1.8×)* | 4,606 | 56 |
| **V8** (`src/` + `include/`, x64 JS-only, excl. `wasm/` & other arches) | 1,334,748 | 2,912 | 18.0× | 7,209 (`--jitless`) / 96,388 (JIT) | 5.4 / 72 |
| **V8** (`src/` + `include/`, all targets + WebAssembly) | 1,936,216 | 3,410 | 26.1× | 7,209 (`--jitless`) / 96,388 (JIT) | 3.7 / 50 |

For scale, V8's `src/maglev/` subsystem alone (**124,732 LOC**) is **1.7×** larger than the entire LexJS v5 engine (**74,078 LOC**), and `src/compiler/` alone is **356,628 LOC** (**4.8×**).

### LexJS v5 module breakdown (**74,078 LOC** core across 12 pure-Lexell files + 156 LOC CLI)

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 252 | Dual-Bank 64-bit NaN-boxed `JsVal` and 0–6B inline strings |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 533 | Backtracking RegExp AST parser & engine (backreferences & lookarounds) |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 612 | 32-bit bytecode ISA, `FeedbackVector` & 64-byte `ICDescriptor64` layout |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 717 | Fast native `JSON.parse` / `JSON.stringify` implementation |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 792 | `x86-64-v3` (SSE2 / AVX2 / FMA3 / BMI2) machine-code emitter |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 1,204 | Dual-mapped `W^X` x64 GC kernels: FIFO Immix DFS prefetch, AVX2 card scan, sweep & L1i hole-ring refill |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 1,388 | Native `x86-64` RegExp JIT with AVX2 scanning & `reTestFast`/`reExecFast`/`reReplaceFast` |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 6,299 | 4 GB pointer cage, single Sticky-Immix GC, Old-Gen bitmap sweep, hidden classes, SwissTables, UTF-16/tail-append ropes |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,554 | Single-pass AST-less ES6–ES2023 compiler with lazy function pre-parsing & ES modules |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 10,488 | Tier-1 baseline JIT, strict `W^X` arena, scalar/AVX2 PICs, shared L1i stubs, `SLOW_*` bridge |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 17,034 | Tier-0 bytecode interpreter, `execNestedDeopt`, ES6–ES2023 built-ins, O(1) Map/Set, Promises, generators, modules |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 27,205 | Tier-2 SSA optimizing JIT: nested-frame general CFG inlining, cross-frame `VirtualObj` SR, backward-scan regalloc (5+14 regs) |
| **Core engine total** | **74,078** | **12 pure-Lexell modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl) 156 LOC = 74,234 total) |

## Build, run, and benchmark

From the repository root:

```sh
# 1. Build the standalone LexJS v5 CLI (-O)
mkdir -p lexweb/out
./lexell/compiler/out/lxlc -O lexjs/cli/lexjs_cli.lxl -o lexweb/out/lexjs-cli

# 2. Run inline JavaScript, script files, or diagnostic flags
./lexweb/out/lexjs-cli -e 'const fib = n => n < 2 ? n : fib(n-1) + fib(n-2); print(fib(30));'
./lexweb/out/lexjs-cli path/to/script.js
./lexweb/out/lexjs-cli --no-jit path/to/script.js      # force Tier-0 interpreter only
./lexweb/out/lexjs-cli --parse-only path/to/bundle.js  # compile-only syntax verification
./lexweb/out/lexjs-cli --stats path/to/script.js       # print JIT, bridge & Sticky-Immix GC stats
./lexweb/out/lexjs-cli --t2-trace path/to/script.js    # inspect L2 compiles, inlining & deopts
```

### Run the verification, oracle & GC stress suites

```sh
# Core correctness & GC stress suites (LXL_CHECK=1 allocator leak checker)
for t in test_es6 test_v3_m1 test_v3_m2 test_v3_m3 test_v3_embed; do
    ./lexell/compiler/out/lxlc -O lexjs/tests/$t.lxl -o /tmp/$t && LXL_CHECK=1 /tmp/$t
done

# Differential checks against Node.js (interpreter + JIT) & fuzzer
bash lexjs/tests/diff/run.sh lexweb/out/lexjs-cli
bash lexjs/tests/fuzz/run.sh lexweb/out/lexjs-cli 1 500

# 28-archetype unified C + V8 + LexJS oracle suite
python3 lexjs/oracles/run_oracles.py --compare lexjs/oracles/baseline_v5.json --stats

# Public suites (SunSpider 1.0.2, Octane 2.0, AreWeFastYet)
python3 lexweb/benchmarks/run_js_bench.py --suite sunspider --engines lexjs v8-jit quickjs v8-jitless
python3 lexweb/benchmarks/run_js_bench.py --suite octane --engines lexjs v8-jit quickjs v8-jitless
python3 lexweb/benchmarks/run_js_bench.py --suite awfy --engines lexjs v8-jit quickjs v8-jitless
```

## Current status & limitations

- **Platform requirement.** LexJS targets **Linux `x86-64-v3`** (AVX2/FMA3/BMI2) and uses Linux `mmap`/`memfd_create` for its 4 GB virtual cage and strict dual-mapped `W^X` JIT arenas (`0` `mprotect` calls in `js_l2.lxl` and `js_gc_x64.lxl`).
- **ECMAScript coverage.** Full ES5 through ES2023 core syntax & standard library: `let`/`const`, arrow functions, destructuring, template literals, spread/rest, `?.`, `??`, `**`, classes (`extends`, `super`, `#private`, static blocks), `for..of`, `Symbol`, `Map`/`Set`/`WeakMap`/`WeakSet`, `Promise` + microtasks, `Proxy`/`Reflect`, generators (`function*`/`yield`/`yield*`), `async`/`await`/`for await`, ES modules (`import`/`export`/`import()`/`import.meta`), `TypedArray`/`ArrayBuffer`/`DataView`, UTF-16 strings, `RegExp` (JIT + DFA + backtracking), `JSON`, `Date`, `Math`, `Error`. Remaining gaps include `BigInt`, full `Intl` collation/formatting, `WeakRef`/`FinalizationRegistry`, and `SharedArrayBuffer`/`Atomics`.
- **LexWeb browser integration.** LexJS powers [LexWeb](LEXWEB.md) and passes **13/13** web smoke tests, **163/163** Web API checks, and **20/20 Speedometer 3.1** workloads.
- **No concurrent GC thread or loop-carrying general inlining yet.** Major GC is incremental (single-threaded, `<= 1 ms` typical pauses on `Splay`), and general nested-frame SSA inlining currently handles acyclic DAGs (depth 1–3).

## More documentation

- [LexWeb](LEXWEB.md) — the clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
