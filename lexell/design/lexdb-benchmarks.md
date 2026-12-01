# lexdb against PostgreSQL and SQL Server: the benchmark record

The headline comparisons of lexdb with PostgreSQL and SQL Server, in one
place. Section 1 is the current state; section 4 is the record, one row per
run, newest first. Each run's detail (plans, profiles, what changed) stays
in the design note it came from, linked from its row. When a suite is run
again, add its row to section 4 and update section 1.

## 1. Now (2026-11-27, `feat/simd-vector` `ab29758c`)

**Full refresh on `feat/simd-vector` at `ab29758c` (explicit `vector[T]` AVX2 columnar filters, `ILIKE`/`LIKE`, `has_token`, `bloomFilter`, direct leaf aggregations, 32-byte SwissTable / 8-wide `vector[i32]` hash tables, vectorized `pgwire`/TDS/TNS codecs, and single-pass `DataRow` / `COPY TO` sending). Pinned (section 2); boost off for TPC-H, ClickBench, Star-Schema, Social Graph, LSQB, sysbench, and dedicated MV suites. Selective star-schema joins and MV suites unchanged from `4c1fb4cc` / `59797d55`.**

| | 2026-11-27 (`513bc194` / `a751fe1d`) | 2026-11-27 (`feat/simd-vector` `ab29758c`) | PostgreSQL 18 |
|---|---:|---:|---:|
| point selects, 1 / 8 / 32 clients (`pgbench`, 1 proc) | 90,358 / 168,897 / 162,732/s | **105,578 / 214,006 / 208,393/s** (+17–28%; 4.66–4.79 µs/op) | 80,880 / 443,445 / 403,874/s |
| point selects, 3 replicas, 1 / 8 / 32 clients (`pgbench`) | 95,628–97,255 / 323,686–345,622 / 470,054–490,451/s | **99,836–105,408 / 378,239–388,951 / 567,116–587,781/s** (**1.40–1.46×** PG, half CPU/op) | (4 cores: above) |
| sysbench 1 proc: point_select 1/8/32t, read_only 1/8/32t | 76.9k / 149.5k / 146.7k/s; 2.8k / 3.9k / 3.7k/s | **75.1k / 143.3k / 141.7k/s** (`1.15×` 1t); 2.8k / 3.9k / 3.6k/s | 65.1k / 369.5k / 334.1k/s; 2.4k / 11.5k / 10.2k/s |
| sysbench 1 proc: read_write (`SERIALIZABLE` / `READ COMMITTED`) 1/8/32t | 1,192 / 1,654 / 1,055 (`SER`); 1,127 / 1,682 / 1,806 (`RC`) | 1,104 / 1,563 / 992 (`SER`); **1,197 / 1,885 / 1,982 (`RC`, 0 err, -27% CPU at 32t)** | 829 / 4,082 / 5,553 (`RC`, 66 err) |
| sysbench 3 replicas: point_select 1/8/32t, read_only 8/32t | 77.2k / 391.8k / 430.9k/s; 10.9k / 10.0k/s | **77.8k / 346.4k / 431.6k/s** (`1.29×` PG, -42% CPU); **10.9k / 11.1k/s** (`1.08×` PG at 32t) | 65.1k / 369.5k / 334.1k/s; 11.5k / 10.2k/s |
| sysbench 1 proc: non-index / index updates (32t), write_only 32t | 58.9k / 28.1k/s; 7.4k/s | **57.7k** (`2.51×` PG) / **28.6k/s** (`1.36×`); 6.4k/s (0 err) | 23.0k / 21.0k/s; 18.5k/s (318 err) |
| updates, 1 / 8 / 32 clients (`pgbench`) | 3,943 / 17,811 / 63,304/s | **4,124 / 18,528 / 68,261/s** (**2.53–2.77×** PG) | 1,629 / 6,697 / 25,869/s |
| mixed: replica selects / master updates | 368,138–402,845 / 15,479–16,088/s | **443,389–478,560 / 15,061–16,459/s** | |
| commit latency p50 / p99 / p99.9 / max (8 clients) | 0.42 / 0.86–0.89 / 3.86–3.92 / 8.24–10.25 ms | **0.41 / 0.84–0.87 / 3.70–3.81 / 8.03–9.09 ms** | |
| replica lag under the mixed load, p50 / p99 | 0.22–0.23 / 0.41–0.44 ms | **0.14–0.15 / 0.27–0.33 ms** | |
| 35 analytic queries, lexdb CPU / PG 1c, wall / PG 4p | 0.39 / 0.78 (wall vs PG1 0.48, 35/35) | **0.36 / 0.61** (wall vs PG1 **0.38**, **35/35** vs PG1, **31/35** vs PG4; summed 2,663 vs 3,832 ms) | |
| TPC-H SF1, summed (4c vs 4p, boost off) | 3,253.6 ms (geomean 0.51, CPU 4,781 ms) | **3,327.3 ms** (**2.66×** PG4, geomean **0.52**, **17/22** vs PG4; total CPU **4,830 ms** = **3.11× less** than PG1 CPU [geomean **0.37**]; `q13` **238.2 ms** [-12.3% CPU]) | 8,839 ms (4 proc) / 15,034 ms (1c CPU) |
| ClickBench 1M, summed (4c vs 4p, boost off) | 4,775.5 ms (geomean 0.51, CPU 7,118 ms) | **4,713.3 ms** (**2.42×** PG4, geomean **0.51**, **43/43** vs PG4; total CPU **6,912 ms** = **3.34× less** than PG1 CPU [geomean **0.29**]) | 11,401 ms (4 proc) / 23,119 ms (1c CPU) |
| JSONBench 1M / 10M (5 queries over one JSONB column, boost off; main, 2026-12-01) | **69,849 ms** summed at 1M (`6f78d5eb`: 16-116x PG per query) | **875 ms / 9.72 s** warm, one core (`b5d8bb46`; **0.44 / 0.59** of PG4's time); a compressed table **816 ms / 8.75 s**; disk-cold **2.79 / 29.33 s** (compressed 2.25 / 24.29 s); every answer agrees; table + index 0.59 / 6.07 GB (compressed **0.18 / 2.35 GB**) | warm 1,976 ms / 16.36 s (4 proc), 2,284 ms / 23.37 s (1 core); cold 21.21 / 179.02 s (4 proc); 0.73 / 7.40 GB |
| JSON output over TPC-H SF1 (10 queries building JSON, boost off; main, 2026-12-01) | `9f0f5764`: 1.22 of PG1's wall (geomean); pages 0.7–3.4 ms, bulk 368–1,426 ms | **`66901a98`: 0.59 of PG1's wall, 9/10 level or ahead**: q2 122 ms (PG 439), q4 221 (657), q6 179 (220), q8 738 (731), q10 183 (134); pages 0.6–2.3 ms (PG 1.3–2.8); 10/10 answers byte for byte | pages 1.3–2.8 ms, bulk 134–731 ms (1 core; 4 proc within 3%) |
| Selective star-schema joins (1M rows, 6 patterns, boost off) | **40.0 ms sum** (`0.54–22.5 ms`; **7.68×** vs PG1 / **4.46×** vs PG4) | *(unchanged)* | 308.3 ms (1c) / 161.2 ms (4p) |
| Property graphs: Social 11q / LSQB SF0.1 / SF1 (1 core, boost off) | 500.9 ms / 454.2 ms / 7.30 s | **515.1 ms** / **576.0 ms** (`Q6` **14.0 ms**) / **8.63 s** (`Q6` **123.1 ms**, `Q9` **1.47 s**) | 5,661 ms / 3.93 s / 98.1 s (8/9) |
| COPY narrow / wide / wide + 2 indexes / no key / 10M narrow | 0.26 / 1.07 / 1.89 / 1.13 / 2.61 s | **0.24 / 1.03 / 1.86 / 1.09 / 2.64 s** (`0.38–0.77×` PG) | 0.61 / 2.00 / 4.90 / 1.41 / 5.93 s |
| COPY peak RSS, narrow / wide / wide + 2 indexes / 10M narrow | 224 / 619 / 1,029 / 2,103 MB | **224 / 618 / 1,029 / 2,103 MB** | |
| MV `FAST` update (1M rows, 1 row: grp / sketch / 3-level DAG) | **0.66 / 0.47 / 0.43 ms** (sketch build **220** vs PG 379 ms) | *(unchanged)* | 144.4 / 368.6 / 136.2 ms (1c); 59.7 / 363.2 / 136.1 ms (4p) |

### 1.0b Previous snapshot (`a751fe1d` / `513bc194`, 2026-11-27)

**TPC-H SF1 and ClickBench 1M refreshed at `a751fe1d` (main: OLAP v3 — whole-leaf `memmem` `LIKE` pre-scan & zero-alloc `reuse`, derived-table flattening under aggregation, PK-lookup hash build groups with parallel `JK_INT2` Bloom runtime filter, `TopAgg` for `SUM`, parallel `COUNT(DISTINCT text)`, `CondText` `elideComp`, `COLL_PAD` / `#bptrim` vectorization, batched same-leaf range scans, and pre-kernel dense pushdown); `sysbench` OLTP and bulk `\copy` from `513bc194`; Social Graph 11q and LDBC LSQB SF0.1/SF1 from `48b393c0`; 35 Analytic and star-schema joins from `4c1fb4cc`; `pgbench` and MV suites from `59797d55`. Pinned (section 2), boost off for TPC-H, ClickBench, Star-Schema, Social Graph, LSQB, sysbench, and dedicated MV suites.**

| | 2026-11-27 (`48b393c0`, Wave 2) | 2026-11-27 (`513bc194` / `a751fe1d`) | PostgreSQL 18 |
|---|---:|---:|---:|
| point selects, 1 / 8 / 32 clients (`pgbench`, 1 proc) | 90,358 / 168,897 / 162,732/s | *(prepared PK select **`508.9M`** `instructions:u`, 0% regression)* | 74,476 / 427,460 / 397,465/s |
| point selects, 3 replicas, 1 / 8 / 32 clients (`pgbench`) | **95,628–97,255 / 323,686–345,622 / 470,054–490,451/s** | *(unchanged)* | (4 cores: above) |
| sysbench 1 proc: point_select 1/8/32t, read_only 1/8/32t | 76.2k / 146.0k / 145.4k/s; 2.9k / 4.0k / 3.9k/s | **76.9k / 149.5k / 146.7k/s** (`1.18×` 1t); 2.8k / 3.9k / 3.7k/s | 65.1k / 369.5k / 334.1k/s; 2.4k / 11.5k / 10.2k/s |
| sysbench 1 proc: read_write (`SERIALIZABLE`) 1/8/32t | 1,166 / 1,409 (6,588 err) / 867 (13,545 err) | **1,192 / 1,654 (+17.4%, 3,902 err [-40.8%]) / 1,055 (+21.7%, 11,187 err)** | 829 / 4,082 / 5,553 (`READ COMMITTED`) |
| sysbench 3 replicas: point_select 1/8/32t, read_only 8/32t | 72.0k / 389.3k / 427.1k/s; 10.5k / 11.5k/s | **77.2k / 391.8k / 430.9k/s** (`1.29×` PG, -42% CPU); **10.9k** / 10.0k/s | 65.1k / 369.5k / 334.1k/s; 11.5k / 10.2k/s |
| sysbench 1 proc: non-index / index updates (32t), write_only 32t | 58.4k / 34.2k/s; 9.9k/s | **58.9k** (`2.56×` PG) / 28.1k/s (`1.34×`); 7.4k/s (0 err) | 23.0k / 21.0k/s; 18.5k/s (318 err) |
| updates, 1 / 8 / 32 clients (`pgbench`) | **3,943 / 17,811 / 63,304/s** | *(unchanged)* | 1,637 / 6,668 / 25,673/s |
| mixed: replica selects / master updates | **368,138–402,845 / 15,479–16,088/s** | *(unchanged)* | |
| commit latency p50 / p99 / p99.9 / max (8 clients) | **0.42 / 0.86–0.89 / 3.86–3.92 / 8.24–10.25 ms** | *(unchanged)* | |
| replica lag under the mixed load, p50 / p99 | **0.22–0.23 / 0.41–0.44 ms** | *(unchanged)* | |
| 35 analytic queries, lexdb CPU / PG 1c, wall / PG 4p | **0.39 / 0.78** (wall vs PG1 **0.48**, **35/35**; +4 MVs: **0.31 / 0.49**) | *(unchanged)* | |
| TPC-H SF1, summed (4c vs 4p, boost off) | 5,589.5 ms *(1c: 0.42 vs PG1, 0.68 vs PG4)* | **3,253.6 ms** (**2.72×** PG4, geomean **0.51**, **17/22** vs PG4; total CPU **4,781 ms** = **3.14× less** than PG1 CPU [geomean **0.37**]; `q1` **260.7**, `q9` **323.3**, `q13` **255.7**, `q18` **103.0 ms**) | 8,839 ms (4 proc) / 15,034 ms (1c CPU) |
| ClickBench 1M, summed (4c vs 4p, boost off) | 6,993.0 ms *(1c: 0.33 vs PG1, 0.69 vs PG4)* | **4,775.5 ms** (**2.39×** PG4, geomean **0.51**, **43/43** vs PG4; total CPU **7,118 ms** = **3.25× less** than PG1 CPU [geomean **0.29**]; `q5` **80.7**, `q20` **95.4**, `q23` **102.9**, `q39` **265.5 ms**) | 11,401 ms (4 proc) / 23,119 ms (1c CPU) |
| Selective star-schema joins (1M rows, 6 patterns, boost off) | **40.0 ms sum** (`0.54–22.5 ms`; **7.68×** vs PG1 / **4.46×** vs PG4) | *(unchanged)* | 308.3 ms (1c) / 161.2 ms (4p) |
| Property graphs: Social 11q / LSQB SF0.1 / SF1 (1 core, boost off) | **500.9 ms** / **454.2 ms** (`Q6` **10.1 ms**) / **7.30 s** (`Q6` **97.8 ms**, `Q9` **1.40 s** — **#1 of all 5** on both `Q6` & `Q9`) | *(unchanged)* | 5,661 ms / 3.93 s / 98.1 s (8/9) |
| COPY narrow / wide / wide + 2 indexes / no key / 10M narrow | 0.24 / 1.07 / 1.79 / 1.32 / 2.44 s | **0.26 / 1.07 / 1.89 / 1.13 (-14.4%) / 2.61 s** (`0.39–0.80×` PG) | 0.61 / 2.00 / 4.90 / 1.41 / 5.93 s |
| COPY peak RSS, narrow / wide / wide + 2 indexes / 10M narrow | 301 / 621 / 1,331 / 2,873 MB | **224 (-25.6%) / 619 / 1,029 (-22.7%) / 2,103 MB (-26.8% / -770 MB)** | |
| MV `FAST` update (1M rows, 1 row: grp / sketch / 3-level DAG) | **0.66 / 0.47 / 0.43 ms** (sketch build **220** vs PG 379 ms) | *(unchanged)* | 144.4 / 368.6 / 136.2 ms (1c); 59.7 / 363.2 / 136.1 ms (4p) |

### 1.0a The 2026-11-23 refresh

**Refresh at `4506a2e8` (main, after the compiler work of opt-experiments.md
17-19: integers written into string chains, drop loops, recursion inlined
once, records that never escape kept in a local, small allocations inline),
pinned (section 2), boost on except for TPC-H (run.sh's fixed clock);
PostgreSQL re-run on every suite; results in
`~/Work/lexdb-bench/saved/results/2026-11-23-refresh/` (`run_all.sh`).**

| | 2026-11-18 | 2026-11-23 | PostgreSQL today |
|---|---:|---:|---:|
| point selects, 1 / 8 / 32 clients (1 process) | 88,000 / 151,000 / 145,000/s | **92,300 / 164,800 / 160,100/s** | 82,100 / 448,500 / 408,400/s |
| point selects, 3 replicas, 1 / 8 / 32 clients | 87,000 / 334,000-340,000 / 401,000/s | 91,000 / 363,000-368,000 / **434,000-439,000/s** | (4 cores: above) |
| updates, 1 / 8 / 32 clients | 3,691 / 16,687 / 38,711/s | 3,654 / 16,400 / 42,300/s | 1,644 / 6,735 / 26,260/s |
| mixed: replica selects / master updates | 321,000-324,000 / 15,000-15,400/s | 347,600-349,600 / 15,100-15,300/s | |
| commit latency p50 / p99 / p99.9 / max (8 clients) | 0.42 / 1.38-1.40 / 4.2-4.3 / 9.2-9.6 ms | 0.44 / 1.35-1.40 / 3.84-3.86 / 8.4-9.9 ms | |
| replica lag under the mixed load, p50 / p99 | 0.26-0.29 / 0.39-0.46 ms | 0.24-0.26 / 0.49-0.55 ms | |
| 35 analytic queries, lexdb CPU / PG one core, lexdb wall / PG 4 processes | 0.69 / 1.19 | **0.54 / 1.04** (33 of 35 level or ahead of one core) | |
| TPC-H SF1, summed (boost off) | 8,910 ms (11-22, PG not re-run) | 8,943 ms | 14,610 one core / 8,818 four processes |
| COPY narrow / wide / wide + 2 indexes / no key / 10M narrow (not pinned) | - / 1.54 / 6.74 / 3.16 / 5.51 s | 0.46 / 1.44 / 6.31 / 2.98 / 4.85 s | 0.59 / 1.81 / 4.74 / 1.52 / 5.72 s |
| COPY peak RSS, wide / wide + 2 indexes / 10M narrow | 758 / 1,638 / - MB | 764 / 1,680 / 3,256 MB | |

- **The analytic ratios** are each run's median CPU (lexdb against PG one
  core) and median wall (lexdb against PG four processes), geometric mean
  over the 35 queries; 2026-11-18's files give 0.69 by this method (0.63
  was recorded then by another). lexdb's own CPU is 16% lower than on
  2026-11-18 (geometric mean): the text joins 28-33% (`join_text_rows` 93
  to 63 ms, `join_text_agg` 90 to 60, `join_text_group` 141 to 101), `minmax_text` 86 to 57, `window`
  195 to 122. PostgreSQL's figures moved within 2%.
- **Point selects** +5 to +10% on one process and +5 to +9% with replicas,
  where they are now above PostgreSQL on the same four cores at 32 clients
  (434,000-439,000 against 408,400). The compiler work of opt-experiments.md
  17-19 moved the in-process instructions per select by less than 0.5%; the
  rest of the change is the lexdb work since 2026-11-18.
- **Updates** at 32 clients 38,700 to 43,500 over the rounds (median 42,300):
  1.6 times PostgreSQL. Commit latency p99 was still the 1.35-1.40 ms of the
  owned-string migration; the checkpoint's steps of one leaf (not two) bring it
  to 0.97-0.98 ms (the row of the record after this one; lexdb.md 9.136).
- **TPC-H**: lexdb on one core level with PostgreSQL on four processes in
  total (8,943 against 8,818 ms), geometric mean 0.67 against one core
  (section 1.6).
- **Aggregates** (vspg; ms, median of the three rounds): lexdb 2.7 / 25.7 /
  28.6 / 67.0 / 60.6 against PG one core 19.8 / 58.3 / 47.3 / 86.6 / 60.6
  and PG four processes 15.5 / 26.5 / 22.5 / 36.5 / 30.0. q4 and q5 overlap
  the update rounds' checkpoints as before (q5 26.3 ms in round 1, 60.6 and
  65.5 after).
