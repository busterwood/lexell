# LexDB performance

Measured on 28 November 2026 on `main` at `141ece3f` at a fixed CPU clock (`cpu-boost off`, 3.8 GHz) with Tracker/LocalSearch indexing disabled. All LexDB suites (`TPC-H SF1`, `ClickBench 1M`, `ClickBench + 8 MVs`, `ClickBench + 3 skipping indexes`, `Star-Schema Joins`, `35 Analytic Queries + 4 MVs`, `Dedicated MVs`, `pgbench` OLTP + 3-replica scaling + commit latency, `sysbench` OLTP, bulk `\copy`, `Social Graph 11q`, and `LDBC LSQB SF0.1/SF1`) were freshly measured on `141ece3f`, and PostgreSQL 18.6 baselines were likewise measured at 3.8 GHz (`TPC-H`, `ClickBench`, `35 Analytic`, `Star-Schema Joins`, `Dedicated MVs`, `35 Analytic MVs`, `pgbench`, bulk `\copy`, and `sysbench`). Every number compares LexDB directly against **PostgreSQL 18.6** on the same machine, data, disk, and transport.

For a high-level introduction to LexDB's architecture, features, and performance highlights, see [LEXDB.md](../../../LEXDB.md). For the full historical benchmark log, test rules, and reproduction scripts, see [design/lexdb-benchmarks.md](../../design/lexdb-benchmarks.md). For Lexell compiler, language, HTTP server, and CLI benchmarks, see [PERFORMANCE.md](../../../PERFORMANCE.md).

## Test environment and rules

- **Host:** AMD Ryzen 7 8745HS (8 cores, 16 threads), 46 GB RAM, Linux 7.2 (Arch).
- **Reference:** PostgreSQL 18.6, sysbench 1.0.20, `pgbench` from PostgreSQL 18.6.
- **Pinning & core budget:** Both servers are pinned to the same four physical cores (CPUs 0–3, SMT siblings idle), with clients on CPUs 4–7 and 12–15. PostgreSQL's parallel queries are capped at four processes — matching LexDB's four-core replica shape (one master process plus three read replicas) and `par.map` analytical worker pool.
- **Durability:** Both servers run durable by default (PostgreSQL with `fsync` and `synchronous_commit` on; LexDB with synchronous WAL flushes and group commit).
- **Clock stability & background isolation:** Every suite runs at a fixed CPU clock (`cpu-boost off`, 3.8 GHz) with `LXL_HASH_SEED=42` and `localsearch-3` masked so background indexers cannot steal CPU. One benchmark runs at a time under `~/tpch/.bench.lock`.

## Headline summary

