# LexJS & LexWeb: Plan to Match/Beat V8 (100%+) + Full ES2025 Completeness

**Created:** 2026-12-28
**Scope:** LexJS (`lexjs/`, `lexjs/intl/`) and LexWeb (`lexweb/`)
**Hard Budgets & Invariants:**
- **Core LexJS LOC (final size):** Target `≤ 100,000` (hard ceiling `110,000` only if needed; `wc -l lexjs/*.lxl lexjs/cli/*.lxl`; currently `87,717` core / `87,897` total). Temporary intermediate growth during Stage 3 shadow coexistence (while new CFG-SSA `lexjs/l2_*.lxl` runs beside `js_l2.lxl` prior to cutover and deletion) is fine as long as the final size contracts back within budget.
- **`Intl` LOC:** Separate optional module `lexjs/intl/` outside the 100K core cap (~`2,800–3,600` LOC hybrid).
- **LexWeb LOC:** Outside the LexJS core cap.
- **Security & Runtime Invariants:** `mprotect == 0` (strict `W^X` dual mapping), `hotStart == 12288`, `LXL_CHECK=1` zero leaks on all suites.
- **Benchmarking Discipline:** Every published & A/B measurement runs serialized under `flock ~/tpch/.bench.lock` at fixed **3.8 GHz** (`sudo /usr/local/sbin/cpu-boost off`, trap back on).

---

## 1. Targets & Baseline (Fixed 3.8 GHz)

| Suite | Metric | Baseline | V8 / Chrome 159 (100%) | Current % | Milestone 1 (80%) | Milestone 2 (90%) | **North Star (≥ 100%)** |
|---|---|---:|---:|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (↑) | **50,166** | 75,725 | 66.2% | ≥ 60,580 | ≥ 68,153 | **≥ 76,000 (100%+)** |
| **AreWeFastYet** (14/14) | Geomean ms (↓) | **10.53 ms** | 6.55 ms | 62.2% | ≤ 8.19 ms | ≤ 7.28 ms | **≤ 6.50 ms (100%+)** |
| **Speedometer 3.1** (20/20) | Score (↑) / Geomean (↓) | **6.65** (`150.38 ms`) | **27.13** (`37.36 ms`) | 24.5% | ≥ 21.7 (`≤ 46.7 ms`) | ≥ 24.4 (`≤ 41.5 ms`) | **≥ 27.5 (`≤ 36.4 ms`, 100%+)** |

### Why Matching/Beating V8 (100%+) Is Structurally Possible
- **Octane & AWFY:** LexJS already beats V8 on `RegExp` (109%) and `MandreelLatency` (109%), executes **0.43×** V8's instructions on `Sieve` and **0.62×** on `NavierStokes`, and uses **0.70×** V8's cycles on `Splay` when V8 runs single-threaded. A clean CFG-SSA L2 + 4 GB 32-bit cage + single-pass parser + copying nursery + concurrent L2/GC has *less* runtime complexity overhead than V8's 1.3M-line stack.
- **Speedometer 3.1:** LexWeb's entire unoptimized non-JS time (DOM + CSS + Layout + Paint + Bindings) is currently only **`~19.6 ms` geomean** (`24.07 ms` across the 12 heaviest suites). Cutting LexWeb by 3× (`→ ~6.5–8 ms`) and LexJS by 5×–6× (`130 ms → ~22–26 ms`) yields **`~30–34 ms` (Score 29–33, >100% of Chromium 159)**. LexWeb also holds a unique structural edge over Chromium's V8↔Blink C++ Oilpan wrapper boundary: `TAG_DOM_NODE (0x7FFD)` is an immediate NaN-boxed `nodeId` that LexJS JIT can dereference straight out of `DomArena`'s flat arrays in ~5 instructions with zero wrapper allocation.

*SunSpider 1.0.2 is deprioritized (already 102% of V8 at `148.3 ms` vs `151.1 ms`); sanity-checked only.*

---

## 2. Why Redesign Is Required for 90% (Evidence Summary)

Profiling all three suites (`perf record`, `perf stat` vs V8, `LEXJS_IR_SUMMARY`, windowed Speedometer call-stack attribution) established six root causes that explain ~85% of the gap:

