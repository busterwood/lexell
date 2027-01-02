# LexJS

**A fast, small, modern JavaScript engine written in pure Lexell.**

LexJS runs ES6–ES2025 JavaScript (including `BigInt`, ES2024 `RegExp`, `WeakRef`/`FinalizationRegistry`, `async function*`, and ECMA-402 `Intl`) inside a single **4.9 MB** executable (**114,590 core lines of code**, no C++ or LLVM dependency) with a built-in optimizing x86-64 compiler running full off-thread SSA lowering and codegen across a zero-copy 4-lane concurrent Lexell Cell pool, watchpoint-based code invalidation, a native regular-expression compiler, and a concurrent background x86-64 AVX2 garbage collector (concurrent marking + preclean, string sweeping, and POPCNT Immix sweeping). Measured at a fixed **3.8 GHz** clock (`cpu-boost off`), it **beats V8 JIT across Octane 2.0, SunSpider 1.0.2, and AreWeFastYet**, and passes **27/27** JetStream 2.2 JavaScript workloads (including all 9 Web Tooling Benchmark bundles): reaching **75,506** on **Octane 2.0** (**101.2% of V8 JIT** [`74,627`, **+879 pts**], **1.88× faster** than Firefox 140's SpiderMonkey [`40,151`, **+35,355 pts**]), **6.53 ms** on **AreWeFastYet** (**1.02× faster than V8 JIT** [`6.67 ms`], **2.32× faster than SpiderMonkey** [`15.14 ms`, 14/14 wins]), **138.1 ms** on **SunSpider 1.0.2** (**1.09× faster than V8 JIT** [`150.3 ms`]), and **100.07** across the 23 shared **JetStream 2.2** subtests (**106.43** across all 27/27 vs SpiderMonkey `146.91`, matching SpiderMonkey at **0.97×** on the 14 non-WTB subtests [`246.50 vs 254.07`], beating V8 JIT on `gaussian-blur` [127%] and SpiderMonkey on 8/27 subtests: `cdjs` [2.55×], `ML` [2.00×], `async-fs` [1.28×], `hash-map` [1.20×], `Babylon` [1.19×], `gaussian-blur` [1.18×], `json-stringify-inspector` [1.15×], and `float-mm.c` [1.05×]).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-bench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-bench-light.svg">
  <img alt="LexJS benchmark comparison against SpiderMonkey 140 and V8 JIT at fixed 3.8 GHz across Octane 2.0, SunSpider 1.0.2, AreWeFastYet, and JetStream 2.2" src="lexell/docs/charts/lexjs-bench-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lexell/docs/charts/lexjs-size-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="lexell/docs/charts/lexjs-size-light.svg">
  <img alt="LexJS source codebase size, CLI binary size, and clean release build time compared to QuickJS, SpiderMonkey 140, and Node.js / V8" src="lexell/docs/charts/lexjs-size-light.svg">
</picture>

> [!NOTE]
> **Fixed 3.8 GHz clock (`cpu-boost off`):** All LexJS, QuickJS, SpiderMonkey 140, and V8 JIT results on this page and in the charts above are measured with CPU turbo boost disabled at a fixed **3.8 GHz** for thermal repeatability (matching [PERFORMANCE.md](PERFORMANCE.md) and [LEXDB.md](LEXDB.md)). Because 3.8 GHz is ~25% below this Ryzen 7 8745HS's ~5.1 GHz boost clock, absolute scores for every engine are ~25% lower than turbo-boost runs (for example, `75,506` Octane at 3.8 GHz corresponds to ~`101,000` with turbo boost enabled, while relative ratios stay unchanged).

## Highlights

- **Beats V8 JIT on Octane 2.0, SunSpider 1.0.2, and AreWeFastYet; passes 27/27 on JetStream 2.2.** On a single Linux x86-64 machine at a fixed **3.8 GHz** clock (`cpu-boost off`):
  - **Octane 2.0 (17/17):** **75,506** geomean — **101.2% of V8 JIT** (`74,627`, **+879 pts**, beating V8 JIT on **`MandreelLatency` (217%)**, **`RegExp` (126%)**, **`RayTrace` (120%)**, **`SplayLatency` (116%)**, and **`Splay` (104%)** — and reaching **100%** on `Crypto`, **99%** on `zlib`, **98%** on `CodeLoad` and `Richards`, **95%** on `Mandreel`, **94%** on `NavierStokes`, **91%** on `EarleyBoyer`, **87%** on `Gameboy` and `Typescript`, **86%** on `Box2D`, **80%** on `DeltaBlue`, and **77%** on `PdfJS`), **1.88× faster than SpiderMonkey 140** (`40,151`, **15/17** wins), and **20.7× faster than QuickJS** (`3,641`, **17/17** wins).
  - **SunSpider 1.0.2 (26/26):** **138.1 ms** total — **1.09× faster than V8 JIT** (`150.3 ms`, winning **17/26** tests) and **3.28× faster than QuickJS** (`452.3 ms`, winning **26/26**).
  - **AreWeFastYet (14/14):** **6.53 ms** geomean — **1.02× faster than V8 JIT** (`6.67 ms`, beating V8 on `Sieve` [`1.56×`], `Json` [`1.40×`], `Storage` [`1.03×`], `Permute` [`1.02×`], and `Mandelbrot` [`1.01×`]), **2.32× faster than SpiderMonkey 140** (`15.14 ms`, **14/14** wins), and **30.0× faster than QuickJS** (`195.73 ms`, **14/14** wins).
  - **JetStream 2.2 (27/27):** **100.07** geomean on the 23 subtests shared with V8 JIT (**47.3% of V8 JIT** [`211.70`], **73.0% of SpiderMonkey 140** [`137.00`]) and **106.43** across all 27/27 (**72.4% of SpiderMonkey 140** [`146.91`], **4.16× faster than QuickJS** on its 21 passing tests [`113.60 vs 27.30`]). Nearly matches SpiderMonkey on the 14 non-WTB subtests (**246.50** vs SM `254.07` [97.0%] and V8 `413.31` [59.6%], beating V8 on `gaussian-blur` [127%] and SpiderMonkey on `cdjs` [2.55×], `ML` [2.00×], `async-fs` [1.28×], `hash-map` [1.20×], `Babylon` [1.19×], `gaussian-blur` [1.18×], `json-stringify-inspector` [1.15×], and `float-mm.c` [1.05×]); active optimization target on short 5-iteration webpack tooling bundles (`*-wtb`) and ES6 generators/classes.
- **Tiny footprint & ~5-second clean builds.** The core engine is **114,590 lines** across 24 pure-Lexell modules (plus an optional 5,442-line `lexjs/intl/` module), compiles from scratch to a standalone **4.9 MB** stripped executable in **4.73 s** with `-O` (**3.15 s** without `-O`, single-threaded `lxlc`, ~24K–36K LOC/s, zero C++/LLVM/Rust/Ninja toolchain — even the full headless LexWeb browser + LexJS + Speedometer harness builds in ~7 s with `-O`), and is roughly **11×–12× fewer lines of code** than SpiderMonkey 140 (`1.21M–1.34M`), **12×–17× fewer lines** than V8 (`1.33M–1.94M`), **7.1× smaller** binary than SpiderMonkey 140 (`35 MB` CLI + `36 MB` shared library), and **30× smaller** than Node.js (`146 MB`).
- **Broad modern JavaScript support.** Supports ES5 through ES2025 core syntax and built-ins: `let`/`const`, arrow functions, classes (`extends`, `super`, `#private`, static blocks), destructuring, spread/rest, template literals, `?.`, `??`, `**`, `for..of`, `BigInt` + `BigInt64Array`/`BigUint64Array`, `Symbol`, `Map`/`Set`/ephemeron `WeakMap`/`WeakSet`, `WeakRef`/`FinalizationRegistry`, `Promise`/`AggregateError`/`Promise.any`/`Promise.try`, all 13/13 `Proxy`/`Reflect` traps, generators, `async`/`await`, `async function*` + `for await..of`, ES modules, ES2024 `RegExp` (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`), optional hybrid ECMA-402 `Intl` (`dlopen` ICU + pure-Lexell fallback), typed arrays, `ArrayBuffer`/`DataView`, UTF-16 strings, `JSON`, `Date`, `Math`, and `Error` (`cause` + source file/line/column stack traces).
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

All results below were measured back-to-back on the same **AMD Ryzen 7 8745HS** running Linux `x86_64` at a **fixed 3.8 GHz clock (`cpu-boost off`)** (LexJS, V8, and all JetStream 2.2 engines updated **2 January 2027**; QuickJS & SpiderMonkey Octane/SunSpider/AWFY measured **29 December 2026**) via [`lexweb/benchmarks/run_js_bench.py`](lexweb/benchmarks/run_js_bench.py) (serialized, unmodified benchmark suites):

- **LexJS** — `lexjs/cli/lexjs_cli.lxl` compiled with `lxlc -O` (`4.9 MB` stripped)
- **QuickJS** — `2026-06-04` (`2.9 MB` stripped, bytecode interpreter)
- **SpiderMonkey 140** — `js140` (`JavaScript-C140.17.0`, Firefox 140 ESR engine with full JIT)
- **V8 JIT** — Node.js `v26.14.0` with full multi-tier JIT

### Summary (fixed 3.8 GHz)

| Suite | Metric | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---|---:|---:|---:|---:|
| **Octane 2.0** (17/17) | Geomean score (higher ↑) | **75,506** | 3,641 | 40,151 | 74,627 |
| **SunSpider 1.0.2** (26/26) | Total ms (lower ↓) | **138.1 ms** | 452.3 ms | 101.0 ms | 150.3 ms |
| **AreWeFastYet** (14/14) | Geomean ms (lower ↓) | **6.53 ms** | 195.73 ms | 15.14 ms | 6.67 ms |
| **JetStream 2.2** (23/27 shared w/ V8\*; 27/27 pass) | Geomean score (higher ↑) | **100.07** *(106.43 all 27)* | 27.30 *(21/27)* | 137.00 *(146.91 all 27)* | 211.70 |

\*On the standalone JetStream 2.2 CLI harness, LexJS and SpiderMonkey 140 both pass **27/27** subtests; Node.js / V8 errors on 4 subtests (`float-mm.c` and the 3 `stanford-crypto-*` scripts), and QuickJS passes 21/27 (failing `Basic` and timing out at 45 s on 5 others). The shared 23-subtest geomean compares LexJS, SpiderMonkey 140, and V8 JIT on the exact same 23 subtests.

### Octane 2.0 (17/17 — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Richards` | **48,914** | 1,425 | 18,039 | 50,058 | **2.71×** | **98%** |
| `DeltaBlue` | **98,073** | 1,210 | 16,483 | 122,173 | **5.95×** | **80%** |
| `Crypto` | **49,887** | 1,310 | 25,806 | 50,079 | **1.93×** | **100%** |
| `RayTrace` | **164,426** | 2,503 | 36,333 | 136,602 | **4.53×** | **120%** |
| `EarleyBoyer` | **95,006** | 3,283 | 51,930 | 104,057 | **1.83×** | **91%** |
| `RegExp` | **14,365** | 467 | 10,819 | 11,433 | **1.33×** | **126%** |
| `Splay` | **50,875** | 5,283 | 28,848 | 49,082 | **1.76×** | **104%** |
| `SplayLatency` | **145,564** | 13,894 | 57,372 | 125,955 | **2.54×** | **116%** |
| `NavierStokes` | **44,091** | 2,637 | 27,492 | 46,746 | **1.60×** | **94%** |
| `PdfJS` | **58,201** | 6,575 | 61,577 | 75,559 | 0.95× | **77%** |
| `Mandreel` | **62,954** | 1,198 | 26,020 | 66,007 | **2.42×** | **95%** |
| `MandreelLatency` | **207,717** | 8,464 | 71,217 | 95,869 | **2.92×** | **217%** |
| `Gameboy` | **111,590** | 8,698 | 92,009 | 128,300 | **1.21×** | **87%** |
| `CodeLoad` | **48,285** | 20,164 | 57,099 | 49,084 | 0.85× | **98%** |
| `Box2D` | **113,861** | 4,961 | 59,040 | 133,103 | **1.93×** | **86%** |
| `zlib` | **106,789** | 2,045 | 88,281 | 107,768 | **1.21×** | **99%** |
| `Typescript` | **96,376** | 17,450 | 82,262 | 111,164 | **1.17×** | **87%** |
| **Geomean** | **75,506** | **3,641** | **40,151** | **74,627** | **1.88×** | **101.2%** |

### JetStream 2.2 (27/27 JS workloads — fixed 3.8 GHz, higher score is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Air` | **215.87** | 113.41 | 398.34 | 538.49 | 0.54× | 40% |
| `Basic` | **341.11** | — | 479.27 | 862.29 | 0.71× | 40% |
| `ML` | **97.53** | — | 48.84 | 145.91 | **2.00×** | 67% |
| `Babylon` | **406.05** | 96.53 | 342.02 | 772.13 | **1.19×** | 53% |
| `cdjs` | **188.04** | 17.80 | 73.67 | 199.21 | **2.55×** | **94%** |
| `FlightPlanner` | **413.89** | 132.42 | 667.31 | 746.91 | 0.62× | 55% |
| `OfflineAssembler` | **98.25** | — | 119.52 | 151.50 | 0.82× | 65% |
| `UniPoker` | **238.43** | 56.85 | 531.18 | 513.01 | 0.45× | 46% |
| `async-fs` | **185.32** | 15.35 | 144.43 | 531.72 | **1.28×** | 35% |
| `float-mm.c` | **14.84** | — | 14.17 | — | **1.05×** | — |
| `hash-map` | **318.31** | 20.81 | 264.76 | 502.87 | **1.20×** | 63% |
| `ai-astar` | **440.36** | 68.49 | 518.50 | 627.25 | 0.85× | 70% |
| `gaussian-blur` | **473.46** | — | 401.29 | 371.84 | **1.18×** | **127%** |
| `stanford-crypto-aes` | **332.08** | 43.58 | 385.50 | — | 0.86× | — |
| `stanford-crypto-pbkdf2` | **222.82** | 52.14 | 581.84 | — | 0.38× | — |
| `stanford-crypto-sha256` | **481.36** | 48.13 | 730.63 | — | 0.66× | — |
| `json-stringify-inspector` | **302.42** | 82.84 | 263.93 | 519.65 | **1.15×** | 58% |
| `json-parse-inspector` | **154.66** | 95.30 | 223.47 | 216.56 | 0.69× | 71% |
| `acorn-wtb` | **32.51** | 4.47 | 33.77 | 77.81 | 0.96× | 42% |
| `babylon-wtb` | **25.83** | 7.94 | 41.18 | 83.81 | 0.63× | 31% |
| `chai-wtb` | **40.86** | 23.67 | 146.88 | 133.29 | 0.28× | 31% |
| `coffeescript-wtb` | **16.09** | — | 55.46 | 55.04 | 0.29× | 29% |
| `espree-wtb` | **33.30** | 3.03 | 38.04 | 86.16 | 0.88× | 39% |
| `jshint-wtb` | **22.37** | 14.28 | 61.17 | 79.93 | 0.37× | 28% |
| `lebab-wtb` | **23.05** | 11.77 | 65.23 | 80.73 | 0.35× | 29% |
| `prepack-wtb` | **27.80** | 13.06 | 50.49 | 58.52 | 0.55× | 48% |
| `uglify-js-wtb` | **12.61** | 9.35 | 34.39 | 46.92 | 0.37× | 27% |
| **Geomean (14 non-WTB shared)** | **246.50** | — | **254.07** | **413.31** | **0.97×** | **59.6%** |
| **Geomean (9 WTB shared)** | **24.62** | — | **52.41** | **74.77** | **0.47×** | **32.9%** |
| **Geomean (23/27 shared w/ V8)** | **100.07** | — | **137.00** | **211.70** | **0.73×** | **47.3%** |
| **Geomean (27/27 all)** | **106.43** | *(27.30 on 21)* | **146.91** | — | **0.72×** | — |

### SunSpider 1.0.2 (26/26 — fixed 3.8 GHz, median ms of 5 runs, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT |
|---|---:|---:|---:|---:|
| `3d-cube` | **8.55** | 16.74 | 4.12 | 7.52 |
| `3d-morph` | **4.22** | 13.64 | 3.37 | 7.88 |
| `3d-raytrace` | **8.94** | 13.45 | 5.27 | 9.25 |
| `access-binary-trees` | **1.63** | 8.82 | 1.72 | 2.31 |
| `access-fannkuch` | **5.13** | 34.06 | 4.41 | 6.09 |
| `access-nbody` | **2.62** | 13.88 | 1.67 | 5.30 |
| `access-nsieve` | **2.58** | 16.80 | 1.99 | 6.79 |
| `bitops-3bit-bits-in-byte` | **1.04** | 7.72 | 0.61 | 0.91 |
| `bitops-bits-in-byte` | **1.60** | 16.12 | 1.18 | 1.53 |
| `bitops-bitwise-and` | **1.03** | 9.17 | 1.28 | 1.50 |
| `bitops-nsieve-bits` | **4.86** | 14.46 | 2.94 | 7.77 |
| `controlflow-recursive` | **1.11** | 5.97 | 1.32 | 1.38 |
| `crypto-aes` | **6.73** | 13.38 | 4.47 | 7.37 |
| `crypto-md5` | **2.83** | 6.80 | 2.20 | 2.05 |
| `crypto-sha1` | **2.30** | 6.10 | 2.36 | 2.42 |
| `date-format-tofte` | **8.04** | 23.29 | 5.50 | 7.65 |
| `date-format-xparb` | **10.25** | 15.57 | 4.66 | 3.69 |
| `math-cordic` | **1.52** | 18.60 | 2.02 | 5.56 |
| `math-partial-sums` | **4.42** | 9.58 | 2.79 | 10.32 |
| `math-spectral-norm` | **1.29** | 7.62 | 0.90 | 1.21 |
| `regexp-dna` | **4.54** | 77.27 | 7.93 | 3.88 |
| `string-base64` | **5.96** | 13.21 | 3.24 | 6.78 |
| `string-fasta` | **7.59** | 18.54 | 3.70 | 8.18 |
| `string-tagcloud` | **19.83** | 23.00 | 7.34 | 10.39 |
| `string-unpack-code` | **13.57** | 38.68 | 19.94 | 14.27 |
| `string-validate-input` | **5.96** | 9.87 | 4.11 | 8.30 |
| **Total** | **138.1 ms** | **452.3 ms** | **101.0 ms** | **150.3 ms** |

### AreWeFastYet (14/14 — ES6, fixed 3.8 GHz, median ms of 7 runs after 3 warmups, lower is better)

| Benchmark | LexJS | QuickJS | SpiderMonkey 140 | V8 JIT | vs SM | vs V8 JIT |
|---|---:|---:|---:|---:|---:|---:|
| `Bounce` | **0.80** | 33.30 | 3.54 | 0.76 | **4.43×** | **1.05×** |
| `CD` | **62.80** | 1,838.87 | 127.88 | 58.64 | **2.04×** | 1.07× |
| `DeltaBlue` | **19.84** | 481.03 | 68.32 | 19.47 | **3.44×** | **1.02×** |
| `Havlak` | **82.06** | 2,790.40 | 170.17 | 73.03 | **2.07×** | 1.12× |
| `Json` | **4.75** | 178.44 | 14.10 | 6.63 | **2.97×** | **0.72×** |
| `List` | **2.57** | 66.06 | 5.30 | 2.50 | **2.06×** | **1.03×** |
| `Mandelbrot` | **35.96** | 649.10 | 36.11 | 36.37 | **1.00×** | **0.99×** |
| `NBody` | **7.85** | 356.54 | 14.17 | 7.51 | **1.81×** | **1.05×** |
| `Permute` | **2.29** | 67.96 | 4.91 | 2.34 | **2.14×** | **0.98×** |
| `Queens` | **1.48** | 38.48 | 3.25 | 1.46 | **2.20×** | **1.01×** |
| `Richards` | **19.42** | 632.76 | 47.84 | 17.10 | **2.46×** | 1.14× |
| `Sieve` | **1.35** | 37.20 | 3.84 | 2.11 | **2.84×** | **0.64×** |
| `Storage` | **2.77** | 90.64 | 7.38 | 2.86 | **2.66×** | **0.97×** |
| `Towers` | **3.71** | 96.79 | 7.63 | 3.37 | **2.06×** | 1.10× |
| **Geomean** | **6.53 ms** | **195.73 ms** | **15.14 ms** | **6.67 ms** | **2.32×** | **0.98×** |

### Where V8 and SpiderMonkey are still ahead

- **JetStream 2.2 Web Tooling bundles (`*-wtb`)**: Short 5-iteration runs over large webpack bundles (`acorn`, `babylon`, `chai`, `coffeescript`, `espree`, `jshint`, `lebab`, `prepack`, `uglify-js`) are dominated by cold/baseline execution, megamorphic property/method ICs, string/regex scanning, and tier-up latency (`24.62` vs V8 `74.77` geomean).
- **ES6 generators, `async`/`await`, and `for..of` (`Basic`, `async-fs`, `Air`, `UniPoker`)**: Generator state-machine resume, Promise/microtask overhead, `Map`/`Set` iteration, and Unicode `/u` RegExp paths still leave 2×–3× headroom against V8.
- **Large parser- and compiler-style apps (`PdfJS`, `Typescript`, `Babylon`, `FlightPlanner`)**: Heavy object-graph mutation, short-string concatenation/flattening, loop-containing helper calls, and dynamic dictionary lookups still leave headroom against V8.
- **Large allocation-heavy graphs (`Havlak`)**: Multi-worker parallel young-generation scavenging and pointer-compacting evacuation still give V8 a small edge over LexJS's single-threaded minor GC + concurrent background Major GC.
- **Short startup-sensitive scripts (`SunSpider`)**: SpiderMonkey compiles hot paths very quickly from compact inline-cache templates (`101.0 ms` vs `138.1 ms` on LexJS / `150.3 ms` on V8 at 3.8 GHz).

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

## Codebase, binary size & build speed

| Engine | Core source LOC | Files | CLI binary (stripped) | Clean release build |
|---|---:|---:|---:|---:|
| **LexJS** (`lexjs/*.lxl`) | **114,590** *(120,032 w/ `intl/`)* | **24** *(+4 `intl/`)* | **4.9 MB** | **4.73 s** *(`3.15 s` no `-O`, 1 core)* |
| **QuickJS** (`2026-06-04`) | 82,256 *(133,771 w/ `intl/`)* | 15 | 2.9 MB | — *(not timed locally)* |
| **SpiderMonkey 140** (`js/src` + `js/public`) | 1,213,011 *(1,340,877 w/ `wasm/`)* | 1,745 *(1,863 w/ `wasm/`)* | 35 MB *(+ 36 MB `libmozjs-140.so`)* | ~5–10+ min *(all cores, est.\*)* |
| **V8** (Node.js `v26.14.0`, x64 JS / all targets) | 1,334,748 / 1,936,216 | 2,912 / 3,410 | 146 MB | ~5–15+ min *(all cores, est.\*)* |

\*LexJS build times were measured locally from a clean single-threaded `lxlc` invocation with no incremental cache (Ryzen 7 8745HS; full `bench-speedometer3` browser + JS engine + Speedometer harness builds in ~7 s with `-O`). Note that `-O` actually produces a **smaller** binary (`5.0 MB` unstripped, `4.8 MB` stripped) due to inlining and dead-check elimination. SpiderMonkey/V8 figures reflect typical documented clean release compile ranges on modern 8–16 core CPUs (excluding dependency setup and V8's 10–15 GB `fetch v8` / `gclient sync`; SpiderMonkey requires Clang + Rust/Cargo + Python + `cbindgen` + ICU, V8 requires `depot_tools` + LLVM + Ninja + `mksnapshot`).

SpiderMonkey 140 counts C++, C, header, and Rust source files in `js/src` and `js/public` excluding tests (major subsystems: `jit` 505K, `vm` 179K, `builtin` 134K, `wasm` 127K, `frontend` 87K, `gc` 59K, `irregexp` 35K).

### Module breakdown

| File | Lines | Role |
|---|---:|---|
| [`lexjs/js_l2_bg.lxl`](lexjs/js_l2_bg.lxl) | 266 | Zero-copy 4-lane concurrent background L2 compiler pool via Lexell Cells (`cell.ArenaBuf`) |
| [`lexjs/js_val.lxl`](lexjs/js_val.lxl) | 285 | 64-bit boxed values, 0–6 byte inline strings, and inline 47-bit SmallBigInt |
| [`lexjs/js_xray.lxl`](lexjs/js_xray.lxl) | 320 | Zero-overhead JIT profiling maps (`perf`/`jitdump`), IR summaries, and GC diagnostics |
| [`lexjs/js_json.lxl`](lexjs/js_json.lxl) | 594 | Native `JSON.parse` / `JSON.stringify` |
| [`lexjs/js_jit_rt.lxl`](lexjs/js_jit_rt.lxl) | 641 | JIT runtime bridge helpers (deopt, exception, call, and object slow paths) |
| [`lexjs/js_x64_emit.lxl`](lexjs/js_x64_emit.lxl) | 649 | Shared Tier-1 / L2 x86-64 micro-emitters (watchpoints, barriers, probes, builtins) |
| [`lexjs/x64_v3.lxl`](lexjs/x64_v3.lxl) | 882 | `x86-64-v3` machine-code assembler (pure VEX scalar/AVX2 FP + BMI2) |
| [`lexjs/js_bc.lxl`](lexjs/js_bc.lxl) | 908 | Bytecode instructions, feedback tracking, immutable `CompiledScript` cache, and IC metadata |
| [`lexjs/js_bigint.lxl`](lexjs/js_bigint.lxl) | 1,086 | ES2020 `BigInt` arithmetic, Knuth D division, and `BigInt64Array`/`BigUint64Array` |
| [`lexjs/js_l2.lxl`](lexjs/js_l2.lxl) | 1,225 | L2 optimizing compiler facade, entry points, and tier-up orchestration |
| [`lexjs/js_regex_bt.lxl`](lexjs/js_regex_bt.lxl) | 1,662 | ES2024 backtracking `RegExp` engine (`/s`, `/y`, `/u`, `/d`, lookbehind, named groups, `\p{...}`) |
| [`lexjs/js_l2_regalloc.lxl`](lexjs/js_l2_regalloc.lxl) | 1,681 | L2 liveness analysis, linear-scan register allocation, and spill/move resolution |
| [`lexjs/js_l2_ir.lxl`](lexjs/js_l2_ir.lxl) | 3,436 | L2 SSA IR definitions, CFG/dominators, snapshot/inline-frame helpers, and verification |
| [`lexjs/js_jit_stubs.lxl`](lexjs/js_jit_stubs.lxl) | 4,532 | Tier-1 native stubs (property/element ICs, AVX2 PICs, closures, math/string/array ops) |
| [`lexjs/js_gc_x64.lxl`](lexjs/js_gc_x64.lxl) | 3,751 | Native `x86-64` AVX2 concurrent background Major GC marker/precleaner, string & POPCNT Immix sweeper, dict/splice/assign kernels |
| [`lexjs/js_regex_jit.lxl`](lexjs/js_regex_jit.lxl) | 3,856 | Native `x86-64` / AVX2 regular-expression compiler and inline match/replace stubs |
| [`lexjs/js_jit.lxl`](lexjs/js_jit.lxl) | 4,462 | JIT code cache (`W^X`), watchpoint manager, Tier-1/L2 dispatch, and direct DOM/native fast paths |
| [`lexjs/js_jit_t1.lxl`](lexjs/js_jit_t1.lxl) | 5,064 | Baseline Tier-1 `x86-64` bytecode stream compiler |
| [`lexjs/js_compile.lxl`](lexjs/js_compile.lxl) | 7,825 | Single-pass ES6–ES2025 compiler, ES modules, and cross-VM bytecode caching |
| [`lexjs/js_l2_lower.lxl`](lexjs/js_l2_lower.lxl) | 8,422 | L2 bytecode-to-SSA lowering, multi-level/loop inlining, and OSR entry generation |
| [`lexjs/js_cage.lxl`](lexjs/js_cage.lxl) | 11,213 | 4 GB heap cage, non-copying generational + concurrent Major GC, FieldType tracking, ephemerons, shapes, and strings |
| [`lexjs/js_l2_opt.lxl`](lexjs/js_l2_opt.lxl) | 14,776 | L2 optimization pipeline (GVN, LICM, alias analysis, scalar replacement, bounds/type elim, CFG threading) |
| [`lexjs/js_l2_emit.lxl`](lexjs/js_l2_emit.lxl) | 15,681 | L2 SSA-to-x86-64 code generation, deopt metadata, and watchpoint patching |
| [`lexjs/js_vm.lxl`](lexjs/js_vm.lxl) | 21,373 | Bytecode interpreter, deoptimization fallback, and ES6–ES2025 standard library |
| **Core total** | **114,590** | **24 modules** (+ [`lexjs/cli/lexjs_cli.lxl`](lexjs/cli/lexjs_cli.lxl) 182 lines; optional [`lexjs/intl/`](lexjs/intl/) 5,442 lines) |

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
- **Remaining language gaps:** `SharedArrayBuffer`/`Atomics` and WebAssembly.
- **Browser integration:** Powers [LexWeb](LEXWEB.md), passing **13/13** web smoke tests, **163/163** Web API checks, and **20/20** Speedometer 3.1 workloads (**25.17** steady / **24.18** warm / **17.13** cold at fixed 3.8 GHz — **92.7% of Chromium 159**).

## More documentation

- [LexWeb](LEXWEB.md) — clean-room multi-process web browser built in Lexell.
- [LexUI](LEXUI.md) — native GPU display protocol and widget toolkit.
- [LexDB](LEXDB.md) — SQL database server written in Lexell.
- [LexKernel](LEXKERNEL.md) — shared-nothing x86-64 operating system kernel written in Lexell.
- [Lexell README](README.md) — language overview, compiler benchmarks, and repository guide.