| Area | LexDB | PostgreSQL 18 | Result |
|---|---:|---:|---|
| **TPC-H SF1** (22 queries, 4 cores via `par.map`) | **3,209 ms** *(4,673 ms CPU)* | 9,229 ms (4 proc) *(15,503 ms 1c CPU)* | **2.88× faster** than 4-proc PG (`0.48` geomean, 18/22 faster; `q1` **259 ms** — **3.43×**, `q6` **104 ms** — **1.97×**, `q9` **317 ms** — **2.55×**, `q13` **238 ms** — **4.25×**, `q18` **100 ms** — **29.3×**); **3.32× less total CPU** (`0.35` geomean) |
| **ClickBench 1M** (43 queries, 105 cols, 4 cores via `par.map`) | **4,617 ms** *(6,775 ms CPU)* | 11,401 ms (4 proc) *(23,119 ms 1c CPU)* | **2.47× faster** than 4-proc PG (**43/43** faster, `0.50` geomean, no MVs); **3.41× less total CPU** (`0.28` geomean) |
| **ClickBench 1M + 8 MVs** (unmodified queries, 1 core) | **0.50–143.4 ms** *(21 rewritten)* | 22,081 ms (1 core) / 11,401 ms (4 proc) | 21 of 43 queries transparently rewritten (`0.05` geomean vs PG1 / `0.11` vs PG4 across all 43); 1 / 100 live INSERT: **4.41 / 10.30 ms** |
| **ClickBench 1M + 3 skipping indexes** | **17.9–43.4 ms** (`q19`/`q22`) | — | **3.67×** (`q19` `UserID` Bloom) & **2.07×** (`q22` `Title` `ngrambf`) over AVX2 baseline; ~1.0× on `URL` `ngrambf` vs 93–100 ms AVX2 `memmem` |
| **Selective star-schema joins** (1M fact rows, 6 patterns, 1 core) | **0.08–84.0 ms** | 0.18–77.1 ms (1 core) / 0.18–48.9 ms (4 proc) | **4.26× faster** than 1-core PG / **2.37×** vs 4-proc PG (geomean); `J6` **0.49 ms** (**50.7×** PG4), `J5` **6.83 ms** (**3.68×** PG4) |
| **35 Analytic Queries** (1M rows, 4 cores via `par.map`) | **`0.34×` CPU / `0.58×` wall** | 1 core / 4 proc | **2.92× less total CPU** than 1-core PG (**35/35** ahead of PG1 on wall, `0.35` geomean); **1.72× faster** geomean wall than 4-proc PG (**32/35** level or ahead; summed 3,257 vs 4,770 ms) |
| **Materialized view maintenance** (1M rows, 1 row) | **0.47–0.50 ms** (`FAST`) | 60–369 ms (`REFRESH`) | **119–738× faster** incremental updates; sketch MV build **215 vs 378 ms**; hot-key `realtime` **23,280 commits/s** |
| **Durable OLTP updates** (1–32 clients) | up to **66.3k/s** (`pgbench`) / **57.5k/s** (`sysbench`) | 24.8k/s / 23.0k/s | **2.48–2.68×** (`pgbench`); **2.50–3.18×** (`sysbench` non-index); **1.41–2.92×** (`sysbench` indexed) |
| **Point selects (3 read replicas, 32 clients)** | **465–476k/s** (`pgbench`) / **430.4k/s** (`sysbench`) | 326.6k/s / 334.1k/s (4 cores) | **1.42–1.46×** (`pgbench`, half the CPU/op); **1.29×** (`sysbench`, 42% less CPU); replica lag **0.13–0.17 ms** p50 / **0.37–0.39 ms** p99 |
| **Bulk `\copy` loads** (5 cases, 1M–10M rows) | 0.30–3.20 s | 0.71–8.01 s | **1.26–2.53× faster** (`0.40–0.80×`) on all 5 workloads (`225–2,104 MB` peak RSS) |
| **Property graphs — LDBC LSQB SF1** (9 queries, 22.2M edges, 1 core) | **9.25 s** (`0.13 s` Q6 / `0.87 s` Q1 / `1.58 s` Q9) | 98.1 s (PG1, 8/9) / 4.56 s (DuckPGQ+FK) / 105.0 s (Kùzu) / 156.0 s (Neo4j CE) | **#2 overall behind in-memory DuckPGQ+FK; #1 disk-backed DB** — geomean **6.90×** vs PG1, **3.42×** vs Kùzu (**11.35×** total), **13.53×** vs Neo4j CE (**16.87×** total); **#1 of all 5** on `Q6` (**4.48×** DuckPGQ+FK) ([full report](property-graphs.md#benchmark-2-ldbc-lsqb-sf01-and-sf1-5-engines)) |
| **Property graphs — social suite** (11 queries, 1.1M edges, 1 core) | **517.8 ms** (`0.43 ms` G10 / `6.86 ms` G11 / `229.8 ms` G9) | 5,661 ms (PG1) / 962 ms (DuckPGQ) / 1,367 ms (Kùzu) | **Fastest total time of all 4** (**1.86×** DuckPGQ, **2.64×** Kùzu, **10.9×** PG1); geomean **7.18×** vs PG1, **2.82×** vs DuckPGQ, **5.40×** vs Kùzu ([full report](property-graphs.md#benchmark-1-social-network-graph-suite-11-queries-11m-edges)) |

PostgreSQL is ahead on single-process multi-thread reads (before adding replicas) and multi-statement read-write blocks.

## TPC-H derived (SF1)

22 queries, SF1, warm, median of 3, at a fixed clock with boost off, both servers pinned to the same four physical cores (CPUs 0–3; LexDB parallelizes large columnar scans, probes, and aggregations across the 4-core `par.map` pool, while PostgreSQL runs with up to 4 parallel processes). Wall time is compared strictly **4 cores vs 4 cores**; total server CPU time (summed across all LexDB threads) is compared against single-core PostgreSQL's CPU time. Every result is checked against PostgreSQL's (22/22 exact match):

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) |
|---|---:|---:|---:|
| all 22 queries, summed (wall) | **3,209 ms** | 9,229 ms | **0.35** (**2.88× faster**) |
| geometric mean (wall, 4c vs 4p) | | | **0.48** |
| queries faster than 4-proc PG | **18 of 22** | | |
| total server CPU vs PG 1-core CPU | **4,673 ms** | 15,503 ms *(1c)* | **0.30** (geomean **0.35**) |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|
| q1 | 258.8 ms | 887.0 ms | 0.29 | 776.2 ms | 3,411.4 ms | 0.23 |
| q2 | 42.4 ms | 143.0 ms | 0.30 | 42.2 ms | 157.7 ms | 0.27 |
| q3 | 225.1 ms | 363.4 ms | 0.62 | 257.4 ms | 586.5 ms | 0.44 |
| q4 | 116.2 ms | 104.6 ms | 1.11 | 115.7 ms | 220.0 ms | 0.53 |
| q5 | 125.8 ms | 175.5 ms | 0.72 | 125.5 ms | 344.1 ms | 0.36 |
| q6 | 104.2 ms | 205.7 ms | 0.51 | 162.8 ms | 303.1 ms | 0.54 |
| q7 | 204.7 ms | 289.1 ms | 0.71 | 304.1 ms | 618.3 ms | 0.49 |
| q8 | 142.1 ms | 148.7 ms | 0.96 | 141.4 ms | 260.1 ms | 0.54 |
| q9 | 316.5 ms | 805.7 ms | 0.39 | 458.6 ms | 1,828.0 ms | 0.25 |
| q10 | 216.5 ms | 171.6 ms | 1.26 | 215.4 ms | 429.1 ms | 0.50 |
| q11 | 46.4 ms | 71.8 ms | 0.65 | 46.1 ms | 74.7 ms | 0.62 |
| q12 | 187.8 ms | 270.1 ms | 0.70 | 385.9 ms | 904.6 ms | 0.43 |
| q13 | 238.1 ms | 1,011.3 ms | 0.24 | 446.6 ms | 994.3 ms | 0.45 |
| q14 | 82.6 ms | 96.1 ms | 0.86 | 91.1 ms | 165.4 ms | 0.55 |
| q15 | 152.1 ms | 375.9 ms | 0.40 | 152.3 ms | 355.8 ms | 0.43 |
| q16 | 186.4 ms | 104.6 ms | 1.78 | 183.8 ms | 268.1 ms | 0.69 |
| q17 | 20.3 ms | 577.6 ms | 0.04 | 20.4 ms | 594.9 ms | 0.03 |
| q18 | 100.3 ms | 2,934.9 ms | 0.03 | 219.2 ms | 2,819.6 ms | 0.08 |
| q19 | 27.8 ms | 40.2 ms | 0.69 | 27.7 ms | 56.7 ms | 0.49 |
| q20 | 29.2 ms | 129.9 ms | 0.22 | 29.1 ms | 155.3 ms | 0.19 |
| q21 | 342.4 ms | 271.6 ms | 1.26 | 428.7 ms | 860.4 ms | 0.50 |
| q22 | 43.3 ms | 50.6 ms | 0.86 | 43.1 ms | 94.5 ms | 0.46 |
| **sum** | **3,209.0 ms** | **9,228.9 ms** | **0.35** | **4,673.3 ms** | **15,502.5 ms** | **0.30** |
| **geomean** | | | **0.48** | | | **0.35** |

## ClickBench (1M rows)

`bench/clickbench/run.sh`: official ClickBench `hits` schema (105 columns, wide web-analytics table) and all 43 queries
(`q0`–`q42`) on the first 1,000,000 rows, warm, median of 3, at a fixed clock (`cpu-boost off`), both servers on CPUs 0–3.
All 43 queries pass (31 exact MD5 matches; 12 top-N/unordered queries with matching row counts).

The baseline columns (`LexDB wall (4c)`, `PG 4-proc wall`) compare strictly **4 cores vs 4 cores** with no materialized views
and no explicit skipping indexes (automatic zero-config `T_CLEAF` zone maps, adaptive two-level hash aggregation with
bump-arena string keys, 32-byte SwissTable / 8-wide SIMD hash tables, direct Top-N group pruning, dictionary-code deduplication,
and AVX2 vectorized columnar/string/regex kernels are always on by default). Total server CPU (summed across all LexDB threads)
is compared against single-core PostgreSQL's CPU time. Fresh load of the 1,000,000-row 105-column `hits` table takes **4.76 s**
(`\copy`) vs PostgreSQL's **6.35 s** (`0.75×`), and `ANALYZE hits` takes **0.36 s** vs PostgreSQL's **1.17 s**.

The final column (`LexDB + MV`) shows the 21 unmodified queries transparently rewritten onto eight
general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_hits_adv` 6 rows / 179 ms build,
`mv_hits_counter` 7 rows / 163 ms, `mv_hits_region_user` 80,309 rows / 388 ms, `mv_hits_mobile` 2,522 rows / 96 ms,
`mv_hits_search` 28,357 rows / 210 ms, `mv_hits_url` 275,494 rows / 1,526 ms, `mv_hits_ip` 68,330 rows / 293 ms,
`mv_hits_minute` 4,346 rows / 472 ms; total build 3.33 s), exercising exact `COUNT(DISTINCT)` rollups (`q4`, `q8`–`q11`,
`q13`), wide (`>512`-byte) hashed group keys (`q12`–`q14`, `q20`, `q33`, `q34`), and functionally dependent exact-grain
`GROUP BY` matching (`q34`, `q35`). All 21 rewritten queries were verified against `query_rewrite_enabled = off` (19
bit-for-bit identical; `q10` and `q11` match exact counts with tie-breaking at equal counts). After data load, inserting
1 / 100 new `hits` rows while maintaining all 8 views live (`REFRESH FAST ON STATEMENT`) takes **4.41 / 10.30 ms**.

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) | LexDB + 8 MVs (`141ece3f`, 1c, 21 rewritten) |
|---|---:|---:|---:|---:|
| all 43 queries, summed (wall) | **4,617 ms** | 11,401 ms | **0.40** (**2.47× faster**) | *(see per-query rewritten latencies below)* |
| geometric mean (wall, 4c vs 4p) | | | **0.50** | **0.03** *(21 rewritten)* / **0.11** *(all 43)* vs PG4 |
| queries faster than 4-proc PG | **43 of 43** | | | **42 of 43** *(21 rewritten)* |
| total server CPU vs PG 1-core CPU | **6,775 ms** | 23,119 ms *(1c)* | **0.29** (**3.41× less CPU**, geomean **0.28**) | |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|
| q0 | 16.0 ms | 36.4 ms | 0.44 | 16.1 ms | 116.2 ms | 0.14 | **0.52 ms** |
| q1 | 70.9 ms | 100.7 ms | 0.70 | 70.6 ms | 359.5 ms | 0.20 | **0.53 ms** |
| q2 | 71.1 ms | 104.4 ms | 0.68 | 70.8 ms | 404.3 ms | 0.18 | **0.53 ms** |
| q3 | 57.8 ms | 76.4 ms | 0.76 | 57.5 ms | 282.8 ms | 0.20 | **0.53 ms** |
| q4 | 67.9 ms | 296.6 ms | 0.23 | 97.2 ms | 331.3 ms | 0.29 | **4.95 ms** |
| q5 | 79.7 ms | 410.2 ms | 0.19 | 123.4 ms | 452.2 ms | 0.27 | — |
| q6 | 65.3 ms | 78.3 ms | 0.83 | 116.6 ms | 283.0 ms | 0.41 | **0.50 ms** |
| q7 | 71.7 ms | 101.7 ms | 0.71 | 71.4 ms | 353.5 ms | 0.20 | **0.51 ms** |
| q8 | 77.7 ms | 465.5 ms | 0.17 | 114.6 ms | 513.2 ms | 0.22 | **2.92 ms** |
| q9 | 116.2 ms | 590.8 ms | 0.20 | 174.2 ms | 640.4 ms | 0.27 | **7.18 ms** |
| q10 | 77.9 ms | 103.5 ms | 0.75 | 98.6 ms | 367.5 ms | 0.27 | **0.72 ms** |
| q11 | 80.6 ms | 108.6 ms | 0.74 | 102.7 ms | 372.2 ms | 0.28 | **0.81 ms** |
| q12 | 75.6 ms | 114.6 ms | 0.66 | 102.1 ms | 393.8 ms | 0.26 | **43.78 ms** |
| q13 | 113.4 ms | 146.7 ms | 0.77 | 149.1 ms | 410.5 ms | 0.36 | **31.73 ms** |
| q14 | 81.9 ms | 351.2 ms | 0.23 | 112.4 ms | 393.3 ms | 0.29 | **49.39 ms** |
| q15 | 83.5 ms | 134.8 ms | 0.62 | 83.2 ms | 356.5 ms | 0.23 | **143.39 ms** |
| q16 | 114.3 ms | 453.9 ms | 0.25 | 215.1 ms | 495.9 ms | 0.43 | — |
| q17 | 139.0 ms | 165.9 ms | 0.84 | 138.5 ms | 475.9 ms | 0.29 | — |
| q18 | 185.0 ms | 639.2 ms | 0.29 | 452.8 ms | 694.3 ms | 0.65 | — |
| q19 | 64.4 ms | 74.8 ms | 0.86 | 64.2 ms | 269.3 ms | 0.24 | — |
| q20 | 95.0 ms | 110.6 ms | 0.86 | 94.6 ms | 398.1 ms | 0.24 | **85.03 ms** |
| q21 | 95.1 ms | 131.0 ms | 0.73 | 94.6 ms | 461.9 ms | 0.20 | — |
| q22 | 91.0 ms | 147.3 ms | 0.62 | 90.6 ms | 515.0 ms | 0.18 | — |
| q23 | 100.4 ms | 107.3 ms | 0.94 | 99.8 ms | 384.8 ms | 0.26 | — |
| q24 | 87.7 ms | 105.6 ms | 0.83 | 87.4 ms | 357.6 ms | 0.24 | — |
| q25 | 83.4 ms | 102.6 ms | 0.81 | 83.1 ms | 357.7 ms | 0.23 | — |
| q26 | 91.7 ms | 103.5 ms | 0.89 | 91.2 ms | 358.9 ms | 0.25 | — |
| q27 | 137.3 ms | 166.3 ms | 0.83 | 208.6 ms | 506.1 ms | 0.41 | **0.52 ms** |
| q28 | 142.3 ms | 1,078.7 ms | 0.13 | 244.7 ms | 4,017.1 ms | 0.06 | — |
| q29 | 60.6 ms | 342.1 ms | 0.18 | 60.3 ms | 876.0 ms | 0.07 | — |
| q30 | 111.1 ms | 356.6 ms | 0.31 | 141.4 ms | 380.4 ms | 0.37 | — |
| q31 | 115.4 ms | 382.0 ms | 0.30 | 158.3 ms | 402.2 ms | 0.39 | — |
| q32 | 188.7 ms | 924.6 ms | 0.20 | 489.0 ms | 928.8 ms | 0.53 | — |
| q33 | 183.3 ms | 467.7 ms | 0.39 | 342.8 ms | 496.4 ms | 0.69 | **35.00 ms** |
| q34 | 182.6 ms | 470.1 ms | 0.39 | 342.6 ms | 499.2 ms | 0.69 | **34.82 ms** |
| q35 | 94.1 ms | 158.6 ms | 0.59 | 197.7 ms | 420.1 ms | 0.47 | **4.55 ms** |
| q36 | 177.3 ms | 255.0 ms | 0.70 | 279.4 ms | 562.6 ms | 0.50 | — |
| q37 | 121.8 ms | 173.0 ms | 0.70 | 175.8 ms | 507.1 ms | 0.35 | — |
| q38 | 109.0 ms | 156.8 ms | 0.70 | 121.1 ms | 423.9 ms | 0.29 | — |
| q39 | 263.0 ms | 529.9 ms | 0.50 | 491.3 ms | 546.8 ms | 0.90 | — |
| q40 | 123.4 ms | 208.1 ms | 0.59 | 166.4 ms | 642.9 ms | 0.26 | — |
| q41 | 127.7 ms | 200.3 ms | 0.64 | 158.8 ms | 608.1 ms | 0.26 | — |
| q42 | 124.8 ms | 168.8 ms | 0.74 | 124.2 ms | 501.1 ms | 0.25 | **3.22 ms** |
| **sum** | **4,616.6 ms** | **11,400.7 ms** | **0.40** | **6,774.6 ms** | **23,118.7 ms** | **0.29** | — |
| **geomean** | | | **0.50** | | | **0.28** | **0.11 vs PG4** |

### Optional data skipping indexes on ClickBench 1M

Adding three optional hierarchical [data skipping indexes](skipping-indexes.md) on `hits` (`USING bloom_filter(10, 2048, 3)` on `UserID`, `USING ngrambf(3, 2048, 3)` on `URL` and `Title`) accelerates selective point and `Title` substring filters with exact output parity. Since AVX2 leaf `memmem` + `par.map` now scan `URL LIKE '%google%'` in 93–100 ms in the baseline, a 2 KB URL trigram Bloom filter adds no further gain on `q20`/`q21`/`q23`, while `bloom_filter(UserID)` and `ngrambf(Title)` speed up `q19` and `q22` by **3.67×** and **2.07×**:

| Query | Filter pattern | Skipping index used | Baseline | With skipping index | Speedup |
|---|---|---|---:|---:|---:|
| `q19` | `WHERE UserID = 435090932899640449` | `bloom_filter(UserID)` | 65.7 ms | **17.9 ms** | **3.67×** |
| `q20` | `WHERE URL LIKE '%google%'` | `ngrambf(URL)` | 93.4 ms | 98.1 ms | 0.95× |
| `q21` | `WHERE URL LIKE '%google%' AND SearchPhrase <> '' ...` | `ngrambf(URL)` | 95.3 ms | 98.9 ms | 0.96× |
| `q22` | `WHERE Title LIKE '%Google%' AND URL NOT LIKE '%.google.%'` | `ngrambf(Title)` | 90.0 ms | **43.4 ms** | **2.07×** |
| `q23` | `WHERE URL LIKE '%google%' ORDER BY EventTime LIMIT 10` | `ngrambf(URL)` | 100.0 ms | 99.9 ms | 1.00× |

### Selective star-schema joins (hash-join runtime filters, 1M fact rows)

Hash joins automatically push build-side MinMax bounds, small `IN` sets (`<= 64` keys), and register-blocked L1-hot Bloom filters into the probe table's automatic zone maps, explicit [data skipping indexes](skipping-indexes.md#hash-join-runtime-filters), and columnar leaf kernels (with an adaptive bypass so unfiltered full-table scans pay zero overhead).

Measured on a 1,000,000-row `fact_sales` star schema (`6` selective join patterns, warm median of 5 for PG / 3–5 for LexDB, `cpu-boost off` at 3.8 GHz, pinned CPU 0, exact result parity 6/6 against PostgreSQL 18.6 with matching `BRIN` indexes on clustered columns):

| Query | Join pattern & runtime filter path | LexDB (`141ece3f`) | PG 18 (1 core) | PG 18 (4 proc) | LexDB / PG1 | LexDB / PG4 |
|---|---|---:|---:|---:|---:|---:|
| `J1_auto_zonemap` | 1% clustered `order_id` (zero-config zone maps) | 84.00 ms *(dim-first plan)* | 72.74 ms | 35.38 ms | 1.15× | 2.37× |
| `J2_empty_build` | Empty build side short-circuit (0 matching rows) | **0.08 ms** | 0.18 ms | 0.18 ms | **0.45×** | **0.45×** |
| `J3_multiway_bloom` | Multi-way star join (2nd join L1-hot `IntBloom`) | **34.81 ms** | 77.06 ms | 48.90 ms | **0.45×** | **0.71×** |
| `J4_bloom_skip_idx` | 50 scattered `user_id`s via `bloom_filter` index | **31.75 ms** | 49.72 ms | 23.02 ms | **0.64×** | 1.38× |
| `J5_set_skip_intbloom` | 200 `cat_id`s (`> 64`) `IntBloom` via `set` index | **6.83 ms** | 55.89 ms | 25.14 ms | **0.12×** | **0.27×** |
| `J6_text_minmax_skip` | 0.5% `text` join (`JK_TEXT`) via `minmax` index | **0.49 ms** | 51.87 ms | 24.58 ms | **0.009×** | **0.020×** |
| **geomean** | | | | | **0.24× (4.26× faster)** | **0.42× (2.37× faster)** |

## Analytic queries (35 queries, 1M rows)

35 queries over 1M-row tables (scans, joins, groups, windows; median of 5 at 3.8 GHz with `cpu-boost off`, both servers pinned to CPUs 0–3).
The baseline columns (`LexDB`, `PG 1-core`, `PG 4-proc`) run strictly apples-to-apples with no materialized views:
LexDB's total CPU is **0.34** of PostgreSQL's on one core (geometric mean, **2.92× less CPU**; wall **0.35**), and its wall time
is **0.58** of PostgreSQL's on four processes (**1.72× faster** geomean, summed **3,257 ms** vs **4,770 ms**); **35 of 35** are ahead of PostgreSQL on one core
and **32 of 35** are level or ahead of PostgreSQL on four processes, including `filt_like` at **14 ms** (`0.38×` PG4),
`grp_int` at **14 ms** (`0.33×` PG4), `grp_text` at **19 ms** (`0.36×` PG4), `minmax_text` at **27 ms** (`0.52×` PG4),
`join_hash_agg` at **15 ms** (`0.36×` PG4), `join_text_agg` at **24 ms** (`0.62×` PG4), `join_text_rows` at **40 ms** (`0.38×` PG4),
and `join_text_group` at **28 ms** (`0.43×` PG4).

The rightmost column (`LexDB + MV`) runs the **exact same 35 unmodified queries** after creating four
general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_w_cube` 1,940 rows / 78.2 ms build,
`mv_w_join_d` 10 rows / 194.9 ms, `mv_w_join_cr` 17 rows / 61.6 ms, `mv_w_join_t` 1 row / 260.9 ms). Nine aggregate
and join-aggregate queries transparently rewrite onto those views with exact result parity, dropping to 4–6 ms
(0–1 ms server CPU; the remaining ~4 ms is `psql` process startup). After data load, inserting
1 / 100 / 1,000 new rows into `w` while keeping all four views live (`REFRESH FAST ON STATEMENT`) takes
**4.65 / 8.55 / 30.69 ms** (including `psql` startup and durable commit), whereas PostgreSQL 18 requires
**891.7 ms** (1-core) or **295.2 ms** (4-proc) to `REFRESH MATERIALIZED VIEW` all four views after any write.

