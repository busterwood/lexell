# LexDB Code-Size Analysis & Radical Reduction Plan

Status: 2026-12-24, branch `analysis/lexdb-codesize` (based on `main` `a25edad8`).

This document records the quantitative code-size audit of LexDB (both source
LOC and compiled native x86-64 `.text` size), identifies both tactical
deduplication wins (~6–8% LOC) and the **8 missing abstraction layers** needed
to reach a **25%–33% source LOC reduction** (~51k–67k LOC) and **~40%–47%
binary `.text` reduction** with **zero loss of functionality or performance**,
and specifies the execution plan and tiered performance/regression gates for
Phase 1 (Composable Morsel-Driven Operator Pipeline).

---

## 1. Baseline Measurements (`a25edad8`)

### 1.1 Source Code Footprint

- **114** `lexell/cmd/lexdb*.lxl` files (all 114 transitively reachable from `lexdb.lxl`)
- **204,558 total LOC** (175,367 non-blank, non-comment LOC)
- **8,154 functions** (2,812 `pub`)
- **42 files ≥ 1,000 LOC** hold **180,709 LOC (88.3%)**
- **42 files < 300 LOC** hold **7,093 LOC (3.5%)**

| Subsystem | Source LOC | Share | Native `-O` `.text` | Key Modules |
|---|---:|---:|---:|---|
| 1. Execution & Query Engines | 64,912 | 31.7% | 4.28 MB | `lexdb_exec` (29,274), `lexdb_pipe` (19,628), `lexdb_query` (4,213), `lexdb_ht` (2,840), `lexdb_window` (2,003), `lexdb_agg*` (1,237), `lexdb_recur*`/`wcte` (1,531), `lexdb_leafk`/`vec` (1,505) |
| 2. Storage, Codecs, Access & Skip | 36,097 | 17.6% | 1.61 MB | `lexdb_store` (13,403), `lexdb_access` (4,931), `lexdb_cols` (3,801), `lexdb_skip` (3,234), `lexdb_rows` (2,757), `lexdb_page` (1,871), `lexdb_disk` (1,497), `lexdb_stats` (1,318) |
| 3. Planning, Binding & Parsing | 33,255 | 16.3% | 1.88 MB | `lexdb_parse` (15,018), `lexdb_plan` (10,336), `lexdb_bind` (3,933), `lexdb_sql` (1,898), `lexdb_tsqlparse` (1,543) |
| 4. Functions, Ops, Time, JSON, Collation | 20,320 | 9.9% | 1.08 MB | `lexdb_json` (3,049), `lexdb_lib` (3,045), `lexdb_func` (2,345), `lexdb_time` (2,070), `lexdb_ops` (1,862), `lexdb_orafn` (1,608), `lexdb_newfn` (1,563), `lexdb_tsqlfn` (1,035) |
| 5. Procedural Languages & Triggers | 16,808 | 8.2% | 0.99 MB | `lexdb_plsql` (5,689), `lexdb_tsql` (3,355), `lexdb_plpgsql` (1,936), `lexdb_oratrig` (1,875), `lexdb_routine` (1,380), `lexdb_trigger` (1,063) |
| 6. Advanced Features | 12,268 | 6.0% | 0.80 MB | `lexdb_mview` (4,727), `lexdb_graph` (3,178), `lexdb_assert` (2,132), `lexdb_csr` (894), `lexdb_sketch` (520), `lexdb_gen` (473), `lexdb_pct` (344) |
| 7. Catalogs & System Views | 10,545 | 5.2% | 0.72 MB | `lexdb_catalog` (2,294), `lexdb_syscat` (1,955), `lexdb_oracat` (1,706), `lexdb_pg` (1,293), `lexdb_oradata` (627), `lexdb_viewdep` (482) |
| 8. Wire Protocols & Auth | 10,353 | 5.1% | 0.48 MB | `lexdb_tns` (3,869), `lexdb_tds` (2,360), `lexdb_wire` (1,822), `lexdb` (744), `lexdb_pgbin` (577), `lexdb_priv` (446) |
| **Total (`lexdb*.lxl`)** | **204,558** | **100%** | **11.83 MB** | *(+1.49 MB `lib/*`, +0.39 MB runtime/glue, +0.39 MB rodata/tables = 14.10 MB `.text`)* |

### 1.2 Native Binary Footprint & Compiler Flag Experiments

Built with `lxlc lexell/cmd/lexdb.lxl`:

| Build Mode | `.text` Bytes | Delta vs `-O` | ELF File Size |
|---|---:|---:|---:|
| `-O` (default) | 14,097,192 B | baseline | 15,183,344 B (15.18 MB) |
| `-O --strip` | 14,097,192 B | 0 B | 14,676,616 B (14.68 MB, -507 KB) |
| `-O` + `LXL_FALIGN=16` | 13,985,832 B | -111 KB (-0.8%) | 15,074,688 B |
| `-O` + `LXL_LOOPS=0` | 13,934,472 B | -163 KB (-1.2%) | 15,019,952 B |
| `-O` + `LXL_INLINE=0` | 12,380,784 B | **-1.72 MB (-12.2%)** | 13,566,000 B |
| `-Os` | **10,154,736 B** | **-3.94 MB (-28.0%)** | 11,357,176 B (10.74 MB stripped) |

**Key compiler findings:**
1. **Out-of-loop runtime expansion (~2.0 MB):** `x64gen.lxl` already restricts `dropInline` to inside loops (`if (g.loops == 0 || g.optSize)`), using a compact trampoline outside loops. However, `pushInline` (`rt_arr_push`), `addByteInline` (`rt_str_append_byte`), and `memInline` (`rt_alloc` + `rt_free`) expand inline unconditionally even when `g.loops == 0` across cold parsers, DDL, and catalog builders. Gating these three on `g.loops > 0` recovers most of the ~2 MB gap without touching hot loop codegen.
2. **Cold-function inlining bloat (~1.0+ MB):** Under `-O`, `opt.lxl` inflates huge cold functions:
   - `lexdb_exec_alterTable`: 51.8 KB → **121.2 KB** (+69.5 KB, 2.3×)
   - `lexdb_exec_planSelect_w`: 37.2 KB → **95.9 KB** (+58.7 KB, 2.6×)
   - `lexdb_pg_viewRows`: 160.4 KB → **210.5 KB** (+50.1 KB; 31,358 insns, 1,830 calls)
   - `lexdb_store_Store_sampleTree`: 28.4 KB → **57.3 KB** (+28.9 KB, 2.0×)
   - `lexdb_parse_P_primary` / `P_statement` / `P_alterTable`: +66.1 KB combined
3. **Stdlib pull-in (1.49 MB):** `tls_msg` (196 KB), `collections` (167 KB), `crypto_fiat` (145 KB — P-521/P-384), `crypto_ecc` (130 KB), `x509` (105 KB), `json` (96 KB), `regex*` (155 KB), `tds`/`tns` client libs (98 KB).

### 1.3 Clone & Dead-Code Hotspots Measured

- **Top exact 10-line normalized clone clusters:**
  1. `lexdb_ht.lxl` (internal): **422 windows** (10 hand-copied hash tables: `grow` 8×, `get` 8×, `buildFilter` 5×, `getOrPut`/`put` 4×, `promote` 3×)
  2. `lexdb_pipe.lxl` ↔ `lexdb_query.lxl`: **356 windows** (24 duplicated `BNode` variants + 12 twin kernel functions totaling 2,391 LOC in `pipe` vs 1,770 LOC in `query` + 180 LOC of conversion glue)
  3. `lexdb_pipe.lxl` (internal): **325 windows** (`parAggArena` vs `parAggBatches`, `joinFromW`, `aggBatches`, `bEval`)
  4. `lexdb_rows.lxl` (internal): **194 windows** (`colsPick` 184 LOC vs `colsPickPure` 172 LOC; `decodeFormat6` 153 LOC vs `decodeTaggedAt` 96 LOC)
  5. `lexdb_query.lxl` (internal): **166 windows** (`parReadWorker` 441 LOC, `parAggWorker` 375 LOC, `parAggJoinWorker` 349 LOC duplicating the exact same leaf scan / filter / push-hash / lazy-decode loop)
  6. `lexdb_oratrig.lxl` ↔ `lexdb_plpgsql.lxl`: **164 windows** (41 identically named functions, 1,220 / 1,367 LOC, 50% exact line overlap)
  7. `lexdb_store.lxl` (internal): **155 windows** (7 `descend` paths, `scanLeavesIn` vs `scanLeavesSkipIn`, `sampleTree`, 1,306 LOC `Follower` re-implemented reader, legacy `upgradeLeaf` queue)
- **Hand-written recursive `Expr` AST walkers (`Expr.Bin` match arms):** **375 separate walkers** across **23 files** (`lexdb_parse` 88, `lexdb_plan` 74, `lexdb_exec` 62, `lexdb_bind` 39, `lexdb_mview` 24, `lexdb_recur` 17, `lexdb_sql` 13, `lexdb_assert` 11, ...).
- **Hand-written metadata codecs (`enc*`/`dec*`):** **62 functions / 1,483 LOC** (`lexdb_catalog` 613, `lexdb_mview` 503, `lexdb_skip` 302, ...).
- **Dead / test-only functions:** 15 unused private fns (99 LOC), 39 zero-caller `pub` fns (448 LOC), 51 test-only `pub` fns (385 LOC).

---

## 2. The 8 Missing Abstraction Layers (Target: 25%–33% LOC Reduction)

Incremental deduplication alone yields ~11k–15k LOC (~6–8%). Reaching **25%+ (~51,000+ LOC)** while retaining 100% of performance and functionality requires introducing **8 missing architectural abstractions**:

