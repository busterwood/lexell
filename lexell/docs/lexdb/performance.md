# LexDB performance

Measured on 28 November 2026 on `main` at a fixed CPU clock (`cpu-boost off`, 3.8 GHz) with Tracker/LocalSearch indexing disabled. All LexDB suites (`TPC-H SF1`, `ClickBench 1M`, `ClickBench + 8 MVs`, `ClickBench + 3 skipping indexes`, `Star-Schema Joins`, `35 Analytic Queries + 4 MVs`, `Dedicated MVs`, `pgbench` OLTP + 3-replica scaling + commit latency, `sysbench` OLTP, bulk `\copy`, `Social Graph 11q`, and `LDBC LSQB SF0.1/SF1`, plus all true disk-cold suites) were freshly measured on `main`, and PostgreSQL 18.6 baselines were likewise measured at 3.8 GHz (`TPC-H`, `ClickBench`, `35 Analytic`, `Star-Schema Joins`, `Dedicated MVs`, `35 Analytic MVs`, `pgbench`, bulk `\copy`, and `sysbench`). Every number compares LexDB directly against **PostgreSQL 18.6** on the same machine, data, disk, and transport.

For a high-level introduction to LexDB's architecture, features, and performance highlights, see [LEXDB.md](../../../LEXDB.md). For the full historical benchmark log, test rules, and reproduction scripts, see [design/lexdb-benchmarks.md](../../design/lexdb-benchmarks.md). For Lexell compiler, language, HTTP server, and CLI benchmarks, see [PERFORMANCE.md](../../../PERFORMANCE.md).

## Test environment and rules

- **Host:** AMD Ryzen 7 8745HS (8 cores, 16 threads), 46 GB RAM, Linux 7.2 (Arch).
- **Reference:** PostgreSQL 18.6, sysbench 1.0.20, `pgbench` from PostgreSQL 18.6.
- **Pinning & core budget:** Both servers are pinned to the same four physical cores (CPUs 0–3, SMT siblings idle), with clients on CPUs 4–7 and 12–15. PostgreSQL's parallel queries are capped at four processes — matching LexDB's four-core replica shape (one master process plus three read replicas) and `par.map` analytical worker pool.
- **Durability:** Both servers run durable by default (PostgreSQL with `fsync` and `synchronous_commit` on; LexDB with synchronous WAL flushes and group commit).
- **Clock stability & background isolation:** Every suite runs at a fixed CPU clock (`cpu-boost off`, 3.8 GHz) with `LXL_HASH_SEED=42` and `localsearch-3` masked so background indexers cannot steal CPU. One benchmark runs at a time under `~/tpch/.bench.lock`.

## Headline summary

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexdb-olap-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexdb-olap-light.svg">
  <img alt="LexDB vs PostgreSQL 18.6 warm and true disk-cold analytical benchmark wall times at fixed 3.8 GHz" src="../charts/lexdb-olap-light.svg">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexdb-oltp-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexdb-oltp-light.svg">
  <img alt="LexDB vs PostgreSQL 18.6 durable OLTP updates and 3-replica point selects at fixed 3.8 GHz" src="../charts/lexdb-oltp-light.svg">
</picture>