| query | LexDB wall | PG 1-core wall | LexDB / PG1 | LexDB CPU | PG1 CPU | CPU ratio | PG 4-proc wall | LexDB / PG4 | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `scan2` | 137 ms | 180 ms | 0.76 | 65 ms | 100 ms | 0.65 | 182 ms | 0.75 | 139 ms |
| `scan3` | 199 ms | 266 ms | 0.75 | 92 ms | 160 ms | 0.57 | 266 ms | 0.75 | 205 ms |
| `scan9` | 638 ms | 670 ms | 0.95 | 311 ms | 310 ms | 1.00 | 677 ms | 0.94 | 659 ms |
| `filt1pct` | 20 ms | 49 ms | 0.41 | 15 ms | 50 ms | 0.30 | 26 ms | 0.77 | 20 ms |
| `filt10pct` | 39 ms | 72 ms | 0.54 | 24 ms | 60 ms | 0.40 | 75 ms | 0.52 | 41 ms |
| `filt_like` | 14 ms | 100 ms | 0.14 | 9 ms | 100 ms | 0.09 | 37 ms | 0.38 | 14 ms |
| `filt_agg` | 14 ms | 54 ms | 0.26 | 13 ms | 60 ms | 0.22 | 26 ms | 0.54 | 14 ms |
| `expr_int` | 185 ms | 269 ms | 0.69 | 83 ms | 160 ms | 0.52 | 271 ms | 0.68 | 188 ms |
| `expr_mix` | 464 ms | 533 ms | 0.87 | 311 ms | 380 ms | 0.82 | 536 ms | 0.87 | 476 ms |
| `expr_agg` | 17 ms | 71 ms | 0.24 | 30 ms | 70 ms | 0.43 | 30 ms | 0.57 | **4 ms** |
| `sort_all` | 150 ms | 516 ms | 0.29 | 79 ms | 440 ms | 0.18 | 523 ms | 0.29 | 151 ms |
| `sort_lim` | 7 ms | 111 ms | 0.06 | 3 ms | 110 ms | 0.03 | 40 ms | 0.17 | 7 ms |
| `count` | 4 ms | 44 ms | 0.09 | 1 ms | 40 ms | 0.03 | 21 ms | 0.19 | **4 ms** |
| `grp_int` | 14 ms | 119 ms | 0.12 | 26 ms | 120 ms | 0.22 | 42 ms | 0.33 | **6 ms** |
| `grp_text` | 19 ms | 160 ms | 0.12 | 41 ms | 160 ms | 0.26 | 53 ms | 0.36 | **5 ms** |
| `minmax_text` | 27 ms | 163 ms | 0.17 | 64 ms | 170 ms | 0.38 | 52 ms | 0.52 | **4 ms** |
| `distinct` | 52 ms | 120 ms | 0.43 | 47 ms | 120 ms | 0.39 | 42 ms | 1.24 | 52 ms |
| `distinct2` | 99 ms | 142 ms | 0.70 | 94 ms | 140 ms | 0.67 | 49 ms | 2.02 | 100 ms |
| `idx_range1k` | 5 ms | 11 ms | 0.45 | 1 ms | 10 ms | 0.10 | 10 ms | 0.50 | 6 ms |
| `idx_range100k` | 47 ms | 56 ms | 0.84 | 32 ms | 40 ms | 0.80 | 55 ms | 0.85 | 50 ms |
| `idx_range_agg` | 25 ms | 34 ms | 0.74 | 21 ms | 30 ms | 0.70 | 28 ms | 0.89 | 26 ms |
| `pk_range100k` | 26 ms | 39 ms | 0.67 | 11 ms | 20 ms | 0.55 | 39 ms | 0.67 | 27 ms |
| `pk_point20k` | 487 ms | 806 ms | 0.60 | 445 ms | 530 ms | 0.84 | 834 ms | 0.58 | 503 ms |
| `join_hash_agg` | 15 ms | 120 ms | 0.12 | 25 ms | 120 ms | 0.21 | 42 ms | 0.36 | **4 ms** |
| `join_hash_rows` | 29 ms | 78 ms | 0.37 | 29 ms | 70 ms | 0.41 | 77 ms | 0.38 | 29 ms |
| `join_lookup_agg` | 91 ms | 102 ms | 0.89 | 87 ms | 100 ms | 0.87 | 39 ms | 2.33 | **4 ms** |
| `sub_in` | 13 ms | 63 ms | 0.21 | 16 ms | 60 ms | 0.27 | 28 ms | 0.46 | 14 ms |
| `sub_exists` | 13 ms | 62 ms | 0.21 | 16 ms | 60 ms | 0.27 | 28 ms | 0.46 | 14 ms |
| `sub_corr_sel` | 106 ms | 187 ms | 0.57 | 89 ms | 190 ms | 0.47 | 188 ms | 0.56 | 112 ms |
| `window` | 114 ms | 184 ms | 0.62 | 95 ms | 170 ms | 0.56 | 114 ms | 1.00 | 122 ms |
| `join_hash_sort` | 57 ms | 141 ms | 0.40 | 53 ms | 130 ms | 0.41 | 64 ms | 0.89 | 57 ms |
| `join_text_agg` | 24 ms | 108 ms | 0.22 | 57 ms | 110 ms | 0.52 | 39 ms | 0.62 | **4 ms** |
| `join_text_rows` | 40 ms | 105 ms | 0.38 | 42 ms | 90 ms | 0.47 | 104 ms | 0.38 | 45 ms |
| `join_text_group` | 28 ms | 208 ms | 0.13 | 71 ms | 210 ms | 0.34 | 65 ms | 0.43 | **4 ms** |
| `join_left_rows` | 38 ms | 70 ms | 0.54 | 20 ms | 50 ms | 0.40 | 68 ms | 0.56 | 39 ms |
| **geomean** | | | **0.35** | | | **0.34** | | **0.58** | **0.24 / 0.40** |

