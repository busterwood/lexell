# LexDB performance

Measured on 8 December 2026 on `main` at `ba516ba6` (with warm `TPC-H SF1` and `ClickBench 1M` refreshed on 25 December 2026 on `main` at `67b28504` using Worker Cells and the single-engine vectorized pipeline, `11.8 MB` `-O` binary / `11.13 MB` `.text`) across every suite at a fixed CPU clock (`cpu-boost off`, 3.8 GHz) with Tracker/LocalSearch indexing disabled and `LXL_HASH_SEED=42`. All warm and disk-cold LexDB suites (`TPC-H SF1`, `ClickBench 1M`, `ClickBench + 8 MVs`, `ClickBench + 3 skipping indexes`, `Star-Schema Joins`, `35 Analytic Queries + 4 MVs`, `Dedicated MVs`, `pgbench` OLTP + 3-replica scaling + commit latency, `sysbench` OLTP, bulk `\copy`, `JSONBench 1M/10M`, `JSON output`, `JSON needle`, `Social Graph 11q`, and `LDBC LSQB SF0.1/SF1`) were freshly measured on `main`, alongside fresh PostgreSQL 18.6 3.8 GHz runs on `TPC-H SF1`, `ClickBench 1M`, `Star-Schema Joins`, `35 Analytic Queries + 4 MVs`, `Dedicated MVs`, `JSON output`, `pgbench`, and bulk `\copy` (existing 3.8 GHz PostgreSQL 18.6 baselines on the same machine for `sysbench`, `JSONBench`, Property Graphs, and cold TPC-H/ClickBench/Social Graph totals). Every number compares LexDB directly against **PostgreSQL 18.6** on the same machine, data, disk, and transport.

For a high-level introduction to LexDB's architecture, features, and performance highlights, see [LEXDB.md](../../../LEXDB.md). For the full historical benchmark log, test rules, and reproduction scripts, see [design/lexdb-benchmarks.md](../../design/lexdb-benchmarks.md). For Lexell compiler, language, HTTP server, and CLI benchmarks, see [PERFORMANCE.md](../../../PERFORMANCE.md).

## Test environment and rules