| # | Missing Abstraction Layer | Current Footprint | Conservative Savings | Aggressive Savings | Perf Impact |
|---|---|---:|---:|---:|---|
| 1 | **Composable Morsel-Driven Operator Pipeline** (`Source -> Operator* -> Sink`; kills `lexdb_query` twin, Engines A/B/C copies, `joinFromW` explosion, `lexdb_ht` clones, R9 row engine) | ~55,900 LOC | 14,000 LOC | 18,000 LOC | Neutral to **faster** (smaller hot `.text`, better L1i/iTLB) |
| 2 | **Single Typed `BX` Expression IR + `walkExpr`/`mapExpr` + Shared Predicate/Interval Algebra** (kills 375 AST walkers, 4 eval engines, 3 implication engines) | ~22,000 LOC | 6,000 LOC | 8,500 LOC | Neutral to **faster** |
| 3 | **True Relational Algebra IR (`RelPlan`) + Neumann-Kemper General Unnesting** (replaces 5 ad-hoc unnest passes totaling 2,911 LOC + AST/SQL rewriters in MView/Graph/Assert) | ~23,000 LOC | 6,500 LOC | 8,000 LOC | Neutral to **faster** |
| 4 | **Unified Procedural IR & VM (`ProcIR`)** (replaces 4 separate PL/SQL, T-SQL, PL/pgSQL, OraTrig lexers/parsers/interpreters) | ~18,350 LOC | 7,000 LOC | 9,000 LOC | **Faster** procedural execution; 0 SQL impact |
| 5 | **Unified `TreeReader`/`PageView` Seam + Single Row Encoding + L1 Block-Unpack SIMD Codecs** (unifies Live/Snap/Follower/Sampler readers, drops legacy row formats & 5× bit-width loops) | ~36,100 LOC | 6,500 LOC | 9,000 LOC | Neutral (L1 block unpack matches AVX2) |
| 6 | **SQL-Defined / Declarative System Catalogs + Derived `Serialize`/`Deserialize`** (replaces imperative `viewRows` + 1.5k LOC hand-written codecs) | ~12,000 LOC | 4,500 LOC | 6,000 LOC | 0 OLTP/OLAP impact; **-400 KB `.text`** |
| 7 | **Table-Driven Parser Combinators & Dialect Sugar Tables** (shrinks `lexdb_parse` 15k + `lexdb_tsqlparse` 1.5k) | ~16,560 LOC | 4,000 LOC | 5,500 LOC | Neutral |
| 8 | **Signature-Driven Function Registry (`FnRegistry`) & Alias Desugaring** (shrinks `lexdb_lib` 333 fns + `orafn`/`tsqlfn`/`func`/`newfn`) | ~15,000 LOC | 2,500 LOC | 3,500 LOC | Neutral |
| **Total** | **204,558 LOC → ~137k–153.5k LOC** | **204,558 LOC** | **51,000 LOC (24.9%)** | **67,500 LOC (33.0%)** | **100% functionality & perf retained** |

Combined with the `lxlc` out-of-loop `memInline`/`pushInline`/`addByteInline` + cold-inlining improvements (-2.0–3.0 MB), total binary `.text` drops from **14.1 MB → ~7.5–8.5 MB (-40% to -47%)**.

---

## 3. Phase 1 Detailed Design: Composable Morsel-Driven Operator Pipeline

### 3.1 Core Principle & Constraints

1. **Worker Cell purity (`lexdb_workers` / `lexdb_worker_ops`):** Worker Cells must remain global-free (no `Store`, no `Txn`, no `Shared` pools, no `DICTS` global cache) and transfer bulk data via `cell.ArenaStr`, `cell.ArenaBuf`, and `cell.FrozenBuf`.
2. **Import layer rules (`lexell/tests/lexdb/imports.py`):**
   - `lexdb_query` sits below `lexdb_worker_ops`, `lexdb_agg_arena`, and `lexdb_pipe`.
   - `lexdb_pipe` sits below `lexdb_exec` and `lexdb_setop` only; it never reads `Txn.sql` or `lexdb_store` beyond `Store`/`Txn`.
3. **Zero-allocation composition:** Use Lexell's borrowed stack closures (`&fn(...)`) for operator/sink callbacks (`onLeaf`, `onChunk`, `JoinSink`). Never allocate per-row or per-batch closures on the heap (`box fn`).
4. **Preserve every fast path:**
   - Direct zero-decode columnar aggregations (`directCountOnly`, `directStrLen`, `directIntAgg`)
   - Two-step lazy decoding (`lz.bf` -> `bTrue` -> `lz.br`) + leaf kernels (`lz.kern`, `lz.rtKern`) + raw LIKE filters (`lz.raw`)
   - Push-down hash pre-filtering (`pushCol` / `PushH` dense, `fastCnt`, `fastMap`, `SecureMap`)
   - Arena-backed Engine B parallel aggregation (`parAggArena` + `lexdb_agg_arena`)
   - Weighted count-only joins (`joinFromW`) & point-select single-row pipeline (`runPipe` / `runPointJ`)

### 3.2 Incremental Slice Plan

#### Slice M1 — Unified Pure Morsel Leaf Scanner (`lexdb_query.scanMorsel`) + `lexdb_rows.colsPick` Unification
- **Target files:** `lexell/cmd/lexdb_rows.lxl`, `lexell/cmd/lexdb_query.lxl`
- **Design:**
  1. **`lexdb_rows.lxl`:** Merge `colsPick` (184 LOC) and `colsPickPure` (172 LOC) into one `colsPickIn(s: &str, dir: &[]int, from: int, qs: &[]int, rs: &[]int, all: bool, r0: int, ps: &[]int, b: mut &Batch, bp: &Projection, usePool: bool)`. Keep `colsPick` (`usePool = true`) and `colsPickPure` (`usePool = false`) as 1-line public wrappers so no callers break.
  2. **`lexdb_query.lxl`:** Extract two composable pure primitives:
     - `filterPushHash(b: &Batch, ch: []int, pushCol: int, ph: &PushH, hasCut: bool, pushed: mut &int, cut: mut &int): []int` — single implementation of dense/fastCnt/fastMap/SecureMap runtime hash pre-filtering (replaces the verbatim 55-line copies inside `parReadWorker` and `parAggJoinWorker`).
     - `scanMorsel(slab: &str, leaves: &[]ParLeaf, lo: int, hi: int, bp: &BPlan, lz: &Lazy, rw: &[]lexdb_rows.FixedLay, conds: &[]BNode, pushCol: int, ph: &PushH, hasCut: bool, needPl: &[]bool, maxPl: int, allowSkipApart: bool, stats: mut &MorselStats, onDirectLeaf: &fn(&str, &[]int, &ParLeaf): int, onChunk: &fn(mut &Batch, &[]int): Result[bool, DbErr]): Result[bool, DbErr]`
       - Owns ONE reusable `Batch`, ONE `dir: []int`, ONE `idx: []int`, and handles ALL leaf kinds (`PL_ANY` row-format leaves, columnar `C_ANY` leaves with `onDirectLeaf` hook, raw LIKE pre-filter, `lz.kern`/`lz.rtKern` leaf kernels, two-step lazy decode `lz.bf`/`lz.br`, `bTruePure` narrowing, `filterPushHash`, and `BROWS` batching + `resetBatchInPlace`).
       - `onDirectLeaf` returns `0` (not handled -> decode normally), `1` (leaf consumed directly by fast agg -> skip decode), `2` (bail).
     - Rewrite `parReadWorker`, `parAggWorker`, and `parAggJoinWorker` as thin sinks plugged into `scanMorsel`!
  - **Expected savings:** ~700–900 LOC deleted, ~30–50 KB `.text`.

#### Slice M2 — Eliminate `lexdb_pipe` ↔ `lexdb_query` Type & Pure-Kernel Duplication
- **Target files:** `lexell/cmd/lexdb_query.lxl`, `lexell/cmd/lexdb_pipe.lxl`
- **Design:**
  1. Reuse `lexdb_query.Lazy`, `lexdb_query.PushH`, `lexdb_query.ParLeaf`, `lexdb_query.filterPushHash` directly in `lexdb_pipe` (deleting `workerLazy`, `workerPushH`, and duplicate `PushH`/`Lazy` structs + push-filter blocks in `readRows`).
  2. In `lexdb_pipe.BNode`, embed `Pure(lexdb_query.BNode)` (or split into `Pure` + the 8 non-pure variants `Gen`, `InGen`, `JsonContains`, `JsonObj`, `ReReplace`, `TextInt`, `TsMicros`, `TzPart`), delegating `bEval`, `bTrue`, `bKeyEnc`, `bAccum`, `bAccVal`, `bAccVar`, `bAccDec` straight to `lexdb_query`'s pure implementations. Delete `workerNode`, `workerNodes`, `workerOpt`, `canParBNode` (becomes a 1-line check), and ~1,000+ LOC of duplicated kernel code in `lexdb_pipe`.
  - **Expected savings:** ~1,200–1,600 LOC deleted, ~60–90 KB `.text`.

#### Slice M3 — Unified Aggregation Core (`AggCore`) & Generic Parallel Morsel Driver
- **Target files:** `lexell/cmd/lexdb_query.lxl`, `lexell/cmd/lexdb_pipe.lxl`, `lexell/cmd/lexdb_agg_arena.lxl`
- **Design:**
  1. Share the core hash-table + accumulator arrays (`AggCore`) between `lexdb_pipe.AggSt` and `lexdb_query.ParAggState`, unifying `AggSt.eat`/`accum` with `parAggEat`/`parAggAccum` and `mergeGroupAccs` with `parMergeGroupAccsPure`.
  2. Extract a single parallel morsel driver in `lexdb_pipe` (`runMorselWave`, `drainApartRows`, `emitParPartitions`) shared by `parReadTable`, `parAggBatches`, `parAggArena`, and `parAggJoin`.
  - **Expected savings:** ~1,200–1,600 LOC deleted, ~80–120 KB `.text`.