## Materialized views (1M rows)

Direct comparison against PostgreSQL 18 on a 1,000,000-row table (`ev`: 100 groups, 1,000 subgroups,
50,000 distinct user IDs), pinned to CPUs 0–3, `cpu-boost off`, server-side `psql \timing` (median of 5 for LexDB,
median of 3 for PG). PostgreSQL has only full `REFRESH MATERIALIZED VIEW [CONCURRENTLY]`, whereas LexDB maintains
[materialized views](materialized-views.md) incrementally in O(Δ) (including composable HyperLogLog++ / t-digest sketches,
cascading multi-level DAGs, and sharded append-only `ON QUERY COMPUTATION` delta trees):

| workload (1M base rows) | Initial build (LexDB / PG) | LexDB `FAST` (1 / 100 / 1,000 rows) | PG 18 `REFRESH` (1-core) | PG 18 `REFRESH` (4-proc) | LexDB query rewrite (base → MV) |
|---|---:|---:|---:|---:|---:|
| Grouped rollup (`COUNT`, `SUM`, `AVG`, `MIN`, `MAX`) | **56.6** / 66.3 ms | **0.49 / 1.28 / 3.73 ms** | 140.7 ms | 59.6 ms (`CONCURRENTLY`: 59.5 ms) | 10.70 → **0.18 ms** (59×) |
| Sketch rollup (`APPROX_COUNT_DISTINCT` + `APPROX_PERCENTILE` vs PG `COUNT(DISTINCT)` + `PERCENTILE_CONT`) | **214.5** / 377.6 ms | **0.50 / 4.29 / 6.70 ms** | 367.3 ms | 368.9 ms | 236.16 → **0.61 ms** (387×) |
| 3-level cascading DAG (`ev → mv_l1 → mv_l2 → mv_l3`) | **21.0 ms** | **0.47 / 2.06 / 9.64 ms** | 136.6 ms | 136.0 ms | `mv_l3` read: **0.09 ms** |