- **SQL Server** was not re-run (its container was down): no bcp column.

### 1.00 The 2026-11-18 refresh

**Refresh at `eababf57` (main), pinned (section 2), boost on as before;
results in `~/Work/lexdb-bench/saved/results/2026-11-18-refresh/`.** The
sections below (1.1 to 1.5) are the 2026-11-15 figures; what changed:

| | 2026-11-15 | 2026-11-18 | PostgreSQL today |
|---|---:|---:|---:|
| point selects, 1 / 8 / 32 clients (1 process) | 80,100 / 133,900 / 128,400/s | **88,000 / 151,000 / 145,000/s** | 81,000 / 445,000 / 405,000/s |
| point selects, 3 replicas, 1 / 8 / 32 clients | 79,600 / 244,000-346,000 / 377,000/s | 87,000 / 334,000-340,000 / **401,000/s** | (4 cores) |
| updates, 1 / 8 / 32 clients | 3,726 / 17,846 / 40,124/s | 3,691 / 16,687 / 38,711/s | 1,660 / 6,859 / 26,700/s |
| mixed: replica selects / master updates | 317,000-319,000 / 16,500/s | 321,000-324,000 / 15,000-15,400/s | |
| commit latency p50 / p99 / p99.9 / max (8 clients) | 0.42 / 0.88-0.91 / 3.9-4.4 / 8.0-11.1 ms | 0.42 / **1.38-1.40** / 4.2-4.3 / 9.2-9.6 ms | |
| replica lag under the mixed load, p50 / p99 | 0.23-0.26 / 0.80-1.27 ms | 0.26-0.29 / **0.39-0.46** ms | |
| 35 analytic queries, lexdb / PG one core (CPU) / PG 4 processes (wall) | 0.78 / 1.30 (not pinned) | **0.63 / 1.19** (pinned; 25 of 35 level or ahead) | |
| COPY wide / wide + 2 indexes / no key / 10M narrow (not pinned) | 1.48 / 7.11 / 3.29 / 5.32 s | 1.54 / 6.74 / 3.16 / 5.51 s | 1.79 / 4.54 / 1.32 / 5.53 s |
| COPY peak RSS, wide / wide + 2 indexes | 583 / 1,181 MB | **758 / 1,638 MB** | |

- **Updates** fell 52% at 32 clients with the owned-string migration
  (`9aeeeadb`: a leaf copied for snapshots per update, each key and value
  a malloc); restored by `eababf57` (keys one counted array, values each
  counted). Before it: 19,300/s at 32 clients.
- **Commit latency p99** rose 0.81 to 1.39 ms with the migration (the
  pre-migration binary measured today: 0.80-0.82); `eababf57` brought the
  max back (15-18 to 9.2-9.6 ms), not p99. Not resolved.
- **COPY's peak memory** rose about 30% with the migration (580 to 740 MB
  wide, 1,178 to 1,582 MB with indexes, measured today on the old and new
  binaries; `eababf57` adds 2-4%); the time is level. A leaf's keys and
  values were slices of one string (one allocation a page, 9.13) and are
  now each their own. Not resolved.
- **Aggregates** (1.3): vspg runs them after the update rounds, and they
  overlap that load's checkpoints (q4 36 to 59 ms, q5 49 to 59 ms over the
  rounds). On a settled server lexdb is faster than before the migration
  (q4 30.5 against 37.5 ms, q5 22.0 against 26.5): measure them settled.
- **Text columns** (`d0f00b92`, review finding 2): a batch keeps a text
  column as one buffer plus offsets, and the wire writes each value's
  bytes at once (`bytesGrow`). lexdb's own CPU on the 35 analytic queries
  fell 6.7% (geometric mean; PostgreSQL not re-run): `select *` of 1M rows
  -23%, text hash joins -19 to -24%. TPC-H level (+0.7% instructions).