1. **Tier-1 Recompile Storms & L2 Code Bloat (`Editor-CodeMirror` 44.7% T1 compile + 5.2% kernel page faults; `Typescript` 18.4% L2 compile, `1,193` compiles / `755` deopts, `75 MB` codegen, `4.80×` L1i misses):** Tier-1 currently recompiles entire functions up to 16× on IC transitions instead of patching out-of-line PIC tables, and L2 lowers unvisited (`UNINIT`) arms as hard-deopt traps.
2. **`jitSlowBridge` `Vm`-Struct Swapping & Excluded ICs (`47.4%` of Speedometer; `70%–87%` inclusive):** Every bridge entry invokes `percell.with`, and every re-entrant call (`Array.forEach/map`, `.bind()`, `Function.call/apply`, `Proxy`, DOM methods) copies the ~200-field `Vm` struct via `takeActiveVm`/`putActiveVm`/`takeDummyVm`. `NAT_BOUND_CALL` and `SCHEMA_DOM_ELEMENT` are excluded from Method ICs. `Object.assign` is `40.6%` of `Chart.js`; `Proxy`/`Reflect` is `45%+` of `Vue`.
3. **Kernel/GC/String Arena Churn (`PdfJS` 13.2% kernel + 11% strings; `Typescript` 12.3% kernel; `Gameboy` 11.8% kernel; `Splay` 27% strings + 9.8% kernel; `SplayLatency` 6.04 ms pause; `Havlak` 17–20% GC / 58 minor GCs/iter):** `tryAllocAsciiArenaBase` disables itself during incremental `GC_MARK` (triggering 88× 4 MB `mmap` + 91× 2 MB `munmap`), `resetLazyStrDataArena` and `clearReStrCache` issue 4 MB `MADV_DONTNEED`, `startImmixMajorMark` runs a Lexell `pokeU64` loop over 560K cards, and `immixStickyBudget` caps at 4–6 MiB on a 58 MB heap.
4. **L2 Non-SSA Instruction & Spill Ceiling (`DeltaBlue` 2.65× insns, `Earley` 2.83× insns, `Permute` 2.06× insns / 110-insn `swap`, `Box2D` 35–42 spills/loop, `Richards` 9.75% no-op `slotRepUpdate`, `Queens` 100% cold array loads, `Bounce` forced F64, `NBody` missed `SREP_F64`, `CD` `TO_BOOL(BOX_I32)`):** The current 32.5K-line non-SSA `js_l2.lxl` lacks global value numbering across safepoints, live-range splitting, `FieldType::Class` + `WatchpointSet`, partial escape analysis (`ObjectAllocationSinking`), and clean polymorphic devirtualization.
5. **LexWeb Amdahl Wall on Speedometer 3.1 (`14.7%` ms-weighted, up to `56%` on `Svelte`, `42%` on `Lit`, `32%` on `Perf-Dashboard`, `28%` on `jQuery`, `22%` on `Nuxt`):** On 4 suites, LexWeb's DOM/CSS/Layout/Binding layer alone already exceeds Chromium's *total* suite time (`Lit`: `40.2 ms` vs Chrome `16.1 ms`). Reaching 90% requires **~4.5×–5.0× speedup in LexJS AND ~2.5×–3.0× speedup in LexWeb**, plus cross-iteration code caching.
6. **Single-Threaded Compile & GC Wall:** Running V8 single-threaded (`--no-concurrent-*`) shows LexJS already uses **0.70× cycles on `Splay`** and **0.93× on `Typescript` steady-state**. Reaching 90% on `Splay`/`SplayLatency`/`Typescript`/`PdfJS`/`Havlak` requires background L2 compilation and concurrent Major GC marking/sweeping.

### Architectural North Star (JavaScriptCore-Inspired)
- **JSC `VM` / `JSGlobalObject` (Engine vs Realm) Split:** Long-lived `Engine` owns immutable bytecode templates, W^X code arena, shared PIC stubs, and script compilation cache; cheap per-page `Realm` owns globals, built-in prototypes, and DOM window.
- **JSC `StructureStubInfo` (Patchable / Data-Driven PICs):** Tier-1 compiles every function **once**; polymorphic ICs update compact data/stub tables in place (covering JS closures, `.bind()`, `Function.call/apply`, and DOM host methods).
- **JSC `WatchpointSet` + `FieldType::Class`:** Zero-cost runtime assumptions on globals, prototype chains, `Function.prototype`, immutable upvalues, and monomorphic object-valued fields (invalidate compiled code only on rare mutation).
- **JSC `DFG/B3`-Style Clean CFG-SSA Optimizing Compiler:** Built cleanly in brand-new modular files (`lexjs/l2_*.lxl`) behind `LEXJS_L2_SSA=1`, then atomically replaces the 32.5K-line non-SSA `js_l2.lxl` — **reclaiming ~10K core LOC** while unlocking global regalloc, live-range splitting, callee-saved GPR rooting, `ObjectAllocationSinking` (partial escape analysis), and polymorphic inlining.

---

## 3. Two-Agent Concurrency Model (Max 2 Agents Simultaneously)

**Yes — 2 concurrent agents fit this roadmap cleanly with near-zero merge conflict risk**, because every stage partitions into two **file-disjoint lanes**:
- **Lane A (LexJS Core Engine)**
- **Lane B (LexWeb Browser Engine, `lexjs/intl/`, `js_regex_*`, or Engine/Realm Cache)**