Hot-key concurrent writes (16 clients × 100 durable autocommit `INSERT`s across 10 shared groups, `LEXDB_MV_FOLD=off`):

| mode | commits/s | errors | live read / fold |
|---|---:|---:|---|
| Plain table (no MV) | 27,112/s | 0 | — |
| `FAST ON STATEMENT` (synchronous in-place) | 19,237/s | 0 | base tree always folded |
| `ON QUERY COMPUTATION` (`refresh = 'realtime'` sharded delta tree) | 23,280/s | 0 | 1.51 ms merge-on-read; 7.94 ms `REFRESH FAST` fold (1,600 deltas) |

## OLTP

### `pgbench` (1M rows)

Prepared statements over Unix sockets, 1M rows, median of three 10 s rounds (two runs for replicas and commit latency), at a fixed clock (`cpu-boost off`, 3.8 GHz):

| | LexDB | PostgreSQL | LexDB / PostgreSQL |
|---|---:|---:|---:|
| point selects, 1 client | 82,014/s | 63,989/s | 1.28 |
| point selects, 8 / 32 clients, one process | 168,876 / 165,405/s | 359,216 / 326,553/s | 0.47 / 0.51 |
| point selects, 32 clients, three read replicas | 465,043–476,057/s | 326,553/s | 1.42–1.46 |
| updates, 1 / 8 / 32 clients (a durable commit each) | 3,931 / 17,997 / 66,289/s | 1,587 / 6,706 / 24,796/s | 2.48 / 2.68 / 2.67 |