| Area | LexDB | PostgreSQL 18 | Result |
|---|---:|---:|---|
| **TPC-H SF1** (22 queries, 4 cores via `par.map`) | **3,113 ms** *(4,595 ms CPU)* | 9,229 ms (4 proc) *(15,503 ms 1c CPU)* | **2.96× faster** than 4-proc PG (`0.46` geomean, 18/22 faster; `q1` **248 ms** — **3.58×**, `q6` **95 ms** — **2.18×**, `q9` **302 ms** — **2.67×**, `q13` **218 ms** — **4.63×**, `q18` **99 ms** — **29.7×**); **3.37× less total CPU** (`0.34` geomean) |
| **ClickBench 1M** (43 queries, 105 cols, 4 cores via `par.map`) | **4,206 ms** *(6,340 ms CPU)* | 11,401 ms (4 proc) *(23,119 ms 1c CPU)* | **2.71× faster** than 4-proc PG (**43/43** faster, `0.44` geomean, no MVs); **3.65× less total CPU** (`0.25` geomean) |
| **ClickBench 1M + 8 MVs** (unmodified queries, 1 core) | **0.46–139.75 ms** *(21 rewritten)* | 22,081 ms (1 core) / 11,401 ms (4 proc) | 21 of 43 queries transparently rewritten (`0.03` rewritten / `0.11` all 43 geomean vs PG4); 1 / 100 live INSERT: **4.29 / 9.89 ms** |
| **ClickBench 1M + 3 skipping indexes** | **8.77–40.34 ms** (`q19`/`q22`) | — | **6.53×** (`q19` `UserID` Bloom) & **2.05×** (`q22` `Title` `ngrambf`) over AVX2 baseline; `q20`/`q21`/`q23` at `92.3–94.0 ms` |
| **Selective star-schema joins** (1M fact rows, 6 patterns, 1 core) | **0.70–78.15 ms** | 0.18–77.1 ms (1 core) / 0.18–48.9 ms (4 proc) | **2.56× faster** than 1-core PG / **1.43×** vs 4-proc PG (geomean); `J6` **0.70 ms** (**35.1×** PG4), `J5` **6.87 ms** (**3.66×** PG4) |
| **35 Analytic Queries** (1M rows, 4 cores via `par.map`) | **`0.35×` CPU / `0.59×` wall** | 1 core / 4 proc | **2.89× less total CPU** than 1-core PG (**35/35** ahead of PG1 on wall, `0.35` geomean); **1.70× faster** geomean wall than 4-proc PG (**32/35** level or ahead; summed 3,249 vs 4,770 ms) |
| **Materialized view maintenance** (1M rows, 1 row) | **0.45–0.50 ms** (`FAST`) | 59–360 ms (`REFRESH`) | **118–735× faster** incremental updates; sketch MV build **210 vs 432 ms**; hot-key `realtime` **23,367 commits/s** |
| **Durable OLTP updates** (1–32 clients) | up to **66.7k/s** (`pgbench`) / **58.1k/s** (`sysbench`) | 25.0k/s / 23.0k/s | **2.48–2.69×** (`pgbench`); **2.53–3.17×** (`sysbench` non-index); **1.59–2.91×** (`sysbench` indexed) |
| **Point selects (3 read replicas, 32 clients)** | **475–480k/s** (`pgbench`) / **431.3k/s** (`sysbench`) | 321.3k/s / 334.1k/s (4 cores) | **1.48–1.49×** (`pgbench`, half the CPU/op); **1.29×** (`sysbench`, 42% less CPU); replica lag **0.17–0.20 ms** p50 / **0.34–0.37 ms** p99 |
| **JSONBench 1M** (5 queries over one `JSONB` column) | **0.85 s** wall, 1 core | 1.98 s (4 proc); 2.28 s (1 core) | **2.32× faster** than 4-proc PG, **2.68×** than 1-core PG; **5/5** queries ahead of both; disk-cold **7.60×** ([JSON](#json)) |
| **JSONBench 10M** | **9.40 s** wall, 1 core | 16.36 s (4 proc); 23.37 s (1 core) | **1.74×** / **2.49×**; 4/5 ahead of 4-proc PG (Q3 1.30×); disk-cold **6.10×** |
| **JSON output** (10 queries building JSON from TPC-H SF1) | 0.5–2.1 ms pages, 88–708 ms bulk | 1.3–2.8 ms, 134–731 ms (1 core) | **0.52×** PG's time (geomean, **1.92× faster**), **9/10** faster: bulk rows and objects **3.9–5.0× faster**; one 150,000-row array 1.21× slower ([JSON output](#json-output-tpc-h-sf1)) |
| **Bulk `\copy` loads** (5 cases, 1M–10M rows) | 0.30–3.18 s | 0.71–8.01 s | **1.27–2.53× faster** (`0.40–0.79×`) on all 5 workloads (`225–2,104 MB` peak RSS) |
| **Property graphs — LDBC LSQB SF1** (9 queries, 22.2M edges, 1 core) | **8.63 s** (`0.12 s` Q6 / `0.87 s` Q1 / `1.50 s` Q9) | 98.1 s (PG1, 8/9) / 4.56 s (DuckPGQ+FK) / 105.0 s (Kùzu) / 156.0 s (Neo4j CE) | **#2 overall behind in-memory DuckPGQ+FK; #1 disk-backed DB** — geomean **7.42×** vs PG1, **3.66×** vs Kùzu (**12.16×** total), **14.51×** vs Neo4j CE (**18.07×** total); **#1 of all 5** on `Q6` (**4.63×** DuckPGQ+FK) ([full report](property-graphs.md#benchmark-2-ldbc-lsqb-sf01-and-sf1-5-engines)) |
| **Property graphs — social suite** (11 queries, 1.1M edges, 1 core) | **487.6 ms** (`0.44 ms` G10 / `6.00 ms` G11 / `213.1 ms` G9) | 5,661 ms (PG1) / 962 ms (DuckPGQ) / 1,367 ms (Kùzu) | **Fastest total time of all 4** (**1.97×** DuckPGQ, **2.80×** Kùzu, **11.61×** PG1); geomean **7.57×** vs PG1, **2.97×** vs DuckPGQ, **5.68×** vs Kùzu ([full report](property-graphs.md#benchmark-1-social-network-graph-suite-11-queries-11m-edges)) |

PostgreSQL is ahead on single-process multi-thread reads (before adding replicas) and multi-statement read-write blocks.

## TPC-H derived (SF1)

22 queries, SF1, warm, median of 3, at a fixed clock with boost off, both servers pinned to the same four physical cores (CPUs 0–3; LexDB parallelizes large columnar scans, probes, and aggregations across the 4-core `par.map` pool, while PostgreSQL runs with up to 4 parallel processes). Wall time is compared strictly **4 cores vs 4 cores**; total server CPU time (summed across all LexDB threads) is compared against single-core PostgreSQL's CPU time. Every result is checked against PostgreSQL's (22/22 exact match):

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) |
|---|---:|---:|---:|
| all 22 queries, summed (wall) | **3,113 ms** | 9,229 ms | **0.34** (**2.96× faster**) |
| geometric mean (wall, 4c vs 4p) | | | **0.46** |
| queries faster than 4-proc PG | **18 of 22** | | |
| total server CPU vs PG 1-core CPU | **4,595 ms** | 15,503 ms *(1c)* | **0.30** (geomean **0.34**) |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|
| q1 | 248.0 ms | 887.0 ms | 0.28 | 758.5 ms | 3,411.4 ms | 0.22 |
| q2 | 39.3 ms | 143.0 ms | 0.27 | 39.2 ms | 157.7 ms | 0.25 |
| q3 | 218.6 ms | 363.4 ms | 0.60 | 248.6 ms | 586.5 ms | 0.42 |
| q4 | 113.7 ms | 104.6 ms | 1.09 | 113.2 ms | 220.0 ms | 0.51 |
| q5 | 125.1 ms | 175.5 ms | 0.71 | 124.5 ms | 344.1 ms | 0.36 |
| q6 | 94.5 ms | 205.7 ms | 0.46 | 164.8 ms | 303.1 ms | 0.54 |
| q7 | 205.9 ms | 289.1 ms | 0.71 | 297.3 ms | 618.3 ms | 0.48 |
| q8 | 136.8 ms | 148.7 ms | 0.92 | 136.2 ms | 260.1 ms | 0.52 |
| q9 | 301.6 ms | 805.7 ms | 0.37 | 439.5 ms | 1,828.0 ms | 0.24 |
| q10 | 214.4 ms | 171.6 ms | 1.25 | 213.4 ms | 429.1 ms | 0.50 |
| q11 | 45.6 ms | 71.8 ms | 0.64 | 45.3 ms | 74.7 ms | 0.61 |
| q12 | 199.7 ms | 270.1 ms | 0.74 | 414.2 ms | 904.6 ms | 0.46 |
| q13 | 218.2 ms | 1,011.3 ms | 0.22 | 431.6 ms | 994.3 ms | 0.43 |
| q14 | 79.4 ms | 96.1 ms | 0.83 | 88.0 ms | 165.4 ms | 0.53 |
| q15 | 147.6 ms | 375.9 ms | 0.39 | 147.4 ms | 355.8 ms | 0.41 |
| q16 | 182.3 ms | 104.6 ms | 1.74 | 180.0 ms | 268.1 ms | 0.67 |
| q17 | 20.2 ms | 577.6 ms | 0.03 | 20.2 ms | 594.9 ms | 0.03 |
| q18 | 98.7 ms | 2,934.9 ms | 0.03 | 218.9 ms | 2,819.6 ms | 0.08 |
| q19 | 27.3 ms | 40.2 ms | 0.68 | 27.3 ms | 56.7 ms | 0.48 |
| q20 | 27.1 ms | 129.9 ms | 0.21 | 27.0 ms | 155.3 ms | 0.17 |
| q21 | 327.0 ms | 271.6 ms | 1.20 | 418.0 ms | 860.4 ms | 0.49 |
| q22 | 41.7 ms | 50.6 ms | 0.82 | 41.6 ms | 94.5 ms | 0.44 |
| **sum** | **3,112.7 ms** | **9,228.9 ms** | **0.34** | **4,595.1 ms** | **15,502.5 ms** | **0.30** |
| **geomean** | | | **0.46** | | | **0.34** |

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
general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_hits_adv` 6 rows / 269.3 ms build,
`mv_hits_counter` 7 rows / 151.9 ms, `mv_hits_region_user` 80,309 rows / 363.9 ms, `mv_hits_mobile` 2,522 rows / 88.5 ms,
`mv_hits_search` 28,357 rows / 357.2 ms, `mv_hits_url` 275,494 rows / 1,375.9 ms, `mv_hits_ip` 68,330 rows / 266.8 ms,
`mv_hits_minute` 4,346 rows / 343.0 ms; total build 3.22 s), exercising exact `COUNT(DISTINCT)` rollups (`q4`, `q8`–`q11`,
`q13`), wide (`>512`-byte) hashed group keys (`q12`–`q14`, `q20`, `q33`, `q34`), and functionally dependent exact-grain
`GROUP BY` matching (`q34`, `q35`). All 21 rewritten queries were verified against `query_rewrite_enabled = off` (19
bit-for-bit identical; `q10` and `q11` match exact counts with tie-breaking at equal counts). After data load, inserting
1 / 100 new `hits` rows while maintaining all 8 views live (`REFRESH FAST ON STATEMENT`) takes **4.29 / 9.89 ms**.

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) | LexDB + 8 MVs (1c, 21 rewritten) |
|---|---:|---:|---:|---:|
| all 43 queries, summed (wall) | **4,206 ms** | 11,401 ms | **0.37** (**2.71× faster**) | *(see per-query rewritten latencies below)* |
| geometric mean (wall, 4c vs 4p) | | | **0.44** | **0.03** *(21 rewritten)* / **0.11** *(all 43)* vs PG4 |
| queries faster than 4-proc PG | **43 of 43** | | | **42 of 43** *(21 rewritten)* |
| total server CPU vs PG 1-core CPU | **6,340 ms** | 23,119 ms *(1c)* | **0.27** (**3.65× less CPU**, geomean **0.25**) | |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|
| q0 | 6.6 ms | 36.4 ms | 0.18 | 6.6 ms | 116.2 ms | 0.06 | **0.50 ms** |
| q1 | 61.3 ms | 100.7 ms | 0.61 | 61.0 ms | 359.5 ms | 0.17 | **0.53 ms** |
| q2 | 63.2 ms | 104.4 ms | 0.61 | 62.9 ms | 404.3 ms | 0.16 | **0.57 ms** |
| q3 | 45.0 ms | 76.4 ms | 0.59 | 44.8 ms | 282.8 ms | 0.16 | **0.52 ms** |
| q4 | 55.6 ms | 296.6 ms | 0.19 | 84.2 ms | 331.3 ms | 0.25 | **4.86 ms** |
| q5 | 66.1 ms | 410.2 ms | 0.16 | 111.1 ms | 452.2 ms | 0.25 | — |
| q6 | 57.5 ms | 78.3 ms | 0.73 | 108.5 ms | 283.0 ms | 0.38 | **0.48 ms** |
| q7 | 61.8 ms | 101.7 ms | 0.61 | 61.5 ms | 353.5 ms | 0.17 | **0.46 ms** |
| q8 | 69.7 ms | 465.5 ms | 0.15 | 105.5 ms | 513.2 ms | 0.21 | **3.08 ms** |
| q9 | 109.4 ms | 590.8 ms | 0.19 | 166.6 ms | 640.4 ms | 0.26 | **7.00 ms** |
| q10 | 70.5 ms | 103.5 ms | 0.68 | 91.9 ms | 367.5 ms | 0.25 | **0.69 ms** |
| q11 | 73.4 ms | 108.6 ms | 0.68 | 95.3 ms | 372.2 ms | 0.26 | **0.79 ms** |
| q12 | 61.8 ms | 114.6 ms | 0.54 | 89.4 ms | 393.8 ms | 0.23 | **41.68 ms** |
| q13 | 105.5 ms | 146.7 ms | 0.72 | 142.5 ms | 410.5 ms | 0.35 | **31.98 ms** |
| q14 | 72.5 ms | 351.2 ms | 0.21 | 104.0 ms | 393.3 ms | 0.26 | **46.67 ms** |
| q15 | 70.0 ms | 134.8 ms | 0.52 | 69.8 ms | 356.5 ms | 0.20 | **139.75 ms** |
| q16 | 107.0 ms | 453.9 ms | 0.24 | 205.4 ms | 495.9 ms | 0.41 | — |
| q17 | 131.0 ms | 165.9 ms | 0.79 | 130.5 ms | 475.9 ms | 0.27 | — |
| q18 | 182.5 ms | 639.2 ms | 0.29 | 449.1 ms | 694.3 ms | 0.65 | — |
| q19 | 57.2 ms | 74.8 ms | 0.76 | 57.0 ms | 269.3 ms | 0.21 | — |
| q20 | 82.2 ms | 110.6 ms | 0.74 | 81.8 ms | 398.1 ms | 0.21 | **82.37 ms** |
| q21 | 83.3 ms | 131.0 ms | 0.64 | 82.9 ms | 461.9 ms | 0.18 | — |
| q22 | 83.2 ms | 147.3 ms | 0.56 | 82.8 ms | 515.0 ms | 0.16 | — |
| q23 | 89.1 ms | 107.3 ms | 0.83 | 88.6 ms | 384.8 ms | 0.23 | — |
| q24 | 76.1 ms | 105.6 ms | 0.72 | 75.8 ms | 357.6 ms | 0.21 | — |
| q25 | 71.4 ms | 102.6 ms | 0.70 | 71.1 ms | 357.7 ms | 0.20 | — |
| q26 | 79.9 ms | 103.5 ms | 0.77 | 79.6 ms | 358.9 ms | 0.22 | — |
| q27 | 130.4 ms | 166.3 ms | 0.78 | 199.5 ms | 506.1 ms | 0.39 | **0.50 ms** |
| q28 | 129.9 ms | 1,078.7 ms | 0.12 | 231.3 ms | 4,017.1 ms | 0.06 | — |
| q29 | 47.2 ms | 342.1 ms | 0.14 | 47.0 ms | 876.0 ms | 0.05 | — |
| q30 | 105.5 ms | 356.6 ms | 0.30 | 135.0 ms | 380.4 ms | 0.35 | — |
| q31 | 110.1 ms | 382.0 ms | 0.29 | 151.3 ms | 402.2 ms | 0.38 | — |
| q32 | 177.7 ms | 924.6 ms | 0.19 | 455.4 ms | 928.8 ms | 0.49 | — |
| q33 | 170.1 ms | 467.7 ms | 0.36 | 329.8 ms | 496.4 ms | 0.66 | **35.49 ms** |
| q34 | 174.8 ms | 470.1 ms | 0.37 | 337.3 ms | 499.2 ms | 0.68 | **35.55 ms** |
| q35 | 82.4 ms | 158.6 ms | 0.52 | 184.7 ms | 420.1 ms | 0.44 | **4.20 ms** |
| q36 | 168.8 ms | 255.0 ms | 0.66 | 272.2 ms | 562.6 ms | 0.48 | — |
| q37 | 114.6 ms | 173.0 ms | 0.66 | 168.8 ms | 507.1 ms | 0.33 | — |
| q38 | 100.0 ms | 156.8 ms | 0.64 | 112.4 ms | 423.9 ms | 0.27 | — |
| q39 | 252.5 ms | 529.9 ms | 0.48 | 480.1 ms | 546.8 ms | 0.88 | — |
| q40 | 113.2 ms | 208.1 ms | 0.54 | 157.1 ms | 642.9 ms | 0.24 | — |
| q41 | 118.7 ms | 200.3 ms | 0.59 | 150.6 ms | 608.1 ms | 0.25 | — |
| q42 | 117.4 ms | 168.8 ms | 0.70 | 116.9 ms | 501.1 ms | 0.23 | **3.08 ms** |
| **sum** | **4,206.1 ms** | **11,400.7 ms** | **0.37** | **6,339.9 ms** | **23,118.7 ms** | **0.27** | — |
| **geomean** | | | **0.44** | | | **0.25** | **0.11 vs PG4** |

### Optional data skipping indexes on ClickBench 1M

Adding three optional hierarchical [data skipping indexes](skipping-indexes.md) on `hits` (`USING bloom_filter(10, 2048, 3)` on `UserID`, `USING ngrambf(3, 2048, 3)` on `URL` and `Title`) accelerates selective point and `Title` substring filters with exact output parity. Since AVX2 leaf `memmem` + `par.map` now scan `URL LIKE '%google%'` in 82–89 ms in the baseline, a 2 KB URL trigram Bloom filter adds no further gain on `q20`/`q21`/`q23`, while `bloom_filter(UserID)` and `ngrambf(Title)` speed up `q19` and `q22` by **6.53×** and **2.05×**:

| Query | Filter pattern | Skipping index used | Baseline | With skipping index | Speedup |
|---|---|---|---:|---:|---:|
| `q19` | `WHERE UserID = 435090932899640449` | `bloom_filter(UserID)` | 57.3 ms | **8.77 ms** | **6.53×** |
| `q20` | `WHERE URL LIKE '%google%'` | `ngrambf(URL)` | 82.0 ms | 92.26 ms | 0.89× |
| `q21` | `WHERE URL LIKE '%google%' AND SearchPhrase <> '' ...` | `ngrambf(URL)` | 83.5 ms | 94.01 ms | 0.89× |
| `q22` | `WHERE Title LIKE '%Google%' AND URL NOT LIKE '%.google.%'` | `ngrambf(Title)` | 82.9 ms | **40.34 ms** | **2.05×** |
| `q23` | `WHERE URL LIKE '%google%' ORDER BY EventTime LIMIT 10` | `ngrambf(URL)` | 88.7 ms | 92.74 ms | 0.96× |

### Selective star-schema joins (hash-join runtime filters, 1M fact rows)

Hash joins automatically push build-side MinMax bounds, small `IN` sets (`<= 64` keys), and register-blocked L1-hot Bloom filters into the probe table's automatic zone maps, explicit [data skipping indexes](skipping-indexes.md#hash-join-runtime-filters), and columnar leaf kernels (with an adaptive bypass so unfiltered full-table scans pay zero overhead).

Measured on a 1,000,000-row `fact_sales` star schema (`6` selective join patterns, warm median of 5, `cpu-boost off` at 3.8 GHz, pinned CPU 0, exact result parity 6/6 against PostgreSQL 18.6 with matching `BRIN` indexes on clustered columns):

| Query | Join pattern & runtime filter path | LexDB (1c) | PG 18 (1 core) | PG 18 (4 proc) | LexDB / PG1 | LexDB / PG4 |
|---|---|---:|---:|---:|---:|---:|
| `J1_auto_zonemap` | 1% clustered `order_id` (zero-config zone maps) | 78.15 ms *(dim-first plan)* | 72.74 ms | 35.38 ms | 1.07× | 2.21× |
| `J2_empty_build` | Empty build side short-circuit (0 matching rows) | 1.29 ms | **0.18 ms** | **0.18 ms** | 7.12× | 7.16× |
| `J3_multiway_bloom` | Multi-way star join (2nd join L1-hot `IntBloom`) | **33.41 ms** | 77.06 ms | 48.90 ms | **0.43×** | **0.68×** |
| `J4_bloom_skip_idx` | 50 scattered `user_id`s via `bloom_filter` index | **31.80 ms** | 49.72 ms | 23.02 ms | **0.64×** | 1.38× |
| `J5_set_skip_intbloom` | 200 `cat_id`s (`> 64`) `IntBloom` via `set` index | **6.87 ms** | 55.89 ms | 25.14 ms | **0.12×** | **0.27×** |
| `J6_text_minmax_skip` | 0.5% `text` join (`JK_TEXT`) via `minmax` index | **0.70 ms** | 51.87 ms | 24.58 ms | **0.014×** | **0.029×** |
| **geomean** | | | | | **0.39× (2.56× faster)** | **0.70× (1.43× faster)** |

## JSON

Measured on 1 December 2026, `c7c2ce59` (warm JSONBench, `@>` needle, and JSON output; disk-cold JSONBench from `b5d8bb46`), fixed clock, both servers on CPUs
0–3, LexDB's queries on one core. Both suites give the two servers the same schema, the same indexes and the same SQL,
and check every answer against PostgreSQL's.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexdb-jsonbench-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexdb-jsonbench-light.svg">
  <img alt="JSONBench totals at 1M and 10M documents, warm and disk-cold" src="../charts/lexdb-jsonbench-light.svg">
</picture>

### JSONBench

`bench/jsonbench/run.sh`: ClickHouse's [JSONBench](https://github.com/ClickHouse/JSONBench), the usual comparison for
analytics on JSON. Bluesky events in one `JSONB` column, with JSONBench's PostgreSQL DDL (`COMPRESSION lz4`, one index of
five JSON expressions), load and five queries as published, on both servers. "Compressed" is the same with LexDB's table
`USING compressed` ([compressed tables](compression.md)); nothing else changes. Warm: median of 3 after one run.
Disk-cold (`JB_COLD=1`): before each of 3 runs the server is stopped, the OS page cache dropped and the server started.

**Warm, 1M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 events per collection | **96.3** | **95.3** | 376.2 | 110.0 | 0.88 |
| Q2 ... and distinct users, creates only | **167.1** | 167.3 | 879.5 | 843.0 | 0.20 |
| Q3 creates per hour, three collections | 373.1 | **340.3** | 750.9 | 749.0 | 0.50 |
| Q4 users' first posts | 92.9 | **79.9** | 128.4 | 124.8 | 0.74 |
| Q5 users' longest activity spans | 123.9 | **111.8** | 148.8 | 149.2 | 0.83 |
| **Total** | **853.3** | **794.6** | 2,283.8 | 1,976.0 | **0.43** |

**Warm, 10M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | **962.1** | 969.5 | 3,602.8 | 1,523.3 | 0.63 |
| Q2 | **1,717.2** | 1,722.0 | 8,538.8 | 8,511.9 | 0.20 |
| Q3 | 4,521.0 | 3,949.2 | 8,381.9 | **3,483.1** | 1.30 |
| Q4 | 985.1 | **865.8** | 1,333.1 | 1,327.2 | 0.74 |
| Q5 | 1,218.5 | **1,094.5** | 1,518.0 | 1,518.1 | 0.80 |
| **Total** | **9,403.9** | **8,601.0** | 23,374.6 | 16,363.6 | **0.57** |

**Disk-cold, 1M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | 151.1 | **148.4** | 460.9 | 335.0 | 0.45 |
| Q2 | 227.3 | **224.9** | 6,475.3 | 6,243.5 | 0.04 |
| Q3 | 890.1 | **840.0** | 6,058.7 | 6,171.7 | 0.14 |
| Q4 | 741.6 | **502.1** | 4,321.2 | 4,242.6 | 0.17 |
| Q5 | 778.3 | **529.9** | 4,241.0 | 4,213.4 | 0.18 |
| **Total** | **2,788.4** | **2,245.3** | 21,557.1 | 21,206.2 | **0.13** |

**Disk-cold, 10M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | 1,977.0 | **1,963.3** | 4,018.6 | 2,486.7 | 0.80 |
| Q2 | 2,771.1 | **2,697.6** | 65,137.8 | 65,721.0 | 0.04 |
| Q3 | 10,366.7 | **9,531.0** | 63,401.8 | 25,610.1 | 0.40 |
| Q4 | 6,988.5 | **4,947.4** | 43,103.4 | 42,448.8 | 0.16 |
| Q5 | 7,226.5 | **5,148.7** | 42,870.1 | 42,753.7 | 0.17 |
| **Total** | **29,329.8** | **24,288.0** | 218,531.7 | 179,020.3 | **0.16** |

**How each server reads** (`EXPLAIN ANALYZE`, kept with the results as `explain-*.txt`): both use JSONBench's index.

| Query | LexDB | PostgreSQL |
|---|---|---|
| Q1 | the whole index, its entries alone (no document read) | parallel sequential scan of the table |
| Q2 | the index range, its entries alone | Index Scan, each document read |
| Q3 | an index lookup per collection, then the documents by key | Index Scan (at 10M with 4 processes: Parallel Index Scan) |
| Q4, Q5 | the index range, then the documents by key | Index Scan |

**Load and size**

| | LexDB | LexDB compressed | PostgreSQL |
|---|---:|---:|---:|
| load 1M (one `\copy` per file) | 33.6 s | 19.4 s | 11.1 s |
| load 10M | 266.5 s | 296.8 s | 119.2 s |
| `pg_total_relation_size('bluesky')`, 1M / 10M | 0.59 / 6.07 GB | **0.18 / 2.35 GB** | 0.73 / 7.40 GB |

LexDB keeps a `jsonb` value as its canonical text. `->`, `->>`, `#>` and `#>>` find the member in that text without
parsing the document, and a chain like `data -> 'commit' ->> 'collection'` is one walk. A row an expression index's
equality range gives is not checked again against the conditions that chose it. Nested values are skipped 32 bytes at a
time, and a long last key is looked for from its object's end. In the batch engine a JSON path read as text is a column
of the batch, read once per batch. When every path a query reads is a part of an expression index, the index's entries
are read alone, with no document: PostgreSQL cannot read an expression index alone (Q1 reads the whole index instead of
the table, Q2 its range), and cold this is the difference between reading the index and reading every document (Q2:
0.23 against 6.24 s). A path that is a part of an index lookup's prefix takes the lookup's value. Typed nodes evaluate
`(x ->> 'k')::bigint`, `'epoch' + interval * n` and `extract(hour FROM to_timestamp(n))` per batch, and
`ORDER BY ... LIMIT` over many groups makes the rows of the first groups only. An index range's rows are read by their
keys in key order, the keys collected as integers where they are 8 bytes. Together these took the five queries from
69.8 s to 0.88 s, all on one core (see [design/lexdb-json.md](../../design/lexdb-json.md)).

### Needle queries on JSON (skipping indexes)

JSONBench's 1M documents, three queries that find a few documents: one user's 3 events (`data ->> 'did' = ...`), the 2
posts with a rare word (`data -> 'commit' -> 'record' ->> 'text' LIKE '%thunderstorm%'`) and the user's events by
containment (`data @> '{"did": ...}'`). LexDB without and with three skipping indexes (`bloom_filter ((data ->> 'did'))`,
`ngrambf ((data -> 'commit' -> 'record' ->> 'text'))`, `bloom_filter (data)`); PostgreSQL with JSONBench's index only.
Median of 3 after a first run; answers the same. `d6bf4cd8`, 2026-12-01.

| Query | LexDB | LexDB + skipping indexes | PG 1 core | PG 4 proc |
|---|---:|---:|---:|---:|
| one user's events | 259.3 ms | 82.2 ms | **0.15 ms** | 0.18 ms |
| a rare word in post text | 500.8 ms | 109.1 ms | 277.9 ms | **91.7 ms** |
| `@>` the user | **185.5 ms** | 267.7 ms *(before `c7c2ce59`)* | 183.9 ms | **64.1 ms** |

- The skipping indexes make LexDB's path and text needle queries **3.2–4.6×** faster. The first query after a restart builds the
  summaries it needs (1.7 s and 2.5 s for the first two here).
- PostgreSQL answers the user's events from JSONBench's index, though `did` is its fourth column (PostgreSQL 18 reads a
  B-tree index past leading columns with few values); LexDB reads such an index only by its leading columns.
- As of `c7c2ce59`, LexDB's `jsonb @>` evaluates in the batch engine (`BNode.JsonContains`) directly over raw JSONB text
  using `lib/json`'s AVX2 `rawContains` without building a DOM tree, dropping unindexed 1M-document `@>` from **3,272.6 ms
  to 185.5 ms (17.6× faster)** — matching PostgreSQL 18 on one core (`183.9 ms`).

### JSON output (TPC-H SF1)

`bench/jsonout/run.sh`: ten queries that build JSON documents from TPC-H SF1's tables and return them, in the shapes
GraphQL and REST layers over PostgreSQL generate (Hasura, PostGraphile, PostgREST), each as an API page (customers
1000–1009, or one day) and as a bulk export. Both servers have TPC-H's tables with the same keys and indexes
(`bench/tpch/indexes.sql`). Every result is PostgreSQL's byte for byte, spacing and key order included. Median of 3.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexdb-jsonout-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexdb-jsonout-light.svg">
  <img alt="JSON output over TPC-H SF1: per-query wall times of LexDB and PostgreSQL 18.6" src="../charts/lexdb-jsonout-light.svg">
</picture>

| Query | Shape | Documents | LexDB | PG 1 core | PG 4 proc | LexDB / PG 1 core |
|---|---|---:|---:|---:|---:|---:|
| q1 | `to_json(o)`, page | 113 | **0.5 ms** | 1.4 ms | 1.4 ms | 0.36 |
| q2 | `to_jsonb(c)`, bulk | 150,000 | **88.0 ms** | 439.0 ms | 440.3 ms | 0.20 |
| q3 | `json_build_object`, page | 603 | **1.2 ms** | 2.7 ms | 2.6 ms | 0.44 |
| q4 | `jsonb_build_object`, bulk | 228,637 | **168.0 ms** | 656.9 ms | 655.8 ms | 0.26 |
| q5 | order with its lines (lateral `json_agg`), page | 113 | **1.6 ms** | 2.7 ms | 2.6 ms | 0.59 |
| q6 | order with its lines, bulk | 19,313 | **162.4 ms** | 220.2 ms | 216.5 ms | 0.74 |
| q7 | customer, orders, lines, page | 10 | **2.1 ms** | 2.8 ms | 2.8 ms | 0.75 |
| q8 | customer, orders, lines, bulk | 5,908 | **707.6 ms** | 730.6 ms | 737.7 ms | 0.97 |
| q9 | one `json_agg` of rows, page | 113 in one array | **0.6 ms** | 1.3 ms | 1.3 ms | 0.46 |
| q10 | one `json_agg` of rows, bulk | 150,000 in one array | 162.6 ms | **133.9 ms** | 136.5 ms | 1.21 |

`9f0f5764` (the suite's first run) built JSON a row at a time and ran each nested array as a lateral subquery per parent
row: 1.22× PostgreSQL's time. `66901a98` moved JSON objects and integer-keyed lateral `json_agg` subqueries into the
batch engine (0.59× PostgreSQL's time). Now (`c7c2ce59`, boost off, 2026-12-01) batch JSON formatting delegates to
Lexell's standard library `lib/json` (`json.ByteWriter` with speculative AVX2 quoting, zero-alloc integer/scaled-decimal
writers, and `json.writeJsonb`), cutting `q2` from 122.0 to **88.0 ms** (**5.0× faster** than PG), `q4` from 221.0 to
**168.0 ms** (**3.9× faster**), `q6` from 178.8 to **162.4 ms**, `q8` from 737.6 to **707.6 ms** (now ahead of PG's
730.6 ms), and `q10` from 183.0 to **162.6 ms**: **0.52×** PostgreSQL's time overall (**1.92× faster**, **2.99× less CPU**),
with **9 of 10 queries faster than PostgreSQL 18**. PostgreSQL plans none of these in parallel.

## Analytic queries (35 queries, 1M rows)

35 queries over 1M-row tables (scans, joins, groups, windows; median of 5 at 3.8 GHz with `cpu-boost off`, both servers pinned to CPUs 0–3).
The baseline columns (`LexDB`, `PG 1-core`, `PG 4-proc`) run strictly apples-to-apples with no materialized views:
LexDB's total CPU is **0.35** of PostgreSQL's on one core (geometric mean, **2.89× less CPU**; wall **0.35**), and its wall time
is **0.59** of PostgreSQL's on four processes (**1.70× faster** geomean, summed **3,249 ms** vs **4,770 ms**); **35 of 35** are ahead of PostgreSQL on one core
and **32 of 35** are level or ahead of PostgreSQL on four processes, including `filt_like` at **14 ms** (`0.38×` PG4),
`grp_int` at **14 ms** (`0.33×` PG4), `grp_text` at **19 ms** (`0.36×` PG4), `minmax_text` at **27 ms** (`0.52×` PG4),
`join_hash_agg` at **17 ms** (`0.40×` PG4), `join_text_agg` at **23 ms** (`0.59×` PG4), `join_text_rows` at **40 ms** (`0.38×` PG4),
and `join_text_group` at **27 ms** (`0.42×` PG4).

The rightmost column (`LexDB + MV`) runs the **exact same 35 unmodified queries** after creating four
general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_w_cube` 1,940 rows / 71.2 ms build,
`mv_w_join_d` 10 rows / 151.8 ms, `mv_w_join_cr` 17 rows / 49.9 ms, `mv_w_join_t` 1 row / 177.2 ms). Nine aggregate
and join-aggregate queries transparently rewrite onto those views with exact result parity, dropping to 3–4 ms
(0–1 ms server CPU; the remaining ~3 ms is `psql` process startup). After data load, inserting
1 / 100 / 1,000 new rows into `w` while keeping all four views live (`REFRESH FAST ON STATEMENT`) takes
**4.73 / 6.80 / 23.10 ms** (including `psql` startup and durable commit), whereas PostgreSQL 18 requires
**701.4 ms** (1-core) or **243.2 ms** (4-proc) to `REFRESH MATERIALIZED VIEW` all four views after any write.

| query | LexDB wall | PG 1-core wall | LexDB / PG1 | LexDB CPU | PG1 CPU | CPU ratio | PG 4-proc wall | LexDB / PG4 | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `scan2` | 136 ms | 180 ms | 0.76 | 66 ms | 100 ms | 0.66 | 182 ms | 0.75 | 110 ms |
| `scan3` | 199 ms | 266 ms | 0.75 | 93 ms | 160 ms | 0.58 | 266 ms | 0.75 | 158 ms |
| `scan9` | 640 ms | 670 ms | 0.96 | 313 ms | 310 ms | 1.01 | 677 ms | 0.95 | 507 ms |
| `filt1pct` | 20 ms | 49 ms | 0.41 | 14 ms | 50 ms | 0.28 | 26 ms | 0.77 | 18 ms |
| `filt10pct` | 40 ms | 72 ms | 0.56 | 24 ms | 60 ms | 0.40 | 75 ms | 0.53 | 33 ms |
| `filt_like` | 14 ms | 100 ms | 0.14 | 9 ms | 100 ms | 0.09 | 37 ms | 0.38 | 12 ms |
| `filt_agg` | 15 ms | 54 ms | 0.28 | 14 ms | 60 ms | 0.23 | 26 ms | 0.58 | 14 ms |
| `expr_int` | 184 ms | 269 ms | 0.68 | 82 ms | 160 ms | 0.51 | 271 ms | 0.68 | 147 ms |
| `expr_mix` | 458 ms | 533 ms | 0.86 | 310 ms | 380 ms | 0.82 | 536 ms | 0.85 | 369 ms |
| `expr_agg` | 16 ms | 71 ms | 0.23 | 29 ms | 70 ms | 0.41 | 30 ms | 0.53 | **3 ms** |
| `sort_all` | 147 ms | 516 ms | 0.28 | 79 ms | 440 ms | 0.18 | 523 ms | 0.28 | 119 ms |
| `sort_lim` | 7 ms | 111 ms | 0.06 | 3 ms | 110 ms | 0.03 | 40 ms | 0.17 | 6 ms |
| `count` | 4 ms | 44 ms | 0.09 | 1 ms | 40 ms | 0.03 | 21 ms | 0.19 | **3 ms** |
| `grp_int` | 14 ms | 119 ms | 0.12 | 26 ms | 120 ms | 0.22 | 42 ms | 0.33 | **3 ms** |
| `grp_text` | 19 ms | 160 ms | 0.12 | 41 ms | 160 ms | 0.26 | 53 ms | 0.36 | **4 ms** |
| `minmax_text` | 27 ms | 163 ms | 0.17 | 63 ms | 170 ms | 0.37 | 52 ms | 0.52 | **4 ms** |
| `distinct` | 51 ms | 120 ms | 0.42 | 47 ms | 120 ms | 0.39 | 42 ms | 1.21 | 41 ms |
| `distinct2` | 98 ms | 142 ms | 0.69 | 94 ms | 140 ms | 0.67 | 49 ms | 2.00 | 79 ms |
| `idx_range1k` | 5 ms | 11 ms | 0.45 | 1 ms | 10 ms | 0.10 | 10 ms | 0.50 | 5 ms |
| `idx_range100k` | 47 ms | 56 ms | 0.84 | 32 ms | 40 ms | 0.80 | 55 ms | 0.85 | 39 ms |
| `idx_range_agg` | 25 ms | 34 ms | 0.74 | 21 ms | 30 ms | 0.70 | 28 ms | 0.89 | 22 ms |
| `pk_range100k` | 26 ms | 39 ms | 0.67 | 11 ms | 20 ms | 0.55 | 39 ms | 0.67 | 21 ms |
| `pk_point20k` | 481 ms | 806 ms | 0.60 | 440 ms | 530 ms | 0.83 | 834 ms | 0.58 | 389 ms |
| `join_hash_agg` | 17 ms | 120 ms | 0.14 | 26 ms | 120 ms | 0.22 | 42 ms | 0.40 | **3 ms** |
| `join_hash_rows` | 29 ms | 78 ms | 0.37 | 29 ms | 70 ms | 0.41 | 77 ms | 0.38 | 25 ms |
| `join_lookup_agg` | 91 ms | 102 ms | 0.89 | 86 ms | 100 ms | 0.86 | 39 ms | 2.33 | **3 ms** |
| `sub_in` | 15 ms | 63 ms | 0.24 | 18 ms | 60 ms | 0.30 | 28 ms | 0.54 | 13 ms |
| `sub_exists` | 15 ms | 62 ms | 0.24 | 18 ms | 60 ms | 0.30 | 28 ms | 0.54 | 13 ms |
| `sub_corr_sel` | 109 ms | 187 ms | 0.58 | 93 ms | 190 ms | 0.49 | 188 ms | 0.58 | 91 ms |
| `window` | 113 ms | 184 ms | 0.61 | 94 ms | 170 ms | 0.55 | 114 ms | 0.99 | 102 ms |
| `join_hash_sort` | 59 ms | 141 ms | 0.42 | 56 ms | 130 ms | 0.43 | 64 ms | 0.92 | 49 ms |
| `join_text_agg` | 23 ms | 108 ms | 0.21 | 57 ms | 110 ms | 0.52 | 39 ms | 0.59 | **3 ms** |
| `join_text_rows` | 40 ms | 105 ms | 0.38 | 42 ms | 90 ms | 0.47 | 104 ms | 0.38 | 33 ms |
| `join_text_group` | 27 ms | 208 ms | 0.13 | 71 ms | 210 ms | 0.34 | 65 ms | 0.42 | **3 ms** |
| `join_left_rows` | 38 ms | 70 ms | 0.54 | 21 ms | 50 ms | 0.42 | 68 ms | 0.56 | 31 ms |
| **geomean** | | | **0.35** | | | **0.35** | | **0.59** | **0.20 / 0.32** |

## Materialized views (1M rows)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../charts/lexdb-mv-skip-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="../charts/lexdb-mv-skip-light.svg">
  <img alt="LexDB incremental materialized view FAST updates vs PostgreSQL 18 REFRESH and MV/skipping index query speedups" src="../charts/lexdb-mv-skip-light.svg">
</picture>

Direct comparison against PostgreSQL 18 on a 1,000,000-row table (`ev`: 100 groups, 1,000 subgroups,
50,000 distinct user IDs), pinned to CPUs 0–3, `cpu-boost off`, server-side `psql \timing` (median of 5 for LexDB,
median of 3 for PG). PostgreSQL has only full `REFRESH MATERIALIZED VIEW [CONCURRENTLY]`, whereas LexDB maintains
[materialized views](materialized-views.md) incrementally in O(Δ) (including composable HyperLogLog++ / t-digest sketches,
cascading multi-level DAGs, and sharded append-only `ON QUERY COMPUTATION` delta trees):

| workload (1M base rows) | Initial build (LexDB / PG) | LexDB `FAST` (1 / 100 / 1,000 rows) | PG 18 `REFRESH` (1-core) | PG 18 `REFRESH` (4-proc) | LexDB query rewrite (base → MV) |
|---|---:|---:|---:|---:|---:|
| Grouped rollup (`COUNT`, `SUM`, `AVG`, `MIN`, `MAX`) | **57.1** / 66.4 ms | **0.50 / 1.18 / 3.63 ms** | 143.7 ms | 58.9 ms (`CONCURRENTLY`: 59.5 ms) | 9.54 → **0.18 ms** (53×) |
| Sketch rollup (`APPROX_COUNT_DISTINCT` + `APPROX_PERCENTILE` vs PG `COUNT(DISTINCT)` + `PERCENTILE_CONT`) | **210.0** / 431.6 ms | **0.49 / 4.35 / 6.77 ms** | 360.2 ms | 359.7 ms | 228.50 → **0.55 ms** (415×) |
| 3-level cascading DAG (`ev → mv_l1 → mv_l2 → mv_l3`) | **20.0 ms** | **0.45 / 1.82 / 9.25 ms** | 134.3 ms | 133.9 ms | `mv_l3` read: **0.07 ms** |

Hot-key concurrent writes (16 clients × 100 durable autocommit `INSERT`s across 10 shared groups, `LEXDB_MV_FOLD=off`):

| mode | commits/s | errors | live read / fold |
|---|---:|---:|---|
| Plain table (no MV) | 26,950/s | 0 | — |
| `FAST ON STATEMENT` (synchronous in-place) | 19,858/s | 0 | base tree always folded |
| `ON QUERY COMPUTATION` (`refresh = 'realtime'` sharded delta tree) | 23,367/s | 0 | 1.40 ms merge-on-read; 7.49 ms `REFRESH FAST` fold (1,600 deltas) |

## OLTP

### `pgbench` (1M rows)

Prepared statements over Unix sockets, 1M rows, median of three 10 s rounds (two runs for replicas and commit latency), at a fixed clock (`cpu-boost off`, 3.8 GHz):

| | LexDB | PostgreSQL | LexDB / PostgreSQL |
|---|---:|---:|---:|
| point selects, 1 client | 82,842/s | 64,291/s | 1.29 |
| point selects, 8 / 32 clients, one process | 169,160 / 163,735/s | 353,661 / 321,258/s | 0.48 / 0.51 |
| point selects, 32 clients, three read replicas | 474,568–479,828/s | 321,258/s | 1.48–1.49 |
| updates, 1 / 8 / 32 clients (a durable commit each) | 3,979 / 18,087 / 66,677/s | 1,605 / 6,720 / 25,044/s | 2.48 / 2.69 / 2.66 |

On single-process point selects, LexDB uses half PostgreSQL's server CPU per operation (5.89–6.09 µs vs 11.15–12.40 µs at 8–32 clients) and scales reads across cores with [read replica](replicas.md) processes, which follow the
master with a lag of **0.17–0.20 ms** at the median and **0.34–0.37 ms** at p99 under a mixed load
(**383,803–385,247/s** replica selects alongside **16,889–16,988/s** master updates). Commit latency
with 8 clients is **0.42 ms** at the median and **0.67–0.68 ms** at p99 (p99.9 **3.74–3.77 ms**, max **28.40–29.09 ms**).
On the five 1M-row aggregates in `vspg.sh` (median of 3 rounds), LexDB runs in **0.5 / 7.5 / 10.4 / 8.5 / 8.4 ms** against PostgreSQL 4-proc **17.5 / 31.2 / 26.7 / 44.0 / 36.3 ms** (**2.6–35× faster** on all five).

### `sysbench` OLTP (1M rows)

`bench/sysbench/run.sh`: sysbench 1.0.20, 4 tables × 250,000 rows (`sbtest1..4` with secondary index `k_i`),
prepared statements (`--db-ps-mode=auto`), Unix sockets, 10 s per run at a fixed clock (`cpu-boost off`),
servers on CPUs 0–3 and client on CPUs 4–7 and 12–15. Both servers run durable (`fsync` and `synchronous_commit` on).
LexDB's two isolation levels are shown for `oltp_read_write`: `READ COMMITTED`, its default (as PostgreSQL's), and
`SERIALIZABLE`. PostgreSQL runs at its default `READ COMMITTED`.

LexDB (1 process) vs PostgreSQL 18 (4 cores):

| workload | threads | LexDB TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio | LexDB err | PG err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 74,773 | 65,124 | 1.15 | 0.01 | 0.02 | 13.1 | 10.1 | 1.30 | 0 | 0 |
| `oltp_point_select` | 8 | 144,767 | 369,540 | 0.39 | 0.06 | 0.03 | 6.9 | 10.7 | 0.64 | 0 | 0 |
| `oltp_point_select` | 32 | 141,809 | 334,053 | 0.42 | 0.23 | 0.15 | 7.0 | 11.9 | 0.59 | 0 | 0 |
| `oltp_read_only` | 1 | 2,440 | 2,418 | 1.01 | 0.72 | 0.43 | 398.8 | 326.2 | 1.22 | 0 | 0 |
| `oltp_read_only` | 8 | 3,816 | 11,547 | 0.33 | 2.39 | 0.80 | 260.8 | 341.0 | 0.76 | 0 | 0 |
| `oltp_read_only` | 32 | 3,703 | 10,241 | 0.36 | 9.22 | 4.18 | 269.0 | 389.9 | 0.69 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 1 | 1,178 | 829 | 1.42 | 0.97 | 1.32 | 652.6 | 565.8 | 1.15 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 8 | 1,609 | 4,082 | 0.39 | 8.28 | 2.22 | 620.8 | 607.1 | 1.02 | 3,681 | 14 |
| `oltp_read_write` (`SERIALIZABLE`) | 32 | 1,004 | 5,553 | 0.18 | 75.82 | 8.28 | 993.1 | 690.3 | 1.44 | 10,899 | 66 |
| `oltp_read_write` (`READ COMMITTED`) | 1 | 1,160 | 829 | 1.40 | 0.94 | 1.32 | 666.7 | 565.8 | 1.18 | 0 | 0 |
| `oltp_read_write` (`READ COMMITTED`) | 8 | 1,848 | 4,082 | 0.45 | 4.91 | 2.22 | 539.2 | 607.1 | 0.89 | 0 | 14 |
| `oltp_read_write` (`READ COMMITTED`) | 32 | 1,979 | 5,553 | 0.36 | 18.28 | 8.28 | 506.1 | 690.3 | 0.73 | 0 | 66 |
| `oltp_write_only` | 1 | 2,698 | 1,326 | 2.03 | 0.44 | 0.80 | 194.2 | 200.4 | 0.97 | 0 | 0 |
| `oltp_write_only` | 8 | 8,902 | 5,964 | 1.49 | 1.58 | 1.39 | 112.8 | 152.4 | 0.74 | 0 | 28 |
| `oltp_write_only` | 32 | 8,340 | 18,505 | 0.45 | 9.06 | 2.35 | 120.4 | 137.4 | 0.88 | 0 | 318 |
| `oltp_update_index` | 1 | 3,498 | 1,501 | 2.33 | 0.39 | 0.70 | 105.9 | 138.5 | 0.76 | 0 | 0 |
| `oltp_update_index` | 8 | 17,124 | 5,882 | 2.91 | 0.62 | 1.96 | 44.2 | 82.8 | 0.53 | 0 | 0 |
| `oltp_update_index` | 32 | 33,294 | 20,992 | 1.59 | 1.30 | 2.22 | 30.1 | 55.0 | 0.55 | 0 | 0 |
| `oltp_update_non_index` | 1 | 4,022 | 1,381 | 2.91 | 0.28 | 0.80 | 64.1 | 139.2 | 0.46 | 0 | 0 |
| `oltp_update_non_index` | 8 | 18,675 | 5,898 | 3.17 | 0.46 | 1.96 | 27.0 | 70.5 | 0.38 | 0 | 0 |
| `oltp_update_non_index` | 32 | 58,138 | 23,015 | 2.53 | 0.68 | 1.55 | 17.2 | 48.6 | 0.35 | 0 | 0 |

LexDB (3 read replicas, 4 processes) vs PostgreSQL 18 (4 cores) — read workloads:

| workload | threads | LexDB 3-rep TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 77,174 | 65,124 | 1.19 | 0.01 | 0.02 | 12.9 | 10.1 | 1.28 |
| `oltp_point_select` | 8 | 379,660 | 369,540 | 1.03 | 0.04 | 0.03 | 7.9 | 10.7 | 0.73 |
| `oltp_point_select` | 32 | 431,320 | 334,053 | 1.29 | 0.09 | 0.15 | 6.9 | 11.9 | 0.58 |
| `oltp_read_only` | 1 | 2,792 | 2,418 | 1.15 | 0.37 | 0.43 | 356.1 | 326.2 | 1.09 |
| `oltp_read_only` | 8 | 9,956 | 11,547 | 0.86 | 1.70 | 0.80 | 299.7 | 341.0 | 0.88 |
| `oltp_read_only` | 32 | 10,931 | 10,241 | 1.07 | 3.55 | 4.18 | 273.4 | 389.9 | 0.70 |

## Bulk loads

`\copy`, median of 3, fixed clock (`cpu-boost off`, 3.8 GHz):

| workload | LexDB | PostgreSQL 18 | LexDB / PG | LexDB peak RSS |
|---|---:|---:|---:|---:|
| narrow, 1M rows | 0.30 s | 0.71 s | 0.42 | 225 MB |
| wide, 1M rows | 1.30 s | 2.27 s | 0.57 | 619 MB |
| wide + 2 secondary indexes, 1M rows | 2.26 s | 5.72 s | 0.40 | 1,029 MB |
| wide, no primary key, 1M rows | 1.35 s | 1.71 s | 0.79 | 658 MB |
| narrow, 10M rows | 3.18 s | 8.01 s | 0.40 | 2,104 MB |

## Property graphs (SQL/PGQ)

11 social-graph queries (`G1`–`G11`: 1–4 hop traversals, full-graph aggregations, filtered multi-hop joins, triangle counting, point-to-point and single-source shortest paths) over 100k vertices and 1.1M edges, warm median of 5, single core / single thread (`cpu-boost off`, 3.8 GHz), exact result parity across all four engines (11/11). See [property-graphs.md](property-graphs.md) for the full query-by-query table, cold vs warm shortest-path latencies, and execution engine architecture.

| Metric (11 queries, 1 core / 1 thread) | LexDB | PostgreSQL 18 | DuckDB 2.0 + DuckPGQ | Kùzu 0.11.3 |
|---|---:|---:|---:|---:|
| Sum of all 11 queries | **487.6 ms** | 5,660.5 ms | 962.2 ms | 1,367.4 ms |
| Geometric mean (LexDB / peer) | — | **0.13× (7.57× faster)** | **0.34× (2.97× faster)** | **0.18× (5.68× faster)** |
| 5-hop shortest path (`G10`) | **0.44 ms** (`0.72 ms` cold) | 1,080.53 ms | 61.89 ms | 40.59 ms |
| Single-source shortest paths (`G11`, 2k targets) | **6.00 ms** (`22.91 ms` cold) | 1,263.90 ms | 64.31 ms | 48.26 ms |
| Full-graph 1M-edge triangles (`G9`) | **213.10 ms** | 1,813.83 ms | 518.85 ms | 521.31 ms |

## True disk-cold benchmarks (`drop_caches=3`)

The tables above measure **warm** operation (both buffer pools and Linux OS page cache populated). To isolate **true disk-cold I/O** on NVMe (`btrfs` over LUKS), each server was stopped, `sudo -n /usr/local/sbin/drop-caches` (`sync` + `echo 3 > /proc/sys/vm/drop_caches`) was executed, and a fresh server instance was started before **every** single query trial (median of 3 cold runs per query at fixed 3.8 GHz, `cpu-boost off`, pinned identically to the warm runs):

| Cold suite (OS cache flushed per trial) | LexDB (warm → cold) | PostgreSQL 18 (warm → cold) | Cold ratio (LexDB / PG) | Notes |
|---|---:|---:|---:|---|
| **TPC-H SF1** (22 queries, 4c vs 4p) | `3.11 s` → **12.48 s** *(4.01×)* | `9.23 s` → 39.86 s *(4.32×)* | **0.31×** (**3.19× faster**, `0.41×` geomean, **18/22** faster) | Compact single-file `data.lxdb` + parallel 1–2 MiB slab `io_uring` read-ahead + lazy `cdir`: `q20` **355.5 vs 5,943.7 ms** (**16.7×**), `q17` **153.0 vs 1,562.2 ms** (**10.2×**), `q18` **455.8 vs 3,890.0 ms** (**8.5×**), `q7` **622.2 vs 3,587.2 ms** (**5.8×**), `q9` **835.3 vs 4,731.4 ms** (**5.7×**), `q3` **702.0 vs 3,571.4 ms** (**5.1×**) |
| **ClickBench 1M** (43 queries, 4c vs 4p) | `4.21 s` → **18.97 s** *(4.51×)* | `11.40 s` → 21.83 s *(1.91×)* | **0.87×** (**1.15× faster**, `0.91×` geomean, **26/43** faster) | Improved **1.85×** from `35.18 s` via `runAcross` 1–2 MiB slab `io_uring` read-ahead, zero-allocation `CheckDecode`, `par.map` `decodeChunks`, lazy `cdir` (`scanLeavesRaw`/`WarmRaw`), and `IoBufPool` reuse; wins 26/43 cold (`q28` **474.0 vs 1,319.9 ms** [**2.78×**], `q32` **496.3 vs 1,057.0 ms** [**2.13×**], `q9` **424.7 vs 734.0 ms** [**1.73×**]) |
| **ClickBench + 3 skipping indexes** (`q19`–`q23`, 4c) | `349–573 ms` *(no index, cold)* → `744–1,486 ms` | — | 2.1–2.9× the cold scan without them | The first query after a restart reads every block and builds the summaries of the index it uses: none are kept on disk (a page's number is reused once freed, so a summary kept by it can describe rows no longer there). Warm `8.4–80.4 ms`. 2026-12-01 |
| **Social Graph 11q** (`G1`–`G11`, 1c) | `487.6 ms` → **875.8 ms** *(1.80×)* | `5,661 ms` → 8,151 ms *(1.44×)* | **0.11×** (**9.31× faster**, `0.14×` geomean, **11/11** faster) | LexDB wins every query cold: `G1` **1.79 vs 9.22 ms**, `G2` **3.89 vs 12.68 ms**, `G10` **20.51 vs 1,404.40 ms** (**68.5×**), `G11` **68.97 vs 1,662.51 ms** (**24.1×**), `G8` **192.74 vs 1,325.97 ms** (**6.9×**), `G9` **261.06 vs 2,279.09 ms** (**8.7×**) |
| **JSONBench 1M / 10M** (5 queries, 1c vs 4p) | `0.88 s` → **2.79 s** / `9.72 s` → **29.33 s** | `1.98 s` → 21.21 s / `16.36 s` → 179.02 s | **0.13× / 0.16×** (**7.60× / 6.10× faster**, **5/5** both) | Q2 reads its index alone: **0.23 vs 6.24 s** (1M), **2.77 vs 65.72 s** (10M); a compressed table **2.25 s / 24.29 s** ([JSON](#json)) |
| **Star-schema joins** (`J1`–`J6`, 1c) | `0.70–78.15 ms` → `153.2–196.3 ms` | `0.18–48.9 ms` → **5.9–70.0 ms** (PG4) | 2.23–25.8× vs PG4 | Measured 2026-11-28, when skipping-index summaries were kept on disk; not re-measured since |

## Not measured in this run

- **SQL Server** against LexDB: its container was not running for this run.
- **Oracle** comparison: dropped for now, to be added back later.