#### Slice M4 — Unified Join Probe Engine (`JoinSink`) + `lexdb_ht` Deduplication
- **Target files:** `lexell/cmd/lexdb_query.lxl`, `lexell/cmd/lexdb_pipe.lxl`, `lexell/cmd/lexdb_ht.lxl`
- **Design:**
  1. Unify `lexdb_pipe.joinFrom`/`joinTail` and `lexdb_query.parJoinFrom`/`parJoinTail` into one pure probe loop over a `&fn` `JoinSink`.
  2. Factor `joinFromW` (879 LOC) via shared probe/weight-update helpers without losing dense/hash inner-loop speed.
  3. Deduplicate `lexdb_ht.lxl` (2,840 LOC → ~1,500 LOC): unify `FastIntCount`/`FastIntMap` and `FastInt2Count`/`FastInt2Map`/`FastInt2Set`, extract `Bloom64` and shared 256-bucket promotion scaffolding.
  - **Expected savings:** ~2,200–2,800 LOC deleted, ~90–130 KB `.text`.

#### Slice M5 — Close R9 Blockers & Retire Legacy Row Engine in `lexdb_exec.lxl`
- **Target files:** `lexell/cmd/lexdb_exec.lxl`, `lexell/cmd/lexdb_plan.lxl`, `lexell/cmd/lexdb_pipe.lxl`
- **Design:** Finish remaining census shapes (correlated subquery in output/ORDER BY, 9.9 hashed probe, unbindable exprs), introduce `SET lexdb_vector = off` oracle for tests, and delete `runQuery`/`runLevel`/`materialize`/`batchLevel`/`winValues`/`winBatch`/`addToGroup`/`sortOutRows`/`eachRowBIn`.
  - **Expected savings:** ~3,000–3,500 LOC deleted, ~250–350 KB `.text`.

---

## 4. Tiered Correctness & Performance Verification Strategy

Because performance is critical and running the entire 484-test suite + every benchmark on every edit would be too slow, we use a **3-tier gate** matched to each slice's blast radius:

### Tier 1 — Per-Slice Fast Gate (run after EVERY slice, ~1–2 min)
1. **Architecture & leak-checked targeted correctness:**
   - `python3 lexell/tests/lexdb/imports.py` (exact module layer check)
   - `flock -s ~/tpch/.bench.lock env LXL_NOCACHE=1 python3 lexell/tests/lexdb.py --compiler /home/chris/Work/lexell/lexell/compiler/out/lxlc -j 4 <slice-filters>`
     - **M1 filters:** `cols_codec exec_cols exec_cols_diff exec_colsfill exec_batch exec_batchexpr exec_batchjoin exec_batchdec exec_aggpipe exec_two_level_agg exec_paragg_error exec_join exec_rightjoin exec_pipe exec_r8`
     - **M2 filters:** M1 + `exec_jsoncols exec_pctbatch exec_batchsort exec_batchindex exec_batchdml exec_subbatch exec_winpipe exec_r4 exec_r4b`
     - **M3 filters:** M1 + `exec_agg exec_aggorder exec_aggsets exec_hashagg exec_unnest_agg exec_winagg`
     - **M4 filters:** M1 + `exec_fulljoin exec_semijoin exec_joincost exec_joinorder exec_joinrange exec_joinusing exec_joinwrite exec_dmljoin tds_r4 tns_r4`
2. **Code-size measurement:**
   - `wc -l` delta on modified files + `lexdb` native `-O` `.text` byte size via `size`.
3. **Performance A/B (exclusive lock `flock ~/tpch/.bench.lock`, pinned CPUs 0–3, fixed clock `TPCH_BOOST=off` / `CB_BOOST=off`):**
   - **TPC-H SF1** (`TPCH_ONLY=lexdb TPCH_REF=/home/chris/tpch/out-baseline-1744ef99 lexell/bench/tpch/run.sh BIN ~/tpch 1 1` — verifies all 22 checksums + wall/CPU times across Engine A/B/C: `q1`, `q3`, `q5`, `q6`, `q9`, `q13`, `q18`, `q19`, `q21`).
   - **ClickBench 1M targeted queries** (`CB_ONLY=lexdb CB_QUERIES=0,1,5,18,20,21,28,32,33,39 lexell/bench/clickbench/run.sh BIN ~/clickbench-1m 1000000 1` — exercises `directCountOnly`, `directStrLen`, `directIntAgg`, `parAggArena`, `parAggBatches`, raw LIKE, `TwoLevelArena`, `CondText`, `StrLen`).
   - **OLTP point-select instruction count** (`perf stat -e instructions:u` with `LXL_HASH_SEED=1`, required for M2, M4, M5 whenever `lexdb_pipe` / `lexdb_exec` hot path is touched; zero regression allowed).

### Tier 2 — Milestone Gate (after M2 and M4, ~4–6 min)
- Multi-run interleaved A/B (3 runs each, base binary vs branch binary) on TPC-H SF1 (all 22) + ClickBench 1M (key queries) + OLTP point select & update `perf stat`.
- Broad `lexdb.py` filter across all `exec_*`, `cols_*`, `wire_*`, plus representative `tds_*` and `tns_*` pipeline tests.

### Tier 3 — Phase Completion Gate (after M5 / before merge to `main`)
- Full `lexell/tests/lexdb.py` (all 484 tests) + `lexell/tools/gate.sh quick`.
- Full TPC-H SF1 (3 runs) + full ClickBench 1M (43 queries) + OLTP point-select/update A/B vs `main` baseline.

---

## 5. Progress Log (branch `analysis/lexdb-codesize`)