On single-process point selects, LexDB uses half PostgreSQL's server CPU per operation (5.90–6.03 µs vs 11.06–12.20 µs at 8–32 clients) and scales reads across cores with [read replica](replicas.md) processes, which follow the
master with a lag of **0.13–0.17 ms** at the median and **0.37–0.39 ms** at p99 under a mixed load
(**384,536–391,582/s** replica selects alongside **14,820–15,725/s** master updates). Commit latency
with 8 clients is **0.42 ms** at the median and **0.90–0.94 ms** at p99 (p99.9 **2.88 ms**, max **7.85–10.57 ms**).
On the five 1M-row aggregates in `vspg.sh` (median of 3 rounds), LexDB runs in **0.4 / 7.3 / 10.2 / 9.2 / 8.8 ms** against PostgreSQL 4-proc **17.8 / 32.8 / 27.6 / 45.0 / 36.7 ms** (**2.7–44× faster** on all five).

### `sysbench` OLTP (1M rows)

`bench/sysbench/run.sh`: sysbench 1.0.20, 4 tables × 250,000 rows (`sbtest1..4` with secondary index `k_i`),
prepared statements (`--db-ps-mode=auto`), Unix sockets, 10 s per run at a fixed clock (`cpu-boost off`),
servers on CPUs 0–3 and client on CPUs 4–7 and 12–15. Both servers run durable (`fsync` and `synchronous_commit` on).
LexDB defaults to `SERIALIZABLE` isolation and also supports opt-in `READ COMMITTED`; PostgreSQL runs at its default `READ COMMITTED`.
Both isolation levels are shown for `oltp_read_write`.