### Concurrency Protocol & Safety Rules
1. **Strict Branch / Worktree Isolation:** Each concurrent subagent runs in an isolated git branch/worktree (`Workspace: "branch"`) forked from the latest verified `main`.
2. **Hard File-Ownership Contract:** Before spawning a parallel pair, the Coordinator assigns an **explicit disjoint file list** to Lane A and Lane B. Neither agent may modify a file owned by the other lane.
3. **Coordinator-Owned Interface Hooks:** Whenever two parallel lanes need a tiny shared hook (~10–30 lines, e.g., `vm.registerIntl` in `js_vm.lxl` or `LEXJS_L2_SSA=1` dispatch toggle in `js_jit.lxl`), the **Coordinator** lands that clean interface contract on `main` *before* spawning both branches.
4. **Correctness in Parallel, Benchmarks Strictly Serialized:**
   - **Inside branches (parallel OK):** Both agents run builds (`lxlc -O`), unit tests (`LXL_CHECK=1`), differential tests (`diff/run.sh`), fuzzing (`fuzz/run.sh`), LexWeb smoke/API tests, LOC checks, `mprotect == 0` checks, and deterministic `LEXJS_IR_SUMMARY` / bridge-count checks.
   - **NEVER in parallel:** Neither agent ever toggles `cpu-boost` or runs timed benchmark suites.
   - **Merge & Benchmark Gate (Coordinator only):** As each agent finishes, the Coordinator reviews its diff, rebases/merges sequentially into `main`, runs the **serialized fixed-3.8 GHz A/B suite** (`Octane 2.0`, `AWFY`, `Speedometer 3.1`) under `flock ~/tpch/.bench.lock`, records the delta, and dispatches the next wave in that lane.
5. **Rollback & Green-Main Rule:** `main` is never merged with a failing correctness gate or an unexplained regression. For the Stage 3 CFG-SSA replacement, old `js_l2.lxl` stays active by default until `LEXJS_L2_SSA=1` passes 100% of gates and beats old L2 across all three suites.

---

## 4. Phased Execution Plan (5 Stages, 2 Concurrent Lanes)

```mermaid
flowchart LR
    subgraph LaneA["Lane A: LexJS Core (Isolated Branch)"]
        direction LR
        A1["1A.1 Pinned *Vm +<br/>Patchable PICs + Builtins"] --> A2["1A.2 Zero-Syscall<br/>GC/Arena + Strings"]
        A2 --> A3["2A.1 BigInt (0x7FFF)<br/>+ BigInt64/Uint64Array"]
        A3 --> A4["2A.2 WeakRef/Ephemerons<br/>+ Async* + Proxy/ES25"]
        A4 --> A5["3A.1 CFG-SSA Builder<br/>+ SpecTypes + Watchpoints"]
        A5 --> A6["3A.2 SSA Opts + PEA<br/>(Allocation Sinking)"]
        A6 --> A7["3A.3 Global RegAlloc<br/>+ Compact x64 + Cutover"]
        A7 --> A8["4A.1 Background L2<br/>Compiler Thread"]
        A8 --> A9["4A.2 Concurrent Major GC<br/>(+ Nursery Eval)"]
    end

    subgraph LaneB["Lane B: LexWeb / Intl / RegExp / Cache (Isolated Branch)"]
        direction LR
        B1["1B.1 LexWeb CSS Cache +<br/>Zero-Clone Style + Bindings"] --> B2["1B.2 Direct innerHTML +<br/>DomArena Recycle + Layout"]
        B2 --> B3["2B.1 Separate lexjs/intl/<br/>(Hybrid ICU + Lexell)"]
        B3 --> B4["2B.2 RegExp (/s/y/u/d,<br/>lookbehind, named, matchAll)"]
        B4 --> B5["3B.1 Blink-Grade CSS<br/>Bloom Filter + Style Sharing"]
        B5 --> B6["3B.2 Incremental Layout +<br/>Text Cache + Fast Paint"]
        B6 --> B7["4B.1 JSC VM/Realm Split<br/>+ Cross-Reload Code Cache"]
    end

    A9 --> S5["Stage 5 (Coordinator): Tail Tuning,<br/>Full 3.8 GHz Benchmarks & Docs"]
    B7 --> S5
```

---

### Stage 1 — Runtime/IC/Arena Foundation + LexWeb 2× Engine Pass
**Projected after Stage 1:** Octane `~56K–58K` (75–77% V8), AWFY `~8.7 ms` (75% V8), Speedometer `~14–17` (55–62% Chrome).
**File overlap between Lanes A & B:** **0 files** (`lexjs/` vs `lexweb/`).