- **Host:** AMD Ryzen 7 8745HS (8 cores, 16 threads), 46 GB RAM, Linux 7.2 (Arch).
- **Reference:** PostgreSQL 18.6, sysbench 1.0.20, `pgbench` from PostgreSQL 18.6.
- **Worker Cells vs. historical pool:** Warm `TPC-H SF1` and `ClickBench 1M` below are freshly measured on `main` (`67b28504`) using Worker Cells; `35 Analytic Queries` and disk-cold analytical totals retain the earlier legacy-pool measurements.
- **Pinning & core budget:** Both servers are pinned to the same four physical cores (CPUs 0–3, SMT siblings idle), with clients on CPUs 4–7 and 12–15. PostgreSQL's parallel queries are capped at four processes — matching LexDB's four-core replica shape (one master process plus three read replicas) and legacy analytical worker pool.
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
| **TPC-H SF1** (22 queries, 4 cores via Worker Cells) | **4,509 ms** *(7,790 ms CPU)* | 8,926 ms (4 proc) *(15,207 ms 1c CPU)* | **1.98× faster** than 4-proc PG (`0.59` geomean, 15/22 faster; `q1` **183 ms** — **4.71×**, `q6` **106 ms** — **1.95×**, `q9` **315 ms** — **2.41×**, `q18` **90 ms** — **33.3×**); **1.95× less total CPU** (`0.47` geomean) |
| **ClickBench 1M** (43 queries, 105 cols, 4 cores via Worker Cells) | **4,961 ms** *(9,487 ms CPU)* | 11,474 ms (4 proc) *(23,171 ms 1c CPU)* | **2.31× faster** than 4-proc PG (**42/43** faster, `0.52` geomean, no MVs); **2.44× less total CPU** (`0.35` geomean) |
| **ClickBench 1M + 8 MVs** (unmodified queries, 1 core) | **0.43–84.36 ms** *(21 rewritten)* | 22,261 ms (1 core) / 11,474 ms (4 proc) | 21 of 43 queries transparently rewritten (`0.022` rewritten / `0.103` all 43 geomean vs PG4); 1 / 100 live INSERT: **4.16 / 9.65 ms** |
| **ClickBench 1M + 3 skipping indexes** | 212.2–2,819.1 ms | — | Regressed after `2ed41259` persistent skipping (`q19` 212.2 ms, `q22` 731.8 ms, `q20`/`q21`/`q23` 2,801–2,819 ms from leaf re-summarization when chunks skip) |
| **Selective star-schema joins** (1M fact rows, 6 patterns, 1 core) | **1.63–90.35 ms** | 0.24–76.49 ms (1 core) / 0.24–49.64 ms (4 proc) | `J6` **1.63 ms** (**15.2×** PG4), `J5` **46.65 ms** (**1.77×** PG1); `J1`/`J2`/`J4` at `49.4–83.0 ms` under `2ed41259` |
| **35 Analytic Queries** (1M rows, 4 cores via legacy) | **`0.36×` CPU / `0.61×` wall** | 1 core / 4 proc | **2.76× less total CPU** than 1-core PG (**35/35** ahead of PG1 on wall, `0.37` geomean); **1.64× faster** geomean wall than 4-proc PG (**31/35** level or ahead; summed 3,401 vs 4,858 ms) |
| **Materialized view maintenance** (1M rows, 1 row) | **0.47–0.83 ms** (`FAST`) | 61–418 ms (`REFRESH`) | **73–884× faster** incremental updates; sketch MV build **200 vs 428 ms**; hot-key `realtime` **21,885 commits/s** |
| **Durable OLTP updates** (1–32 clients) | up to **65.2k/s** (`pgbench`) / **56.6k/s** (`sysbench`) | 23.4k/s / 23.0k/s | **2.69–2.79×** (`pgbench`); **2.46–3.25×** (`sysbench` non-index); **1.51–2.81×** (`sysbench` indexed) |
| **Point selects (3 read replicas, 32 clients)** | **470–472k/s** (`pgbench`) / **424.7k/s** (`sysbench`) | 325.1k/s / 334.1k/s (4 cores) | **1.45×** (`pgbench`, half the CPU/op); **1.27×** (`sysbench`, 41% less CPU); replica lag **0.18–0.19 ms** p50 / **1.13–1.84 ms** p99 |
| **JSONBench 1M** (5 queries over one `JSONB` column) | **0.84 s** wall, 1 core | 1.98 s (4 proc); 2.28 s (1 core) | **2.37× faster** than 4-proc PG, **2.73×** than 1-core PG; **5/5** queries ahead of both; disk-cold **6.62×** ([JSON](#json)) |
| **JSONBench 10M** | **9.33 s** wall, 1 core | 16.36 s (4 proc); 23.37 s (1 core) | **1.75×** / **2.51×**; 4/5 ahead of 4-proc PG (Q3 1.30×); disk-cold **5.48×** |
| **JSON output** (10 queries building JSON from TPC-H SF1) | 0.5–2.1 ms pages, 89–737 ms bulk | 1.3–2.8 ms, 169–727 ms (1 core) | **0.51×** PG's time (geomean, **1.96× faster**), **9/10** level or ahead: bulk rows and objects **4.0–5.0× faster**; one 150,000-row array 1.11× slower ([JSON output](#json-output-tpc-h-sf1)) |
| **Bulk `\copy` loads** (5 cases, 1M–10M rows) | 0.37–3.53 s | 0.71–7.64 s | **1.36–2.41× faster** (`0.42–0.73×`) on all 5 workloads (`215–2,097 MB` peak RSS) |
| **Property graphs — LDBC LSQB SF1** (9 queries, 22.2M edges, 1 core) | **7.13 s** (`97 ms` Q6 / `768 ms` Q1 / `1,359 ms` Q9) | 98.1 s (PG1, 8/9) / 4.56 s (DuckPGQ+FK) / 105.0 s (Kùzu) / 156.0 s (Neo4j CE) | **#2 overall behind in-memory DuckPGQ+FK; #1 disk-backed DB** — geomean **9.27×** vs PG1, **4.52×** vs Kùzu (**14.72×** total), **17.89×** vs Neo4j CE (**21.88×** total); **#1 of all 5** on `Q6` (**5.84×** DuckPGQ+FK) & `Q9` ([full report](property-graphs.md#benchmark-2-ldbc-lsqb-sf01-and-sf1-5-engines)) |
| **Property graphs — social suite** (11 queries, 1.1M edges, 1 core) | **451.2 ms** (`0.41 ms` G10 / `6.04 ms` G11 / `199.7 ms` G9) | 5,661 ms (PG1) / 962 ms (DuckPGQ) / 1,367 ms (Kùzu) | **Fastest total time of all 4** (**2.13×** DuckPGQ, **3.03×** Kùzu, **12.55×** PG1); geomean **8.09×** vs PG1, **3.18×** vs DuckPGQ, **6.08×** vs Kùzu ([full report](property-graphs.md#benchmark-1-social-network-graph-suite-11-queries-11m-edges)) |

PostgreSQL is ahead on single-process multi-thread reads (before adding replicas) and multi-statement read-write blocks.

## TPC-H derived (SF1)

22 queries, SF1, warm, median of 3, at a fixed clock with boost off (`LXL_HASH_SEED=42`), both servers pinned to the same four physical cores (CPUs 0–3; LexDB parallelizes large columnar scans, probes, and aggregations across the 4-core Worker Cells pool, while PostgreSQL runs with up to 4 parallel processes). Wall time is compared strictly **4 cores vs 4 cores**; total server CPU time (summed across all LexDB threads) is compared against single-core PostgreSQL's CPU time. Every result is checked against PostgreSQL's (22/22 exact match):

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) |
|---|---:|---:|---:|
| all 22 queries, summed (wall) | **4,509 ms** | 8,926 ms | **0.51** (**1.98× faster**) |
| geometric mean (wall, 4c vs 4p) | | | **0.59** |
| queries level or faster than 4-proc PG | **15 of 22** | | |
| total server CPU vs PG 1-core CPU | **7,790 ms** | 15,207 ms *(1c)* | **0.51** (**1.95× less CPU**, geomean **0.47**) |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|
| q1 | 182.5 ms | 859.0 ms | 0.21 | 1,266.1 ms | 3,305.1 ms | 0.38 |
| q2 | 42.5 ms | 135.3 ms | 0.31 | 42.2 ms | 157.6 ms | 0.27 |
| q3 | 375.5 ms | 368.0 ms | 1.02 | 441.2 ms | 597.8 ms | 0.74 |
| q4 | 111.3 ms | 108.0 ms | 1.03 | 110.6 ms | 224.8 ms | 0.49 |
| q5 | 129.7 ms | 181.4 ms | 0.71 | 129.1 ms | 346.1 ms | 0.37 |
| q6 | 105.9 ms | 206.5 ms | 0.51 | 208.4 ms | 318.1 ms | 0.66 |
| q7 | 259.7 ms | 293.9 ms | 0.88 | 376.8 ms | 618.6 ms | 0.61 |
| q8 | 150.9 ms | 150.4 ms | 1.00 | 150.3 ms | 259.0 ms | 0.58 |
| q9 | 308.6 ms | 760.0 ms | 0.41 | 480.2 ms | 1,780.3 ms | 0.27 |
| q10 | 223.4 ms | 170.0 ms | 1.31 | 222.1 ms | 436.4 ms | 0.51 |
| q11 | 46.9 ms | 63.1 ms | 0.74 | 46.6 ms | 66.8 ms | 0.70 |
| q12 | 201.6 ms | 260.7 ms | 0.77 | 523.5 ms | 911.3 ms | 0.57 |
| q13 | 494.0 ms | 802.9 ms | 0.62 | 1,174.8 ms | 813.0 ms | 1.45 |
| q14 | 918.1 ms | 97.9 ms | 9.38 | 1,321.4 ms | 169.0 ms | 7.82 |
| q15 | 150.7 ms | 331.7 ms | 0.45 | 150.5 ms | 356.8 ms | 0.42 |
| q16 | 188.5 ms | 104.6 ms | 1.80 | 186.3 ms | 274.2 ms | 0.68 |
| q17 | 22.8 ms | 554.3 ms | 0.04 | 22.7 ms | 580.6 ms | 0.04 |
| q18 | 88.7 ms | 2,986.4 ms | 0.03 | 297.2 ms | 2,809.9 ms | 0.11 |
| q19 | 29.0 ms | 41.6 ms | 0.70 | 28.9 ms | 60.2 ms | 0.48 |
| q20 | 28.9 ms | 128.0 ms | 0.23 | 28.7 ms | 160.9 ms | 0.18 |
| q21 | 407.6 ms | 272.7 ms | 1.49 | 539.8 ms | 866.2 ms | 0.62 |
| q22 | 42.3 ms | 49.4 ms | 0.86 | 42.1 ms | 93.9 ms | 0.45 |
| **sum** | **4,509.1 ms** | **8,925.8 ms** | **0.51** | **7,789.8 ms** | **15,206.6 ms** | **0.51** |
| **geomean** | | | **0.59** | | | **0.47** |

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

The final column (`LexDB + MV`) shows the 21 unmodified queries transparently rewritten onto eight general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_hits_adv` 6 rows / 269.0 ms build, `mv_hits_counter` 7 rows / 162.2 ms, `mv_hits_region_user` 80,309 rows / 365.3 ms, `mv_hits_mobile` 2,522 rows / 86.6 ms, `mv_hits_search` 28,357 rows / 195.8 ms, `mv_hits_url` 275,494 rows / 1,285.4 ms, `mv_hits_ip` 68,330 rows / 350.2 ms, `mv_hits_minute` 4,346 rows / 370.3 ms; total build 3.08 s), exercising exact `COUNT(DISTINCT)` rollups (`q4`, `q8`–`q11`, `q13`), wide (`>512`-byte) hashed group keys (`q12`–`q14`, `q20`, `q33`, `q34`), and functionally dependent exact-grain `GROUP BY` matching (`q34`, `q35`). All 21 rewritten queries were verified against `query_rewrite_enabled = off` (19 bit-for-bit identical; `q10` and `q11` match exact counts with tie-breaking at equal counts). After data load, inserting 1 / 100 new `hits` rows while maintaining all 8 views live (`REFRESH FAST ON STATEMENT`) takes **4.16 / 9.65 ms**.

| | LexDB (4 cores) | PostgreSQL (4 processes) | Ratio (LexDB / PG) | LexDB + 8 MVs (1c, 21 rewritten) |
|---|---:|---:|---:|---:|
| all 43 queries, summed (wall) | **4,961 ms** | 11,474 ms | **0.43** (**2.31× faster**) | *(see per-query rewritten latencies below)* |
| geometric mean (wall, 4c vs 4p) | | | **0.52** | **0.022** *(21 rewritten)* / **0.103** *(all 43)* vs PG4 |
| queries faster than 4-proc PG | **42 of 43** | | | **42 of 43** *(21 rewritten)* |
| total server CPU vs PG 1-core CPU | **9,487 ms** | 23,171 ms *(1c)* | **0.41** (**2.44× less CPU**, geomean **0.35**) | |

| query | LexDB wall (4c) | PG 4-proc wall | LexDB / PG4 | LexDB total CPU | PG 1-core CPU | CPU ratio | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|
| q0 | 6.1 ms | 31.5 ms | 0.19 | 6.2 ms | 107.8 ms | 0.06 | **0.43 ms** |
| q1 | 88.5 ms | 96.4 ms | 0.92 | 88.2 ms | 345.0 ms | 0.26 | **0.44 ms** |
| q2 | 67.3 ms | 100.5 ms | 0.67 | 67.0 ms | 398.1 ms | 0.17 | **0.48 ms** |
| q3 | 48.8 ms | 71.4 ms | 0.68 | 48.7 ms | 271.2 ms | 0.18 | **0.60 ms** |
| q4 | 62.9 ms | 302.7 ms | 0.21 | 116.0 ms | 324.0 ms | 0.36 | **5.40 ms** |
| q5 | 71.5 ms | 418.2 ms | 0.17 | 161.5 ms | 440.9 ms | 0.37 | — |
| q6 | 64.0 ms | 72.8 ms | 0.88 | 179.1 ms | 268.7 ms | 0.67 | **0.46 ms** |
| q7 | 90.3 ms | 96.8 ms | 0.93 | 89.9 ms | 348.5 ms | 0.26 | **0.43 ms** |
| q8 | 71.9 ms | 514.0 ms | 0.14 | 145.3 ms | 535.5 ms | 0.27 | **2.92 ms** |
| q9 | 111.5 ms | 642.7 ms | 0.17 | 227.1 ms | 656.6 ms | 0.35 | **6.94 ms** |
| q10 | 77.8 ms | 98.7 ms | 0.79 | 117.2 ms | 350.0 ms | 0.33 | **0.64 ms** |
| q11 | 80.8 ms | 99.8 ms | 0.81 | 121.0 ms | 350.6 ms | 0.35 | **0.74 ms** |
| q12 | 86.0 ms | 109.0 ms | 0.79 | 142.5 ms | 370.2 ms | 0.38 | **9.23 ms** |
| q13 | 127.0 ms | 141.5 ms | 0.90 | 211.3 ms | 393.3 ms | 0.54 | **30.75 ms** |
| q14 | 93.0 ms | 348.1 ms | 0.27 | 159.8 ms | 370.4 ms | 0.43 | **11.50 ms** |
| q15 | 76.0 ms | 129.2 ms | 0.59 | 75.7 ms | 338.3 ms | 0.22 | **84.36 ms** |
| q16 | 95.7 ms | 451.4 ms | 0.21 | 294.9 ms | 474.7 ms | 0.62 | — |
| q17 | 151.5 ms | 161.7 ms | 0.94 | 150.9 ms | 457.2 ms | 0.33 | — |
| q18 | 363.0 ms | 645.6 ms | 0.56 | 998.7 ms | 666.0 ms | 1.50 | — |
| q19 | 76.9 ms | 69.7 ms | 1.10 | 76.7 ms | 253.8 ms | 0.30 | — |
| q20 | 87.7 ms | 102.0 ms | 0.86 | 87.2 ms | 380.5 ms | 0.23 | **82.75 ms** |
| q21 | 89.3 ms | 122.8 ms | 0.73 | 88.9 ms | 459.4 ms | 0.19 | — |
| q22 | 87.0 ms | 134.8 ms | 0.65 | 86.7 ms | 513.9 ms | 0.17 | — |
| q23 | 95.1 ms | 102.9 ms | 0.92 | 94.6 ms | 381.1 ms | 0.25 | — |
| q24 | 84.4 ms | 98.7 ms | 0.86 | 84.1 ms | 352.5 ms | 0.24 | — |
| q25 | 78.1 ms | 98.2 ms | 0.80 | 77.8 ms | 352.6 ms | 0.22 | — |
| q26 | 88.6 ms | 98.9 ms | 0.90 | 88.3 ms | 352.7 ms | 0.25 | — |
| q27 | 152.2 ms | 159.0 ms | 0.96 | 296.8 ms | 499.0 ms | 0.59 | **0.52 ms** |
| q28 | 151.6 ms | 1,039.2 ms | 0.15 | 347.4 ms | 4,195.8 ms | 0.08 | — |
| q29 | 53.3 ms | 335.8 ms | 0.16 | 53.0 ms | 887.4 ms | 0.06 | — |
| q30 | 151.8 ms | 363.9 ms | 0.42 | 214.7 ms | 385.3 ms | 0.56 | — |
| q31 | 116.2 ms | 386.0 ms | 0.30 | 200.1 ms | 408.2 ms | 0.49 | — |
| q32 | 138.0 ms | 1,022.0 ms | 0.14 | 659.1 ms | 1,038.3 ms | 0.63 | — |
| q33 | 177.2 ms | 483.9 ms | 0.37 | 548.1 ms | 502.8 ms | 1.09 | **38.06 ms** |
| q34 | 179.6 ms | 486.5 ms | 0.37 | 553.9 ms | 507.5 ms | 1.09 | **37.98 ms** |
| q35 | 105.7 ms | 155.4 ms | 0.68 | 348.4 ms | 417.2 ms | 0.84 | **4.54 ms** |
| q36 | 186.0 ms | 256.3 ms | 0.73 | 388.9 ms | 567.4 ms | 0.69 | — |
| q37 | 162.8 ms | 167.2 ms | 0.97 | 269.4 ms | 501.8 ms | 0.54 | — |
| q38 | 128.7 ms | 142.1 ms | 0.91 | 152.8 ms | 416.2 ms | 0.37 | — |
| q39 | 291.8 ms | 553.8 ms | 0.53 | 793.9 ms | 573.4 ms | 1.38 | — |
| q40 | 148.4 ms | 205.8 ms | 0.72 | 219.4 ms | 640.2 ms | 0.34 | — |
| q41 | 145.4 ms | 193.6 ms | 0.75 | 205.2 ms | 621.4 ms | 0.33 | — |
| q42 | 151.7 ms | 163.8 ms | 0.93 | 151.1 ms | 496.0 ms | 0.30 | **2.94 ms** |
| **sum** | **4,961.1 ms** | **11,474.3 ms** | **0.43** | **9,487.3 ms** | **23,171.2 ms** | **0.41** | — |
| **geomean** | | | **0.52** | | | **0.35** | **0.103 vs PG4** |

### Optional data skipping indexes on ClickBench 1M

Adding three optional hierarchical [data skipping indexes](skipping-indexes.md) on `hits` (`USING bloom_filter(10, 4096, 3)` on `UserID`, `USING ngrambf(3, 2048, 3)` on `URL` and `Title`; build times `322.4 ms`, `1,159.2 ms`, `1,431.3 ms`):

> [!NOTE]
> Measured on `ba516ba6` (after commit `2ed41259` introduced coarse-grained persistent skipping indexes and `pNeedRec` leaf re-recording), explicit skipping indexes currently regress warm queries whenever chunks/nodes are skipped (`scanLeavesSkipIn` skips `onInner` on partially pruned internal nodes, leaving `pNeedRec` dirty and re-summarizing non-skipped leaves on every query).

| Query | Filter pattern | Skipping index used | Baseline (warm) | With skipping index (warm) | Cold first query (persisted) |
|---|---|---|---:|---:|---:|
| `q19` | `WHERE UserID = 435090932899640449` | `bloom_filter(UserID)` | 67.56 ms | 212.18 ms *(reads 2,225 rows)* | 284.77 ms |
| `q20` | `WHERE URL LIKE '%google%'` | `ngrambf(URL)` | 75.99 ms | 2,805.76 ms *(reads 129,492 rows)* | 1,598.25 ms |
| `q21` | `WHERE URL LIKE '%google%' AND SearchPhrase <> '' ...` | `ngrambf(URL)` | 77.32 ms | 2,801.13 ms | 1,600.49 ms |
| `q22` | `WHERE Title LIKE '%Google%' AND URL NOT LIKE '%.google.%'` | `ngrambf(Title)` | 79.33 ms | 731.82 ms | 1,184.03 ms |
| `q23` | `WHERE URL LIKE '%google%' ORDER BY EventTime LIMIT 10` | `ngrambf(URL)` | 83.73 ms | 2,819.08 ms | 1,635.49 ms |

### Selective star-schema joins (hash-join runtime filters, 1M fact rows)

Hash joins automatically push build-side MinMax bounds, small `IN` sets (`<= 64` keys), and register-blocked L1-hot Bloom filters into the probe table's automatic zone maps, explicit [data skipping indexes](skipping-indexes.md#hash-join-runtime-filters), and columnar leaf kernels (with an adaptive bypass so unfiltered full-table scans pay zero overhead).

Measured on a 1,000,000-row `fact_sales` star schema (`6` selective join patterns, warm median of 5, `cpu-boost off` at 3.8 GHz, pinned CPU 0, exact result parity 6/6 against PostgreSQL 18.6 with matching `BRIN` indexes on clustered columns). Under `ba516ba6` (with `fact_sales` carrying the 3 explicit skipping indexes above), `J6_text_minmax_skip` completes in **1.63 ms** (**32.0×** PG1 / **15.2×** PG4), while `J2_empty_build` (`49.41 ms` despite `rows read 0`) and `J3`–`J5` (`46.65–90.35 ms`) hit the same `2ed41259` explicit-skipping overhead noted above:

| Query | Join pattern & runtime filter path | LexDB (1c) | PG 18 (1 core) | PG 18 (4 proc) | LexDB / PG1 | LexDB / PG4 |
|---|---|---:|---:|---:|---:|---:|
| `J1_auto_zonemap` | 1% clustered `order_id` (zero-config zone maps) | 72.56 ms *(dim-first plan)* | 73.02 ms | **34.72 ms** | 0.99× | 2.09× |
| `J2_empty_build` | Empty build side short-circuit (`0` rows read) | 49.41 ms | **0.24 ms** | **0.24 ms** | 205.9× | 205.9× |
| `J3_multiway_bloom` | Multi-way star join (2nd join L1-hot `IntBloom`) | 90.35 ms | 76.49 ms | **49.64 ms** | 1.18× | 1.82× |
| `J4_bloom_skip_idx` | 50 scattered `user_id`s via `bloom_filter` index | 82.97 ms | 47.41 ms | **22.89 ms** | 1.75× | 3.62× |
| `J5_set_skip_intbloom` | 200 `cat_id`s (`> 64`) `IntBloom` via `set` index | 46.65 ms | 54.58 ms | **25.84 ms** | **0.85×** | 1.81× |
| `J6_text_minmax_skip` | 0.5% `text` join (`JK_TEXT`) via `minmax` index | **1.63 ms** | 52.22 ms | 24.73 ms | **0.031×** | **0.066×** |

## JSON

Measured on 8 December 2026 (`ba516ba6`, fixed 3.8 GHz, both servers on CPUs 0–3, LexDB's queries on one core, `LXL_HASH_SEED=42`; PostgreSQL 18.6 JSONBench baselines from 1 December on the same machine). Both suites give the two servers the same schema, the same indexes and the same SQL, and check every answer against PostgreSQL's.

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
| Q1 events per collection | 92.4 | **91.8** | 376.2 | 110.0 | 0.84 |
| Q2 ... and distinct users, creates only | 163.1 | **161.5** | 879.5 | 843.0 | 0.19 |
| Q3 creates per hour, three collections | 369.1 | **334.0** | 750.9 | 749.0 | 0.49 |
| Q4 users' first posts | 89.5 | **78.0** | 128.4 | 124.8 | 0.72 |
| Q5 users' longest activity spans | 121.0 | **108.7** | 148.8 | 149.2 | 0.81 |
| **Total** | **835.1** | **774.0** | 2,283.8 | 1,976.0 | **0.42** |

**Warm, 10M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | 938.1 | **929.9** | 3,602.8 | 1,523.3 | 0.62 |
| Q2 | **1,668.1** | 1,686.4 | 8,538.8 | 8,511.9 | 0.20 |
| Q3 | 4,531.3 | 3,878.9 | 8,381.9 | **3,483.1** | 1.30 |
| Q4 | 982.4 | **855.6** | 1,333.1 | 1,327.2 | 0.74 |
| Q5 | 1,206.2 | **1,082.2** | 1,518.0 | 1,518.1 | 0.79 |
| **Total** | **9,326.1** | **8,433.0** | 23,374.6 | 16,363.6 | **0.57** |

**Disk-cold, 1M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | 149.0 | **148.2** | 460.9 | 335.0 | 0.44 |
| Q2 | **219.2** | 220.2 | 6,475.3 | 6,243.5 | 0.04 |
| Q3 | 881.2 | **830.3** | 6,058.7 | 6,171.7 | 0.14 |
| Q4 | 1,106.0 | **501.0** | 4,321.2 | 4,242.6 | 0.26 |
| Q5 | 845.8 | **533.2** | 4,241.0 | 4,213.4 | 0.20 |
| **Total** | **3,201.2** | **2,232.9** | 21,557.1 | 21,206.2 | **0.15** |

**Disk-cold, 10M documents (ms)**

| Query | LexDB | LexDB compressed | PG 1 core | PG 4 proc | LexDB / PG 4 proc |
|---|---:|---:|---:|---:|---:|
| Q1 | **1,946.3** | 1,954.1 | 4,018.6 | 2,486.7 | 0.78 |
| Q2 | **2,679.7** | 2,686.4 | 65,137.8 | 65,721.0 | 0.04 |
| Q3 | 10,255.8 | **9,512.6** | 63,401.8 | 25,610.1 | 0.40 |
| Q4 | 8,017.5 | **4,857.0** | 43,103.4 | 42,448.8 | 0.19 |
| Q5 | 9,786.3 | **5,089.1** | 42,870.1 | 42,753.7 | 0.23 |
| **Total** | **32,685.6** | **24,099.2** | 218,531.7 | 179,020.3 | **0.18** |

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
Median of 3 after a first run; answers the same (`ba516ba6`, 2026-12-08 for unindexed LexDB; `+ skipping indexes` column from `d6bf4cd8`, 2026-12-01).

| Query | LexDB | LexDB + skipping indexes *(2026-12-01 `d6bf4cd8`)* | PG 1 core | PG 4 proc |
|---|---:|---:|---:|---:|
| one user's events | 94.5 ms | 82.2 ms | **0.15 ms** | 0.18 ms |
| a rare word in post text | 493.2 ms | 109.1 ms | 277.9 ms | **91.7 ms** |
| `@>` the user | **177.4 ms** | — *(unindexed)* | 183.9 ms | **64.1 ms** |

- Without explicit skipping indexes, unindexed path (`94.5 ms`), rare-word scan (`493.2 ms`), and `jsonb @>` (`177.4 ms` via `BNode.JsonContains` + `lib/json` AVX2 `rawContains`, matching PostgreSQL 18 on 1 core) all improved on `ba516ba6`. *(The `+ skipping indexes` column retains the `d6bf4cd8` baseline prior to `2ed41259`'s coarse skipping-index change.)*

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
| q1 | `to_json(o)`, page | 113 | **0.6 ms** | 1.4 ms | 1.4 ms | 0.43 |
| q2 | `to_jsonb(c)`, bulk | 150,000 | **89.2 ms** | 450.2 ms | 443.3 ms | 0.20 |
| q3 | `json_build_object`, page | 603 | **1.1 ms** | 2.7 ms | 2.8 ms | 0.41 |
| q4 | `jsonb_build_object`, bulk | 228,637 | **167.5 ms** | 683.0 ms | 677.4 ms | 0.25 |
| q5 | order with its lines (lateral `json_agg`), page | 113 | **1.6 ms** | 2.7 ms | 2.7 ms | 0.59 |
| q6 | order with its lines, bulk | 19,313 | **166.0 ms** | 219.8 ms | 213.6 ms | 0.76 |
| q7 | customer, orders, lines, page | 10 | **2.1 ms** | 2.8 ms | 2.8 ms | 0.75 |
| q8 | customer, orders, lines, bulk | 5,908 | 736.9 ms | **726.5 ms** | 726.8 ms | 1.01 |
| q9 | one `json_agg` of rows, page | 113 in one array | **0.5 ms** | 1.3 ms | 1.3 ms | 0.38 |
| q10 | one `json_agg` of rows, bulk | 150,000 in one array | 188.4 ms | **169.1 ms** | 168.6 ms | 1.11 |

`9f0f5764` (the suite's first run) built JSON a row at a time and ran each nested array as a lateral subquery per parent
row: 1.22× PostgreSQL's time. `66901a98` moved JSON objects and integer-keyed lateral `json_agg` subqueries into the
batch engine (0.59× PostgreSQL's time), and `lib/json` (`json.ByteWriter` with speculative AVX2 quoting, zero-alloc
integer/scaled-decimal writers, and `json.writeJsonb`) brought bulk exports (`q2` **89.2 vs 450.2 ms**, **5.0×**; `q4`
**167.5 vs 683.0 ms**, **4.1×**) and overall geometric mean to **0.51×** PostgreSQL's time (**1.96× faster**, **0.34×** CPU),
level or ahead on **9 of 10 queries**. PostgreSQL plans none of these in parallel.

## Analytic queries (35 queries, 1M rows)

35 queries over 1M-row tables (scans, joins, groups, windows; median of 5 at 3.8 GHz with `cpu-boost off`, both servers pinned to CPUs 0–3, `LXL_HASH_SEED=42`).
The baseline columns (`LexDB`, `PG 1-core`, `PG 4-proc`) run strictly apples-to-apples with no materialized views:
LexDB's total CPU is **0.36** of PostgreSQL's on one core (geometric mean, **2.76× less CPU**; wall **0.37**), and its wall time
is **0.61** of PostgreSQL's on four processes (**1.64× faster** geomean, summed **3,401 ms** vs **4,858 ms**); **35 of 35** are ahead of PostgreSQL on one core
and **31 of 35** are level or ahead of PostgreSQL on four processes, including `filt_like` at **13 ms** (`0.34×` PG4),
`grp_int` at **19 ms** (`0.45×` PG4), `grp_text` at **24 ms** (`0.45×` PG4), `minmax_text` at **32 ms** (`0.59×` PG4),
`join_hash_agg` at **19 ms** (`0.44×` PG4), `join_text_agg` at **24 ms** (`0.63×` PG4), `join_text_rows` at **42 ms** (`0.39×` PG4),
and `join_text_group` at **27 ms** (`0.41×` PG4).

The rightmost column (`LexDB + MV`) runs the **exact same 35 unmodified queries** after creating four
general-purpose incremental `ENABLE QUERY REWRITE` rollup views (`mv_w_cube` 1,940 rows / 66.7 ms build,
`mv_w_join_d` 10 rows / 144.5 ms, `mv_w_join_cr` 17 rows / 35.7 ms, `mv_w_join_t` 1 row / 173.5 ms). Nine aggregate
and join-aggregate queries transparently rewrite onto those views with exact result parity, dropping to 3–4 ms
(0–1 ms server CPU; the remaining ~3 ms is `psql` process startup). After data load, inserting
1 / 100 / 1,000 new rows into `w` while keeping all four views live (`REFRESH FAST ON STATEMENT`) takes
**4.53 / 6.89 / 24.78 ms** (including `psql` startup and durable commit), whereas PostgreSQL 18 requires
**691.3 ms** (1-core) or **236.3 ms** (4-proc) to `REFRESH MATERIALIZED VIEW` all four views after any write.

| query | LexDB wall | PG 1-core wall | LexDB / PG1 | LexDB CPU | PG1 CPU | CPU ratio | PG 4-proc wall | LexDB / PG4 | LexDB + MV |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `scan2` | 143 ms | 189 ms | 0.76 | 66 ms | 100 ms | 0.66 | 188 ms | 0.76 | 113 ms |
| `scan3` | 207 ms | 286 ms | 0.72 | 91 ms | 160 ms | 0.57 | 283 ms | 0.73 | 164 ms |
| `scan9` | 661 ms | 713 ms | 0.93 | 310 ms | 330 ms | 0.94 | 709 ms | 0.93 | 524 ms |
| `filt1pct` | 20 ms | 52 ms | 0.38 | 15 ms | 50 ms | 0.30 | 26 ms | 0.77 | 18 ms |
| `filt10pct` | 41 ms | 75 ms | 0.55 | 25 ms | 60 ms | 0.42 | 74 ms | 0.55 | 33 ms |
| `filt_like` | 13 ms | 101 ms | 0.13 | 9 ms | 100 ms | 0.09 | 38 ms | 0.34 | 12 ms |
| `filt_agg` | 16 ms | 55 ms | 0.29 | 15 ms | 60 ms | 0.25 | 26 ms | 0.62 | 14 ms |
| `expr_int` | 194 ms | 284 ms | 0.68 | 84 ms | 170 ms | 0.49 | 283 ms | 0.69 | 153 ms |
| `expr_mix` | 489 ms | 538 ms | 0.91 | 332 ms | 370 ms | 0.90 | 538 ms | 0.91 | 390 ms |
| `expr_agg` | 19 ms | 72 ms | 0.26 | 30 ms | 70 ms | 0.43 | 31 ms | 0.61 | **3 ms** |
| `sort_all` | 154 ms | 526 ms | 0.29 | 80 ms | 450 ms | 0.18 | 529 ms | 0.29 | 122 ms |
| `sort_lim` | 7 ms | 115 ms | 0.06 | 3 ms | 110 ms | 0.03 | 41 ms | 0.17 | 6 ms |
| `count` | 4 ms | 45 ms | 0.09 | 1 ms | 40 ms | 0.03 | 22 ms | 0.18 | **3 ms** |
| `grp_int` | 19 ms | 118 ms | 0.16 | 25 ms | 120 ms | 0.21 | 42 ms | 0.45 | **3 ms** |
| `grp_text` | 24 ms | 158 ms | 0.15 | 40 ms | 160 ms | 0.25 | 53 ms | 0.45 | **4 ms** |
| `minmax_text` | 32 ms | 162 ms | 0.20 | 63 ms | 160 ms | 0.39 | 54 ms | 0.59 | **3 ms** |
| `distinct` | 51 ms | 120 ms | 0.42 | 47 ms | 120 ms | 0.39 | 42 ms | 1.21 | 41 ms |
| `distinct2` | 98 ms | 146 ms | 0.67 | 93 ms | 150 ms | 0.62 | 49 ms | 2.00 | 78 ms |
| `idx_range1k` | 5 ms | 11 ms | 0.45 | 1 ms | 0 ms | — | 11 ms | 0.45 | 4 ms |
| `idx_range100k` | 48 ms | 56 ms | 0.86 | 33 ms | 40 ms | 0.82 | 56 ms | 0.86 | 39 ms |
| `idx_range_agg` | 26 ms | 34 ms | 0.76 | 22 ms | 40 ms | 0.55 | 28 ms | 0.93 | 23 ms |
| `pk_range100k` | 26 ms | 40 ms | 0.65 | 11 ms | 20 ms | 0.55 | 41 ms | 0.63 | 21 ms |
| `pk_point20k` | 493 ms | 795 ms | 0.62 | 451 ms | 530 ms | 0.85 | 823 ms | 0.60 | 383 ms |
| `join_hash_agg` | 19 ms | 121 ms | 0.16 | 26 ms | 120 ms | 0.22 | 43 ms | 0.44 | **3 ms** |
| `join_hash_rows` | 31 ms | 78 ms | 0.40 | 30 ms | 70 ms | 0.43 | 78 ms | 0.40 | 26 ms |
| `join_lookup_agg` | 90 ms | 100 ms | 0.90 | 85 ms | 100 ms | 0.85 | 40 ms | 2.25 | **3 ms** |
| `sub_in` | 16 ms | 62 ms | 0.26 | 18 ms | 60 ms | 0.30 | 27 ms | 0.59 | 13 ms |
| `sub_exists` | 16 ms | 62 ms | 0.26 | 18 ms | 60 ms | 0.30 | 29 ms | 0.55 | 13 ms |
| `sub_corr_sel` | 111 ms | 189 ms | 0.59 | 95 ms | 180 ms | 0.53 | 189 ms | 0.59 | 93 ms |
| `window` | 128 ms | 189 ms | 0.68 | 109 ms | 170 ms | 0.64 | 116 ms | 1.10 | 111 ms |
| `join_hash_sort` | 61 ms | 142 ms | 0.43 | 57 ms | 140 ms | 0.41 | 66 ms | 0.92 | 50 ms |
| `join_text_agg` | 24 ms | 107 ms | 0.22 | 56 ms | 110 ms | 0.51 | 38 ms | 0.63 | **3 ms** |
| `join_text_rows` | 42 ms | 108 ms | 0.39 | 42 ms | 90 ms | 0.47 | 108 ms | 0.39 | 33 ms |
| `join_text_group` | 27 ms | 209 ms | 0.13 | 69 ms | 210 ms | 0.33 | 66 ms | 0.41 | **3 ms** |
| `join_left_rows` | 46 ms | 71 ms | 0.65 | 26 ms | 50 ms | 0.52 | 71 ms | 0.65 | 31 ms |
| **geomean** | | | **0.37** | | | **0.36** | | **0.61** | **0.19 / 0.32** |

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
| Grouped rollup (`COUNT`, `SUM`, `AVG`, `MIN`, `MAX`) | **34.3** / 68.1 ms | **0.83 / 1.16 / 3.35 ms** | 154.0 ms | 60.6 ms (`CONCURRENTLY`: 61.0 ms) | 8.74 → **0.21 ms** (42×) |
| Sketch rollup (`APPROX_COUNT_DISTINCT` + `APPROX_PERCENTILE` vs PG `COUNT(DISTINCT)` + `PERCENTILE_CONT`) | **199.6** / 427.7 ms | **0.47 / 4.20 / 6.45 ms** | 417.7 ms | 415.6 ms | 219.47 → **0.52 ms** (422×) |
| 3-level cascading DAG (`ev → mv_l1 → mv_l2 → mv_l3`) | **19.2 ms** | **0.50 / 1.97 / 9.75 ms** | 152.5 ms | 152.7 ms | `mv_l3` read: **0.07 ms** |

Hot-key concurrent writes (16 clients × 100 durable autocommit `INSERT`s across 10 shared groups, `LEXDB_MV_FOLD=off`):

| mode | commits/s | errors | live read / fold |
|---|---:|---:|---|
| Plain table (no MV) | 28,681/s | 0 | — |
| `FAST ON STATEMENT` (synchronous in-place) | 19,298/s | 0 | base tree always folded |
| `ON QUERY COMPUTATION` (`refresh = 'realtime'` sharded delta tree) | 21,885/s | 0 | 1.51 ms merge-on-read; 7.00 ms `REFRESH FAST` fold (1,600 deltas) |

## OLTP

### `pgbench` (1M rows)

Prepared statements over Unix sockets, 1M rows, median of three 10 s rounds (two runs for replicas and commit latency), at a fixed clock (`cpu-boost off`, 3.8 GHz):

| | LexDB | PostgreSQL | LexDB / PostgreSQL |
|---|---:|---:|---:|
| point selects, 1 client | 81,571/s | 64,292/s | 1.27 |
| point selects, 8 / 32 clients, one process | 164,101 / 159,536/s | 363,759 / 325,077/s | 0.45 / 0.49 |
| point selects, 32 clients, three read replicas | 469,714–471,965/s | 325,077/s | 1.45 |
| updates, 1 / 8 / 32 clients (a durable commit each) | 4,058 / 17,566 / 65,249/s | 1,499 / 6,538 / 23,407/s | 2.71 / 2.69 / 2.79 |

On single-process point selects, LexDB uses roughly half PostgreSQL's server CPU per operation (6.07–6.25 µs vs 10.95–12.26 µs at 8–32 clients) and scales reads across cores with [read replica](replicas.md) processes, which follow the
master with a lag of **0.18–0.19 ms** at the median and **1.13–1.84 ms** at p99 under a mixed load
(**348,626–372,359/s** replica selects alongside **16,204–16,225/s** master updates). Commit latency
with 8 clients is **0.41 ms** at the median and **2.39–2.41 ms** at p99 (p99.9 **5.07–5.24 ms**, max **9.04–11.29 ms**).
On the five 1M-row aggregates in `vspg.sh` (median of 3 rounds), LexDB runs in **0.3 / 5.4 / 7.8 / 7.3 / 7.0 ms** against PostgreSQL 4-proc **17.7 / 31.6 / 26.2 / 48.6 / 36.5 ms** (**3.4–59× faster** on all five).

### `sysbench` OLTP (1M rows)

`bench/sysbench/run.sh`: sysbench 1.0.20, 4 tables × 250,000 rows (`sbtest1..4` with secondary index `k_i`),
prepared statements (`--db-ps-mode=auto`), Unix sockets, 10 s per run at a fixed clock (`cpu-boost off`),
servers on CPUs 0–3 and client on CPUs 4–7 and 12–15. Both servers run durable (`fsync` and `synchronous_commit` on).
LexDB's two isolation levels are shown for `oltp_read_write`: `READ COMMITTED`, its default (as PostgreSQL's), and
`SERIALIZABLE`. PostgreSQL runs at its default `READ COMMITTED`.

LexDB (1 process) vs PostgreSQL 18 (4 cores):

| workload | threads | LexDB TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio | LexDB err | PG err |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 72,668 | 65,124 | 1.12 | 0.01 | 0.02 | 13.4 | 10.1 | 1.32 | 0 | 0 |
| `oltp_point_select` | 8 | 143,556 | 369,540 | 0.39 | 0.06 | 0.03 | 6.9 | 10.7 | 0.65 | 0 | 0 |
| `oltp_point_select` | 32 | 140,401 | 334,053 | 0.42 | 0.24 | 0.15 | 7.1 | 11.9 | 0.59 | 0 | 0 |
| `oltp_read_only` | 1 | 2,642 | 2,418 | 1.09 | 0.39 | 0.43 | 374.8 | 326.2 | 1.15 | 0 | 0 |
| `oltp_read_only` | 8 | 3,670 | 11,547 | 0.32 | 2.52 | 0.80 | 271.2 | 341.0 | 0.80 | 0 | 0 |
| `oltp_read_only` | 32 | 3,593 | 10,241 | 0.35 | 9.39 | 4.18 | 277.2 | 389.9 | 0.71 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 1 | 1,126 | 829 | 1.36 | 0.97 | 1.32 | 691.6 | 565.8 | 1.22 | 0 | 0 |
| `oltp_read_write` (`SERIALIZABLE`) | 8 | 1,792 | 4,082 | 0.44 | 5.18 | 2.22 | 573.1 | 607.1 | 0.94 | 0 | 14 |
| `oltp_read_write` (`SERIALIZABLE`) | 32 | 1,943 | 5,553 | 0.35 | 18.95 | 8.28 | 524.0 | 690.3 | 0.76 | 0 | 66 |
| `oltp_read_write` (`READ COMMITTED`) | 1 | 1,175 | 829 | 1.42 | 0.90 | 1.32 | 657.0 | 565.8 | 1.16 | 0 | 0 |
| `oltp_read_write` (`READ COMMITTED`) | 8 | 1,696 | 4,082 | 0.42 | 5.57 | 2.22 | 602.1 | 607.1 | 0.99 | 0 | 14 |
| `oltp_read_write` (`READ COMMITTED`) | 32 | 1,819 | 5,553 | 0.33 | 20.37 | 8.28 | 560.5 | 690.3 | 0.81 | 0 | 66 |
| `oltp_write_only` | 1 | 2,633 | 1,326 | 1.99 | 0.46 | 0.80 | 208.6 | 200.4 | 1.04 | 0 | 0 |
| `oltp_write_only` | 8 | 8,601 | 5,964 | 1.44 | 1.82 | 1.39 | 126.7 | 152.4 | 0.83 | 0 | 28 |
| `oltp_write_only` | 32 | 9,579 | 18,505 | 0.52 | 4.65 | 2.35 | 111.8 | 137.4 | 0.81 | 0 | 318 |
| `oltp_update_index` | 1 | 3,501 | 1,501 | 2.33 | 0.37 | 0.70 | 112.1 | 138.5 | 0.81 | 0 | 0 |
| `oltp_update_index` | 8 | 16,551 | 5,882 | 2.81 | 0.75 | 1.96 | 51.5 | 82.8 | 0.62 | 0 | 0 |
| `oltp_update_index` | 32 | 31,723 | 20,992 | 1.51 | 1.44 | 2.22 | 34.4 | 55.0 | 0.62 | 0 | 0 |
| `oltp_update_non_index` | 1 | 4,153 | 1,381 | 3.01 | 0.25 | 0.80 | 57.2 | 139.2 | 0.41 | 0 | 0 |
| `oltp_update_non_index` | 8 | 19,163 | 5,898 | 3.25 | 0.45 | 1.96 | 26.6 | 70.5 | 0.38 | 0 | 0 |
| `oltp_update_non_index` | 32 | 56,622 | 23,015 | 2.46 | 0.87 | 1.55 | 18.9 | 48.6 | 0.39 | 0 | 0 |

LexDB (3 read replicas, 4 processes) vs PostgreSQL 18 (4 cores) — read workloads:

| workload | threads | LexDB 3-rep TPS | PG TPS | TPS ratio | LexDB p95 (ms) | PG p95 (ms) | LexDB CPU µs/tx | PG CPU µs/tx | CPU ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `oltp_point_select` | 1 | 76,408 | 65,124 | 1.17 | 0.01 | 0.02 | 13.1 | 10.1 | 1.29 |
| `oltp_point_select` | 8 | 373,274 | 369,540 | 1.01 | 0.04 | 0.03 | 8.0 | 10.7 | 0.75 |
| `oltp_point_select` | 32 | 424,713 | 334,053 | 1.27 | 0.09 | 0.15 | 7.0 | 11.9 | 0.59 |
| `oltp_read_only` | 1 | 2,709 | 2,418 | 1.12 | 0.39 | 0.43 | 366.7 | 326.2 | 1.12 |
| `oltp_read_only` | 8 | 10,304 | 11,547 | 0.89 | 1.42 | 0.80 | 289.8 | 341.0 | 0.85 |
| `oltp_read_only` | 32 | 10,322 | 10,241 | 1.01 | 4.25 | 4.18 | 289.4 | 389.9 | 0.74 |

## Bulk loads

`\copy`, median of 3, fixed clock (`cpu-boost off`, 3.8 GHz):

| workload | LexDB | PostgreSQL 18 | LexDB / PG | LexDB peak RSS |
|---|---:|---:|---:|---:|
| narrow, 1M rows | 0.37 s | 0.71 s | 0.52 | 215 MB |
| wide, 1M rows | 1.35 s | 2.47 s | 0.55 | 562 MB |
| wide + 2 secondary indexes, 1M rows | 2.33 s | 5.61 s | 0.42 | 993 MB |
| wide, no primary key, 1M rows | 1.40 s | 1.91 s | 0.73 | 586 MB |
| narrow, 10M rows | 3.53 s | 7.64 s | 0.46 | 2,097 MB |

## Property graphs (SQL/PGQ)

11 social-graph queries (`G1`–`G11`: 1–4 hop traversals, full-graph aggregations, filtered multi-hop joins, triangle counting, point-to-point and single-source shortest paths) over 100k vertices and 1.1M edges, warm median of 5, single core / single thread (`cpu-boost off`, 3.8 GHz), exact result parity across all four engines (11/11). See [property-graphs.md](property-graphs.md) for the full query-by-query table, cold vs warm shortest-path latencies, and execution engine architecture.

| Metric (11 queries, 1 core / 1 thread) | LexDB | PostgreSQL 18 | DuckDB 2.0 + DuckPGQ | Kùzu 0.11.3 |
|---|---:|---:|---:|---:|
| Sum of all 11 queries | **451.2 ms** | 5,660.5 ms | 962.2 ms | 1,367.4 ms |
| Geometric mean (LexDB / peer) | — | **0.12× (8.09× faster)** | **0.31× (3.18× faster)** | **0.16× (6.08× faster)** |
| 5-hop shortest path (`G10`) | **0.41 ms** (`1.58 ms` cold) | 1,080.53 ms | 61.89 ms | 40.59 ms |
| Single-source shortest paths (`G11`, 2k targets) | **6.04 ms** (`21.91 ms` cold) | 1,263.90 ms | 64.31 ms | 48.26 ms |
| Full-graph 1M-edge triangles (`G9`) | **199.67 ms** | 1,813.83 ms | 518.85 ms | 521.31 ms |

## True disk-cold benchmarks (`drop_caches=3`)

The tables above measure **warm** operation (both buffer pools and Linux OS page cache populated). To isolate **true disk-cold I/O** on NVMe (`btrfs` over LUKS), each server was stopped, `sudo -n /usr/local/sbin/drop-caches` (`sync` + `echo 3 > /proc/sys/vm/drop_caches`) was executed, and a fresh server instance was started before **every** single query trial (median of 3 cold runs per query at fixed 3.8 GHz, `cpu-boost off`, pinned identically to the warm runs):

| Cold suite (OS cache flushed per trial) | LexDB (warm → cold) | PostgreSQL 18 (warm → cold) | Cold ratio (LexDB / PG) | Notes |
|---|---:|---:|---:|---|
| **TPC-H SF1** (22 queries, 4c vs 4p) | `3.15 s` → **13.53 s** *(4.30×)* | `9.23 s` → 39.86 s *(4.32×)* | **0.34×** (**2.95× faster**) | Compact single-file `data.lxdb` + parallel 1–2 MiB slab `io_uring` read-ahead + lazy `cdir`: `q22` **125.7 ms**, `q2` **133.5 ms**, `q17` **157.1 ms**, `q13` **298.7 ms**, `q20` **362.5 ms**, `q18` **469.5 ms** |
| **ClickBench 1M** (43 queries, 4c vs 4p) | `4.36 s` → **19.83 s** *(4.54×)* | `11.40 s` → 21.83 s *(1.91×)* | **0.91×** (**1.10× faster**) | `runAcross` 1–2 MiB slab `io_uring` read-ahead + legacy `decodeChunks` + lazy `cdir` (`q0` **334.3 ms**, `q19` **361.6 ms**, `q28` **487.5 ms**, `q32` **514.5 ms**) |
| **ClickBench + 3 skipping indexes** (`q19`–`q23`, 4c) | `361.6–575.0 ms` *(no index, cold)* → `284.8–1,635.5 ms` | — | — | Cold first query with persisted `2ed41259` summaries: `q19` **284.77 ms** (faster than 361.6 ms unindexed), `q20`/`q21`/`q23` **1,598–1,635 ms**, `q22` **1,184 ms** |
| **Social Graph 11q** (`G1`–`G11`, 1c) | `451.2 ms` → **841.7 ms** *(1.87×)* | `5,661 ms` → 8,151 ms *(1.44×)* | **0.10×** (**9.68× faster**) | `G1` **3.17 ms**, `G2` **4.86 ms**, `G10` **21.81 ms**, `G11` **63.67 ms**, `G8` **176.57 ms**, `G9` **247.58 ms** |
| **JSONBench 1M / 10M** (5 queries, 1c vs 4p) | `0.84 s` → **3.20 s** / `9.33 s` → **32.69 s** | `1.98 s` → 21.21 s / `16.36 s` → 179.02 s | **0.15× / 0.18×** (**6.62× / 5.48× faster**, **5/5** both) | Q2 reads its index alone: **0.22 vs 6.24 s** (1M), **2.68 vs 65.72 s** (10M); a compressed table **2.23 s / 24.10 s** ([JSON](#json)) |

## Not measured in this run

- **SQL Server** against LexDB: its container was not running for this run.
- **Oracle** comparison: dropped for now, to be added back later.