LexDB (1 process) vs PostgreSQL 18 (4 cores):

| workload | threads | LexDB TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio | LexDB err | PG err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 75,750 | 65,124 | 1.16 | 0.01 | 0.02 | 13.1 | 10.1 | 1.30 | 0 | 0 |
| `oltp_point_select` | 8 | 149,995 | 369,540 | 0.41 | 0.06 | 0.03 | 6.6 | 10.7 | 0.62 | 0 | 0 |
| `oltp_point_select` | 32 | 146,817 | 334,053 | 0.44 | 0.23 | 0.15 | 6.8 | 11.9 | 0.57 | 0 | 0 |
| `oltp_read_only` | 1 | 2,598 | 2,418 | 1.07 | 0.40 | 0.43 | 382.1 | 326.2 | 1.17 | 0 | 0 |
| `oltp_read_only` | 8 | 3,500 | 11,547 | 0.30 | 2.66 | 0.80 | 284.4 | 341.0 | 0.83 | 0 | 0 |
| `oltp_read_only` | 32 | 3,368 | 10,241 | 0.33 | 10.09 | 4.18 | 295.8 | 389.9 | 0.76 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 1 | 1,187 | 829 | 1.43 | 0.90 | 1.32 | 645.1 | 565.8 | 1.14 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 8 | 1,617 | 4,082 | 0.40 | 8.43 | 2.22 | 617.8 | 607.1 | 1.02 | 3,701 | 14 |
| `oltp_read_write` (`SERIALIZABLE`) | 32 | 994 | 5,553 | 0.18 | 77.19 | 8.28 | 1,002.9 | 690.3 | 1.45 | 10,813 | 66 |
| `oltp_read_write` (`READ COMMITTED`) | 1 | 1,175 | 829 | 1.42 | 0.92 | 1.32 | 649.2 | 565.8 | 1.15 | 0 | 0 |
| `oltp_read_write` (`READ COMMITTED`) | 8 | 1,903 | 4,082 | 0.47 | 4.74 | 2.22 | 523.6 | 607.1 | 0.86 | 0 | 14 |
| `oltp_read_write` (`READ COMMITTED`) | 32 | 1,975 | 5,553 | 0.36 | 18.61 | 8.28 | 507.2 | 690.3 | 0.73 | 0 | 66 |
| `oltp_write_only` | 1 | 2,693 | 1,326 | 2.03 | 0.45 | 0.80 | 192.8 | 200.4 | 0.96 | 0 | 0 |
| `oltp_write_only` | 8 | 8,706 | 5,964 | 1.46 | 1.82 | 1.39 | 114.6 | 152.4 | 0.75 | 0 | 28 |
| `oltp_write_only` | 32 | 7,494 | 18,505 | 0.40 | 10.65 | 2.35 | 133.1 | 137.4 | 0.97 | 1 | 318 |
| `oltp_update_index` | 1 | 3,516 | 1,501 | 2.34 | 0.40 | 0.70 | 107.1 | 138.5 | 0.77 | 0 | 0 |
| `oltp_update_index` | 8 | 17,149 | 5,882 | 2.92 | 0.61 | 1.96 | 43.7 | 82.8 | 0.53 | 0 | 0 |
| `oltp_update_index` | 32 | 29,679 | 20,992 | 1.41 | 1.96 | 2.22 | 33.8 | 55.0 | 0.61 | 0 | 0 |
| `oltp_update_non_index` | 1 | 4,036 | 1,381 | 2.92 | 0.29 | 0.80 | 63.6 | 139.2 | 0.46 | 0 | 0 |
| `oltp_update_non_index` | 8 | 18,741 | 5,898 | 3.18 | 0.45 | 1.96 | 26.5 | 70.5 | 0.38 | 0 | 0 |
| `oltp_update_non_index` | 32 | 57,516 | 23,015 | 2.50 | 0.72 | 1.55 | 17.5 | 48.6 | 0.36 | 0 | 0 |

LexDB (3 read replicas, 4 processes) vs PostgreSQL 18 (4 cores) — read workloads:

| workload | threads | LexDB 3-rep TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 77,570 | 65,124 | 1.19 | 0.01 | 0.02 | 12.8 | 10.1 | 1.27 |
| `oltp_point_select` | 8 | 379,341 | 369,540 | 1.03 | 0.04 | 0.03 | 7.9 | 10.7 | 0.73 |
| `oltp_point_select` | 32 | 430,376 | 334,053 | 1.29 | 0.10 | 0.15 | 7.0 | 11.9 | 0.58 |
| `oltp_read_only` | 1 | 2,789 | 2,418 | 1.15 | 0.37 | 0.43 | 356.2 | 326.2 | 1.09 |
| `oltp_read_only` | 8 | 7,615 | 11,547 | 0.66 | 1.44 | 0.80 | 261.6 | 341.0 | 0.77 |
| `oltp_read_only` | 32 | 10,927 | 10,241 | 1.07 | 3.96 | 4.18 | 273.5 | 389.9 | 0.70 |