#### Lane A — LexJS Runtime, Patchable PICs & Zero-Syscall Arena
- **Wave 1A.1 — Pinned `*Vm` ABI + JSC Patchable Tier-1 PICs + Fast ES6 Builtins**
  - *Owned files:* `lexjs/js_jit.lxl`, `lexjs/js_vm.lxl` (builtins only), `lexjs/js_cage.lxl` (header offset + `EnumCache` + `arrayFillRange`).
  - Store stable `*Vm` pointer at fixed cage-header offset via `R14`; remove `percell.with`, `takeActiveVm()`, `putActiveVm()`, and `replace(vm, takeDummyVm())` from `jitSlowBridge` and `tier1DispatchFromTier0`.
  - Replace Tier-1 full-function recompilation on IC growth (`0→1→2→3→4→5`) with **data-driven / patchable PIC tables** (`StructureStubInfo` style) so every function compiles to Tier-1 **once** (eliminates CodeMirror's 44.7% compile + 5.2% kernel fault storm).
  - Admit `NAT_BOUND_CALL`, `SCHEMA_DOM_ELEMENT` (host methods), and `Function.call/apply` into Method ICs; invoke JIT callbacks directly from `Array.forEach/map/filter/reduce`; fix `hasTurnQuota` L2 tier-up penalty for hot loops.
  - Fast ES6 builtins: single-pass `Object.assign` with cached `(dstSid, srcSid) → outSid` transition (`Chart.js` -35%), cached `symGet`/`symSet` + handler closure on `SCHEMA_PROXY` + inline `Reflect.get/set` (`Vue` -30%), `Schema.EnumCache` for `for..in`/`in` (`28K` TS + `1.4K` PdfJS bridges), `arrayFillRange` clearing `ARR_FLAG_MAY_HOLE` (`Queens` -10.4%) + inline `NAT_ARR_FILL`.
- **Wave 1A.2 — Zero-Syscall GC/String Arena, Buffer Pooling & Fused String Concat**
  - *Owned files:* `lexjs/js_cage.lxl`, `lexjs/js_gc_x64.lxl`, `lexjs/js_jit.lxl` (string concat stub).
  - Keep `strDataArena` active during `GC_MARK` (allocate black) instead of falling back to `rt_alloc`/`mmap`/`munmap`.
  - Replace 4 MB `MADV_DONTNEED` resets (`resetLazyStrDataArena`, `clearReStrCache`) with epoch counters.
  - Replace Lexell `pokeU64` card loop in `startImmixMajorMark` with `cMemset` + incremental start (eliminates `SplayLatency`'s **6.04 ms** spike).
  - Pool 128 KB–2 MB ArrayBuffers & reuse `L2Graph`/`x64_v3.Buf` scratch arenas; scale `immixStickyBudget` with live heap (`max(6 MiB, live/6)` up to 24 MiB for `Havlak`'s 58 minor GCs/iter).
  - Fused multi-way flat string concat (`a + b + c`) + fast `fastDtoaInto`; raise initial `new Array()` capacity (`DeltaBlue` 3.2% `arrPushGrow`).

#### Lane B — LexWeb 2× Browser Engine Pass
- **Wave 1B.1 — Zero-Reparse/Zero-Clone CSS + Fast JS↔DOM Bindings**
  - *Owned files:* `lexweb/js/web_api.lxl`, `lexweb/css/cascade.lxl`, `lexweb/dom/arena_dom.lxl` (flag bits only).
  - Cache parsed `css.Stylesheet` by `(nodeId, textVersion)` / content hash for `<style>` & constructed sheets; share 1 parsed sheet across ShadowRoots via `(sheetIdx, scopeId)` (kills `Lit`'s 100× clone & `Perf-Dashboard`'s 5.4% CSS reparse).
  - Stop cloning `env.externalSheets` in `ensureComputedStyles`; replace `cloneStyleTableForRead` with swapped/shared ownership (kills `Svelte`'s 5.1% clone).
  - Compare `propId == vm.symCookie` instead of stringifying `propName`; add 1-bit `FLAG_IS_CUSTOM_ELEMENT` & `FLAG_HAS_EXPANDO` on `DomNode` (kills `Lit`'s 22% & `jQuery`'s 10.5% binding tax); wire hot DOM getters/methods into Method ICs / express stubs.
- **Wave 1B.2 — Direct `innerHTML`, `DomArena` Recycling & Dirty-Subtree Layout**
  - *Owned files:* `lexweb/dom/arena_dom.lxl`, `lexweb/dom/html5.lxl`, `lexweb/css/layout.lxl`, `lexweb/css/paint_lexui.lxl`.
  - Parse `innerHTML` fragments directly into the target `DomArena` (eliminating `html5_copySubtreeInto`'s temp-arena copy).
  - Recycle detached node IDs via free-list (or size cascade arrays to live nodes) so `TodoMVC-jQuery` stops bloating to 155,777 nodes (`ES6-Webpack`: 74,790; `ES5`: 33,117).
  - Restrict forced layout (`offsetWidth`/`getBoundingClientRect`) to dirty subtrees (`Perf-Dashboard` 18.7%, `Nuxt` 11.7%); avoid display-list reallocations in `paint_lexui`.

---

### Stage 2 — Functional Completeness (BigInt + ES2025 Core + Separate `lexjs/intl/` & RegExp)
**Projected after Stage 2:** 100% of targeted ES6–ES2025 + `Intl` features green with **zero JIT fast-path regressions**; Core LOC `~94.3K` (pre-SSA replacement).
**Coordinator Prep:** Land a ~15-line `vm.registerIntl` hook in `js_vm.lxl` before spawning 2A & 2B.
**File overlap between Lanes A & B:** **0 files.**

#### Lane A — Core Language & GC Gaps (`~4,010` Core LOC)
- **Wave 2A.1 — `BigInt` (`0x7FFF` Tag) + `BigInt64Array`/`BigUint64Array` + `DataView` 64-bit (`~1,750` LOC)**
  - *Owned files:* `lexjs/js_bigint.lxl` *(new)*, `lexjs/js_val.lxl`, `lexjs/js_compile.lxl`, `lexjs/js_cage.lxl`, `lexjs/js_gc_x64.lxl`, `lexjs/js_vm.lxl`, `lexjs/js_jit.lxl`, `lexjs/js_l2.lxl` *(6 audited traps only)*.
  - Use last free quiet-NaN tag `TAG16_BIGINT = 0x7FFF` (aligned with `TAG16_HSTR = 0xFFFF` via `(tag16 & 0x7FFF) == 0x7FFF` → **0 extra instructions** on Number arithmetic, Sticky Minor GC, or write barriers).
  - 47-bit signed inline SmallBigInt (`[-2^46, 2^46-1]`, zero alloc) + off-cage Major-GC `biPool` (`[]u32` limbs, Knuth Alg D div/mod, two's-complement bitwise, radix 2..36).
  - Fix all 6 audited JIT traps (`ldElemFast`/`stElemFast` `kind == 6` guard, `OP_TYPEOF`/`L2_TYPEOF`, `L2_TO_BOOL` cold path including latent `Symbol()` bug, `L2_CMP_VAL_EQ` heap BigInt, `isConstNoGcRef`).
  - Add dedicated `lexjs/tests/test_bigint.lxl` + diff suite coverage against Node.js.
- **Wave 2A.2 — `WeakRef`/Ephemerons, `async function*`, `Proxy` 13/13, `Object.freeze`, ES2023–2025 Stdlib (`~2,260` LOC)**
  - *Owned files:* `lexjs/js_cage.lxl`, `lexjs/js_vm.lxl`, `lexjs/js_compile.lxl`, `lexjs/js_gc_x64.lxl`, `lexjs/tests/test_es2025.lxl` *(new)*.
  - `WeakRef`, `FinalizationRegistry`, and true ephemeron fixpoint clearing for `WeakMap`/`WeakSet` (fixes latent strong-ref GC leak at `js_cage.lxl:7124-7130`).
  - Real `AsyncGenerator` (`async function*`) and `for await..of` (`Symbol.asyncIterator` + awaiting `.next()`).
  - Remaining 3 Proxy traps (`setPrototypeOf`, `isExtensible`, `preventExtensions`) + real `Object.freeze`/`seal`/`preventExtensions`/`isFrozen`/`isSealed` via schema integrity flags.
  - `Error.cause`, real `AggregateError` (`.errors` + `Promise.any`), `ArrayBuffer.prototype` (`slice`, `resize`, `transfer`, `transferToFixedLength`, `detached` zeroing `byteLen`), missing ES2023–2025 stdlib (`Object/Map.groupBy`, `Promise.try`, `Set` set-algebra methods, `String.{is,to}WellFormed`, `Array.fromAsync`, 17 missing `TypedArray.prototype` methods), and well-known symbol dispatch (`@@toPrimitive`, `@@isConcatSpreadable`, `@@species`, `@@unscopables`).

#### Lane B — Separate `lexjs/intl/` Module + `RegExp` ES2024 Completeness
- **Wave 2B.1 — Hybrid `lexjs/intl/` Module (`~3,200` LOC outside 100K core)**
  - *Owned files:* `lexjs/intl/*.lxl` *(new directory)*, `lexjs/tests/test_intl.lxl` *(new)*, CLI/LexWeb wiring (`lexjs/cli/lexjs_cli.lxl`, `lexweb/js/web_api.lxl` 2-line registration).
  - Dynamic `dlopen("libicui18n.so")` / `libicuuc.so` FFI for 100% full CLDR (700+ locales, timezones, calendars, `UBreakIterator`) with a clean pure-Lexell fallback when ICU is absent.
  - Implement `Intl.NumberFormat`, `Intl.DateTimeFormat`, `Intl.Collator`, `Intl.PluralRules`, `Intl.ListFormat`, `Intl.RelativeTimeFormat`, `Intl.Locale`, `Intl.Segmenter`, plus `Date/Number/String.prototype.toLocaleString` & `localeCompare` hooks.
- **Wave 2B.2 — `RegExp` Completeness (`~820` Core LOC)**
  - *Owned files:* `lexjs/js_regex_bt.lxl`, `lexjs/js_regex_jit.lxl`, `lexjs/tests/test_regexp_es2024.lxl` *(new)* *(+ ~30-line `js_vm.lxl` wiring for `matchAll`/`replaceAll`/flag getters landed by Coordinator on merge)*.
  - Support `/s` (`dotAll`), `/y` (`sticky`), `/u` (`unicode`), `/d` (`hasIndices`), lookbehind `(?<=)`/`(?<!)`, named capture groups `(?<name>)` + `.groups` + `\k<name>`, `\u{...}` and `\p{...}`/`\P{...}` property escapes, `String.prototype.matchAll` (`Symbol.matchAll`), and spec-compliant `String.prototype.replaceAll` (RegExp `/g`, function replacers, `$&`/`$1`). Zero cost on existing ASCII `g`/`i`/`m` JIT fast paths.

---

### Stage 3 — JSC-Inspired Clean CFG-SSA L2 Compiler Replacement + LexWeb Blink-Grade 3× Pass
**Projected after Stage 3:** Octane `~64K–66.5K` (**85–88% V8**), AWFY `~7.4–7.7 ms` (**85–88% V8**), Speedometer `~21–23.5` (**78–87% Chrome**).
**Core LOC Impact:** Deleting old `js_l2.lxl` (`32,516` LOC) after cutover to modular `lexjs/l2_*.lxl` (`~20–23K` LOC) **drops Core LOC by ~10K** (from `~95K` → **`~85K`**)!
**Coordinator Prep:** Land `WatchpointSet` + `FieldType::Class` schema metadata in `js_cage.lxl` and ~25-line `LEXJS_L2_SSA=1` dispatch toggle in `js_jit.lxl` before spawning 3A & 3B.
**File overlap between Lanes A & B:** **0 files** (`lexjs/l2_*.lxl` vs `lexweb/{css,layout,render,dom}/`).

#### Lane A — Clean Modular CFG-SSA Optimizing Compiler (`lexjs/l2_*.lxl`, behind `LEXJS_L2_SSA=1`)
- **Wave 3A.1 — CFG-SSA IR, Bytecode Lowering, Speculative Types & Watchpoints (`lexjs/l2_ssa.lxl`, ~6K LOC)**
  - Clean Braun-style SSA construction over basic blocks with explicit `Phi`, `SafepointState` (compact deopt metadata), and speculative type lattice (`I32`, `F64`, `Bool`, `Str`, `Obj(shape)`, `Arr(kind)`, `TA(kind)`, `Any`).
  - Native support for all functions previously rejected by old L2: `len >= 1` (`DeltaBlue` `<arrow>#6`), `try/catch` (`OP_THROW` → deopt, zero cost on happy path for `Gameboy`/`PdfJS`), `INTR_SUPER_CALL_FWD (27)`, `for..in`, and `arguments` access.
  - Non-speculative `UNINIT` cold-arm lowering (out-of-line IC-populating stub instead of hard deopt → kills `Typescript`'s 755 deopts & 2.6× recompile churn).
  - On-demand `SREP_F64` promotion (`NBody`/`CD`) + `FieldType::Class` + `WatchpointSet` for globals, prototypes, and immutable upvalues (`DeltaBlue`, `Gameboy`, `Box2D`, `EarleyBoyer`, `Typescript`).
- **Wave 3A.2 — SSA Optimization Pipeline (`lexjs/l2_opt.lxl`, ~6K LOC)**
  - **GVN + LICM across safepoints** (hoist `this` shape, `ovPtr`, `TA_DATA`, `ARR_LEN`, `CONST_F64`, immutable upvalues, `SLOT_CONTRACT`; elide `SFLAG_HAS_CAP7` on proven schemas; skip saturated `slotRepUpdate`).
  - **SSA Simplifications:** `TO_BOOL(BOX_I32/F64/PTR/BOOL)`, compare-branch fusion (`L2_BRANCH_CMP_*`), FP constant folding, integer-preserving numeric specialization (`Bounce`), immutable upvalue & module-enum constant folding (`Typescript`/`Earley`).
  - **Polymorphic Inlining & Devirtualization:** 2–4 way speculative dispatch + inlining, HOF loop-callee inlining (`Vector.forEach`/`Set.forEach`/`hasSome` with closure propagation), upvalue `CALL_CLOSURE` inlining, and `arguments` scalar-replaced inlining (`sc_list`/`sc_append`).
  - **JSC `ObjectAllocationSinking` (Partial Escape Analysis):** Sink `NEW_OBJ`, `NEW_ENV` + `ST_UPVAL`, `GET_ITER`/`ITER_NEXT` (`for..of`), and `arguments` allocations out of hot paths (even when conditionally escaping!), rematerializing only on cold/deopt exits.
- **Wave 3A.3 — Global RegAlloc & Compact x86-64 Backend (`lexjs/l2_alloc.lxl` + `lexjs/l2_x64.lxl`, ~8–10K LOC)**
  - **Linear-scan global register allocator with loop-boundary live-range splitting** (kills `Box2D`'s 35–42 spills!).
  - **Callee-saved GPR rooting for non-copying Immix:** Because Immix never moves objects, keep hot `REP_VAL`/`REP_PTR` values in callee-saved GPRs across safepoints — spill & scan callee-saved regs only inside the cold GC slow-path trampoline (zero hot-path spill instructions, kills `EarleyBoyer` 18 GC spills + `NEW_OBJ` `L2_SOFT` deopts!).
  - **Compact intra-block dense/pure-kind `LD_ELEM`/`ST_ELEM`** (eliminates `push/pop` kind tracking & redundant card barriers on SMI/bool arrays → shrinks `Permute` `swap` from ~110 insns to ~8 insns and cuts `Havlak` L1i misses).
  - **Shared compact cold-stub pool** (slashes `coldKB` from 2.5–3× `hotKB` to <0.8×, eliminating `Typescript`'s 75 MB codegen & 4.8× L1i misses) + lightweight self-recursive entry point (`Permute`/`Queens`/`Towers`).
- **Wave 3A.4 — Shadow Verification & Atomic Cutover**
  - Verify `LEXJS_L2_SSA=1` passes 100% of correctness, `16/16` diff, `500/500` fuzz, `LXL_CHECK=1`, `20/20` Speedometer, and beats old `js_l2.lxl` on Octane + AWFY + Speedometer.
  - Flip default to CFG-SSA L2 and **delete old `lexjs/js_l2.lxl` (`-32,516` LOC)**.

#### Lane B — LexWeb Blink-Grade 3× Engine Pass (Outside LexJS Core)
- **Wave 3B.1 — CSS Selector Bloom Filter, Rule Bucketing & Sibling Style Sharing**
  - *Owned files:* `lexweb/css/cascade.lxl`, `lexweb/css/selector.lxl` (or matching CSS files).
  - Add per-ancestor-chain 64-bit Bloom filter for O(1) descendant-selector rejection + tag/class/id rule indexing.
  - Implement WebKit/Blink-style **Sibling Style-Sharing Cache** (identical tag + classes + attributes + inline-style absence reuse computed style directly — massive wins on `Lit`, `Svelte`, `TodoMVC-Complex-DOM`, `Nuxt`, `jQuery`).
- **Wave 3B.2 — Incremental Layout Invalidation, Text-Shaping Cache & Fast Paint**
  - *Owned files:* `lexweb/css/layout.lxl`, `lexweb/css/paint_lexui.lxl`, `lexweb/dom/svg.lxl` / canvas / font text-measure modules.
  - LRU cache for glyph/word/run measurements (`textMeasure` cache) so repeated todo/news/chart labels never re-shape.
  - Optimize `layout_replayCachedSubtree`, SVG transform/path emission (`React-Stockcharts-SVG`), and zero-copy LexUI wire batching (`Svelte`, `Perf-Dashboard`).

---

### Stage 4 — JSC `VM`/`Realm` Split + Concurrent L2 & GC + 100%-of-V8 Boosters
**Projected after Stage 4:** **Octane ≥ 76,000 (100%+ V8)**, **AWFY ≤ 6.50 ms (100%+ V8)**, **Speedometer ≥ 27.5 / ≤ 36.4 ms (100%+ Chrome)**.
**Core LOC:** `~85K + ~4.5K = ~89.5K` (**>10K under the 100K target, >20K under the 110K ceiling!**).

#### Execution Ordering for Stage 4 (Maintaining Strict Zero-Conflict Parallelism)
- **Wave 4A.1 (Lane A — `lexjs/l2_*.lxl`, `lexjs/js_jit.lxl`):** **Background Worker-Thread L2 Compilation** — serialize immutable bytecode + IC feedback + schema snapshot to a worker thread, emit machine code into a dedicated code buffer, and publish entrypoint atomically at safepoints (eliminates synchronous L2 compile latency on `Typescript`, `PdfJS`, `Box2D`, `Gameboy`, and Speedometer).
- **Wave 4B.1 (Lane B — `lexjs/js_compile.lxl`, `lexjs/js_bc.lxl`, `lexweb/js/web_api.lxl`, `lexweb/benchmarks/run_speedometer3.lxl`):** **JSC `VM` / `JSGlobalObject` (Engine vs Realm) Split & Cross-Reload Script/Code Cache** — decouple immutable `CompiledScript`/`FunctionTemplate` bytecode and persistent `memfd` W^X code arena from per-page `Realm` (`globalOff`, prototypes, DOM window) so LexWeb reuses compiled scripts across reloads & Speedometer iterations (legitimately matching Chromium's per-isolate cache; note: Coordinator lands the small `Engine` struct header first before 4A.1 + 4B.1 run concurrently).
- **Wave 4A.2 (Lane A — `lexjs/js_cage.lxl`, `lexjs/js_gc_x64.lxl`):** **Concurrent Major GC Marking & Sweeping + Fast Copying Semi-Space Nursery (Scavenger)** — run Major mark/sweep on a background helper thread with SATB write-barrier buffer & fast safepoint remark, AND add a compact 2–4 MB bump-pointer copying nursery so dead short-lived objects cost **zero** to collect (`Splay`, `SplayLatency`, `Havlak`, `EarleyBoyer`, `Typescript`, `PdfJS`, `Speedometer`).
- **Wave 4B.2 (Lane B — `lexweb/dom/arena_dom.lxl`, `lexweb/js/web_api.lxl`, `lexjs/l2_x64.lxl` [after 4A.1]):** **Direct `TAG_DOM_NODE` Zero-Wrapper JIT Fast Paths + Stage-4 Numeric Codegen Polish** — expose flat `DomArena` parent/firstChild/nextSibling/nodeType tables at a fixed pointer so LexJS JIT reads hot DOM links in ~5 instructions with zero wrapper or bridge call (beating V8↔Blink), plus `x86-64-v3` **FMA (`vfmadd213sd`)**, loop unrolling/peeling + range-analysis BCE, and register-passed unboxed self-recursion ABI (`Box2D`, `Mandreel`, `zlib`, `Permute`, `Queens`, `NBody`, `CD`).

---

### Stage 5 — Final 90% Tail Tuning, Verification & Release (Coordinator)
1. Re-profile all 51 benchmarks (`17 Octane + 14 AWFY + 20 Speedometer`) to identify any remaining 1–3% tail regressions and polish.
2. Run complete verification suite:
   - `LXL_CHECK=1` on `test_es6`, `test_v3_m1..m3`, `test_v3_embed`, `test_bigint`, `test_es2025`, `test_regexp_es2024`, `test_intl`.
   - `diff/run.sh` (expanded with BigInt/ES2025/RegExp/Intl tests), `1000`-seed fuzz (`bad=0`), Box2D checksum exact.
   - LexWeb `13/13` `test_v3_web_smoke`, `163/163` `test_lexjs_web_api`, `20/20` Speedometer 3.1.
   - Invariants: core LOC `≤ 100,000`, `mprotect == 0`, `hotStart == 12288`.
3. Rebuild all 6 LexWeb binaries + `lexjs-cli` + `bench-speedometer3`, run serialized fixed-3.8 GHz benchmarks vs QuickJS / SpiderMonkey 140 / V8 / Chromium 159, update `LEXJS.md`, `LEXWEB.md`, `README.md`, regenerate SVGs, and push `main`.

---

## 5. Projected Core LOC & Performance Trajectory

| After Stage | Core LOC (Cap 100K) | Separate `intl/` | Octane 2.0 (% V8) | AWFY (% V8) | Speedometer 3.1 (% Chrome) |
|---|---:|---:|---:|---:|---:|
| **Baseline** | `87,717` | `0` | `50,166` (66.2%) | `10.53 ms` (62.2%) | `6.65` / `150.4 ms` (24.5%) |
| **Stage 1** (Runtime/PICs/Arena + LexWeb 2×) | `~89,500` | `0` | `~57,000` (75%) | `~8.7 ms` (75%) | `~15.5` / `~64 ms` (57%) |
| **Stage 2** (BigInt + ES2025 + `Intl` + RegExp) | `~94,300` | `~3,200` | `~57,000` (75%) | `~8.7 ms` (75%) | `~15.5` / `~64 ms` (57%) |
| **Stage 3** (CFG-SSA L2 Cutover + LexWeb 3×) | **`~85,000`** *(−10K!)* | `~3,200` | `~65,000` (86%) | `~7.5 ms` (87%) | `~22.5` / `~44.5 ms` (83%) |
| **Stage 4** (VM/Realm Cache + Concurrent L2/GC + Copying Nursery + Direct DOM JIT + FMA/Unroll) | **`~89,500`** ✓ | `~3,200` | **`≥ 76,000` (100%+)** ✓ | **`≤ 6.50 ms` (100%+)** ✓ | **`≥ 27.5` / `≤ 36.4 ms` (100%+)** ✓ |

---

## 6. Key Risks & Mitigations

| Risk | Mitigation |
|---|---|
| **CFG-SSA L2 cutover regressions or subtle semantic bugs** | Built completely behind `LEXJS_L2_SSA=1` in separate `lexjs/l2_*.lxl` files while `js_l2.lxl` stays green on `main`; old `js_l2.lxl` is only deleted after 100% test/diff/fuzz/Speedometer parity AND benchmark wins. |
| **Concurrent L2 / GC race conditions or W^X violations** | Worker thread compiles only from an immutable snapshot and writes only to RW-mapped code pages (maintaining `mprotect == 0`); SATB write-barrier + strict `LXL_CHECK=1` & stress-fuzzing under high GC frequency. |
| **Merge conflicts between 2 concurrent agents** | Every paired wave has 0% file overlap (`lexjs/` vs `lexweb/`, or core vs `lexjs/intl/` + `js_regex_*`); shared ~15–25 line hooks are landed on `main` by the Coordinator prior to branching. |
| **Benchmark noise from parallel runs** | Agents never toggle `cpu-boost` or run timed benchmarks; Coordinator runs all fixed-3.8 GHz A/B benchmarks serially under `flock ~/tpch/.bench.lock` after each merge. |