- **The analytic data:** `la/base2` (2026-11-15) holds a page in the
  T_LEAF format, which lexdb no longer reads since 5808f012 (it gives
  "page 23349: type 2"); `la/base3` is the same data loaded by the
  current binary (results checked against PostgreSQL's).

## 1.0 As of 2026-11-15

lexdb at `exp/ckpt-incremental` (checkpoints from a cut, lexdb.md 9.136)
for sections 1.1 to 1.3, pinned (section 2: both servers on the same four
physical cores, clients on the other four); at `478d49f6` (main, not
pinned) for 1.4 and 1.5. PostgreSQL 18.6; SQL Server 2022 CU27. The host
and the rules are in section 2.

### 1.1 OLTP: pgbench, 1M rows (`bench/sock/vspg.sh`, `bench/repl/vsrep.sh`)

PostgreSQL on 4 cores; lexdb as one process, and as its master with 3 read
replicas (4 processes, lexdb's shape), on the same 4 cores. The median of
3 rounds of 10 s (replicas: two runs); server CPU an operation in µs.

| | lexdb, 1 process | lexdb, 3 replicas | PostgreSQL (4 cores) | lexdb / PG |
|---|---:|---:|---:|---:|
| point selects, 1 client | 80,100/s, 12.4 µs | 79,400-79,900/s, 12.4 µs | 75,900/s, 9.0 µs | 1.05 × |
| point selects, 8 clients | 133,900/s, 7.5 µs | 244,200-345,800/s, 8.2-8.7 µs | **426,000/s**, 9.3 µs | 0.57-0.81 × (replicas) |
| point selects, 32 clients | 128,400/s, 7.8 µs | 376,000-377,700/s, 7.9 µs | 386,600/s, 10.3 µs | 0.97 × (replicas) |
| updates, 1 client | **3,726/s**, 74 µs | | 1,650/s, 98 µs | **2.26 ×** |
| updates, 8 clients | **17,846/s**, 34 µs | | 6,793/s, 61 µs | **2.63 ×** |
| updates, 32 clients | **40,124/s**, 25 µs | | 26,040/s, 42 µs | **1.54 ×** |

Updates are on the master: replicas serve only reads. With replicas,
mixed: 8 clients updating on the master and 24 reading on the replicas give
16,500-16,600 updates/s and 316,900-319,500 selects/s together.

Pinned, PostgreSQL's point selects are much faster than under the earlier
`CPUQuota=400%` over every CPU (426,000 against 342,700/s at 8 clients,
386,600 against 270,800 at 32): with four whole cores it no longer shares
them with its clients or SMT siblings. lexdb's replicas run 8 clients'
selects at 244,000 to 346,000/s from run to run (not yet looked at).

### 1.2 Commit latency and read replicas

The master's commit latency (`bench/sock/commitlat.sh`: the
master alone, pgbench updates, 8 clients, 20 s, every commit logged; two
runs, and one of the script). The checkpoint's 70 ms stall (lexdb.md 9.135) is gone (9.136):

| commit latency | p50 | p99 | p99.9 | max |
|---|---:|---:|---:|---:|
| before 9.136 (518f8d9d) | 0.42 ms | 0.72-0.76 | 4.2-4.5 | 70 |
| now | 0.42 ms | 0.88-0.91 | 3.9-4.4 | **8.0-11.1** |

A commit visible on a replica (`bench/repl/probe2.py`): from the master's
commit acknowledgement to the first read on a replica that shows it, to
within one read (about 0.1 ms); replicas show only commits the master has
made durable. The acceptance test is p99 under 1 ms at the mixed load
above. Two runs, pinned:

| | p50 | p90 | p99 | p99.9 | max |
|---|---:|---:|---:|---:|---:|
| idle | 0.08-0.12 ms | 0.14-0.21 | 0.55-1.46 | 2.2-2.3 | 2.2-2.4 |
| mixed load | 0.23-0.26 ms | 0.31-0.36 | **0.80-1.27** | 3.8-4.3 | 4.4-5.2 |

Unpinned (before), p99 was 0.24 idle and 0.54-1.12 under load. Pinned to 4
cores, four busy processes and the kernel's I/O workers share them, and
p99 sits about 1 ms with or without 9.136, idle too. The probe times from
the acknowledgement, so a master stall delays the acknowledgement and
hides from it: the commit latency above is where the checkpoint showed.

### 1.3 Aggregates on t, 1M rows (`vspg.sh`; ms, best of 5, median of 3 rounds)

| query | lexdb | PG one core | PG 4 processes |
|---|---:|---:|---:|
| `count(*)` | **3.9** | 19.4 | 12.1 |
| 4 aggregates `WHERE n > 10` | **24.2** | 59.7 | 26.7 |
| `sum(v)` with three conditions | 26.2 | 48.6 | **23.0** |
| `GROUP BY g`, 3 aggregates | 67.5 (63 to 69) | 88.1 | **37.6** |
| `GROUP BY n WHERE v % 2 = 0` | **23.8** | 62.3 | 35.8 |

lexdb runs a query on one thread. `GROUP BY g` took 30 to 66 ms unpinned
over the day and 63 to 69 pinned (not yet looked at). The results are
checksummed and the same on both.

### 1.4 Analytic queries: 35 queries over w, d, t, cr (`saved/vec/bench.py`; lexdb-engines.md 7)

| geometric mean, 34 queries | lexdb / PostgreSQL |
|---|---:|
| server CPU, PostgreSQL on one core | **0.78** |
| wall time, PostgreSQL on one core | 0.82 |
| wall time, PostgreSQL at 4 processes | 1.30 |

23 of 34 level or ahead on one core. Behind: returning every column of 1M
rows (1.7 ×), hashing text keys (1.2 to 1.7 ×), windows (1.4 ×), 20k
single-statement point lookups (1.4 ×). Against 4 processes PostgreSQL's
parallel aggregates and hash joins are 2.3 to 4.6 × faster.

### 1.5 Bulk loads and commits (lexdb.md 9.133)

| `\copy` / `bcp -c`, 1M rows unless said | lexdb | PostgreSQL 18 | SQL Server bcp |
|---|---:|---:|---:|
| narrow: int key, int, text | **0.55 s** | 0.58 s | 1.17 s |
| wide: 12 columns, 174 MB | **1.48 s** | 1.79 s | 3.34 s (2.84 TABLOCK) |
| wide, 2 secondary indexes | 7.11 s | **4.81 s** | 7.40 s |
| wide, no key | 3.29 s | **1.39 s** | 2.28 s |
| narrow, 10M rows | **5.32 s** | 5.81 s | 10.86 s |

| single-row autocommit inserts (pgbench `ins.sql`) | lexdb | PostgreSQL |
|---|---:|---:|
| 1 client | **3,843/s** | 1,577/s |
| 4 clients | **9,359/s** | 3,354/s |
| 16 clients | **33,976/s** | 13,073/s |

`INSERT ... SELECT generate_series` loads (`vspg.sh`): acct (2 ints) lexdb
1.26 s, PostgreSQL 0.90; t (4 ints, a text) 2.54 s and 1.07.

### 1.6 TPC-H derived, SF1 (`bench/tpch/run.sh`; ms, warm, median of 3)

**2026-11-23, main `4506a2e8`, lexdb and PostgreSQL both run (boost off, the
fixed clock; one core each, PostgreSQL also at four processes; all 22 results
checked against PostgreSQL's):** lexdb summed **8,943 ms** against
PostgreSQL's **14,610** on one core and **8,818** with four processes: level
in total with four processes. Geometric mean 0.67 of one core's wall (0.63 of
its server CPU), 1.08 of four processes'; 17 of 22 level or ahead of one
core. lexdb's sum is within 0.4% of `647ce4d5`'s run (8,910), each query within
5% (q18 600 to 626, q1 1,573 to 1,607); PostgreSQL ran 2.3% faster on one core and 5.2% faster on four than in
the `01b0250c` run. Worst against one core: q20 245 / 124 (1.97), q11 91 /
61 (1.50), q10 448 / 390 (1.15), q22 101 / 87 (1.17), q15 379 / 332 (1.14).
Raw: `~/Work/lexdb-bench/saved/results/2026-11-23-refresh/tpch-out`.

| ms | lexdb `4506a2e8` | PG one core | PG four processes |
|---|---:|---:|---:|
| q1 | 1,607 | 3,452 | 874 |
| q2 | 38 | 158 | 134 |
| q3 | 524 | 545 | 350 |
| q4 | 141 | 183 | 101 |
| q5 | 160 | 311 | 172 |
| q6 | 182 | 273 | 201 |
| q7 | 408 | 571 | 282 |
| q8 | 156 | 221 | 139 |
| q9 | 1,576 | 1,732 | 746 |
| q10 | 448 | 390 | 167 |
| q11 | 91 | 61 | 61 |
| q12 | 443 | 855 | 257 |
| q13 | 683 | 776 | 777 |
| q14 | 139 | 141 | 93 |
| q15 | 379 | 332 | 332 |
| q16 | 225 | 261 | 109 |
| q17 | 22 | 538 | 533 |
| q18 | 626 | 2,743 | 2,997 |
| q19 | 37 | 40 | 37 |
| q20 | 245 | 124 | 124 |
| q21 | 711 | 817 | 285 |
| q22 | 101 | 87 | 49 |
| all 22, summed | 8,943 | 14,610 | 8,818 |


**Since, lexdb alone (2026-11-22, main `647ce4d5`, after Q8 R8 and the
descents slice), against the PostgreSQL figures of the `01b0250c` run
below (PostgreSQL not re-run):** lexdb summed **8,910 ms** (mean of two runs
alternated with main `7ff69abe`'s 9,325, its second q15 outlier left out),
against PostgreSQL's 14,960 on one core and **9,300 with four processes:
lexdb on one core is now below PostgreSQL on four**. Level or ahead of one
core on 17 of 22; geometric mean 0.64. The key searches compare 8-byte
words of the keys before the strings, and a range read's batch is sized per
range (lexdb-tpch-perf.md 4.7): q3 644 to 528, q8 198 to 157, q10 483 to
449, q20 272 to 246, q4 164 to 140, q17 28 to 22. Worst against one core:
q20 246 / 133 (1.85), q11 91 / 63 (1.44), q22 103 / 88 (1.18), q10 449 /
402 (1.12), q15 373 / 349 (1.07). Logs: `~/tpch-w/ds/logs`.

| ms | lexdb `647ce4d5` | PG one core | PG four processes |
|---|---:|---:|---:|
| q1 | 1,573 | 3,277 | 881 |
| q2 | 39 | 167 | 144 |
| q3 | 528 | 564 | 386 |
| q4 | 140 | 194 | 111 |
| q5 | 162 | 334 | 188 |
| q6 | 182 | 282 | 220 |
| q7 | 405 | 597 | 309 |
| q8 | 157 | 236 | 162 |
| q9 | 1,594 | 1,805 | 785 |
| q10 | 449 | 402 | 183 |
| q11 | 91 | 63 | 69 |
| q12 | 438 | 873 | 264 |
| q13 | 697 | 892 | 918 |
| q14 | 140 | 153 | 101 |
| q15 | 373 | 349 | 351 |
| q16 | 227 | 261 | 103 |
| q17 | 22 | 564 | 566 |
| q18 | 600 | 2,844 | 3,053 |
| q19 | 37 | 45 | 43 |
| q20 | 246 | 133 | 137 |
| q21 | 707 | 837 | 273 |
| q22 | 103 | 88 | 50 |
| all 22, summed | 8,910 | 14,960 | 9,300 |

**Since, lexdb alone (2026-11-22, main `f1623851`), against the
PostgreSQL figures of the `01b0250c` run below (PostgreSQL not re-run):**
lexdb summed **9,481 ms** (mean of two runs alternated with main
`1a561b87`'s 11,113), against PostgreSQL's 14,960 on one core and 9,300
with four processes. Since `01b0250c`: Q8 R1-R7 (the pipeline runs nearly
every query), the OR of index paths (q19 86.9 to 41.8 ms, PostgreSQL 45;
lexdb-optimizer.md 52) and conditions on a column leaf's bytes
(lexdb-tpch-perf.md 4.6: q6 176, q12 442, q7 405, q21 722, q22 115 ms).
Worst against one core now: q20 262 / 133 (1.97), q11 95 / 63 (1.52),
q22 115 / 88 (1.30), q10 503 / 402 (1.25), q3 649 / 564 (1.15). Logs:
`~/tpch-w/perf2`, `~/tpch-w/q19b`.

**Now, main `01b0250c` (2026-11-20, after optimizer Q4-Q6), the same
setup, lexdb and PostgreSQL in the same run (one run each, lexdb `-O`):**
summed 12,239 ms against PostgreSQL's 14,960 on one core; **geometric mean
0.94 on wall** (was 1.03), 0.85 on server CPU; level or ahead on 11 of 22
(was 9); against PostgreSQL's four processes 1.47 (sum 9,300; was 1.58).
Since `0f96fee9`: Q4's key-ordered index read (q4 0.9, q14 1.1, q15 2.5 to
1.8), Q6's bushy build groups (q7 1.2 from about 1.6, q21 1.3); Q5 changed
no TPC-H plan. Worst ratios against one core: q19 2.1, q20 2.1, q11 1.9,
q22 1.9, q15 1.8, q6 1.6. Results: `~/tpch-w/int/out-pgcmp-01b0250c`.

| | lexdb `01b0250c` | PG one core | ratio | PG four processes |
|---|---:|---:|---:|---:|
| q1 | 1,719 | 3,277 | 0.52 | 881 |
| q4 | 183 | 194 | 0.94 | 111 |
| q6 | 459 | 282 | 1.63 | 221 |
| q7 | 702 | 597 | 1.18 | 309 |
| q11 | 117 | 63 | 1.87 | 69 |
| q15 | 633 | 349 | 1.82 | 351 |
| q18 | 694 | 2,844 | 0.24 | 3,053 |
| q19 | 95 | 45 | 2.12 | 43 |
| q20 | 286 | 133 | 2.15 | 137 |
| q21 | 1,106 | 837 | 1.32 | 273 |
| q22 | 166 | 88 | 1.89 | 50 |
| all 22, summed | 12.24 s | 14.96 s | | 9.30 s |

**Before, main `0f96fee9` (2026-11-20), the same setup, lexdb and PostgreSQL
both run today (one run each, lexdb built with `-O`):** summed 13,435 ms
against PostgreSQL's 15,231 on one core (PostgreSQL ran 9% slower than its
18 Nov figure: the machine's state, not lexdb); geometric mean 1.03 on wall,
0.94 on server CPU; level or ahead on 9 of 22; against PostgreSQL's four
processes 1.58 (sum 9,713). q1, q8 and q17 differ from PostgreSQL only in
decimal formatting, as before. Since 18 Nov: the batch-gaps work (q16
-16%) and the dialect packages; the 20 Nov gate binaries, built without
`-O`, were about 14% slower on q1 (lexdb-layers.md 6.3, Q1). Worst ratios
against one core: q15 2.5, q20 2.2, q11 2.1, q19 2.1, q22 1.8.
Results: `~/tpch-w/int/out-pgcmp-0f96fee9`.

**Before, main `aaadeb1e` (2026-11-18), the same setup:** summed 12,984 ms
against PostgreSQL's 13,955 (one core); geometric mean 0.98, below 1 for
the first time; level or ahead on 9 of 22. The runtime's string compare
compares short strings 8 bytes at a time (no memcmp call): lexdb's B-tree
searches. Results: `~/tpch-w/int/out-main-aaadeb1e`.

**Before, main `89cf0a59` (2026-11-18), the same setup:** summed 13,524 ms
against PostgreSQL's 13,955 (one core): lexdb's sum is below PG's for the
first time; geometric mean 1.03. q7 942 ms (1.61×), q21 1,226 (1.49×) after
the hash cut (lexdb-layers.md 6.2.13); the rest within run spread of
`48c22c45`. Results: `~/tpch-w/int/out-main-89cf0a59`.

**Before, main `48c22c45` (2026-11-18):** lexdb alone, one run, boost off
(3.8 GHz), the setup below; PostgreSQL's times are its one-core run at
`94536d12` (same machine, clock and data). After the layered redesign's
pipeline (P1-P3), the owned-string migration and its review. **Geometric
mean of lexdb / PG one core: 1.05**; summed 14,083 ms against 13,955; level
or ahead on 9 of 22. Results: `~/tpch-w/int/out-main-48c22c45`.

| | lexdb `48c22c45` | PG one core | ratio |
|---|---:|---:|---:|
| q1 | 1,714 | 3,300 | 0.52 |
| q3 | 809 | 516 | 1.57 |
| q7 | 1,192 | 585 | 2.04 |
| q9 | 1,935 | 1,732 | 1.12 |
| q11 | 129 | 61 | 2.12 |
| q17 | 36 | 579 | 0.06 |
| q19 | 101 | 40 | 2.53 |
| q20 | 279 | 123 | 2.27 |
| q21 | 1,448 | 820 | 1.77 |
| q22 | 171 | 88 | 1.94 |
| all 22, summed | 14.08 s | 13.96 s | |


lexdb at `1744ef99` (main, 2026-11-16) against PostgreSQL 18.6 with
parallel query off, both pinned to CPUs 0-3, conventional secondary
indexes (`bench/tpch/indexes.sql`). **Geometric mean of lexdb / PG one
core: 3.77** (wall; 3.52 server CPU); level or ahead on 2 of 22 (q2, q17).
19 queries give PostgreSQL's checksum; q1, q8 and q17 differ in decimal
scale only. Results: `~/tpch/out-baseline-1744ef99`. The plan comparison
is `lexdb-tpch-plans.md`; the work to close the gap is `lexdb-tpch-perf.md`.

| | lexdb | PG one core | ratio |
|---|---:|---:|---:|
| q1 | 15,925 | 2,833 | 5.6 |
| q4 | 4,004 | 180 | 22.2 |
| q7 | 5,113 | 565 | 9.1 |
| q13 | 5,938 | 818 | 7.3 |
| q21 | 13,525 | 687 | 19.7 |
| q22 | 1,200 | 76 | 15.9 |
| q17 | **37** | 515 | 0.1 |
| all 22, summed | 66.0 s | 12.5 s | |

**At a fixed clock, main `94536d12` (2026-11-16):** the same setup with the
CPU boost off for both engines (3.8 GHz; `run.sh` turns it off and records
it in `config.txt`), after the first merges of the perf work (exec steps 1
and 2a, semi, joinorder, outer). **Geometric mean of lexdb / PG one core:
2.48** (wall; 2.31 server CPU; 4.51 against four processes); level or
ahead on 4 of 22 (q1, q2, q17, q18). Checksums as at the baseline.
Results: `~/tpch-w/int/out-main-94536d12-full`. The baseline column ran
with boost on, so it is up to ~20% faster than it would be at this clock:
PostgreSQL's own sum moved from 12.5 s to 14.0 s between the two.

| | lexdb `1744ef99` (boost on) | lexdb `94536d12` | PG one core | ratio |
|---|---:|---:|---:|---:|
| q1 | 15,924 | 2,527 | 3,300 | 0.8 |
| q2 | 61 | 70 | 160 | 0.4 |
| q3 | 2,642 | 2,499 | 516 | 4.8 |
| q4 | 4,004 | 666 | 201 | 3.3 |
| q5 | 1,703 | 1,166 | 280 | 4.2 |
| q6 | 1,061 | 666 | 512 | 1.3 |
| q7 | 5,113 | 1,939 | 585 | 3.3 |
| q8 | 425 | 474 | 240 | 2.0 |
| q9 | 4,296 | 5,370 | 1,732 | 3.1 |
| q10 | 1,612 | 1,826 | 681 | 2.7 |
| q11 | 197 | 231 | 61 | 3.8 |
| q12 | 1,231 | 1,508 | 944 | 1.6 |
| q13 | 5,938 | 1,226 | 789 | 1.6 |
| q14 | 696 | 807 | 161 | 5.0 |
| q15 | 1,413 | 1,239 | 620 | 2.0 |
| q16 | 580 | 703 | 260 | 2.7 |
| q17 | 37 | 45 | 579 | 0.1 |
| q18 | 2,731 | 1,268 | 1,261 | 1.0 |
| q19 | 463 | 572 | 40 | 14.3 |
| q20 | 1,140 | 1,431 | 123 | 11.6 |
| q21 | 13,525 | 8,634 | 820 | 10.5 |
| q22 | 1,200 | 745 | 88 | 8.5 |
| all 22, summed | 66.0 s | 35.6 s | 14.0 s | |

## 2. Host and rules

- **Host:** AMD Ryzen 7 8745HS (8 cores, 16 threads), 46 GB, bare-metal
  Linux 7.2.15 (Arch/Omarchy). NVMe WD Blue SN570 1 TB (a consumer drive: no
  power-loss protection, volatile write cache, FUA), under LUKS (dm-crypt),
  btrfs; I/O scheduler kyber. Every data directory is NOCOW (`chattr +C`).
- **PostgreSQL 18.6:** `shared_buffers` 1 to 4 GB (all data in memory),
  otherwise its defaults: `fsync`, `synchronous_commit` on,
  `wal_sync_method = fdatasync`.
- **SQL Server 2022 CU27** (Developer, the `lxl-mssql` podman container,
  `lexell/tools/mssql_container.sh`), database in SIMPLE recovery: a
  reference, not tuned.
- **lexdb:** its defaults (io_uring, the O_DSYNC log, the page file through
  the kernel's cache).
- **The user's rules:**
  - PostgreSQL in parallel is capped at 4 processes, lexdb's shape (a main
    process and 3 replicas): `max_parallel_workers_per_gather = 3`,
    `max_parallel_workers = 3`. Figures with all its CPUs are not
    comparable (before 2026-11-15).
  - **Pinned, no shared cores** (since 2026-11-15, the ckpt-incremental
    rows): the server under test (lexdb and its replicas, or PostgreSQL) on
    CPUs 0-3, their SMT siblings 8-11 idle; pgbench, psql and the probes on
    4-7 and 12-15. On this CPU a core's siblings are N and N+8
    (`/sys/devices/system/cpu/cpu*/topology/thread_siblings_list`). The
    scripts take `SERVER_CPUS` and `CLIENT_CPUS`. Before, nothing was
    pinned and PostgreSQL had `CPUQuota=400%` over all 16: those rows are
    not comparable with pinned ones.
  - One benchmark at a time, on a quiet machine (load under 1).
  - Results are checked: row counts, checksums, or column sums.
- **Warm vs cold:** every figure here is warm (data in memory) unless it
  says cold.

## 3. The suites, and how to run them

| suite | command | what |
|---|---|---|
| OLTP and aggregates | `lexell/bench/sock/vspg.sh LEXDB WORKDIR 3 10 1 8 32` | pgbench point selects and updates (prepared, Unix sockets), five aggregates, two loads; each server a systemd unit, its CPU from the cgroup |
| read replicas | `lexell/bench/repl/vsrep.sh LEXDB WORKDIR OUT` (WORKDIR: vspg.sh's) | 3 replicas: point selects, the mixed load, the lag probe |
| commit latency | `lexell/bench/sock/commitlat.sh LEXDB WORKDIR OUT` (WORKDIR: vspg.sh's) | the master alone, pgbench updates, every commit's latency (p50 to max) |
| analytic queries | `~/Work/lexdb-bench/saved/vec/bench.py` over `~/Work/lexdb-bench/hp/q.txt` (`.../2026-11-15-refresh/query_run.sh`, `cmp.py`) | 35 queries over w (1M), d, t (1M), cr; the scratch PostgreSQL `saved/pg18` |
| bulk loads | `.../2026-11-15-refresh/copy_run.sh` (`bench.py`, `bcp.sh`, `gen.py`) | `\copy` and `bcp` of generated files |
| commits | pgbench `-M simple -f ins.sql -c N -T 10` | single-row autocommit inserts |
| JSONBench | `lexell/bench/jsonbench/run.sh LEXDB WORKDIR [SIZE] [RUNS]` | ClickHouse's JSONBench (Bluesky events in one JSONB column, 5 analytical queries), its PostgreSQL DDL, load and queries unchanged; 1M or 10M documents; lexdb against PG one core and four processes, load time and size |
| TPC-H derived | `lexell/bench/tpch/run.sh LEXDB WORKDIR [SF] [RUNS]` | 22 TPC-H queries over dbgen at SF1/10, conventional indexes, lexdb against PG one core and four processes; plan findings in `lexdb-tpch-plans.md` |

The raw results of each run: `~/Work/lexdb-bench/saved/results/<date>-*/`.
The TPC-H-like workload (`design/experiments/workload.lxl`) compares
lexdb's own planners, not engines (lexdb-optimizer.md 34, 46).

## 4. The record

Newest first. lexdb / PostgreSQL ratios above 1 favour lexdb for rates,
below 1 for times.

| date | lexdb | suite | headline | detail |
|---|---|---|---|---|
| 2026-12-01 | `c7c2ce59` (`lib/json` AVX2 stdlib integration, single core) | JSON output over TPC-H SF1, JSONBench 1M/10M (plain & compressed, warm), 1M `@>` needle (3 reps, boost off, pinned 0-3); PK select `perf stat` | Replaced custom JSON scanning, validation, escaping, and formatting in `lexdb_json`/`lexdb_pipe`/`lexdb_copyjson` (-548 net lines) with `lib/json` (`ByteWriter`, `validateFast`, `writeJsonb`, `findField`/`findFieldBack`/`skipValueAt`, `eachScalar`, zero-DOM `rawContains`) + `BNode.JsonContains`. **JSON output**: geomean **0.59 → 0.52×** PG1 (**1.92× faster**, **2.99× less CPU**), **9/10 faster**: q1 0.5, q2 **88.0** (was 122.0, **5.0×** PG), q3 1.2, q4 **168.0** (was 221.0, **3.9×** PG), q5 1.6, q6 **162.4** (was 178.8), q7 2.1, q8 **707.6** (was 737.6, beats PG 730.6), q9 0.6, q10 **162.6** (was 183.0) ms; 10/10 MD5 match PG18. **JSONBench warm**: 1M **853.3 ms** (was 874.9, **2.32×** PG4; compressed **794.6 ms**, **2.49×** PG4), 10M **9.40 s** (was 9.72 s, **1.74×** PG4; compressed **8.60 s**, **1.90×** PG4). **Unindexed `@>` needle (1M)**: **3,272.6 → 185.5 ms (17.6× faster)**, matching PG1 `183.9 ms`. **PK select** (20k prepared, `LXL_HASH_SEED=1`): 34,398 vs 34,404 ins/stmt (equal). | `LEXDB.md`; `docs/lexdb/performance.md` JSON; `~/tpch/out-jsonout-c7c2ce59/` |
| 2026-11-30 | CREATE INDEX in bounded memory (this commit) | lineitem SF1 and SF5, one index at a time on a server just started, pinned 0-3, boost on (memory, not a clock comparison) | Peak memory above the start, cache 256 MB: SF1 +1.5 / +2.2 / +2.5 GB to +0.39 / +0.39 / +0.41 GB (date, two ints, text); SF5 +7.4 / +10.1 GB to +0.35 / +0.47 GB (date, text): the same at either size. Time with its checkpoint, cache 12.8 GB: SF5 date 18.3 to 16.2 s, text 59.3 to 42.6 s; cache 256 MB: SF5 date 17.0 to 22.7 s (checkpoints during the build), text 53.3 to 51.0 s. Runtime: retired heap chunks now returned (2.3 GB resident after the text index to 1.25 GB) | lexdb.md 9.154 |
| 2026-12-01 | JSON output a batch at a time (`6a4d94ca`, `66901a98`, single core) | JSON output over TPC-H SF1 (3 reps, boost off, pinned); TPC-H SF1 lexdb A/B; JSONBench 1M lexdb A/B | `6a4d94ca`: JSON objects in outputs written a batch at a time (q2 608 to ~100 ms, q4 748 to ~180 ms, boost on). `66901a98`: objects in aggregates' arguments too; a LATERAL aggregate subquery keyed on an integer run once per batch of parents (inner IN (keys), grouped; latPrefetch); key lists read together into full batches. Suite 1.22 to **0.59** of PG1 (geomean), 9/10 level or ahead: q1 0.6 (PG 1.4), q2 122.0 (439.0), q3 1.3 (2.7), q4 221.0 (656.9), q5 1.7 (2.7), q6 178.8 (220.2), q7 2.3 (2.8), q8 737.6 (730.6), q9 0.6 (1.3), q10 183.0 (133.9) ms; answers byte for byte. TPC-H SF1 A/B (`6a4d94ca` against `66901a98`): first full run q16 +40%, q17 +32%, q18 +22%; rerun of those four, alternated: within noise (q16 182/181 against 183/186 ms), 22/22 answers the same. JSONBench 1M: 879 to 872 ms | `docs/lexdb/performance.md` JSON; raw `saved/results/2026-12-01-jsonout-batch/` |
| 2026-12-01 | JSON needle queries (`d6bf4cd8`, single core) | JSONBench 1M: one did (3 events), a rare word in post text (2), `@>` the did; lexdb without and with skipping indexes on a copy, PG with JSONBench's index (median of 3, boost off, CPUs 0-3) | lexdb 259 / 501 / 3,273 ms; with `bloom_filter((data->>'did'))`, `ngrambf((data->'commit'->'record'->>'text'))`, `bloom_filter(data)` 82 / 109 / 268 ms (first run after a restart 1,680 / 2,514 / 267 ms, building summaries); PG1 0.15 / 278 / 184 ms; PG4 0.18 / 92 / 64 ms; answers the same. PG reads JSONBench's index past its leading columns (PG 18 skip scan); lexdb's `@>` is row at a time | `docs/lexdb/performance.md` JSON; `design/lexdb-json.md` 7 |
| 2026-12-01 | Skipping-index summaries no longer kept on disk (`d6bf4cd8`) | ClickBench 1M q19-q23 with `bloom_filter(UserID)`, `ngrambf(Title)`, `ngrambf(3, 2048, 3)(URL)`, disk-cold (server restarted, page cache dropped, before each of 3 runs) and warm, CPUs 0-3, boost off; copies of the ClickBench database | Kept summaries (by page number) gave wrong answers: an UPDATE of every row twice, checkpoints, then a restart (or later queries in the same process) skipped a matching row, since a freed page's number is reused and nothing on disk says which write of the tree a page is of (`exec_skip_reuse`); a page with one index's summary kept and another's not had the other's empty, skipping everything (`exec_skip_json`). Now none is kept, a scan builds the summaries of the indexes queries use (`wantQuery`), with cheaper building (one splitmix hash per gram, masks, counted bits, rolling gram words). Cold: no index 349-573 ms; old build 725-1,102 ms; this build 744-1,486 ms (first: 4,715-4,825 ms building all three for every leaf; 2,657-2,784 ms with faster hashing; 834-1,795 ms building only what is used). Warm 8.4-80.4 ms (old 9.9-95.4 ms). Point selects: instructions per statement equal | `docs/lexdb/skipping-indexes.md`; `design/lexdb-json.md` 7 |
| 2026-12-01 | JSON output suite (`9f0f5764`, single core) | JSON output over TPC-H SF1, new (`bench/jsonout`, 3 reps, boost off, pinned) | Ten queries building JSON from TPC-H's tables (rows as documents, flat objects, lateral `json_agg` nesting one and two levels, one array of all), each as a page and a bulk export, through the TPC-H harness. Needed first: whole rows as JSON (`to_json(t)`, `json_agg(t)` ...) and PostgreSQL's json text in `json_agg`, `json_build_array`, `json_object_agg` and nested json values; then 10/10 answers byte for byte. lexdb ahead on pages of rows, objects and arrays (q1 0.8 vs 1.4 ms, q3 2.0 vs 2.7, q9 0.7 vs 1.3), behind on nested pages (q5 3.4 vs 2.6, q7 3.3 vs 2.8) and every bulk export (q2 608 vs 439, q4 748 vs 656, q6 499 vs 212, q8 1,426 vs 713, q10 368 vs 131 ms): JSON is built in the row engine, a lateral subquery per parent row. PG's 4 processes plan none of them in parallel | `docs/lexdb/performance.md` JSON; raw: `saved/results/2026-12-01-jsonout/` |
| 2026-12-01 | JSONBench cold and compressed (`b5d8bb46`, single core) | JSONBench 1M and 10M, warm and disk-cold, plain and compressed (3 reps, boost off, pinned) | Disk-cold (`JB_COLD=1`: server stopped, page cache dropped, server started before every run): 1M **2.79 s** vs PG1 21.56, PG4 21.21 s; 10M **29.33 s** vs 218.53 / 179.02 s (Q2 reads its index alone: 2.77 vs 65.72 s). Compressed table (`JB_LEXDB_AM=compressed`): warm 1M **816 ms** (plain 875), 10M **8.75 s** (plain 9.72); cold 2.25 / 24.29 s; table + index 0.18 / 2.35 GB (plain 0.59 / 6.07, PG 0.73 / 7.40); load 19.4 / 296.8 s (plain 33.6 / 266.5, PG 11.1 / 119.2). Warm plain rerun: 875 ms / 9.72 s vs PG4 1,976 ms / 16.36 s. A first compressed run timed straight after its load was slower (1,187 ms: the load's checkpoint compressing leaves during the queries); the harness now takes a CHECKPOINT after loading. EXPLAIN ANALYZE of each query per mode kept: both use JSONBench's index (PG: Q1 a parallel seq scan, Q2-Q5 Index Scan; lexdb: Q1-Q2 the index's entries alone, Q3-Q5 its range then the documents) | `docs/lexdb/performance.md` JSON; raw: `saved/results/2026-12-01-jsonbench/` (`w1-out`, `w1-out-cold`, `w1c-*`, `w10-*`, `w10c-*`) |
| 2026-11-30 | Integer key chunks (`4b30c030`, single core) | JSONBench 1M and first 10M (3 reps, boost off, pinned) | An index range read in key order holds 8-byte primary keys as integers, 2M a chunk (was 262,144 texts): at 10M a chunk's keys were 2.6% of the table, now about 20%. 1M summed **974 to 853 ms** (Q3 481 to 377); 10M (first run): `964ddd28` 13.09 s, now **9.47 s** vs PG1 23.36 s, PG4 16.23 s; every query ahead of PG1, 4/5 of PG4 (Q3 4.59 s vs 3.51 s: PG's 4 processes); answers match. TPC-H SF1 lexdb A/B (`964ddd28` against `4b30c030`): summed 3,105 to 3,068 ms, no query over 5% slower, 22/22 answers the same. ClickBench 1M lexdb A/B (`0b6b9a87`, before steps 5a-5f, against `4b30c030`): 4,240 to 4,186 ms, q18/q28/q37 6-7% faster, none slower, 43/43 answers the same | `design/lexdb-json.md` 5; raw: `saved/results/2026-11-30-jsonbench/1m-stage5b/`, `10m-stage5b/`; TPC-H `~/tpch/out-ab-*`, ClickBench `~/clickbench-1m/out-ab-*` |
| 2026-11-30 | JSON steps 5a-5f (`964ddd28`, single core) | JSONBench 1M (3 reps, boost off, pinned) | JSON paths read as text are batch columns (5a); an IN list on an index expression is a lookup, read in key order (5d); a batch aggregate reads its JSON columns from an expression index's entries alone, a whole-table scan the whole index (5c); a path that is a part of a lookup's prefix takes the lookup's text; typed nodes for text-to-bigint casts, 'epoch' + interval * n and extract(hour FROM to_timestamp(n)) (5f); ORDER BY ... LIMIT over 50k groups cut before rows are made. Summed **4.33 s to 0.97 s**: Q1 605 to 96 ms, Q2 1,419 to 168, Q3 1,706 to 481, Q4 213 to 99, Q5 387 to 130; **0.45** of PG1's total, **0.51** of PG4's, every query ahead of both; answers match | `design/lexdb-json.md` 4-5; raw: `saved/results/2026-11-30-jsonbench/1m-stage5/` |
| 2026-11-30 | JSON stage 4 (single core) | JSONBench 1M (3 reps, boost off, pinned) | Vector skipping of nested values (quote-mask XOR, brackets outside strings only), the last long key looked for from its object's end, aggregate arguments and keys constant-folded (Q5's interval literal was parsed per row), `'epoch'` folded and zone-free, integer interval multiplication. Summed **6.26 s to 4.33 s**: Q1 990 to 605 ms, Q3 2,486 to 1,706 ms, Q5 648 to 387 ms; **2.0×** PG1, answers match | `design/lexdb-json.md` 2c; raw: `saved/results/2026-11-30-jsonbench/1m-stage4/` |
| 2026-11-30 | JSON stage 2b | JSONBench 1M (3 reps, boost off, pinned) | The conditions an expression index's equality prefix implies are not checked again on its rows (`dropImplied`; the level then keeps the index path). Summed **12.1 s to 6.3 s**: Q4 2,454 to 349 ms (PG 124), Q5 2,788 to 648 ms, Q2 2,611 to 1,790 ms; **3.3×** PG4 overall, answers match | `design/lexdb-json.md`; raw: `saved/results/2026-11-30-jsonbench/1m-stage2b/` |
| 2026-11-30 | JSON stage 1 (after `9741cb3c`) | JSONBench 1M (3 reps, boost off, pinned; PG rows from the first run) | `->` `->>` `#>` `#>>` read the value's text in place (no parse, no re-serialise), jsonb's sorted keys stop the scan, chains bound as one walk (`#jsonb_path`), index expressions normalised the same way so `idx_bluesky`'s three columns match. Summed **69.8 s to 12.1 s** (5.8×): Q1 5,904 to 994 ms, Q4 14,425 to 2,454 ms; still one core, **6.4×** PG4. Next: a JSON batch node for the parallel aggregation, and dropping the conditions an index range implies | `design/lexdb-json.md`; raw: `saved/results/2026-11-30-jsonbench/1m-stage1/` |
| 2026-11-30 | `6f78d5eb` | JSONBench 1M (new; 3 reps, boost off, pinned) | First run of ClickHouse's JSONBench, PostgreSQL's DDL and queries as published (lexdb gained column `COMPRESSION` for its DDL). lexdb is **16–116× slower** per query (summed 69.8 s against PG4 1.9 s, PG1 2.1 s), on one core; all 5 answers match. Cause (Q4 profile): `jsonb` is kept as text, so each `->`/`->>` parses the whole document again and writes `data->'commit'` back as text for the next operator to parse. Load 33.6 s vs 11.1 s; 0.59 vs 0.73 GB (`pg_total_relation_size`), 0.79 vs 1.55 GB on disk | `bench/jsonbench/README.md`; raw: `saved/results/2026-11-30-jsonbench/` |
| 2026-11-30 | `0484db26` | Compressed tables: TPC-H SF1 `lineitem` on disk (one COPY; sizes, so the clock does not matter; timings boost on, server on CPUs 0-3) | Disk: PostgreSQL 18.6 heap 922.4 MB + `lineitem_pkey` 134.9 MB = **1,057 MB**; lexdb plain **346 MB** (3.1x smaller), `USING compressed` 207 MB, with its dictionary **175 MB** (6.0x smaller than PostgreSQL). lexdb compressed against plain: cold scan of three decimals 379 vs 332 ms, warm 39 vs 55 ms; lookups by key the same (cold p50 0.20 vs 0.25 ms); 20k random updates 3.4 s both, their checkpoint 1.4 vs 0.6 s. All answers equal | design/lexdb.md 9.152, 9.153; chart lexdb-compression (LEXDB.md) |
| 2026-11-27 | `a751fe1d` (OLAP v3) | TPC-H SF1 (3 reps, boost off), ClickBench 1M (3 reps, boost off), PK select `perf stat` | Four targeted OLAP waves (zero I/O in `par.map` workers): (1) whole-leaf column-sliced `strFind` (`memmem`) pre-scan + `likeLeafEmpty` skip before `rs` alloc & zero-alloc `reuse`, `CondText` `elideComp`, `COLL_PAD` / `#bptrim` vectorization; (2) safe single-FROM derived-table flattening under aggregation (`tryFlattenFromSub`), PK-lookup hash build groups (`part ⋈_PK partsupp` as `JK_INT2`), sparse `JK_INT2` L1 `IntBloom` runtime filter + `lz.rtKern` inside `parReadWorker`; (3) `TopAgg` for `BA_SUM`, inline small-set `IntSet`, parallel 4-way bucket-direct `BA_CNTD_TEXT` via `TwoLevelArena`; (4) `scanRangesBatched` (one `colsPick` per leaf for consecutive sorted ranges), direct `groupOut` projection, and pre-kernel dense pushdown in `parReadWorker`. **TPC-H SF1** **3,253.6 ms** (was 4,192.0, **-22.4% / 1.29× faster**; **4.51×** vs PG1, **2.72×** vs PG4, geomean **0.31** wall / **0.37** CPU / **0.51** vs PG4, **22/22** vs PG1 and **17/22** vs PG4; `q9` 901.4→**323.3 ms** [**-64.1%**, **2.32×** PG4], `q3` 280.2→**222.6 ms**, `q10` 273.2→**222.7 ms**, `q13` 313.3→**255.7 ms**, `q5` 155.0→**130.2 ms**, `q6` 119.2→**102.5 ms**, `q7` 237.6→**208.0 ms**, `q21` 365.4→**337.1 ms**, `q1` 281.5→**260.7 ms** [**3.35×** PG4]); **ClickBench 1M** **4,775.5 ms** (was 5,121.2, **-6.8%**; **4.62×** vs PG1, **2.39×** vs PG4, geomean **0.24** wall / **0.29** CPU / **0.51** vs PG4, **43/43** vs PG1 and **43/43** vs PG4; `q5` 140.4→**80.7 ms** [**-42.5%**], `q23` 166.1→**102.9 ms** [**-38.0%**, beats PG4 `107.3 ms`], `q20` 136.0→**95.4 ms** [**-29.9%**, beats PG4 `110.6 ms`], `q39` 370.4→**265.5 ms** [**-28.3%**, CPU 801→**496.5 ms**], `q22` 120.3→**93.7 ms**, `q21` 117.3→**97.3 ms**); **prepared PK select** (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`, 20k) +0.003% (`1,046.24M` vs `1,046.21M`, zero OLTP regression). | performance.md; LEXDB.md; README.md |
| 2026-11-27 | `d2f235c4` (Parallel OLAP v2) | ClickBench 1M (3 reps, boost off), TPC-H SF1 (3 reps, boost off), PK select `perf stat` | Pure in-memory 4-core `par.map` scaling upgrade (zero I/O in workers): main-thread inline allocator restored after `lxllib_par_run` completes, `packNeededFast` projected contiguous column slab (eliminating full-width 105-col `str.clone()` copies and per-leaf heap allocs), in-place `C_ANY`/`T_FLEAF` decoding into `fleafBatches` + direct `apartKeys`/`apartVals` capture (eliminating 8,955 B+tree re-scans), `hashStr` 64-bit avalanche finalizer (eliminating 32× L1 collision storm on 12-byte composite keys like `q16`), bucket-direct `parMergePart` with `prePromote` + `getOrPut` + `top.oneOrd`, end-to-end parallel hash-join probe + aggregation (`parAggJoin`, incl. `RIGHT JOIN` per-worker `seen[][]`), vectorized pure `EXTRACT(YEAR FROM date)` & `CASE WHEN`, `LEAF_BATCH = 256`, and wide-table/small-scan cost gates: **ClickBench 1M** **5,121.2 ms** (was 6,747.6, **-24.1% / 1.32× faster**; **4.31×** vs PG1, **2.23×** vs PG4, geomean **0.25** wall / **0.31** CPU / **0.54** vs PG4, **43/43** vs PG1 and **41/43** vs PG4; `q16` 434.3→**116.7 ms** [**3.72×**], `q28` 283.2→**153.6 ms** [**1.84×**, **26.0×** PG1 / **7.02×** PG4], `q18` 331.4→**198.2 ms** [**1.67×**], `q35` 172.7→**99.0 ms** [**1.74×**], `q27` 242.1→**147.3 ms** [**1.64×**], `q33` 284.1→**191.0 ms**, `q34` 278.8→**191.6 ms**, `q32` 292.3→**213.5 ms**, `q36` 236.1→**185.3 ms**, `q39` 454.8→**370.4 ms**); **TPC-H SF1** **4,192.0 ms** (**3.50×** PG1, **2.11×** PG4, geomean **0.36** / **0.41** / **0.58**, **22/22** vs PG1 and **16/22** vs PG4; `q13` 390.6→**313.3 ms** [**-19.8%**], `q14` 119.0→**92.6 ms** [**-22.2%**, now beats PG4 `95.1 ms`], `q18` 126.4→**105.1 ms** [**-16.9%**], `q6` 126.0→**119.2 ms**, `q12` 218.5→**213.3 ms**); **prepared PK select** (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`, 20k) +0.16% (`659.1M` vs `658.1M`, zero OLTP regression). | performance.md; LEXDB.md; README.md |
| 2026-11-27 | `513bc194` (Cahill SSI + per-tree ring `wlog` + bulk `\copy`) | `sysbench` OLTP 1M + 3 replicas (`cpu-boost off`), 5-case `\copy` 1M–10M (unpinned & pinned), PK select `perf stat` | Ports & Grittner VLDB 2012 Theorem 2.1 Cahill SSI (`SsiCommit` + Check A/C with O(1) non-conflicting fast path, eliminating false single-edge OCC aborts), per-tree ring-buffer `wlog` (O(1) wraparound, zero 65k-entry clones), zero-alloc `commitOrder` identity sentinel, and direct `packEntries` + fused-WAL bulk load with immediate write-buffer release: **`sysbench oltp_read_write` (`SERIALIZABLE`)** 1t 1,166→**1,192 TPS** (**1.44×** PG), 8t 1,409→**1,654 TPS** (**+17.4%**, p95 11.24→**8.13 ms** [-27.7%], CPU 709.0→**604.1 µs/tx** [-14.8%], `40001` aborts 6,588→**3,902** [**-40.8%**]), 32t 867→**1,055 TPS** (**+21.7%**, p95 95.81→**71.83 ms** [-25.0%], CPU 1,150.5→**948.1 µs/tx** [-17.6%], aborts 13,545→**11,187**); **`sysbench` 3 replicas** `oltp_point_select` 1/8/32t 72.0k/389.3k/427.1k→**77.2k/391.8k/430.9k/s** (**1.19×/1.06×/1.29×** PG, -42% CPU), `oltp_read_only` 8t 10.5k→**10.9k/s**; **`sysbench` 1 proc** `oltp_point_select` 1/8/32t 76.2k/146.0k/145.4k→**76.9k/149.5k/146.7k/s**, `oltp_update_non_index` 1/8/32t 3.92k/18.39k/58.35k→**3.97k/18.54k/58.90k/s** (**2.88×/3.14×/2.56×** PG); **5-case `\copy`** (unpinned, 3 runs) narrow **0.26 s** / **224 MB** (was 301 MB, **-25.6%**), wide **1.07 s** / **619 MB**, wide + 2 idx **1.89 s** / **1,029 MB** (was 1,331 MB, **-22.7%**), wide no-key **1.13 s** (was 1.32 s, **-14.4%**) / **658 MB**, 10M narrow **2.61 s** / **2,103 MB** (was 2,873 MB, **-26.8% / -770 MB**); **prepared PK select** (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`, 20k) **508.9M** (vs `508.9M`, 0.00% regression). | performance.md; LEXDB.md; README.md |
| 2026-11-27 | `1405c7fb` (Parallel OLAP + remote-free fix) | TPC-H SF1 (3 reps), ClickBench 1M (3 reps), PK select `perf stat` | 4-thread `par.map` parallel OLAP scan (`parReadTable` with dense row compaction) & parallel aggregation (`parAggBatches` + `mergeParAgg` + sorted streaming `HAVING`), `par.threads()` + 4-worker wake on parked server I/O, lock-free `rt_hp.remote_free` worker cross-heap free return & queued chunk reuse (eliminating worker chunk RSS growth), and selective `parseNeeded` column-leaf directory parsing: **TPC-H SF1** **4,180.3 ms** (was 5,589.5, **-25.2% / 1.34× faster**; **3.51×** vs PG1, **2.11×** vs PG4, geomean **0.35** wall / **0.41** CPU / **0.57** vs PG4, **22/22** vs PG1 and **15/22** vs PG4; `q1` 808.6→**273.2 ms** [**2.96×**, **3.20×** PG4], `q18` 211.8→**126.4 ms** [**1.68×**], `q12` 401.7→**218.5 ms** [**1.84×**, beats PG4 `253.6 ms`], `q21` 518.7→**351.7 ms** [**1.47×**], `q7` 335.3→**243.0 ms** [**1.38×**, beats PG4], `q6` 164.4→**126.0 ms**, `q9` 1,110.4→**891.2 ms**, `q13` 461.7→**390.6 ms**, `q3` 264.2→**240.3 ms**; flat ~2.0 GB server RSS); **ClickBench 1M** (serial wide-table path + `parseNeeded`) **6,747.6 ms** (was 6,993.0, **-3.5%**; **3.27×** vs PG1, **1.69×** vs PG4, geomean **0.31** wall / **0.29** CPU / **0.67** vs PG4, **43/43**); **prepared PK select** (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`, 20k) **508.9M** (down from 637.5M with `feat/dyn-closures` devirtualization, 0% regression from parallel OLAP). | performance.md; LEXDB.md; README.md |
| 2026-11-27 | `48b393c0` (Wave 2 LexDB perf) | TPC-H SF1, ClickBench 1M (fresh reload, all 3 modes), `sysbench` OLTP 1M + 3 replicas, Social Graph 11q, LDBC LSQB SF0.1/SF1, PK select `perf stat` | Wave 2 LexDB optimizations across OLAP, OLTP/wire/locks, and property graphs: batched sibling-leaf `scanLeaves` (64 leaves/lock turn), composite-key `AggSt` `fv` elision + L2 `probeBufBatch` + `twoText` dict cache + `q1` expression/agg fusion + fast URL host extractor, single-shot autocommit & in-txn `FastSelPlan` + `Store.pointRead` / `Follower.pointRead`, zero-copy wire `Rd` + pre-framed `RowDescription` + fast int param parsing + zero-overhead hook guards, typed `LockEntry` lock table, in-place MVCC delta pruning, compact 16B/slot `FastInt2Set`, bottom-up `foldCountJoin` with zero-rehash `intoWeightedCount` & `neqOut` weight pushdown, and weighted `count+sum`. **Prepared PK select** **`-47.8%` `instructions:u`** (`1,222.5M → 637.5M`, 20k queries, `73.6k TPS` 1c); **sysbench 3 replicas** `oltp_point_select` 8t 345.5k→**389.3k/s** (+12.7%, **1.05×** PG), 32t 374.4k→**427.1k/s** (+14.1%, **1.28×** PG, -42% CPU), `oltp_read_only` 32t 10.9k→**11.5k/s** (**1.12×** PG); **sysbench 1 proc** `oltp_point_select` 1/8/32t 70.7k/127.1k/125.7k→**76.2k/146.0k/145.4k/s** (+8–16%), `oltp_write_only` 32t 5.5k→**9.9k/s** (+81%), `oltp_update_index` 32t 27.1k→**34.2k/s** (+26%, **1.63×** PG), `oltp_update_non_index` 32t 56.1k→**58.4k/s** (**2.54×** PG); **ClickBench 1M** **6,993.0 ms** (was 8,142.0, **-14.1%**; **3.16×** PG1, geomean **0.33** wall & CPU, **43/43**, **1.63× faster than 4-core PG on 1 core**; `q28` 821→**257.9 ms** [**3.18×**], `q0` 38.5→**17.0 ms**, `q19` 159.9→**86.0 ms**); **TPC-H SF1** **5,589.5 ms** (was 6,090.2, **-8.2%**; **2.62×** PG1, **1.58×** PG4, geomean **0.42** / **0.39** / **0.68**, **22/22**; `q1` 977.4→**808.6 ms** [-17%, beats PG4 `873.5 ms`], `q13` 625.9→**461.7 ms** [-26%], `q16` 198.2→**192.3 ms**, `q17` 22.9→**20.6 ms**, `q18` 254.1→**211.8 ms**, `q21` 560.3→**518.7 ms**); **LDBC LSQB SF1** **7,295.0 ms** (was 8,142.1, **-10.4%**; `Q9` 2,242.5→**1,396.9 ms** [**1.61×**, beats DuckPGQ+FK `1,408.5 ms`], `Q6` **97.8 ms** [**5.81×** DuckPGQ], `Q8` 1,464.7→**1,410.6 ms**; **#1 of all 5** on both `Q6` & `Q9`) and **SF0.1** **454.2 ms** (was 487.7; `Q6` 33.2→**10.1 ms** [**1.95×** DuckPGQ], `Q9` 60.4→**42.2 ms**); **Social Graph 11q** **500.9 ms** (was 505.5; `G7` 17.9→**16.7 ms**, `G5` 46.5→**44.1 ms**). | performance.md; property-graphs.md; LEXDB.md; README.md |
| 2026-11-27 | `9bf946a2` (Wave 1 LexDB perf) | TPC-H SF1, ClickBench 1M (fresh reload), `sysbench` OLTP 1M + 3 replicas, PK select `perf stat` | Wave 1 LexDB optimizations: `FIXED_MAX = 1280` columnar leaf conversion + format-6 columnar decoding, filter-only column decode elision + `NOT LIKE` leaf pushdown, streaming sorted `GROUP BY` + inline `i128` `HAVING` pre-filter, `DATE_TRUNC` batch key, batched `SERIAL` `INSERT` + `COPY` `noteChgN`, `keepFrame` bulk drop, single-lock read-replica `Follower.get`, and `neqCountOnly` bloom/memory cleanup. **ClickBench 1M** **8,142.0 ms** (was 12,160.8, **-33.0% / 1.49× faster**; **2.75×** vs PG1, geomean **0.38** wall & CPU, **43/43** level or ahead, **1.39× faster than 4-core PG on 1 core** without MVs; `q22` 467→**149.4**, `q37` 509→**169.0**, `q39` 599→**461.8**, `q42` 384→**138.5**, `q28` 952→**821.0**, `q36` 419→**255.0 ms**; `\copy` load **4.57 s** vs PG 6.42 s; `ANALYZE` 17.24→**0.40 s** [**42.7×**]); **TPC-H SF1** **6,090.2 ms** (was 6,285.6; **2.41×** PG1, **1.45×** PG4, geomean **0.44** / **0.41** / **0.71**, **22/22**; `q1` 1,062→**977.4 ms**, `q18` 528.5→**254.1 ms** [**2.08×**]); **sysbench 3 replicas** `oltp_point_select` 8t 295.3k→**345.5k/s** (+17.0%), 32t 350.5k→**374.4k/s** (**1.12×** PG, -33% CPU), `oltp_read_only` 32t 10.0k→**10.9k/s** (**1.07×** PG); **sysbench 1 proc** prepare 5.60→**5.04 s** (-10%), `oltp_update_non_index` 32t 54.2k→**56.1k/s** (**2.44×** PG); **prepared PK select** `-0.16%` `instructions:u` (`1,222.5M` vs `1,224.4M`). | performance.md; LEXDB.md; README.md |
| 2026-11-26 | `7a4e74f4`..`4c1fb4cc` (5-commit perf wave) | TPC-H SF1, ClickBench 1M, 35 Analytic, Social Graph 11q, LDBC LSQB SF0.1/SF1, PK select `perf stat` | Five targeted wins: (1) `i128` integer `SUM`/`AVG` + zero-alloc vectorized `SELECT DISTINCT` (`7a4e74f4`); (2) cache-line-packed interleaved hash tables + pure-`int` `*%` hash + L3-resident 3-bit Bloom pre-filters + vectorized batch probes (`8ecfa7be`); (3) `FastIntMap` replacing SipHash `Map[int,int]` in joins + `neqCountOnly` weighted inequality joins (`3b7f4e7e`); (4) single-pass `decodeFormat6` wide-table decoding + `kindsAreStr` O(1) layout check + L2 `C_DICT` word dedup + unordered `GROUP BY ... LIMIT` `groupCap` (`f88ffd05`); (5) bounded per-connection auto-parameterized simple-query PK select cache (`4c1fb4cc`). Held back `sysbench oltp_write_only` 32t / `SERIALIZABLE` SSI rewrite (flat `perf` profile / high-risk Cahill SIREAD rewrite). **ClickBench 1M** **12,160.8 ms** (was 13,937.5; **1.84×** vs PG1, geomean **0.58** wall / **0.55** CPU, **42/43** level or ahead, **1.07×** PG4 on 1 core; `q3` 273→**141.1 ms**, `q17` 465→**249.8 ms**, `q22` 599→**467.0 ms**, `q37` 622→**509.1 ms**); **35 Analytic** geomean **0.48** wall / **0.39** CPU vs PG1 / **0.78** wall vs PG4 (**35/35** ahead on both wall & CPU; `distinct` 62→**42 ms**, `distinct2` 134→**79 ms**, `pk_point20k` 635→**390 ms**); **TPC-H SF1** **6,285.6 ms** (was 6,371.5; **2.33×** PG1, **1.41×** PG4, geomean **0.45** / **0.42** / **0.72**, **22/22**); **Social Graph 11q** **505.5 ms** (was 822.0, **1.63× faster**; **1.90×** DuckPGQ, **2.71×** Kùzu, **11.2×** PG1; geomean **0.13×** PG1 / **0.33×** DuckPGQ / **0.17×** Kùzu; `G8` 279→**144.9 ms**, `G9` 388→**226.5 ms**); **LDBC LSQB SF1** **8.14 s** (was 14.25 s, **1.75× faster**; `Q6` 446→**103.2 ms** [5.51× DuckPGQ], `Q9` 5,489→**2,242.5 ms**, `Q3` 1,164→**556.1 ms**, `Q4` 958→**531.7 ms**, `Q7` 1,193→**743.5 ms**; geomean **9.02×** PG1 / **4.17×** Kùzu / **16.5×** Neo4j) and **SF0.1** **487.7 ms** (was 639.9 ms); **prepared PK select** `-0.10%` `instructions:u` (`2,441.8M` vs `2,444.3M`). Raw: `~/Work/lexdb-bench/saved/results/2026-11-26-perf-wave/` | performance.md; property-graphs.md; LEXDB.md |
| 2026-11-26 | after `aa360d02` (join-planner composite-key & wide-hash fix) | TPC-H SF1, ClickBench 1M, 35 Analytic, Social Graph 11q, LDBC LSQB SF1 | Fixed pre-existing `b5ad6018` join-planner regressions via composite-key pigeonhole cap in `setRows` (`lineitem JOIN partsupp` no longer underestimates by `d1*d2`) and `lv.need`-aware `hashBuildCost` / 64 MB wide-table cap (preserving 256 MB + compact costing for narrow graph edge tables): **TPC-H SF1** **6,371.5 ms** (was 7,197 at `59797d55` / 13,177 at `b316681d`; **2.30×** vs PG1, **1.39×** vs PG4, geomean **0.45** wall / **0.42** CPU / **0.73** vs PG4, **22/22**; `q3` 472.9→**270.7 ms**, `q9` 1,430→**1,149.4 ms**, `q5` 156.6→**125.9 ms**, `q10` 266.4→**253.0 ms**, `q13` 615.9→**538.7 ms**, `q1` 1,150.9→**1,065.4 ms**); **ClickBench 1M** **13,937.5 ms** (was 14,104; **0.62×** PG1, geomean **0.67** wall / **0.63** CPU, 40/43); **35 Analytic** geomean **0.41×** CPU / **0.51×** wall vs PG1 / **0.83×** wall vs PG4 (was 0.46 / 0.56 / 0.91; `join_hash_agg` 38→**25 ms**, `join_text_rows` 72→**43 ms**, `sub_in`/`sub_exists` 25–26→**17 ms**, `join_lookup_agg` restored 161→**74 ms**); **Social Graph 11q** (settled, boost off) **810.5 ms** (was 851.2; `G7` **18.84 ms**, `G8` **269.4 ms**, `G9` **402.0 ms**); **LSQB SF1** **14.09 s** (level with 14.09 s). Raw: `~/Work/lexdb-bench/saved/results/2026-11-26-planner-fix/` | performance.md; LEXDB.md |
| 2026-11-26 | `aa360d02` (hash-join runtime filters) | Star-Schema Selective Joins (1M rows vs PG18 1c/4p), TPC-H SF1, 35 Analytic, Social Graph 11q, LDBC LSQB SF0.1/SF1, PK select `perf stat` | Hash-join runtime filters (MinMax + small-set `IN <= 64` + register-blocked L1 `IntBloom` wired into `BPlan.ranges`, `SkipQuery`, `LeafK` + adaptive `SkipStore` bypass): **Star-Schema 1M** (`J1`–`J6`, boost off, 6/6 parity) **1.24–71.73×** faster vs `b316681d` (**4.87×** geomean: `J1` auto zonemap 9.76→**3.14 ms**, `J2` empty build 8.67→**0.63 ms**, `J3` 2nd-join Bloom 27.94→**22.54 ms**, `J4` `bloom_filter` 12.32→**9.59 ms**, `J5` `set`+`IntBloom` 9.73→**3.57 ms**, `J6` `JK_TEXT`+`minmax` 39.02→**0.54 ms**; **7.68×** faster geomean than PG18 1c / **4.46×** vs PG18 4p); **TPC-H SF1** vs `b316681d` **12,325.5 vs 13,177.4 ms** (**0.935×** sum, **0.977×** geomean, 16/22 faster, `q18` 682.9→**545.0 ms**; note pre-existing `b5ad6018` planner regression on `q9` 1,430→7,274 ms, `q10` 266→451 ms, `q3` 473→561 ms left out of headline refresh); **35 Analytic** vs `b316681d` (boost off) **0.995×** wall / **0.998×** CPU (`join_text_rows` 74→**53 ms**, `0.716×`; pre-existing `b5ad6018` `join_lookup_agg` 74→161 ms); **Social Graph 11q** (settled, boost off) 853.5 vs 851.2 ms (`1.003×`); **LSQB SF0.1** 800.3 vs 832.0 ms (`0.962×`), **SF1** 14.0–14.4 s vs 14.09 s; **PK select** (`perf stat -e instructions:u`, `LXL_HASH_SEED=1`, 50k) `2,431.7M` vs `2,433.0M` (**-0.05%**). Raw: `~/Work/lexdb-bench/saved/results/2026-11-26-rt-filters/` | performance.md; skipping-indexes.md |
| 2026-11-26 | 59797d55 (full LexDB refresh) | TPC-H SF1, 35 Analytic (+ 4 MVs), COPY, sysbench 1M, pgbench/replicas/commitlat, Dedicated MVs | Full LexDB refresh unifying all suites on `59797d55`: TPC-H SF1 **7,197 ms** (geomean **0.49** vs PG1, **0.45** CPU, **0.79** vs PG4; 22/22); 35 analytic CPU **0.46** vs PG1 / wall **0.91** vs PG4 (`sort_lim` 19 → **6 ms**, `grp_int` 29 → **24 ms**, `grp_text` 53 → **40 ms** [0.93× PG4]; with 4 MVs **0.31 / 0.49**, 9 rewritten to 3–4 ms, 4.40/7.09/25.90 ms live inserts); dedicated MVs build **65.4 / 220.0 / 39.9 ms**, `FAST` 1-row **0.66 / 0.47 / 0.43 ms** vs PG 60–369 ms, `realtime` 16-writer 22.1k/s (0 err, 1.40 ms OQC read); COPY 0.24 / 1.07 / 1.79 / 1.32 / 2.44 s (0.37–0.94× PG); pgbench 3-rep 470–490k/s (1.18–1.23× PG), updates 2.41–2.67× (63.3k/s), lag p99 0.41–0.44 ms, commit p99 0.86–0.89 ms; sysbench 1t leads all 6 workloads (1.09–2.81×), index updates 27.7k/s (1.32×), non-index updates 54.2k/s (2.36×) | this page, 1; PERFORMANCE.md |
| 2026-11-26 | 59797d55 (dict/string/regex exec) | ClickBench 1M (43 queries + 8 MVs, boost off, pinned) | Reusable `regex.Searcher` (`submatchIndexWith`) + zero-copy `reReplaceSliceWith` + vectorized memoized `REGEXP_REPLACE` `GROUP BY` (`StrGidMemo`) + vectorized UTF-8 `length()` (`BNode.StrLen`) + `SUM(col +/- const)` per-batch column cache + zero-copy `C_ANY` row slicing (`anyRowAt`) + `lz.kern`-before-`lz.raw` filter order + `C_DICT` word dedup: ClickBench 1M MV-free sum **14,104 ms** vs 22,363 ms PG1 (**0.63**, geomean **0.68** wall / **0.64** CPU, **40/43** level or ahead, **1.25×** vs PG4; `q28` 2,829 → **1,015.2 ms** [0.25× PG1, 0.96× PG4], `q29` 757 → **180.2 ms** [0.21× PG1, 0.54× PG4], `q27` 492 → **395.6 ms**, `q36` 533 → **478.9 ms**); ClickBench + 8 MVs sum **9,068 ms** (**0.80× PG4 — 2.26 s faster than 4-core PostgreSQL on one core!** geomean **0.10 vs PG1 / 0.21 vs PG4**, **29/43** vs PG4; live `FAST` 1/100-row insert 6.51/10.34 ms) | PERFORMANCE.md |
| 2026-11-26 | e59eecc2 (skip-index + two-level agg) | ClickBench 1M (43 queries + 8 MVs + skipping indexes) & TPC-H SF1 (22 queries, boost off, pinned) | Hierarchical B+tree data skipping indexes (`minmax`/`set`/`bloom_filter`/`ngrambf`/`tokenbf` + auto `T_CLEAF` zone maps) + adaptive two-level hash aggregation (`lexdb_ht`), bump-arena string keys, zero-copy `fv` elision, direct Top-N integer group pruning, vectorized `EXTRACT(minute|hour)` / `CASE` text keys, and zero-overhead `scanLeavesSkip`: ClickBench 1M MV-free sum **17,059 ms** vs 22,363 ms PG1 (**0.76**, geomean **0.75** wall / **0.70** CPU, **40/43** level or ahead; `q32` 1,522 → 412.8 ms, `q18` 914 → 456.4 ms, `q33` 623 → 433.9 ms, `q34` 734 → 432.5 ms, `q36` 614 → 532.6 ms, `q39` 858 → 672.1 ms); ClickBench + 8 MVs sum **11,799 ms** (geomean **0.10 vs PG1 / 0.23 vs PG4**, 27/43 vs PG4; live `FAST` 1/100-row insert 5.57/10.30 ms); explicit skipping indexes on `hits` (`q19` 173 → 42.6 ms 4.07×, `q21` 340 → 167.7 ms 2.03×, `q23` 332 → 168.7 ms 1.97×, `q22` 620 → 485.4 ms 1.28×; OLTP 0% regression); TPC-H SF1 **7,437 ms** (geomean 0.51 vs PG1 / 0.82 vs PG4, 22/22) | PERFORMANCE.md |
| 2026-11-26 | 2db23d5b (MV rewrite v2) | ClickBench 1M + 8 general-purpose MVs (boost off, pinned) | Derived `GROUP BY` + range/`IN`/`IS NOT NULL` subsumption + join-back + `VAR_*`/`STDDEV_*` rollups + exact `COUNT/SUM/AVG(DISTINCT)` rewrite + hashed oversized (`>512B`) `MV_GK` + functionally dependent exact-grain `GROUP BY`: 21 of 43 unmodified ClickBench queries transparently rewritten (sum 13,558 ms vs 19,337 ms MV-free / 22,363 ms PG1; geomean **0.11 vs PG1 / 0.24 vs PG4**; `q4`/`q8`/`q9` 5.3–11.3 ms, `q10`/`q11` 0.74–0.83 ms, `q33`/`q34` 34.8 ms, `q35` 4.26 ms; live `FAST` 1/100-row insert across all 8 MVs 7.32/10.72 ms) | PERFORMANCE.md |
| 2026-11-25 | 2b5b92a2 (MV perf opt) | Materialized views & transparent Query Rewrite (1M rows, boost off, pinned) | Zero-overhead `tryRewrite` fast path (`pk_point20k` 712 → 649 ms, level with MV-free 652 ms); exact-group `AVG` rewrite (`q27` 492.6 → 0.41 ms; ClickBench + 4 MVs: 9 rewritten, geomean 0.23 vs PG1 / 0.51 vs PG4); single-pass sketch MV build + ARX HLL + quadratic t-digest (`build_sk` 483 → 224 ms vs PG 372 ms; `scan_sk` 269 → 239 ms; `FAST` 0.48/4.53/6.51 ms); v2 delta codec (`realtime` OQC 16-writer 21.7k → 23.5k/s, 0 err) | PERFORMANCE.md |
| 2026-11-25 | 5d93ced1 (MVs Stages 1–4) | Materialized views & transparent Query Rewrite (1M rows, boost off, pinned) | 35 analytic queries w/ 4 MVs: 9 queries rewritten 8–95 → 3–4 ms (geomean 0.30 vs PG1, 0.49 vs PG4; 1/100/1000-row live insert 4.7/7.0/23.9 ms vs PG 719/249 ms); ClickBench 1M w/ 4 MVs: 8 queries 51–430 → 0.31–5.29 ms (geomean 0.28 / 0.61); dedicated 1M MVs: grp/sketch/3-DAG `FAST` 0.71/0.52/0.49 ms vs PG `REFRESH` 59–367 ms; 16-writer hot-key `realtime` OQC 21.7k/s (0 err) | PERFORMANCE.md |
| 2026-11-25 | 5d93ced1 (MVs Stages 1–4) | full LexDB refresh (TPC-H SF1, ClickBench 1M, sysbench 1M, pgbench/replicas/commitlat, 35 analytic, COPY) | TPC-H 7,115 ms (geomean 0.49 vs PG1, 0.79 vs PG4, 22/22); ClickBench 19,337 ms (0.81 vs PG1); 35 analytic CPU 0.48 / wall 0.95 vs PG4; pgbench 3-rep 500–504k/s, updates 67k/s (2.59×), commit p99 0.81–0.83 ms; COPY 0.24 / 1.04 / 1.80 / 1.05 / 2.44 s (0.37–0.68× PG on all 5) | this page, 1; PERFORMANCE.md |
| 2026-11-23 | indexed COPY fast path (this commit) | bulk load, 1M wide rows with two secondary indexes (lexdb and PG, same session) | 5.81 to 2.71 s (PG 4.88: runs 5.45 4.88 4.55); wide without indexes 1.46 s unchanged | lexdb-copy-fast.md |
| 2026-11-23 | after daa96ce9 (COPY's fast path for keyless tables) | bulk loads (lexdb; PG from the day's refresh) | no primary key 2.98 to 1.50 s (PG 1.52: level); two secondary indexes 6.31 to 5.82 s (PG 4.74); narrow 0.49, wide 1.45, 10M 4.90 s (PG 0.59, 1.81, 5.72) | lexdb-copy-fast.md |
| 2026-11-23 | after 73cea2c1 (one-leaf checkpoint steps) | commit latency (master alone, 8 clients, pinned, two runs each) | p99 1.33-1.37 ms to 0.97-0.98 (steps of 1 leaf, not 2), updates +1.5%; with checkpoints held off p99 0.50 ms; leaf copies for kept versions 9.7% of server CPU | lexdb.md 9.136 |
| 2026-11-23 | 4506a2e8 | TPC-H derived, SF1, boost off, lexdb (`-O`), PG one core and PG four processes, median of 3 | summed 8,943 ms against PG one core 14,610 and PG four processes 8,818 (level in total); geometric mean 0.67 of one core (wall), 0.63 (CPU), 1.08 of four processes; 17 of 22 level or ahead of one core; worst q20 1.97, q11 1.50 | this page, 1.6 |
| 2026-11-23 | 4506a2e8 | OLTP, replicas, commit latency, aggregates (pinned) | point selects 92,300 / 164,800 / 160,100/s (+5-10%); 3 replicas 434,000-439,000/s at 32 clients, above PG on four cores (408,400); updates 3,654 / 16,400 / 42,300/s (1.6-2.4 × PG); commit p99 1.35-1.40 ms (unchanged) | this page, 1 |
| 2026-11-23 | 4506a2e8 | analytic queries (pinned), bulk loads (lexdb and PG; no SQL Server) | 35 queries: lexdb CPU / PG one core 0.54 (0.69 on 11-18 by the same method), wall / PG four processes 1.04; 33 of 35 level or ahead; lexdb CPU -16% since 11-18 (text joins -30%); COPY 0.46 / 1.44 / 6.31 / 2.98 / 4.85 s against PG 0.59 / 1.81 / 4.74 / 1.52 / 5.72 | this page, 1 |
| 2026-11-22 | 647ce4d5 | TPC-H derived, SF1, lexdb alone against the recorded PG figures of `01b0250c` | summed 8,910 ms (was 9,325 at `7ff69abe`) against PG one core 14,960 and PG four processes 9,300: below four processes for the first time; 17 of 22 level or ahead of one core; q3 528 (PG 564); worst q20 1.85, q11 1.44, q22 1.18 | this page, 1.6; lexdb-tpch-perf.md 4.7 |
| 2026-11-22 | f1623851 | TPC-H derived, SF1, lexdb alone against the recorded PG figures of `01b0250c` | summed 9,481 ms (was 12,239 at `01b0250c`) against PG one core 14,960 and PG four processes 9,300; q19 41.8 ms (PG 45); worst q20 1.97, q11 1.52, q22 1.30 | this page, 1.6 |
| 2026-11-21 | 7fec138f (branch, Q8 R7) | windows, 1M rows (row_number per partition, running sum, 10-row moving average, rank; under an aggregate and to the client), lexdb `-O` main 3aabcade vs branch, PG 18 (leader + 3 workers, `work_mem` 256MB), server on CPUs 0-3 | the pipeline's Window operator 0.77-0.91 of main's row engine, 1.03 for the partitioned row_number to the client; lexdb / PG 0.82-1.20 (time; under an aggregate: row_number per partition 0.85, running sum 1.07, moving average 1.20, rank 1.12; to the client 1.02, 1.02, 1.00, 0.82); raw: ~/Work/lexdb-bench/saved/results/2026-11-21-window-r7 | lexdb-layers.md 6.3.Q8 R7 |
| 2026-11-20 | 01b0250c | TPC-H derived, SF1, boost off, lexdb (`-O`), PG one core and PG four processes, one run each | after optimizer Q4-Q6: lexdb / PG one core 0.94 (geometric mean, wall; 0.85 server CPU), 11 of 22 level or ahead; summed 12.24 s against PG's 14.96 s; against PG four processes 1.47; worst q19 2.1, q20 2.1, q11 1.9, q22 1.9, q15 1.8 | this page, 1.6 |
| 2026-11-20 | 0f96fee9 | TPC-H derived, SF1, boost off, lexdb (`-O`), PG one core and PG four processes, one run each | lexdb / PG one core 1.03 (geometric mean, wall; 0.94 server CPU), 9 of 22 level or ahead; summed 13.44 s against PG's 15.23 s; against PG four processes 1.58; worst q15 2.5, q20 2.2, q11 2.1, q19 2.1 | this page, 1.6 |
| 2026-11-18 | d0f00b92 | analytic queries (lexdb only, pinned, `la/base3`, CPU against the build before), TPC-H and point-select instruction counts | text columns as one buffer plus offsets, and the wire writer on `bytesGrow`: 35 queries geometric mean -6.7% CPU (scans -5 to -23%, `select *` -23%, text joins -19 to -24%, text min/max -31%, text group -12%; `distinct2` +3%); TPC-H +0.66% instructions, +0.75% cycles (results unchanged); point selects +0.1% instructions, -1.4% cycles | this page, 1 |
| 2026-11-18 | eababf57 | OLTP, replicas, commit latency, aggregates (pinned) | point selects 88k / 151k / 145k/s (+10-14%); replicas 401k/s at 32 clients (PG 405k); updates 3,691 / 16,687 / 38,711/s after restoring the 32-client rate (19,300/s at aaadeb1e: owned-string regression); commit p99 1.38-1.40 ms (0.81 before the migration, unresolved) | this page, 1 |
| 2026-11-18 | eababf57 | analytic queries (pinned), bulk loads | 35 queries: lexdb / PG one core 0.63 (CPU), / PG 4 processes 1.19 (wall); COPY level in time, peak RSS +30% since the migration | this page, 1 |
| 2026-11-18 | aaadeb1e | TPC-H derived, SF1, boost off (lexdb only; PG one core from 94536d12's run) | lexdb / PG one core 0.98 (geometric mean, wall; first below 1); summed 12.98 s against PG's 13.96 s; the runtime's short-string compare (rt_str_cmp): -4.0% wall, q19 -11%, q3 -10%, q21 -9%; worst q19 2.3×, q20 2.2×, q11 1.9×, q22 1.8× | this page, 1.6 |
| 2026-11-18 | 89cf0a59 | TPC-H derived, SF1, boost off (lexdb only; PG one core from 94536d12's run) | lexdb / PG one core 1.03 (geometric mean, wall); summed 13.52 s against PG's 13.96 s (lexdb's first sum below PG's); q7 -21%, q21 -15% (hash cut by the next hash), q22 -46% instructions (IN over an expression); worst q19 2.6×, q20 2.3×, q11 2.1×, q22 1.9× | this page, 1.6; lexdb-layers.md 6.2.13 |
| 2026-11-18 | 48c22c45 | TPC-H derived, SF1, boost off (lexdb only; PG one core from 94536d12's run) | lexdb / PG one core 1.05 (geometric mean, wall; was 2.48), 9 of 22 level or ahead; summed 14.08 s against PG's 13.96 s; worst q19 2.5×, q20 2.3×, q11 2.1×, q7 2.0× | this page, 1.6 |
| 2026-11-16 | 94536d12 | TPC-H derived, SF1, boost off | lexdb / PG one core 2.48 (geometric mean, wall; was 3.77), 4 of 22 level or ahead; worst q19 14×, q20 12×, q21 10.5×, q22 8.5×; pinned 0-3, 3.8 GHz | this page, 1.6; lexdb-tpch-perf.md |
| 2026-11-16 | 1744ef99 | TPC-H derived, SF1 | lexdb / PG one core 3.77 (geometric mean, wall), 2 of 22 level or ahead; q4 22×, q21 20×, q1 5.6×; pinned 0-3 | this page, 1.6; lexdb-tpch-perf.md |
| 2026-11-15 | exp/ckpt-incremental | commit latency | the checkpoint's stall gone: commit max 70 → 8-11 ms, p99.9 4.2-4.5 → 3.9-4.4, p99 0.72-0.76 → 0.88-0.91 (master alone, 8 clients, pinned) | this page, 1.2; lexdb.md 9.136 |
| 2026-11-15 | exp/ckpt-incremental | OLTP, replicas, aggregates (**pinned**, first) | 3 replicas: point selects 376,000-377,700/s at 32 clients (PG on 4 cores 386,600; 426,000 at 8); updates 2.26 / 2.63 / 1.54 × PG; lag p99 0.80-1.27 ms under load | this page, 1.1-1.3; lexdb.md 9.136 |
| 2026-11-15 | 518f8d9d | OLTP, replicas (not pinned) | 3 replicas: point selects 333,900 / 367,800/s at 8 / 32 clients (PG at 4 CPUs 342,700 / 270,800); updates 2.3 to 2.6 × PG; replica lag p50 0.28 ms, p99 1.12 | this page, 1.1, 1.2; lexdb.md 9.135 |
| 2026-11-15 | 518f8d9d | replica lag | under the mixed load p50 0.26-0.32 ms, p99 0.54-1.10 (before: p50 4.6, p99 355, max 1.08 s) | lexdb.md 9.135 |
| 2026-11-15 | 478d49f6 | OLTP, aggregates | one process: point selects 83,000 / 138,500 / 127,000/s (12 to 26% below 11-11); updates 3,713 / 17,630 / 41,100/s (2.3 / 2.6 / 1.6 × PG at 4 CPUs); aggregates ahead of PG one core on all five | lexdb.md 9.134 |
| 2026-11-15 | 478d49f6 | analytic queries | lexdb / PG one core 0.78 (CPU), / PG 4 processes 1.30 (wall); on settled data, column leaves throughout | lexdb-engines.md 7 |
| 2026-11-15 | 478d49f6 | bulk loads, commits | 1M narrow 0.55 s (PG 0.58, bcp 1.17); wide 1.48 s (1.79, 3.34); 10M 5.32 s (5.81, 10.86); commits 3,843/s against 1,577 | lexdb.md 9.133 |
| 2026-11-13 | (section 6 of lexdb-engines.md) | analytic queries | lexdb / PG one core 0.72 (CPU), / PG 4 processes 1.28 | lexdb-engines.md 6 |
| 2026-11-13 | (9.118) | bulk loads | 1M narrow 1.23 s (PG 0.55, bcp 1.11); wide 5.15 s (1.96, 3.19); 10M 14.3 s (5.93, 10.3) | lexdb.md 9.118 |
| 2026-11-12 | 25a7b4e2 | analytic queries | 15 queries, lexdb 1.4 to 12 × slower than PG on one core, before the batch work | lexdb-engines.md 1 |
| 2026-11-11 | (9.67) | OLTP, aggregates | point selects 94,700 / 173,900 / 172,300/s (PG with every CPU 80,100 / 489,800 / 710,900); updates level with PG (1,663 / 6,690 / 26,140); aggregates 1.1 to 1.8 × PG one core; not capped | lexdb.md 9.67 |