## Bulk loads

`\copy`, median of 3, fixed clock (`cpu-boost off`, 3.8 GHz):

| workload | LexDB | PostgreSQL 18 | LexDB / PG | LexDB peak RSS |
|---|---:|---:|---:|---:|
| narrow, 1M rows | 0.30 s | 0.71 s | 0.42 | 225 MB |
| wide, 1M rows | 1.29 s | 2.27 s | 0.57 | 619 MB |
| wide + 2 secondary indexes, 1M rows | 2.26 s | 5.72 s | 0.40 | 1,029 MB |
| wide, no primary key, 1M rows | 1.36 s | 1.71 s | 0.80 | 658 MB |
| narrow, 10M rows | 3.20 s | 8.01 s | 0.40 | 2,104 MB |

## Property graphs (SQL/PGQ)

11 social-graph queries (`G1`–`G11`: 1–4 hop traversals, full-graph aggregations, filtered multi-hop joins, triangle counting, point-to-point and single-source shortest paths) over 100k vertices and 1.1M edges, warm median of 5, single core / single thread (`cpu-boost off`, 3.8 GHz), exact result parity across all four engines (11/11). See [property-graphs.md](property-graphs.md) for the full query-by-query table, cold vs warm shortest-path latencies, and execution engine architecture.

| Metric (11 queries, 1 core / 1 thread) | LexDB | PostgreSQL 18 | DuckDB 2.0 + DuckPGQ | Kùzu 0.11.3 |
|---|---:|---:|---:|---:|
| Sum of all 11 queries | **517.8 ms** | 5,660.5 ms | 962.2 ms | 1,367.4 ms |
| Geometric mean (LexDB / peer) | — | **0.14× (7.18× faster)** | **0.35× (2.82× faster)** | **0.19× (5.40× faster)** |
| 5-hop shortest path (`G10`) | **0.43 ms** (`0.74 ms` cold) | 1,080.53 ms | 61.89 ms | 40.59 ms |
| Single-source shortest paths (`G11`, 2k targets) | **6.86 ms** (`24.81 ms` cold) | 1,263.90 ms | 64.31 ms | 48.26 ms |
| Full-graph 1M-edge triangles (`G9`) | **229.76 ms** | 1,813.83 ms | 518.85 ms | 521.31 ms |

## True disk-cold benchmarks (`drop_caches=3`)

The tables above measure **warm** operation (both buffer pools and Linux OS page cache populated). To isolate **true disk-cold I/O** on NVMe (`btrfs` over LUKS), each server was stopped, `sudo -n /usr/local/sbin/drop-caches` (`sync` + `echo 3 > /proc/sys/vm/drop_caches`) was executed, and a fresh server instance was started before **every** single query trial (median of 3 cold runs per query at fixed 3.8 GHz, `cpu-boost off`, pinned identically to the warm runs):

| Cold suite (OS cache flushed per trial) | LexDB (warm → cold) | PostgreSQL 18 (warm → cold) | Cold ratio (LexDB / PG) | Notes |
|---|---:|---:|---:|---|
| **TPC-H SF1** (22 queries, 4c vs 4p) | `3.21 s` → **17.41 s** *(5.42×)* | `9.23 s` → 39.86 s *(4.32×)* | **0.44×** (**2.29× faster**, `0.56×` geomean, **13/22** faster) | Compact single-file `data.lxdb` beats PG multi-file random I/O: `q20` **419 vs 5,944 ms** (**14.2×**), `q17` **184 vs 1,562 ms** (**8.5×**), `q18` **790 vs 3,890 ms** (**4.9×**), `q3` **947 vs 3,571 ms** (**3.8×**), `q7` **1,001 vs 3,587 ms** (**3.6×**), `q9` **1,378 vs 4,731 ms** (**3.4×**) |
| **Social Graph 11q** (`G1`–`G11`, 1c) | `517.8 ms` → **944.6 ms** *(1.82×)* | `5,661 ms` → 8,151 ms *(1.44×)* | **0.12×** (**8.63× faster**, `0.14×` geomean, **11/11** faster) | LexDB wins every query cold: `G1` **1.60 vs 9.22 ms**, `G10` **20.8 vs 1,404 ms** (**67×**), `G11` **81.6 vs 1,663 ms** (**20×**), `G9` **275 vs 2,279 ms** (**8.3×**) |
| **ClickBench 1M** (43 queries, 4c vs 4p) | `4.62 s` → 35.18 s *(7.62×)* | `11.40 s` → **21.83 s** *(1.91×)* | **1.61×** *(0.62×; `1.68×` geomean, **2/43** faster)* | Compute-heavy `q28` (**811 vs 1,320 ms**) and `q32` (**832 vs 1,057 ms**) stay faster cold; baseline full-table scans read leaves serially on 1 thread in `collectParLeaves` (`710–1,136 ms`), whereas PG's 4 parallel processes + kernel readahead stream at `307–849 ms` |
| **ClickBench + 3 skipping indexes** (`q19`–`q23`, 4c) | `773–945 ms` *(base cold)* → `1,623–2,194 ms` | — | 0.36–0.58× *(regression vs no skip index)* | Exposes eager cold load in `ensureTreeLoaded`: opening a table with explicit skipping indexes loads all persisted Bloom summaries before pruning, reading more cold pages on 105-col `hits` than scanning raw columns (`773–945 ms`) |
| **Star-schema joins** (`J1`–`J6`, 1c) | `0.08–84.0 ms` → `179.2–253.4 ms` | `0.18–48.9 ms` → **5.9–70.0 ms** (PG4) | 2.57–34.1× vs PG4 | Same eager companion-tree load on first touch of `fact_sales`: even `J2_empty_build` (`0.08 ms` warm) pays the **202.5 ms** cold skipping-index load floor vs PG's **5.93 ms** |

## Not measured in this run

- **SQL Server** against LexDB: its container was not running for this run.
- **Oracle** comparison: dropped for now, to be added back later.