| Slice | Baseline → After LOC | `.text` Delta | Correctness Gate | Perf Gate (TPC-H SF1 / ClickBench / OLTP) |
|---|---:|---:|---|---|
| Baseline (`a25edad8`) | 204,558 LOC | 14,097,192 B | — | TPC-H SF1: 4,111.5 ms wall / 7,327.5 ms CPU (0/22 bad); CB 1M (10q): 1,250.9 ms wall |
| **M1** (`colsPickIn` + `scanMorsel` + `filterPushHash`) | 204,040 LOC (**-518 LOC**) | 14,041,848 B (**-55,344 B**) | `imports.py` ok; 27/27 targeted `lexdb.py` pass | TPC-H SF1: **4,097.7 ms** wall (`0.997×`) / **7,044.7 ms** CPU (`0.961×`, 0/22 bad); CB 1M 3-run `q18/q33/q39`: `1.003× / 0.988× / 0.995×` (0/10 bad) |
| **M2** (`filterPushHashRef` + shared pure `bEval`/`bKeyEnc`/`bAccum*` kernels) | 203,516 LOC (**-524 LOC**, cum **-1,042**) | 14,010,632 B (**-31,216 B**, cum **-86,560 B**) | `imports.py` ok; 33/33 targeted `lexdb.py` pass | TPC-H SF1: **3,890.9 ms** wall (`0.946×`) / **6,841.4 ms** CPU (`0.934×`, 0/22 bad); CB 1M (10q): **1,185.8 ms** (`0.948×`, 0/10 bad); OLTP 5k point selects paired A/B: `192.32M -> 192.27M` insns (`0.9997×`) |
| **M3** (shared `AggSt`/`parAgg` fusion, `groupProbe*`, `mergeAccNonVal`, `drainApartRows`/`finishParAggParts`) | 203,284 LOC (**-232 LOC**, cum **-1,274**) | 13,966,032 B (**-44,600 B**, cum **-131,160 B**) | `imports.py` ok; 33/33 targeted `lexdb.py` pass | TPC-H SF1: **3,883.4 ms** wall (`0.945×`) / **6,795.1 ms** CPU (`0.927×`, 0/22 bad); CB 1M (10q): **1,190.9 ms** (`0.952×`, 0/10 bad) |
| **M4** (`lexdb_ht` SwissTable/Bloom/radix dedup + shared `probeInt*Direct` + `joinFromW` factoring) | 202,598 LOC (**-686 LOC**, cum **-1,960**) | 13,949,880 B (**-16,152 B**, cum **-147,312 B**) | `imports.py` ok; 36/36 targeted `lexdb.py` pass | TPC-H SF1: **3,871.9 ms** wall (`0.942×`) / **6,823.3 ms** CPU (`0.931×`, 0/22 bad); CB 1M (10q): **1,198.8 ms** (`0.958×`, 0/10 bad); OLTP 5k point selects: `193.14M -> 192.88M` insns (`0.9986×`), cycles `0.968×`; 3-way weighted COUNT(*): `449.8 -> 449.0 ms` |
| **P1** (unified core `lexdb_plproc.lxl` replacing duplicated `lexdb_plpgsql` + `lexdb_oratrig`) | 201,578 LOC (**-1,020 LOC**, cum **-2,980**) | 13,882,296 B (**-67,584 B**, cum **-214,896 B**) | `imports.py` ok; 21/21 trigger/PL/routine/func `lexdb.py` pass; 0 borrow warnings | OLTP 5k point selects paired A/B: `193.06M -> 192.44M` insns (`0.9968×`), cycles `0.982×` (zero SQL hot-path changes) |
| **E1** (generic `Expr` combinators in `lexdb_sql` + 51 AST walkers migrated across 7 modules) | 201,280 LOC (**-298 LOC**, cum **-3,278**) | 13,874,584 B (**-7,712 B**, cum **-222,608 B**) | `imports.py` ok; 31/31 plan/mview/assert/recur/gen/routine/bind pass | OLTP 5k point selects paired A/B: `192.86M -> 193.02M` insns (`1.0008×`), `0.0973 -> 0.0971 s` |
| **S1** (`decodeTaggedIn`/`skipTaggedVal` in `lexdb_rows`, dead exports in `lexdb_cols`, `checkKV`/`rebuildIdx`/`loadFlatBatch`/`sampleTree`/`visitSkipLeaf`+`rollupAncestors` in `lexdb_store`) | 200,919 LOC (**-361 LOC**, cum **-3,639**) | 13,848,160 B (**-26,424 B**, cum **-249,032 B**) | `imports.py` ok; 59/59 storage/codec/skip/replica/upgrade/batch tests pass | Paired A/B: TPC-H `q1/q6/q13/q18` `877.9 -> 852.7 ms` wall (`0.971×`), `1762.8 -> 1688.6 ms` CPU (`0.958×`, all 4 faster); CB `q5/q18` `585.5 -> 580.9 ms` wall; OLTP 5k `192.66M -> 192.93M` insns (`1.0014×`, faster than base) |
| **C1** (catalog view builders: `pgClassRow`/`pgTypeRow`/`pgDbRow`/`pgDomainRow` + `viewRows`/`oraBuilt` decomposition across `lexdb_pg`/`lexdb_syscat`/`lexdb_oracat`) | 200,753 LOC (**-166 LOC**, cum **-3,805**) | 13,758,368 B (**-89,792 B**, cum **-338,824 B**) | `imports.py` ok; 124/124 (32/32 post-tighten) PG/T-SQL/Oracle catalog tests pass | OLTP 5k point selects paired A/B: `193.27M -> 192.63M` insns (`0.9967×`), cycles `115.66M -> 113.58M` (`0.982×`); `lexdb_pg.viewRows` 210.5 KB → <5 KB |
| **L1** (`lexdb_lib` thunk consolidation: 22 trig + 20 quant + 35 JSON + math/regex/array/string family dispatchers + delete dead `jsonText`) | 200,418 LOC (**-335 LOC**, cum **-4,140**) | 13,745,488 B (**-12,880 B**, cum **-351,704 B**) | `imports.py` ok; 42/42 func/json/regex/array/time/ops tests pass | OLTP 5k point selects paired A/B: `192.49M -> 192.68M` insns (`1.0010×`), cycles `115.63M -> 113.92M` (`0.985×`); `-138` functions in `lexdb_lib` |
| **E2** (35 `Expr` walkers in `lexdb_exec` migrated to `lexdb_sql` combinators + 35 verified 0-caller dead functions deleted across 23 modules) | 199,941 LOC (**-477 LOC**, cum **-4,617**) | 13,731,048 B (**-14,440 B**, cum **-366,144 B**) | `imports.py` ok; 44/44 match/win/agg/sub/merge/dml/json/graph/mview/assert/skip tests pass | OLTP 5k point selects paired A/B: `192.67M -> 192.88M` insns (`1.0011×`), `0.0993 -> 0.0991 s` |
| **X1** (monolithic DDL/sys/parser decomposition: `lexdb_exec.{alterTable,sysCall,callCat}` + `lexdb_parse.{statement,alterTable}`, keeping DML/query hot paths at top of `P.statement`) | 199,834 LOC (**-107 LOC**, cum **-4,724**) | 13,637,224 B (**-93,824 B**, cum **-459,968 B**) | `imports.py` ok; 44/44 DDL/alter/catalog/multidb/priv/mview/trigger tests pass | OLTP 5k point selects paired A/B: `193.22M -> 193.42M` insns (`1.0010×`), `0.0993 -> 0.0993 s`; `alterTable` 121.5 KB → 57.2 KB (-52.9%), `P.statement` 79.5 KB → 5.3 KB (-93.4%) |
| **D1** (dialect function engines & SRF consolidation: `lexdb_srf.rows` `emitRows`, `lexdb_orafn.{call,readDate}`, `lexdb_tsqlfn.call`, `lexdb_newfn` thunk consolidation) | 199,352 LOC (**-482 LOC**, cum **-5,206**) | 13,594,024 B (**-43,200 B**, cum **-503,168 B**) | `imports.py` ok; 31/31 SRF/Oracle/T-SQL/JSON/newfn tests pass | **Milestone A/B vs baseline (`a25edad8`):** TPC-H 7q `1,797.8 -> 1,763.6 ms` wall (**0.981×**) / `2,900.3 -> 2,762.1 ms` CPU (**0.952×**, 0/7 bad); CB 6q `1,306.1 -> 1,309.2 ms` (`1.002×`, 0/6 bad); OLTP profile 0 modified fns in hot path |
| **R1** (subquery unnesting & planner consolidation in `lexdb_plan`: shared synthetic-level/hidden-col builders, `emptyAggs`/`evalConst`, `stripKeyPreds`/`keyTexts`, `lookCondsOk`, `subCallsIn`, `mapLeafSubs`) | 199,089 LOC (**-263 LOC**, cum **-5,469**) | 13,563,992 B (**-30,032 B**, cum **-533,200 B**) | `imports.py` ok; 45/45 plan/unnest/semi/sub/lat/join/apply tests pass | **Full 22q TPC-H SF1 A/B (`d1 -> r1`):** `3,494.3 -> 3,474.4 ms` wall (**0.994×**), `4,737.9 -> 4,711.3 ms` CPU (**0.994×**), **0/22** checksum mismatches |
| **X2** (materialized views, property graphs & assertions consolidation: `lexdb_mview` `-308 LOC/-62 KB`, `lexdb_graph` `-130 LOC/-28 KB`, `lexdb_assert` `-31 LOC/-11 KB`) | 198,620 LOC (**-469 LOC**, cum **-5,938**) | 13,463,528 B (**-100,464 B**, cum **-633,664 B**) | `imports.py` ok; 21/21 mview/graph/assert/rewrite tests pass | OLTP 5k sanity: `118.3M -> 117.7M` cycles, `0.0995 -> 0.0984 s` (100% off SQL hot paths) |
| **P2** (procedural engines consolidation: `lexdb_plproc` `-225 LOC/-21.6 KB`, `lexdb_plsql` `-196 LOC/-27.9 KB`, `lexdb_tsql` `-71 LOC/-30.9 KB`, `lexdb_tsqlparse` `-15 LOC/-13.2 KB`) | 198,113 LOC (**-507 LOC**, cum **-6,445**) | 13,369,344 B (**-94,184 B**, cum **-727,848 B**) | `imports.py` ok; 39/39 PL/SQL, T-SQL, PL/pgSQL, trigger, TVP & bulk tests pass | OLTP 5k paired A/B: `192.81M -> 192.55M` insns (`0.9987×`) |
| **X3** (`lexdb_exec` `planSelect`/`bindFrom`/DML/`copyStmt` + `lexdb_parse` `P.primary`/`copyStmt`/`tableBody`/`withListIn` decomposition & dedup) | 197,937 LOC (**-176 LOC**, cum **-6,621**) | 13,223,048 B (**-146,296 B**, cum **-874,144 B**) | `imports.py` ok; 73/73 DML/MERGE/COPY/CTE/FK/RETURNING/trigger/JSON/plan/parse tests pass | **Paired A/B vs `main` baseline:** TPC-H 7q `1,749.7 -> 1,692.3 ms` wall (**0.967×**) / `2,858.0 -> 2,672.3 ms` CPU (**0.935×**, all 7 CPU faster); OLTP 5k cycles `115.2M -> 113.0M` (**0.980×**), wall `0.0993 -> 0.0980 s` |
| **J1** (`lexdb_bind` `resolve`/`exprOid`, `lexdb_json` path/method/tsql dedup, `lexdb_func` `parseDate`/`toCharTm`/`numDesc`/`format`) | 197,643 LOC (**-294 LOC**, cum **-6,915**) | 13,161,432 B (**-61,616 B**, cum **-935,760 B**) | `imports.py` ok; 31/31 bind/JSON/func/time/regex/type tests pass | OLTP 5k paired A/B: `192.99M -> 193.05M` insns (`1.0003×`), cycles `119.5M -> 118.8M`, wall `0.1001 -> 0.0992 s` |
| **W1** (Oracle TNS & SQL Server TDS wire protocols: `lexdb_tns` `-96 LOC/-15.2 KB`, `lexdb_tds` `-65 LOC/-10.7 KB`, plus X3 `TOP (...) PERCENT` arg-eval-order fix) | 197,484 LOC (**-159 LOC**, cum **-7,074**) | 13,135,272 B (**-26,160 B**, cum **-961,920 B**) | `imports.py` ok; 57/57 TDS & TNS protocol/auth/bulk/TVP/cursor/PLSQL/TSQL tests pass | 100% off PG wire OLTP/TPC-H/ClickBench hot paths |
| **X4** (cold monoliths: `lexdb_store.sampleTree`/ckpt `-17.8 KB`, `lexdb_exec.{runStmt,waitForRun,planMatch,triggers}` `-178 LOC/-22.9 KB`, `lexdb_parse.{oraCall,tsqlCall,createRoutine,createMview,alterDatabase}` `-19.6 KB`) | 197,352 LOC (**-133 LOC**, cum **-7,206**) | 13,075,648 B (**-59,624 B**, cum **-1,021,544 B**) | `imports.py` ok; **FULL 484/484 `lexdb.py` suite passed** (0 failed) | **-1 MB `.text` Milestone A/B vs `main` (`a25edad8`):** TPC-H 22q `3,804.2 -> 3,743.8 ms` wall (**0.984×**) / `5,234.9 -> 5,060.5 ms` CPU (**0.967×**, 0/22 bad); CB 10q `1,552.3 -> 1,506.6 ms` wall (**0.971×**, 0/10 bad); OLTP 5k cycles `118.2M -> 113.8M` (**0.963×**), wall `0.1027 -> 0.1005 s` |
| **M5** (`lexdb_pipe` orchestration & monolith consolidation: `aggBatches` 80.8 KB → 3.5 KB / group `-36.7 KB`, `joinFromW`/`joinFrom` `-14.0 KB`, `runScan`, `bCompileD`, `parAgg*`, `buildRuntimeFilters`; hot inner loops untouched) | 196,948 LOC (**-404 LOC**, cum **-7,610**) | 12,998,552 B (**-77,096 B**, cum **-1,098,640 B**) | `imports.py` ok; 42/42 agg/join/batch/par/skip/order/limit tests pass | **Paired A/B (`x4 -> m5`):** TPC-H 22q `3,582.0 -> 3,576.0 ms` wall (**0.998×**, 0/22 bad); CB 10q `1,540.0 -> 1,530.3 ms` wall (**0.994×**) / CPU **0.992×** (0/10 bad); OLTP 5k `192.88M -> 192.89M` insns (`1.0001×`), cycles **0.988×** |
| **S2** (`lexdb_access` `fillPickIn`/`rangeManyIn`/`collectParLeaves`, `lexdb_skip` `idxExcludes`/`encIdxSum`/`decIdxSum`/`buildIdxOnRowLeaf`, `lexdb_catalog` `catSnap`/`encTable`/`decTable`/`privRows`; hot scan/fetch untouched) | 196,683 LOC (**-265 LOC**, cum **-7,875**) | 12,953,400 B (**-45,152 B**, cum **-1,143,792 B**) | `imports.py` ok; 72/72 access/skip/catalog/range/par/batch/cols/oldformat/upgrade tests pass | OLTP 5k `193.15M -> 192.57M` insns (**0.997×**), cycles **0.976×**; TPC-H `q13 x3` `perf stat` `10.196B -> 10.196B` insns (`1.00004×`), cycles **0.974×**; 0/7 TPC-H & 0/6 CB bad |
| **K1** (`lexdb_window` `-60 LOC/-20.3 KB`, `lexdb_time` `-67 LOC/-11.2 KB`, `lexdb_ops` cold coercion `-17 LOC/-5.6 KB`, `lexdb_wire` cold startup/auth/bind `-29 LOC/-3.5 KB`; OLTP hot paths untouched) | 196,510 LOC (**-173 LOC**, cum **-8,048**) | 12,912,976 B (**-40,424 B**, cum **-1,184,216 B**) | `imports.py` ok; 42/42 window/time/ops/wire tests pass | OLTP 5k paired A/B: `192.85M -> 192.96M` insns (`1.0006×`), `0.1005 -> 0.1007 s` |
| **E3** (`lexdb_exec` `execSelIn`/`runLevel`/`rewrite`/`srfCols`/`latPrefetch`/`materialize` + error helpers `-143 LOC/-21.6 KB`, `lexdb_parse` `lexInGt`/`cmpExpr0`/`fromItem0`/`inlineCteDml`/`mrClause`/`typeName`/`createView` `-128 LOC/-10.9 KB`) | 196,239 LOC (**-271 LOC**, cum **-8,319**) | 12,880,536 B (**-32,440 B**, cum **-1,216,656 B**) | `imports.py` ok; 42+25 row-path/join/setop/CTE/match/view/parse tests pass | Paired A/B (`k1 -> e3`): TPC-H 7q `1,730.2 -> 1,683.3 ms` wall (**0.973×**) / `2,730.0 -> 2,673.7 ms` CPU (**0.979×**, 0/7 bad); OLTP 5k wall `0.0988 -> 0.0978 s` |
| **K2** (medium cold modules: `lexdb_routine` `-49/-5.8 KB`, `lexdb_stats` `-8/-2.9 KB`, `lexdb_agg` `-56/-6.3 KB`, `lexdb_dbs` `+1/-7.8 KB`, `lexdb_trigger` `-21/-4.6 KB`, `lexdb_recur` `-4/-3.1 KB`, plus E3 `latPrefetch` fix) | 196,105 LOC (**-134 LOC**, cum **-8,453**) | 12,849,760 B (**-30,776 B**, cum **-1,247,432 B**) | `imports.py` ok; 37+18 routine/stats/agg/multidb/trigger/recur/unnest_agg tests pass | Cold paths only (fast `OP_COUNT`/`SUM`/`AVG`/`MIN`/`MAX` & `est*` untouched) |
| **M6** (`lexdb_pipe` & `lexdb_query` join build/tail/skip/agg-setup consolidation: `joinTailShape`, `newBuilder`/`finalizeBuilder`, `compileScanConds`, `leafKOf`/`cSkipOf`/`xSkipOf`, `parAggFastDistinct`/`emitParPartition`/`mergeParAgg`; hot inner loops untouched) | 195,724 LOC (**-381 LOC**, cum **-8,834**) | 12,811,464 B (**-38,296 B**, cum **-1,285,728 B**) | `imports.py` ok; 41/41 agg/join/skip/batch/par/apply tests pass | **Paired A/B (`k2 -> m6`):** TPC-H 22q `3,764.7 -> 3,732.2 ms` wall (**0.991×**) / `5,054.6 -> 5,029.6 ms` CPU (**0.995×**, 0/22 bad); CB 10q CPU **1.000×** (0/10 bad); OLTP 5k wall **0.957×** |
| **K3** (9 cold feature/protocol modules: `lexdb_csr` `-149/-6.5 KB`, `lexdb_tsqlfmt` `-32/-3.8 KB`, `lexdb_setop` `-36/-2.5 KB`, `lexdb_recrun` `-34`, `lexdb_pgbin` `-18`, `lexdb_repl` `-14`, `lexdb_viewdep`, `lexdb_priv`, `lexdb_plcall`) + K2 `lexdb_agg.finish` JSON fix (`015ca109`) | 195,468 LOC (**-256 LOC**, cum **-9,090**) | 12,796,888 B (**-14,576 B**, cum **-1,300,304 B**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok) | **Milestone paired A/B vs `main` (`a25edad8`)**: OLTP 5k `cycles:u 0.950×` (`-5.0%`), `wall 0.972×`; TPC-H SF1 (22q) `wall 0.953×` (`3602.5→3434.1 ms`), `cpu 0.932×` (`5010.0→4670.9 ms`), 0/22 bad; CB (10q) `wall 0.958×`, `cpu 0.941×`, 0/10 bad |
| **C2** (Catalog views & Oracle trigger DDL: `lexdb_pg` `-26.7 KB`, `lexdb_syscat` `-12.7 KB`, `lexdb_oratrig` `-53 LOC / -6.3 KB`, `lexdb_oracat` `-82 LOC / -4.2 KB`) | 195,419 LOC (**-49 LOC**, cum **-9,139**) | 12,747,480 B (**-49,408 B**, cum **-1,349,712 B**) | `imports.py` ok; 52/52 catalog/trigger/view/priv/seq/role/assert/mview/annot/graph tests pass | 100% cold catalog views & Oracle trigger DDL (zero SQL hot-path changes) |
| **E4** (`lexdb_exec.lxl` Wave 3: decomposed 20+ cold 13–32 KB monoliths — `planSelect` `31.8→16.5 KB`, `planAggs` `16.3→3.4 KB`, `insteadOfInsert` `18.1→1.1 KB`, `bindCatalog` `14.4→0.6 KB`, `execSelGroups` `16.1→3.0 KB`, `grantStmt` `17.3→5.2 KB`, `hasPrivFn` `13.0→3.8 KB`, `copyFromLoop` `18.7→11.7 KB`, `bulkStmt` `13.8→7.4 KB`, `mergeIn` `15.8→10.2 KB`, `updateB`/`deleteB`/`callCat`/`rangePlan` + WCTE/trigger/owner/error helpers) | 195,610 LOC (**+191 LOC**, cum **-8,948**) | 12,648,432 B (**-99,048 B**, cum **-1,448,760 B / -10.28%**) | `imports.py` ok; 53/53 exec/agg/win/dml/merge/copy/bulk/priv/cat/trig/wcte/ddl tests pass | Paired `c2→e4`: OLTP 5k `insns 0.9996×` (`192.83M→192.75M`), TPC-H 22q `wall 1.008×` (0/22 bad) |
| **E5** (`lexdb_parse.lxl` Wave 3: `isKwAt` 96x + `expectToOrEq`/`acceptPdb`/`dropNamedList`/`parseOrderByDirs`/`parseFilterWhere`/JSON & tx helpers + decomposed `alterStmt`/`createStmt`/`dropStmt`/`setStmt`/`adminStmt`/`kwPrimary`/`primaryCall`/`oraCall`/`alterAddAction`/`alterColAction`/`createPgTrigger`/`copyParenOpts`/`copyStmt`/`createRoutine`/`annotClause`/`tableBody`; `lexdb_parse` `1,027.2→978.3 KB`) | 195,477 LOC (**-133 LOC**, cum **-9,081**) | 12,598,008 B (**-50,424 B**, cum **-1,499,184 B / -10.63%**) | `imports.py` ok; 51/51 parse/ddl/copy/trig/json/priv/seq/enum/routine/mview/assert/annot/graph/tds/tns tests pass | 100% cold DDL/clause/dialect parsers (`lex`/`parse`/`P.statement`/`P.primary`/expr loops untouched) |
| **R2** (`lexdb_plan.lxl` Wave 2: decomposed `planFrom` `22.4→6.4 KB`, `scalarJoins` `11.5→4.9 KB`, `choosePath` `10.5→2.1 KB`, `pipeWin` `10.3→4.0 KB`, `semiJoins` `10.2→7.0 KB`, `costOrder`/`grpPass`/`semiLookOf`/`keyLevel`/`joinsOver` + shared helpers; all functions ≤7.0 KB) | 195,447 LOC (**-30 LOC**, cum **-9,111**) | 12,591,032 B (**-6,976 B**, cum **-1,506,160 B / -10.68%**) | `imports.py` ok; 57/57 plan/unnest/join/win/explain/batch/semi/mark/scalar/bushy/graph tests pass | Paired `e5→r2` TPC-H 22q: `wall 0.994×` (`3733.4→3711.2 ms`), `cpu 0.998×`, **0/22 bad** |
| **P3** (Unified Procedural Core: deleted duplicate PL/SQL lexer from `lexdb_plsql` in favor of CORE `lexdb_plproc` + `Cx.tk*`/table-driven `PG_COND_MAP`/`PREDEF_EXCS`/`SQL_STATE_NUMS` + cold splits across `lexdb_plproc` `-6.7 KB`, `lexdb_plsql` `-178 LOC / -17.5 KB`, `lexdb_tsql` `-65 LOC / -2.2 KB`, `lexdb_tsqlparse` `-14 LOC / -0.9 KB`) | 195,220 LOC (**-227 LOC**, cum **-9,338**) | 12,564,512 B (**-26,520 B**, cum **-1,532,680 B / -10.87%**) | `imports.py` ok; **187/187** plsql/plpgsql/proc/tsql/tds/tns/trig/routine tests pass | 100% cold procedural engines (zero SQL hot-path changes) |
| **X5** (Cold Feature Subsystems Wave 2: `lexdb_mview` `-29.3 KB` unified MV agg deltas + decomposed fast-analyze/rewrite/probe monoliths; `lexdb_graph` `-7.2 KB`; `lexdb_assert` `-22 LOC / -5.5 KB`; `lexdb_json` `-52 LOC / -4.6 KB`) | 195,164 LOC (**-56 LOC**, cum **-9,394**) | 12,516,760 B (**-47,752 B**, cum **-1,580,432 B / -11.21%**) | `imports.py` ok; **27/27** mview/graph/json/assert tests pass (all 3 dialects) | 100% cold feature subsystems (zero SQL hot-path changes) |
| **S3** (Storage Cold-Path Consolidation: `lexdb_store` `-287 LOC / -22.4 KB` — deleted dead `scanRanges`, unified bulk-load/append, parallel page-read, SSI read-mark, replica lookup, commit/prune/checkpoint/ckptLists/decodeChunks; `lexdb_page` `-2.0 KB`; `lexdb_disk` `-5 LOC / -1.0 KB`; hot `get`/`snapGet`/`scanLeaves*` untouched) | 194,872 LOC (**-292 LOC**, cum **-9,686**) | 12,490,056 B (**-26,704 B**, cum **-1,607,136 B / -11.40%**) | `imports.py` ok; **64/64** store/page/disk/ckpt/wal/ssi/iso/mvcc/bulk/zip/skip/repl/standby/range tests pass | Paired `x5→s3`: OLTP 5k `cycles 0.995×`, `wall 0.993×`; TPC-H 22q `wall 0.993×` (`3438.7→3412.8 ms`), `cpu 0.993×`, **0/22 bad** |
| **D2** (Function Libs, LeafK, CLI & Cross-Module Cold Dedup: `lexdb_leafk` `-139 LOC / -8.8 KB` unified text matchers; `lexdb_lib` `-68 LOC / -7.7 KB` + `entryOf` `hi=-1` fix `e8aeddc1`; `lexdb_tsqlfn` `-3.3 KB`; `lexdb.lxl` `-52 LOC / -1.9 KB`; `lexdb_tsqlerr` `-18 LOC / -1.6 KB`; `lexdb_newfn` `-10 LOC / -1.4 KB`; shared `havPass` `pipe↔query` `-22 LOC`; shared `kindOid` `bind↔ops` `-13 LOC`) | 194,557 LOC (**-315 LOC**, cum **-10,001 / -4.89%**) | 12,464,408 B (**-25,648 B**, cum **-1,632,784 B / -11.58%**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok) | **Milestone paired A/B vs `main` (`a25edad8`)**: OLTP 5k `cycles 0.993×`, `wall 0.985×`; TPC-H SF1 (22q) `wall 0.991×` (`3576.4→3545.7 ms`), **`cpu 0.960×`** (`5009.6→4810.5 ms`), 0/22 bad; ClickBench 1M (10q) `wall 1.013×`, `cpu 1.012×`, 0/10 bad |
| **K4** (11 untouched/cold modules sweep: `lexdb_annot` `-5.0 KB` `RESERVED_WORDS` + `apply`; `lexdb_tns` `-32 LOC / -2.8 KB`; `lexdb_srf` `-2.0 KB`; `lexdb_locks` `-17 LOC / -1.9 KB`; `lexdb_tds` `-1.5 KB`; `lexdb_pct` `-1.3 KB`; `lexdb_tsqlfunc` `-16 LOC / -1.3 KB`; `lexdb_sketch`/`gen`/`sort`/`match` `-1.4 KB`) | 194,449 LOC (**-108 LOC**, cum **-10,109 / -4.94%**) | 12,447,448 B (**-16,960 B**, cum **-1,649,744 B / -11.70%**) | `imports.py` ok; **196/196** tsqlfunc/annot/srf/lock/index/gen/sketch/pct/match/sort/tds/tns tests pass | 100% cold feature/protocol modules (hot lock/sketch/sort inner paths untouched) |
| **T1** (Zero-Alloc Word-Table Abstraction: added `lexdb_base.{inWords,inDelim,mapWord,mapDelim}` and migrated 14 modules' cold keyword/type/dialect/function-set `match`es, `||` chains, and heap-allocating `hasStr(&[...])` arrays — `lexdb_parse` `-14.5 KB`, `lexdb_sql` `-8.3 KB`, `lexdb_bind` `-3.9 KB`, `lexdb_func` `-3.8 KB`, `lexdb_exec` `-2.7 KB`, `lexdb_oraadm`/`tsqlparse`/`dbs`/`assert`/`catalog`/`tsql`) | 194,240 LOC (**-209 LOC**, cum **-10,318 / -5.04%**) | 12,398,680 B (**-48,768 B**, cum **-1,698,512 B / -12.05%**) | `imports.py` ok; **202/202** parse/bind/func/cat/ora/tds/tns/annot/ddl/dbs/assert/plproc/exec tests pass | Paired `k4→t1`: OLTP 5k `insns 0.9992×` (`193.33M→193.17M`); TPC-H 22q `wall 0.953×` (`3682→3509 ms`), `cpu 0.959×`, **0/22 bad** |
| **T2** (`lexdb_parse` Wave 4 drop-glue + `P.isKwIn` + Word-Table Wave 2 across 15 cold modules: `lexdb_parse` `-23.5 KB`, `lexdb_syscat` `-2.0 KB`, `lexdb_exec` `-1.8 KB`, `lexdb_tsql` `-1.8 KB`, `lexdb_newfn` `-1.4 KB`, `lexdb_plsql` `-1.3 KB`, `lexdb_graph` `-1.2 KB`, `lexdb_orafn`/`plproc`/`pg`/`standby`/`dbopt`/`mview`/`oracat`/`tsqlfn`) | 194,186 LOC (**-54 LOC**, cum **-10,372 / -5.07%**) | 12,357,664 B (**-41,016 B**, cum **-1,739,528 B / -12.34%**) | `imports.py` ok; **199/199** parse/ddl/merge/json/cat/mview/graph/standby/orafn/tsql/plsql/plproc/tds/tns/dbopt tests pass | 100% cold parser/DDL/dialect/catalog paths (all 15 modified files strictly net-negative `.text`) |
| **E6** (24 verified dead functions pruned + Wave-4 cold monoliths: `lexdb_exec` `-46.3 KB` (`planSelect`/`updateB`/`deleteB`/`mergeIn`/`insertIn`/`insertRows`/`insteadOfUpdate`/`copyFromLoop`/`bindFrom`/`waitForRun`/`createView`/`latPrefetch`/`callCat`/`dropRoutine`/`dropSchema`/`forkCall`/`onCommitDo`/`spRename`/`createMview`), `lexdb_pipe` outer cold orchestration `-9.9 KB` (unified `parAggBatches`+`parAggArena` + `winBody`/`readRowsScan`/`drainApartRows`/`aggRunIxOnly`), `lexdb_catalog.catSnap` `-2.8 KB`, `lexdb_pg.pgInfoColRow` `-2.6 KB`, `lexdb_bind.callOid` `-0.6 KB`) | 194,150 LOC (**-36 LOC**, cum **-10,408 / -5.09%**) | 12,295,576 B (**-62,088 B**, cum **-1,801,616 B / -12.78%**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok, 114 mods, 667 edges) | **Milestone paired A/B vs `main` (`a25edad8`)**: OLTP 5k `wall 0.997×`, `cycles 1.003×`, `insns 1.0017×`; TPC-H SF1 (22q) `wall 0.997×` (`3530.8→3519.9 ms`), **`cpu 0.964×`** (`4949.5→4769.9 ms`), 0/22 bad; ClickBench 1M (3r, 10q) **`wall 0.999×`** (`663.6→662.9 ms`), `cpu 1.003×`, 0/10 bad |
| **E7** (`lexdb_exec.lxl` cold embedded subsystems: `SHOWPLAN_XML`, `Trigger DDL` unified `findScopedTrigger`/`initTriggerMeta`/`saveTriggerOnTarget`/`delTriggerAndRef`/`renameTrigger`, `MATCH_RECOGNIZE`, `WAITFOR`, `databases`/settings, `Materialized Views`, `ALTER`/`CHECK`/`identity`) | 194,024 LOC (**-126 LOC**, cum **-10,534 / -5.15%**) | 12,279,592 B (**-15,984 B**, cum **-1,817,600 B / -12.89%**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok, 114 mods, 667 edges) | 100% cold embedded DDL/feature subsystems (zero SQL hot-path changes) |

---

## 6. Phase-1 Summary & Phase-2 Radical Levers (Toward 25% Reduction)

Across **32 verified slices** touching all major LexDB subsystems on `analysis/lexdb-codesize`:
- **Source LOC:** `204,558 → 194,024` (**-10,534 LOC / -5.15%**), removing 60+ dead functions, unifying the PL/pgSQL + Oracle trigger + PL/SQL lexing/procedural core, introducing zero-alloc `lexdb_base.{inWords,inDelim,mapWord,mapDelim}`, unifying `Expr` combinators across 85+ AST walkers, deduplicating batch/parallel/hash-table/storage/catalog/protocol layers, and collapsing every cold 15–210 KB monolith.
- **Native `-O` `.text`:** `14,097,192 → 12,279,592 B` (**-1,817,600 B / -1.82 MB / -12.89%**).
- **Correctness & Performance:** **484/484** tests pass, `imports.py` clean (`114 modules, 667 edges`), **zero regressions** across OLTP 5k (`wall 0.997×`), TPC-H SF1 22q (`wall 0.997×`, `cpu 0.964×`, 0/22 bad), and ClickBench 1M (`wall 0.999×`, 0/10 bad).

### Remaining Radical Levers (Require Explicit Scope / Architecture Approval)
Empirical `objdump` and codebase profiling at `-10,534 LOC / -1.82 MB .text` shows that non-breaking local refactoring inside `lexell/cmd/lexdb*.lxl` has reached diminishing returns (~15 KB/slice). Crossing **-15% to -25% LOC** and **-25% to -35% `.text`** requires one or more of the following Phase-2 architectural steps:

1. **Compiler Cold-Path `.text` Optimization (`lexell/compiler/x64gen.lxl`, est. `-2.0 to -3.0 MB` `.text` / `-15% to -22%` additional):**
   - `objdump` across `lexdb_exec`, `lexdb_parse`, `lexdb_pg`, `lexdb_mview`, `lexdb_graph`, and `lexdb_json` shows the dominant remaining binary bloat is compiler-emitted per-exit drop-elaboration (`rt_free`/`gl*_drop`) and unconditional inlining of `memInline`/`pushInline`/`addByteInline` outside loops (`g.loops == 0`).
   - Gating those inline expansions on `g.loops > 0` (matching existing `dropInline`) and outlining shared error/exit drop pads cuts `.text` across every cold module with zero hot-loop impact (requires compiler `reseed.sh`).
2. **Legacy Row-Engine Retirement — R9 (`lexdb_exec.lxl` + `lexdb_window.lxl`, est. `-3,500 to -4,500 LOC`, `-250 to -350 KB` `.text`):**
   - Today LexDB maintains a full parallel row-at-a-time execution engine solely as a fallback and `SET lexdb_batch = off` differential test oracle (referenced by 774 test lines across `lexell/tests/lexdb/`). Retiring the legacy row engine (once the pipeline handles all remaining fallback cases and the test oracle is migrated/retired) is the single largest pure-LOC deletion available.
3. **True Cross-Dialect Procedural IR — `ProcIR` (`lexdb_plsql.lxl` + `lexdb_tsql.lxl` + `lexdb_plproc.lxl`, est. `-2,500 to -4,000 LOC`, `-180 to -280 KB` `.text`):**
   - Today `lexdb_plsql` (5,299 LOC), `lexdb_tsql` (3,212 LOC), and `lexdb_plproc` (2,257 LOC) still run three separate AST/frame/statement interpreters totaling 10,768 LOC. Compiling all three dialects to a single shared `ProcIR` + shared runtime frame/SQL-binding engine removes the largest remaining cross-dialect architectural duplication.
4. **Pure/Sendable vs Session-Bound Batch Engine Unification (`lexdb_pipe.lxl` 17,533 LOC + `lexdb_query.lxl` 4,073 LOC, est. `-1,500 to -2,500 LOC`, `-120 to -200 KB` `.text`):**
   - `lexdb_query` duplicates `BNode`/`BComp`/`BSpec`/`bEvalPure`/`parAggEat`/`parAggAccum`/`parJoinFrom` solely because `lexdb_worker_ops` (`cell` isolate threads) requires pure sendable types without `Ctx`/`BGen` closures. Splitting `BNode` cleanly into sendable core ops + an optional session-eval hook (or compiler-checked sendable subset) eliminates the remaining dual-engine mirror.
5. **Declarative Catalog & Wire-Metadata Table Compression (`lexdb_pg`/`lexdb_syscat`/`lexdb_oracat`/`lexdb_tns`/`lexdb_tds`, est. `-1,500 to -2,500 LOC`):**
   - Replacing imperative row-construction code across the 3 catalog views (`4,758 LOC / 343 KB`) with a shared declarative schema-to-row projection spec.

---

## 7. Phase-2 Execution Log (Lever #2: R9 Row-Engine Retirement → Lever #3: `ProcIR`)

User directive: execute **Lever #2 (R9 Legacy Row-Engine Retirement)** first, then **Lever #3 (Cross-Dialect `ProcIR`)**, preserving 100% functionality and zero performance regression.

| Slice | Source LOC (`lexdb*.lxl`) | Native `-O` `.text` | Tests & Layer Gate | Performance Check |
| :--- | :--- | :--- | :--- | :--- |
| **Phase-1 End (`36247f80`, E7)** | 194,024 LOC (`-10,534 / -5.15%`) | 12,279,592 B (`-1,817,600 B / -12.89%`) | 484/484 pass; `imports.py` ok | Milestone vs `main`: OLTP `0.997×`, TPC-H `0.997×` (`cpu 0.964×`), ClickBench `0.999×` |
| **R9.1** (Retire legacy pre-pipeline row-batch path in `lexdb_exec.lxl`: deleted `batchLevel` `-13.2 KB`, `winBatch` `-7.5 KB`, `bLevelPlan` `-5.1 KB`, `bSubNode`, `bCondNode`, `LPlan`, `fillPick`/`fillPickIn`, `bxOf`, and 10 dead local types/helpers; DCE dropped `lexdb_pipe.bRow` `-2.0 KB`) | 193,628 LOC (**-396 LOC**, cum **-10,930 / -5.34%**) | 12,248,640 B (**-30,952 B**, cum **-1,848,552 B / -13.11%**) | `imports.py` ok; 70/71 batch/win/sub/pipe/dml/join tests pass (only `exec_subbatch.lxl` differs on 3 legacy `bSubNode` counter lines; all 40 queries return `same`; restored natively by R9.2) | Paired `e7→r91`: OLTP 5k `insns 0.998×`, **`cycles 0.981×`**, `wall 0.993×`; TPC-H 22q `wall 0.995×` (`3613.9→3595.4 ms`), `cpu 0.995×`, **0/22 bad** |

| **R9.2** (*Bridge slice*: Universal Pipeline Coverage — indexed `evalMarkAt(id)` + `Prog.evals` across `pipeSelMain`, `pipeWin`, `pipeAgg` (`groupCorr` + collated grouping sets), `resultPlan` (with subqueries), `funcProg`, `writePoint`; unlocked 9.9 `hashedProbe` in `Apply`/`viewsCorr`; deleted dead `lexdb_pipe.bRow`; zero hot-path overhead when `len(pg.evals)==0`) | 194,159 LOC (+531 LOC bridge, cum `-10,399 / -5.08%`) | 12,297,648 B (+49,008 B bridge, cum `-1,799,544 B / -12.77%`) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok); `exec_subbatch` 40/40 `same b`; 14 tests updated for strictly higher pipeline coverage | Paired `r91→r92`: OLTP 5k `insns 1.000×` (`192.92M→192.89M`), `wall 0.0979s`; TPC-H 22q `wall 0.999×` (`3528.5→3523.3 ms`), `cpu 0.993×`, **0/22 bad** |
| **R9.3** (Retired legacy Window/SRF/GroupCorr row engines + added `JH_SCAN` universal per-row join arm & correlated `levelsProgIn`: deleted `execSelWindows`, `winValues`, `qualifies`, `winRowRuns`, `execSrf`, `execSelGroupsLater`, `groupCorr`, and `lexdb_window` legacy row path `rowRunCount`/`accRow`/`rowValues`/`rowAggPart`/`rowPart`; added `GV_QUAL` over groups; removed `rs.batch=false` in `probeRecursion`) | 194,077 LOC (**-82 LOC** net while adding `JH_SCAN`, cum `-10,481 / -5.12%`) | 12,290,712 B (**-6,936 B**, cum `-1,806,480 B / -12.81%`) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok); 7 tests updated for strictly higher pipeline coverage & retired `winRowRuns` | Paired `r92→r93`: OLTP 5k (3r) `insns 1.0006×` (`192.93M→193.04M`), `wall 0.988×`; TPC-H Q10 hardware counters `insns 1.0000×` (`1.558B`), `cycles 0.991×`, `wall 0.986×`; 0/22 bad |
| **R9.4** (**Lever #2 R9 Complete — Full Legacy Row-Engine Retirement**: deleted `runRows`, `runLevel`, `runLevelHash`, `runLevelScan`, `runLevelSemiSub`, `runLevelLateral`, `runLevelSeries`, `tryRow`, `naLevel`, `materialize`, `matLevel`, `matResNot`, `hashProbeBucket`, `newBucket`, `allTrueC`, `allTrueX`, `fewSource`, `OutC`/`outBound`/`outC`/`outRow`, `Groups`/`addToGroup`/`firstOf`/`firstRow`/`keepFirst`/`pushSelOut`, `execSelGroupsPipe`/`execSelGroupsEmit`/`execSelGroups`/`execSelLate`, obsolete `Mats`/`Run` fields, and `lexdb_plan.flatGroups`; routed 100% of queries/DML/MERGE onto `lexdb_pipe` + `execSelAggSrf` for agg+SRF; `lexdb_exec` `-77.5 KB` and `lexdb_window` `-7.6 KB` vs E7) | 193,638 LOC (**-439 LOC** vs R9.3, **-386 LOC** net vs E7, cum **-10,920 / -5.34%**) | 12,270,048 B (**-20,664 B** vs R9.3, **-9,544 B** net vs E7, cum **-1,827,144 B / -12.96%**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok, 114 mods, 667 edges); 14 legacy counter/oracle tests updated (100% functionally unchanged) | **Milestone paired A/B vs `main` (`a25edad8`)**: OLTP 5k (3r) `insns 1.005×`, `cycles 1.009×`, **`wall 0.992×`** (`0.0995→0.0987s`); TPC-H SF1 (22q) `wall 1.020×` (`3651.1→3723.5 ms`), **`cpu 0.994×`** (`5053.3→5024.4 ms`), **0/22 bad**; ClickBench 1M (3r, 10q) **`wall 0.999×`** (`712.7→712.2 ms`), `cpu 1.004×`, **0/10 bad** |
| **P4** (**Lever #3 `ProcIR` Core + `lexdb_plsql` Unification**: exported CORE `lexdb_plproc` control-flow `CF_*` + `stepLoop` and shared token/Oracle/SQL utilities `matchParen`/`splitArgs`/`findEndW`/`tagRowCount`/`plainText`/`oraPredefNum`/`oraStdText`/`checkRaiseAppCode`; migrated `lexdb_plsql` onto them, merged `exec_if`+`exec_case` → `execBranches`, replaced 38 heap `&[...]` stop-list slice literals with zero-alloc `inWords`, outlined `pushParam`, split high-drop functions in `lexdb_plproc` `-10.0 KB` and `lexdb_plsql` `-10.3 KB`) | 193,679 LOC (+41 LOC net: `plproc` +146 API, `plsql` -105; cum **-10,879 / -5.32%**) | 12,249,976 B (**-20,072 B**, cum **-1,847,216 B / -13.10%**) | `imports.py` ok (114 mods, 668 edges); **188/188** plsql/plpgsql/proc/tsql/tds/tns/trig/routine/udf/ora tests pass | 100% cold procedural modules (zero SQL hot-path changes) |
| **P5** (**Lever #3 T-SQL `ProcIR` Migration & Monolith Compression**: migrated `lexdb_tsql` `F_*`/`TS_WHILE`/`tagCount` onto CORE `lexdb_plproc.{CF_*,stepLoop,tagRowCount}`; pruned unused closure wrappers in `lexdb_plproc` `-38 LOC`; replaced `inIntList(&[...])` with zero-alloc `inWords`, shared `createTempFromType`/`pushRoTables`/error builders, removed 21 `Tok_clone`s in `lexdb_tsqlparse`, deduplicated `tableVariables` via `renameVars`, and decomposed 25+ high-drop monoliths — `lexdb_tsql` `-10.9 KB`, `lexdb_tsqlparse` `-11.8 KB`) | 193,728 LOC (+49 LOC net: `plproc` -38, `tsql` +67, `tsqlparse` +20; cum **-10,830 / -5.29%**) | 12,226,688 B (**-23,288 B**, cum **-1,870,504 B / -13.27%**) | `imports.py` ok (114 mods, 669 edges); **188/188** plsql/plpgsql/proc/tsql/tds/tns/trig/routine/udf/ora tests pass | 100% cold T-SQL/procedural modules (zero SQL hot-path changes) |
| **P6** (**Lever #3 `ProcIR` Complete — Deep `lexdb_plsql` & `lexdb_plproc` Compression**: eliminated full 3-string `Tok` clones (`Cx.tk`, `Parser_peekAt`) in favor of indexed borrows; unified `Cx.pkgMember`+`Cx.nestedUnit` → `Cx.parseSubprogDecl` (`-960 B`), `finishPkgUnits`+`nestedDone` → `initUnitSlots` (`-688 B`), `Cx.renderCall` (`-736 B`), `Cx.callNameResolve` (`-672 B`), `Cx.parseBuiltinType` (`-384 B`), `matchesOraExc` (`-304 B`); applied verified `nm -S` splits across `lexdb_plsql` `-10.3 KB` and `lexdb_plproc` `-1.3 KB`) | 193,756 LOC (+28 LOC net; cum **-10,802 / -5.28%**) | 12,214,888 B (**-11,800 B** vs P5, **-55,160 B** across P4–P6; cum **-1,882,304 B / -13.35%**) | **FULL 484/484** `lexdb.py` pass (`imports.py` ok, 114 mods, 669 edges) | **Milestone paired A/B vs `main` (`a25edad8`)**: OLTP 5k (3r) `insns 1.0009×`, **`cycles 0.987×`**, **`wall 0.986×`** (`0.0700→0.0690s`); TPC-H SF1 (22q) **`wall 0.994×`** (`3944.3→3922.5 ms`), **`cpu 0.958×`** (`7134.5→6835.1 ms`), **0/22 bad**; ClickBench 1M (3r, 10q) `wall 1.008×` (`664.8→670.3 ms`), `cpu 1.011×`, **0/10 bad** |
| **C1** (**Lever #1 Compiler Cold-Path `.text` Optimization** in `lexell/compiler/{x64gen,opt}.lxl` + reseeded `seed/lxlc.c`: (K1) returning-branch cold-exit detection `endsInReturn`/`inRetExit` in `opt` & `x64gen` so early-return/error paths inside loops use cold codegen; (K2) multi-field `gl*_drop` inlining cap at cold sites in both `opt` (`COLD_DROP_LIM=4`) and `x64gen` (`COLD_DROP_LIM=6`); (K3) large-caller cold inlining cap (`COLD_INLINE_LIMIT=8` for `curSize >= 350`); (K4) register-preserving `quietRt` out-of-loop/cold-exit fast-path shared trampolines for `rt_alloc`/`rt_free`/`rt_arr_push`/`rt_str_append_byte`. Rejected `copyCap=32` after fixed-3.8 GHz testing caught `strings` `2.65×` regression; also shrank `out/lxlc` itself `3.85→3.59 MB`, `-258.3 KB / -6.71%`) | 193,756 LOC (`lexdb*.lxl` unchanged; cum **-10,802 / -5.28%**) | **11,302,056 B** (**-912,832 B / -891.4 KB / -7.47%** vs P6; cum **-2,795,136 B / -2.80 MB / -19.83%** vs `main`) | `seed_check.py` fixed-point ok; **538/538** `run_native.py --expect --all` pass; **FULL 484/484** `lexdb.py` pass with new compiler (`imports.py` ok) | **Fixed-3.8 GHz (`cpu-boost off`) alternating A/B**: vs `p6`: OLTP 5k (3× alt) `insns 1.009×` (`179.3→181.0M`), `wall 1.016×` (`0.0864→0.0878s`); TPC-H SF1 (22q, 2× alt) **`wall 0.987×`** (`4628.8→4570.3 ms`), **`cpu 0.987×`** (`7927.1→7820.2 ms`), **0/22 bad**; ClickBench 1M (10q, 2×3r alt) `wall 1.011×`, `cpu 1.005×`, **0/10 bad**; stdlib microbenchmarks `alloc 0.999×`, `btree 1.015×`, `hashagg 0.980×`, `maps 0.999×`, `strings 1.001×`, `fib 0.982×`, `sieve 1.003×`. Cumulative vs `main` (3.8 GHz): TPC-H **`wall 0.970×` / `cpu 0.928×`** |

### Phase-2 Lever #2 (R9) + Lever #3 (`ProcIR`) + Lever #1 (Compiler Cold-Path) Summary & Next Levers
- **Lever #2 (R9, `R9.1–R9.4`) complete:** LexDB is now a **single-engine pipeline database** (`lexdb_pipe`). The entire legacy row-at-a-time join/scan/group/window/SRF fallback engine (`batchLevel`/`winBatch`/`bLevelPlan`, `runRows`/`runLevel*`/`materialize`/`matLevel`, `Groups`/`addToGroup`/`execSelGroups*`/`execSelLate`/`execSelWindows`/`winValues`/`execSrf`/`outRow`, `lexdb_window` row path, `lexdb_plan.flatGroups`) has been retired (`-386 LOC` net, `-9,544 B` net `.text` after `-85.1 KB` deleted from `lexdb_exec`/`lexdb_window` and `+74.7 KB` universal pipeline bridges in `lexdb_pipe`).
- **Lever #3 (`ProcIR`, `P4–P6`) complete:** All four procedural engines (`lexdb_plproc`, `lexdb_plsql`, `lexdb_tsql`, `lexdb_tsqlparse`) now share CORE `lexdb_plproc` control-flow (`CF_*`, `stepLoop`), token-slice/Oracle/SQL utilities, zero-alloc word tables, and decomposed cold paths, saving **`-55,160 B` (`-53.9 KB`)** `.text` (`lexdb_plsql` `-20.6 KB`, `lexdb_tsqlparse` `-11.8 KB`, `lexdb_plproc` `-11.4 KB`, `lexdb_tsql` `-10.9 KB`).
- **Lever #1 (Compiler Cold-Path `.text`, `C1`) complete:** Verified at fixed 3.8 GHz (`cpu-boost off`) across LexDB + stdlib microbenchmarks, saving **`-912,832 B` (`-7.47%`)** on LexDB and **`-258,336 B` (`-6.71%`)** on `lxlc` itself while speeding up TPC-H SF1 by `1.3%` and keeping all 7 stdlib microbenchmarks neutral-to-faster.
- **Cumulative totals on `analysis/lexdb-codesize` vs `main` (`a25edad8`) across 40 verified slices:**
  - **Source LOC:** `204,558 → 193,756` (**`-10,802 LOC / -5.28%`**)
  - **Native `-O` `.text`:** `14,097,192 B → 11,302,056 B` (**`-2,795,136 B / -2.80 MB / -19.83%`**)
  - **Correctness & Performance (fixed 3.8 GHz):** `seed_check.py` fixed point clean, **538/538** native compiler tests pass, **484/484** LexDB tests pass, `imports.py` clean (`114 modules, 669 edges`), TPC-H SF1 faster (`0.987×` vs P6, `0.970×` wall / `0.928×` CPU vs `main`, 0/22 bad), ClickBench 1M `1.005×` CPU (0/10 bad), OLTP 5k `1.016×` wall vs P6.
- **Remaining Phase-2 levers ready to pick up:**
  - **Lever #4** — Pure/sendable vs session-bound batch engine unification (`lexdb_pipe` + `lexdb_query`, est. `-1,500 to -2,500 LOC`, `-120 to -200 KB` `.text`), now unblocked from dual-engine parity by R9.
  - **Lever #5** — Declarative catalog & wire-metadata table compression (`lexdb_pg`/`lexdb_syscat`/`lexdb_oracat`/`lexdb_tns`/`lexdb_tds`, est. `-1,500 to -2,500 LOC`).
